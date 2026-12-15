import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:milleservices/services/map_style.dart';
import 'package:milleservices/widgets/map_fallback.dart';

/// Carte Google Maps factorisée pour l'application (vue plan clair).
///
/// Si la création de la carte échoue, un secours s’affiche sans bloquer l’écran.
class AppMap extends StatefulWidget {
  final LatLng center;
  final double zoom;
  final Set<Marker> markers;
  final Set<Polyline> polylines;
  final Set<Circle> circles;
  final EdgeInsets padding;
  final void Function(GoogleMapController controller)? onMapCreated;

  const AppMap({
    super.key,
    required this.center,
    this.zoom = 15,
    required this.markers,
    this.polylines = const {},
    this.circles = const {},
    this.padding = EdgeInsets.zero,
    this.onMapCreated,
  });

  @override
  State<AppMap> createState() => _AppMapState();
}

class _AppMapState extends State<AppMap> {
  bool _failed = false;

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return MapFallback(
        message:
            'La carte Google n’est pas disponible sur cet appareil. '
            'Vous pouvez ouvrir la position dans Maps.',
        latitude: widget.center.latitude,
        longitude: widget.center.longitude,
        onRetry: () {
          if (mounted) setState(() => _failed = false);
        },
      );
    }

    return GoogleMap(
      initialCameraPosition: CameraPosition(
        target: widget.center,
        zoom: widget.zoom,
      ),
      mapType: MapType.normal,
      style: kLightMapStyle,
      onMapCreated: (controller) {
        try {
          widget.onMapCreated?.call(controller);
        } catch (_) {
          if (mounted) setState(() => _failed = true);
        }
      },
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      padding: widget.padding,
      mapToolbarEnabled: false,
      markers: widget.markers,
      polylines: widget.polylines,
      circles: widget.circles,
    );
  }
}
