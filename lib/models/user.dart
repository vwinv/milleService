import 'dart:convert';

class User {
  final id;
  final telephone;
  final prenom;
  final nom;
  final avatarUrl;
  final adresse;
  final email;
  final emailVerified;
  final bio;
  final int? anneesExperience;
  final zoneIntervention;
  final statutVerification;
  final createdAt;
  final updatedAt;
  final role;
  final latitude;
  final longitude;
  final statutVerificationPrestataire;
  final bool prestataireActif;
  final bool prestataireDisponible;
  final int points;
  final String? codeParrainage;

  User({
    required this.id,
    required this.telephone,
    required this.prenom,
    required this.nom,
    required this.avatarUrl,
    required this.adresse,
    required this.email,
    required this.emailVerified,
    required this.bio,
    this.anneesExperience,
    required this.zoneIntervention,
    required this.statutVerification,
    required this.createdAt,
    required this.updatedAt,
    required this.role,
    this.latitude,
    this.longitude,
    required this.statutVerificationPrestataire,
    this.prestataireActif = false,
    this.prestataireDisponible = true,
    this.points = 0,
    this.codeParrainage,
  });
  @override
  String toString() {
    return '{${this.id}, ${this.telephone}, ${this.prenom}, ${this.nom}, ${this.avatarUrl}, ${adresse}, ${this.email}, ${this.bio}, ${this.zoneIntervention}, ${this.statutVerification}, ${this.createdAt}, ${this.updatedAt}, ${this.role}, ${this.statutVerificationPrestataire}}';
  }

  // ignore: missing_return

  factory User.fromJson(dynamic json) {
    final role = json['role']?.toString() ?? '';
    final isPrestataire = role == 'PRESTATAIRE';
    final part = json['particulier'];
    final prest = json['prestataire'];

    print(" json : ${json}");
    print(" json : ${json["particulier"]}");

    // Réponse API (objet imbriqué particulier/prestataire)
    if (part != null || prest != null) {
      print(" part : ${part.toString()}");
      final p = isPrestataire ? prest : part;
      print(" p : ${p.toString()}");
      final rawNom = p?['nom']?.toString() ?? '';
      final displayNom = isPrestataire
          ? _collapseDuplicateNameTokens(rawNom)
          : rawNom;
      return User(
        id: json["id"],
        telephone: p?['telephone'],
        prenom: isPrestataire ? null : p?['prenom'],
        nom: displayNom,
        avatarUrl: p?['avatarUrl'],
        adresse: p?['adresse'],
        email: json["email"],
        emailVerified: json["emailVerified"] ?? false,
        bio: prest?['bio'],
        anneesExperience: User.parseAnneesExperience(prest?['anneesExperience']),
        zoneIntervention: prest?['zoneIntervention'],
        statutVerification: prest?['statutVerification'],
        createdAt: p?['createdAt'],
        updatedAt: p?['updatedAt'],
        role: role,
        latitude: (p ?? prest)?['latitude'] != null
            ? (p ?? prest)!['latitude'] as num
            : null,
        longitude: (p ?? prest)?['longitude'] != null
            ? (p ?? prest)!['longitude'] as num
            : null,
        statutVerificationPrestataire: prest?['statutVerificationPrestataire'],
        prestataireActif: User.parseActif(prest?['actif']),
        prestataireDisponible: User.parseActif(prest?['disponible'] ?? true),
        points: User.parsePoints(p?['points']),
        codeParrainage: json['codeParrainage']?.toString(),
      );
    }

    // Map plate (ex: formulaire d'inscription)
    return User(
      id: json["id"],
      telephone: json["telephone"],
      prenom: json["prenom"],
      nom: json["nom"],
      avatarUrl: json["avatarUrl"],
      adresse: json["adresse"],
      email: json["email"],
      emailVerified: json["emailVerified"] ?? false,
      bio: json["bio"],
      anneesExperience: User.parseAnneesExperience(json["anneesExperience"]),
      zoneIntervention: json["zoneIntervention"],
      statutVerification: json["statutVerification"],
      createdAt: json["createdAt"],
      updatedAt: json["updatedAt"],
      role: role,
      latitude: json["latitude"],
      longitude: json["longitude"],
      statutVerificationPrestataire: "",
      prestataireActif: User.parseActif(json['prestataireActif']),
      prestataireDisponible: User.parseActif(json['prestataireDisponible'] ?? true),
      points: User.parsePoints(json['points']),
      codeParrainage: json['codeParrainage']?.toString(),
    );
  }

  static Map<String, dynamic> toMap(User data) => {
    'id': data.id,
    'telephone': data.telephone,
    'prenom': data.prenom,
    'nom': data.nom,
    'avatarUrl': data.avatarUrl,
    'adresse': data.adresse,
    'email': data.email,
    'emailVerified': data.emailVerified,
    'bio': data.bio,
    'anneesExperience': data.anneesExperience,
    'zoneIntervention': data.zoneIntervention,
    'statutVerification': data.statutVerification,
    'createdAt': data.createdAt,
    'updatedAt': data.updatedAt,
    'role': data.role,
    'latitude': data.latitude,
    'longitude': data.longitude,
    'statutVerificationPrestataire': data.statutVerificationPrestataire,
    'prestataireActif': data.prestataireActif,
    'prestataireDisponible': data.prestataireDisponible,
    'points': data.points,
    'codeParrainage': data.codeParrainage,
  };

  static String encode(User user) => json.encode(User.toMap(user));

  static User decode(String data) =>
      User.fromJson(json.decode(data.toString()));

  static bool parseActif(dynamic value) =>
      value == true || value == 1 || value == 'true' || value == '1';

  static int parsePoints(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static int? parseAnneesExperience(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.round();
    return int.tryParse(value.toString().trim());
  }

  User withLoyalty({required int points, String? codeParrainage}) {
    return User(
      id: id,
      telephone: telephone,
      prenom: prenom,
      nom: nom,
      avatarUrl: avatarUrl,
      adresse: adresse,
      email: email,
      emailVerified: emailVerified,
      bio: bio,
      anneesExperience: anneesExperience,
      zoneIntervention: zoneIntervention,
      statutVerification: statutVerification,
      createdAt: createdAt,
      updatedAt: updatedAt,
      role: role,
      latitude: latitude,
      longitude: longitude,
      statutVerificationPrestataire: statutVerificationPrestataire,
      prestataireActif: prestataireActif,
      prestataireDisponible: prestataireDisponible,
      points: points,
      codeParrainage: codeParrainage ?? this.codeParrainage,
    );
  }
}

String _collapseDuplicateNameTokens(String raw) {
  final parts =
      raw.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.length < 2) return raw.trim();
  final out = <String>[parts.first];
  for (var i = 1; i < parts.length; i++) {
    if (out.last.toLowerCase() != parts[i].toLowerCase()) {
      out.add(parts[i]);
    }
  }
  return out.join(' ');
}
