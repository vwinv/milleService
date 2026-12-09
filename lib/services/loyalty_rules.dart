/// Règles affichées côté client (particuliers uniquement).
/// Le crédit réel est fait par le backend (`points.constants.ts`) :
/// 1 point = 100 F affichés, un parrainage = 10 points (1 000 F),
/// seuil indicatif 200 points pour les cadeaux (catalogue à venir).
/// Les points ne permettent plus de payer une prestation.
class LoyaltyRules {
  LoyaltyRules._();

  static const pointValueFcfa = 100;
  static const referralPoints = 10;
  static const serviceGoalPoints = 200;
  static const serviceGoalFcfa = 20000;

  /// Page publique tant que les fiches App Store et Play Store ne sont pas publiées.
  static const downloadUrl = 'https://mille-services.com';
}
