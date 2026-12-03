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
import 'package:milleservices/screens/authentification/forgot_password.dart';
import 'package:milleservices/screens/authentification/client_auth_page.dart';
import 'package:milleservices/screens/prestataire/prestataire_activation_page.dart';
import 'package:milleservices/screens/prestataire/prestataire_personal_infos_page.dart';
import 'package:milleservices/screens/deroulement_prestation_entry.dart';
import 'package:milleservices/screens/edit_infos.dart';
import 'package:milleservices/screens/historique.dart';
import 'package:milleservices/screens/notification_list.dart';
import 'package:milleservices/screens/particulier/confirm_prestation.dart';
import 'package:milleservices/screens/particulier/details_prestataire.dart';
import 'package:milleservices/screens/particulier/home_particulier.dart';
import 'package:milleservices/screens/particulier/list_prestataire.dart';
import 'package:milleservices/screens/particulier/paiement_recap_entry.dart';
import 'package:milleservices/screens/particulier/profil_particulier.dart';
import 'package:milleservices/screens/prestataire/prestataire_home_page.dart';
import 'package:milleservices/screens/prestataire/prestataire_confirm_prestation.dart';
import 'package:milleservices/screens/prestataire/prestataire_offres.dart';
import 'package:milleservices/screens/prestataire/prestataire_complete_documents.dart';
import 'package:milleservices/screens/prestataire/prestataire_upload_documents.dart';
import 'package:milleservices/screens/prestataire/prestataire_validate_profil.dart';
import 'package:milleservices/screens/prestataire/wallet.dart';
import 'package:milleservices/screens/settings.dart';
import 'package:milleservices/screens/choose_currency.dart';
import 'package:milleservices/screens/choose_profile.dart';
import 'package:milleservices/screens/welcome.dart';
import 'package:milleservices/services/app_bootstrap.dart';
import 'package:milleservices/services/navigation.dart';
import 'package:milleservices/widgets/app_launch_screen.dart';

/// Référence globale au routeur (notifs FCM, etc.).
abstract final class AppRouterHolder {
  static GoRouter? instance;
}

