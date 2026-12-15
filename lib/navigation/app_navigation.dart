import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:milleservices/models/prestataire.dart';
import 'package:milleservices/models/prestation.dart';
import 'package:milleservices/providers/auth_resume_provider.dart';
import 'package:milleservices/providers/settings_provider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/router/app_redirect.dart';
import 'package:milleservices/router/app_routes.dart';
import 'package:milleservices/router/route_extras.dart';
import 'package:milleservices/services/navigation.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:provider/provider.dart';

/// API de navigation métier (go_router).
abstract final class AppNavigation {
  static void goWelcome(BuildContext context) {
    context.go(AppRoutes.welcome);
  }

  static void goChooseProfile(BuildContext context) {
    context.go(AppRoutes.chooseProfile);
  }

  /// Langue, devise, puis profil s'il n'est pas encore enregistré, sinon l'accueil.
  static void continueAfterOnboarding(BuildContext context) {
    final settings = context.read<SettingsProvider>();
    context.go(pathAfterOnboarding(settings));
  }

  static void goChooseCurrency(BuildContext context) {
    context.go(AppRoutes.chooseCurrency);
  }

  static void goSettings(BuildContext context) {
    context.go(AppRoutes.settings);
  }

  static void goLogin(BuildContext context) => context.go(AppRoutes.login);

  static void goPrestataireLogin(BuildContext context) =>
      context.go(AppRoutes.login);

  static Future<T?> pushParticulierLogin<T>(BuildContext context) =>
      context.push<T>(AppRoutes.loginParticulier);

  static void goParticulierLogin(BuildContext context) {
    pushParticulierLogin(context);
  }

  /// Ferme le login particulier et revient à l'écran précédent (carte, fiche, etc.).
  static void closeParticulierLogin(BuildContext context) {
    if (context.canPop()) {
      context.pop();
      return;
    }
    goParticulierHome(context);
  }

  static void goSignUp(BuildContext context) => context.go(AppRoutes.signup);

  /// Déconnexion. Le parcours du premier lancement (introduction, langue, profil) reste en mémoire.
  static Future<void> signOut(BuildContext context) async {
    await context.read<UserProvider>().logout();
    final ctx = context.mounted
        ? context
        : NavigationService.navigatorKey.currentContext;
    if (ctx != null && ctx.mounted) {
      Utilities().showMesage(ctx, 'success', 'Vous êtes déconnecté.');
    }
  }

  /// Accueil après déconnexion, ou suite du premier lancement s'il n'est pas terminé.
  static void goAccueil(BuildContext context) {
    final settings = context.read<SettingsProvider>();
    final user = context.read<UserProvider>();
    if (user.isAuthenticated && user.user != null) {
      context.go(
        homePathForUser(userProvider: user, settingsProvider: settings),
      );
      return;
    }
    context.go(guestResumePath(settings));
  }

  /// Mémorise le parcours particulier une fois connecté.
  static Future<void> markParticulierOnboardingDone(
    BuildContext context,
  ) async {
    await context.read<SettingsProvider>().markGuestOnboardingDone();
  }

  static void goPrestataireSignUp(BuildContext context) =>
      context.go('${AppRoutes.signup}?role=prestataire');

  static void goParticulierSignUp(BuildContext context) =>
      context.go('${AppRoutes.signup}?role=particulier');

  static void goPrestataireActivation(BuildContext context) =>
      context.go(AppRoutes.prestataireActivation);

  static void goHome(BuildContext context) {
    final user = context.read<UserProvider>();
    final settings = context.read<SettingsProvider>();
    context.go(homePathForUser(userProvider: user, settingsProvider: settings));
  }

  /// Après auth : reprend un parcours en attente ou va à l'accueil habituel.
  static Future<void> continueAfterAuth(BuildContext context) async {
    final user = context.read<UserProvider>();
    final settings = context.read<SettingsProvider>();
    final role = user.user?.role?.toString().toUpperCase() ?? '';
    if (role == 'PRESTATAIRE' || role == 'PARTICULIER') {
      await settings.setAccountProfile(
        role == 'PRESTATAIRE'
            ? kAccountProfilePrestataire
            : kAccountProfileParticulier,
        replace: true,
      );
    }
    if (!context.mounted) return;

    final resumed = await context
        .read<AuthResumeProvider>()
        .navigateAfterAuth(context);
    if (!context.mounted || resumed) return;

    if (settings.locale == null) {
      goSettings(context);
      return;
    }
    if (role == 'PRESTATAIRE') {
      goHome(context);
      return;
    }
    goHome(context);
  }

