import 'package:url_launcher/url_launcher.dart';

/// Ouvre Google Maps / l’appli cartes du téléphone en secours.
class ExternalMaps {
  ExternalMaps._();

  static Future<bool> openDirections({
    required double latitude,
    required double longitude,
    String? label,
  }) async {
    final dest = '$latitude,$longitude';
    final encodedLabel = Uri.encodeComponent(label?.trim().isNotEmpty == true
        ? label!.trim()
        : 'Destination');
    final candidates = <Uri>[
      Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=$dest&travelmode=driving',
      ),
      Uri.parse('geo:$dest?q=$dest($encodedLabel)'),
      Uri.parse(
        'https://maps.apple.com/?daddr=$dest&dirflg=d',
      ),
    ];
    for (final uri in candidates) {
      try {
        final opened = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (opened) return true;
      } catch (_) {}
    }
    return false;
  }

  static Future<bool> openLocation({
    required double latitude,
    required double longitude,
    String? label,
  }) async {
    final dest = '$latitude,$longitude';
    final encodedLabel = Uri.encodeComponent(label?.trim().isNotEmpty == true
        ? label!.trim()
        : 'Position');
    final candidates = <Uri>[
      Uri.parse(
        'https://www.google.com/maps/search/?api=1&query=$dest',
      ),
      Uri.parse('geo:$dest?q=$dest($encodedLabel)'),
    ];
    for (final uri in candidates) {
      try {
        final opened = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (opened) return true;
      } catch (_) {}
    }
    return false;
  }
}
