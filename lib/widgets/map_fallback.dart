import 'package:flutter/material.dart';
import 'package:milleservices/services/external_maps.dart';

/// Affiché quand Google Maps / Navigation n’est pas utilisable sur l’appareil.
class MapFallback extends StatelessWidget {
  const MapFallback({
    super.key,
    required this.message,
    this.latitude,
    this.longitude,
    this.label,
    this.onRetry,
    this.openDirections = false,
  });

  final String message;
  final double? latitude;
  final double? longitude;
  final String? label;
  final VoidCallback? onRetry;
  final bool openDirections;

  bool get _canOpenExternal =>
      latitude != null &&
      longitude != null &&
      latitude!.isFinite &&
      longitude!.isFinite;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFFF5F6FB),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.map_outlined,
                size: 48,
                color: Color(0xFF020B51),
              ),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF5B6180),
                  fontSize: 15,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 16),
              if (_canOpenExternal)
                FilledButton.icon(
                  onPressed: () async {
                    if (openDirections) {
                      await ExternalMaps.openDirections(
                        latitude: latitude!,
                        longitude: longitude!,
                        label: label,
                      );
                    } else {
                      await ExternalMaps.openLocation(
                        latitude: latitude!,
                        longitude: longitude!,
                        label: label,
                      );
                    }
                  },
                  icon: const Icon(Icons.open_in_new),
                  label: Text(
                    openDirections
                        ? 'Ouvrir l’itinéraire'
                        : 'Ouvrir dans Maps',
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF020B51),
                  ),
                ),
              if (onRetry != null) ...[
                const SizedBox(height: 10),
                TextButton(
                  onPressed: onRetry,
                  child: const Text('Réessayer'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
