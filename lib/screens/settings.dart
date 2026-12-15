import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/settings_provider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/router/app_routes.dart';
import 'package:milleservices/services/app_locale.dart';
import 'package:provider/provider.dart';

class Settings extends StatefulWidget {
  const Settings({super.key});

  @override
  State<Settings> createState() => _SettingsState();
}

class _SettingsState extends State<Settings> {
  static const _navy = Color(0xFF020B51);
  static const _background = Color(0xFFF5F6FB);

  UserProvider? _userProvider;
  String _selectedLanguage = 'fr';
  bool _languageInitialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _userProvider ??= context.read<UserProvider>();
    if (_languageInitialized) return;
    _languageInitialized = true;
    final saved = context.read<SettingsProvider>().selectedLocale?.languageCode;
    if (saved != null && saved.isNotEmpty) {
      _selectedLanguage = saved;
    } else {
      _selectedLanguage = deviceLanguagePreselection(context.locale);
    }
  }

  void _onBack() {
    final userProvider = _userProvider ?? context.read<UserProvider>();
    final isGuest = !userProvider.isAuthenticated || userProvider.user == null;
    if (isGuest) {
      final settings = context.read<SettingsProvider>();
      if (settings.locale != null) {
        AppNavigation.goAccueil(context);
        return;
      }
      AppNavigation.goWelcome(context);
      return;
    }
    if (context.canPop()) {
      context.pop();
      return;
    }
    AppNavigation.goHome(context);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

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
                    onTap: _onBack,
                    borderRadius: BorderRadius.circular(14),
                    child: const SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(Icons.chevron_left, color: _navy, size: 28),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(28, 18, 28, 16),
                itemCount: appLanguages.length + 1,
                separatorBuilder: (_, index) =>
                    SizedBox(height: index == 0 ? 18 : 12),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Text(
                      'settings_choose_language'.tr(),
                      style: const TextStyle(
                        color: _navy,
                        fontSize: 28,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                      ),
                    );
                  }
                  final language = appLanguages[index - 1];
                  return _LanguageCard(
                    flag: language.flag,
                    label: language.label,
                    selected: _selectedLanguage == language.code,
                    onTap: () =>
                        setState(() => _selectedLanguage = language.code),
                  );
                },
              ),
            ),
            Container(
              color: Colors.white,
              padding: EdgeInsets.fromLTRB(28, 14, 28, bottomInset),
              child: SizedBox(
                height: 56,
                child: FilledButton(
                  onPressed: _onCommencer,
                  style: FilledButton.styleFrom(
                    backgroundColor: _navy,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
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

  Future<void> _onCommencer() async {
    final settings = context.read<SettingsProvider>();
    final userProvider = _userProvider ?? context.read<UserProvider>();
    await settings.setLocaleFromCode(_selectedLanguage);
    if (!mounted) return;

    final isGuest = !userProvider.isAuthenticated || userProvider.user == null;
    if (isGuest) {
      AppNavigation.continueAfterOnboarding(context);
    } else {
      final role = userProvider.user!.role?.toString().toUpperCase() ?? '';
      if (role == 'PRESTATAIRE' && userProvider.isPrestataireActif) {
        context.go(AppRoutes.prestataireHome);
      } else {
        AppNavigation.goHome(context);
      }
    }

    if (!mounted) return;
    final locale = Locale(_selectedLanguage);
    if (context.locale.languageCode != locale.languageCode) {
      await context.setLocale(locale);
    }
  }
}

class _LanguageCard extends StatelessWidget {
  const _LanguageCard({
    required this.flag,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String flag;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  static const _navy = Color(0xFF020B51);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFF3F5FC) : Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? _navy : const Color(0xFFE6E8F0),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Text(flag, style: const TextStyle(fontSize: 26)),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: _navy,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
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
