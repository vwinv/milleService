import 'package:shared_preferences/shared_preferences.dart';

/// Limite la fréquence d’envoi de la position au serveur (UI + tâche premier plan).
/// Persistance [SharedPreferences] pour partager le throttle entre isolates.
class LiveLocationSync {
  LiveLocationSync._();

  static const String _prefKey = 'live_location_last_server_success_ms';
  static const String trackingPrefKey = 'live_location_tracking_active';
  static const String activeNavPrefKey = 'live_location_active_nav';

  /// Intervalle normal (économie batterie / quota).
  static const Duration minInterval = Duration(seconds: 45);

  /// Pendant la navigation prestataire / suivi client : positions quasi live.
  static const Duration activeNavInterval = Duration(seconds: 2);

  static Future<bool> isActiveNavTracking() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(activeNavPrefKey) == true;
  }

  /// Active le mode suivi rapide (navigation Google / client qui regarde).
  static Future<void> setActiveNavTracking(bool enabled) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(activeNavPrefKey, enabled);
  }

  static Future<Duration> currentInterval() async {
    return await isActiveNavTracking() ? activeNavInterval : minInterval;
  }

  static Future<bool> shouldSendToServer() async {
    final p = await SharedPreferences.getInstance();
    final ms = p.getInt(_prefKey);
    if (ms == null) return true;
    final last = DateTime.fromMillisecondsSinceEpoch(ms);
    final interval = await currentInterval();
    return DateTime.now().difference(last) >= interval;
  }

  static Future<void> markServerSuccess() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt(_prefKey, DateTime.now().millisecondsSinceEpoch);
  }
}
