class PrestataireServiceItem {
  final String id;
  /// ID de la ligne PrestataireService (pour créer une prestation).
  final String? prestataireServiceId;
  final String libelle;
  final String slug;
  final String? icone;
  final double? tarifHoraire;
  final String? description;

  PrestataireServiceItem({
    required this.id,
    this.prestataireServiceId,
    required this.libelle,
    required this.slug,
    this.icone,
    this.tarifHoraire,
    this.description,
  });

  factory PrestataireServiceItem.fromJson(Map<String, dynamic> json) {
    final rawIcone = json['icone']?.toString().trim();
    return PrestataireServiceItem(
      id: json['id']?.toString() ?? '',
      prestataireServiceId: json['prestataireServiceId']?.toString(),
      libelle: json['libelle']?.toString() ?? '',
      slug: json['slug']?.toString() ?? '',
      icone: (rawIcone == null || rawIcone.isEmpty) ? null : rawIcone,
      tarifHoraire: json['tarifHoraire'] != null
          ? (json['tarifHoraire'] as num).toDouble()
          : null,
      description: json['description']?.toString(),
    );
  }
}

class Prestataire {
  final String id;
  final String nom;
  final String? telephone;
  final String? bio;
  final String? avatarUrl;
  final String? adresse;
  final List<String> zoneIntervention;
  final String statutVerification;
  final double noteMoyenne;
  final int noteSur;
  final int nbAvis;
  final int distanceMetres;
  final double? latitude;
  final double? longitude;
  final List<PrestataireServiceItem> services;

  Prestataire({
    required this.id,
    required this.nom,
    this.telephone,
    this.bio,
    this.avatarUrl,
    this.adresse,
    required this.zoneIntervention,
    required this.statutVerification,
    required this.noteMoyenne,
    required this.noteSur,
    required this.nbAvis,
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
      distanceMetres: _parseDistanceMetres(json),
      latitude: _parseCoordinate(
        json['latitude'] ?? json['lat'] ?? json['particulierLat'],
      ),
      longitude: _parseCoordinate(
        json['longitude'] ?? json['lng'] ?? json['lon'] ?? json['particulierLng'],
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

  /// Tarif horaire minimum parmi les services du prestataire (pour affichage "à partir de").
  double? get tarifMinimum {
    final tarifs = services
        .map((s) => s.tarifHoraire)
        .whereType<double>()
        .toList();
    if (tarifs.isEmpty) return null;
    return tarifs.reduce((a, b) => a < b ? a : b);
  }
}

/// "Moussa Moussa Diallo" → "Moussa Diallo" (bug inscription historique).
String _collapseDuplicateNameTokens(String raw) {
  final parts = raw.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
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

double? _parseCoordinate(dynamic raw) {
  if (raw == null) return null;
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw.trim());
  return null;
}
