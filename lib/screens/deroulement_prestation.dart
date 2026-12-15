import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:milleservices/controllers/prestationsController.dart';
import 'package:milleservices/controllers/geocodingController.dart';
import 'package:milleservices/models/prestation.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/prestationsProvider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:milleservices/services/device_location_service.dart';
import 'package:milleservices/services/live_location_sync.dart';
import 'package:milleservices/services/location_permission_gate.dart';
import 'package:milleservices/services/google_route_service.dart';
import 'package:milleservices/services/map_style.dart';
import 'package:milleservices/services/phone_launch_helper.dart';
import 'package:milleservices/services/sizeConfig.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:milleservices/widgets/prestation_avis_sheet.dart';
import 'package:milleservices/widgets/provider_navigation_view.dart';
import 'package:provider/provider.dart';

class DeroulementPrestation extends StatefulWidget {
  final Prestation prestation;

  const DeroulementPrestation({super.key, required this.prestation});

  @override
  State<DeroulementPrestation> createState() => _DeroulementPrestationState();
}

class _DeroulementPrestationState extends State<DeroulementPrestation> {
  bool _hasNewNotifications = true;
  PrestationsProvider? _prestationsProvider;
  LatLng? _deviceLatLng;
  Timer? _gpsTimer;
  Timer? _elapsedUiTimer;
  GoogleMapController? _mapController;
  LatLng? _lastDisplayedParticulier;
  LatLng? _lastDisplayedPrestataire;
  LatLng? _storedParticulierLatLng;
  LatLng? _storedPrestataireLatLng;
  String? _storedAddressKey;
  bool _mapInitialLoading = true;
  Timer? _mapLoadingSafetyTimer;

  /// Évite d'afficher « Payer » avec un statut local obsolète (TERMINEE) avant le GET API.
  bool _statusSynced = false;

  /// Masque le bouton payer juste après PayDunya, le temps de confirmer côté serveur.
  bool _paymentConfirmationPending = false;

  /// Bloque les actions backend (arrivée / terminer / payer) pendant la requête.
  bool _backendBusy = false;
  bool _providerNavigationActive = false;
  bool _providerNavigationSimulation = false;
  bool _clientWatchingPosition = false;
  /// Empêche d’ouvrir plusieurs fois le bottom sheet de notation post-paiement.
  bool _avisAutoPrompted = false;
  bool _avisPromptInFlight = false;
  double? _routeDistanceMeters;
  double? _routeDurationSeconds;
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  double _sheetSize = 0.60;
  BitmapDescriptor? _prestataireMarkerIcon;
  BitmapDescriptor? _particulierMarkerIcon;

  static const double _sheetMin = 0.10;
  static const double _sheetMid = 0.60;
  static const double _sheetMax = 0.60;
  /// Sous ce seuil, le CTA disparaît avec le sheet réduit.
  static const double _sheetCtaVisibleFrom = 0.38;

