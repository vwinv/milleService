/// Indicatif téléphonique d'un pays. [min] et [max] portent sur le numéro
/// national, sans le préfixe.
class PhoneCountry {
  const PhoneCountry(
    this.iso,
    this.name,
    this.dial, {
    this.min = 6,
    this.max = 12,
  });

  final String iso;
  final String name;
  final String dial;
  final int min;
  final int max;

  String get flag {
    final chars = iso.toUpperCase().codeUnits;
    if (chars.length != 2) return '';
    return String.fromCharCodes(chars.map((code) => code + 127397));
  }
}

const phoneCountries = <PhoneCountry>[
  PhoneCountry('SN', 'Sénégal', '221', min: 9, max: 9),
  PhoneCountry('ZA', 'Afrique du Sud', '27', min: 9, max: 9),
  PhoneCountry('DZ', 'Algérie', '213', min: 9, max: 9),
  PhoneCountry('DE', 'Allemagne', '49', min: 10, max: 11),
  PhoneCountry('AO', 'Angola', '244'),
  PhoneCountry('SA', 'Arabie saoudite', '966', min: 9, max: 9),
  PhoneCountry('AR', 'Argentine', '54'),
  PhoneCountry('AU', 'Australie', '61', min: 9, max: 9),
  PhoneCountry('BE', 'Belgique', '32', min: 8, max: 9),
  PhoneCountry('BJ', 'Bénin', '229', min: 8, max: 8),
  PhoneCountry('BR', 'Brésil', '55', min: 10, max: 11),
  PhoneCountry('BF', 'Burkina Faso', '226', min: 8, max: 8),
  PhoneCountry('BI', 'Burundi', '257'),
  PhoneCountry('CM', 'Cameroun', '237', min: 9, max: 9),
  PhoneCountry('CA', 'Canada', '1', min: 10, max: 10),
  PhoneCountry('CV', 'Cap-Vert', '238'),
  PhoneCountry('CF', 'Centrafrique', '236'),
  PhoneCountry('CN', 'Chine', '86', min: 11, max: 11),
  PhoneCountry('KM', 'Comores', '269'),
  PhoneCountry('CG', 'Congo', '242'),
  PhoneCountry('KR', 'Corée du Sud', '82'),
  PhoneCountry('CI', "Côte d'Ivoire", '225', min: 10, max: 10),
  PhoneCountry('DK', 'Danemark', '45', min: 8, max: 8),
  PhoneCountry('DJ', 'Djibouti', '253'),
  PhoneCountry('EG', 'Égypte', '20', min: 10, max: 10),
  PhoneCountry('AE', 'Émirats arabes unis', '971', min: 9, max: 9),
  PhoneCountry('ES', 'Espagne', '34', min: 9, max: 9),
  PhoneCountry('US', 'États-Unis', '1', min: 10, max: 10),
  PhoneCountry('ET', 'Éthiopie', '251', min: 9, max: 9),
  PhoneCountry('FR', 'France', '33', min: 9, max: 9),
  PhoneCountry('GA', 'Gabon', '241'),
  PhoneCountry('GM', 'Gambie', '220', min: 7, max: 7),
  PhoneCountry('GH', 'Ghana', '233', min: 9, max: 9),
  PhoneCountry('GN', 'Guinée', '224', min: 9, max: 9),
  PhoneCountry('GQ', 'Guinée équatoriale', '240'),
  PhoneCountry('GW', 'Guinée-Bissau', '245'),
  PhoneCountry('HT', 'Haïti', '509'),
  PhoneCountry('IN', 'Inde', '91', min: 10, max: 10),
  PhoneCountry('ID', 'Indonésie', '62'),
  PhoneCountry('IT', 'Italie', '39', min: 9, max: 11),
  PhoneCountry('JP', 'Japon', '81'),
  PhoneCountry('KE', 'Kenya', '254', min: 9, max: 9),
  PhoneCountry('LB', 'Liban', '961'),
  PhoneCountry('LR', 'Liberia', '231'),
  PhoneCountry('LY', 'Libye', '218'),
  PhoneCountry('LU', 'Luxembourg', '352'),
  PhoneCountry('MG', 'Madagascar', '261', min: 9, max: 9),
  PhoneCountry('ML', 'Mali', '223', min: 8, max: 8),
  PhoneCountry('MA', 'Maroc', '212', min: 9, max: 9),
  PhoneCountry('MR', 'Mauritanie', '222', min: 8, max: 8),
  PhoneCountry('MU', 'Maurice', '230'),
  PhoneCountry('MX', 'Mexique', '52', min: 10, max: 10),
  PhoneCountry('MZ', 'Mozambique', '258'),
  PhoneCountry('NE', 'Niger', '227', min: 8, max: 8),
  PhoneCountry('NG', 'Nigeria', '234', min: 10, max: 10),
  PhoneCountry('NO', 'Norvège', '47', min: 8, max: 8),
  PhoneCountry('NL', 'Pays-Bas', '31', min: 9, max: 9),
  PhoneCountry('PL', 'Pologne', '48', min: 9, max: 9),
  PhoneCountry('PT', 'Portugal', '351', min: 9, max: 9),
  PhoneCountry('QA', 'Qatar', '974', min: 8, max: 8),
  PhoneCountry('CD', 'RD Congo', '243', min: 9, max: 9),
  PhoneCountry('GB', 'Royaume-Uni', '44', min: 10, max: 10),
  PhoneCountry('RU', 'Russie', '7', min: 10, max: 10),
  PhoneCountry('RW', 'Rwanda', '250'),
  PhoneCountry('ST', 'Sao Tomé-et-Principe', '239'),
  PhoneCountry('SC', 'Seychelles', '248'),
  PhoneCountry('SL', 'Sierra Leone', '232'),
  PhoneCountry('SO', 'Somalie', '252'),
  PhoneCountry('SD', 'Soudan', '249'),
  PhoneCountry('SE', 'Suède', '46'),
  PhoneCountry('CH', 'Suisse', '41', min: 9, max: 9),
  PhoneCountry('TZ', 'Tanzanie', '255', min: 9, max: 9),
  PhoneCountry('TD', 'Tchad', '235'),
  PhoneCountry('TG', 'Togo', '228', min: 8, max: 8),
  PhoneCountry('TN', 'Tunisie', '216', min: 8, max: 8),
  PhoneCountry('TR', 'Turquie', '90', min: 10, max: 10),
  PhoneCountry('UA', 'Ukraine', '380', min: 9, max: 9),
  PhoneCountry('UG', 'Ouganda', '256', min: 9, max: 9),
  PhoneCountry('VN', 'Viêt Nam', '84'),
  PhoneCountry('ZM', 'Zambie', '260'),
  PhoneCountry('ZW', 'Zimbabwe', '263'),
];

PhoneCountry get senegalPhoneCountry =>
    phoneCountries.firstWhere((country) => country.iso == 'SN');

PhoneCountry? phoneCountryByIso(String? iso) {
  final code = iso?.trim().toUpperCase();
  if (code == null || code.length != 2) return null;
  for (final country in phoneCountries) {
    if (country.iso == code) return country;
  }
  return null;
}

/// Présélection immédiate via la locale appareil (ex. `fr_SN` → +221).
PhoneCountry defaultPhoneCountryFromLocale([String? countryCode]) {
  return phoneCountryByIso(countryCode) ?? senegalPhoneCountry;
}

String foldCountryName(String value) {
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
