import 'package:milleservices/models/prestataire.dart';
import 'package:milleservices/models/prestation.dart';

/// Arguments pour [ConfirmPrestation].
class ConfirmPrestationExtra {
  const ConfirmPrestationExtra({
    required this.prestataire,
    this.prestataireServiceId,
    this.serviceLibelle,
    this.adresseParticulier,
    this.latitude,
    this.longitude,
    this.offrePrestationIds = const [],
    this.typeDeTache,
  });

  final Prestataire prestataire;
  final String? prestataireServiceId;
  final String? serviceLibelle;
  /// Lieu d'intervention saisi (peut différer de la position GPS actuelle).
  final String? adresseParticulier;
  final double? latitude;
  final double? longitude;
  final List<String> offrePrestationIds;
  final String? typeDeTache;
}

/// Liste passée à [Historique].
class HistoriqueExtra {
  const HistoriqueExtra({required this.prestations, this.refreshFilter});

  final List<Prestation> prestations;

  /// `en_attente` ou `terminee` : la liste se recharge et retire les prestations
  /// qui ne correspondent plus (ex. annulée par le client).
  final String? refreshFilter;
}

/// Acceptation / refus prestataire (prestation en attente).
class PrestataireConfirmPrestationExtra {
  const PrestataireConfirmPrestationExtra({required this.prestation});

  final Prestation prestation;
}
