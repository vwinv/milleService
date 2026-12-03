import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:milleservices/services/utilities.dart';

/// Écran de chargement : même composition que les LaunchScreens natifs iOS / Android.
class AppLaunchScreen extends StatelessWidget {
  const AppLaunchScreen({super.key});

  static const navy = Color(0xFF020B51);
  static const marker = Color(0xFFF6C431);
  static const dimDot = Color(0x66FFFFFF);

  static const _systemUi = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: navy,
    systemNavigationBarIconBrightness: Brightness.light,
  );

  @override
  Widget build(BuildContext context) {
    return const AnnotatedRegion<SystemUiOverlayStyle>(
      value: _systemUi,
      child: Material(
        color: navy,
        child: SizedBox.expand(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: SizedBox(
                  width: 210,
                  height: 102,
                  child: _SplashLogo(),
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                bottom: 28,
                child: _SplashFooter(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SplashLogo extends StatelessWidget {
  const _SplashLogo();

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      Utilities().brandLogoOnDark,
      width: 210,
      height: 102,
      fit: BoxFit.contain,
      gaplessPlayback: true,
    );
  }
}

class _SplashFooter extends StatelessWidget {
  const _SplashFooter();

  @override
  Widget build(BuildContext context) {
    final _ = context.locale;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'splash_tagline'.tr(),
          textAlign: TextAlign.center,
          textScaler: TextScaler.noScaling,
          maxLines: 2,
          style: const TextStyle(
            color: Color(0xFFD5D8E8),
            fontSize: 15,
            height: 1.2,
            fontWeight: FontWeight.w400,
            decoration: TextDecoration.none,
          ),
        ),
        const SizedBox(height: 18),
        const _SplashDotsLoader(),
        const SizedBox(height: 22),
        const Text(
          '© MEGA-SN',
          textAlign: TextAlign.center,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: Color(0x55FFFFFF),
            fontSize: 11,
            height: 1,
            fontWeight: FontWeight.w400,
            letterSpacing: 0.6,
            decoration: TextDecoration.none,
          ),
        ),
      ],
    );
  }
}

/// Attente : points qui rebondissent / s’allument en vague (1→2→3→0…).
class _SplashDotsLoader extends StatefulWidget {
  const _SplashDotsLoader();

  @override
  State<_SplashDotsLoader> createState() => _SplashDotsLoaderState();
}

class _SplashDotsLoaderState extends State<_SplashDotsLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              _SplashDot(progress: _controller.value, index: i),
            ],
          ],
        );
      },
    );
  }
}

class _SplashDot extends StatelessWidget {
  const _SplashDot({required this.progress, required this.index});

  final double progress;
  final int index;

  @override
  Widget build(BuildContext context) {
    // Vague : chaque point démarre avec un léger décalage.
    final phase = (progress + index * 0.22) % 1.0;
    // Remontée rapide puis redescente (rebond).
    final bounce = phase < 0.45
        ? Curves.easeOut.transform(phase / 0.45)
        : 1.0 - Curves.easeIn.transform((phase - 0.45) / 0.55);
    final scale = 0.78 + bounce * 0.42;
    final dy = -bounce * 7;

    return Transform.translate(
      offset: Offset(0, dy),
      child: Transform.scale(
        scale: scale,
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: Color.lerp(
              AppLaunchScreen.dimDot,
              AppLaunchScreen.marker,
              bounce.clamp(0.0, 1.0),
            ),
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}
