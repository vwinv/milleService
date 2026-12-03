import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/controllers/prestatairesController.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/screens/prestataire/prestataire_help_page.dart';
import 'package:milleservices/screens/prestataire/prestataire_offres.dart';
import 'package:milleservices/screens/prestataire/prestataire_personal_infos_page.dart';
import 'package:milleservices/screens/prestataire/prestataire_upload_documents.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/app_network_image.dart';
import 'package:provider/provider.dart';

/// Écran 1 — compte prestataire pas encore validé (sans tab bar).
class PrestataireActivationPage extends StatefulWidget {
  const PrestataireActivationPage({super.key});

  @override
  State<PrestataireActivationPage> createState() =>
      _PrestataireActivationPageState();
}

class _PrestataireActivationPageState extends State<PrestataireActivationPage> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF4F5F9);
  static const _muted = Color(0xFF8B8EA3);

  bool _loading = true;
  bool _hasPhoto = false;
  bool _hasDocs = false;
  bool _hasDocRefusal = false;
  bool _hasServices = false;
  int _unread = 0;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_refresh());
    });
    _poll = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      unawaited(_refresh(silent: true));
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool silent = false}) async {
    final user = context.read<UserProvider>();
    if (!silent) setState(() => _loading = true);
    await Future.wait([
      user.syncPrestataireVerificationIfNeeded(),
      user.syncPrestataireAbonnementIfNeeded(),
    ]);
    if (!mounted) return;

    if (user.isPrestataireActif) {
      AppNavigation.goHome(context);
      return;
    }

    final photo = (user.avatarUrlForDisplay ?? '').trim().isNotEmpty;
    final refused = user.hasRefusedPrestataireDocument ||
        (user.user?.statutVerificationPrestataire ?? '')
            .toString()
            .toUpperCase() ==
            'REFUSE' ||
        (user.user?.statutVerification ?? '').toString().toUpperCase() ==
            'REFUSE';
    final docs = !refused && user.hasAllRequiredPrestataireDocuments;
    var services = false;
    final token = user.token;
    if (token != null && token.isNotEmpty) {
      final res = await PrestatairesController().getMyCatalogue(token);
      if (res.success == true && res.data is List) {
        services = (res.data as List).isNotEmpty;
      }
      await _loadUnread(user);
    }

    if (!mounted) return;
    setState(() {
      _hasPhoto = photo;
      _hasDocs = docs;
      _hasDocRefusal = refused;
      _hasServices = services;
      _loading = false;
    });
  }

  Future<void> _loadUnread(UserProvider user) async {
    final token = user.token;
    if (token == null || token.isEmpty) return;
    try {
      final dio = Dio(BaseOptions(baseUrl: Utilities().baseUrl));
      final res = await dio.get(
        '/notifications',
        options: Options(
          headers: {'Authorization': 'Bearer $token'},
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      if (!mounted || res.statusCode != 200) return;
      final raw = res.data;
      final list = raw is Map && raw['data'] is List
          ? raw['data'] as List
          : raw is List
              ? raw
              : const [];
      final unread = list.where((e) {
        if (e is! Map) return false;
        return e['lu'] != true && e['read'] != true;
      }).length;
      setState(() => _unread = unread);
    } catch (_) {}
  }

  int get _doneCount {
    var n = 0;
    if (_hasPhoto) n++;
    if (_hasDocs) n++;
    if (_hasServices) n++;
    return n;
  }

  String _firstName(UserProvider user) {
    final raw = (user.user?.nom ?? '').toString().trim();
    if (raw.isEmpty) return '';
    return raw.split(RegExp(r'\s+')).first;
  }

  String _initials(UserProvider user) {
    final parts = (user.user?.nom ?? '')
        .toString()
        .trim()
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    if (parts.isNotEmpty && parts[0].length >= 2) {
      return parts[0].substring(0, 2).toUpperCase();
    }
    if (parts.isNotEmpty) return parts[0][0].toUpperCase();
    return 'MS';
  }

  void _openHelp() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const PrestataireHelpPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<UserProvider>();
    final name = _firstName(user);
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final done = _doneCount;

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: RefreshIndicator(
          color: _navy,
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(22, 10, 22, 28 + bottom),
            children: [
              Row(
                children: [
                  const Spacer(),
                  _HeaderCircle(
                    onTap: () => AppNavigation.pushNotifications(context),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Icon(
                          Icons.notifications_none_rounded,
                          color: _navy,
                          size: 22,
                        ),
                        if (_unread > 0)
                          Positioned(
                            right: -4,
                            top: -4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE53935),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Text(
                                _unread > 9 ? '9+' : '$_unread',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  _HeaderCircle(
                    size: 44,
                    onTap: null,
                    child: _AvatarFace(
                      url: user.avatarUrlForDisplay,
                      initials: _initials(user),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Text(
                name.isEmpty
                    ? 'presta_activation_welcome_generic'.tr()
                    : 'presta_activation_welcome'.tr(namedArgs: {'name': name}),
                style: const TextStyle(
                  color: _navy,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  height: 1.12,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'presta_activation_subtitle'.tr(),
                style: const TextStyle(
                  color: _muted,
                  fontSize: 15,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 20),
              _ProgressCard(done: done, total: 3),
              const SizedBox(height: 22),
              Text(
                'presta_activation_steps_title'.tr(),
                style: const TextStyle(
                  color: _navy,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 24),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                _StepTile(
                  icon: Icons.person_rounded,
                  title: 'presta_activation_photo_title'.tr(),
                  body: 'presta_activation_photo_body'.tr(),
                  done: _hasPhoto,
                  onTap: () async {
                    // Navigator (pas go_router) : la route GoRouter n'est
                    // enregistrée qu'après un redémarrage complet.
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const PrestatairePersonalInfosPage(),
                      ),
                    );
                    if (mounted) unawaited(_refresh(silent: true));
                  },
                ),
                const SizedBox(height: 12),
                _StepTile(
                  icon: Icons.description_outlined,
                  title: 'presta_activation_docs_title'.tr(),
                  body: 'presta_activation_docs_body'.tr(),
                  done: _hasDocs,
                  badgeCount: _hasDocRefusal ? 1 : 0,
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const PrestataireUploadDocuments(),
                      ),
                    );
                    if (mounted) unawaited(_refresh(silent: true));
                  },
                ),
                const SizedBox(height: 12),
                _StepTile(
                  icon: Icons.work_outline_rounded,
                  title: 'presta_activation_services_title'.tr(),
                  body: 'presta_activation_services_body'.tr(),
                  done: _hasServices,
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const PrestataireOffres(),
                      ),
                    );
                    if (mounted) unawaited(_refresh(silent: true));
                  },
                ),
              ],
              const SizedBox(height: 18),
              _HelpBanner(onHelp: _openHelp),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.done, required this.total});

  final int done;
  final int total;

  static const _gold = Color(0xFFFFC83A);

  @override
  Widget build(BuildContext context) {
    final progress = total == 0 ? 0.0 : done / total;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33020B51),
            blurRadius: 22,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: Stack(
          children: [
            // Dégradé navy + halo clair à droite (comme la maquette).
            Positioned.fill(
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Color(0xFF020B51),
                      Color(0xFF0A1460),
                      Color(0xFF1A237A),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              right: -48,
              top: -56,
              child: IgnorePointer(
                child: Container(
                  width: 180,
                  height: 180,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF3D4BB8).withValues(alpha: 0.28),
                  ),
                ),
              ),
            ),
            Positioned(
              right: -20,
              bottom: -70,
              child: IgnorePointer(
                child: Container(
                  width: 140,
                  height: 140,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF5C6BC0).withValues(alpha: 0.16),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 20, 20, 20),
              child: Row(
                children: [
                  SizedBox(
                    width: 74,
                    height: 74,
                    child: CustomPaint(
                      painter: _RingPainter(
                        // À 0/3 : anneau vide (pas d'arc or), comme la maquette.
                        progress: progress,
                        trackColor: const Color(0xFF2A3480),
                        progressColor: _gold,
                        strokeWidth: 6.5,
                      ),
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          child: Text(
                            '$done/$total',
                            key: ValueKey('$done/$total'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 17,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'presta_activation_card_title'.tr(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'presta_activation_card_body'.tr(),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: 13,
                            height: 1.4,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    final arc = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, track);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.0, 1.0),
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.progressColor != progressColor ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

class _StepTile extends StatelessWidget {
  const _StepTile({
    required this.icon,
    required this.title,
    required this.body,
    required this.done,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String title;
  final String body;
  final bool done;
  final VoidCallback onTap;
  final int badgeCount;

  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 0,
      shadowColor: const Color(0x14020B51),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 16, 12, 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0F020B51),
                blurRadius: 16,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: done
                          ? const Color(0xFFE8F8EF)
                          : const Color(0xFFF0F2F8),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      done ? Icons.check_rounded : icon,
                      color: done ? const Color(0xFF1DBF73) : _navy,
                      size: 24,
                    ),
                  ),
                  if (badgeCount > 0)
                    Positioned(
                      top: -4,
                      right: -4,
                      child: Container(
                        width: 18,
                        height: 18,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: Color(0xFFE53935),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '$badgeCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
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
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      body,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 13,
                        height: 1.35,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (done)
                Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(
                    color: Color(0xFF1DBF73),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                )
              else
                const Icon(
                  Icons.chevron_right_rounded,
                  color: _navy,
                  size: 26,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HelpBanner extends StatelessWidget {
  const _HelpBanner({required this.onHelp});

  final VoidCallback onHelp;

  static const _navy = Color(0xFF020B51);
  static const _cream = Color(0xFFFFF4CC);
  static const _link = Color(0xFF003FA4);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
      decoration: BoxDecoration(
        color: _cream,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: Color(0xFFFFE58A),
              shape: BoxShape.circle,
            ),
            child: const Center(
              child: Text(
                '?',
                style: TextStyle(
                  color: _navy,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  height: 1,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: const TextStyle(
                  color: _navy,
                  fontSize: 13.5,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                ),
                children: [
                  TextSpan(text: '${'presta_activation_help_q'.tr()}\n'),
                  TextSpan(
                    text: 'presta_activation_help_a'.tr(),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: onHelp,
            style: TextButton.styleFrom(
              foregroundColor: _link,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              'presta_activation_help_cta'.tr(),
              style: const TextStyle(
                color: _link,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderCircle extends StatelessWidget {
  const _HeaderCircle({
    required this.child,
    this.onTap,
    this.size = 42,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Color(0xFFE9EBF3),
        shape: BoxShape.circle,
      ),
      child: child,
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: content,
      ),
    );
  }
}

class _AvatarFace extends StatelessWidget {
  const _AvatarFace({required this.url, required this.initials});

  final String? url;
  final String initials;

  static const _navy = Color(0xFF020B51);

  @override
  Widget build(BuildContext context) {
    final hasUrl = (url ?? '').trim().isNotEmpty;
    if (hasUrl) {
      return ClipOval(
        child: SizedBox(
          width: 44,
          height: 44,
          child: AppNetworkImage(url: url!, fit: BoxFit.cover),
        ),
      );
    }
    return Text(
      initials,
      style: const TextStyle(
        color: _navy,
        fontWeight: FontWeight.w800,
        fontSize: 13,
      ),
    );
  }
}
