import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/models/response.dart';
import 'package:milleservices/services/app_commission.dart';
import 'package:milleservices/services/fcm_debug_log.dart';
import 'package:milleservices/services/navigation.dart';
import 'package:milleservices/services/sizeConfig.dart';

// =============================================================================
// URL BACKEND — point unique à modifier pour tes tests (app + GPS arrière-plan)
// =============================================================================
//
// Change la ligne active selon ton environnement :
//
//const String kBackendBaseUrl = 'http://0.0.0.0:3001'; // iOS sim / macOS
/* const String kBackendBaseUrl =
    'http://192.168.1.66:3001';  */ // iPhone sur le Wi-Fi du Mac
//const String kBackendBaseUrl = 'http://10.0.2.2:3001'; // Android émulateur
const String kBackendBaseUrl =
    'https://milleservice-backend-aacp.onrender.com'; // Render
//
// Sans toucher le code (ex. téléphone physique → IP du Mac) :
//   flutter run --dart-define=API_BASE_URL=http://192.168.1.6:3001
//
/// URL du backend Nest — utilisée partout (API, géocodage, sync GPS, etc.).
String resolveBackendBaseUrl() {
  const env = String.fromEnvironment('API_BASE_URL');
  if (env.isNotEmpty) return env;
  return kBackendBaseUrl;
}

class Utilities {
  /// Toggle global de la source de position:
  /// - true  => position GPS temps reel
  /// - false => position/adresse enregistree (profil/backend)
  static bool useRealtimeLocation = true;

  /// Taux prélevé sur la somme des prestations (défaut ; voir [AppCommission]).
  static double get systemCommissionRate => AppCommission.globalRate;

  String get baseUrl => resolveBackendBaseUrl();
  String imagePath = "assets/images/";

  /// Logo complet « 1000 Services » sur fond clair.
  String get brandLogo => '${imagePath}logo/mille-services-logo-bleu.png';

  /// Logo complet sur fond marine (splash / dark).
  String get brandLogoOnDark =>
      '${imagePath}logo/mille-services-logo-blanc-pour-fond-bleu.png';

  /// Symbole 1000 seul, pour les barres étroites.
  String get brandMark =>
      '${imagePath}logo/mille-services-symbole-1000-bleu.png';

  /// Logo tout blanc (icône sur pastille marine, etc.).
  String get brandLogoAllWhite =>
      '${imagePath}logo/mille-services-logo-tout-blanc.png';
  Color colorBlueDark = Color(0xFF020B51);
  Color colorBlueLight = Color(0xFFB4DBFF).withOpacity(0.5);
  Color colorYellow = Color(0xFFFDBE00);
  Color colorGreyDark = Color(0xFF939191);
  Color colorGreyLightDark = Color(0xFFEDEDED);
  Color colorGreyLight = Color(0xFFFAFAFA);
  Color colorBlue = Color(0xFF003FA4);
  Color colorBlueLightDark = Color(0xFFACD8F5);

  /// Numéro du Centre d'aide : téléphone et WhatsApp.
  String telephoneEquipe = "+221783459027";

  /// E-mail du Centre d'aide. Vide = la ligne n'est pas affichée.
  String emailEquipe = "";

  /// Configuration pour Microsoft Translator (traduction dynamique).
  ///
  /// Exemple d'URL :
  ///   https://api.cognitive.microsofttranslator.com
  ///
  /// ATTENTION: ne jamais committer de vraie clé en clair dans le repo.
  /// Renseigne ces valeurs via un mécanisme sécurisé (par ex. injection
  /// à la compilation, variables d'environnement, etc.).
  String translatorEndpointBaseUrl =
      "https://api.cognitive.microsofttranslator.com";
  String? translatorSubscriptionKey; // À renseigner par l'intégrateur.
  String? translatorRegion; // ex: "francecentral"

  /// Message utilisateur : ignore « OK », une chaîne vide, et reprend [fallback].
  String userMessage(dynamic raw, String fallback) {
    final text = cleanApiMessage(raw);
    if (text.isNotEmpty) return text;
    final safeFallback = fallback.trim();
    return safeFallback.isEmpty ? 'Une erreur est survenue. Réessayez.' : safeFallback;
  }

  void showMesage(context, String type, dynamic message) {
    final BuildContext ctx = context as BuildContext;
    final kind = type == 'info' ? 'infos' : type;
    var text = cleanApiMessage(message);
    if (text.isEmpty) {
      text = kind == 'success'
          ? 'Opération réussie.'
          : kind == 'infos'
          ? 'Information.'
          : 'Une erreur est survenue. Réessayez.';
    }

    final messenger = ScaffoldMessenger.maybeOf(ctx) ??
        ScaffoldMessenger.maybeOf(
          NavigationService.navigatorKey.currentContext ?? ctx,
        );
    if (messenger == null) {
      print('Utilities: Aucun ScaffoldMessenger trouvé, message ignoré: $text');
      return;
    }

    // Sur welcome → signup, SizeConfig n'est souvent pas initialisé → fontSize 0.
    if (SizeConfig.blockSizeHorizontal <= 0) {
      SizeConfig().init(ctx);
    }
    final widthUnit = SizeConfig.blockSizeHorizontal > 0
        ? SizeConfig.blockSizeHorizontal
        : MediaQuery.sizeOf(ctx).width / 100;
    final fontSize = (widthUnit * 3.5).clamp(13.0, 18.0);
    final radius = (widthUnit * 2).clamp(6.0, 14.0);

    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          text,
          style: TextStyle(
            color: Colors.white,
            fontSize: fontSize,
            fontWeight: FontWeight.w500,
          ),
        ),
        backgroundColor: kind == "success"
            ? Color(0XFF3FC823)
            : (kind == "infos"
                  ? Color.fromARGB(255, 55, 142, 255)
                  : Color(0XFFFF0606)),
        // Une SnackBar flottante peut être positionnée hors écran lorsque le
        // clavier est ouvert ou que le message est long. Le mode fixed reste
        // contraint par le Scaffold et évite l'assertion Flutter
        // « Floating SnackBar presented off screen ».
        behavior: SnackBarBehavior.fixed,
        duration: Duration(seconds: 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }

