import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppCurrencyOption {
  const AppCurrencyOption({
    required this.code,
    required this.label,
    required this.symbol,
  });

  final String code;
  final String label;
  final String symbol;
}

/// Devise métier de l’app.
///
/// Les prix catalogue sont stockés en **XOF (FCFA)**. Le choix utilisateur
/// convertit l’affichage (et Stripe) via les taux admin (`/app/fx-rates`).
class AppCurrency {
  AppCurrency._();

  static const prefKey = 'app_selected_currency';
  static const defaultCode = 'xof';

  /// Défauts (alignés dashboard) si l’API n’est pas joignable.
  static const double defaultXofPerEur = 655.0;
  static const double defaultXofPerUsd = 600.0;
  static const double defaultEurPerUsd = 0.92;

  static double _xofPerEur = defaultXofPerEur;
  static double _xofPerUsd = defaultXofPerUsd;
  static double _eurPerUsd = defaultEurPerUsd;

  static double get xofPerEur => _xofPerEur;
  static double get xofPerUsd => _xofPerUsd;
  static double get eurPerUsd => _eurPerUsd;

  /// Choix exposés dans les paramètres (les deux profils).
  static const selectable = <AppCurrencyOption>[
    AppCurrencyOption(code: 'xof', label: 'Franc (CFA)', symbol: 'FCFA'),
    AppCurrencyOption(code: 'usd', label: 'Dollar (USD)', symbol: '\$'),
    AppCurrencyOption(code: 'eur', label: 'Euro', symbol: '€'),
  ];

  /// Devises acceptées pour Stripe / affichage.
  static const supported = <String>{
    'xof',
    'xaf',
    'eur',
    'usd',
    'gbp',
  };

  /// Devises Stripe sans décimales.
  static const zeroDecimal = <String>{
    'xof',
    'xaf',
    'jpy',
    'krw',
    'vnd',
    'clp',
  };

  static String? _cached;

  static String normalize(String? raw) {
    final code = (raw ?? '').trim().toLowerCase();
    if (code.isEmpty) return defaultCode;
    return supported.contains(code) ? code : defaultCode;
  }

  static bool isZeroDecimal(String code) =>
      zeroDecimal.contains(normalize(code));

  static String symbol(String code) {
    final normalized = normalize(code);
    for (final option in selectable) {
      if (option.code == normalized) return option.symbol;
    }
    switch (normalized) {
      case 'gbp':
        return '£';
      case 'xaf':
        return 'FCFA';
      default:
        return 'FCFA';
    }
  }

  static String label(String code) {
    final normalized = normalize(code);
    for (final option in selectable) {
      if (option.code == normalized) return option.label;
    }
    return selectable.first.label;
  }

  static void applyRates({
    double? xofPerUsd,
    double? xofPerEur,
    double? eurPerUsd,
  }) {
    if (xofPerUsd != null && xofPerUsd > 0) _xofPerUsd = xofPerUsd;
    if (xofPerEur != null && xofPerEur > 0) _xofPerEur = xofPerEur;
    if (eurPerUsd != null && eurPerUsd > 0) _eurPerUsd = eurPerUsd;
  }

  /// Charge les taux depuis le backend (échec soft → défauts).
  static Future<void> refreshRatesFromApi() async {
    try {
      final dio = Dio(
        BaseOptions(
          baseUrl: Utilities().baseUrl,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      final response = await dio.get('/app/fx-rates');
      final data = response.data;
      final payload = () {
        if (data is Map && data['data'] is Map) {
          return Map<String, dynamic>.from(data['data'] as Map);
        }
        if (data is Map) return Map<String, dynamic>.from(data);
        return <String, dynamic>{};
      }();
      final usd = double.tryParse('${payload['xofPerUsd'] ?? ''}');
      final eur = double.tryParse('${payload['xofPerEur'] ?? ''}');
      final cross = double.tryParse('${payload['eurPerUsd'] ?? ''}');
      applyRates(xofPerUsd: usd, xofPerEur: eur, eurPerUsd: cross);
    } catch (e) {
      debugPrint('AppCurrency.refreshRatesFromApi: $e');
    }
  }

  /// Convertit un montant catalogue (toujours en XOF) vers la devise cible.
  static double fromXof(num amountXof, [String? code]) {
    final c = normalize(code ?? currentOrDefault());
    final value = amountXof.toDouble();
    switch (c) {
      case 'eur':
        return value / _xofPerEur;
      case 'usd':
        return value / _xofPerUsd;
      case 'xaf':
      case 'xof':
      default:
        return value;
    }
  }

  /// Convertit un montant saisi dans la devise affichée vers XOF catalogue.
  static double toXof(num amount, [String? code]) {
    final c = normalize(code ?? currentOrDefault());
    final value = amount.toDouble();
    switch (c) {
      case 'eur':
        return value * _xofPerEur;
      case 'usd':
        return value * _xofPerUsd;
      case 'xaf':
      case 'xof':
      default:
        return value;
    }
  }

  /// Affiche un montant catalogue XOF dans la devise choisie.
  static String formatFromXof(
    num amountXof, {
    String? code,
    bool withSymbol = true,
  }) {
    final c = normalize(code ?? currentOrDefault());
    final converted = fromXof(amountXof, c);
    final decimals = isZeroDecimal(c) ? 0 : 2;
    final formatted = _formatNumber(converted, decimals: decimals);
    if (!withSymbol) return formatted;
    return '$formatted ${symbol(c)}';
  }

  static String _formatNumber(double value, {required int decimals}) {
    final negative = value < 0;
    final abs = value.abs();
    String raw;
    if (decimals <= 0) {
      raw = abs.round().toString();
    } else {
      raw = abs.toStringAsFixed(decimals);
    }
    final parts = raw.split('.');
    final intPart = parts[0];
    final buf = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      final fromEnd = intPart.length - i;
      if (i > 0 && fromEnd % 3 == 0) buf.write(' ');
      buf.write(intPart[i]);
    }
    var out = buf.toString();
    if (decimals > 0 && parts.length > 1) {
      out = '$out,${parts[1]}';
    }
    return negative ? '-$out' : out;
  }

  static Future<String> load() async {
    if (_cached != null) return _cached!;
    final prefs = await SharedPreferences.getInstance();
    _cached = normalize(prefs.getString(prefKey));
    return _cached!;
  }

  static String currentOrDefault() => _cached ?? defaultCode;

  static Future<void> set(String code) async {
    final normalized = normalize(code);
    _cached = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefKey, normalized);
  }
}
