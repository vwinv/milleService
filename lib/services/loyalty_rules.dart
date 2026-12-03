/// Règles affichées et utilisées côté client.
/// Le crédit réel est fait par le backend (`points.constants.ts`) :
/// 1 point = 100 F, un parrainage = 10 points (1 000 F),
/// 200 points = un service jusqu'à 20 000 F.
class LoyaltyRules {
  LoyaltyRules._();

  static const pointValueFcfa = 100;
  static const referralPoints = 10;
  static const serviceGoalPoints = 200;
  static const serviceGoalFcfa = 20000;

  /// Page publique tant que les fiches App Store et Play Store ne sont pas publiées.
  static const downloadUrl = 'https://mille-services.com';
}
