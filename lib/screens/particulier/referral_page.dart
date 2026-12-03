import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:milleservices/controllers/authController.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/loyalty_rules.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

class ReferralPage extends StatefulWidget {
  const ReferralPage({super.key});

  @override
  State<ReferralPage> createState() => _ReferralPageState();
}

class _Filleul {
  const _Filleul(this.nom, this.inscritLe);

  final String nom;
  final DateTime? inscritLe;
}

class _ReferralPageState extends State<ReferralPage> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);
  static const _gold = Color(0xFFFFC83A);

  List<_Filleul> _filleuls = const [];
  var _loadingFilleuls = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final users = context.read<UserProvider>();
    await users.refreshLoyalty();
    final token = users.token;
    if (token == null || token.isEmpty) {
      if (mounted) setState(() => _loadingFilleuls = false);
      return;
    }
    final data = await Authcontroller.instance.getFilleuls(token);
    if (!mounted) return;
    final raw = data.data;
    final list = raw is Map ? raw['filleuls'] : null;
    final parsed = <_Filleul>[];
    if (list is List) {
      for (final item in list) {
        if (item is! Map) continue;
        final nom = item['nom']?.toString().trim() ?? '';
        final rawDate = item['inscritLe']?.toString();
        parsed.add(_Filleul(nom, DateTime.tryParse(rawDate ?? '')));
      }
    }
    setState(() {
      _filleuls = parsed;
      _loadingFilleuls = false;
    });
  }

  String _message(String code) {
    return 'referral_share_message'.tr(
      namedArgs: {
        'link': LoyaltyRules.downloadUrl,
        'code': code,
      },
    );
  }

  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    Utilities().showMesage(context, 'success', 'referral_copied'.tr());
  }

  Future<void> _copyLink(String code) async {
    final text = '${LoyaltyRules.downloadUrl}\n$code';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    Utilities().showMesage(context, 'success', 'referral_link_copied'.tr());
  }

  Future<void> _share(String code, {required bool whatsapp}) async {
    if (code.isEmpty) {
      Utilities().showMesage(context, 'error', 'referral_code_missing'.tr());
      return;
    }
    final message = _message(code);
    final encoded = Uri.encodeComponent(message);
    final uris = whatsapp
        ? [
            Uri.parse('https://wa.me/?text=$encoded'),
            Uri.parse('whatsapp://send?text=$encoded'),
          ]
        : [
            Uri.parse('sms:?body=$encoded'),
            Uri.parse('sms:&body=$encoded'),
          ];
    for (final uri in uris) {
      try {
        final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (opened) return;
      } catch (_) {}
    }
    if (!mounted) return;
    Utilities().showMesage(context, 'error', 'referral_share_unavailable'.tr());
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<UserProvider>().user;
    final points = user?.points ?? 0;
    final code = user?.codeParrainage?.trim() ?? '';
    final value = points * LoyaltyRules.pointValueFcfa;
    final progress =
        (points / LoyaltyRules.serviceGoalPoints).clamp(0, 1).toDouble();
    final missing = LoyaltyRules.serviceGoalPoints - points;
    final referralsLeft = missing <= 0
        ? 0
        : (missing / LoyaltyRules.referralPoints).ceil();
    final bottom = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 28 + bottom),
          children: [
            SizedBox(
              height: 44,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Material(
                      color: const Color(0xFFEDEFF5),
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        onTap: () => Navigator.of(context).maybePop(),
                        borderRadius: BorderRadius.circular(14),
                        child: const SizedBox(
                          width: 40,
                          height: 40,
                          child: Icon(Icons.chevron_left, color: _navy, size: 28),
                        ),
                      ),
                    ),
                  ),
                  Text(
                    'referral_title'.tr(),
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            _PointsCard(
              points: points,
              valueLabel: 'referral_value'.tr(
                namedArgs: {'amount': _grouped(value)},
              ),
              progress: progress,
              caption: referralsLeft <= 0
                  ? 'referral_goal_reached'.tr()
                  : referralsLeft == 1
                      ? 'referral_remaining_one'.tr()
                      : 'referral_remaining'.tr(
                          namedArgs: {'count': '$referralsLeft'},
                        ),
            ),
            const SizedBox(height: 22),
            Text(
              'referral_code_label'.tr(),
              style: const TextStyle(
                color: _muted,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            _CodeCard(
              code: code.isEmpty ? '—' : code,
              onCopy: code.isEmpty ? null : () => _copyCode(code),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _ShareTile(
                  label: 'referral_whatsapp'.tr(),
                  color: const Color(0xFF25D366),
                  icon: Icons.chat,
                  onTap: () => _share(code, whatsapp: true),
                ),
                const SizedBox(width: 10),
                _ShareTile(
                  label: 'referral_sms'.tr(),
                  color: const Color(0xFF2F6BFF),
                  icon: Icons.sms_outlined,
                  onTap: () => _share(code, whatsapp: false),
                ),
                const SizedBox(width: 10),
                _ShareTile(
                  label: 'referral_link'.tr(),
                  color: const Color(0xFF7C4DFF),
                  icon: Icons.link,
                  onTap: code.isEmpty
                      ? () => Utilities().showMesage(
                            context,
                            'error',
                            'referral_code_missing'.tr(),
                          )
                      : () => _copyLink(code),
                ),
              ],
            ),
            const SizedBox(height: 26),
            Text(
              'referral_how'.tr(),
              style: const TextStyle(
                color: _navy,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            const _HowCard(),
            const SizedBox(height: 26),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'referral_filleuls'.tr(),
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  'referral_filleuls_count'.tr(
                    namedArgs: {'count': '${_filleuls.length}'},
                  ),
                  style: const TextStyle(
                    color: _muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_loadingFilleuls)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (_filleuls.isEmpty)
              const _EmptyFilleuls()
            else
              ..._filleuls.map(
                (filleul) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _FilleulTile(filleul: filleul),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _grouped(int value) {
  final raw = value.abs().toString();
  final buffer = StringBuffer();
  for (var index = 0; index < raw.length; index++) {
    if (index > 0 && (raw.length - index) % 3 == 0) buffer.write('\u202f');
    buffer.write(raw[index]);
  }
  return value < 0 ? '-$buffer' : buffer.toString();
}

class _PointsCard extends StatelessWidget {
  const _PointsCard({
    required this.points,
    required this.valueLabel,
    required this.progress,
    required this.caption,
  });

  final int points;
  final String valueLabel;
  final double progress;
  final String caption;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 16, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1A2A86), Color(0xFF020B51)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'referral_my_points'.tr(),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '$points',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 40,
                              height: 1,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          TextSpan(
                            text: '  ${'referral_points_word'.tr()}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      valueLabel,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 8, right: 4),
                child: Text('🎁', style: TextStyle(fontSize: 52)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: const Color(0x33FFFFFF),
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                'referral_scale_start'.tr(),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const Spacer(),
              Text(
                'referral_goal'.tr(),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            caption,
            style: const TextStyle(color: Colors.white, height: 1.35),
          ),
        ],
      ),
    );
  }
}

class _CodeCard extends StatelessWidget {
  const _CodeCard({required this.code, required this.onCopy});

  final String code;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: const _DashedRRectPainter(),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                code,
                style: const TextStyle(
                  color: _ReferralPageState._navy,
                  fontSize: 22,
                  letterSpacing: 0.4,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            FilledButton(
              onPressed: onCopy,
              style: FilledButton.styleFrom(
                backgroundColor: _ReferralPageState._navy,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: Text(
                'referral_copy'.tr(),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, radius));
    final paint = Paint()
      ..color = const Color(0xFFD7DBE8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = distance + 7;
        canvas.drawPath(
          metric.extractPath(distance, end > metric.length ? metric.length : end),
          paint,
        );
        distance += 12;
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ShareTile extends StatelessWidget {
  const _ShareTile({
    required this.label,
    required this.color,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  child: Icon(icon, color: Colors.white, size: 22),
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  style: const TextStyle(
                    color: _ReferralPageState._navy,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HowCard extends StatelessWidget {
  const _HowCard();

  @override
  Widget build(BuildContext context) {
    final _ = context.locale;
    const steps = [
      ('1', 'referral_step1_title', 'referral_step1_body'),
      ('2', 'referral_step2_title', 'referral_step2_body'),
      ('3', 'referral_step3_title', 'referral_step3_body'),
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          for (var index = 0; index < steps.length; index++) ...[
            if (index > 0)
              const Divider(height: 1, color: Color(0xFFEEF0F6)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: _ReferralPageState._gold,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      steps[index].$1,
                      style: const TextStyle(
                        color: _ReferralPageState._navy,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          steps[index].$2.tr(),
                          style: const TextStyle(
                            color: _ReferralPageState._navy,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          steps[index].$3.tr(),
                          style: const TextStyle(
                            color: _ReferralPageState._muted,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyFilleuls extends StatelessWidget {
  const _EmptyFilleuls();

  @override
  Widget build(BuildContext context) {
    final _ = context.locale;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          const Text('🎁', style: TextStyle(fontSize: 48)),
          const SizedBox(height: 12),
          Text(
            'referral_empty_title'.tr(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _ReferralPageState._navy,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'referral_empty_body'.tr(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _ReferralPageState._muted,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilleulTile extends StatelessWidget {
  const _FilleulTile({required this.filleul});

  final _Filleul filleul;

  @override
  Widget build(BuildContext context) {
    final date = filleul.inscritLe;
    final when = date == null
        ? ''
        : DateFormat.yMMMd(context.locale.toString()).format(date.toLocal());
    final nom = filleul.nom.isEmpty
        ? 'referral_filleul_fallback'.tr()
        : filleul.nom;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              nom,
              style: const TextStyle(
                color: _ReferralPageState._navy,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (when.isNotEmpty)
            Text(
              when,
              style: const TextStyle(color: _ReferralPageState._muted, fontSize: 13),
            ),
        ],
      ),
    );
  }
}
