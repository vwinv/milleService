import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:milleservices/services/phone_countries.dart';

/// La carte bancaire n'est proposée que hors Sénégal, et seulement si la
/// localisation est active pour connaître le pays.
class CardPaymentAvailability {
  CardPaymentAvailability._();

  static Future<bool> isAvailable() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;

      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return false;
      }

      Position? position = await Geolocator.getLastKnownPosition();
      position ??= await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 6),
        ),
      );
      if (position.latitude == 0 && position.longitude == 0) return false;

      final places = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );
      if (places.isEmpty) return false;

      final place = places.first;
      final iso = place.isoCountryCode?.trim().toUpperCase() ?? '';
      final country = foldCountryName(place.country ?? '');
      if (iso == 'SN' || country == 'senegal') return false;
      if (iso.length == 2) return true;
      return country.isNotEmpty;
    } catch (_) {
      return false;
    }
  }
}
