import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:milleservices/models/prestataire.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/prestatairesProvider.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:milleservices/services/app_map.dart';
import 'package:milleservices/widgets/app_network_image.dart';
import 'package:provider/provider.dart';

const _navy = Color(0xFF020B51);
const _muted = Color(0xFF8B8EA3);
const _green = Color(0xFF285030);
const _greenSoft = Color(0xFFE8F4EC);
const _pinGreen = Color(0xFF289860);
const _gold = Color(0xFFFFC83A);
const _cream = Color(0xFFFFF6DC);
const _line = Color(0xFFE6E8F0);
const _dakar = LatLng(14.7167, -17.4677);

enum _Sort { near, rated, price }

enum _When { today, tomorrow }

class ListPrestataire extends StatefulWidget {
  const ListPrestataire({super.key});

  @override
  State<ListPrestataire> createState() => _ListPrestataireState();
}

class _ListPrestataireState extends State<ListPrestataire> {
  GoogleMapController? _map;
  Set<Marker> _markers = const {};
  String _pinSignature = '';
  String _requestedSignature = '';
  int _pinGeneration = 0;
  BitmapDescriptor? _originIcon;
  _Sort _sort = _Sort.near;
  _When _when = _When.today;
  double _sheet = 0.5;

  @override
  void dispose() {
    _pinGeneration++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PrestatairesProvider>();
    final results = provider.searchResults;
    final signature = results
        .map((p) => '${p.id}:${p.avatarUrl ?? ''}:${p.noteMoyenne}:${p.nbAvis}')
        .join('|');
    if (!provider.searchLoading && signature != _requestedSignature) {
      _requestedSignature = signature;
      final lat = provider.lastSearchLat;
      final lng = provider.lastSearchLng;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _buildPins(results, lat, lng, signature);
      });
    }

    final height = MediaQuery.sizeOf(context).height;
    final center = _cameraCenter(provider);
    final hasSearch =
        provider.lastSearchLat != null && provider.lastSearchLng != null;
    final sorted = _sorted(results, provider);

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      body: Stack(
        children: [
          Positioned.fill(
            child: AppMap(
              center: center,
              zoom: 15.6,
              markers: _markers,
              circles: hasSearch ? {_radiusCircle(center)} : const {},
              polylines: hasSearch ? {_radiusRing(center)} : const {},
              padding: EdgeInsets.only(top: 96, bottom: height * 0.5),
              onMapCreated: (controller) {
                _map = controller;
                _frameRadius(hasSearch ? center : null);
              },
            ),
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            left: 16,
            child: _MapButton(
              icon: Icons.chevron_left,
              onTap: () => Navigator.of(context).maybePop(),
            ),
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            left: 72,
            child: _MapButton(
              icon: Icons.home_outlined,
              onTap: () => _frameRadius(hasSearch ? center : null),
            ),
          ),
          Positioned(
            left: 16,
            bottom: height * _sheet + 12,
            child: Row(
              children: [
                _WhenChip(
                  label: 'search_available'.tr(),
                  selected: _when == _When.today,
                  onTap: () => setState(() => _when = _When.today),
                ),
                const SizedBox(width: 8),
                _WhenChip(
                  label: 'search_tomorrow'.tr(),
                  selected: _when == _When.tomorrow,
                  onTap: () => setState(() => _when = _When.tomorrow),
                ),
              ],
            ),
          ),
          NotificationListener<DraggableScrollableNotification>(
            onNotification: (notification) {
              if ((notification.extent - _sheet).abs() < 0.01) return false;
              setState(() => _sheet = notification.extent);
              return false;
            },
            child: DraggableScrollableSheet(
              initialChildSize: 0.5,
              minChildSize: 0.5,
              maxChildSize: 0.92,
              builder: (context, scrollController) {
                return _Sheet(
                  controller: scrollController,
                  provider: provider,
                  results: sorted,
                  when: _when,
                  sort: _sort,
                  onSort: (value) => setState(() => _sort = value),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  LatLng _cameraCenter(PrestatairesProvider provider) {
    final lat = provider.lastSearchLat;
    final lng = provider.lastSearchLng;
    if (lat != null && lng != null) return LatLng(lat, lng);
    for (final providerResult in provider.searchResults) {
      if (providerResult.latitude != null && providerResult.longitude != null) {
        return LatLng(providerResult.latitude!, providerResult.longitude!);
      }
    }
    return _dakar;
  }

  List<Prestataire> _sorted(
    List<Prestataire> source,
    PrestatairesProvider provider,
  ) {
    double? priceOf(Prestataire item) => item.prixPour(
      provider.selectedCatalogueIds,
      serviceId: provider.lastSearchServiceId,
    );
    final list = List<Prestataire>.from(source);
    switch (_sort) {
      case _Sort.near:
        list.sort((a, b) => a.distanceMetres.compareTo(b.distanceMetres));
      case _Sort.rated:
        list.sort((a, b) {
          final byNote = b.noteMoyenne.compareTo(a.noteMoyenne);
          if (byNote != 0) return byNote;
          return b.nbAvis.compareTo(a.nbAvis);
        });
      case _Sort.price:
        list.sort((a, b) {
          final left = priceOf(a);
          final right = priceOf(b);
          if (left == null && right == null) return 0;
          if (left == null) return 1;
          if (right == null) return -1;
          return left.compareTo(right);
        });
    }
    return list;
  }

  Future<void> _buildPins(
    List<Prestataire> results,
    double? lat,
    double? lng,
    String signature,
  ) async {
    if (signature == _pinSignature && _markers.isNotEmpty) return;
    final generation = ++_pinGeneration;
    final markers = <Marker>{};
    if (lat != null && lng != null) {
      _originIcon ??= await _dotBitmap();
      if (!mounted || generation != _pinGeneration) return;
      markers.add(
        Marker(
          markerId: const MarkerId('search-origin'),
          position: LatLng(lat, lng),
          icon: _originIcon!,
          anchor: const Offset(0.5, 0.5),
          zIndexInt: 1,
        ),
      );
    }

    for (final prestataire in results) {
      if (prestataire.latitude == null || prestataire.longitude == null) {
        continue;
      }
      final photo = await _loadPhoto(prestataire.avatarUrl);
      if (!mounted || generation != _pinGeneration) return;
      final pin = await _providerPin(prestataire, photo);
      if (!mounted || generation != _pinGeneration) return;
      markers.add(
        Marker(
          markerId: MarkerId(prestataire.id),
          position: LatLng(prestataire.latitude!, prestataire.longitude!),
          icon: pin.icon,
          anchor: pin.anchor,
          zIndexInt: 2,
          onTap: () {
            if (!mounted) return;
            AppNavigation.pushPrestataireDetails(context, prestataire);
          },
        ),
      );
    }

    if (!mounted || generation != _pinGeneration) return;
    setState(() {
      _markers = markers;
      _pinSignature = signature;
    });
    await _frameRadius(lat != null && lng != null ? LatLng(lat, lng) : null);
  }

  Future<void> _frameRadius(LatLng? center) async {
    final controller = _map;
    if (controller == null) return;
    if (center == null) return;
    final bounds = _boundsForRadius(center, 680);
    try {
      await controller.animateCamera(CameraUpdate.newLatLngBounds(bounds, 24));
    } catch (_) {
      await controller.animateCamera(CameraUpdate.newLatLngZoom(center, 15.6));
    }
  }
}

const _radiusOrange = Color(0xFFFF9A1F);

Circle _radiusCircle(LatLng center) {
  return Circle(
    circleId: const CircleId('search-500'),
    center: center,
    radius: 500,
    fillColor: const Color(0x33FF9A1F),
    strokeColor: _radiusOrange,
    strokeWidth: 0,
  );
}

Polyline _radiusRing(LatLng center) {
  return Polyline(
    polylineId: const PolylineId('search-500'),
    points: _circlePoints(center, 500),
    color: _radiusOrange,
    width: 3,
    patterns: [PatternItem.dash(18), PatternItem.gap(12)],
  );
}

LatLngBounds _boundsForRadius(LatLng center, double radiusMeters) {
  const earth = 6378137.0;
  final dLat = (radiusMeters / earth) * (180 / math.pi);
  final dLng = dLat / math.cos(center.latitude * math.pi / 180);
  return LatLngBounds(
    southwest: LatLng(center.latitude - dLat, center.longitude - dLng),
    northeast: LatLng(center.latitude + dLat, center.longitude + dLng),
  );
}

List<LatLng> _circlePoints(LatLng center, double radiusMeters) {
  const earth = 6378137.0;
  const steps = 72;
  final lat = center.latitude * math.pi / 180;
  final lng = center.longitude * math.pi / 180;
  final angular = radiusMeters / earth;
  final points = <LatLng>[];
  for (var i = 0; i <= steps; i++) {
    final bearing = 2 * math.pi * i / steps;
    final lat2 = math.asin(
      math.sin(lat) * math.cos(angular) +
          math.cos(lat) * math.sin(angular) * math.cos(bearing),
    );
    final lng2 =
        lng +
        math.atan2(
          math.sin(bearing) * math.sin(angular) * math.cos(lat),
          math.cos(angular) - math.sin(lat) * math.sin(lat2),
        );
    points.add(LatLng(lat2 * 180 / math.pi, lng2 * 180 / math.pi));
  }
  return points;
}

class _Sheet extends StatelessWidget {
  const _Sheet({
    required this.controller,
    required this.provider,
    required this.results,
    required this.when,
    required this.sort,
    required this.onSort,
  });

  final ScrollController controller;
  final PrestatairesProvider provider;
  final List<Prestataire> results;
  final _When when;
  final _Sort sort;
  final ValueChanged<_Sort> onSort;

  @override
  Widget build(BuildContext context) {
    final place = _shortPlace(provider.lastSearchAddress);
    final allVerified =
        results.isNotEmpty &&
        results.every((item) => item.statutVerification == 'VERIFIE');

    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Color(0x14020B51),
            blurRadius: 18,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: ListView(
        controller: controller,
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD9DCE8),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (provider.searchLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator(color: _navy)),
            )
          else if (provider.searchError != null && results.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(
                provider.searchError!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: _navy, fontSize: 15),
              ),
            )
          else ...[
            Text(
              _title(results.length, place),
              style: const TextStyle(
                color: _navy,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.zero,
                children: [
                  _SortChip(
                    label: 'search_sort_near'.tr(),
                    selected: sort == _Sort.near,
                    onTap: () => onSort(_Sort.near),
                  ),
                  const SizedBox(width: 8),
                  _SortChip(
                    label: 'search_sort_rated'.tr(),
                    selected: sort == _Sort.rated,
                    onTap: () => onSort(_Sort.rated),
                  ),
                  const SizedBox(width: 8),
                  _SortChip(
                    label: 'search_sort_price'.tr(),
                    selected: sort == _Sort.price,
                    onTap: () => onSort(_Sort.price),
                  ),
                ],
              ),
            ),
            if (allVerified) ...[
              const SizedBox(height: 14),
              const _VerifiedBanner(),
            ],
            const SizedBox(height: 14),
            if (results.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Text(
                  'list_empty'.tr(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _navy,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            else
              for (final prestataire in results) ...[
                _ProviderCard(
                  prestataire: prestataire,
                  availableLabel: when == _When.today
                      ? 'search_available_today'.tr()
                      : '',
                  price: prestataire.prixPour(
                    provider.selectedCatalogueIds,
                    serviceId: provider.lastSearchServiceId,
                  ),
                ),
                const SizedBox(height: 14),
              ],
          ],
        ],
      ),
    );
  }

  String _title(int count, String place) {
    if (count == 1) {
      return place.isEmpty
          ? 'search_provider_count'.tr()
          : 'search_provider_near'.tr(namedArgs: {'place': place});
    }
    if (place.isEmpty) {
      return 'search_providers_count'.tr(namedArgs: {'count': '$count'});
    }
    return 'search_providers_near'.tr(
      namedArgs: {'count': '$count', 'place': place},
    );
  }
}

class _VerifiedBanner extends StatelessWidget {
  const _VerifiedBanner();

  @override
  Widget build(BuildContext context) {
    final _ = context.locale;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: _greenSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.verified_user, color: _green, size: 18),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'search_verified_title'.tr(),
                    style: const TextStyle(
                      color: _green,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const TextSpan(text: ' '),
                  TextSpan(text: 'search_verified_body'.tr()),
                ],
              ),
              style: const TextStyle(color: _green, fontSize: 13, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.prestataire,
    required this.availableLabel,
    required this.price,
  });

  final Prestataire prestataire;
  final String availableLabel;
  final double? price;

  @override
  Widget build(BuildContext context) {
    final chips = _chips(prestataire);
    final subtitle = _subtitle(prestataire);
    final verified = prestataire.statutVerification == 'VERIFIE';

    final isNew = prestataire.nbAvis == 0 && prestataire.nbMissions == 0;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14020B51),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () =>
              AppNavigation.pushPrestataireDetails(context, prestataire),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 236,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _photo(prestataire),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x73000000), Color(0x00000000)],
                          stops: [0, 0.42],
                        ),
                      ),
                    ),
                    if (availableLabel.isNotEmpty)
                      Positioned(
                        top: 12,
                        left: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: _green,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                availableLabel,
                                style: const TextStyle(
                                  color: _green,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (price != null)
                      Positioned(
                        top: 12,
                        right: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: _navy,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _money(price!),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: prestataire.nom),
                                if (verified)
                                  const WidgetSpan(
                                    alignment: PlaceholderAlignment.middle,
                                    child: Padding(
                                      padding: EdgeInsets.only(left: 4),
                                      child: Icon(
                                        Icons.verified,
                                        color: _navy,
                                        size: 18,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            style: const TextStyle(
                              color: _navy,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (isNew)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: _greenSoft,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'search_new'.tr(),
                              style: const TextStyle(
                                color: _green,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          )
                        else if (prestataire.nbAvis > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: _cream,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star, color: _gold, size: 14),
                                const SizedBox(width: 3),
                                Text(
                                  'search_reviews'.tr(
                                    namedArgs: {
                                      'note': _note(prestataire.noteMoyenne),
                                      'count': '${prestataire.nbAvis}',
                                    },
                                  ),
                                  style: const TextStyle(
                                    color: _navy,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: const TextStyle(color: _muted, fontSize: 14),
                      ),
                    ],
                    if (chips.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final label in chips)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F2F7),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                label,
                                style: const TextStyle(
                                  color: _navy,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    const Divider(height: 1, color: _line),
                    SizedBox(
                      height: 56,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                        if (prestataire.nbMissions > 0) ...[
                          const Icon(Icons.check, size: 16, color: _muted),
                          const SizedBox(width: 4),
                          Text(
                            prestataire.nbMissions == 1
                                ? 'search_mission'.tr()
                                : 'search_missions'.tr(
                                    namedArgs: {
                                      'count': '${prestataire.nbMissions}',
                                    },
                                  ),
                            style: const TextStyle(
                              color: _muted,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const Spacer(),
                        TextButton(
                          onPressed: () => AppNavigation.pushPrestataireDetails(
                            context,
                            prestataire,
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: _navy,
                            padding: const EdgeInsets.only(left: 8),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.compact,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'search_see'.tr(),
                                style: const TextStyle(
                                  color: _navy,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right,
                                color: _navy,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ],
                      ),
                    ),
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

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      elevation: 2,
      shadowColor: const Color(0x33020B51),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 46,
          height: 46,
          child: Icon(icon, color: _navy),
        ),
      ),
    );
  }
}

class _WhenChip extends StatelessWidget {
  const _WhenChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? _greenSoft : const Color(0xFFF1F2F6),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: selected ? _green : const Color(0xFFB7BCCB),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: selected ? _green : _muted,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SortChip extends StatelessWidget {
  const _SortChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? _navy : Colors.white,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: selected ? _navy : _line),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : _navy,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

Widget _photo(Prestataire prestataire) {
  final url = prestataire.avatarUrl?.trim();
  if (url != null && url.isNotEmpty) {
    return AppNetworkImage(
      url: url,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => _initials(prestataire.nom),
    );
  }
  return _initials(prestataire.nom);
}

Widget _initials(String name) {
  return ColoredBox(
    color: const Color(0xFFD9E2F2),
    child: Center(
      child: Text(
        _initialsOf(name),
        style: const TextStyle(
          color: _navy,
          fontSize: 42,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}

String _shortPlace(String? address) {
  final raw = address?.trim() ?? '';
  if (raw.isEmpty) return '';
  return raw.split(',').first.trim();
}

String _subtitle(Prestataire prestataire) {
  final years = prestataire.anneesExperience;
  final parts = <String>[
    if (_shortPlace(prestataire.adresse).isNotEmpty)
      _shortPlace(prestataire.adresse)
    else if (prestataire.zoneAffichage.isNotEmpty)
      prestataire.zoneAffichage.split(',').first.trim(),
    if (_hasKnownDistance(prestataire.distanceMetres))
      _distance(prestataire.distanceMetres),
    if (years != null && years > 0)
      'search_experience_years'.tr(namedArgs: {'count': '$years'}),
  ];
  return parts.where((part) => part.isNotEmpty).join(' · ');
}

bool _hasKnownDistance(int metres) {
  // Ignore les sentinelles backend (ex. Number.MAX_SAFE_INTEGER).
  return metres >= 0 && metres < 10000000;
}

String _distance(int metres) {
  if (metres <= 0) return 'search_same_place'.tr();
  if (metres < 1000) return '$metres m';
  final km = metres / 1000;
  final text = km >= 10
      ? km.toStringAsFixed(0)
      : km.toStringAsFixed(1).replaceAll('.', ',');
  return '$text km';
}

List<String> _chips(Prestataire prestataire) {
  final labels = <String>[];
  for (final service in prestataire.services) {
    final name = service.libelle.trim();
    if (name.isNotEmpty && !labels.contains(name)) labels.add(name);
    for (final offre in service.prestations) {
      final offreName = offre.libelle.trim();
      if (offreName.isNotEmpty && !labels.contains(offreName)) {
        labels.add(offreName);
      }
    }
  }
  if (labels.length > 4) return labels.sublist(0, 4);
  return labels;
}

String _note(double note) =>
    note.toStringAsFixed(note % 1 == 0 ? 0 : 1).replaceAll('.', ',');

String _money(num value) => AppCurrency.formatFromXof(value);

String _initialsOf(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  String letter(String word) => word.substring(0, 1).toUpperCase();
  if (parts.length == 1) return letter(parts.first);
  return '${letter(parts.first)}${letter(parts.last)}';
}

Future<ui.Image?> _loadPhoto(String? url) async {
  final raw = url?.trim() ?? '';
  if (raw.isEmpty) return null;
  try {
    final completer = Completer<ui.Image?>();
    final stream = CachedNetworkImageProvider(raw).resolve(
      const ImageConfiguration(),
    );
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!completer.isCompleted) completer.complete(info.image);
        stream.removeListener(listener);
      },
      onError: (_, _) {
        if (!completer.isCompleted) completer.complete(null);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    Timer(const Duration(seconds: 4), () {
      if (!completer.isCompleted) {
        completer.complete(null);
        stream.removeListener(listener);
      }
    });
    return completer.future;
  } catch (_) {
    return null;
  }
}

Future<BitmapDescriptor> _dotBitmap() async {
  const size = 28.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawCircle(
    const Offset(size / 2, size / 2),
    8,
    Paint()..color = const Color(0xFF2F6BFF),
  );
  canvas.drawCircle(
    const Offset(size / 2, size / 2),
    8,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3,
  );
  final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return BitmapDescriptor.bytes(
    bytes!.buffer.asUint8List(),
    width: size,
  );
}

Future<({BitmapDescriptor icon, Offset anchor})> _providerPin(
  Prestataire prestataire,
  ui.Image? photo,
) async {
  const width = 168.0;
  const circle = 64.0;
  const ring = 4.0;
  final name = prestataire.nom.trim();
  final rating = prestataire.nbAvis > 0 ? _note(prestataire.noteMoyenne) : '';
  final namePainter = TextPainter(
    text: TextSpan(
      text: name,
      style: const TextStyle(
        color: _navy,
        fontSize: 13,
        fontWeight: FontWeight.w800,
      ),
    ),
    textDirection: ui.TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: width - 8);
  TextPainter? ratingPainter;
  if (rating.isNotEmpty) {
    ratingPainter = TextPainter(
      text: TextSpan(
        text: '★ $rating',
        style: const TextStyle(
          color: _navy,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: width - 8);
  }
  final height =
      circle + 16 + namePainter.height + (ratingPainter == null ? 0 : 16);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final center = const Offset(width / 2, circle / 2);
  canvas.drawCircle(center, circle / 2, Paint()..color = Colors.white);
  canvas.save();
  canvas.clipPath(
    Path()..addOval(Rect.fromCircle(center: center, radius: circle / 2 - ring)),
  );
  if (photo != null) {
    paintImage(
      canvas: canvas,
      rect: Rect.fromCircle(center: center, radius: circle / 2 - ring),
      image: photo,
      fit: BoxFit.cover,
    );
  } else {
    canvas.drawCircle(
      center,
      circle / 2 - ring,
      Paint()..color = const Color(0xFFD9E2F2),
    );
    final initials = TextPainter(
      text: TextSpan(
        text: _initialsOf(name),
        style: const TextStyle(
          color: _navy,
          fontSize: 18,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    initials.paint(
      canvas,
      Offset(center.dx - initials.width / 2, center.dy - initials.height / 2),
    );
    initials.dispose();
  }
  canvas.restore();
  canvas.drawCircle(
    center,
    circle / 2 - ring / 2,
    Paint()
      ..color = _pinGreen
      ..style = PaintingStyle.stroke
      ..strokeWidth = ring,
  );
  final tip = Path()
    ..moveTo(center.dx - 7, circle - 8)
    ..lineTo(center.dx + 7, circle - 8)
    ..lineTo(center.dx, circle + 6)
    ..close();
  canvas.drawPath(tip, Paint()..color = _pinGreen);
  namePainter.paint(
    canvas,
    Offset((width - namePainter.width) / 2, circle + 10),
  );
  ratingPainter?.paint(
    canvas,
    Offset((width - ratingPainter.width) / 2, circle + 12 + namePainter.height),
  );
  final image = await recorder.endRecording().toImage(
    width.toInt(),
    height.ceil(),
  );
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  namePainter.dispose();
  ratingPainter?.dispose();
  final bytes = data?.buffer.asUint8List() ?? Uint8List(0);
  return (
    icon: BitmapDescriptor.bytes(bytes, width: width / 2),
    anchor: Offset(0.5, (circle + 6) / height),
  );
}
