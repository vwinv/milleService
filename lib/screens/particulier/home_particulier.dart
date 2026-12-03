import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';
import 'package:milleservices/providers/prestatairesProvider.dart';
import 'package:milleservices/providers/prestationsProvider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/screens/particulier/client_home_page.dart';
import 'package:milleservices/controllers/geocodingController.dart';
import 'package:milleservices/services/location_permission_gate.dart';
import 'package:milleservices/services/utilities.dart';

class HomeParticulier extends StatefulWidget {
  const HomeParticulier({super.key});

  @override
  State<HomeParticulier> createState() => _HomeParticulierState();
}

class _HomeParticulierState extends State<HomeParticulier> {
  bool _bootstrapStarted = false;
  Timer? _activePrestationTimer;

  @override
  void initState() {
    super.initState();
    _activePrestationTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) unawaited(_refreshActivePrestation());
    });
  }

  @override
  void dispose() {
    _activePrestationTimer?.cancel();
    super.dispose();
  }

  Future<LatLng?> _resolveLocationForFavoris(UserProvider userProvider) async {
    if (!Utilities.useRealtimeLocation) {
      final adresse = userProvider.user?.adresse?.toString().trim() ?? '';
      if (adresse.length >= 3) {
        final geo = await GeocodingController().geocode(adresse);
        if (geo != null) return LatLng(geo.lat, geo.lng);
      }
      return null;
    }

    final device = await LocationPermissionGate.getCurrentLatLng(
      context: context,
      role: AppLocationRole.particulier,
    );
    if (device != null) return device;

    final u = userProvider.user;
    if (u?.latitude != null && u?.longitude != null) {
      return LatLng(
        (u!.latitude as num).toDouble(),
        (u.longitude as num).toDouble(),
      );
    }

    final adresse = u?.adresse?.toString().trim() ?? '';
    if (adresse.length >= 3) {
      final geo = await GeocodingController().geocode(adresse);
      if (geo != null) return LatLng(geo.lat, geo.lng);
    }
    return null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_bootstrapStarted) return;
    _bootstrapStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_bootstrap());
      unawaited(_refreshActivePrestation());
    });
  }

  Future<void> _bootstrap() async {
    if (!mounted) return;
    final userProvider = context.read<UserProvider>();
    final services = context.read<PrestatairesProvider>();
    unawaited(services.loadServicesIfNeeded());
    unawaited(services.loadPopularServices());
    unawaited(services.loadRecentProviders());
    final resolved = await _resolveLocationForFavoris(userProvider);
    if (!mounted) return;
    await services.loadFavoris(
      lat: resolved?.latitude,
      lng: resolved?.longitude,
      userProvider: userProvider,
    );
    if (Utilities.useRealtimeLocation && resolved != null && mounted) {
      unawaited(
        userProvider.pushMyDeviceLocation(
          resolved.latitude,
          resolved.longitude,
        ),
      );
    }
  }

  Future<void> _refreshActivePrestation() async {
    if (!mounted) return;
    final userProvider = context.read<UserProvider>();
    if (!userProvider.isAuthenticated || userProvider.user == null) return;
    await context.read<PrestationsProvider>().loadMyPrestations(userProvider);
  }

  @override
  Widget build(BuildContext context) => const ClientHomePage();
}
