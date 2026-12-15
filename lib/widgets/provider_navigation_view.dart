import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_navigation_flutter/google_navigation_flutter.dart'
    as navigation;
import 'package:milleservices/services/live_location_sync.dart';
import 'package:milleservices/services/navigation_voice_guidance.dart';
import 'package:milleservices/widgets/map_fallback.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Visible en debug, ou via `--dart-define=ENABLE_NAV_SIMULATION=true`.
const bool kProviderNavigationSimulationAvailable =
    kDebugMode ||
    bool.fromEnvironment('ENABLE_NAV_SIMULATION', defaultValue: false);

/// Navigation Google intégrée, créée uniquement à la demande du prestataire.
///
/// Une seule destination est envoyée au SDK par session. Les recalculs éventuels
/// sont ensuite gérés par la session de navigation, sans appel à notre endpoint
/// Routes à chaque mise à jour GPS.
class ProviderNavigationView extends StatefulWidget {
  const ProviderNavigationView({
    super.key,
    required this.destinationLatitude,
    required this.destinationLongitude,
    required this.destinationTitle,
    this.originLatitude,
    this.originLongitude,
    this.simulationEnabled = false,
    this.simulationStartLatitude,
    this.simulationStartLongitude,
    this.onRoadSnappedLocation,
    this.onNavigationInfo,
  });

  final double destinationLatitude;
  final double destinationLongitude;
  final String destinationTitle;
  /// Position de départ du prestataire (cadrage caméra).
  final double? originLatitude;
  final double? originLongitude;
  final bool simulationEnabled;
  final double? simulationStartLatitude;
  final double? simulationStartLongitude;
  final void Function(double latitude, double longitude)? onRoadSnappedLocation;
  final void Function(double distanceMeters, double durationSeconds)?
  onNavigationInfo;

  @override
  State<ProviderNavigationView> createState() => _ProviderNavigationViewState();
}

