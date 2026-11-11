import 'dart:async';
import 'dart:math' as math;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:milleservices/controllers/prestationsController.dart';
import 'package:milleservices/controllers/geocodingController.dart';
import 'package:milleservices/models/prestation.dart';
import 'package:milleservices/models/response.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/prestationsProvider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/device_location_service.dart';
import 'package:milleservices/services/map_style.dart';
import 'package:milleservices/services/google_route_service.dart';
import 'package:milleservices/services/phone_launch_helper.dart';
import 'package:milleservices/services/sizeConfig.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:milleservices/widgets/paiement_soft_pay_sheet.dart';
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

  @override
  void initState() {
    super.initState();
    if (widget.prestation.isPayee) {
      _statusSynced = true;
    }
    final userProvider = context.read<UserProvider>();
    final prestationsProvider = context.read<PrestationsProvider>();
    _prestationsProvider = prestationsProvider;
    // Rafraîchir souvent : la position du prestataire (profil / GPS) est lue côté API à chaque poll.
    prestationsProvider.startListeningPrestation(
      widget.prestation.id,
      userProvider,
      pollInterval: const Duration(seconds: 3),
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
        if (mounted) setState(() {});
      });
      // Filet de sécurité : ne jamais bloquer l'UI si le trajet Google échoue.
      _mapLoadingSafetyTimer = Timer(const Duration(seconds: 4), () {
        if (!mounted || !_mapInitialLoading) return;
        setState(() => _mapInitialLoading = false);
      });
    });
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

  Future<void> _refreshMyGps() async {
    if (!Utilities.useRealtimeLocation) return;
    final ll = await DeviceLocationService.getCurrentLatLngOrNull();
    if (!mounted || ll == null) return;
    setState(() => _deviceLatLng = ll);
    if (!mounted) return;
    final userProvider = context.read<UserProvider>();
    await userProvider.pushMyDeviceLocation(ll.latitude, ll.longitude);
  }

  Future<void> _refreshStoredAddressPositions(Prestation prestation) async {
    if (Utilities.useRealtimeLocation) return;
    final particulierAddress = (prestation.adresse ?? '').trim();
    final prestataireAddress = (prestation.prestataire?.adresse ?? '').trim();
    final key = '$particulierAddress|$prestataireAddress';
    if (_storedAddressKey == key) return;
    _storedAddressKey = key;

    final geocoding = GeocodingController();
    final part = particulierAddress.length >= 3
        ? await geocoding.geocode(particulierAddress)
        : null;
    final prest = prestataireAddress.length >= 3
        ? await geocoding.geocode(prestataireAddress)
        : null;
    if (!mounted || _storedAddressKey != key) return;
    setState(() {
      _storedParticulierLatLng = part != null
          ? LatLng(part.lat, part.lng)
          : null;
      _storedPrestataireLatLng = prest != null
          ? LatLng(prest.lat, prest.lng)
          : null;
    });
  }

  @override
  void dispose() {
    _gpsTimer?.cancel();
    _elapsedUiTimer?.cancel();
    _mapLoadingSafetyTimer?.cancel();
    _prestationsProvider?.stopListeningPrestation(notify: false);
    super.dispose();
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

        final userLat = prestation.particulier?.latitude;
        final userLng = prestation.particulier?.longitude;
        final prestLat = prestation.prestataire?.latitude;
        final prestLng = prestation.prestataire?.longitude;

        final remoteParticulier = (userLat != null && userLng != null)
            ? LatLng(userLat, userLng)
            : null;
        final remotePrestataire = (prestLat != null && prestLng != null)
            ? LatLng(prestLat, prestLng)
            : null;

        /// Particulier : marqueur prestataire = lat/lng du profil prestataire (API), rafraîchis au poll → position live poussée par l’app prestataire.
        /// Prestataire : soi = GPS local ; client = coords particulier (API).
        var displayParticulier = isPrestataireView
            ? (Utilities.useRealtimeLocation
                  ? remoteParticulier
                  : (_storedParticulierLatLng ?? remoteParticulier))
            : (Utilities.useRealtimeLocation
                  ? (_deviceLatLng ?? remoteParticulier)
                  : (_storedParticulierLatLng ?? remoteParticulier));
        final LatLng? displayPrestataire = isPrestataireView
            ? (Utilities.useRealtimeLocation
                  ? (_deviceLatLng ?? remotePrestataire)
                  : (_storedPrestataireLatLng ?? remotePrestataire))
            : (Utilities.useRealtimeLocation
                  ? remotePrestataire
                  : (_storedPrestataireLatLng ?? remotePrestataire));
        if (displayParticulier != null &&
            displayPrestataire != null &&
            _boundsTooSmall(
              displayParticulier.latitude,
              displayPrestataire.latitude,
              displayParticulier.longitude,
              displayPrestataire.longitude,
            )) {
          displayParticulier = LatLng(
            displayParticulier.latitude + 0.0004,
            displayParticulier.longitude + 0.0004,
          );
        }
        _lastDisplayedParticulier = displayParticulier;
        _lastDisplayedPrestataire = displayPrestataire;

        const LatLng defaultCenter = LatLng(14.7167, -17.4677);
        LatLng center;
        if (isPrestataireView && displayPrestataire != null) {
          center = displayPrestataire;
        } else if (!isPrestataireView && displayParticulier != null) {
          center = displayParticulier;
        } else if (displayPrestataire != null) {
          center = displayPrestataire;
        } else if (displayParticulier != null) {
          center = displayParticulier;
        } else {
          center = defaultCenter;
        }

        final markers = <Marker>{};
        if (displayPrestataire != null) {
          markers.add(
            Marker(
              markerId: MarkerId(
                'prest_${displayPrestataire.latitude}_${displayPrestataire.longitude}',
              ),
              position: displayPrestataire,
              icon: BitmapDescriptor.defaultMarkerWithHue(
                BitmapDescriptor.hueAzure,
              ),
              infoWindow: const InfoWindow(title: 'Prestataire'),
            ),
          );
        }
        if (displayParticulier != null) {
          markers.add(
            Marker(
              markerId: MarkerId(
                'part_${displayParticulier.latitude}_'
                '${displayParticulier.longitude}',
              ),
              position: displayParticulier,
              icon: BitmapDescriptor.defaultMarkerWithHue(
                BitmapDescriptor.hueRed,
              ),
              infoWindow: const InfoWindow(title: 'Particulier'),
            ),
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
              appBar: AppBar(
                backgroundColor: Colors.white,
                elevation: 0,
                leadingWidth: 0,
                leading: const SizedBox.shrink(),
                title: Row(
                  children: [
                    Image.asset(
                      '${Utilities().imagePath}logo.png',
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
                  isPrestataireView
                      ? SizedBox.shrink()
                      : IconButton(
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
                    child: _DeroulementMap(
                      center: center,
                      markers: markers,
                      from: displayParticulier,
                      to: displayPrestataire,
                      onMapCreated: (controller) => _mapController = controller,
                      onRouteReady: () {
                        if (!mounted || !_mapInitialLoading) return;
                        setState(() => _mapInitialLoading = false);
                      },
                    ),
                  ),
                  Positioned(
                    right: SizeConfig.blockSizeHorizontal * 4,
                    top: SizeConfig.blockSizeVertical * 10,
                    child: FloatingActionButton.small(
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
                  ),
                  DraggableScrollableSheet(
                    initialChildSize: 0.58,
                    minChildSize: 0.42,
                    maxChildSize: 0.92,
                    snap: true,
                    snapSizes: const [0.42, 0.58, 0.92],
                    builder: (context, scrollController) {
                      return Container(
                        margin: EdgeInsets.symmetric(
                          horizontal: SizeConfig.blockSizeHorizontal * 2.5,
                        ),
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
                          scrollController: scrollController,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            if (_mapInitialLoading)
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

  Widget _buildContentForStatut(
    Prestation prestation, {
    LatLng? displayParticulier,
    LatLng? displayPrestataire,
    ScrollController? scrollController,
  }) {
    final user = context.watch<UserProvider>().user;
    final role = user?.role?.toString() ?? '';
    final isPrestataire = role == 'PRESTATAIRE';
    final isEnAttente = prestation.isEnAttente;
    final isAcceptee = prestation.isAcceptee;
    final isEnCours = prestation.isEnCours;
    final isTerminee = prestation.isTerminee;
    final isPayee = prestation.isPayee;
    final isRefusee = prestation.isRefusee;
    final isAnnulee = prestation.isAnnulee;
    final isStopped = isRefusee || isAnnulee;

    final accepteVert = !isEnAttente && !isStopped;
    // En cours : vert si terminé/payé, orange si accepté/en cours, gris sinon
    final enCoursVert = isTerminee || isPayee;
    final enCoursOrange = (isAcceptee || isEnCours) && !enCoursVert;
    final enCoursChecked = enCoursVert || enCoursOrange;
    // Payé : coché (vert) uniquement si terminé ou payé (jamais en attente)
    final termineVert = !isEnAttente && (isTerminee || isPayee);

    final showRouteAndSummary = isAcceptee;

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            vertical: SizeConfig.blockSizeVertical * 1,
          ),
          decoration: BoxDecoration(
            color: Utilities().colorBlueDark,
          ),
          child: Center(
            child: Container(
              width: SizeConfig.blockSizeHorizontal * 12,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white70,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildPrestataireCard(
                  prestation,
                  isPrestataireView: isPrestataire,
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
                    isPrestataire: isPrestataire,
                    statusSynced: _statusSynced,
                    paymentConfirmationPending: _paymentConfirmationPending,
                  ),
                ),
                SizedBox(height: SizeConfig.blockSizeVertical * 3),
              ],
            ),
          ),
        ),
      ],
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
                  painter: _DashedLinePainter(color: _greyInactive),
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

    final distanceKm =
        (partLat != null &&
            partLng != null &&
            prestLat != null &&
            prestLng != null)
        ? _haversineKm(partLat, partLng, prestLat, prestLng)
        : null;
    final distanceText = distanceKm != null
        ? (distanceKm >= 1
              ? '${distanceKm.toStringAsFixed(1)} km'
              : '${(distanceKm * 1000).round()} m')
        : '—';
    // Temps estimé : ~25 km/h en ville → temps (min) = distance_km / 25 * 60
    final tempsMin = distanceKm != null ? (distanceKm / 25 * 60).round() : null;
    final tempsText = tempsMin != null
        ? (tempsMin < 60 ? '$tempsMin min' : '${tempsMin ~/ 60} h')
        : '—';

    final tarif = prestation.service?.tarifHoraire;
    final prixText = tarif != null ? '${tarif.toStringAsFixed(0)} FCFA' : '—';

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
      decoration: BoxDecoration(
        color: Utilities().colorBlueDark,
      ),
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
    required bool isPrestataire,
    required bool statusSynced,
    required bool paymentConfirmationPending,
  }) {
    String title;
    String body;
    Color titleColor = Colors.black87;
    IconData? titleIcon;

    if (isAnnulee) {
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
                      color: (isRefusee || isAnnulee) ? Colors.black87 : Colors.black54,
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
        ] else if (isTerminee && !isPayee && !isPrestataire && statusSynced) ...[
          SizedBox(height: SizeConfig.blockSizeVertical * 2.5),
          Center(
            child: SizedBox(
              height: SizeConfig.blockSizeVertical * 6,
              child: ElevatedButton(
                onPressed: _backendBusy
                    ? null
                    : () => _onPayerIci(prestation),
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
        if ((isRefusee || isAnnulee) && !isPrestataire) ...[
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

  Future<void> _waitForNextFrame() {
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!completer.isCompleted) completer.complete();
    });
    return completer.future;
  }

  Future<void> _onPayerIci(Prestation prestation) async {
    if (_backendBusy) return;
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
    final montant = _computedMontantAPayer(prestation);
    if (montant <= 0) {
      Utilities().showMesage(
        context,
        'error',
        'Montant de paiement indisponible pour cette prestation.',
      );
      return;
    }
    setState(() => _backendBusy = true);
    try {
      await _waitForNextFrame();
      if (!mounted) return;
      final init = await PrestationsController.instance.initPaydunyaPaiement(
        token,
        prestation.id,
      );
      if (!mounted) return;
      if (init.success != true || init.data is! Map) {
        Utilities().showMesage(
          context,
          'error',
          init.message?.toString().isNotEmpty == true
              ? init.message.toString()
              : 'deroulement_mark_paid_error'.tr(),
        );
        return;
      }
      final initMap = Map<String, dynamic>.from(init.data as Map);
      final invoiceToken = initMap['invoiceToken']?.toString().trim();
      final checkoutUrlFallback = initMap['checkoutUrl']?.toString().trim();
      if (invoiceToken == null || invoiceToken.isEmpty) {
        Utilities().showMesage(
          context,
          'error',
          'Paiement SamirPay indisponible. Réessayez.',
        );
        return;
      }
      // Pendant le bottom sheet, on libère le bouton (le sheet a son propre loading).
      if (mounted) setState(() => _backendBusy = false);
      final user = userProvider.user;
      final ctl = PrestationsController.instance;
      final paid = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: false,
        backgroundColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: PaiementSoftPaySheet.topBorderRadius,
        ),
        builder: (ctx) => PaiementSoftPaySheet(
          invoiceToken: invoiceToken,
          checkoutUrlFallback: checkoutUrlFallback ?? '',
          initialPrenom: user?.prenom?.toString() ?? '',
          initialNom: user?.nom?.toString() ?? '',
          initialTelephone: user?.telephone?.toString() ?? '',
          email: user?.email?.toString(),
          montantLabel: _money(montant),
          onSoftPay:
              ({
                required String method,
                required String prenom,
                required String nom,
                required String telephone,
                String? email,
              }) async {
                switch (method) {
                  case 'wave_sn':
                    return ctl.payWithWaveSn(
                      token: token,
                      prestationId: prestation.id,
                      invoiceToken: invoiceToken,
                      prenom: prenom,
                      nom: nom,
                      telephone: telephone,
                      email: email,
                    );
                  case 'orange_money_sn':
                    return ctl.payWithOrangeMoneySn(
                      token: token,
                      prestationId: prestation.id,
                      invoiceToken: invoiceToken,
                      prenom: prenom,
                      nom: nom,
                      telephone: telephone,
                      email: email,
                    );
                  case 'free_money_sn':
                    return ctl.payWithFreeMoneySn(
                      token: token,
                      prestationId: prestation.id,
                      invoiceToken: invoiceToken,
                      prenom: prenom,
                      nom: nom,
                      telephone: telephone,
                      email: email,
                    );
                  default:
                    return ResponseData(
                      success: false,
                      message: 'Moyen inconnu',
                      data: null,
                      status: 400,
                      emailNotVerified: false,
                    );
                }
              },
        ),
      );
      if (!mounted || paid != true) return;
      setState(() => _paymentConfirmationPending = true);
      Utilities().showMesage(
        context,
        'success',
        'La prestation passera en « payée » après confirmation SamirPay.',
      );
      await _pollPrestationPayeeOrTimeout(
        prestation.id,
        token,
        invoiceToken,
      );
      if (mounted) {
        setState(() => _paymentConfirmationPending = false);
      }
    } finally {
      if (mounted && _backendBusy) {
        setState(() => _backendBusy = false);
      }
    }
  }

  Future<void> _pollPrestationPayeeOrTimeout(
    String prestationId,
    String token,
    String invoiceToken,
  ) async {
    final provider = context.read<PrestationsProvider>();
    for (var i = 0; i < 40; i++) {
      if (i > 0) {
        await Future<void>.delayed(const Duration(seconds: 4));
      }
      if (!mounted) return;

      final sync = await PrestationsController.instance
          .checkPaydunyaInvoicePaid(
        token: token,
        prestationId: prestationId,
        invoiceToken: invoiceToken,
      );
      if (sync.success == true && sync.data is Map) {
        final inner = Map<String, dynamic>.from(sync.data as Map);
        if (inner['paid'] == true) {
          await provider.fetchPrestationOnceAndEmit(prestationId, token);
          if (!mounted) return;
          Utilities().showMesage(
            context,
            'success',
            'deroulement_marked_paid'.tr(),
          );
          return;
        }
      }

      final res = await PrestationsController.instance.getPrestationById(
        token,
        prestationId,
      );
      if (res.success == true && res.data is Map) {
        final p = Prestation.fromJson(
          Map<String, dynamic>.from(res.data as Map),
        );
        if (p.isPayee) {
          await provider.fetchPrestationOnceAndEmit(prestationId, token);
          if (!mounted) return;
          Utilities().showMesage(
            context,
            'success',
            'deroulement_marked_paid'.tr(),
          );
          return;
        }
      }
    }
    if (mounted) {
      await provider.fetchPrestationOnceAndEmit(prestationId, token);
      if (!mounted) return;
      Utilities().showMesage(
        context,
        'error',
        'Paiement non confirmé dans le délai. Réessayez ou actualisez.',
      );
    }
  }

  DateTime? _durationStart(Prestation p) {
    if (p.startedAt != null) return p.startedAt;
    if (p.isEnCours || p.isTerminee || p.isPayee) {
      return p.acceptedAt ?? p.createdAt;
    }
    return null;
  }

  double _executionHours(Prestation p) {
    final start = _durationStart(p);
    if (start == null) return 1.0;
    final isClosed = p.isTerminee || p.isPayee || p.isRefusee || p.isAnnulee;
    final end = (isClosed && p.completedAt != null)
        ? p.completedAt!
        : DateTime.now();
    final minutes = end.difference(start).inMinutes;
    if (minutes <= 0) return 1.0;
    return minutes / 60.0;
  }

  /// Tarif catalogue (FCFA/h) × durée (h) + frais de service + frais de déplacement (aligné backend).
  double _computedMontantAPayer(Prestation p) {
    final tarif = p.service?.tarifHoraire;
    if (tarif == null || tarif <= 0) return 0;
    return computePrestationBilling(
      tarifHoraireFcfa: tarif,
      executionHours: _executionHours(p),
    ).totalToPayFcfa;
  }

  String _money(double value) {
    final n = value.round();
    return '${n.toString()} FCFA';
  }

  String _formatElapsedExecution(Prestation p) {
    final start = _durationStart(p);
    if (start == null) return '00:00:00';
    final isClosed = p.isTerminee || p.isPayee || p.isRefusee || p.isAnnulee;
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
        res.message?.toString().isNotEmpty == true
            ? res.message.toString()
            : 'deroulement_cancel_error'.tr(),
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
        if (mounted) setState(() => _cancelling = false);
      }
    } else if (mounted) {
      setState(() => _cancelling = false);
    }
    await provider.fetchPrestationOnceAndEmit(prestation.id, token);
  }

  Future<void> _onArriveADestination(Prestation prestation) async {
    if (_backendBusy) return;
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
          res.message?.isNotEmpty == true
              ? res.message!
              : 'deroulement_start_error'.tr(),
        );
        return;
      }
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
    if (_backendBusy) return;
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
          res.message?.isNotEmpty == true
              ? res.message!
              : 'deroulement_finish_error'.tr(),
        );
        return;
      }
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
      avisNote: actuelle.avisNote,
      avisCommentaire: actuelle.avisCommentaire,
    );
  }

}

