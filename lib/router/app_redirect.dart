import 'package:milleservices/providers/auth_resume_provider.dart';
import 'package:milleservices/providers/settings_provider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/router/app_routes.dart';
import 'package:milleservices/services/app_bootstrap.dart';

/// Redirect central (auth, langue, onboarding prestataire).
String? resolveAppRedirect({
  required UserProvider userProvider,
  required SettingsProvider settingsProvider,
  required AuthResumeProvider authResumeProvider,
  required AppBootstrapNotifier appBootstrap,
  required String matchedLocation,
}) {
  if (!userProvider.initialLoadDone ||
      !settingsProvider.isLoaded ||
      !appBootstrap.minSplashElapsed) {
    return matchedLocation == AppRoutes.loading ? null : AppRoutes.loading;
  }

  // Ne jamais rester bloquée sur le splash une fois l'app prête.
  if (matchedLocation == AppRoutes.loading) {
    return _postBootstrapHome(
      userProvider: userProvider,
      settingsProvider: settingsProvider,
    );
  }

  final authenticated =
      userProvider.isAuthenticated && userProvider.user != null;

  if (!authenticated) {
    return _guestRedirect(settingsProvider, matchedLocation);
  }

  if (settingsProvider.locale == null &&
      matchedLocation != AppRoutes.settings) {
    if (AppRoutes.isParticulierConfirmPath(matchedLocation)) {
      return null;
    }
    return AppRoutes.settings;
  }

  if (!settingsProvider.hasChosenCurrency &&
      matchedLocation != AppRoutes.chooseCurrency &&
      matchedLocation != AppRoutes.settings) {
    if (AppRoutes.isParticulierConfirmPath(matchedLocation)) {
      return null;
    }
    return AppRoutes.chooseCurrency;
  }

  final role = userProvider.user!.role?.toString().toUpperCase() ?? '';

  if (role == 'PRESTATAIRE') {
    if (userProvider.isPrestataireActif) {
      // Plus d'écran de choix d'abonnement : l'abo gratuit est attribué à l'activation.
      if (matchedLocation == AppRoutes.prestataireAbonnement) {
        return AppRoutes.prestataireHome;
      }
      if (_isPrestataireDeepRoute(matchedLocation)) return null;
      if (matchedLocation == AppRoutes.settings) return null;
      final shell = _prestataireActifShellPath(userProvider);
      if (matchedLocation != shell) {
        return shell;
      }
      return null;
    }

    final target = _prestataireShellPath(userProvider);
    if (_shouldReplacePrestataireLocation(matchedLocation, target)) {
      return target;
    }
    if (matchedLocation.startsWith('/particulier')) {
      return target;
    }
    if (AppRoutes.isAuthPath(matchedLocation) ||
        matchedLocation == AppRoutes.loading) {
      return target;
    }
    return null;
  }

  if (role == 'PARTICULIER') {
    if (matchedLocation.startsWith('/prestataire')) {
      return AppRoutes.particulierHome;
    }
    if (AppRoutes.isAuthPath(matchedLocation) ||
        matchedLocation == AppRoutes.loading) {
      if (authResumeProvider.hasIntent) {
        return null;
      }
      return AppRoutes.particulierHome;
    }
    return null;
  }

  return AppRoutes.welcome;
}

/// Premier lancement : onboarding, langue, devise, puis profil.
String guestResumePath(SettingsProvider settings) {
  if (settings.locale == null) return AppRoutes.welcome;
  if (!settings.hasChosenCurrency) return AppRoutes.chooseCurrency;
  if (settings.accountProfile == null) return AppRoutes.chooseProfile;
  return _homeForSavedProfile(settings);
}

/// Après l'onboarding, la langue ou la devise.
String pathAfterOnboarding(SettingsProvider settings) {
  if (settings.locale == null) return AppRoutes.settings;
  if (!settings.hasChosenCurrency) return AppRoutes.chooseCurrency;
  if (settings.accountProfile == null) return AppRoutes.chooseProfile;
  return _homeForSavedProfile(settings);
}

String _homeForSavedProfile(SettingsProvider settings) {
  if (settings.accountProfile == kAccountProfilePrestataire) {
    return AppRoutes.login;
  }
  return AppRoutes.particulierHome;
}

bool _isAuthEntry(String location) {
  return location == AppRoutes.login ||
      location == AppRoutes.loginParticulier ||
      location == AppRoutes.signup ||
      location == AppRoutes.forgotPassword;
}

