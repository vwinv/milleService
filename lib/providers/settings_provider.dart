import 'package:flutter/material.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Clé SharedPreferences partagée avec [main] pour démarrer EasyLocalization au bon locale.
const String kAppSelectedLocalePrefKey = 'selected_locale';
const String kGuestOnboardingDonePrefKey = 'guest_onboarding_done';
const String kAccountProfilePrefKey = 'account_profile';
const String kAccountProfileParticulier = 'particulier';
const String kAccountProfilePrestataire = 'prestataire';

class SettingsProvider extends ChangeNotifier {
  Locale? _locale;
  bool _loaded = false;
  bool _guestOnboardingDone = false;
  String? _accountProfile;
  String _currencyCode = AppCurrency.defaultCode;
  bool _currencyChosen = false;

  Locale? get locale => _locale;
  bool get isLoaded => _loaded;
  bool get guestOnboardingDone => _guestOnboardingDone;

  /// Profil choisi une fois : `particulier` ou `prestataire`.
  String? get accountProfile => _accountProfile;

  /// Langue choisie par l'utilisateur, ou null = langue du système.
  Locale? get selectedLocale => _locale;

  /// Devise d'affichage / Stripe (xof, usd, eur).
  String get currencyCode => _currencyCode;

  /// True si l'utilisateur a déjà validé un choix de devise (1er lancement).
  bool get hasChosenCurrency => _currencyChosen;

  SettingsProvider() {
    _loadLocale();
  }

  Future<void> _loadLocale() async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(kAppSelectedLocalePrefKey);
    if (code != null && _isSupportedLanguage(code)) {
      _locale = Locale(code);
    } else {
      _locale = null;
      if (code != null && code.isNotEmpty) {
        await prefs.remove(kAppSelectedLocalePrefKey);
      }
    }
    _guestOnboardingDone = prefs.getBool(kGuestOnboardingDonePrefKey) ?? false;
    final profile = prefs.getString(kAccountProfilePrefKey);
    _accountProfile = profile == kAccountProfileParticulier ||
            profile == kAccountProfilePrestataire
        ? profile
        : null;
    _currencyCode = await AppCurrency.load();
    _currencyChosen = prefs.containsKey(AppCurrency.prefKey);
    _loaded = true;
    notifyListeners();
  }

  Future<void> setCurrencyCode(String code) async {
    final normalized = AppCurrency.normalize(code);
    if (_currencyChosen && _currencyCode == normalized) return;
    await AppCurrency.set(normalized);
    _currencyCode = normalized;
    _currencyChosen = true;
    notifyListeners();
  }

  /// Mémorise le parcours particulier (après connexion / inscription).
  Future<void> markGuestOnboardingDone() async {
    if (_guestOnboardingDone) return;
    _guestOnboardingDone = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kGuestOnboardingDonePrefKey, true);
    if (_loaded) {
      notifyListeners();
    }
  }

  /// Réinitialise le parcours invité (ex. déconnexion).
  Future<void> clearGuestOnboardingDone() async {
    if (!_guestOnboardingDone) {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(kGuestOnboardingDonePrefKey) ?? false)) return;
    }
    _guestOnboardingDone = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kGuestOnboardingDonePrefKey);
    if (_loaded) {
      notifyListeners();
    }
  }

  /// Enregistre le profil une seule fois.
  /// [replace] sert à l'aligner sur le rôle du compte connecté.
  Future<void> setAccountProfile(String profile, {bool replace = false}) async {
    if (profile != kAccountProfileParticulier &&
        profile != kAccountProfilePrestataire) {
      return;
    }
    if (_accountProfile != null && !replace) return;
    if (_accountProfile == profile) return;
    _accountProfile = profile;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kAccountProfilePrefKey, profile);
    if (_loaded) notifyListeners();
  }

  /// Définit la langue de l'application et la persiste.
  /// Passer [null] pour revenir à la langue du système.
  Future<void> setLocale(Locale? newLocale) async {
    if (_locale?.languageCode == newLocale?.languageCode) return;
    _locale = newLocale;
    final prefs = await SharedPreferences.getInstance();
    if (newLocale != null) {
      await prefs.setString(kAppSelectedLocalePrefKey, newLocale.languageCode);
    } else {
      await prefs.remove(kAppSelectedLocalePrefKey);
    }
    notifyListeners();
  }

  /// Raccourci : définir par code langue ("fr", "en").
  bool _isSupportedLanguage(String code) {
    return code == 'fr' ||
        code == 'en' ||
        code == 'ar' ||
        code == 'es' ||
        code == 'pt';
  }

  Future<void> setLocaleFromCode(String? languageCode) async {
    if (languageCode == null ||
        languageCode.isEmpty ||
        !_isSupportedLanguage(languageCode)) {
      await setLocale(null);
      return;
    }
    await setLocale(Locale(languageCode));
  }
}
