import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:milleservices/services/sizeConfig.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:permission_handler/permission_handler.dart';

/// Panneau profil : activer / désactiver les permissions de l'app.
class AppPermissionsPanel extends StatefulWidget {
  const AppPermissionsPanel({
    super.key,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius,
  });

  final Color? backgroundColor;
  final Color? borderColor;
  final double? borderRadius;

  @override
  State<AppPermissionsPanel> createState() => _AppPermissionsPanelState();
}

class _AppPermissionsPanelState extends State<AppPermissionsPanel>
    with WidgetsBindingObserver {
  bool _open = false;
  bool _loading = true;
  bool _busy = false;

  bool _notifications = false;
  bool _location = false;
  bool _camera = false;
  bool _photos = false;

  /// Android 13+ : galerie via Photo Picker, pas de permission app persistante.
  bool _photosManagedBySystem = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshStatuses();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshStatuses();
    }
  }

  Future<void> _refreshStatuses() async {
    final notif = await _notificationGranted();
    final loc = await _locationGranted();
    final cam = await Permission.camera.status;
    final photos = await _photosStatus();
    if (!mounted) return;
    setState(() {
      _notifications = notif;
      _location = loc;
      _camera = cam.isGranted;
      _photos = photos.granted;
      _photosManagedBySystem = photos.systemManaged;
      _loading = false;
    });
  }

  Future<({bool granted, bool systemManaged})> _photosStatus() async {
    if (Platform.isAndroid) {
      // Manifest : READ_MEDIA_* retiré → Photo Picker système, pas de toggle OS.
      return (granted: true, systemManaged: true);
    }
    try {
      final status = await Permission.photos.status;
      return (
        granted: status.isGranted || status.isLimited,
        systemManaged: false,
      );
    } catch (_) {
      return (granted: false, systemManaged: false);
    }
  }

  Future<bool> _notificationGranted() async {
    try {
      if (Platform.isIOS) {
        final settings = await FirebaseMessaging.instance
            .getNotificationSettings();
        return settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
      }
      if (Platform.isAndroid) {
        return (await Permission.notification.status).isGranted;
      }
    } catch (_) {}
    return false;
  }

  Future<bool> _locationGranted() async {
    try {
      final permission = await Geolocator.checkPermission();
      return permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }

  Future<void> _openSettingsHint() async {
    if (!mounted) return;
    Utilities().showMesage(
      context,
      'infos',
      'profil_permissions_disable_hint'.tr(),
    );
    await openAppSettings();
  }

  Future<void> _toggleNotifications(bool enable) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!enable) {
        await _openSettingsHint();
        return;
      }
      if (Platform.isIOS) {
        final settings = await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        final granted =
            settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
        if (!granted) await openAppSettings();
      } else {
        final status = await Permission.notification.request();
        if (!status.isGranted) await openAppSettings();
      }
    } finally {
      await _refreshStatuses();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleLocation(bool enable) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!enable) {
        await _openSettingsHint();
        return;
      }
      final serviceOn = await Geolocator.isLocationServiceEnabled();
      if (!serviceOn) {
        if (mounted) {
          Utilities().showMesage(
            context,
            'infos',
            'profil_permissions_location_service'.tr(),
          );
        }
        await Geolocator.openLocationSettings();
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever ||
          permission == LocationPermission.denied) {
        await openAppSettings();
      }
    } finally {
      await _refreshStatuses();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleCamera(bool enable) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!enable) {
        await _openSettingsHint();
        return;
      }
      var status = await Permission.camera.status;
      if (status.isGranted) return;

      // Première fois / encore demandable → popup système.
      if (!status.isPermanentlyDenied && !status.isRestricted) {
        status = await Permission.camera.request();
        if (status.isGranted) return;
      }

      // Refusée (souvent après un « Ne pas autoriser » iOS) → Réglages.
      if (mounted) {
        Utilities().showMesage(
          context,
          'infos',
          'profil_permissions_open_settings'.tr(),
        );
      }
      await openAppSettings();
    } finally {
      await _refreshStatuses();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePhotos(bool enable) async {
    if (_busy) return;
    if (_photosManagedBySystem) {
      if (mounted) {
        Utilities().showMesage(
          context,
          'infos',
          'profil_permissions_photos_system'.tr(),
        );
      }
      return;
    }
    setState(() => _busy = true);
    try {
      if (!enable) {
        await _openSettingsHint();
        return;
      }
      var status = await Permission.photos.status;
      if (status.isGranted || status.isLimited) return;

      if (!status.isPermanentlyDenied && !status.isRestricted) {
        status = await Permission.photos.request();
        if (status.isGranted || status.isLimited) return;
      }

      if (mounted) {
        Utilities().showMesage(
          context,
          'infos',
          'profil_permissions_open_settings'.tr(),
        );
      }
      await openAppSettings();
    } finally {
      await _refreshStatuses();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.backgroundColor ?? Utilities().colorGreyLight;
    final border = widget.borderColor ?? Utilities().colorGreyLightDark;
    final radius = widget.borderRadius ?? SizeConfig.blockSizeHorizontal * 5;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: () {
              setState(() => _open = !_open);
              if (_open) _refreshStatuses();
            },
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: SizeConfig.blockSizeHorizontal * 4,
                vertical: SizeConfig.blockSizeVertical * 1.8,
              ),
              child: Row(
                children: [
                  const Icon(Icons.security, color: Colors.black),
                  SizedBox(width: SizeConfig.blockSizeHorizontal * 3),
                  Expanded(
                    child: Text(
                      'profil_permissions'.tr(),
                      style: TextStyle(
                        color: Colors.black,
                        fontSize: SizeConfig.fontSize(
                          SizeConfig.blockSizeHorizontal * 3.5,
                        ),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Icon(
                    _open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                    color: Colors.black,
                  ),
                ],
              ),
            ),
          ),
          if (_open) const Divider(height: 1),
          if (_open)
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: SizeConfig.blockSizeHorizontal * 2,
                vertical: SizeConfig.blockSizeVertical * 1,
              ),
              child: _loading
                  ? Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: SizeConfig.blockSizeVertical * 2,
                      ),
                      child: const Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        _PermissionSwitchRow(
                          icon: Icons.notifications_outlined,
                          title: 'profil_permissions_notifications'.tr(),
                          subtitle: 'profil_permissions_notifications_hint'
                              .tr(),
                          value: _notifications,
                          enabled: !_busy,
                          onChanged: _toggleNotifications,
                        ),
                        _PermissionSwitchRow(
                          icon: Icons.location_on_outlined,
                          title: 'profil_permissions_location'.tr(),
                          subtitle: 'profil_permissions_location_hint'.tr(),
                          value: _location,
                          enabled: !_busy,
                          onChanged: _toggleLocation,
                        ),
                        _PermissionSwitchRow(
                          icon: Icons.photo_camera_outlined,
                          title: 'profil_permissions_camera'.tr(),
                          subtitle: 'profil_permissions_camera_hint'.tr(),
                          value: _camera,
                          enabled: !_busy,
                          onChanged: _toggleCamera,
                        ),
                        _PermissionSwitchRow(
                          icon: Icons.photo_library_outlined,
                          title: 'profil_permissions_photos'.tr(),
                          subtitle: _photosManagedBySystem
                              ? 'profil_permissions_photos_system'.tr()
                              : 'profil_permissions_photos_hint'.tr(),
                          value: _photos,
                          enabled: !_busy,
                          onChanged: _togglePhotos,
                        ),
                      ],
                    ),
            ),
        ],
      ),
    );
  }
}

class _PermissionSwitchRow extends StatelessWidget {
  const _PermissionSwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.symmetric(
        horizontal: SizeConfig.blockSizeHorizontal * 2,
      ),
      secondary: Icon(icon, color: Utilities().colorBlueDark),
      title: Text(
        title,
        style: TextStyle(
          color: Colors.black,
          fontSize: SizeConfig.fontSize(SizeConfig.blockSizeHorizontal * 3.3),
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          color: Utilities().colorGreyDark,
          fontSize: SizeConfig.fontSize(SizeConfig.blockSizeHorizontal * 2.7),
        ),
      ),
      value: value,
      activeThumbColor: Utilities().colorBlueDark,
      activeTrackColor: Utilities().colorBlueLightDark,
      inactiveThumbColor: Utilities().colorGreyDark,
      inactiveTrackColor: Utilities().colorGreyLightDark.withValues(
        alpha: 0.45,
      ),
      onChanged: enabled ? onChanged : null,
    );
  }
}
