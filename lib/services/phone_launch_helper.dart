import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:url_launcher/url_launcher.dart';

/// Ouvre l'app Téléphone / Messages du système.
class PhoneLaunchHelper {
  PhoneLaunchHelper._();

  static String? normalizePhone(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.replaceAll(RegExp(r'[^\d+]'), '');
    if (cleaned.isEmpty || cleaned.replaceAll('+', '').isEmpty) return null;
    return cleaned;
  }

  static Future<void> call(BuildContext context, String? rawPhone) {
    return _launch(
      context,
      'tel',
      rawPhone,
      'deroulement_phone_unavailable',
      'deroulement_phone_app_error',
    );
  }

  static Future<void> sms(BuildContext context, String? rawPhone) {
    return _launch(
      context,
      'sms',
      rawPhone,
      'deroulement_phone_unavailable',
      'deroulement_sms_app_error',
    );
  }

  static Future<void> _launch(
    BuildContext context,
    String scheme,
    String? rawPhone,
    String unavailableKey,
    String appErrorKey,
  ) async {
    final phone = normalizePhone(rawPhone);
    if (phone == null) {
      if (context.mounted) {
        Utilities().showMesage(context, 'error', unavailableKey.tr());
      }
      return;
    }

    final candidates = <Uri>[
      Uri(scheme: scheme, path: phone),
      Uri.parse('$scheme:$phone'),
    ];
    const modes = <LaunchMode>[
      LaunchMode.platformDefault,
      LaunchMode.externalApplication,
    ];

    for (final uri in candidates) {
      for (final mode in modes) {
        try {
          if (await launchUrl(uri, mode: mode)) return;
        } catch (_) {}
      }
    }

    if (!context.mounted) return;
    Utilities().showMesage(
      context,
      'error',
      '${appErrorKey.tr()} ($phone)',
    );
  }
}
