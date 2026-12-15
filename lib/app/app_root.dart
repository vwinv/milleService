import 'dart:async';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:milleservices/providers/auth_resume_provider.dart';
import 'package:milleservices/providers/settings_provider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/router/app_router.dart';
import 'package:milleservices/services/app_bootstrap.dart';
import 'package:milleservices/services/app_commission.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:milleservices/services/app_version_check.dart';
import 'package:milleservices/services/fcm_debug_log.dart';
import 'package:milleservices/controllers/notificationController.dart';
import 'package:milleservices/services/notificationService.dart';
import 'package:milleservices/widgets/app_responsive_frame.dart';
import 'package:milleservices/widgets/keyboard_dismiss.dart';
import 'package:provider/provider.dart';

/// Racine UI : [MaterialApp.router] + initialisation FCM une fois connecté.
class AppRoot extends StatefulWidget {
  const AppRoot({super.key});

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> with WidgetsBindingObserver {
  GoRouter? _router;
  bool _fcmInitialized = false;
  bool _versionChecked = false;
  DateTime? _lastActivityPing;
  final AppBootstrapNotifier _appBootstrap = AppBootstrapNotifier();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appBootstrap.addListener(_onBootstrapChanged);
  }

  @override
  void dispose() {
    _appBootstrap.removeListener(_onBootstrapChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onBootstrapChanged() {
    if (_appBootstrap.minSplashElapsed) {
      _maybeCheckAppVersion();
      unawaited(AppCurrency.refreshRatesFromApi());
      unawaited(AppCommission.refreshFromApi());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _pingRetentionActivity();
      // Recheck force update au retour au premier plan.
      _maybeCheckAppVersion(forceRecheck: true);
      unawaited(AppCurrency.refreshRatesFromApi());
      unawaited(AppCommission.refreshFromApi());
    }
  }

  Future<void> _maybeCheckAppVersion({bool forceRecheck = false}) async {
    if (!mounted) return;
    if (!forceRecheck && _versionChecked) return;
    // Attendre la fin du splash pour avoir un navigator stable.
    if (!_appBootstrap.minSplashElapsed) return;
    _versionChecked = true;
    await AppVersionCheckService.checkAndPrompt(context);
  }

  Future<void> _pingRetentionActivity() async {
    if (!mounted) return;
    final userProvider = context.read<UserProvider>();
    final token = userProvider.token;
    if (!userProvider.isAuthenticated || token == null || token.isEmpty) {
      return;
    }
    final now = DateTime.now();
    if (_lastActivityPing != null &&
        now.difference(_lastActivityPing!) < const Duration(minutes: 15)) {
      return;
    }
    _lastActivityPing = now;
    await NotificationController.instance.touchActivity(token);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userProvider = context.read<UserProvider>();
    final settingsProvider = context.read<SettingsProvider>();
    final authResumeProvider = context.read<AuthResumeProvider>();
    _router ??= createAppRouter(
      refreshListenable: Listenable.merge([
        userProvider,
        settingsProvider,
        authResumeProvider,
        _appBootstrap,
      ]),
      userProvider: userProvider,
      settingsProvider: settingsProvider,
      authResumeProvider: authResumeProvider,
      appBootstrap: _appBootstrap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsProvider = context.watch<SettingsProvider>();
    final userProvider = context.watch<UserProvider>();
    final router = _router!;

    if (userProvider.isAuthenticated &&
        userProvider.user != null &&
        !_fcmInitialized) {
      _fcmInitialized = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        fcmAppLog(
          'CONFIG',
          'AppRoot → initializeWithContext (utilisateur connecté)',
        );
        NotificationService().initializeWithContext(context);
        _pingRetentionActivity();
      });
    }
    if (!userProvider.isAuthenticated && _fcmInitialized) {
      _fcmInitialized = false;
      _lastActivityPing = null;
    }

    return MaterialApp.router(
      title: 'Mille Services',
      scrollBehavior: const AppScrollBehavior(),
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.deepPurple,
        ).copyWith(surface: Colors.white),
        scaffoldBackgroundColor: Colors.white,
        canvasColor: Colors.white,
        // Police système si Poppins n'est pas déjà en cache (pas de fetch réseau).
        fontFamily: GoogleFonts.poppins().fontFamily,
        textTheme: GoogleFonts.poppinsTextTheme(),
        primaryTextTheme: GoogleFonts.poppinsTextTheme(),
      ),
      routerConfig: router,
      localizationsDelegates: context.localizationDelegates,
      supportedLocales: context.supportedLocales,
      locale: settingsProvider.locale ?? context.locale,
      builder: (context, child) {
        final content = child ?? const SizedBox.shrink();
        return KeyboardDismissOnTap(
          child: AppResponsiveFrame(
            router: router,
            child: !kIsWeb && Platform.isAndroid
                ? WithForegroundTask(child: content)
                : content,
          ),
        );
      },
    );
  }
}
