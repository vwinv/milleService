import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:milleservices/services/device_location_service.dart';
import 'package:permission_handler/permission_handler.dart';

/// Rôle pour adapter le texte d'insistance (usages GPS différents).
enum AppLocationRole { particulier, prestataire }

/// Demande la localisation et insiste avec un popup si l'utilisateur refuse.
class LocationPermissionGate {
  LocationPermissionGate._();

  static const _navy = Color(0xFF020B51);
  static const _gold = Color(0xFFFFC83A);
  static const _muted = Color(0xFF8B8EA3);

  /// Garantit une permission utilisable. Retourne false si toujours refusée.
  static Future<bool> ensure({
    required BuildContext context,
    required AppLocationRole role,
  }) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      final open = await _showInsistSheet(
        context,
        role: role,
        serviceOff: true,
      );
      if (open == true) {
        await Geolocator.openLocationSettings();
      }
      return false;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always) {
      return true;
    }

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        return true;
      }
    }

    // Refus (temporaire ou permanent) → popup d'insistance.
    for (var attempt = 0; attempt < 2; attempt++) {
      if (!context.mounted) return false;
      final action = await _showInsistSheet(
        context,
        role: role,
        serviceOff: false,
        permanentlyDenied: permission == LocationPermission.deniedForever,
      );
      if (action != true || !context.mounted) return false;

      if (permission == LocationPermission.deniedForever) {
        await openAppSettings();
        await Future<void>.delayed(const Duration(milliseconds: 400));
        permission = await Geolocator.checkPermission();
      } else {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        return true;
      }

      if (permission == LocationPermission.deniedForever) {
        if (!context.mounted) return false;
        final openSettings = await _showInsistSheet(
          context,
          role: role,
          serviceOff: false,
          permanentlyDenied: true,
        );
        if (openSettings == true) {
          await openAppSettings();
        }
        return false;
      }
    }
    return false;
  }

  /// Comme [DeviceLocationService.getCurrentLatLngOrNull], mais insiste si refus.
  static Future<LatLng?> getCurrentLatLng({
    required BuildContext context,
    required AppLocationRole role,
  }) async {
    final granted = await ensure(context: context, role: role);
    if (!granted) return null;
    return DeviceLocationService.getCurrentLatLngOrNull();
  }

  static Future<bool?> _showInsistSheet(
    BuildContext context, {
    required AppLocationRole role,
    required bool serviceOff,
    bool permanentlyDenied = false,
  }) {
    final isPresta = role == AppLocationRole.prestataire;
    final title = serviceOff
        ? 'location_gate_service_title'.tr()
        : (isPresta
              ? 'location_gate_presta_title'.tr()
              : 'location_gate_client_title'.tr());
    final body = serviceOff
        ? (isPresta
              ? 'location_gate_service_body_presta'.tr()
              : 'location_gate_service_body_client'.tr())
        : (isPresta
              ? 'location_gate_presta_body'.tr()
              : 'location_gate_client_body'.tr());
    final primary = serviceOff || permanentlyDenied
        ? 'location_gate_open_settings'.tr()
        : 'location_gate_allow'.tr();

    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final maxHeight = MediaQuery.sizeOf(ctx).height * 0.92;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 20),
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFD8DCE8),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF1C2),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(
                    Icons.location_on_rounded,
                    color: _navy,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  style: const TextStyle(
                    color: _navy,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  body,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 15,
                    height: 1.45,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  height: 52,
                  child: FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    style: FilledButton.styleFrom(
                      backgroundColor: _gold,
                      foregroundColor: _navy,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(
                      primary,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: Text(
                    'location_gate_later'.tr(),
                    style: const TextStyle(
                      color: _muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              ),
            ),
          ),
        );
      },
    );
  }
}
