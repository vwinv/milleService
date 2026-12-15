import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:url_launcher/url_launcher.dart';

class PrestataireHelpPage extends StatefulWidget {
  const PrestataireHelpPage({super.key});

  @override
  State<PrestataireHelpPage> createState() => _PrestataireHelpPageState();
}

class _PrestataireHelpPageState extends State<PrestataireHelpPage> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);

  static const _items = <(String, String)>[
    ('presta_help_q_validation', 'presta_help_a_validation'),
    ('presta_help_q_docs', 'presta_help_a_docs'),
    ('presta_help_q_refused', 'presta_help_a_refused'),
    ('presta_help_q_requests', 'presta_help_a_requests'),
    ('presta_help_q_gains', 'presta_help_a_gains'),
    ('presta_help_q_disponible', 'presta_help_a_disponible'),
  ];

  int? _open;

  Future<void> _contact() async {
    final phone = Utilities().telephoneEquipe.trim();
    final email = Utilities().emailEquipe.trim();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        final bottom = MediaQuery.viewPaddingOf(sheetContext).bottom;
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.92;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 10, 20, 16 + bottom),
            child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE0E3EE),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'help_contact'.tr(),
                style: const TextStyle(
                  color: _navy,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'help_contact_hours'.tr(),
                style: const TextStyle(
                  color: _muted,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 16),
              if (phone.isNotEmpty)
                _ContactCard(
                  icon: Icons.phone_outlined,
                  title: 'help_contact_phone'.tr(),
                  value: phone,
                  onTap: () => _openPhone(phone),
                ),
              if (phone.isNotEmpty && email.isNotEmpty)
                const SizedBox(height: 10),
              if (email.isNotEmpty)
                _ContactCard(
                  icon: Icons.chat_bubble_outline,
                  title: 'help_contact_email'.tr(),
                  value: email,
                  onTap: () => _openEmail(email),
                ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFF3F4F8),
                    foregroundColor: _navy,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  child: Text('help_contact_close'.tr()),
                ),
              ),
            ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openPhone(String phone) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    final targets = [
      if (digits.isNotEmpty) Uri.parse('https://wa.me/$digits'),
      Uri.parse('tel:${phone.replaceAll(' ', '')}'),
    ];
    for (final uri in targets) {
      try {
        final opened = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (opened) return;
      } catch (_) {}
    }
    if (!mounted) return;
    Utilities().showMesage(
      context,
      'error',
      'Impossible d’ouvrir le téléphone ou WhatsApp.',
    );
  }

  Future<void> _openEmail(String email) async {
    final uri = Uri.parse('mailto:$email');
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (opened) return;
    } catch (_) {}
    if (!mounted) return;
    Utilities().showMesage(context, 'error', 'Impossible d’ouvrir l’e-mail.');
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            SizedBox(
              height: 56,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 20),
                      child: Material(
                        color: const Color(0xFFEDEFF5),
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          onTap: () => Navigator.of(context).maybePop(),
                          borderRadius: BorderRadius.circular(14),
                          child: const SizedBox(
                            width: 40,
                            height: 40,
                            child: Icon(
                              Icons.chevron_left,
                              color: _navy,
                              size: 28,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Text(
                    'account_help'.tr(),
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + bottom),
                children: [
                  Text(
                    'presta_help_intro'.tr(),
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 14,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (var index = 0; index < _items.length; index++)
                    _HelpItem(
                      question: _items[index].$1.tr(),
                      answer: _items[index].$2.tr(),
                      open: _open == index,
                      onTap: () => setState(() {
                        _open = _open == index ? null : index;
                      }),
                    ),
                  const SizedBox(height: 22),
                  SizedBox(
                    height: 56,
                    child: FilledButton.icon(
                      onPressed: _contact,
                      style: FilledButton.styleFrom(
                        backgroundColor: _navy,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      icon: const Icon(Icons.chat_bubble_outline, size: 18),
                      label: Text('help_contact'.tr()),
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

class _ContactCard extends StatelessWidget {
  const _ContactCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE7E9F2)),
          ),
          child: Row(
            children: [
              Icon(icon, color: _PrestataireHelpPageState._navy, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: _PrestataireHelpPageState._navy,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      style: const TextStyle(
                        color: _PrestataireHelpPageState._muted,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HelpItem extends StatelessWidget {
  const _HelpItem({
    required this.question,
    required this.answer,
    required this.open,
    required this.onTap,
  });

  final String question;
  final String answer;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    question,
                    style: const TextStyle(
                      color: _PrestataireHelpPageState._navy,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Icon(
                  open ? Icons.expand_more : Icons.chevron_right,
                  color: _PrestataireHelpPageState._navy,
                ),
              ],
            ),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              answer,
              style: const TextStyle(
                color: _PrestataireHelpPageState._muted,
                fontSize: 14,
                height: 1.35,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        const Divider(height: 1, thickness: 1, color: Color(0xFFE7E9F2)),
      ],
    );
  }
}