  static void resumeConfirmPrestationAfterAuth(
    BuildContext context,
    ConfirmPrestationExtra extra,
  ) {
    context.read<AuthResumeProvider>().setConfirmPrestation(extra);
  }

  /// Accueil particulier (carte + favoris).
  static void goParticulierHome(BuildContext context) {
    context.go(AppRoutes.particulierHome);
  }

  static Future<T?> pushParticulierSearch<T>(BuildContext context) {
    return context.push<T>(AppRoutes.particulierSearch);
  }

  static Future<T?> pushPrestataireDetails<T>(
    BuildContext context,
    Prestataire prestataire,
  ) {
    return context.push<T>(
      AppRoutes.particulierPrestataire(prestataire.id),
      extra: prestataire,
    );
  }

  static Future<T?> pushConfirmPrestation<T>(
    BuildContext context,
    ConfirmPrestationExtra extra,
  ) {
    return context.push<T>(
      AppRoutes.particulierConfirm(extra.prestataire.id),
      extra: extra,
    );
  }

  static void goParticulierPrestation(
    BuildContext context,
    Prestation prestation,
  ) {
    context.go(
      AppRoutes.particulierPrestation(prestation.id),
      extra: prestation,
    );
  }

  static Future<T?> pushParticulierPrestation<T>(
    BuildContext context,
    Prestation prestation,
  ) {
    return context.push<T>(
      AppRoutes.particulierPrestation(prestation.id),
      extra: prestation,
    );
  }

  static Future<T?> pushParticulierPaiement<T>(
    BuildContext context,
    Prestation prestation,
  ) {
    return context.push<T>(
      AppRoutes.particulierPaiement(prestation.id),
      extra: prestation,
    );
  }

  static void goPrestatairePrestation(
    BuildContext context,
    Prestation prestation,
  ) {
    context.go(
      AppRoutes.prestatairePrestation(prestation.id),
      extra: prestation,
    );
  }

  static Future<T?> pushPrestatairePrestation<T>(
    BuildContext context,
    Prestation prestation,
  ) {
    return context.push<T>(
      AppRoutes.prestatairePrestation(prestation.id),
      extra: prestation,
    );
  }

  static Future<T?> pushPrestataireConfirmPrestation<T>(
    BuildContext context,
    Prestation prestation,
  ) {
    return context.push<T>(
      AppRoutes.prestataireConfirmPrestation,
      extra: PrestataireConfirmPrestationExtra(prestation: prestation),
    );
  }

  static Future<T?> pushHistorique<T>(
    BuildContext context,
    List<Prestation> prestations, {
    String? refreshFilter,
  }) {
    return context.push<T>(
      AppRoutes.historique,
      extra: HistoriqueExtra(
        prestations: prestations,
        refreshFilter: refreshFilter,
      ),
    );
  }

  static Future<T?> pushProfil<T>(BuildContext context) =>
      context.push<T>(AppRoutes.profil);

  static Future<T?> pushNotifications<T>(BuildContext context) =>
      context.push<T>(AppRoutes.notifications);

  static Future<T?> pushEditInfos<T>(BuildContext context) =>
      context.push<T>(AppRoutes.editInfos);

  static Future<T?> pushPrestataireOffres<T>(BuildContext context) =>
      context.push<T>(AppRoutes.prestataireOffres);

  static Future<T?> pushCompleteDocuments<T>(BuildContext context) =>
      context.push<T>(AppRoutes.prestataireCompleteDocuments);

  static Future<T?> pushWallet<T>(BuildContext context) =>
      context.push<T>(AppRoutes.prestataireWallet);

  static void pop<T extends Object?>(BuildContext context, [T? result]) {
    if (context.canPop()) {
      context.pop(result);
    } else {
      goHome(context);
    }
  }
}
