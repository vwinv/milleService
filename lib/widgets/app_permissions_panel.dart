import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:milleservices/services/location_permission_gate.dart';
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
    this.bare = false,
    this.locationRole = AppLocationRole.particulier,
  });

  final Color? backgroundColor;
  final Color? borderColor;
  final double? borderRadius;

  /// Affiche seulement les interrupteurs, sans le bandeau repliable.
  final bool bare;

  /// Adapte le texte d'insistance localisation (client vs prestataire).
  final AppLocationRole locationRole;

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
    _open = widget.bare;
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
      await LocationPermissionGate.ensure(
        context: context,
        role: widget.locationRole,
      );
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

  String get _locationHint {
    return widget.locationRole == AppLocationRole.prestataire
        ? 'profil_permissions_location_hint_presta'.tr()
        : 'profil_permissions_location_hint_client'.tr();
  }

  @override
  Widget build(BuildContext context) {
    final _ = context.locale;
    final bg = widget.backgroundColor ?? Utilities().colorGreyLight;
    final border = widget.borderColor ?? Utilities().colorGreyLightDark;
    final radius = widget.borderRadius ?? SizeConfig.blockSizeHorizontal * 5;

    final switches = _loading
        ? const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        : Column(
            children: widget.bare
                ? [
                    _BarePermissionRow(
                      icon: Icons.location_on_outlined,
                      title: 'profil_permissions_location'.tr(),
                      subtitle: _locationHint,
                      value: _location,
                      enabled: !_busy,
                      onChanged: _toggleLocation,
                    ),
                    _BarePermissionRow(
                      icon: Icons.notifications_outlined,
                      title: 'profil_permissions_notifications'.tr(),
                      subtitle: 'account_perm_notifications_hint'.tr(),
                      value: _notifications,
                      enabled: !_busy,
                      onChanged: _toggleNotifications,
                    ),
                    _BarePermissionRow(
                      icon: Icons.photo_camera_outlined,
                      title: 'profil_permissions_camera'.tr(),
                      subtitle: 'account_perm_camera_hint'.tr(),
                      value: _camera,
                      enabled: !_busy,
                      onChanged: _toggleCamera,
                    ),
                    _BarePermissionRow(
                      icon: Icons.image_outlined,
                      title: 'profil_permissions_photos'.tr(),
                      subtitle: 'account_perm_photos_hint'.tr(),
                      value: _photos,
                      enabled: !_busy,
                      onChanged: _togglePhotos,
                      showDivider: false,
                    ),
                  ]
                : [
                    _PermissionSwitchRow(
                      icon: Icons.notifications_outlined,
                      title: 'profil_permissions_notifications'.tr(),
                      subtitle: 'profil_permissions_notifications_hint'.tr(),
                      value: _notifications,
                      enabled: !_busy,
                      onChanged: _toggleNotifications,
                    ),
                    _PermissionSwitchRow(
                      icon: Icons.location_on_outlined,
                      title: 'profil_permissions_location'.tr(),
                      subtitle: _locationHint,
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
          );

    if (widget.bare) {
      return switches;
    }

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
              child: switches,
            ),
        ],
      ),
    );
  }
}

class _BarePermissionRow extends StatelessWidget {
  const _BarePermissionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.enabled,
    required this.onChanged,
    this.showDivider = true,
  });

  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(icon, color: _navy, size: 22),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: _navy,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 13,
                        height: 1.25,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: value,
                onChanged: enabled ? onChanged : null,
                thumbColor: const WidgetStatePropertyAll(Colors.white),
                trackColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) return _navy;
                  return const Color(0xFFE6E8F0);
                }),
                trackOutlineColor: const WidgetStatePropertyAll(
                  Colors.transparent,
                ),
                trackOutlineWidth: const WidgetStatePropertyAll(0),
              ),
            ],
          ),
        ),
        if (showDivider)
          const Divider(height: 1, thickness: 1, color: Color(0xFFE7E9F2)),
      ],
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
