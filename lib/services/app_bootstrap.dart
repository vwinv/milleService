import 'package:flutter/foundation.dart';

/// Coordination du splash au démarrage (durée minimale, fluidité).
class AppBootstrapNotifier extends ChangeNotifier {
  AppBootstrapNotifier() {
    // Instance (pas static) : le chrono démarre à la création du notifier,
    // pas au chargement du fichier (sinon la durée est déjà écoulée).
    Future<void>.delayed(minSplashDuration, () {
      if (!_minSplashElapsed) {
        _minSplashElapsed = true;
        notifyListeners();
      }
    });
  }

  /// Assez long pour voir 2–3 cycles de la vague de points.
  static const Duration minSplashDuration = Duration(milliseconds: 2200);

  bool _minSplashElapsed = false;

  bool get minSplashElapsed => _minSplashElapsed;
}
