import 'dart:ui' show PlatformDispatcher;

import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:milleservices/services/phone_countries.dart';

/// Résout l'indicatif à présélectionner :
/// 1. locale appareil (immédiat)
/// 2. pays GPS si la permission location est déjà accordée (sans redemander)
Future<PhoneCountry> resolveDefaultPhoneCountry() async {
  final fromLocale = defaultPhoneCountryFromLocale(
    PlatformDispatcher.instance.locale.countryCode,
  );

  final fromLocation = await _countryFromGrantedLocation();
  return fromLocation ?? fromLocale;
}

PhoneCountry syncDefaultPhoneCountry() {
  return defaultPhoneCountryFromLocale(
    PlatformDispatcher.instance.locale.countryCode,
  );
}

Future<PhoneCountry?> _countryFromGrantedLocation() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;

    final permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever ||
        permission == LocationPermission.unableToDetermine) {
      return null;
    }

    Position? position = await Geolocator.getLastKnownPosition();
    position ??= await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.low,
        timeLimit: Duration(seconds: 4),
      ),
    );

    if (position.latitude == 0 && position.longitude == 0) return null;

    final places = await placemarkFromCoordinates(
      position.latitude,
      position.longitude,
    );
    if (places.isEmpty) return null;
    return phoneCountryByIso(places.first.isoCountryCode);
  } catch (_) {
    return null;
  }
}
