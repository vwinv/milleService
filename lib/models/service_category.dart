import 'dart:convert';

class ServiceCategory {
  final id;
  final libelle;
  final slug;
  final String? icone;
  final int? tarif;

  ServiceCategory({
    required this.id,
    required this.libelle,
    required this.slug,
    this.icone,
    this.tarif,
  });
  @override
  String toString() {
    return '{${this.id}, ${this.libelle}, ${this.slug}}';
  }

  // ignore: missing_return

  factory ServiceCategory.fromJson(dynamic json) {
    final rawIcone = json["icone"]?.toString().trim();
    return ServiceCategory(
      id: json["id"],
      libelle: json["libelle"],
      slug: json["slug"],
      icone: (rawIcone == null || rawIcone.isEmpty || rawIcone == 'null')
          ? null
          : rawIcone,
      tarif: _parseTarif(json["tarif"] ?? json["tarifs"]),
    );
  }

  static Map<String, dynamic> toMap(ServiceCategory data) => {
    'id': data.id,
    'libelle': data.libelle,
    'slug': data.slug,
    'icone': data.icone,
    'tarif': data.tarif,
  };

  static String encode(ServiceCategory serviceCategory) =>
      json.encode(ServiceCategory.toMap(serviceCategory));

  static ServiceCategory decode(String data) =>
      ServiceCategory.fromJson(json.decode(data.toString()));
}

int? _parseTarif(dynamic raw) {
  if (raw == null) return null;
  final value = raw is num ? raw.toInt() : int.tryParse(raw.toString());
  if (value == null || value <= 0) return null;
  return value;
}

String foldServiceText(String value) {
  return value
      .toLowerCase()
      .replaceAll('œ', 'oe')
      .replaceAll('æ', 'ae')
      .replaceAll(RegExp('[àáâäãå]'), 'a')
      .replaceAll('ç', 'c')
      .replaceAll(RegExp('[èéêë]'), 'e')
      .replaceAll(RegExp('[ìíîï]'), 'i')
      .replaceAll('ñ', 'n')
      .replaceAll(RegExp('[òóôöõ]'), 'o')
      .replaceAll(RegExp('[ùúûü]'), 'u')
      .replaceAll(RegExp('[ýÿ]'), 'y');
}

/// « Carreleur » retrouve Carrelage, « Électricien » retrouve Électricité.
bool serviceMatchesQuery(String label, String query) {
  final foldedQuery = foldServiceText(query.trim());
  if (foldedQuery.isEmpty) return false;
  final foldedLabel = foldServiceText(label);
  if (foldedLabel.contains(foldedQuery) || foldedQuery.contains(foldedLabel)) {
    return true;
  }
  final labelStem = _serviceStem(_firstWord(foldedLabel));
  final queryStem = _serviceStem(foldedQuery);
  if (labelStem.length < 4 || queryStem.length < 4) return false;
  return labelStem.contains(queryStem) || queryStem.contains(labelStem);
}

String _firstWord(String value) {
  final space = value.indexOf(' ');
  return space < 0 ? value : value.substring(0, space);
}

String _serviceStem(String value) {
  const suffixes = [
    'eries',
    'erie',
    'euses',
    'euse',
    'eurs',
    'eur',
    'ieres',
    'iere',
    'iers',
    'ier',
    'ages',
    'age',
    'ites',
    'ite',
    'istes',
    'iste',
    'iennes',
    'ienne',
    'iens',
    'ien',
    'ures',
    'ure',
    're',
  ];
  var stem = value;
  var changed = true;
  while (changed) {
    changed = false;
    for (final suffix in suffixes) {
      if (stem.length - suffix.length >= 4 && stem.endsWith(suffix)) {
        stem = stem.substring(0, stem.length - suffix.length);
        changed = true;
        break;
      }
    }
  }
  return stem;
}