String? _guestRedirect(SettingsProvider settings, String location) {
  if (settings.locale == null) {
    if (location == AppRoutes.welcome ||
        location == AppRoutes.settings ||
        _isAuthEntry(location)) {
      return null;
    }
    return AppRoutes.welcome;
  }

  // La langue est déjà choisie : l'introduction ne revient pas.
  if (location == AppRoutes.welcome) {
    return pathAfterOnboarding(settings);
  }

  if (!settings.hasChosenCurrency) {
    if (location == AppRoutes.chooseCurrency ||
        location == AppRoutes.settings ||
        _isAuthEntry(location)) {
      return null;
    }
    return AppRoutes.chooseCurrency;
  }

  if (settings.accountProfile == null) {
    if (location == AppRoutes.chooseProfile ||
        location == AppRoutes.chooseCurrency ||
        location == AppRoutes.settings ||
        _isAuthEntry(location)) {
      return null;
    }
    return AppRoutes.chooseProfile;
  }

  // Profil déjà choisi : ni langue, devise, ni choix de profil.
  if (location == AppRoutes.chooseProfile ||
      location == AppRoutes.chooseCurrency ||
      location == AppRoutes.settings) {
    return _homeForSavedProfile(settings);
  }
  if (settings.accountProfile == kAccountProfilePrestataire &&
      AppRoutes.isParticulierPath(location)) {
    return AppRoutes.login;
  }
  if (AppRoutes.isGuestAccessiblePath(location) &&
      location != AppRoutes.loading) {
    return null;
  }
  return _homeForSavedProfile(settings);
}

String homePathForUser({
  required UserProvider userProvider,
  required SettingsProvider settingsProvider,
}) {
  if (!userProvider.isAuthenticated || userProvider.user == null) {
    return AppRoutes.welcome;
  }
  if (settingsProvider.locale == null) {
    return AppRoutes.settings;
  }
  if (!settingsProvider.hasChosenCurrency) {
    return AppRoutes.chooseCurrency;
  }
  final role = userProvider.user!.role?.toString().toUpperCase() ?? '';
  if (role == 'PRESTATAIRE') {
    return _prestataireShellPath(userProvider);
  }
  if (role == 'PARTICULIER') {
    return AppRoutes.particulierHome;
  }
  return AppRoutes.welcome;
}

/// Prestataire activé en base (`prestataires.actif = true`).
bool isPrestatairePastDocumentValidation(UserProvider userProvider) {
  return userProvider.isPrestataireActif;
}

bool _isPrestataireDeepRoute(String location) {
  if (location == AppRoutes.prestataireActivation) return true;
  if (location == AppRoutes.prestatairePersonalInfos) return true;
  if (location == AppRoutes.prestataireDocuments) return true;
  if (location == AppRoutes.prestataireCompleteDocuments) return true;
  if (location == AppRoutes.prestataireValidation) return true;
  if (location == AppRoutes.prestataireDocumentsRefused) return true;
  if (location == AppRoutes.prestataireOffres) return true;
  if (location == AppRoutes.prestataireWallet) return true;
  if (location == AppRoutes.prestataireConfirmPrestation) return true;
  if (location == AppRoutes.profil) return true;
  if (location == AppRoutes.notifications) return true;
  if (location == AppRoutes.editInfos) return true;
  if (location == AppRoutes.historique) return true;
  if (location.startsWith('/prestataire/prestations/')) return true;
  return false;
}

String _prestataireActifShellPath(UserProvider _) {
  return AppRoutes.prestataireHome;
}

String _prestataireShellPath(UserProvider userProvider) {
  if (userProvider.isPrestataireActif) {
    return _prestataireActifShellPath(userProvider);
  }

  // Compte pas encore validé → écran d'activation (sans tab bar).
  final statutVerif =
      userProvider.user!.statutVerification?.toString().toUpperCase() ?? '';
  if (statutVerif == 'REFUSE' || userProvider.hasRefusedPrestataireDocument) {
    return AppRoutes.prestataireDocumentsRefused;
  }
  return AppRoutes.prestataireActivation;
}

bool _shouldReplacePrestataireLocation(String current, String target) {
  if (current == target) return false;
  // Étapes ouvertes depuis l'écran d'activation : ne pas renvoyer vers le hub.
  const activationSteps = {
    AppRoutes.prestataireDocuments,
    AppRoutes.prestataireCompleteDocuments,
    AppRoutes.prestataireValidation,
    AppRoutes.prestataireDocumentsRefused,
    AppRoutes.prestataireOffres,
    AppRoutes.prestatairePersonalInfos,
    AppRoutes.editInfos,
    AppRoutes.notifications,
  };
  if (target == AppRoutes.prestataireActivation &&
      activationSteps.contains(current)) {
    return false;
  }
  const shells = {
    AppRoutes.prestataireActivation,
    AppRoutes.prestataireDocuments,
    AppRoutes.prestataireValidation,
    AppRoutes.prestataireDocumentsRefused,
    AppRoutes.prestataireAbonnement,
    AppRoutes.prestataireHome,
  };
  if (!shells.contains(current)) return false;
  return current != target;
}

String? _postBootstrapHome({
  required UserProvider userProvider,
  required SettingsProvider settingsProvider,
}) {
  final authenticated =
      userProvider.isAuthenticated && userProvider.user != null;
  if (!authenticated) {
    return guestResumePath(settingsProvider);
  }
  if (settingsProvider.locale == null) {
    return AppRoutes.settings;
  }
  if (!settingsProvider.hasChosenCurrency) {
    return AppRoutes.chooseCurrency;
  }
  return homePathForUser(
    userProvider: userProvider,
    settingsProvider: settingsProvider,
  );
}
