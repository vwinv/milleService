import 'dart:convert';

class ServiceCategory {
  final id;
  final libelle;
  final slug;
  final String? icone;

  ServiceCategory({
    required this.id,
    required this.libelle,
    required this.slug,
    this.icone,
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
    );
  }

  static Map<String, dynamic> toMap(ServiceCategory data) => {
    'id': data.id,
    'libelle': data.libelle,
    'slug': data.slug,
    'icone': data.icone,
  };

  static String encode(ServiceCategory serviceCategory) =>
      json.encode(ServiceCategory.toMap(serviceCategory));

  static ServiceCategory decode(String data) =>
      ServiceCategory.fromJson(json.decode(data.toString()));
}
