class OffrePrestationItem {
  final String id;
  final String? cataloguePrestationId;
  final String libelle;
  final String? description;
  final double? prix;
  final bool actif;

  OffrePrestationItem({
    required this.id,
    this.cataloguePrestationId,
    required this.libelle,
    this.description,
    this.prix,
    this.actif = true,
  });

  factory OffrePrestationItem.fromJson(Map<String, dynamic> json) {
    final catalogueId = json['cataloguePrestationId']?.toString().trim();
    return OffrePrestationItem(
      id: json['id']?.toString() ?? '',
      cataloguePrestationId: (catalogueId == null || catalogueId.isEmpty)
          ? null
          : catalogueId,
      libelle: json['libelle']?.toString() ?? '',
      description: json['description']?.toString(),
      prix: json['prix'] != null ? (json['prix'] as num).toDouble() : null,
      actif: json['actif'] != false,
    );
  }
}

class PrestataireServiceItem {
  final String id;

  /// ID de la ligne PrestataireService (pour créer une prestation).
  final String? prestataireServiceId;
  final String libelle;
  final String slug;
  final String? icone;
  final double? tarifHoraire;
  final double? prixDeplacement;
  final String? description;
  final List<OffrePrestationItem> prestations;

  PrestataireServiceItem({
    required this.id,
    this.prestataireServiceId,
    required this.libelle,
    required this.slug,
    this.icone,
    this.tarifHoraire,
    this.prixDeplacement,
    this.description,
    this.prestations = const [],
  });

  factory PrestataireServiceItem.fromJson(Map<String, dynamic> json) {
    final rawIcone = json['icone']?.toString().trim();
    final rawPrestations = json['prestations'];
    return PrestataireServiceItem(
      id: json['id']?.toString() ?? '',
      prestataireServiceId: json['prestataireServiceId']?.toString(),
      libelle: json['libelle']?.toString() ?? '',
      slug: json['slug']?.toString() ?? '',
      icone: (rawIcone == null || rawIcone.isEmpty) ? null : rawIcone,
      tarifHoraire: json['tarifHoraire'] != null
          ? (json['tarifHoraire'] as num).toDouble()
          : null,
      prixDeplacement: json['prixDeplacement'] != null
          ? (json['prixDeplacement'] as num).toDouble()
          : null,
      description: json['description']?.toString(),
      prestations: rawPrestations is List
          ? rawPrestations
                .whereType<Map>()
                .map(
                  (e) => OffrePrestationItem.fromJson(
                    Map<String, dynamic>.from(e),
                  ),
                )
                .where((e) => e.id.isNotEmpty && e.actif)
                .toList()
          : const [],
    );
  }
}

class Prestataire {
  final String id;
  final String nom;
  final String? telephone;
  final String? bio;
  final int? anneesExperience;
  final String? avatarUrl;
  final String? adresse;
  final List<String> zoneIntervention;
  final String statutVerification;
  final double noteMoyenne;
  final int noteSur;
  final int nbAvis;
  final int nbMissions;
  final int distanceMetres;
  final double? latitude;
  final double? longitude;
  final List<PrestataireServiceItem> services;

  Prestataire({
    required this.id,
    required this.nom,
    this.telephone,
    this.bio,
    this.anneesExperience,
    this.avatarUrl,
    this.adresse,
    required this.zoneIntervention,
    required this.statutVerification,
    required this.noteMoyenne,
    required this.noteSur,
    required this.nbAvis,
    this.nbMissions = 0,
    required this.distanceMetres,
    this.latitude,
    this.longitude,
    this.services = const [],
  });

  factory Prestataire.fromJson(Map<String, dynamic> json) {
    final zones = json['zoneIntervention'];
    final servicesJson = json['services'];

    return Prestataire(
      id: json['id']?.toString() ?? '',
      nom: _collapseDuplicateNameTokens(json['nom']?.toString() ?? ''),
      telephone: json['telephone']?.toString(),
      bio: json['bio']?.toString(),
      anneesExperience: _parseAnneesExperience(json['anneesExperience']),
      avatarUrl: json['avatarUrl']?.toString(),
      adresse: json['adresse']?.toString(),
      zoneIntervention: zones is List
          ? zones.map((e) => e.toString()).toList()
          : [],
      statutVerification:
          json['statutVerification']?.toString() ?? 'NON_VERIFIE',
      noteMoyenne: (json['noteMoyenne'] ?? 0).toDouble(),
      noteSur: json['noteSur'] ?? 5,
      nbAvis: json['nbAvis'] ?? 0,
      nbMissions: (json['nbMissions'] as num?)?.toInt() ?? 0,
      distanceMetres: _parseDistanceMetres(json),
      latitude: _parseCoordinate(
        json['latitude'] ?? json['lat'] ?? json['particulierLat'],
      ),
      longitude: _parseCoordinate(
        json['longitude'] ??
            json['lng'] ??
            json['lon'] ??
            json['particulierLng'],
      ),
      services: servicesJson is List
          ? servicesJson
                .whereType<Map<String, dynamic>>()
                .map((e) => PrestataireServiceItem.fromJson(e))
                .toList()
          : const [],
    );
  }

  String get zoneAffichage =>
      zoneIntervention.isEmpty ? '' : zoneIntervention.join(', ');

  String get distanceAffichage => 'À ${distanceMetres}m';

  /// Somme des prix du prestataire pour les tâches choisies.
  /// Rien n'est affiché s'il n'a pas tarifé chaque tâche sélectionnée.
  double? prixPour(Iterable<String> catalogueIds, {String? serviceId}) {
    final ids = catalogueIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (ids.isEmpty) return null;
    final lines = <OffrePrestationItem>[
      for (final service in services)
        if (serviceId == null || service.id == serviceId)
          ...service.prestations,
    ];
    var total = 0.0;
    for (final id in ids) {
      OffrePrestationItem? match;
      for (final offre in lines) {
        final prix = offre.prix;
        if (offre.cataloguePrestationId == id && prix != null && prix > 0) {
          match = offre;
          break;
        }
      }
      if (match == null) return null;
      total += match.prix!;
    }
    return total;
  }

  /// Prix le plus bas parmi les prestations proposées.
  double? get tarifMinimum {
    final tarifs = services
        .expand((s) => s.prestations)
        .map((offre) => offre.prix)
        .whereType<double>()
        .where((prix) => prix > 0)
        .toList();
    if (tarifs.isEmpty) return null;
    return tarifs.reduce((a, b) => a < b ? a : b);
  }
}

/// "Moussa Moussa Diallo" → "Moussa Diallo" (bug inscription historique).
String _collapseDuplicateNameTokens(String raw) {
  final parts = raw
      .trim()
      .split(RegExp(r'\s+'))
      .where((e) => e.isNotEmpty)
      .toList();
  if (parts.length < 2) return raw.trim();
  final out = <String>[parts.first];
  for (var i = 1; i < parts.length; i++) {
    if (out.last.toLowerCase() != parts[i].toLowerCase()) {
      out.add(parts[i]);
    }
  }
  return out.join(' ');
}

int _parseDistanceMetres(Map<String, dynamic> json) {
  final raw =
      json['distanceMetres'] ?? json['distanceMeters'] ?? json['distance'];
  if (raw is int) return raw;
  if (raw is double) return raw.round();
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    if (parsed != null) return parsed.round();
  }
  return 0;
}

int? _parseAnneesExperience(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.round();
  return int.tryParse(value.toString().trim());
}

double? _parseCoordinate(dynamic raw) {
  if (raw == null) return null;
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw.trim());
  return null;
}
