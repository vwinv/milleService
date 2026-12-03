import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/providers/settings_provider.dart';

class AppLanguageOption {
  final String code;
  final String label;
  final String flag;

  const AppLanguageOption({
    required this.code,
    required this.label,
    required this.flag,
  });
}

const appLanguages = <AppLanguageOption>[
  AppLanguageOption(code: 'fr', label: 'Français', flag: '🇫🇷'),
  AppLanguageOption(code: 'en', label: 'English', flag: '🇬🇧'),
  AppLanguageOption(code: 'ar', label: 'العربية', flag: '🇸🇦'),
  AppLanguageOption(code: 'es', label: 'Español', flag: '🇪🇸'),
  AppLanguageOption(code: 'pt', label: 'Português', flag: '🇵🇹'),
];

const supportedAppLocales = <Locale>[
  Locale('fr'),
  Locale('en'),
  Locale('ar'),
  Locale('es'),
  Locale('pt'),
];

bool isSupportedAppLanguage(String languageCode) {
  return appLanguages.any((language) => language.code == languageCode);
}

String appLanguageLabel(String languageCode) {
  for (final language in appLanguages) {
    if (language.code == languageCode) return language.label;
  }
  return appLanguages.first.label;
}

/// Persiste la langue et aligne EasyLocalization (`.tr()`).
Future<void> applyAppLanguage(
  BuildContext context,
  SettingsProvider settings,
  String languageCode,
) async {
  await settings.setLocaleFromCode(languageCode);
  if (!context.mounted) return;
  final locale = Locale(languageCode);
  if (context.locale.languageCode != locale.languageCode) {
    await context.setLocale(locale);
  }
}

/// Pré-sélection à partir de la langue du téléphone (sans persister).
String deviceLanguagePreselection(Locale deviceLocale) {
  for (final language in appLanguages) {
    if (language.code == deviceLocale.languageCode) return language.code;
  }
  return 'fr';
}
