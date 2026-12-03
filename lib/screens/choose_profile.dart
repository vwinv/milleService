import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/settings_provider.dart';
import 'package:milleservices/router/app_routes.dart';
import 'package:provider/provider.dart';

enum UserProfileChoice { particulier, prestataire }

class ChooseProfile extends StatefulWidget {
  const ChooseProfile({super.key});

  @override
  State<ChooseProfile> createState() => _ChooseProfileState();
}

class _ChooseProfileState extends State<ChooseProfile> {
  static const _navy = Color(0xFF020B51);
  static const _background = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);

  UserProfileChoice _selected = UserProfileChoice.particulier;
  bool _saving = false;

  Future<void> _onContinue() async {
    if (_saving) return;
    setState(() => _saving = true);
    final settings = context.read<SettingsProvider>();
    final profile = _selected == UserProfileChoice.particulier
        ? kAccountProfileParticulier
        : kAccountProfilePrestataire;
    await settings.setAccountProfile(profile);
    if (!mounted) return;
    if (profile == kAccountProfilePrestataire) {
      AppNavigation.goPrestataireLogin(context);
    } else {
      AppNavigation.goParticulierHome(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 8, 28, 0),
                child: Material(
                  color: const Color(0xFFEDEFF5),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: () => context.go(AppRoutes.chooseCurrency),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 22, 28, 0),
              child: Text(
                'choose_profile_question'.tr(),
                style: const TextStyle(
                  color: _navy,
                  fontSize: 30,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 12, 28, 0),
              child: Text(
                'choose_profile_subtitle'.tr(),
                style: const TextStyle(
                  color: _muted,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(height: 22),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: _ProfileCard(
                selected: _selected == UserProfileChoice.particulier,
                icon: Icons.home_outlined,
                title: 'choose_profile_particulier_title'.tr(),
                description: 'choose_profile_particulier_desc'.tr(),
                onTap: () => setState(
                  () => _selected = UserProfileChoice.particulier,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: _ProfileCard(
                selected: _selected == UserProfileChoice.prestataire,
                icon: Icons.handyman_outlined,
                title: 'choose_profile_prestataire_title'.tr(),
                description: 'choose_profile_prestataire_desc'.tr(),
                onTap: () => setState(
                  () => _selected = UserProfileChoice.prestataire,
                ),
              ),
            ),
            const Spacer(),
            Container(
              color: Colors.white,
              padding: EdgeInsets.fromLTRB(
                28,
                14,
                28,
                MediaQuery.viewPaddingOf(context).bottom,
              ),
              child: SizedBox(
                height: 56,
                child: FilledButton(
                  onPressed: _saving ? null : _onContinue,
                  style: FilledButton.styleFrom(
                    backgroundColor: _navy,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: _navy.withValues(alpha: 0.7),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: Text('choose_profile_continue'.tr()),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.selected,
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  static const _navy = Color(0xFF020B51);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFF3F5FC) : Colors.white,
      elevation: selected ? 0 : 1,
      shadowColor: const Color(0x14000000),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? _navy : const Color(0xFFE6E8F0),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: selected ? Colors.white : const Color(0xFFF3F4F8),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: _navy, size: 24),
              ),
              const SizedBox(width: 12),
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
                    const SizedBox(height: 3),
                    Text(
                      description,
                      style: const TextStyle(
                        color: Color(0xFF6E7285),
                        fontSize: 13.5,
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _RadioMark(selected: selected),
            ],
          ),
        ),
      ),
    );
  }
}

class _RadioMark extends StatelessWidget {
  const _RadioMark({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? const Color(0xFF020B51) : const Color(0xFFC9CDD8),
          width: 1.6,
        ),
      ),
      child: selected
          ? Center(
              child: Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFF020B51),
                ),
              ),
            )
          : null,
    );
  }
}