  @override
  void initState() {
    super.initState();
    if (widget.prestation.isPayee) {
      _statusSynced = true;
    }
    final userProvider = context.read<UserProvider>();
    final prestationsProvider = context.read<PrestationsProvider>();
    _prestationsProvider = prestationsProvider;
    // Poll court : le client voit la position poussée par le Navigation SDK prestataire.
    prestationsProvider.startListeningPrestation(
      widget.prestation.id,
      userProvider,
      pollInterval: const Duration(seconds: 2),
    );
    if (!widget.prestation.isPayee) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_syncPrestationStatusOnce());
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (Utilities.useRealtimeLocation) {
        unawaited(_refreshMyGps());
        _gpsTimer = Timer.periodic(
          const Duration(seconds: 35),
          (_) => unawaited(_refreshMyGps()),
        );
      }
      _elapsedUiTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        // Ne pas rebuild pendant la carte plein écran (évite bandes Google Maps iOS).
        if (mounted && !_clientWatchingPosition) setState(() {});
      });
      // Filet de sécurité : ne jamais bloquer l'UI si le trajet Google échoue.
      _mapLoadingSafetyTimer = Timer(const Duration(seconds: 4), () {
        if (!mounted || !_mapInitialLoading) return;
        setState(() => _mapInitialLoading = false);
      });
      _sheetController.addListener(_onSheetSizeChanged);
      unawaited(_loadMapMarkerIcons());
    });
  }

  Future<void> _loadMapMarkerIcons() async {
    // Prestataire = personne en déplacement ; destination = lieu d'intervention.
    final prestataire = await _buildMapIconMarker(
      icon: Icons.person_rounded,
      accent: const Color(0xFFE53935),
    );
    final destination = await _buildMapIconMarker(
      icon: Icons.place_rounded,
      accent: const Color(0xFF020B51),
    );
    if (!mounted) return;
    setState(() {
      _prestataireMarkerIcon = prestataire;
      _particulierMarkerIcon = destination;
    });
  }

  void _onSheetSizeChanged() {
    if (!_sheetController.isAttached || !mounted) return;
    final size = _sheetController.size;
    if ((size - _sheetSize).abs() < 0.01) return;
    setState(() => _sheetSize = size);
  }

  Future<void> _syncPrestationStatusOnce() async {
    final token = context.read<UserProvider>().token;
    if (token == null || token.isEmpty) {
      if (mounted) setState(() => _statusSynced = true);
      return;
    }
    await context.read<PrestationsProvider>().fetchPrestationOnceAndEmit(
      widget.prestation.id,
      token,
    );
    if (mounted) setState(() => _statusSynced = true);
  }

  bool _gpsPermissionInsisted = false;

  Future<void> _refreshMyGps() async {
    if (!Utilities.useRealtimeLocation) return;
    if (!mounted) return;
    LatLng? ll;
    if (!_gpsPermissionInsisted) {
      _gpsPermissionInsisted = true;
      final isPresta = context.read<UserProvider>().isPrestataire;
      ll = await LocationPermissionGate.getCurrentLatLng(
        context: context,
        role: isPresta
            ? AppLocationRole.prestataire
            : AppLocationRole.particulier,
      );
    } else {
      ll = await DeviceLocationService.getCurrentLatLngOrNull();
    }
    if (!mounted || ll == null) return;
    setState(() => _deviceLatLng = ll);
    if (!mounted) return;
    final userProvider = context.read<UserProvider>();
    await userProvider.pushMyDeviceLocation(ll.latitude, ll.longitude);
  }

  void _shareNavigationLocation(double latitude, double longitude) {
    if (!mounted) return;
    // Pendant la navigation, LiveLocationSync passe en mode actif (~5 s).
    unawaited(
      context.read<UserProvider>().pushMyDeviceLocation(latitude, longitude),
    );
  }

  void _setClientWatchingPosition(bool watching) {
    setState(() => _clientWatchingPosition = watching);
    unawaited(LiveLocationSync.setActiveNavTracking(watching));
    final userProvider = context.read<UserProvider>();
    context.read<PrestationsProvider>().startListeningPrestation(
      widget.prestation.id,
      userProvider,
      // ≥1.5 s : évite de reconstruire GoogleMap trop souvent (bandes iOS).
      pollInterval: watching
          ? const Duration(milliseconds: 1500)
          : const Duration(seconds: 3),
    );
  }

  void _updateNavigationInfo(double distanceMeters, double durationSeconds) {
    if (!mounted) return;
    setState(() {
      _routeDistanceMeters = distanceMeters;
      _routeDurationSeconds = durationSeconds;
    });
  }

  Future<void> _refreshStoredAddressPositions(Prestation prestation) async {
    if (Utilities.useRealtimeLocation) return;
    final particulierAddress = (prestation.adresse ?? '').trim();
    final prestataireAddress = (prestation.prestataire?.adresse ?? '').trim();
    final interventionLat = prestation.latitude;
    final interventionLng = prestation.longitude;
    final key =
        '$particulierAddress|$prestataireAddress|$interventionLat|$interventionLng';
    if (_storedAddressKey == key) return;
    _storedAddressKey = key;

    LatLng? partLatLng;
    if (interventionLat != null && interventionLng != null) {
      partLatLng = LatLng(interventionLat, interventionLng);
    } else if (particulierAddress.length >= 3) {
      final part = await GeocodingController().geocode(particulierAddress);
      if (part != null) partLatLng = LatLng(part.lat, part.lng);
    }

    final prestataireAddressTrim = prestataireAddress;
    LatLng? prestLatLng;
    if (prestataireAddressTrim.length >= 3) {
      final prest = await GeocodingController().geocode(prestataireAddressTrim);
      if (prest != null) prestLatLng = LatLng(prest.lat, prest.lng);
    }
    if (!mounted || _storedAddressKey != key) return;
    setState(() {
      _storedParticulierLatLng = partLatLng;
      _storedPrestataireLatLng = prestLatLng;
    });
  }

  @override
  void dispose() {
    _gpsTimer?.cancel();
    _elapsedUiTimer?.cancel();
    _mapLoadingSafetyTimer?.cancel();
    _sheetController.removeListener(_onSheetSizeChanged);
    _sheetController.dispose();
    _prestationsProvider?.stopListeningPrestation(notify: false);
    if (_clientWatchingPosition) {
      unawaited(LiveLocationSync.setActiveNavTracking(false));
    }
    super.dispose();
  }

  void _onSheetHandleDrag(DragUpdateDetails details) {
    if (!_sheetController.isAttached) return;
    final screenH = MediaQuery.sizeOf(context).height;
    if (screenH <= 0) return;
    final next = (_sheetController.size - details.primaryDelta! / screenH)
        .clamp(_sheetMin, _sheetMax);
    _sheetController.jumpTo(next);
  }

  void _onSheetHandleDragEnd(DragEndDetails details) {
    if (!_sheetController.isAttached) return;
    final v = details.primaryVelocity ?? 0;
    final size = _sheetController.size;
    double target = _sheetMid;
    if (v < -400) {
      target = _sheetMax;
    } else if (v > 400) {
      target = _sheetMin;
    } else if (size < (_sheetMin + _sheetMid) / 2) {
      target = _sheetMin;
    } else if (size > (_sheetMid + _sheetMax) / 2) {
      target = _sheetMax;
    }
    _sheetController.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void _popToAccueil() {
    final role =
        context.read<UserProvider>().user?.role?.toString().toUpperCase() ?? '';
    if (role == 'PARTICULIER') {
      AppNavigation.goParticulierHome(context);
    } else {
      AppNavigation.goHome(context);
    }
  }

  /// Retour : la liste (historique) si elle est encore dans la pile, sinon l'accueil.
  void _goBack() {
    if (context.canPop()) {
      context.pop();
      return;
    }
    _popToAccueil();
  }

  @override
  Widget build(BuildContext context) {
    SizeConfig().init(context);
    final user = context.watch<UserProvider>().user;
    final prenom = user?.prenom?.toString() ?? '';

    final stream = context.read<PrestationsProvider>().prestationStream;

    return StreamBuilder<Prestation>(
      stream: stream,
      initialData: widget.prestation,
      builder: (context, snapshot) {
        var prestation = snapshot.data ?? widget.prestation;
        final cancelled = _cancelledPrestation;
        if (cancelled != null &&
            cancelled.id == prestation.id &&
            cancelled.isAnnulee &&
            !prestation.isAnnulee) {
          prestation = cancelled;
        }
        if (prestation.isPayee && _paymentConfirmationPending && mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() => _paymentConfirmationPending = false);
            }
          });
        }
        if (!_statusSynced && prestation.isPayee && mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _statusSynced = true);
          });
        }
        if (!Utilities.useRealtimeLocation) {
          unawaited(_refreshStoredAddressPositions(prestation));
        }

        final user = context.watch<UserProvider>().user;
        final role = user?.role?.toString() ?? '';
        final isPrestataireView = role == 'PRESTATAIRE';
        if (!isPrestataireView) {
          _scheduleAvisAutoPrompt(prestation);
        }

        // Lieu d'intervention = destination de la demande (ex. Khar Yalla),
        // pas la position GPS live du client.
        final interventionLat = prestation.latitude;
        final interventionLng = prestation.longitude;
        final intervention = (interventionLat != null && interventionLng != null)
            ? LatLng(interventionLat, interventionLng)
            : null;
        final fallbackPartLat = prestation.particulier?.latitude;
        final fallbackPartLng = prestation.particulier?.longitude;
        final prestLat = prestation.prestataire?.latitude;
        final prestLng = prestation.prestataire?.longitude;

        final remoteParticulier =
            (fallbackPartLat != null && fallbackPartLng != null)
            ? LatLng(fallbackPartLat, fallbackPartLng)
            : null;
        final remotePrestataire = (prestLat != null && prestLng != null)
            ? LatLng(prestLat, prestLng)
            : null;

        /// Destination d'itinéraire = toujours le lieu d'intervention.
        var destination = intervention ??
            _storedParticulierLatLng ??
            remoteParticulier;

        /// Position live du prestataire (départ de l'itinéraire).
        final LatLng? displayPrestataire = isPrestataireView
            ? (Utilities.useRealtimeLocation
                  ? (_deviceLatLng ?? remotePrestataire)
                  : (_storedPrestataireLatLng ?? remotePrestataire))
            : (Utilities.useRealtimeLocation
                  ? remotePrestataire
                  : (_storedPrestataireLatLng ?? remotePrestataire));
        if (destination != null &&
            displayPrestataire != null &&
            _boundsTooSmall(
              destination.latitude,
              displayPrestataire.latitude,
              destination.longitude,
              displayPrestataire.longitude,
            )) {
          destination = LatLng(
            destination.latitude + 0.0004,
            destination.longitude + 0.0004,
          );
        }
        // Alias historique : dans la nav prestataire, "particulier" = destination.
        final displayParticulier = destination;
        _lastDisplayedParticulier = displayParticulier;
        _lastDisplayedPrestataire = displayPrestataire;

        const LatLng defaultCenter = LatLng(14.7167, -17.4677);
        LatLng center;
        if (isPrestataireView && displayPrestataire != null) {
          center = displayPrestataire;
        } else if (!isPrestataireView && displayPrestataire != null) {
          center = displayPrestataire;
        } else if (destination != null) {
          center = destination;
        } else {
          center = defaultCenter;
        }

        final markers = <Marker>{};
        if (displayPrestataire != null) {
          markers.add(
            Marker(
              markerId: const MarkerId('prestataire'),
              position: displayPrestataire,
              icon: _prestataireMarkerIcon ??
                  BitmapDescriptor.defaultMarkerWithHue(
                    BitmapDescriptor.hueRed,
                  ),
              anchor: const Offset(0.5, 0.92),
              infoWindow: InfoWindow(
                title: isPrestataireView
                    ? 'deroulement_map_me'.tr()
                    : 'deroulement_map_provider'.tr(),
              ),
            ),
          );
        }
        if (destination != null) {
          markers.add(
            Marker(
              markerId: const MarkerId('particulier'),
              position: destination,
              icon: _particulierMarkerIcon ??
                  BitmapDescriptor.defaultMarkerWithHue(
                    BitmapDescriptor.hueAzure,
                  ),
              anchor: const Offset(0.5, 0.92),
              infoWindow: InfoWindow(
                title: isPrestataireView
                    ? 'deroulement_map_client'.tr()
                    : 'deroulement_map_destination'.tr(),
              ),
            ),
          );
        }
        final providerCanNavigate =
            isPrestataireView &&
            prestation.isAcceptee &&
            destination != null;

        // Navigation dès ACCEPTEE ; stop uniquement à l'arrivée (EN_COURS+).
        if (providerCanNavigate) {
          if (!_providerNavigationActive) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !providerCanNavigate) return;
              if (!_providerNavigationActive) {
                setState(() {
                  _providerNavigationActive = true;
                  _mapInitialLoading = false;
                });
              }
            });
          }
        } else if (_providerNavigationActive || _providerNavigationSimulation) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            setState(() {
              _providerNavigationActive = false;
              _providerNavigationSimulation = false;
            });
          });
        }

        if (!isPrestataireView) {
          return PopScope(
            canPop: context.canPop() && !_clientWatchingPosition,
            onPopInvokedWithResult: (didPop, result) {
              if (didPop) return;
              if (_clientWatchingPosition) {
                _setClientWatchingPosition(false);
                return;
              }
              _popToAccueil();
            },
            child: _clientWatchingPosition
                ? _buildClientPosition(
                    prestation,
                    center:
                        displayPrestataire ??
                        displayParticulier ??
                        defaultCenter,
                    markers: markers,
                    from: displayPrestataire,
                    to: displayParticulier,
                  )
                : _buildClientSuivi(prestation),
          );
        }

        return PopScope(
          canPop: context.canPop(),
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) _popToAccueil();
          },
          child: Stack(
            children: [
              Scaffold(
                backgroundColor: Colors.white,
                appBar: isPrestataireView
                    ? null
                    : AppBar(
                        backgroundColor: Colors.white,
                        elevation: 0,
                        leadingWidth: 0,
                        leading: const SizedBox.shrink(),
                        title: Row(
                          children: [
                            Image.asset(
                              Utilities().brandMark,
                              height: SizeConfig.blockSizeVertical * 4,
                              fit: BoxFit.contain,
                            ),
                            SizedBox(width: SizeConfig.blockSizeHorizontal * 2),
                            Expanded(
                              child: Text(
                                prenom.isNotEmpty
                                    ? 'details_welcome_name'.tr(
                                        namedArgs: {'name': prenom},
                                      )
                                    : 'details_welcome'.tr(),
                                style: TextStyle(
                                  color: Colors.black,
                                  fontSize: SizeConfig.fontSize(
                                    SizeConfig.blockSizeHorizontal * 4,
                                  ),
                                  fontWeight: FontWeight.w600,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        actions: [
                          IconButton(
                            icon: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                const Icon(Icons.notifications),
                                if (_hasNewNotifications)
                                  Positioned(
                                    top: 3,
                                    right: 2,
                                    child: Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: Utilities().colorYellow,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 1,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            color: Colors.black,
                            onPressed: () {
                              AppNavigation.pushNotifications(context);
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.person),
                            color: Colors.black,
                            onPressed: () {
                              AppNavigation.pushProfil(context);
                            },
                          ),
                        ],
                      ),
                body: Stack(
                  children: [
                    Positioned.fill(
                      child: (_providerNavigationActive &&
                              providerCanNavigate &&
                              displayParticulier != null)
                          ? ProviderNavigationView(
                              destinationLatitude: displayParticulier!.latitude,
                              destinationLongitude:
                                  displayParticulier!.longitude,
                              destinationTitle:
                                  prestation.adresse?.trim().isNotEmpty == true
                                  ? prestation.adresse!.trim()
                                  : 'deroulement_place'.tr(),
                              originLatitude: displayPrestataire?.latitude,
                              originLongitude: displayPrestataire?.longitude,
                              simulationEnabled: _providerNavigationSimulation,
                              simulationStartLatitude:
                                  displayPrestataire?.latitude,
                              simulationStartLongitude:
                                  displayPrestataire?.longitude,
                              onRoadSnappedLocation: _shareNavigationLocation,
                              onNavigationInfo: _updateNavigationInfo,
                            )
                          : _DeroulementMap(
                              center: center,
                              markers: markers,
                              // Le trajet routier va du prestataire vers le client.
                              from: displayPrestataire,
                              to: displayParticulier,
                              refreshRouteOnMovement: false,
                              // Vue plan + trafic (mode voiture par défaut hors navigation).
                              trafficEnabled: true,
                              bottomPadding:
                                  MediaQuery.sizeOf(context).height * _sheetMid,
                              onRouteMetrics: (distance, duration) {
                                if (!mounted) return;
                                if (_routeDistanceMeters == distance &&
                                    _routeDurationSeconds == duration) {
                                  return;
                                }
                                setState(() {
                                  _routeDistanceMeters = distance;
                                  _routeDurationSeconds = duration;
                                });
                              },
                              onMapCreated: (controller) =>
                                  _mapController = controller,
                              onRouteReady: () {
                                if (!mounted || !_mapInitialLoading) return;
                                setState(() => _mapInitialLoading = false);
                              },
                            ),
                    ),
                    if (!_providerNavigationActive &&
                        (_routeDistanceMeters != null ||
                            _routeDurationSeconds != null))
                      Positioned(
                        top: isPrestataireView
                            ? MediaQuery.viewPaddingOf(context).top + 12
                            : 12,
                        left: isPrestataireView ? 56 : 0,
                        right: isPrestataireView ? 12 : 0,
                        child: Center(
                          child: Material(
                            color: Colors.white,
                            elevation: 2,
                            shadowColor: const Color(0x33020B51),
                            borderRadius: BorderRadius.circular(999),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              child: Text(
                                _routeChipLabel(),
                                style: const TextStyle(
                                  color: _navy,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (!_providerNavigationActive)
                      Positioned(
                        right: 12,
                        top: isPrestataireView
                            ? MediaQuery.viewPaddingOf(context).top + 56
                            : SizeConfig.blockSizeVertical * 10,
                        child: Column(
                          children: [
                            FloatingActionButton.small(
                              heroTag: 'recenter_particulier_btn',
                              backgroundColor: Colors.white,
                              foregroundColor: Utilities().colorBlueDark,
                              elevation: 3,
                              onPressed: () {
                                final target = _lastDisplayedParticulier;
                                if (target == null) {
                                  Utilities().showMesage(
                                    context,
                                    'error',
                                    'Position du particulier indisponible',
                                  );
                                  return;
                                }
                                try {
                                  _mapController?.animateCamera(
                                    CameraUpdate.newLatLngZoom(target, 15),
                                  );
                                } catch (_) {}
                              },
                              child: const Icon(Icons.my_location),
                            ),
                            if (kProviderNavigationSimulationAvailable &&
                                providerCanNavigate &&
                                displayPrestataire != null) ...[
                              SizedBox(
                                height: SizeConfig.blockSizeVertical * 1.2,
                              ),
                              FloatingActionButton.small(
                                heroTag: 'simulate_provider_navigation_btn',
                                backgroundColor: Colors.orange,
                                foregroundColor: Colors.white,
                                elevation: 3,
                                tooltip: 'Simuler la navigation + voix',
                                onPressed: () {
                                  setState(() {
                                    _providerNavigationSimulation = true;
                                    _providerNavigationActive = true;
                                    _mapInitialLoading = false;
                                  });
                                },
                                child: const Icon(Icons.play_arrow),
                              ),
                            ],
                          ],
                        ),
                      ),
                    DraggableScrollableSheet(
                      controller: _sheetController,
                      initialChildSize: _sheetMid,
                      minChildSize: _sheetMin,
                      maxChildSize: _sheetMax,
                      snap: true,
                      snapSizes: const [_sheetMin, _sheetMid],
                      shouldCloseOnMinExtent: false,
                      builder: (context, scrollController) {
                        return Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.only(
                              topLeft: Radius.circular(
                                SizeConfig.blockSizeHorizontal * 8,
                              ),
                              topRight: Radius.circular(
                                SizeConfig.blockSizeHorizontal * 8,
                              ),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.12),
                                blurRadius: 12,
                                offset: const Offset(0, -2),
                              ),
                            ],
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: _buildContentForStatut(
                            prestation,
                            displayParticulier: displayParticulier,
                            displayPrestataire: displayPrestataire,
                            sheetScrollController: scrollController,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              if (_mapInitialLoading && !_providerNavigationActive)
                Positioned.fill(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.22),
                    child: Center(
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: SizeConfig.blockSizeHorizontal * 6,
                          vertical: SizeConfig.blockSizeVertical * 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(
                            SizeConfig.blockSizeHorizontal * 4,
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.8),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(
                              color: Utilities().colorBlueDark,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              // Toujours au-dessus (carte, sheet, loader, navigation).
              Positioned(
                top: MediaQuery.viewPaddingOf(context).top + 8,
                left: 12,
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  elevation: 4,
                  shadowColor: const Color(0x66020B51),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _goBack,
                    child: const SizedBox(
                      width: 44,
                      height: 40,
                      child: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 18,
                        color: _navy,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static const Color _green = Color(0xFF3FC823);
  static const Color _orange = Color(0xFFFF8C00);
  static const Color _greyInactive = Color(0xFF939191);
  static const Color _red = Color(0xFFE53935);

  static const Color _navy = Color(0xFF020B51);
  static const Color _page = Color(0xFFF5F6FA);
  static const Color _greenSoft = Color(0xFFE8F4EC);
  static const Color _greenText = Color(0xFF285030);

  int _clientStep(Prestation prestation) {
    // 0 Envoyée · 1 Acceptée · 2 En route · 3 En cours · 4 Terminée
    if (prestation.isPayee || prestation.isTerminee) return 4;
    if (prestation.isEnCours) return 3;
    if (prestation.isAcceptee) return 2;
    return 0;
  }

  String _clientBanner(Prestation prestation) {
    final name = prestation.prestataire?.nom.trim() ?? '';
    if (prestation.isExpiree) return 'deroulement_expired_title'.tr();
    if (prestation.isAnnulee) {
      if (prestation.annulePar?.toUpperCase() == 'PRESTATAIRE') {
        return 'deroulement_cancelled_by_prestataire_title'.tr();
      }
      return 'deroulement_cancelled_title'.tr();
    }
    if (prestation.isRefusee) return 'deroulement_refused_title'.tr();
    if (prestation.isPayee) return 'deroulement_paid_title'.tr();
    if (prestation.isTerminee) return 'suivi_done'.tr();
    if (prestation.isEnCours && name.isNotEmpty) {
      return 'suivi_arrived'.tr(namedArgs: {'name': name});
    }
    if (prestation.isAcceptee && name.isNotEmpty) {
      return 'suivi_on_the_way'.tr(namedArgs: {'name': name});
    }
    if (name.isEmpty) return 'suivi_title'.tr();
    return 'suivi_sent_to'.tr(namedArgs: {'name': name});
  }

  String _clientPlace(Prestation prestation) {
    final address = (prestation.adresse ?? '').split(',').first.trim();
    if (address.isNotEmpty) return address;
    return (prestation.ville ?? '').trim();
  }

  String _clientWhen(Prestation prestation) {
    final created = prestation.createdAt?.toLocal();
    final place = _clientPlace(prestation);
    String when = '';
    if (created != null) {
      final now = DateTime.now();
      final today =
          created.year == now.year &&
          created.month == now.month &&
          created.day == now.day;
      when = today
          ? 'suivi_requested_today'.tr()
          : 'suivi_requested_on'.tr(
              namedArgs: {
                'date':
                    '${created.day.toString().padLeft(2, '0')}/${created.month.toString().padLeft(2, '0')}',
              },
            );
    }
    if (when.isEmpty) return place;
    if (place.isEmpty) return when;
    return '$when · $place';
  }

  Widget _buildClientSuivi(Prestation prestation) {
    final step = _clientStep(prestation);
    final stopped =
        prestation.isRefusee || prestation.isAnnulee || prestation.isExpiree;
    final name = prestation.prestataire?.nom.trim() ?? '';
    final serviceName = (prestation.service?.libelle ?? '').trim().isNotEmpty
        ? prestation.service!.libelle!.trim()
        : (prestation.typeDeTache ?? '').trim();
    final showPosition = prestation.isAcceptee;
    final showPay =
        prestation.isTerminee && _statusSynced && !_paymentConfirmationPending;
    final showPayWait =
        prestation.isTerminee && !_paymentConfirmationPending && !_statusSynced;
    final canCancel = prestation.isEnAttente || prestation.isAcceptee;

    return Scaffold(
      backgroundColor: _page,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'suivi_title'.tr(),
                      style: const TextStyle(
                        color: _navy,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _goBack,
                    icon: const Icon(Icons.close),
                    color: _navy,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                children: [
                  _clientBannerCard(prestation, stopped: stopped),
                  if (serviceName.isNotEmpty ||
                      _clientWhen(prestation).isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _clientServiceCard(serviceName, _clientWhen(prestation)),
                  ],
                  if (!stopped) ...[
                    const SizedBox(height: 22),
                    _clientTimeline(prestation, step),
                  ],
                  if (showPosition) ...[
                    const SizedBox(height: 18),
                    _clientActionButton(
                      label: 'suivi_see_position'.tr(),
                      background: _navy,
                      onPressed: () => _setClientWatchingPosition(true),
                    ),
                  ],
                  if (showPayWait || _paymentConfirmationPending) ...[
                    const SizedBox(height: 18),
                    const Center(child: CircularProgressIndicator()),
                  ] else if (showPay) ...[
                    const SizedBox(height: 18),
                    _clientActionButton(
                      label: 'suivi_pay'.tr(),
                      background: _green,
                      busy: _backendBusy,
                      onPressed: _backendBusy
                          ? null
                          : () => _onPayerIci(prestation),
                    ),
                  ],
                  if (prestation.isPayee) ...[
                    const SizedBox(height: 16),
                    _PrestationAvisSection(
                      prestation: prestation,
                      isPrestataire: false,
                    ),
                  ],
                  if (name.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _clientProviderCard(prestation),
                  ],
                  if (canCancel) ...[
                    const SizedBox(height: 18),
                    Center(
                      child: TextButton(
                        onPressed: _cancelling
                            ? null
                            : () => _onAnnulerDemande(prestation),
                        child: _cancelling
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                'deroulement_cancel_request'.tr(),
                                style: const TextStyle(
                                  color: _red,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                ),
                              ),
                      ),
                    ),
                  ],
                  if (stopped) ...[
                    const SizedBox(height: 18),
                    _clientActionButton(
                      label: 'deroulement_new_request'.tr(),
                      onPressed: _popToAccueil,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _clientBannerCard(Prestation prestation, {required bool stopped}) {
    final color = stopped ? _red : _greenText;
    final background = stopped ? const Color(0xFFFDECEC) : _greenSoft;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 78),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Icon(
            stopped ? Icons.cancel : Icons.check_circle,
            color: color,
            size: 32,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _clientBanner(prestation),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w700,
                fontSize: 16,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _clientServiceCard(String serviceName, String when) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 82),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (serviceName.isNotEmpty)
            Text(
              serviceName,
              style: const TextStyle(
                color: _navy,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
          if (when.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              when,
              style: const TextStyle(
                color: Color(0xFF8B8EA3),
                fontSize: 15,
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _clientTimeline(Prestation prestation, int step) {
    final titles = [
      'suivi_step_sent'.tr(),
      'suivi_step_accepted'.tr(),
      'suivi_step_route'.tr(),
      'suivi_step_in_progress'.tr(),
      'suivi_step_done'.tr(),
    ];
    final bodies = [
      'suivi_step_sent_body'.tr(),
      'suivi_step_accepted_body'.tr(),
      'suivi_step_route_body'.tr(),
      'suivi_step_in_progress_body'.tr(),
      'suivi_step_done_body'.tr(),
    ];
    return Column(
      children: [
        for (var index = 0; index < titles.length; index++)
          _clientStepRow(
            title: titles[index],
            body: bodies[index],
            reached: index <= step,
            last: index == titles.length - 1,
            lineReached: index < step,
          ),
      ],
    );
  }

  Widget _clientStepRow({
    required String title,
    required String body,
    required bool reached,
    required bool last,
    required bool lineReached,
  }) {
    final color = reached ? _navy : const Color(0xFFC5C8D6);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 30,
            child: Column(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: reached ? _navy : Colors.white,
                    border: Border.all(color: color, width: 2.5),
                  ),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 2,
                      color: lineReached ? _navy : const Color(0xFFD9DCE8),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: reached ? _navy : const Color(0xFF8B8EA3),
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    body,
                    style: const TextStyle(
                      color: Color(0xFF8B8EA3),
                      fontSize: 14,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _clientActionButton({
    required String label,
    required VoidCallback? onPressed,
    Color background = _navy,
    bool busy = false,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: background,
          foregroundColor: Colors.white,
          disabledBackgroundColor: background.withValues(alpha: 0.7),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: busy
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
      ),
    );
  }

  Widget _clientProviderCard(Prestation prestation) {
    final person = prestation.prestataire;
    final name = person?.nom.trim() ?? '';
    final avatar = person?.avatarUrl?.trim();
    return Container(
      constraints: const BoxConstraints(minHeight: 84),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          _clientAvatar(name, avatar),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              name,
              style: const TextStyle(
                color: _navy,
                fontWeight: FontWeight.w800,
                fontSize: 17,
              ),
            ),
          ),
          _clientRoundAction(
            icon: Icons.phone_outlined,
            onTap: () => _onCallPressed(prestation, false),
          ),
          const SizedBox(width: 8),
          _clientRoundAction(
            icon: Icons.chat_bubble_outline,
            onTap: () => _onChatPressed(prestation, false),
          ),
        ],
      ),
    );
  }

  Widget _clientAvatar(String name, String? avatar) {
    if (avatar != null && avatar.isNotEmpty) {
      return CircleAvatar(
        radius: 28,
        backgroundColor: const Color(0xFFE8EAF6),
        backgroundImage: CachedNetworkImageProvider(avatar),
      );
    }
    final parts = name
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    final letters = parts.isEmpty
        ? '?'
        : (parts.length == 1
                  ? parts.first.substring(0, 1)
                  : '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}')
              .toUpperCase();
    return CircleAvatar(
      radius: 28,
      backgroundColor: const Color(0xFFE8EAF6),
      child: Text(
        letters,
        style: const TextStyle(color: _navy, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _clientRoundAction({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Material(
      color: const Color(0xFFF4F5FA),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon, color: _navy, size: 24),
        ),
      ),
    );
  }

  Widget _buildClientPosition(
    Prestation prestation, {
    required LatLng center,
    required Set<Marker> markers,
    required LatLng? from,
    required LatLng? to,
  }) {
    final name = prestation.prestataire?.nom.trim() ?? '';
    final hasPosition = from != null;
    return Scaffold(
      backgroundColor: _page,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => _setClientWatchingPosition(false),
                    icon: const Icon(Icons.chevron_left, size: 30),
                    color: _navy,
                  ),
                  Expanded(
                    child: Text(
                      name.isEmpty
                          ? 'suivi_see_position'.tr()
                          : 'suivi_position_title'.tr(
                              namedArgs: {'name': name},
                            ),
                      style: const TextStyle(
                        color: _navy,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: hasPosition
                  ? _DeroulementMap(
                      center: center,
                      markers: markers,
                      from: from,
                      to: to,
                      // Recalcule l'itinéraire Google ; la caméra reste libre
                      // (pas de suivi auto à chaque mouvement du prestataire).
                      refreshRouteOnMovement: true,
                      followMovingFrom: false,
                      liveTracking: true,
                      // Suivi client = trajet routier → couche trafic active.
                      trafficEnabled: true,
                      onRouteMetrics: (distance, duration) {
                        if (!mounted) return;
                        if (_routeDistanceMeters == distance &&
                            _routeDurationSeconds == duration) {
                          return;
                        }
                        setState(() {
                          _routeDistanceMeters = distance;
                          _routeDurationSeconds = duration;
                        });
                      },
                    )
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'suivi_position_unavailable'.tr(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFF8B8EA3),
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContentForStatut(
    Prestation prestation, {
    LatLng? displayParticulier,
    LatLng? displayPrestataire,
    required ScrollController sheetScrollController,
  }) {
    final user = context.watch<UserProvider>().user;
    final role = user?.role?.toString() ?? '';
    final isPrestataire = role == 'PRESTATAIRE';

    if (isPrestataire) {
      return _buildPrestataireSuiviSheet(
        prestation,
        sheetScrollController: sheetScrollController,
      );
    }

    final isEnAttente = prestation.isEnAttente;
    final isAcceptee = prestation.isAcceptee;
    final isEnCours = prestation.isEnCours;
    final isTerminee = prestation.isTerminee;
    final isPayee = prestation.isPayee;
    final isRefusee = prestation.isRefusee;
    final isAnnulee = prestation.isAnnulee;
    final isExpiree = prestation.isExpiree;
    final isStopped = isRefusee || isAnnulee || isExpiree;

    final accepteVert = !isEnAttente && !isStopped;
    final enCoursVert = isTerminee || isPayee;
    final enCoursOrange = (isAcceptee || isEnCours) && !enCoursVert;
    final enCoursChecked = enCoursVert || enCoursOrange;
    final termineVert = !isEnAttente && (isTerminee || isPayee);
    final showRouteAndSummary = isAcceptee;

    return Column(
      children: [
        _sheetHandle(),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            physics: const ClampingScrollPhysics(),
            children: [
              _buildPrestataireCard(
                prestation,
                isPrestataireView: false,
              ),
              SizedBox(height: SizeConfig.blockSizeVertical * 2),
              _buildStatusRow(
                accepteVert: accepteVert,
                enCoursVert: enCoursVert,
                enCoursOrange: enCoursOrange,
                enCoursChecked: enCoursChecked,
                termineVert: termineVert,
              ),
              SizedBox(height: SizeConfig.blockSizeVertical * 1),
              if (showRouteAndSummary) ...[
                _buildRouteCard(prestation),
                SizedBox(height: SizeConfig.blockSizeVertical * 1),
                _buildSummaryCard(
                  prestation,
                  displayParticulier: displayParticulier,
                  displayPrestataire: displayPrestataire,
                ),
              ],
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: SizeConfig.blockSizeHorizontal * 5,
                  vertical: SizeConfig.blockSizeVertical * 1,
                ),
                child: _buildMessageAndButton(
                  prestation: prestation,
                  isEnAttente: isEnAttente,
                  isAcceptee: isAcceptee,
                  isEnCours: isEnCours,
                  isTerminee: isTerminee,
                  isPayee: isPayee,
                  isRefusee: isRefusee,
                  isAnnulee: isAnnulee,
                  isExpiree: isExpiree,
                  isPrestataire: false,
                  statusSynced: _statusSynced,
                  paymentConfirmationPending: _paymentConfirmationPending,
                ),
              ),
              SizedBox(height: SizeConfig.blockSizeVertical * 3),
            ],
          ),
        ),
        SizedBox(
          height: 0,
          child: ListView(controller: sheetScrollController),
        ),
      ],
    );
  }

  Widget _sheetHandle() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: _onSheetHandleDrag,
      onVerticalDragEnd: _onSheetHandleDragEnd,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(0, 10, 0, 8),
        color: Colors.white,
        child: Center(
          child: Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFD0D3DE),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      ),
    );
  }

  int _prestataireTimelineStep(Prestation p) {
    if (p.isPayee) return 4;
    if (p.isTerminee) return 3;
    if (p.isEnCours) return 2;
    if (p.isAcceptee) return 1;
    return 0;
  }

  String _clientInitials(Prestation p) {
    final a = (p.particulier?.prenom ?? '').trim();
    final b = (p.particulier?.nom ?? '').trim();
    final left = a.isNotEmpty ? a[0] : '';
    final right = b.isNotEmpty ? b[0] : (a.length > 1 ? a[1] : '');
    final value = '$left$right'.toUpperCase();
    return value.isEmpty ? '?' : value;
  }

  String _serviceLabel(Prestation p) {
    final service = (p.service?.libelle ?? '').trim();
    if (service.isNotEmpty) return service;
    if (p.prestations.isNotEmpty) return p.prestations.first.libelle;
    return (p.typeDeTache ?? '').trim();
  }

  String _prestationsLabel(Prestation p) {
    if (p.prestations.isEmpty) return '—';
    return p.prestations.map((e) => e.libelle).where((e) => e.isNotEmpty).join(', ');
  }

  String _demandeWhenLabel(Prestation p) {
    final created = p.createdAt?.toLocal();
    if (created == null) return '—';
    final time = DateFormat.Hm().format(created);
    return 'deroulement_requested_at'.tr(namedArgs: {'time': time});
  }

  String _etaLabel() {
    final secs = _routeDurationSeconds;
    if (secs == null) return 'deroulement_eta_soon'.tr();
    final min = math.max(1, (secs / 60).round());
    return 'deroulement_eta_min'.tr(namedArgs: {'min': '$min'});
  }

  String _firstClientName(Prestation p) {
    final prenom = (p.particulier?.prenom ?? '').trim();
    if (prenom.isNotEmpty) return prenom;
    final full = (p.particulier?.displayName ?? '').trim();
    if (full.isEmpty) return 'presta_client_unknown'.tr();
    return full.split(RegExp(r'\s+')).first;
  }

  Widget _buildPrestataireSuiviSheet(
    Prestation prestation, {
    required ScrollController sheetScrollController,
  }) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final step = _prestataireTimelineStep(prestation);
    final clientName = (prestation.particulier?.displayName ?? '').trim().isEmpty
        ? 'presta_client_unknown'.tr()
        : prestation.particulier!.displayName.trim();
    final service = _serviceLabel(prestation);
    final address = [
      (prestation.adresse ?? '').trim(),
      (prestation.ville ?? '').trim(),
    ].where((e) => e.isNotEmpty).join(', ');
    final cta = _prestataireCta(prestation);
    final showPinnedCta = cta != null && _sheetSize >= _sheetCtaVisibleFrom;

    return Column(
      children: [
        _sheetHandle(),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              showPinnedCta ? 16 : 24 + bottom,
            ),
            physics: const ClampingScrollPhysics(),
            children: [
              _prestataireClientHero(
                prestation: prestation,
                clientName: clientName,
                service: service,
              ),
              const SizedBox(height: 18),
              _prestataireFiveSteps(step),
              const SizedBox(height: 18),
              Text(
                _prestataireHeadline(prestation),
                style: const TextStyle(
                  color: _navy,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _prestataireSubline(prestation),
                style: const TextStyle(
                  color: Color(0xFF8B8EA3),
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 16),
              _detailRow(
                'deroulement_detail_service'.tr(),
                service.isEmpty ? '—' : service,
              ),
              _detailRow(
                'deroulement_detail_request'.tr(),
                _demandeWhenLabel(prestation),
              ),
              _detailRow(
                'deroulement_detail_address'.tr(),
                address.isEmpty ? '—' : address,
              ),
              _detailRow(
                'deroulement_detail_prestations'.tr(),
                _prestationsLabel(prestation),
                isLast: !(prestation.isTerminee || prestation.isPayee),
              ),
              if (prestation.isTerminee || prestation.isPayee)
                _detailRow(
                  'deroulement_detail_amount'.tr(),
                  _money(_computedMontantAPayer(prestation)),
                  isLast: true,
                ),
              if ((prestation.description ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  '« ${prestation.description!.trim()} »',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF8B8EA3),
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    fontStyle: FontStyle.italic,
                    height: 1.35,
                  ),
                ),
              ],
              if (prestation.isPayee) ...[
                const SizedBox(height: 12),
                _PrestationAvisSection(
                  prestation: prestation,
                  isPrestataire: true,
                ),
              ],
              // Si le sheet est réduit, le CTA suit le contenu (plus collé en bas).
              if (cta != null && !showPinnedCta) ...[
                const SizedBox(height: 18),
                cta,
              ],
            ],
          ),
        ),
        if (showPinnedCta)
          Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 10 + bottom),
            child: cta,
          ),
        SizedBox(
          height: 0,
          child: ListView(controller: sheetScrollController),
        ),
      ],
    );
  }

  String _prestataireHeadline(Prestation p) {
    final name = _firstClientName(p);
    if (p.isExpiree) return 'deroulement_expired_title'.tr();
    if (p.isRefusee || p.isAnnulee) {
      return p.isRefusee
          ? 'deroulement_refused_title'.tr()
          : 'deroulement_cancelled_title'.tr();
    }
    if (p.isPayee) return 'deroulement_paid_title'.tr();
    if (p.isTerminee) return 'deroulement_completed_title'.tr();
    if (p.isEnCours) {
      return 'deroulement_working_with'.tr(namedArgs: {'name': name});
    }
    if (p.isAcceptee) {
      return 'deroulement_on_way_to'.tr(namedArgs: {'name': name});
    }
    return 'presta_pending'.tr();
  }

  String _prestataireSubline(Prestation p) {
    if (p.isExpiree) return 'deroulement_expired_body'.tr();
    if (p.isRefusee || p.isAnnulee) return '';
    if (p.isPayee) return 'deroulement_paid_body'.tr();
    if (p.isTerminee) return 'deroulement_completed_client'.tr();
    if (p.isEnCours) return 'deroulement_ongoing_body'.tr();
    if (p.isAcceptee) return _etaLabel();
    return 'deroulement_waiting_body'.tr();
  }

  Widget? _prestataireCta(Prestation prestation) {
    if (prestation.isRefusee ||
        prestation.isAnnulee ||
        prestation.isExpiree ||
        prestation.isPayee) {
      return null;
    }
    if (prestation.isAcceptee) {
      return SizedBox(
        width: double.infinity,
        height: 54,
        child: FilledButton(
          onPressed: _backendBusy
              ? null
              : () => _onArriveADestination(prestation),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFFFC83A),
            foregroundColor: _navy,
            disabledBackgroundColor: const Color(0xFFFFC83A).withValues(
              alpha: 0.65,
            ),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          child: _backendBusy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(
                  'deroulement_arrived_start'.tr(),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
        ),
      );
    }
    if (prestation.isEnCours) {
      return SizedBox(
        width: double.infinity,
        height: 54,
        child: FilledButton(
          onPressed: _backendBusy
              ? null
              : () => _onTerminerPrestation(prestation),
          style: FilledButton.styleFrom(
            backgroundColor: _green,
            foregroundColor: Colors.white,
            disabledBackgroundColor: _green.withValues(alpha: 0.65),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          child: _backendBusy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  'deroulement_finish'.tr(),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
        ),
      );
    }
    if (prestation.isTerminee) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: const Color(0xFFFFC83A),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          'deroulement_waiting_client_payment'.tr(),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: _navy,
            fontWeight: FontWeight.w800,
            fontSize: 15,
            height: 1.3,
          ),
        ),
      );
    }
    return null;
  }

  String _routeChipLabel() {
    final parts = <String>[];
    final meters = _routeDistanceMeters;
    if (meters != null) {
      if (meters < 1000) {
        parts.add('${meters.round()} m');
      } else {
        parts.add(
          '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km',
        );
      }
    }
    final secs = _routeDurationSeconds;
    if (secs != null) {
      parts.add('${math.max(1, (secs / 60).round())} min');
    }
    return parts.join(' · ');
  }

  Widget _prestataireClientHero({
    required Prestation prestation,
    required String clientName,
    required String service,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
      decoration: BoxDecoration(
        color: _navy,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFFD7E8F8),
              shape: BoxShape.circle,
            ),
            child: Text(
              _clientInitials(prestation),
              style: const TextStyle(
                color: _navy,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  clientName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    height: 1.15,
                  ),
                ),
                if (service.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    service,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFB8BDD8),
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      height: 1.2,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          _heroAction(
            color: const Color(0xFFFFC83A),
            icon: Icons.phone_rounded,
            iconColor: _navy,
            onTap: () => _onCallPressed(prestation, true),
          ),
          const SizedBox(width: 8),
          _heroAction(
            color: const Color(0xFF22C55E),
            icon: Icons.chat_bubble_rounded,
            iconColor: Colors.white,
            onTap: () => _onChatPressed(prestation, true),
          ),
        ],
      ),
    );
  }

  Widget _heroAction({
    required Color color,
    required IconData icon,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: color,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, color: iconColor, size: 18),
        ),
      ),
    );
  }

  Widget _prestataireFiveSteps(int currentStep) {
    final steps = <(String, IconData)>[
      ('suivi_step_accepted'.tr(), Icons.check_rounded),
      ('suivi_step_route'.tr(), Icons.directions_car_filled_rounded),
      ('deroulement_in_progress'.tr(), Icons.schedule_rounded),
      ('suivi_step_done'.tr(), Icons.check_rounded),
      ('deroulement_step_paid'.tr(), Icons.receipt_long_rounded),
    ];
    return Row(
      children: [
        for (var i = 0; i < steps.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 3,
                margin: const EdgeInsets.only(bottom: 22),
                color: i <= currentStep ? _green : const Color(0xFFE1E4EE),
              ),
            ),
          _timelineStep(
            label: steps[i].$1,
            icon: steps[i].$2,
            done: i < currentStep,
            current: i == currentStep,
          ),
        ],
      ],
    );
  }

  Widget _timelineStep({
    required String label,
    required IconData icon,
    required bool done,
    required bool current,
  }) {
    final active = done || current;
    final color = active ? _green : const Color(0xFFB0B4C5);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: done || current ? _green : Colors.white,
            shape: BoxShape.circle,
            border: Border.all(
              color: done || current ? _green : const Color(0xFFD5D8E4),
              width: 2,
            ),
          ),
          child: Icon(
            icon,
            size: 16,
            color: done || current ? Colors.white : color,
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          width: 58,
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? _navy : const Color(0xFF8B8EA3),
              fontSize: 11,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _detailRow(String label, String value, {bool isLast = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : const Border(
                bottom: BorderSide(color: Color(0xFFE7E9F2)),
              ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 98,
            child: Text(
              label,
              style: const TextStyle(
                color: Color(0xFF8B8EA3),
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: _navy,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Carte trajet : point de prise en charge + destination (statut Acceptée / En cours).
  Widget _buildRouteCard(Prestation prestation) {
    final destination = prestation.adresse?.isNotEmpty == true
        ? prestation.adresse!
        : (prestation.ville?.isNotEmpty == true
              ? prestation.ville!
              : 'deroulement_place'.tr());

    return Container(
      margin: EdgeInsets.symmetric(
        horizontal: SizeConfig.blockSizeHorizontal * 5,
      ),
      padding: EdgeInsets.symmetric(
        horizontal: SizeConfig.blockSizeHorizontal * 4,
        vertical: SizeConfig.blockSizeVertical * 2,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(SizeConfig.blockSizeHorizontal * 4),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: SizeConfig.blockSizeHorizontal * 6,
                height: SizeConfig.blockSizeHorizontal * 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _red,
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Center(
                  child: Container(
                    width: SizeConfig.blockSizeHorizontal * 2,
                    height: SizeConfig.blockSizeHorizontal * 2,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: 6,
                height: SizeConfig.blockSizeVertical * 4,
                child: CustomPaint(
                  painter: _SolidLinePainter(color: _greyInactive),
                ),
              ),
              Icon(Icons.location_on, color: Colors.blue.shade700, size: 28),
            ],
          ),
          SizedBox(width: SizeConfig.blockSizeHorizontal * 3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: SizeConfig.blockSizeVertical * 0.5),
                Text(
                  prestation.prestataire?.adresse ?? '',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: SizeConfig.fontSize(
                      SizeConfig.blockSizeHorizontal * 3.5,
                    ),
                    color: Colors.black87,
                  ),
                ),
                Text(
                  'deroulement_provider_on_way'.tr(),
                  style: TextStyle(
                    fontSize: SizeConfig.fontSize(
                      SizeConfig.blockSizeHorizontal * 3,
                    ),
                    color: Colors.black54,
                  ),
                ),
                SizedBox(height: SizeConfig.blockSizeVertical * 2.5),
                Text(
                  destination,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: SizeConfig.fontSize(
                      SizeConfig.blockSizeHorizontal * 3.5,
                    ),
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Carte récap : distance prestataire↔particulier, temps estimé, prix (données dynamiques).
  Widget _buildSummaryCard(
    Prestation prestation, {
    LatLng? displayParticulier,
    LatLng? displayPrestataire,
  }) {
    final partLat =
        displayParticulier?.latitude ?? prestation.particulier?.latitude;
    final partLng =
        displayParticulier?.longitude ?? prestation.particulier?.longitude;
    final prestLat =
        displayPrestataire?.latitude ?? prestation.prestataire?.latitude;
    final prestLng =
        displayPrestataire?.longitude ?? prestation.prestataire?.longitude;

    final straightLineDistanceKm =
        (partLat != null &&
            partLng != null &&
            prestLat != null &&
            prestLng != null)
        ? _haversineKm(partLat, partLng, prestLat, prestLng)
        : null;
    final distanceKm = _routeDistanceMeters != null
        ? _routeDistanceMeters! / 1000
        : straightLineDistanceKm;
    final distanceText = distanceKm != null
        ? (distanceKm >= 1
              ? '${distanceKm.toStringAsFixed(1)} km'
              : '${(distanceKm * 1000).round()} m')
        : '—';
    // Utilise la durée routière Google. Le calcul à 25 km/h reste uniquement
    // un repli tant que l'itinéraire initial n'est pas encore disponible.
    final tempsMin = _routeDurationSeconds != null
        ? math.max(1, (_routeDurationSeconds! / 60).round())
        : (distanceKm != null
              ? math.max(1, (distanceKm / 25 * 60).round())
              : null);
    final arrival = tempsMin != null
        ? DateTime.now().add(Duration(minutes: tempsMin))
        : null;
    final arrivalClock = arrival != null
        ? '${arrival.hour.toString().padLeft(2, '0')}:'
              '${arrival.minute.toString().padLeft(2, '0')}'
        : null;
    final durationText = tempsMin == null
        ? null
        : (tempsMin < 60
              ? '$tempsMin min'
              : '${tempsMin ~/ 60} h ${tempsMin % 60} min');
    final tempsText = durationText != null
        ? '$durationText${arrivalClock != null ? ' · $arrivalClock' : ''}'
        : '—';

    final tarif = prestation.montantPrestations;
    final prixText = tarif != null ? AppCurrency.formatFromXof(tarif) : '—';

    return Container(
      margin: EdgeInsets.symmetric(
        horizontal: SizeConfig.blockSizeHorizontal * 5,
      ),
      padding: EdgeInsets.symmetric(
        horizontal: SizeConfig.blockSizeHorizontal * 4,
        vertical: SizeConfig.blockSizeVertical * 2,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(SizeConfig.blockSizeHorizontal * 4),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _summaryItem('deroulement_distance'.tr(), distanceText),
          _summaryItem('deroulement_arrival'.tr(), tempsText),
          _summaryItem('deroulement_price'.tr(), prixText),
        ],
      ),
    );
  }

  /// Distance en km (formule de Haversine) entre deux points lat/lng.
  double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const p = 0.017453292519943295; // pi/180
    final a =
        0.5 -
        math.cos((lat2 - lat1) * p) / 2 +
        math.cos(lat1 * p) *
            math.cos(lat2 * p) *
            (1 - math.cos((lng2 - lng1) * p)) /
            2;
    return 12742 * math.asin(math.sqrt(a)); // 2*R*asin (R=6371 km)
  }

  Widget _summaryItem(String label, String value) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: SizeConfig.fontSize(SizeConfig.blockSizeHorizontal * 3.5),
            color: Colors.black87,
          ),
        ),
        SizedBox(height: SizeConfig.blockSizeVertical * 0.3),
        Text(
          label,
          style: TextStyle(
            fontSize: SizeConfig.fontSize(SizeConfig.blockSizeHorizontal * 2.8),
            color: Colors.black54,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildPrestataireCard(
    Prestation prestation, {
    required bool isPrestataireView,
  }) {
    // Si l'utilisateur est un prestataire, on affiche les infos du particulier (client),
    // sinon on affiche celles du prestataire.
    final nom = isPrestataireView
        ? (prestation.particulier?.displayName ?? '—')
        : (prestation.prestataire?.nom ?? '—');
    final avatarUrl = isPrestataireView
        ? null
        : prestation.prestataire?.avatarUrl;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: SizeConfig.blockSizeHorizontal * 4,
        vertical: SizeConfig.blockSizeVertical * 1.5,
      ),
      decoration: BoxDecoration(color: Utilities().colorBlueDark),
      child: Row(
        children: [
          GestureDetector(
            onTap: _goBack,
            child: Icon(
              Icons.arrow_back_ios,
              color: Colors.white,
              size: SizeConfig.blockSizeHorizontal * 4,
            ),
          ),
          SizedBox(width: SizeConfig.blockSizeHorizontal * 3),
          avatarUrl == null || avatarUrl.toString().isEmpty
              ? CircleAvatar(
                  radius: SizeConfig.blockSizeHorizontal * 8,
                  backgroundColor: Colors.white24,
                  backgroundImage: AssetImage(
                    '${Utilities().imagePath}ouvrier2.jpeg',
                  ),
                )
              : CircleAvatar(
                  radius: SizeConfig.blockSizeHorizontal * 8,
                  backgroundColor: Colors.white24,
                  backgroundImage: CachedNetworkImageProvider(
                    avatarUrl.toString(),
                  ),
                ),
          SizedBox(width: SizeConfig.blockSizeHorizontal * 3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  nom,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: SizeConfig.fontSize(
                      SizeConfig.blockSizeHorizontal * 4,
                    ),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: SizeConfig.blockSizeVertical * 0.3),
                Row(
                  children: [
                    Icon(Icons.star, color: Utilities().colorYellow, size: 16),
                    SizedBox(width: SizeConfig.blockSizeHorizontal * 0.5),
                    Text(
                      '4.9',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: SizeConfig.fontSize(
                          SizeConfig.blockSizeHorizontal * 3.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Material(
            color: Utilities().colorYellow,
            shape: const CircleBorder(),
            child: InkWell(
              onTap: () => _onCallPressed(prestation, isPrestataireView),
              customBorder: const CircleBorder(),
              child: Padding(
                padding: EdgeInsets.all(SizeConfig.blockSizeHorizontal * 2),
                child: const Icon(Icons.phone, color: Colors.white),
              ),
            ),
          ),
          SizedBox(width: SizeConfig.blockSizeHorizontal * 1.5),
          Material(
            color: Colors.green[700]!,
            shape: const CircleBorder(),
            child: InkWell(
              onTap: () {
                _onChatPressed(prestation, isPrestataireView);
              },
              customBorder: const CircleBorder(),
              child: Padding(
                padding: EdgeInsets.all(SizeConfig.blockSizeHorizontal * 2),
                child: const Icon(Icons.chat_bubble, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusRow({
    required bool accepteVert,
    required bool enCoursVert,
    required bool enCoursOrange,
    required bool enCoursChecked,
    required bool termineVert,
  }) {
    Color c1 = accepteVert ? _green : _greyInactive;
    Color c2 = enCoursChecked
        ? (enCoursVert ? _green : _orange)
        : _greyInactive;
    Color c3 = termineVert ? _green : _greyInactive;

    Widget step(String label, Color color, IconData icon) {
      return Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            SizedBox(height: SizeConfig.blockSizeVertical * 0.3),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: SizeConfig.fontSize(
                  SizeConfig.blockSizeHorizontal * 2.8,
                ),
                fontWeight: FontWeight.w500,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return Row(
      children: [
        step('deroulement_accepted'.tr(), c1, Icons.check_circle),
        step('deroulement_in_progress'.tr(), c2, Icons.schedule),
        step('deroulement_paid'.tr(), c3, Icons.check_circle),
      ],
    );
  }

  Widget _buildMessageAndButton({
    required Prestation prestation,
    required bool isEnAttente,
    required bool isAcceptee,
    required bool isEnCours,
    required bool isTerminee,
    required bool isPayee,
    required bool isRefusee,
    required bool isAnnulee,
    bool isExpiree = false,
    required bool isPrestataire,
    required bool statusSynced,
    required bool paymentConfirmationPending,
  }) {
    String title;
    String body;
    Color titleColor = Colors.black87;
    IconData? titleIcon;

    if (isExpiree) {
      title = 'deroulement_expired_title'.tr();
      body = 'deroulement_expired_body'.tr();
      titleColor = _red;
      titleIcon = Icons.timer_off_outlined;
    } else if (isAnnulee) {
      final cancelledBy = prestation.annulePar?.toUpperCase();
      final selfRole = isPrestataire ? 'PRESTATAIRE' : 'PARTICULIER';
      final cancelledBySelf = cancelledBy == null
          ? !isPrestataire
          : cancelledBy == selfRole;
      if (!isPrestataire && cancelledBy == 'PRESTATAIRE') {
        title = 'deroulement_cancelled_by_prestataire_title'.tr();
        body = '';
      } else if (cancelledBySelf) {
        title = 'deroulement_cancelled_title'.tr();
        body = 'deroulement_cancelled_body_client'.tr();
      } else if (cancelledBy == 'PRESTATAIRE') {
        title = 'deroulement_cancelled_by_prestataire_title'.tr();
        body = '';
      } else {
        title = 'deroulement_cancelled_title'.tr();
        body = 'deroulement_cancelled_body_provider'.tr();
      }
      titleColor = _red;
      titleIcon = Icons.cancel;
    } else if (isRefusee) {
      title = 'deroulement_refused_title'.tr();
      body = 'deroulement_refused_body'.tr();
      titleColor = _red;
      titleIcon = Icons.cancel;
    } else if (isEnAttente) {
      title = 'presta_pending'.tr();
      body = 'deroulement_waiting_body'.tr();
    } else if (isAcceptee && isPrestataire) {
      title = '';
      body = '';
    } else if (isEnCours) {
      title = 'deroulement_ongoing_title'.tr();
      body = 'deroulement_ongoing_body'.tr();
    } else if (paymentConfirmationPending && !isPrestataire) {
      title = 'deroulement_completed_title'.tr();
      body = 'Confirmation du paiement en cours…';
    } else if (isTerminee && !statusSynced && !isPrestataire) {
      title = 'deroulement_completed_title'.tr();
      body = '';
    } else if (isTerminee) {
      title = 'deroulement_completed_title'.tr();
      body = isPrestataire
          ? 'deroulement_completed_client'.tr()
          : 'deroulement_completed_you'.tr();
    } else if (isPayee) {
      title = 'deroulement_paid_title'.tr();
      body = 'deroulement_paid_body'.tr();
    } else {
      title = '';
      body = '';
    }

    // Décompte uniquement après arrivée sur place (statut EN_COURS ou prestation clôturée).
    final shouldShowExecutionTimer =
        (isEnCours || isTerminee || isPayee) &&
        !isRefusee &&
        !isAnnulee &&
        !isExpiree &&
        !isEnAttente;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (titleIcon != null) ...[
                Icon(titleIcon, color: titleColor, size: 28),
                SizedBox(width: SizeConfig.blockSizeHorizontal * 1.5),
              ],
              title.isNotEmpty
                  ? Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: SizeConfig.fontSize(
                          SizeConfig.blockSizeHorizontal * 4.2,
                        ),
                        color: titleColor,
                      ),
                      textAlign: TextAlign.center,
                    )
                  : SizedBox.shrink(),
            ],
          ),
        ),
        body.isNotEmpty
            ? SizedBox(height: SizeConfig.blockSizeVertical * 1)
            : SizedBox.shrink(),
        body.isNotEmpty
            ? Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: SizeConfig.blockSizeHorizontal * 2,
                  ),
                  child: Text(
                    body,
                    style: TextStyle(
                      fontSize: SizeConfig.fontSize(
                        SizeConfig.blockSizeHorizontal * 3.5,
                      ),
                      color: (isRefusee || isAnnulee || isExpiree)
                          ? Colors.black87
                          : Colors.black54,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : SizedBox.shrink(),
        if (shouldShowExecutionTimer) ...[
          SizedBox(height: SizeConfig.blockSizeVertical * 1),
          Center(
            child: Text(
              'Durée prestation: ${_formatElapsedExecution(prestation)}',
              style: TextStyle(
                fontSize: SizeConfig.fontSize(
                  SizeConfig.blockSizeHorizontal * 3.5,
                ),
                fontWeight: FontWeight.w600,
                color: Utilities().colorBlueDark,
              ),
            ),
          ),
        ],
        if (isPayee)
          _PrestationAvisSection(
            prestation: prestation,
            isPrestataire: isPrestataire,
          ),
        if (isTerminee && !isPayee && !isPrestataire && statusSynced) ...[
          SizedBox(height: SizeConfig.blockSizeVertical * 1),
          Center(
            child: Text(
              'Montant à payer: ${_money(_computedMontantAPayer(prestation))}',
              style: TextStyle(
                fontSize: SizeConfig.fontSize(
                  SizeConfig.blockSizeHorizontal * 3.6,
                ),
                fontWeight: FontWeight.w700,
                color: Utilities().colorBlueDark,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
        if (isEnAttente || isAcceptee) ...[
          SizedBox(height: SizeConfig.blockSizeVertical * 1.5),
          Center(
            child: SizedBox(
              height: SizeConfig.blockSizeVertical * 6,
              child: OutlinedButton(
                onPressed: _cancelling
                    ? null
                    : () => _onAnnulerDemande(prestation),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _red,
                  side: const BorderSide(color: _red),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      SizeConfig.blockSizeHorizontal * 3,
                    ),
                  ),
                ),
                child: _cancelling
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        'deroulement_cancel_request'.tr(),
                        style: TextStyle(
                          fontSize: SizeConfig.fontSize(
                            SizeConfig.blockSizeHorizontal * 3.8,
                          ),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ),
        ],
        if (isPrestataire && isAcceptee) ...[
          SizedBox(height: SizeConfig.blockSizeVertical * 1),
          Center(
            child: SizedBox(
              height: SizeConfig.blockSizeVertical * 6,
              child: ElevatedButton(
                onPressed: _backendBusy
                    ? null
                    : () => _onArriveADestination(prestation),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: _green.withValues(alpha: 0.7),
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      SizeConfig.blockSizeHorizontal * 3,
                    ),
                  ),
                ),
                child: _backendBusy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'deroulement_arrived'.tr(),
                        style: TextStyle(
                          fontSize: SizeConfig.fontSize(
                            SizeConfig.blockSizeHorizontal * 3.8,
                          ),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ),
        ] else if (isPrestataire && isEnCours) ...[
          SizedBox(height: SizeConfig.blockSizeVertical * 1),
          Center(
            child: SizedBox(
              height: SizeConfig.blockSizeVertical * 6,
              child: ElevatedButton(
                onPressed: _backendBusy
                    ? null
                    : () => _onTerminerPrestation(prestation),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: _green.withValues(alpha: 0.7),
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      SizeConfig.blockSizeHorizontal * 3,
                    ),
                  ),
                ),
                child: _backendBusy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'deroulement_finish'.tr(),
                        style: TextStyle(
                          fontSize: SizeConfig.fontSize(
                            SizeConfig.blockSizeHorizontal * 3.8,
                          ),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ),
        ] else if (isTerminee &&
            !isPayee &&
            !isPrestataire &&
            !statusSynced) ...[
          SizedBox(height: SizeConfig.blockSizeVertical * 2.5),
          Center(
            child: SizedBox(
              height: SizeConfig.blockSizeVertical * 6,
              child: const Center(
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            ),
          ),
        ] else if (paymentConfirmationPending && !isPrestataire) ...[
          SizedBox(height: SizeConfig.blockSizeVertical * 2.5),
          Center(
            child: SizedBox(
              height: SizeConfig.blockSizeVertical * 6,
              child: const Center(
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            ),
          ),
        ] else if (isTerminee &&
            !isPayee &&
            !isPrestataire &&
            statusSynced) ...[
          SizedBox(height: SizeConfig.blockSizeVertical * 2.5),
          Center(
            child: SizedBox(
              height: SizeConfig.blockSizeVertical * 6,
              child: ElevatedButton(
                onPressed: _backendBusy ? null : () => _onPayerIci(prestation),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: _green.withValues(alpha: 0.7),
                  disabledForegroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      SizeConfig.blockSizeHorizontal * 3,
                    ),
                  ),
                ),
                child: _backendBusy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'deroulement_pay_here'.tr(),
                        style: TextStyle(
                          fontSize: SizeConfig.fontSize(
                            SizeConfig.blockSizeHorizontal * 3.8,
                          ),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ),
        ],
        if ((isRefusee || isAnnulee || isExpiree) && !isPrestataire) ...[
          SizedBox(height: SizeConfig.blockSizeVertical * 2.5),
          Center(
            child: SizedBox(
              height: SizeConfig.blockSizeVertical * 6,
              child: ElevatedButton(
                onPressed: _popToAccueil,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _red,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      SizeConfig.blockSizeHorizontal * 3,
                    ),
                  ),
                ),
                child: Text(
                  'deroulement_new_request'.tr(),
                  style: TextStyle(
                    fontSize: SizeConfig.fontSize(
                      SizeConfig.blockSizeHorizontal * 3.8,
                    ),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  void _scheduleAvisAutoPrompt(Prestation prestation) {
    if (_avisAutoPrompted || _avisPromptInFlight) return;
    if (!prestation.isPayee || prestation.avisNote != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_promptAvisIfNeeded(prestation));
    });
  }

  Future<void> _promptAvisIfNeeded(Prestation prestation) async {
    if (_avisAutoPrompted || _avisPromptInFlight) return;
    if (!prestation.isPayee || prestation.avisNote != null) return;
    if (!mounted) return;
    final role =
        context.read<UserProvider>().user?.role?.toString().toUpperCase() ?? '';
    if (role == 'PRESTATAIRE') return;
    // Laisse la navigation / snackbar de paiement se stabiliser.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted || _avisAutoPrompted || _avisPromptInFlight) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _avisPromptInFlight = true;
    _avisAutoPrompted = true;
    try {
      await showPrestationAvisSheet(context, prestation: prestation);
    } finally {
      _avisPromptInFlight = false;
    }
  }

  Future<void> _onPayerIci(Prestation prestation) async {
    if (_backendBusy) return;
    final montant = _computedMontantAPayer(prestation);
    if (montant <= 0) {
      Utilities().showMesage(
        context,
        'error',
        'pay_recap_amount_unavailable'.tr(),
      );
      return;
    }
    final paid = await AppNavigation.pushParticulierPaiement(
      context,
      prestation,
    );
    if (!mounted) return;
    if (paid == true) {
      final token = context.read<UserProvider>().token;
      Prestation current = prestation;
      if (token != null && token.isNotEmpty) {
        final res = await PrestationsController.instance.getPrestationById(
          token,
          prestation.id,
        );
        if (res.success == true && res.data is Map) {
          current = Prestation.fromJson(
            Map<String, dynamic>.from(res.data as Map),
          );
          context.read<PrestationsProvider>().publishPrestation(current);
        }
      }
      if (!mounted) return;
      // Filet : même si le GET n’a pas encore le statut PAYEE, on tente
      // l’auto-prompt dès que le stream / prochain poll confirme.
      await _promptAvisIfNeeded(current);
    }
  }

  DateTime? _durationStart(Prestation p) {
    if (p.startedAt != null) return p.startedAt;
    if (p.isEnCours || p.isTerminee || p.isPayee) {
      return p.acceptedAt ?? p.createdAt;
    }
    return null;
  }

  /// Somme des prestations choisies (aligné backend).
  double _computedMontantAPayer(Prestation p) {
    final work = p.montantPrestations;
    if (work == null || work <= 0) return 0;
    return computePrestationBilling(
      baseWorkFcfa: work,
      serviceId: p.service?.id,
    ).totalToPayFcfa;
  }

  String _money(double value) => AppCurrency.formatFromXof(value);

  String _formatElapsedExecution(Prestation p) {
    final start = _durationStart(p);
    if (start == null) return '00:00:00';
    final isClosed = p.isTerminee ||
        p.isPayee ||
        p.isRefusee ||
        p.isAnnulee ||
        p.isExpiree;
    final end = (isClosed && p.completedAt != null)
        ? p.completedAt!
        : DateTime.now();
    var elapsed = end.difference(start);
    if (elapsed.isNegative) elapsed = Duration.zero;
    final h = elapsed.inHours.toString().padLeft(2, '0');
    final m = (elapsed.inMinutes % 60).toString().padLeft(2, '0');
    final s = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  bool _cancelling = false;
  Prestation? _cancelledPrestation;

  Future<void> _onAnnulerDemande(Prestation prestation) async {
    final isPrestataire =
        context.read<UserProvider>().user?.role?.toString() == 'PRESTATAIRE';
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (ctx) {
        final radius = SizeConfig.blockSizeHorizontal * 4;
        final buttonHeight = SizeConfig.blockSizeVertical * 6;
        return Dialog(
          backgroundColor: Colors.white,
          insetPadding: EdgeInsets.symmetric(
            horizontal: SizeConfig.blockSizeHorizontal * 6,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              SizeConfig.blockSizeHorizontal * 5,
              SizeConfig.blockSizeVertical * 2.4,
              SizeConfig.blockSizeHorizontal * 5,
              SizeConfig.blockSizeVertical * 2.2,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: SizeConfig.blockSizeHorizontal * 14,
                  height: SizeConfig.blockSizeHorizontal * 14,
                  decoration: BoxDecoration(
                    color: _red.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.close_rounded,
                    color: _red,
                    size: SizeConfig.blockSizeHorizontal * 7,
                  ),
                ),
                SizedBox(height: SizeConfig.blockSizeVertical * 1.6),
                Text(
                  'deroulement_cancel_confirm_title'.tr(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: SizeConfig.fontSize(
                      SizeConfig.blockSizeHorizontal * 4.4,
                    ),
                    color: Utilities().colorBlueDark,
                  ),
                ),
                SizedBox(height: SizeConfig.blockSizeVertical * 1),
                Text(
                  (isPrestataire
                          ? 'deroulement_cancel_confirm_body_provider'
                          : 'deroulement_cancel_confirm_body')
                      .tr(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: SizeConfig.fontSize(
                      SizeConfig.blockSizeHorizontal * 3.5,
                    ),
                    height: 1.35,
                    color: Colors.black54,
                  ),
                ),
                SizedBox(height: SizeConfig.blockSizeVertical * 2.4),
                SizedBox(
                  width: double.infinity,
                  height: buttonHeight,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _red,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          SizeConfig.blockSizeHorizontal * 3,
                        ),
                      ),
                    ),
                    child: Text(
                      'deroulement_cancel_confirm'.tr(),
                      style: TextStyle(
                        fontSize: SizeConfig.fontSize(
                          SizeConfig.blockSizeHorizontal * 3.8,
                        ),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                SizedBox(height: SizeConfig.blockSizeVertical * 1.2),
                SizedBox(
                  width: double.infinity,
                  height: buttonHeight,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Utilities().colorBlueDark,
                      side: BorderSide(color: Utilities().colorBlueDark),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          SizeConfig.blockSizeHorizontal * 3,
                        ),
                      ),
                    ),
                    child: Text(
                      'deroulement_cancel_keep'.tr(),
                      style: TextStyle(
                        fontSize: SizeConfig.fontSize(
                          SizeConfig.blockSizeHorizontal * 3.8,
                        ),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (confirmed != true || !mounted) return;

    final token = context.read<UserProvider>().token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'deroulement_session_expired'.tr(),
      );
      return;
    }

    setState(() => _cancelling = true);
    final res = await PrestationsController.instance.annuler(
      token,
      prestation.id,
    );
    if (!mounted) return;
    if (res.success != true) {
      setState(() => _cancelling = false);
      Utilities().showMesage(
        context,
        'error',
        Utilities().userMessage(res.message, 'deroulement_cancel_error'.tr()),
      );
      return;
    }

    final provider = context.read<PrestationsProvider>();
    if (res.data is Map) {
      try {
        final parsed = Prestation.fromJson(
          Map<String, dynamic>.from(res.data as Map),
        );
        final updated = _prestationAnnuleeEnGardantLeDetail(prestation, parsed);
        provider.publishPrestation(updated);
        if (mounted) {
          setState(() {
            _cancelling = false;
            _cancelledPrestation = updated;
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() => _cancelling = false);
          Utilities().showMesage(
            context,
            'error',
            'deroulement_cancel_error'.tr(),
          );
        }
        return;
      }
    } else if (mounted) {
      setState(() => _cancelling = false);
    }
    if (mounted) {
      Utilities().showMesage(context, 'success', 'La prestation a été annulée.');
    }
    await provider.fetchPrestationOnceAndEmit(prestation.id, token);
  }

  Future<void> _onArriveADestination(Prestation prestation) async {
    if (_backendBusy) {
      Utilities().showMesage(context, 'infos', 'Veuillez patienter.');
      return;
    }
    final userProvider = context.read<UserProvider>();
    final token = userProvider.token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'deroulement_session_expired'.tr(),
      );
      return;
    }
    setState(() => _backendBusy = true);
    try {
      final res = await PrestationsController.instance.demarrer(
        token,
        prestation.id,
      );
      if (!mounted) return;
      if (res.success != true) {
        Utilities().showMesage(
          context,
          'error',
          Utilities().userMessage(res.message, 'deroulement_start_error'.tr()),
        );
        return;
      }
      // Stoppe la navigation : le statut passe à EN_COURS.
      setState(() {
        _providerNavigationActive = false;
        _providerNavigationSimulation = false;
      });
      await context.read<PrestationsProvider>().fetchPrestationOnceAndEmit(
        prestation.id,
        token,
      );
      if (!mounted) return;
      Utilities().showMesage(
        context,
        'success',
        'deroulement_now_ongoing'.tr(),
      );
    } finally {
      if (mounted) setState(() => _backendBusy = false);
    }
  }

  Future<void> _onCallPressed(
    Prestation prestation,
    bool isPrestataireView,
  ) async {
    final phone = isPrestataireView
        ? prestation.particulier?.telephone
        : prestation.prestataire?.telephone;
    await PhoneLaunchHelper.call(context, phone);
  }

  Future<void> _onChatPressed(
    Prestation prestation,
    bool isPrestataireView,
  ) async {
    final phone = isPrestataireView
        ? prestation.particulier?.telephone
        : prestation.prestataire?.telephone;
    await PhoneLaunchHelper.sms(context, phone);
  }

  Future<void> _onTerminerPrestation(Prestation prestation) async {
    if (_backendBusy) {
      Utilities().showMesage(context, 'infos', 'Veuillez patienter.');
      return;
    }
    final userProvider = context.read<UserProvider>();
    final token = userProvider.token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'deroulement_session_expired'.tr(),
      );
      return;
    }
    setState(() => _backendBusy = true);
    try {
      final res = await PrestationsController.instance.terminer(
        token,
        prestation.id,
      );
      if (!mounted) return;
      if (res.success != true) {
        Utilities().showMesage(
          context,
          'error',
          Utilities().userMessage(res.message, 'deroulement_finish_error'.tr()),
        );
        return;
      }
      await context.read<PrestationsProvider>().fetchPrestationOnceAndEmit(
        prestation.id,
        token,
      );
      if (!mounted) return;
      Utilities().showMesage(
        context,
        'success',
        'deroulement_marked_completed'.tr(),
      );
    } finally {
      if (mounted) setState(() => _backendBusy = false);
    }
  }

  /// La réponse d'annulation n'a pas les coordonnées. On garde le détail
  /// déjà affiché et on ne change que le statut, pour ne pas recadrer la carte.
  Prestation _prestationAnnuleeEnGardantLeDetail(
    Prestation actuelle,
    Prestation annulee,
  ) {
    return Prestation(
      id: actuelle.id,
      statut: annulee.statut.isNotEmpty ? annulee.statut : 'ANNULEE',
      annulePar: annulee.annulePar ?? actuelle.annulePar,
      typeDeTache: actuelle.typeDeTache,
      description: actuelle.description,
      imageUrl: actuelle.imageUrl,
      budget: actuelle.budget,
      adresse: actuelle.adresse,
      latitude: actuelle.latitude,
      longitude: actuelle.longitude,
      codePostal: actuelle.codePostal,
      ville: actuelle.ville,
      noteParticulier: actuelle.noteParticulier,
      acceptedAt: actuelle.acceptedAt,
      startedAt: actuelle.startedAt,
      completedAt: actuelle.completedAt,
      createdAt: actuelle.createdAt,
      particulier: actuelle.particulier,
      prestataire: actuelle.prestataire,
      service: actuelle.service,
      prestations: actuelle.prestations,
      avisNote: actuelle.avisNote,
      avisCommentaire: actuelle.avisCommentaire,
    );
  }
}

bool _boundsTooSmall(
  double minLat,
  double maxLat,
  double minLng,
  double maxLng,
) {
  return (maxLat - minLat).abs() < 0.00001 && (maxLng - minLng).abs() < 0.00001;
}

class _DeroulementMap extends StatefulWidget {
  final LatLng center;
  final Set<Marker> markers;
  final LatLng? from;
  final LatLng? to;
  final void Function(GoogleMapController controller)? onMapCreated;
  final VoidCallback? onRouteReady;
  final bool refreshRouteOnMovement;
  /// Suit la caméra sur [from] (position live du prestataire).
  final bool followMovingFrom;
  /// Seuils plus courts pour le suivi client temps réel.
  final bool liveTracking;
  /// Couche trafic (voiture). Désactivée à pied / hors suivi route.
  final bool trafficEnabled;
  final void Function(double? distanceMeters, double? durationSeconds)?
  onRouteMetrics;
  final double bottomPadding;

  const _DeroulementMap({
    required this.center,
    required this.markers,
    required this.from,
    required this.to,
    this.onMapCreated,
    this.onRouteReady,
    this.refreshRouteOnMovement = true,
    this.followMovingFrom = false,
    this.liveTracking = false,
    this.trafficEnabled = false,
    this.onRouteMetrics,
    this.bottomPadding = 0,
  });

  @override
  State<_DeroulementMap> createState() => _DeroulementMapState();
}

class _DeroulementMapState extends State<_DeroulementMap> {
  List<LatLng>? _routePoints;
  String? _routeKey;
  DateTime? _lastRouteFetchAt;
  LatLng? _lastFromForFetch;
  LatLng? _lastToForFetch;
  GoogleMapController? _internalMapController;
  Timer? _routeThrottleTimer;
  Timer? _routeRetryTimer;
  Timer? _markerUiTimer;
  int _routeRetryCount = 0;
  bool _routeReadyNotified = false;
  bool _cameraFittedOnce = false;
  static const Duration _routeRetryDelay = Duration(seconds: 8);

  /// Position affichée du prestataire (mise à jour rare — jamais à 60 fps).
  LatLng? _displayFrom;
  /// Marqueurs / polylines figés en state pour éviter les rebuilds parent → tear iOS.
  Set<Marker> _displayedMarkers = const {};
  Set<Polyline> _displayedPolylines = const {};
  DateTime? _lastMarkerUiAt;
  static const Duration _minMarkerUiInterval = Duration(milliseconds: 400);

  Duration get _minRouteFetchInterval => widget.liveTracking
      ? const Duration(seconds: 8)
      : const Duration(seconds: 20);

  double get _minMoveMetersForRouteRefresh =>
      widget.liveTracking ? 40 : 120;

  @override
  void initState() {
    super.initState();
    _displayFrom = widget.from;
    _displayedMarkers = _buildMarkers(_displayFrom);
    _displayedPolylines = _buildPolylines();
    _fetchRouteIfNeeded();
  }

  @override
  void didUpdateWidget(covariant _DeroulementMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bottomPadding != widget.bottomPadding &&
        !widget.liveTracking) {
      unawaited(_fitCameraToRouteOrPoints());
    }
    final fromChanged = oldWidget.from != widget.from;
    final toChanged = oldWidget.to != widget.to;
    if (fromChanged || toChanged) {
      _fetchRouteIfNeeded();
      final nextFrom = widget.from;
      if (nextFrom != null) {
        _queueMarkerUpdate(nextFrom);
      }
      if (widget.followMovingFrom &&
          oldWidget.from != null &&
          nextFrom != null &&
          _distanceMeters(oldWidget.from!, nextFrom) >= 8) {
        unawaited(_followFromCamera());
      }
    } else if (oldWidget.markers != widget.markers && !widget.liveTracking) {
      _commitMapOverlays(force: true);
    }
  }

  void _queueMarkerUpdate(LatLng target) {
    if (!widget.liveTracking) {
      _displayFrom = target;
      _commitMapOverlays(force: true);
      return;
    }
    final now = DateTime.now();
    final last = _lastMarkerUiAt;
    if (last != null && now.difference(last) < _minMarkerUiInterval) {
      // Garde la cible ; applique au prochain créneau pour limiter les rebuilds.
      _displayFrom = target;
      _markerUiTimer?.cancel();
      final wait = _minMarkerUiInterval - now.difference(last);
      _markerUiTimer = Timer(wait, () {
        if (!mounted) return;
        _commitMapOverlays(force: true);
      });
      return;
    }
    _displayFrom = target;
    _commitMapOverlays(force: true);
  }

  void _commitMapOverlays({required bool force}) {
    final nextMarkers = _buildMarkers(_displayFrom);
    final nextLines = _buildPolylines();
    if (!force &&
        nextMarkers == _displayedMarkers &&
        nextLines == _displayedPolylines) {
      return;
    }
    _lastMarkerUiAt = DateTime.now();
    if (!mounted) {
      _displayedMarkers = nextMarkers;
      _displayedPolylines = nextLines;
      return;
    }
    setState(() {
      _displayedMarkers = nextMarkers;
      _displayedPolylines = nextLines;
    });
  }

  Set<Marker> _buildMarkers(LatLng? fromOverride) {
    if (!widget.liveTracking || fromOverride == null) {
      return Set<Marker>.of(widget.markers);
    }
    final out = <Marker>{};
    var hasPrestataire = false;
    for (final m in widget.markers) {
      if (m.markerId.value == 'prestataire') {
        hasPrestataire = true;
        out.add(m.copyWith(positionParam: fromOverride));
      } else {
        out.add(m);
      }
    }
    if (!hasPrestataire) {
      out.add(
        Marker(
          markerId: const MarkerId('prestataire'),
          position: fromOverride,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          anchor: const Offset(0.5, 0.92),
        ),
      );
    }
    return out;
  }

  /// Tracé complet stable (pas de trim à chaque GPS → moins de churn PlatformView).
  Set<Polyline> _buildPolylines() {
    final line = _routePoints;
    if (line == null || line.length < 2) return const {};
    return {
      Polyline(
        polylineId: const PolylineId('route_outline'),
        points: line,
        width: 8,
        color: Colors.white.withValues(alpha: 0.95),
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        jointType: JointType.round,
        patterns: const <PatternItem>[],
      ),
      Polyline(
        polylineId: const PolylineId('main_route'),
        points: line,
        width: 5,
        color: const Color(0xFF020B51),
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        jointType: JointType.round,
        patterns: const <PatternItem>[],
      ),
    };
  }

  Future<void> _followFromCamera() async {
    final controller = _internalMapController;
    final from = _displayFrom ?? widget.from;
    if (controller == null || from == null) return;
    try {
      await controller.animateCamera(CameraUpdate.newLatLng(from));
    } catch (_) {}
  }

  @override
  void dispose() {
    _routeThrottleTimer?.cancel();
    _routeRetryTimer?.cancel();
    _markerUiTimer?.cancel();
    _internalMapController = null;
    super.dispose();
  }

  bool _movedEnoughSinceLastFetch(LatLng from, LatLng to) {
    final prevFrom = _lastFromForFetch;
    final prevTo = _lastToForFetch;
    if (prevFrom == null || prevTo == null) return true;
    final fromMoved = _distanceMeters(prevFrom, from);
    final toMoved = _distanceMeters(prevTo, to);
    return fromMoved >= _minMoveMetersForRouteRefresh ||
        toMoved >= _minMoveMetersForRouteRefresh;
  }

  double _distanceMeters(LatLng a, LatLng b) {
    const earthRadius = 6371000.0;
    final dLat = (b.latitude - a.latitude) * (math.pi / 180);
    final dLng = (b.longitude - a.longitude) * (math.pi / 180);
    final lat1 = a.latitude * (math.pi / 180);
    final lat2 = b.latitude * (math.pi / 180);
    final h =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earthRadius * math.atan2(math.sqrt(h), math.sqrt(1 - h));
  }

  void _notifyRouteReadyOnce() {
    if (_routeReadyNotified) return;
    _routeReadyNotified = true;
    // Différer : appelé depuis initState/didUpdateWidget → setState parent
    // pendant le build ferait planter l'écran.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onRouteReady?.call();
    });
  }

  Future<void> _fetchRouteIfNeeded() async {
    final from = widget.from;
    final to = widget.to;
    if (from == null || to == null) {
      if (_routePoints != null) {
        _routePoints = null;
        _commitMapOverlays(force: true);
      }
      // Afficher l'écran même sans trajet (coords pas encore arrivées / absentes).
      _notifyRouteReadyOnce();
      return;
    }
    // Pour le client, le marqueur du prestataire avance sur le trajet déjà
    // chargé : aucune nouvelle requête Google Routes n'est nécessaire.
    if (!widget.refreshRouteOnMovement && _routePoints != null) {
      _notifyRouteReadyOnce();
      return;
    }
    final key =
        '${from.latitude},${from.longitude};${to.latitude},${to.longitude}';
    if (_routeKey == key && _routePoints != null) {
      _notifyRouteReadyOnce();
      return;
    }
    final keyChanged = _routeKey != key;

    final movedEnough = _movedEnoughSinceLastFetch(from, to);
    final now = DateTime.now();
    final lastAt = _lastRouteFetchAt;
    final canFetchNow =
        lastAt == null || now.difference(lastAt) >= _minRouteFetchInterval;
    if (!keyChanged && !movedEnough && !canFetchNow) return;

    if (!keyChanged && !canFetchNow) {
      final wait = _minRouteFetchInterval - now.difference(lastAt);
      _routeThrottleTimer?.cancel();
      _routeThrottleTimer = Timer(wait, () {
        if (mounted) _fetchRouteIfNeeded();
      });
      return;
    }

    _routeRetryTimer?.cancel();
    _lastRouteFetchAt = now;
    _lastFromForFetch = from;
    _lastToForFetch = to;
    final route = await GoogleRouteService.fetchDrivingRouteDetails(from, to);
    final points = route?.points;
    if (!mounted) return;
    if (points != null && points.length >= 2) {
      _routeRetryCount = 0;
      _routeKey = key;
      _routePoints = points;
      _commitMapOverlays(force: true);
      widget.onRouteMetrics?.call(
        route?.distanceMeters,
        route?.durationSeconds,
      );
      // Suivi live : un seul cadrage initial, puis la caméra ne bouge plus.
      if (!widget.liveTracking || !_cameraFittedOnce) {
        _cameraFittedOnce = true;
        unawaited(_fitCameraToRouteOrPoints());
      }
      _notifyRouteReadyOnce();
      return;
    }
    // Échec Routes API (ex. 403) : lever le loader, retenter en arrière-plan.
    _routeKey = null;
    _routePoints = null;
    _commitMapOverlays(force: true);
    _notifyRouteReadyOnce();
    // Une seule nouvelle tentative automatique : évite une boucle coûteuse
    // lorsque Routes API, le quota ou le réseau reste indisponible.
    if (_routeRetryCount < 1) {
      _routeRetryCount++;
      _routeRetryTimer = Timer(_routeRetryDelay, () {
        if (mounted) _fetchRouteIfNeeded();
      });
    }
  }

  Future<void> _fitCameraToRouteOrPoints() async {
    final controller = _internalMapController;
    if (controller == null) return;
    final line = _routePoints;
    final points = (line != null && line.length >= 2)
        ? line
        : <LatLng>[
            if (widget.from != null) widget.from!,
            if (widget.to != null) widget.to!,
          ];
    if (points.isEmpty) return;
    try {
      var minLat = points.first.latitude;
      var maxLat = points.first.latitude;
      var minLng = points.first.longitude;
      var maxLng = points.first.longitude;
      for (final point in points.skip(1)) {
        minLat = math.min(minLat, point.latitude);
        maxLat = math.max(maxLat, point.latitude);
        minLng = math.min(minLng, point.longitude);
        maxLng = math.max(maxLng, point.longitude);
      }
      final update = _boundsTooSmall(minLat, maxLat, minLng, maxLng)
          ? CameraUpdate.newLatLngZoom(points.first, 14.5)
          : CameraUpdate.newLatLngBounds(
              LatLngBounds(
                southwest: LatLng(minLat, minLng),
                northeast: LatLng(maxLat, maxLng),
              ),
              72,
            );
      // Suivi live : cadrage instantané (évite l'effet brusque d'animate).
      if (widget.liveTracking) {
        await controller.moveCamera(update);
      } else {
        await controller.animateCamera(update);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    // ClipRect + overlays en state : limite le tear iOS des PlatformViews Google.
    return ClipRect(
      child: GoogleMap(
        key: const ValueKey('deroulement_google_map'),
        initialCameraPosition: CameraPosition(target: widget.center, zoom: 15),
        mapType: MapType.normal,
        style: kLightMapStyle,
        padding: EdgeInsets.only(bottom: widget.bottomPadding),
        onMapCreated: (controller) {
          _internalMapController = controller;
          widget.onMapCreated?.call(controller);
          unawaited(_fitCameraToRouteOrPoints());
        },
        markers: _displayedMarkers,
        polylines: _displayedPolylines,
        myLocationButtonEnabled: false,
        zoomControlsEnabled: false,
        mapToolbarEnabled: false,
        compassEnabled: false,
        buildingsEnabled: false,
        indoorViewEnabled: false,
        trafficEnabled: widget.trafficEnabled,
      ),
    );
  }
}

/// Marqueur carte : pastille blanche + icône Material + pointe.
Future<BitmapDescriptor> _buildMapIconMarker({
  required IconData icon,
  required Color accent,
}) async {
  const double width = 96;
  const double height = 112;
  const double circle = 70;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final center = Offset(width / 2, circle / 2 + 6);

  // Ombre
  canvas.drawCircle(
    center.translate(0, 2),
    circle / 2,
    Paint()..color = const Color(0x40000000),
  );

  // Pastille
  canvas.drawCircle(center, circle / 2, Paint()..color = Colors.white);
  canvas.drawCircle(
    center,
    circle / 2 - 1.5,
    Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4,
  );

  // Icône
  final tp = TextPainter(textDirection: ui.TextDirection.ltr)
    ..text = TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontSize: 36,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        color: accent,
      ),
    )
    ..layout();
  tp.paint(
    canvas,
    Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
  );

  // Pointe sous la pastille
  final tipTop = center.dy + circle / 2 - 4;
  final tip = Path()
    ..moveTo(center.dx - 12, tipTop)
    ..lineTo(center.dx + 12, tipTop)
    ..lineTo(center.dx, height - 6)
    ..close();
  canvas.drawPath(tip, Paint()..color = accent);

  final image =
      await recorder.endRecording().toImage(width.toInt(), height.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return BitmapDescriptor.bytes(
    bytes!.buffer.asUint8List(),
    width: 42,
  );
}

/// Peint une ligne verticale continue (itinéraire).
class _SolidLinePainter extends CustomPainter {
  final Color color;

  _SolidLinePainter({this.color = Colors.grey});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      Offset(size.width / 2, 0),
      Offset(size.width / 2, size.height),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _SolidLinePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Affiche l’avis déjà donné, ou un bouton qui ouvre le bottom sheet de notation.
class _PrestationAvisSection extends StatelessWidget {
  const _PrestationAvisSection({
    required this.prestation,
    required this.isPrestataire,
  });

  final Prestation prestation;
  final bool isPrestataire;

  @override
  Widget build(BuildContext context) {
    final existing = prestation.avisNote;
    if (isPrestataire && existing == null) {
      return const SizedBox.shrink();
    }

    // Client pas encore noté → CTA vers le bottom sheet (pas de formulaire inline).
    if (!isPrestataire && existing == null) {
      return Padding(
        padding: EdgeInsets.only(top: SizeConfig.blockSizeVertical * 1.5),
        child: SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: () =>
                showPrestationAvisSheet(context, prestation: prestation),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF6C431),
              foregroundColor: const Color(0xFF020B51),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
            ),
            child: Text(
              'avis_sheet_title'.tr(),
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 16,
              ),
            ),
          ),
        ),
      );
    }

    final note = existing ?? 0;
    final comment = (prestation.avisCommentaire ?? '').trim();

    return Padding(
      padding: EdgeInsets.only(top: SizeConfig.blockSizeVertical * 1.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isPrestataire
                ? 'deroulement_rate_received'.tr()
                : 'deroulement_rate_thanks'.tr(),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: SizeConfig.fontSize(SizeConfig.blockSizeHorizontal * 4),
              color: Utilities().colorBlueDark,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (index) {
              return Icon(
                index < note ? Icons.star_rounded : Icons.star_border_rounded,
                color: const Color(0xFFF6C431),
                size: 28,
              );
            }),
          ),
          if (comment.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              comment,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: SizeConfig.fontSize(
                  SizeConfig.blockSizeHorizontal * 3.4,
                ),
                color: Colors.black87,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
