import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:milleservices/services/utilities.dart';

class DrivingRoute {
  const DrivingRoute({
    required this.points,
    this.distanceMeters,
    this.durationSeconds,
  });

  final List<LatLng> points;
  final double? distanceMeters;
  final double? durationSeconds;
}

/// Itineraires routiers via le backend (Google Routes API).
class GoogleRouteService {
  GoogleRouteService._();

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 12),
      headers: {'Accept': 'application/json'},
    ),
  );

  static String get _base => Utilities().baseUrl;

  static Future<List<LatLng>?> fetchDrivingRoute(LatLng from, LatLng to) async {
    return (await fetchDrivingRouteDetails(from, to))?.points;
  }

  static Future<DrivingRoute?> fetchDrivingRouteDetails(
    LatLng from,
    LatLng to,
  ) async {
    debugPrint(
      '[ROUTE] Request start from=(${from.latitude},${from.longitude}) to=(${to.latitude},${to.longitude})',
    );
    try {
      final query = {
        'fromLat': from.latitude,
        'fromLng': from.longitude,
        'toLat': to.latitude,
        'toLng': to.longitude,
      };
      Response<dynamic> res;
      try {
        res = await _dio.get<dynamic>(
          '$_base/geocoding/route-details',
          queryParameters: query,
        );
      } on DioException catch (error) {
        if (error.response?.statusCode != 404) rethrow;
        // Permet à la nouvelle app de fonctionner pendant un déploiement
        // progressif si l'ancien backend est encore actif.
        res = await _dio.get<dynamic>(
          '$_base/geocoding/route',
          queryParameters: query,
        );
      }
      debugPrint('[ROUTE] HTTP ${res.statusCode} on route-details');
      final raw = res.data;
      if (raw == null) {
        debugPrint('[ROUTE] Empty response body');
        return null;
      }
      final dynamic payload = raw is Map && raw.containsKey('data')
          ? raw['data']
          : raw;
      // Compatibilité avec l'ancienne API qui renvoyait directement la liste.
      final List<dynamic>? data = payload is List
          ? payload
          : (payload is Map && payload['points'] is List)
          ? payload['points'] as List<dynamic>
          : null;
      if (data == null) {
        debugPrint('[ROUTE] Unexpected payload format');
        return null;
      }
      final out = <LatLng>[];
      for (final c in data) {
        if (c is! Map) continue;
        final rawLat = c['lat'] ?? c['latitude'];
        final rawLng = c['lng'] ?? c['lon'] ?? c['longitude'];
        final lat = rawLat is num
            ? rawLat.toDouble()
            : double.tryParse(rawLat?.toString() ?? '');
        final lng = rawLng is num
            ? rawLng.toDouble()
            : double.tryParse(rawLng?.toString() ?? '');
        if (lat == null || lng == null) continue;
        out.add(LatLng(lat, lng));
      }
      if (out.length < 2) {
        debugPrint(
          '[ROUTE] Parsed route has less than 2 points (${out.length})',
        );
        return null;
      }
      debugPrint('[ROUTE] Parsed route OK with ${out.length} points');
      final distanceMeters = payload is Map
          ? _asDouble(payload['distanceMeters'])
          : null;
      final durationSeconds = payload is Map
          ? _asDouble(payload['durationSeconds'])
          : null;
      return DrivingRoute(
        points: out,
        distanceMeters: distanceMeters,
        durationSeconds: durationSeconds,
      );
    } on DioException catch (e) {
      debugPrint(
        '[ROUTE] DioException type=${e.type} status=${e.response?.statusCode} message=${e.message}',
      );
      if (e.response?.data != null) {
        debugPrint('[ROUTE] Response data: ${e.response?.data}');
      }
      return null;
    } catch (e, st) {
      debugPrint('[ROUTE] Unexpected error: $e');
      debugPrintStack(stackTrace: st);
      return null;
    }
  }

  static double? _asDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }
}
