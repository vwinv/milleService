import 'package:milleservices/models/prestataire.dart';

/// Prestation choisie par le client dans une demande.
class DemandePrestationLigne {
  final String id;
  final String? offrePrestationId;
  final String? cataloguePrestationId;
  final String libelle;
  final double? prix;

  DemandePrestationLigne({
    required this.id,
    this.offrePrestationId,
    this.cataloguePrestationId,
    required this.libelle,
    this.prix,
  });

  factory DemandePrestationLigne.fromJson(Map<String, dynamic> json) {
    final offreId = json['offrePrestationId']?.toString().trim();
    final catalogueId = json['cataloguePrestationId']?.toString().trim();
    return DemandePrestationLigne(
      id: json['id']?.toString() ?? '',
      offrePrestationId: (offreId == null || offreId.isEmpty) ? null : offreId,
      cataloguePrestationId: (catalogueId == null || catalogueId.isEmpty)
          ? null
          : catalogueId,
      libelle: json['libelle']?.toString() ?? '',
      prix: json['prix'] != null ? (json['prix'] as num).toDouble() : null,
    );
  }
}

/// Modèle d'une prestation (créée par le particulier, acceptée/terminée par le prestataire).
class Prestation {
  final String id;
  final String statut;
  final String? typeDeTache;
  final String? description;
  final String? imageUrl;
  final double? budget;
  final String? adresse;
  /// Lieu d'intervention choisi à la demande (pas la position GPS live).
  final double? latitude;
  final double? longitude;
  final String? codePostal;
  final String? ville;
  final String? noteParticulier;
  final DateTime? acceptedAt;
  /// Début du décompte (arrivée du prestataire sur place).
  final DateTime? startedAt;
  final DateTime? completedAt;
  final DateTime? createdAt;
  final PrestationParticulier? particulier;
  final Prestataire? prestataire;
  final PrestationService? service;
  final List<DemandePrestationLigne> prestations;
  final int? avisNote;
  final String? avisCommentaire;
  /// PARTICULIER ou PRESTATAIRE quand la prestation est annulée.
  final String? annulePar;

  Prestation({
    required this.id,
    required this.statut,
    this.typeDeTache,
    this.description,
    this.imageUrl,
    this.budget,
    this.adresse,
    this.latitude,
    this.longitude,
    this.codePostal,
    this.ville,
    this.noteParticulier,
    this.acceptedAt,
    this.startedAt,
    this.completedAt,
    this.createdAt,
    this.particulier,
    this.prestataire,
    this.service,
    this.prestations = const [],
    this.avisNote,
    this.avisCommentaire,
    this.annulePar,
  });

  factory Prestation.fromJson(Map<String, dynamic> json) {
    return Prestation(
      id: json['id']?.toString() ?? '',
      statut: json['statut']?.toString() ?? 'EN_ATTENTE',
      typeDeTache: json['typeDeTache']?.toString(),
      description: json['description']?.toString(),
      imageUrl: json['imageUrl']?.toString(),
      budget: _parseDouble(json['budget']),
      adresse: json['adresse']?.toString(),
      latitude: _parseDouble(json['latitude']),
      longitude: _parseDouble(json['longitude']),
      codePostal: json['codePostal']?.toString(),
      ville: json['ville']?.toString(),
      noteParticulier: json['noteParticulier']?.toString(),
      acceptedAt: json['acceptedAt'] != null
          ? DateTime.tryParse(json['acceptedAt'].toString())
          : null,
      startedAt: json['startedAt'] != null
          ? DateTime.tryParse(json['startedAt'].toString())
          : null,
      completedAt: json['completedAt'] != null
          ? DateTime.tryParse(json['completedAt'].toString())
          : null,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString())
          : null,
      particulier: json['particulier'] is Map
          ? PrestationParticulier.fromJson(
              json['particulier'] as Map<String, dynamic>,
            )
          : null,
      prestataire: json['prestataire'] is Map
          ? Prestataire.fromJson(json['prestataire'] as Map<String, dynamic>)
          : null,
      service: json['service'] is Map
          ? PrestationService.fromJson(json['service'] as Map<String, dynamic>)
          : null,
      prestations: json['prestations'] is List
          ? (json['prestations'] as List)
                .whereType<Map>()
                .map(
                  (e) => DemandePrestationLigne.fromJson(
                    Map<String, dynamic>.from(e),
                  ),
                )
                .where((e) => e.libelle.isNotEmpty)
                .toList()
          : const [],
      avisNote: _parseAvisNote(json['avis']),
      avisCommentaire: json['avis'] is Map
          ? json['avis']['commentaire']?.toString()
          : null,
      annulePar: json['annulePar']?.toString(),
    );
  }

  /// Somme des prix figés sur la demande. Null si une ligne n'a pas de prix.
  double? get montantPrestations {
    if (prestations.isEmpty) return null;
    var sum = 0.0;
    for (final ligne in prestations) {
      final prix = ligne.prix;
      if (prix == null || prix <= 0) return null;
      sum += prix;
    }
    return sum;
  }

  bool get isEnAttente => statut == 'EN_ATTENTE';
  bool get isAcceptee => statut == 'ACCEPTEE';
  bool get isRefusee => statut == 'REFUSEE';
  bool get isEnCours => statut == 'EN_COURS';
  bool get isTerminee => statut == 'TERMINEE';
  bool get isPayee => statut == 'PAYEE';
  bool get isAnnulee => statut == 'ANNULEE';
  bool get isExpiree => statut == 'EXPIREE';

  String get statutLibelle {
    switch (statut) {
      case 'EN_ATTENTE':
        return 'En attente d\'acceptation';
      case 'ACCEPTEE':
        return 'Acceptée';
      case 'REFUSEE':
        return 'Refusée';
      case 'EN_COURS':
        return 'En cours';
      case 'TERMINEE':
        return 'Terminée';
      case 'PAYEE':
        return 'Payée';
      case 'ANNULEE':
        return 'Annulée';
      case 'EXPIREE':
        return 'Expirée';
      default:
        return statut;
    }
  }
}

class PrestationParticulier {
  final String? prenom;
  final String? nom;
  final String? telephone;
  final double? latitude;
  final double? longitude;

  PrestationParticulier({
    this.prenom,
    this.nom,
    this.telephone,
    this.latitude,
    this.longitude,
  });

  factory PrestationParticulier.fromJson(Map<String, dynamic> json) {
    return PrestationParticulier(
      prenom: json['prenom']?.toString(),
      nom: json['nom']?.toString(),
      telephone: json['telephone']?.toString(),
      latitude: _parseDouble(json['latitude'] ?? json['lat']),
      longitude: _parseDouble(json['longitude'] ?? json['lng'] ?? json['lon']),
    );
  }

  String get displayName =>
      [prenom, nom].where((e) => e != null && e.isNotEmpty).join(' ').trim();
}

double? _parseDouble(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString());
}

int? _parseAvisNote(dynamic avis) {
  if (avis is! Map) return null;
  final raw = avis['note'];
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse(raw?.toString() ?? '');
}

class PrestationService {
  final String? id;
  final String? libelle;
  final double? tarifHoraire;

  PrestationService({this.id, this.libelle, this.tarifHoraire});

  factory PrestationService.fromJson(Map<String, dynamic> json) {
    return PrestationService(
      id: json['id']?.toString(),
      libelle: json['libelle']?.toString(),
      tarifHoraire: _parseDouble(
        json['tarifHoraire'] ?? json['tarif_horaire'],
      ),
    );
  }
}