GoRouter createAppRouter({
  required Listenable refreshListenable,
  required UserProvider userProvider,
  required SettingsProvider settingsProvider,
  required AuthResumeProvider authResumeProvider,
  required AppBootstrapNotifier appBootstrap,
}) {
  final router = GoRouter(
    navigatorKey: NavigationService.navigatorKey,
    initialLocation: AppRoutes.loading,
    refreshListenable: refreshListenable,
    redirect: (context, state) => resolveAppRedirect(
      userProvider: userProvider,
      settingsProvider: settingsProvider,
      authResumeProvider: authResumeProvider,
      appBootstrap: appBootstrap,
      matchedLocation: state.matchedLocation,
    ),
    errorBuilder: (context, state) {
      final target = userProvider.isAuthenticated && userProvider.user != null
          ? homePathForUser(
              userProvider: userProvider,
              settingsProvider: settingsProvider,
            )
          : AppRoutes.welcome;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.go(target);
      });
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    },
    routes: [
      GoRoute(
        path: AppRoutes.loading,
        builder: (_, __) => const AppLaunchScreen(),
      ),
      GoRoute(path: AppRoutes.welcome, builder: (_, __) => const Welcome()),
      GoRoute(
        path: AppRoutes.chooseProfile,
        builder: (_, __) => const ChooseProfile(),
      ),
      GoRoute(
        path: AppRoutes.chooseCurrency,
        builder: (_, __) => const ChooseCurrency(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (_, __) => const ClientAuthPage(
          role: ClientAuthRole.prestataire,
        ),
      ),
      GoRoute(
        path: AppRoutes.loginParticulier,
        builder: (_, __) => const ClientAuthPage(),
      ),
      GoRoute(
        path: AppRoutes.signup,
        builder: (context, state) {
          final role = state.uri.queryParameters['role'];
          if (role == 'prestataire') {
            return const ClientAuthPage(
              initialSignUp: true,
              role: ClientAuthRole.prestataire,
            );
          }
          return const ClientAuthPage(initialSignUp: true);
        },
      ),
      GoRoute(
        path: AppRoutes.forgotPassword,
        builder: (_, __) => const ForgotPasswordScreen(),
      ),
      GoRoute(path: AppRoutes.settings, builder: (_, __) => const Settings()),
      GoRoute(
        path: AppRoutes.particulierHome,
        builder: (_, __) => const HomeParticulier(),
      ),
      GoRoute(
        path: AppRoutes.particulierSearch,
        builder: (_, __) => ListPrestataire(),
      ),
      GoRoute(
        path: '/particulier/prestataires/:id',
        builder: (context, state) {
          final prestataire = state.extra as Prestataire?;
          if (prestataire == null) {
            return const _RouteErrorScreen(
              message: 'Prestataire introuvable (navigation).',
            );
          }
          return DetailsPrestataire(prestataire: prestataire);
        },
      ),
      GoRoute(
        path: '/particulier/prestataires/:id/confirm',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is ConfirmPrestationExtra) {
            return ConfirmPrestation(
              prestataire: extra.prestataire,
              prestataireServiceId: extra.prestataireServiceId,
              serviceLibelle: extra.serviceLibelle,
              adresseParticulier: extra.adresseParticulier,
              latitude: extra.latitude,
              longitude: extra.longitude,
              offrePrestationIds: extra.offrePrestationIds,
            );
          }
          return const _RouteErrorScreen(
            message: 'Données de confirmation manquantes.',
          );
        },
      ),
      GoRoute(
        path: '/particulier/prestations/:id/paiement',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          final extra = state.extra;
          final prestation = extra is Prestation ? extra : null;
          return PaiementRecapEntry(
            prestationId: id,
            initial: prestation,
          );
        },
      ),
      GoRoute(
        path: '/particulier/prestations/:id',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          final extra = state.extra;
          final prestation = extra is Prestation ? extra : null;
          return DeroulementPrestationEntry(
            prestationId: id,
            initial: prestation,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.prestataireHome,
        builder: (_, __) => const PrestataireHomePage(),
      ),
      GoRoute(
        path: AppRoutes.prestataireActivation,
        builder: (_, __) => const PrestataireActivationPage(),
      ),
      GoRoute(
        path: AppRoutes.prestatairePersonalInfos,
        builder: (_, __) => const PrestatairePersonalInfosPage(),
      ),
      GoRoute(
        path: AppRoutes.prestataireDocuments,
        builder: (_, __) => const PrestataireUploadDocuments(),
      ),
      GoRoute(
        path: AppRoutes.prestataireCompleteDocuments,
        builder: (_, __) => const PrestataireCompleteDocuments(),
      ),
      GoRoute(
        path: AppRoutes.prestataireValidation,
        builder: (_, __) => const PrestataireValidateProfil(),
      ),
      GoRoute(
        path: AppRoutes.prestataireDocumentsRefused,
        builder: (_, __) => const PrestataireDocumentsRefuses(),
      ),
      GoRoute(
        path: AppRoutes.prestataireAbonnement,
        // Écran de choix d'abonnement retiré : redirection vers l'accueil.
        redirect: (_, __) => AppRoutes.prestataireHome,
      ),
      GoRoute(
        path: '/prestataire/prestations/:id',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          final extra = state.extra;
          final prestation = extra is Prestation ? extra : null;
          return DeroulementPrestationEntry(
            prestationId: id,
            initial: prestation,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.prestataireConfirmPrestation,
        builder: (context, state) {
          final extra = state.extra;
          if (extra is PrestataireConfirmPrestationExtra) {
            return PrestataireConfirmPrestation(prestation: extra.prestation);
          }
          return const _RouteErrorScreen(
            message: 'Prestation introuvable (navigation).',
          );
        },
      ),
      GoRoute(path: AppRoutes.prestataireWallet, builder: (_, __) => Wallet()),
      GoRoute(
        path: AppRoutes.prestataireOffres,
        builder: (_, __) => const PrestataireOffres(),
      ),
      GoRoute(path: AppRoutes.profil, builder: (_, __) => ProfilParticulier()),
      GoRoute(
        path: AppRoutes.notifications,
        builder: (_, __) => const NotificationListScreen(),
      ),
      GoRoute(path: AppRoutes.editInfos, builder: (_, __) => const EditInfos()),
      GoRoute(
        path: AppRoutes.historique,
        builder: (context, state) {
          final extra = state.extra;
          if (extra is HistoriqueExtra) {
            return Historique(
              prestations: extra.prestations,
              refreshFilter: extra.refreshFilter,
            );
          }
          return const Historique(prestations: []);
        },
      ),
    ],
  );
  AppRouterHolder.instance = router;
  return router;
}

class _RouteErrorScreen extends StatelessWidget {
  const _RouteErrorScreen({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: Center(child: Text(message)),
    );
  }
}
