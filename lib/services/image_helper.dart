import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:permission_handler/permission_handler.dart';

class ImageHelper {
  /// Ouvre un choix \"Galerie\" / \"Appareil photo\" puis gère les permissions
  /// caméra si nécessaire. Retourne la photo choisie ou null si annulé.
  ///
  /// [cropProfile] ouvre ensuite le rognage rectangulaire de la photo de profil.
  static Future<XFile?> pickImageWithChoice(
    BuildContext context,
    ImagePicker picker, {
    bool cropProfile = false,
  }) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.white,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library),
                title: Text('image_gallery'.tr()),
                onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt),
                title: Text('image_camera'.tr()),
                onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
              ),
            ],
          ),
        );
      },
    );
    if (source == null) return null;

    if (source == ImageSource.camera) {
      final status = await Permission.camera.request();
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
    return _cropProfilePhoto(picked.path);
  }

  /// Rognage au format du bandeau (liste et fiche prestataire).
  /// Annuler le rognage annule aussi l'envoi.
  static Future<XFile?> _cropProfilePhoto(String sourcePath) async {
    final cropped = await ImageCropper().cropImage(
      sourcePath: sourcePath,
      maxWidth: 1600,
      maxHeight: 800,
      aspectRatio: const CropAspectRatio(ratioX: 12, ratioY: 5),
      compressFormat: ImageCompressFormat.jpg,
      compressQuality: 90,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'image_crop_title'.tr(),
          toolbarColor: const Color(0xFF020B51),
          toolbarWidgetColor: Colors.white,
          activeControlsWidgetColor: const Color(0xFFFDBE00),
          lockAspectRatio: true,
          cropStyle: CropStyle.rectangle,
        ),
        IOSUiSettings(
          title: 'image_crop_title'.tr(),
          doneButtonTitle: 'image_crop_done'.tr(),
          cancelButtonTitle: 'image_crop_cancel'.tr(),
          aspectRatioLockEnabled: true,
          resetAspectRatioEnabled: false,
          aspectRatioPickerButtonHidden: true,
          cropStyle: CropStyle.rectangle,
        ),
      ],
    );
    if (cropped == null) return null;
    return XFile(cropped.path);
  }
}