  void showTopNotification(BuildContext context, String title, String body) {
    final displayTitle = title.trim().isEmpty ? 'Notification' : title.trim();
    final displayBody = body.trim();
    fcmAppLog(
      'AFFICHAGE',
      'showTopNotification entrée title="$displayTitle" bodyLen=${displayBody.length}',
    );

    // Utiliser l'Overlay global du Navigator si disponible (le plus fiable)
    final globalContext = NavigationService.navigatorKey.currentContext;
    final overlayState =
        NavigationService.navigatorKey.currentState?.overlay ??
        Overlay.maybeOf(globalContext ?? context);

    final double topInset = MediaQuery.of(globalContext ?? context).padding.top;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) {
        fcmAppLog(
          'AFFICHAGE',
          'overlay builder paint (bandeau visible à l’écran)',
        );
        return Positioned(
          top: topInset + 12,
          left: 20,
          right: 20,
          child: Material(
            color: Colors.transparent,
            elevation: 8,
            borderRadius: BorderRadius.circular(
              SizeConfig.blockSizeHorizontal * 5,
            ),
            child: Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(
                  SizeConfig.blockSizeHorizontal * 5,
                ),
                border: Border.all(color: colorBlueDark.withOpacity(0.12)),
                boxShadow: [
                  BoxShadow(
                    color: colorBlueDark.withOpacity(0.18),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.notifications_active, color: colorBlueDark),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          displayTitle,
                          style: TextStyle(
                            color: colorBlueDark,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            height: 1.25,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () {
                          fcmAppLog(
                            'AFFICHAGE',
                            'overlay fermé par l’utilisateur',
                          );
                          entry.remove();
                        },
                        child: Padding(
                          padding: EdgeInsets.only(left: 4),
                          child: Icon(
                            Icons.close,
                            color: colorGreyDark,
                            size: 22,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (displayBody.isNotEmpty) ...[
                    SizedBox(height: 8),
                    Text(
                      displayBody,
                      style: TextStyle(
                        color: colorGreyDark,
                        fontSize: 14,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );

    if (overlayState == null) {
      fcmAppLog(
        'AFFICHAGE',
        'SKIP overlay : OverlayState null → fallback SnackBar (problème de hiérarchie Navigator / MaterialApp)',
      );
      showMesage(
        globalContext ?? context,
        'infos',
        displayBody.isNotEmpty ? displayBody : displayTitle,
      );
      return;
    }

    fcmAppLog(
      'AFFICHAGE',
      'overlay.insert() — bandeau devrait apparaître en haut',
    );
    overlayState.insert(entry);
    fcmAppLog('AFFICHAGE', 'overlay.insert terminé OK');

    Future.delayed(const Duration(seconds: 8), () {
      fcmAppLog('AFFICHAGE', 'overlay auto-remove après 8s');
      if (entry.mounted) entry.remove();
    });
  }
}

class PrestationBillingBreakdown {
  final double baseAmountFcfa;
  final double serviceFeeFcfa;
  final double travelFeeFcfa;
  final double totalToPayFcfa;
  final double systemCommissionFcfa;

  const PrestationBillingBreakdown({
    required this.baseAmountFcfa,
    required this.serviceFeeFcfa,
    required this.travelFeeFcfa,
    required this.totalToPayFcfa,
    required this.systemCommissionFcfa,
  });
}

/// Montant à payer = somme des prestations choisies.
PrestationBillingBreakdown computePrestationBilling({
  required double baseWorkFcfa,
  String? serviceId,
  double? commissionRate,
}) {
  final base = baseWorkFcfa < 0 ? 0.0 : baseWorkFcfa;
  final rate = commissionRate ?? AppCommission.rateForService(serviceId);
  final commission = base * rate;
  return PrestationBillingBreakdown(
    baseAmountFcfa: base,
    serviceFeeFcfa: 0,
    travelFeeFcfa: 0,
    totalToPayFcfa: base,
    systemCommissionFcfa: commission,
  );
}

class ConnectionNotifier {
  static final ConnectionNotifier _instance = ConnectionNotifier._internal();
  factory ConnectionNotifier() => _instance;
  ConnectionNotifier._internal();

  BuildContext? _context;

  void setContext(BuildContext context) {
    _context = context;
  }

  BuildContext? getContext() => _context;

  void showUnstableConnectionMessage() {
    if (_context != null) {
      Utilities().showMesage(
        _context!,
        "info",
        "Connexion internet instable détectée. L'opération peut prendre plus de temps.",
      );
    }
  }

  void showConnectionTimeoutMessage() {
    if (_context != null) {
      Utilities().showMesage(
        _context!,
        "info",
        "Connexion internet instable. Veuillez vérifier votre connexion.",
      );
    }
  }
}
