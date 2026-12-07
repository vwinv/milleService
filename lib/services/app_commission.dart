import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:milleservices/services/utilities.dart';

/// Taux de commission plateforme (fraction 0–1).
///
/// Source admin : `GET /app/commission-settings`
/// (taux global + overrides optionnels par métier).
class AppCommission {
  AppCommission._();

  static const double defaultRate = 0.35;

  static double _defaultRate = defaultRate;
  static final Map<String, double> _byServiceId = {};

  static double get globalRate => _defaultRate;

  static void apply({
    double? defaultRate,
    Map<String, double>? byServiceId,
  }) {
    if (defaultRate != null && defaultRate >= 0 && defaultRate <= 1) {
      _defaultRate = defaultRate;
    }
    if (byServiceId != null) {
      _byServiceId
        ..clear()
        ..addAll(byServiceId);
    }
  }

  /// Taux effectif pour un métier (override ou global).
  static double rateForService(String? serviceId) {
    if (serviceId != null && serviceId.isNotEmpty) {
      final override = _byServiceId[serviceId];
      if (override != null) return override;
    }
    return _defaultRate;
  }

  static Future<void> refreshFromApi() async {
    try {
      final dio = Dio(
        BaseOptions(
          baseUrl: Utilities().baseUrl,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      final response = await dio.get('/app/commission-settings');
      final data = response.data;
      final payload = () {
        if (data is Map && data['data'] is Map) {
          return Map<String, dynamic>.from(data['data'] as Map);
        }
        if (data is Map) return Map<String, dynamic>.from(data);
        return <String, dynamic>{};
      }();

      final rate = double.tryParse('${payload['defaultRate'] ?? ''}');
      final rawMap = payload['byServiceId'];
      final byService = <String, double>{};
      if (rawMap is Map) {
        rawMap.forEach((key, value) {
          final id = '$key'.trim();
          final n = double.tryParse('$value');
          if (id.isEmpty || n == null || n < 0 || n > 1) return;
          byService[id] = n;
        });
      }
      apply(defaultRate: rate, byServiceId: byService);
    } catch (e) {
      debugPrint('AppCommission.refreshFromApi: $e');
    }
  }
}