bool _boundsTooSmall(double minLat, double maxLat, double minLng, double maxLng) {
  return (maxLat - minLat).abs() < 0.00001 && (maxLng - minLng).abs() < 0.00001;
}

class _DeroulementMap extends StatefulWidget {
  final LatLng center;
  final Set<Marker> markers;
  final LatLng? from;
  final LatLng? to;
  final void Function(GoogleMapController controller)? onMapCreated;
  final VoidCallback? onRouteReady;

  const _DeroulementMap({
    required this.center,
    required this.markers,
    required this.from,
    required this.to,
    this.onMapCreated,
    this.onRouteReady,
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
  bool _routeReadyNotified = false;
  static const Duration _minRouteFetchInterval = Duration(seconds: 20);
  static const Duration _routeRetryDelay = Duration(seconds: 8);
  static const double _minMoveMetersForRouteRefresh = 120;

  @override
  void initState() {
    super.initState();
    _fetchRouteIfNeeded();
  }

  @override
  void didUpdateWidget(covariant _DeroulementMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.from != widget.from || oldWidget.to != widget.to) {
      _fetchRouteIfNeeded();
    }
  }

  @override
  void dispose() {
    _routeThrottleTimer?.cancel();
    _routeRetryTimer?.cancel();
    _internalMapController?.dispose();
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
      if (_routePoints != null && mounted) {
        setState(() => _routePoints = null);
      }
      // Afficher l'écran même sans trajet (coords pas encore arrivées / absentes).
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

    if (!keyChanged && !canFetchNow && lastAt != null) {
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
    final points = await GoogleRouteService.fetchDrivingRoute(from, to);
    if (!mounted) return;
    if (points != null && points.length >= 2) {
      _routeKey = key;
      setState(() => _routePoints = points);
      _fitCameraToRouteOrPoints();
      _notifyRouteReadyOnce();
      return;
    }
    // Échec Routes API (ex. 403) : lever le loader, retenter en arrière-plan.
    _routeKey = null;
    setState(() => _routePoints = null);
    _notifyRouteReadyOnce();
    _routeRetryTimer = Timer(_routeRetryDelay, () {
      if (mounted) _fetchRouteIfNeeded();
    });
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
      await controller.animateCamera(
        CameraUpdate.newLatLngZoom(points.first, 15),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    List<LatLng>? line = _routePoints;
    if (line != null &&
        line.length >= 2 &&
        widget.from != null &&
        widget.to != null) {
      // Assure un raccord visuel exact aux marqueurs source/destination.
      line = <LatLng>[widget.from!, ...line, widget.to!];
    }
    final polylines = <Polyline>{};
    if (line != null && line.length >= 2) {
      polylines.add(
        Polyline(
          polylineId: const PolylineId('main_route'),
          points: line,
          width: 5,
          color: _routePoints != null ? Colors.blue : Colors.red,
        ),
      );
    }

    return GoogleMap(
      initialCameraPosition: CameraPosition(target: widget.center, zoom: 15),
      style: kGrayMapStyle,
      onMapCreated: (controller) {
        _internalMapController = controller;
        widget.onMapCreated?.call(controller);
      },
      markers: widget.markers,
      polylines: polylines,
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
    );
  }
}

/// Peint une ligne verticale en pointillés.
class _DashedLinePainter extends CustomPainter {
  final Color color;

  _DashedLinePainter({this.color = Colors.grey});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    const dashHeight = 4.0;
    const gap = 3.0;
    double y = 0;
    while (y < size.height) {
      canvas.drawLine(
        Offset(size.width / 2, y),
        Offset(size.width / 2, y + dashHeight),
        paint,
      );
      y += dashHeight + gap;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PrestationAvisSection extends StatefulWidget {
  const _PrestationAvisSection({
    required this.prestation,
    required this.isPrestataire,
  });

  final Prestation prestation;
  final bool isPrestataire;

  @override
  State<_PrestationAvisSection> createState() => _PrestationAvisSectionState();
}

class _PrestationAvisSectionState extends State<_PrestationAvisSection> {
  late int _note;
  late final TextEditingController _commentaire;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _note = widget.prestation.avisNote ?? 0;
    _commentaire = TextEditingController(
      text: widget.prestation.avisCommentaire ?? '',
    );
  }

  @override
  void didUpdateWidget(covariant _PrestationAvisSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.prestation.avisNote != oldWidget.prestation.avisNote &&
        widget.prestation.avisNote != null) {
      _note = widget.prestation.avisNote!;
    }
  }

  @override
  void dispose() {
    _commentaire.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_note < 1 || _note > 5) {
      Utilities().showMesage(context, 'error', 'deroulement_rate_pick'.tr());
      return;
    }
    final token = context.read<UserProvider>().token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'deroulement_session_expired'.tr(),
      );
      return;
    }
    setState(() => _submitting = true);
    final res = await PrestationsController.instance.noterPrestation(
      token,
      widget.prestation.id,
      note: _note,
      commentaire: _commentaire.text,
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (res.success != true) {
      Utilities().showMesage(
        context,
        'error',
        res.message?.toString().isNotEmpty == true
            ? res.message.toString()
            : 'deroulement_rate_error'.tr(),
      );
      return;
    }
    await context.read<PrestationsProvider>().fetchPrestationOnceAndEmit(
      widget.prestation.id,
      token,
    );
    if (!mounted) return;
    Utilities().showMesage(context, 'success', 'deroulement_rate_success'.tr());
  }

  Widget _stars({required bool interactive}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(5, (index) {
        final filled = index < _note;
        final icon = Icon(
          filled ? Icons.star : Icons.star_border,
          color: const Color(0xFFFFB300),
          size: 32,
        );
        if (!interactive) return icon;
        return IconButton(
          onPressed: _submitting ? null : () => setState(() => _note = index + 1),
          icon: icon,
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.prestation.avisNote;
    final readOnly = widget.isPrestataire || existing != null;
    if (widget.isPrestataire && existing == null) {
      return const SizedBox.shrink();
    }

    final comment = (widget.prestation.avisCommentaire ?? '').trim();

    return Padding(
      padding: EdgeInsets.only(top: SizeConfig.blockSizeVertical * 1.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.isPrestataire
                ? 'deroulement_rate_received'.tr()
                : (existing != null
                      ? 'deroulement_rate_thanks'.tr()
                      : 'deroulement_rate_title'.tr()),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: SizeConfig.fontSize(SizeConfig.blockSizeHorizontal * 4),
              color: Utilities().colorBlueDark,
            ),
          ),
          if (!readOnly) ...[
            SizedBox(height: SizeConfig.blockSizeVertical * 0.5),
            Text(
              'deroulement_rate_hint'.tr(),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: SizeConfig.fontSize(
                  SizeConfig.blockSizeHorizontal * 3.2,
                ),
                color: Colors.black54,
              ),
            ),
          ],
          _stars(interactive: !readOnly),
          if (readOnly && comment.isNotEmpty)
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
          if (!readOnly) ...[
            SizedBox(height: SizeConfig.blockSizeVertical * 1),
            TextField(
              controller: _commentaire,
              minLines: 2,
              maxLines: 4,
              maxLength: 2000,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: 'deroulement_rate_comment_label'.tr(),
                hintText: 'deroulement_rate_comment_hint'.tr(),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            SizedBox(height: SizeConfig.blockSizeVertical * 1),
            SizedBox(
              height: SizeConfig.blockSizeVertical * 6,
              child: ElevatedButton(
                onPressed: _submitting ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Utilities().colorBlueDark,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      SizeConfig.blockSizeHorizontal * 3,
                    ),
                  ),
                ),
                child: _submitting
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'deroulement_rate_submit'.tr(),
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
        ],
      ),
    );
  }
}
