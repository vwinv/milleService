import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'package:milleservices/services/fcm_debug_log.dart';
import 'package:milleservices/services/push_local_notifications.dart'
    show displayPushFromRemoteMessage, initPushLocalNotifications;

/// Doit être enregistré **une fois** avec
/// `FirebaseMessaging.onBackgroundMessage(fcmBackgroundHandler)` **avant** `runApp`
/// (voir `main.dart`). Ne pas enregistrer ailleurs.
@pragma('vm:entry-point')
Future<void> fcmBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  fcmAppLog(
    'RÉCEPTION',
    'arrière-plan (isolate) messageId=${message.messageId} '
    'notification=${message.notification != null ? "oui" : "non"} '
    'dataKeys=${message.data.keys.join(",")}',
  );

  // Toujours (ré)créer le canal Android : sans lui, FCM system tray peut
  // silencier les notifs quand l'app est fermée.
  try {
    await initPushLocalNotifications();
  } catch (e) {
    fcmAppLog('RÉCEPTION', 'arrière-plan : init canal local erreur: $e');
  }

  // Si le payload contient déjà une section `notification`, FCM affiche la barre système
  // sur la plupart des appareils. Sur certains OEM Android le heads-up rate, on
  // affiche aussi une notif locale si title/body sont dans `data` (idempotent
  // via id hash) — mais on évite le doublon quand le bloc notification est présent.
  if (message.notification != null) {
    fcmAppLog(
      'RÉCEPTION',
      'arrière-plan : bloc notification présent → affichage système FCM',
    );
    return;
  }

  try {
    await displayPushFromRemoteMessage(message);
    fcmAppLog(
      'RÉCEPTION',
      'arrière-plan : notification locale data-only affichée si titre/corps disponibles',
    );
  } catch (e) {
    fcmAppLog('RÉCEPTION', 'arrière-plan : notification locale erreur: $e');
  }
}
