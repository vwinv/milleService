import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:milleservices/screens/profile_image_crop_page.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:permission_handler/permission_handler.dart';

class ImageHelper {
  /// Ouvre un choix \"Galerie\" / \"Appareil photo\" puis gère les permissions
  /// caméra si nécessaire. Retourne la photo choisie ou null si annulé.
  ///
  /// [cropProfile] ouvre ensuite le rognage au format bandeau de la fiche.
  static Future<XFile?> pickImageWithChoice(
    BuildContext context,
    ImagePicker picker, {
    bool cropProfile = false,
  }) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E5EF),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text('image_gallery'.tr()),
                onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined),
                title: Text('image_camera'.tr()),
                onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (source == null) return null;

    if (source == ImageSource.camera) {
      final status = await Permission.camera.request();
      if (!context.mounted) return null;
      if (!status.isGranted) {
        Utilities().showMesage(
          context,
          'error',
          'image_camera_permission'.tr(),
        );
        return null;
      }
    }

    final picked = await picker.pickImage(
      source: source,
      maxWidth: cropProfile ? 2000 : 800,
      imageQuality: 90,
    );
    if (picked == null || !cropProfile) return picked;
    if (!context.mounted) return null;
    return _cropProfilePhoto(context, picked.path);
  }

  /// Rognage bandeau (fiche prestataire / profil). Annuler annule aussi l'envoi.
  static Future<XFile?> _cropProfilePhoto(
    BuildContext context,
    String sourcePath,
  ) {
    return Navigator.of(context).push<XFile?>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ProfileImageCropPage(imagePath: sourcePath),
      ),
    );
  }
}