class _ProviderNavigationViewState extends State<ProviderNavigationView> {
  static const _startupTimeout = Duration(seconds: 20);
  static const _travelModePrefKey = 'navigation_travel_mode';
  navigation.GoogleNavigationViewController? _controller;
  StreamSubscription<navigation.RoadSnappedLocationUpdatedEvent>?
  _locationSubscription;
  StreamSubscription<navigation.RemainingTimeOrDistanceChangedEvent>?
  _progressSubscription;
  StreamSubscription<navigation.NavInfoEvent>? _navInfoSubscription;
  StreamSubscription<void>? _routeChangedSubscription;
  NavigationVoiceGuidance? _voiceGuidance;
  NavigationVoiceLanguage? _voiceLanguage;
  navigation.NavigationTravelMode _travelMode =
      navigation.NavigationTravelMode.driving;
  bool _sessionInitialized = false;
  bool _guidanceStarted = false;
  /// Évite d'annoncer le premier tracé (setDestinations / startGuidance).
  bool _announceRouteRecalculations = false;
  DateTime? _lastRouteRecalcAnnouncementAt;
  bool _audioEnabled = true;
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_initialize());
    });
  }

  Future<void> _initialize() async {
    try {
      final language = await _chooseVoiceLanguage();
      if (!mounted) return;
      _voiceLanguage = language;
      _voiceGuidance = NavigationVoiceGuidance(language);
      await _voiceGuidance!.initialize();

      final travelMode = await _chooseTravelMode();
      if (!mounted) return;
      _travelMode = travelMode;
      // Applique tout de suite si la carte est déjà créée.
      unawaited(_syncTrafficLayer());

      final permission = await Permission.locationWhenInUse.request();
      if (!permission.isGranted) {
        throw StateError(
          'La permission de localisation est nécessaire pour démarrer la navigation.',
        );
      }

      if (!await navigation.GoogleMapsNavigator.areTermsAccepted()) {
        final accepted =
            await navigation.GoogleMapsNavigator.showTermsAndConditionsDialog(
              'Navigation Mille Services',
              'Mille Services',
            );
        if (!accepted) {
          throw StateError(
            'Les conditions de navigation doivent être acceptées.',
          );
        }
      }

      await navigation.GoogleMapsNavigator.initializeNavigationSession(
        taskRemovedBehavior: navigation.TaskRemovedBehavior.quitService,
      ).timeout(
        _startupTimeout,
        onTimeout: () => throw StateError(
          'Google Navigation n’est pas autorisé pour la clé iOS. '
          'Vérifiez Navigation SDK et le bundle com.mille.services dans Google Cloud.',
        ),
      );
      _sessionInitialized = true;
      // Monte la vue native avant le guidage (évite un crash sans Play Services
      // au démarrage, tout en gardant la qualité Navigation une fois prêt).
      if (mounted) setState(() {});
      await WidgetsBinding.instance.endOfFrame;
      // Couper Google avant le calcul et le démarrage : sinon sa voix
      // synthétique annonce le premier virage avant la voix choisie.
      await _muteGoogleVoice();

      if (_isSimulationEnabled) {
        await navigation.GoogleMapsNavigator.simulator.setUserLocation(
          navigation.LatLng(
            latitude: widget.simulationStartLatitude!,
            longitude: widget.simulationStartLongitude!,
          ),
        );
      }

      _locationSubscription =
          await navigation
              .GoogleMapsNavigator.setRoadSnappedLocationUpdatedListener((
            event,
          ) {
            widget.onRoadSnappedLocation?.call(
              event.location.latitude,
              event.location.longitude,
            );
          });
      _progressSubscription =
          navigation
              .GoogleMapsNavigator.setOnRemainingTimeOrDistanceChangedListener(
            (event) {
              widget.onNavigationInfo?.call(
                event.remainingDistance,
                event.remainingTime,
              );
            },
            remainingTimeThresholdSeconds: 10,
            remainingDistanceThresholdMeters: 100,
          );
      _navInfoSubscription = navigation.GoogleMapsNavigator.setNavInfoListener(
        (event) => _voiceGuidance?.handle(event.navInfo),
        numNextStepsToPreview: 2,
      );
      _routeChangedSubscription =
          navigation.GoogleMapsNavigator.setOnRouteChangedListener(
        _onRouteChanged,
      );

      await LiveLocationSync.setActiveNavTracking(true);
      await _startGuidanceForMode(_travelMode);

      if (mounted) setState(() => _busy = false);
    } catch (error) {
      await _cleanup();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _readableError(error);
      });
    }
  }

  void _onRouteChanged() {
    unawaited(_drawSolidRouteOverlay());
    if (!_announceRouteRecalculations || !_audioEnabled) return;
    final now = DateTime.now();
    final last = _lastRouteRecalcAnnouncementAt;
    if (last != null && now.difference(last) < const Duration(seconds: 4)) {
      return;
    }
    _lastRouteRecalcAnnouncementAt = now;
    _voiceGuidance?.announceRouteRecalculated();
  }

  /// Le SDK affiche souvent l'itinéraire à pied en pointillés : on le recouvre
  /// d'une polyline continue (sans `strokePattern`).
  Future<void> _drawSolidRouteOverlay() async {
    final controller = _controller;
    if (controller == null || !_sessionInitialized) return;
    try {
      final segments = await navigation.GoogleMapsNavigator.getRouteSegments();
      final points = <navigation.LatLng>[];
      for (final segment in segments) {
        final latLngs = segment.latLngs;
        if (latLngs == null) continue;
        for (final point in latLngs) {
          if (point != null) points.add(point);
        }
      }
      await controller.clearPolylines();
      if (points.length < 2) return;
      await controller.addPolylines([
        navigation.PolylineOptions(
          points: points,
          strokeColor: const Color(0xFF1A73E8),
          strokeWidth: 10,
          strokeJointType: navigation.StrokeJointType.round,
          strokePattern: const <navigation.PatternItem>[],
          zIndex: 20,
        ),
      ]);
    } catch (_) {}
  }

  Future<void> _startGuidanceForMode(
    navigation.NavigationTravelMode mode,
  ) async {
    _announceRouteRecalculations = false;
    if (_guidanceStarted) {
      try {
        await navigation.GoogleMapsNavigator.stopGuidance();
      } catch (_) {}
      try {
        await navigation.GoogleMapsNavigator.clearDestinations();
      } catch (_) {}
      _guidanceStarted = false;
    }

    final destinations = navigation.Destinations(
      waypoints: [
        navigation.NavigationWaypoint.withLatLngTarget(
          title: widget.destinationTitle,
          target: navigation.LatLng(
            latitude: widget.destinationLatitude,
            longitude: widget.destinationLongitude,
          ),
        ),
      ],
      displayOptions: navigation.NavigationDisplayOptions(
        showDestinationMarkers: true,
      ),
      routingOptions: navigation.RoutingOptions(
        alternateRoutesStrategy:
            navigation.NavigationAlternateRoutesStrategy.none,
        travelMode: mode,
      ),
    );

    final routeStatus =
        await navigation.GoogleMapsNavigator.setDestinations(
          destinations,
        ).timeout(
          _startupTimeout,
          onTimeout: () => throw StateError(
            'Le calcul de l’itinéraire Google a expiré. '
            'Vérifiez la clé Navigation SDK et la connexion.',
          ),
        );
    if (routeStatus != navigation.NavigationRouteStatus.statusOk) {
      throw StateError(_routeErrorMessage(routeStatus));
    }

    await _muteGoogleVoice();
    await navigation.GoogleMapsNavigator.startGuidance();
    _guidanceStarted = true;
    await _setAudio(enabled: _audioEnabled);
    if (_isSimulationEnabled) {
      await navigation.GoogleMapsNavigator.simulator
          .simulateLocationsAlongExistingRoute();
    }
    await _syncTrafficLayer();
    await _frameRouteCamera();
    unawaited(_drawSolidRouteOverlay());
    // Laisse passer les événements du premier tracé avant d'annoncer les recalculs.
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (mounted && _guidanceStarted) {
        _announceRouteRecalculations = true;
      }
    });
  }

  Future<void> _setAudio({required bool enabled}) async {
    if (!_sessionInitialized) return;
    _voiceGuidance?.enabled = enabled;
    if (!enabled) await _voiceGuidance?.stop();
    await _muteGoogleVoice();
    if (mounted) setState(() => _audioEnabled = enabled);
  }

  Future<void> _muteGoogleVoice() async {
    if (!_sessionInitialized) return;
    await navigation.GoogleMapsNavigator.setAudioGuidance(
      navigation.NavigationAudioGuidanceSettings(
        guidanceType: navigation.NavigationAudioGuidanceType.silent,
        isBluetoothAudioEnabled: true,
        isVibrationEnabled: true,
      ),
    );
  }

  double? get _originLat =>
      widget.originLatitude ?? widget.simulationStartLatitude;
  double? get _originLng =>
      widget.originLongitude ?? widget.simulationStartLongitude;

  double _bearingToDestination(double fromLat, double fromLng) {
    final lat1 = fromLat * math.pi / 180;
    final lat2 = widget.destinationLatitude * math.pi / 180;
    final dLng =
        (widget.destinationLongitude - fromLng) * math.pi / 180;
    final y = math.sin(dLng) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
    final bearing = math.atan2(y, x) * 180 / math.pi;
    return (bearing + 360) % 360;
  }

  Future<void> _frameRouteCamera() async {
    final controller = _controller;
    if (controller == null) return;
    // Pendant le guidage, suivre la position live (pas le point de départ figé).
    try {
      await controller.setNavigationUIEnabled(true);
    } catch (_) {}
    try {
      await controller.followMyLocation(
        navigation.CameraPerspective.tilted,
        zoomLevel: 18.5,
      );
      return;
    } catch (_) {}
    final lat = _originLat;
    final lng = _originLng;
    if (lat == null || lng == null) return;
    try {
      await controller.animateCamera(
        navigation.CameraUpdate.newCameraPosition(
          navigation.CameraPosition(
            target: navigation.LatLng(latitude: lat, longitude: lng),
            zoom: 18.5,
            tilt: 55,
            bearing: _bearingToDestination(lat, lng),
          ),
        ),
        duration: const Duration(milliseconds: 700),
      );
    } catch (_) {}
  }

  Future<void> _recenter() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.setNavigationUIEnabled(true);
      await controller.followMyLocation(
        navigation.CameraPerspective.tilted,
        zoomLevel: 18.5,
      );
    } catch (_) {
      try {
        await controller.showRouteOverview();
      } catch (_) {}
    }
  }

  Future<void> _retry() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // Reposer le choix voiture / à pied après un échec d'itinéraire.
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_travelModePrefKey);
    await _cleanup();
    if (mounted) unawaited(_initialize());
  }

  Future<void> _cleanup() async {
    _announceRouteRecalculations = false;
    await LiveLocationSync.setActiveNavTracking(false);
    await _locationSubscription?.cancel();
    _locationSubscription = null;
    await _progressSubscription?.cancel();
    _progressSubscription = null;
    await _navInfoSubscription?.cancel();
    _navInfoSubscription = null;
    await _routeChangedSubscription?.cancel();
    _routeChangedSubscription = null;
    await _voiceGuidance?.dispose();
    _voiceGuidance = null;
    if (!_sessionInitialized) return;
    try {
      if (_isSimulationEnabled) {
        await navigation.GoogleMapsNavigator.simulator.removeUserLocation();
      }
      if (_guidanceStarted) {
        await navigation.GoogleMapsNavigator.stopGuidance();
      }
      await navigation.GoogleMapsNavigator.clearDestinations();
      await navigation.GoogleMapsNavigator.cleanup();
    } on navigation.SessionNotInitializedException {
      // La session native était déjà terminée.
    } catch (_) {
      // Ne pas empêcher la fermeture de l'écran pour une erreur native tardive.
    } finally {
      _guidanceStarted = false;
      _sessionInitialized = false;
    }
  }

  bool get _isSimulationEnabled =>
      kProviderNavigationSimulationAvailable &&
      widget.simulationEnabled &&
      widget.simulationStartLatitude != null &&
      widget.simulationStartLongitude != null;

  Future<NavigationVoiceLanguage> _chooseVoiceLanguage({
    bool forceDialog = false,
  }) async {
    final saved = await NavigationVoicePreference.load();
    if (!forceDialog && saved != null) return saved;
    if (!mounted) return saved ?? NavigationVoiceLanguage.french;

    final mustChoose = saved == null && !forceDialog;
    final selected = await showModalBottomSheet<NavigationVoiceLanguage>(
      context: context,
      isScrollControlled: true,
      isDismissible: !mustChoose,
      enableDrag: !mustChoose,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
      ),
      builder: (sheetContext) {
        final bottom = MediaQuery.viewPaddingOf(sheetContext).bottom;
        final maxH = MediaQuery.sizeOf(sheetContext).height * 0.78;
        var current = saved ?? _voiceLanguage ?? NavigationVoiceLanguage.french;
        return SafeArea(
          top: false,
          child: StatefulBuilder(
            builder: (context, setModalState) {
              return ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxH),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 10, 20, 12 + bottom),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE0E3EE),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'Langue des instructions vocales',
                        style: TextStyle(
                          color: Color(0xFF020B51),
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: NavigationVoiceLanguage.values.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 12),
                          itemBuilder: (_, index) {
                            final language =
                                NavigationVoiceLanguage.values[index];
                            return _VoiceLanguageChoice(
                              label: language.label,
                              subtitle: language.usesBundledAudio
                                  ? (language ==
                                            NavigationVoiceLanguage.wolof
                                        ? 'Guidage GPS · voix Wolof'
                                        : 'Guidage GPS · voix Pulaar')
                                  : null,
                              selected: language == current,
                              onTap: () {
                                setModalState(() => current = language);
                                Navigator.of(sheetContext).pop(language);
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
    final language = selected ?? saved ?? NavigationVoiceLanguage.french;
    await NavigationVoicePreference.save(language);
    return language;
  }

  Future<void> _changeVoiceLanguage() async {
    if (_busy) return;
    final language = await _chooseVoiceLanguage(forceDialog: true);
    if (!mounted || language == _voiceLanguage) return;
    final previous = _voiceGuidance;
    final next = NavigationVoiceGuidance(language);
    await next.initialize();
    next.enabled = _audioEnabled;
    await previous?.dispose();
    _voiceGuidance = next;
    setState(() => _voiceLanguage = language);
  }

  Future<navigation.NavigationTravelMode?> _loadTravelMode() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_travelModePrefKey);
    if (raw == 'walking') return navigation.NavigationTravelMode.walking;
    if (raw == 'driving') return navigation.NavigationTravelMode.driving;
    return null;
  }

  Future<void> _saveTravelMode(navigation.NavigationTravelMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _travelModePrefKey,
      mode == navigation.NavigationTravelMode.walking ? 'walking' : 'driving',
    );
  }

  String _travelModeLabel(navigation.NavigationTravelMode mode) {
    return mode == navigation.NavigationTravelMode.walking
        ? 'À pied'
        : 'En voiture';
  }

  IconData _travelModeIcon(navigation.NavigationTravelMode mode) {
    return mode == navigation.NavigationTravelMode.walking
        ? Icons.directions_walk
        : Icons.directions_car;
  }

  Future<navigation.NavigationTravelMode> _chooseTravelMode({
    bool forceDialog = false,
  }) async {
    final saved = await _loadTravelMode();
    if (!forceDialog && saved != null) return saved;
    if (!mounted) {
      return saved ?? navigation.NavigationTravelMode.driving;
    }

    const navy = Color(0xFF020B51);
    const yellow = Color(0xFFFFC83A);
    var draft = saved ?? navigation.NavigationTravelMode.driving;

    final selected = await showModalBottomSheet<navigation.NavigationTravelMode>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
      ),
      builder: (sheetContext) {
        final bottom = MediaQuery.viewPaddingOf(sheetContext).bottom;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            Widget option({
              required navigation.NavigationTravelMode mode,
              required IconData icon,
              required String label,
              required String subtitle,
            }) {
              final selectedMode = draft == mode;
              return Material(
                color: selectedMode ? const Color(0xFFF0F2FF) : Colors.white,
                elevation: selectedMode ? 0 : 1.5,
                shadowColor: const Color(0x1A020B51),
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  onTap: () => setSheetState(() => draft = mode),
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: selectedMode ? navy : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: selectedMode
                                ? navy
                                : const Color(0xFFE8EAF4),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            icon,
                            color: selectedMode ? Colors.white : navy,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                style: const TextStyle(
                                  color: navy,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                style: const TextStyle(
                                  color: Color(0xFF8B8EA3),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: navy, width: 2.2),
                          ),
                          alignment: Alignment.center,
                          child: selectedMode
                              ? Container(
                                  width: 12,
                                  height: 12,
                                  decoration: const BoxDecoration(
                                    color: navy,
                                    shape: BoxShape.circle,
                                  ),
                                )
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.92,
                ),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(20, 10, 20, 12 + bottom),
                  child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE0E3EE),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Mode de déplacement',
                      style: TextStyle(
                        color: navy,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Choisissez comment vous vous rendez chez le client.',
                      style: TextStyle(
                        color: Color(0xFF8B8EA3),
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 18),
                    option(
                      mode: navigation.NavigationTravelMode.driving,
                      icon: Icons.directions_car_rounded,
                      label: 'En voiture',
                      subtitle: 'Itinéraire routier',
                    ),
                    const SizedBox(height: 12),
                    option(
                      mode: navigation.NavigationTravelMode.walking,
                      icon: Icons.directions_walk_rounded,
                      label: 'À pied',
                      subtitle: 'Itinéraire piéton',
                    ),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton(
                        onPressed: () =>
                            Navigator.of(sheetContext).pop(draft),
                        style: FilledButton.styleFrom(
                          backgroundColor: yellow,
                          foregroundColor: navy,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: const Text(
                          'Continuer',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                  ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
    final mode =
        selected ?? saved ?? navigation.NavigationTravelMode.driving;
    await _saveTravelMode(mode);
    return mode;
  }

  Future<void> _changeTravelMode() async {
    if (_busy || !_sessionInitialized) return;
    final mode = await _chooseTravelMode(forceDialog: true);
    if (!mounted || mode == _travelMode) return;
    setState(() {
      _busy = true;
      _error = null;
      _travelMode = mode;
    });
    try {
      await _syncTrafficLayer();
      await _startGuidanceForMode(mode);
      if (mounted) setState(() => _busy = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _readableError(error);
      });
    }
  }

  bool get _trafficEnabledForMode =>
      _travelMode == navigation.NavigationTravelMode.driving;

  /// Voiture → couche trafic (vert/orange/rouge). À pied → trafic off.
  Future<void> _syncTrafficLayer() async {
    final controller = _controller;
    if (controller == null) return;
    final enabled = _trafficEnabledForMode;
    try {
      await controller.settings.setTrafficEnabled(enabled);
      await controller.setTrafficPromptsEnabled(enabled);
      await controller.setTrafficIncidentCardsEnabled(enabled);
    } catch (_) {}
  }

  void _onViewCreated(navigation.GoogleNavigationViewController controller) {
    _controller = controller;
    unawaited(controller.setMyLocationEnabled(true));
    unawaited(
      controller.setForceNightMode(navigation.NavigationForceNightMode.forceDay),
    );
    unawaited(
      controller.setMapColorScheme(navigation.MapColorScheme.light),
    );
    unawaited(
      controller.setMapType(mapType: navigation.MapType.normal),
    );
    unawaited(_syncTrafficLayer());
    if (_guidanceStarted) {
      unawaited(_frameRouteCamera());
    }
  }

  String _routeErrorMessage(navigation.NavigationRouteStatus status) {
    switch (status) {
      case navigation.NavigationRouteStatus.quotaExceeded:
      case navigation.NavigationRouteStatus.quotaCheckFailed:
        return 'Le quota Google Navigation est atteint.';
      case navigation.NavigationRouteStatus.apiKeyNotAuthorized:
        return 'La clé Google n’est pas autorisée pour Navigation SDK.';
      case navigation.NavigationRouteStatus.locationUnavailable:
      case navigation.NavigationRouteStatus.locationUnknown:
        return 'Position GPS indisponible. Réessayez à l’extérieur.';
      case navigation.NavigationRouteStatus.networkError:
        return 'Connexion indisponible pour calculer l’itinéraire.';
      case navigation.NavigationRouteStatus.routeNotFound:
        return _travelMode == navigation.NavigationTravelMode.walking
            ? 'Aucun itinéraire à pied trouvé. Essayez en voiture.'
            : 'Aucun itinéraire en voiture trouvé. Essayez à pied.';
      case navigation.NavigationRouteStatus.travelModeUnsupported:
        return 'Ce mode de déplacement n’est pas supporté ici.';
      default:
        return 'Impossible de démarrer la navigation (${status.name}).';
    }
  }

  String _readableError(Object error) {
    if (error is PlatformException) {
      final code = error.code.toLowerCase();
      final message = (error.message ?? '').toLowerCase();
      if (code.contains('service') ||
          message.contains('play services') ||
          message.contains('google play') ||
          message.contains('not available')) {
        return 'Google Play Services est indisponible ou trop ancien sur cet appareil. '
            'Ouvrez l’itinéraire dans Maps pour continuer.';
      }
    }
    final text = error.toString();
    final lower = text.toLowerCase();
    if (lower.contains('play services') ||
        lower.contains('google play') ||
        lower.contains('missingplugin')) {
      return 'Google Play Services est indisponible sur cet appareil. '
          'Ouvrez l’itinéraire dans Maps pour continuer.';
    }
    return text.startsWith('Bad state: ')
        ? text.substring('Bad state: '.length)
        : 'Impossible de démarrer la navigation.';
  }

  @override
  void dispose() {
    unawaited(_cleanup());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return MapFallback(
        message: _error!,
        latitude: widget.destinationLatitude,
        longitude: widget.destinationLongitude,
        label: widget.destinationTitle,
        openDirections: true,
        onRetry: () => unawaited(_retry()),
      );
    }

    return Stack(
      children: [
        // N’embarque le SDK natif qu’après init réussie : évite un crash
        // au démarrage sur les appareils sans Play Services / Navigation.
        if (_sessionInitialized)
          Positioned.fill(
            child: navigation.GoogleMapsNavigationView(
              onViewCreated: _onViewCreated,
              initialMapType: navigation.MapType.normal,
              initialMapColorScheme: navigation.MapColorScheme.light,
              initialNavigationUIEnabledPreference:
                  navigation.NavigationUIEnabledPreference.automatic,
              initialForceNightMode:
                  navigation.NavigationForceNightMode.forceDay,
              initialMapToolbarEnabled: false,
              initialZoomControlsEnabled: false,
            ),
          )
        else
          const Positioned.fill(
            child: ColoredBox(color: Color(0xFFF5F6FB)),
          ),
        if (_busy)
          const Positioned.fill(
            child: ColoredBox(
              color: Color(0x66000000),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
        if (_error == null) ...[
          if (_isSimulationEnabled)
            Positioned(
              top: 16,
              left: 64,
              right: 72,
              child: SafeArea(
                child: Material(
                  color: const Color(0xFFFF9800),
                  borderRadius: BorderRadius.circular(12),
                  elevation: 2,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Text(
                      'Simulation active · guidage vocal',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          // À droite : le bouton retour parent reste à gauche.
          Positioned(
            top: 16,
            right: 16,
            child: SafeArea(
              child: Column(
                children: [
                  FloatingActionButton.small(
                    heroTag: 'provider_navigation_travel_mode',
                    backgroundColor: Colors.white,
                    tooltip: _travelModeLabel(_travelMode),
                    onPressed: _busy
                        ? null
                        : () => unawaited(_changeTravelMode()),
                    child: Icon(_travelModeIcon(_travelMode)),
                  ),
                  const SizedBox(height: 10),
                  FloatingActionButton.small(
                    heroTag: 'provider_navigation_language',
                    backgroundColor: Colors.white,
                    tooltip: 'Langue : ${_voiceLanguage?.label ?? '—'}',
                    onPressed: _busy
                        ? null
                        : () => unawaited(_changeVoiceLanguage()),
                    child: const Icon(Icons.translate),
                  ),
                  const SizedBox(height: 10),
                  FloatingActionButton.small(
                    heroTag: 'provider_navigation_audio',
                    backgroundColor: Colors.white,
                    onPressed: _busy
                        ? null
                        : () => unawaited(_setAudio(enabled: !_audioEnabled)),
                    child: Icon(
                      _audioEnabled ? Icons.volume_up : Icons.volume_off,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FloatingActionButton.small(
                    heroTag: 'provider_navigation_recenter',
                    backgroundColor: Colors.white,
                    onPressed: _busy ? null : () => unawaited(_recenter()),
                    child: const Icon(Icons.my_location),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _VoiceLanguageChoice extends StatelessWidget {
  const _VoiceLanguageChoice({
    required this.label,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  static const _navy = Color(0xFF020B51);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFF0F2FF) : Colors.white,
      elevation: selected ? 0 : 1.5,
      shadowColor: const Color(0x1A020B51),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? _navy : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: _navy, width: 2.2),
                ),
                alignment: Alignment.center,
                child: selected
                    ? Container(
                        width: 12,
                        height: 12,
                        decoration: const BoxDecoration(
                          color: _navy,
                          shape: BoxShape.circle,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        color: _navy,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          color: Color(0xFF8B8EA3),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
