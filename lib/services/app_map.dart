import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:milleservices/services/map_style.dart';

/// Carte Google Maps factorisée pour l'application (vue plan clair).
class AppMap extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return GoogleMap(
      initialCameraPosition: CameraPosition(target: center, zoom: zoom),
      mapType: MapType.normal,
      style: kLightMapStyle,
      onMapCreated: onMapCreated,
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      padding: padding,
      mapToolbarEnabled: false,
      markers: markers,
      polylines: polylines,
      circles: circles,
    );
  }
}
