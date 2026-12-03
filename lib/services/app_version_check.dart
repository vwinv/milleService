import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

class AppVersionCheckResult {
  const AppVersionCheckResult({
    required this.updateRequired,
    required this.updateRecommended,
    required this.message,
    required this.storeUrl,
    required this.latestVersion,
  });

  final bool updateRequired;
  final bool updateRecommended;
  final String? message;
  final String? storeUrl;
  final String? latestVersion;
}

class AppVersionCheckService {
  AppVersionCheckService._();

  static const _softDismissKeyPrefix = 'app_update_soft_dismissed_';
  static bool _forceDialogVisible = false;
  static bool _softDialogVisible = false;

  static Future<AppVersionCheckResult?> fetchStatus() async {
    if (kIsWeb) return null;
    try {
      final info = await PackageInfo.fromPlatform();
      final platform = Platform.isIOS
          ? 'ios'
          : Platform.isAndroid
              ? 'android'
              : null;
      if (platform == null) return null;

      final dio = Dio(
        BaseOptions(
          baseUrl: Utilities().baseUrl,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      final response = await dio.get(
        '/app/version-check',
        queryParameters: {
          'platform': platform,
          'version': info.version,
          'buildNumber': info.buildNumber,
        },
      );
      final data = response.data;
      // Nest peut envelopper { success, data } via interceptor.
      final payload = () {
        if (data is Map && data['data'] is Map) {
          return Map<String, dynamic>.from(data['data'] as Map);
        }
        if (data is Map) return Map<String, dynamic>.from(data);
        return <String, dynamic>{};
      }();

      return AppVersionCheckResult(
        updateRequired: payload['updateRequired'] == true,
        updateRecommended: payload['updateRecommended'] == true,
        message: payload['message']?.toString(),
        storeUrl: payload['storeUrl']?.toString(),
        latestVersion: payload['latestVersion']?.toString(),
      );
    } catch (e) {
      debugPrint('AppVersionCheck: $e');
      return null;
    }
  }

  /// Affiche la modale adaptée. Retourne `true` si l'app peut continuer.
  static Future<bool> checkAndPrompt(BuildContext context) async {
    final status = await fetchStatus();
    if (status == null || !context.mounted) return true;

    if (status.updateRequired) {
      await _showForceDialog(context, status);
      return false;
    }

    if (status.updateRecommended) {
      final dismissed = await _isSoftDismissed(status.latestVersion);
      if (!dismissed && context.mounted) {
        await _showSoftDialog(context, status);
      }
    }
    return true;
  }

  static Future<bool> _isSoftDismissed(String? latestVersion) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_softDismissKeyPrefix${latestVersion ?? 'latest'}';
    return prefs.getBool(key) == true;
  }

  static Future<void> _dismissSoft(String? latestVersion) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_softDismissKeyPrefix${latestVersion ?? 'latest'}';
    await prefs.setBool(key, true);
  }

  static Future<void> _openStore(String? storeUrl) async {
    final raw = storeUrl?.trim();
    if (raw == null || raw.isEmpty) return;
    final uri = Uri.tryParse(raw);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<void> _showForceDialog(
    BuildContext context,
    AppVersionCheckResult status,
  ) async {
    if (_forceDialogVisible) return;
    _forceDialogVisible = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          return PopScope(
            canPop: false,
            child: AlertDialog(
              backgroundColor: Colors.white,
              title: const Text(
                'Mise à jour requise',
                style: TextStyle(
                  color: Color(0xFF020B51),
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: Text(
                status.message?.trim().isNotEmpty == true
                    ? status.message!
                    : 'Une nouvelle version de Mille Services est requise pour continuer.',
                style: const TextStyle(color: Color(0xFF5C6078), height: 1.35),
              ),
              actions: [
                TextButton(
                  onPressed: () => _openStore(status.storeUrl),
                  child: const Text(
                    'Mettre à jour',
                    style: TextStyle(
                      color: Color(0xFF020B51),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    } finally {
      _forceDialogVisible = false;
    }
  }

  static Future<void> _showSoftDialog(
    BuildContext context,
    AppVersionCheckResult status,
  ) async {
    if (_softDialogVisible) return;
    _softDialogVisible = true;
    try {
      final action = await showDialog<String>(
        context: context,
        builder: (ctx) {
          return AlertDialog(
            backgroundColor: Colors.white,
            title: const Text(
              'Mise à jour disponible',
              style: TextStyle(
                color: Color(0xFF020B51),
                fontWeight: FontWeight.w800,
              ),
            ),
            content: Text(
              status.message?.trim().isNotEmpty == true
                  ? status.message!
                  : 'Une nouvelle version de Mille Services est disponible.',
              style: const TextStyle(color: Color(0xFF5C6078), height: 1.35),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('later'),
                child: const Text(
                  'Plus tard',
                  style: TextStyle(color: Color(0xFF8B8EA3)),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('update'),
                child: const Text(
                  'Mettre à jour',
                  style: TextStyle(
                    color: Color(0xFF020B51),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          );
        },
      );
      if (action == 'update') {
        await _openStore(status.storeUrl);
      } else {
        await _dismissSoft(status.latestVersion);
      }
    } finally {
      _softDialogVisible = false;
    }
  }
}
