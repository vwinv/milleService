import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:milleservices/models/user.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/auth_resume_provider.dart';
import 'package:milleservices/providers/prestationsProvider.dart';
import 'package:milleservices/providers/settings_provider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/router/app_routes.dart';
import 'package:milleservices/controllers/userController.dart';
import 'package:milleservices/screens/particulier/client_addresses_page.dart';
import 'package:milleservices/screens/particulier/client_help_page.dart';
import 'package:milleservices/screens/particulier/referral_page.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:milleservices/services/app_locale.dart';
import 'package:milleservices/services/deactivate_account_flow.dart';
import 'package:milleservices/services/loyalty_rules.dart';
import 'package:milleservices/services/sizeConfig.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/app_network_image.dart';
import 'package:milleservices/widgets/app_permissions_panel.dart';
import 'package:milleservices/widgets/customButton.dart';
import 'package:provider/provider.dart';

class ProfilParticulier extends StatefulWidget {
  const ProfilParticulier({super.key, this.embedded = false, this.onLoggedOut});

  /// Dans l’onglet Compte : pas de page séparée, la barre du bas reste visible.
  final bool embedded;

  /// Après déconnexion, par exemple pour revenir à l’onglet Accueil.
  final VoidCallback? onLoggedOut;

  @override
  State<ProfilParticulier> createState() => _ProfilParticulierState();
}

class _ProfilParticulierState extends State<ProfilParticulier> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);
  static const _gold = Color(0xFFFFC83A);

  int? _unread;
  int? _addressCount;

  final Dio _dio = Dio(
    BaseOptions(
      baseUrl: Utilities().baseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
    ),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    final users = context.read<UserProvider>();
    if (users.user == null) return;
    await users.refreshLoyalty();
    if (!mounted) return;
    final prestations = context.read<PrestationsProvider>();
    if (prestations.myPrestations.isEmpty) {
      await prestations.loadMyPrestations(users);
    }
    await _loadUnread();
    await _loadAddressCount();
  }

  Future<void> _loadAddressCount() async {
    final token = context.read<UserProvider>().token;
    if (token == null || token.isEmpty) return;
    final res = await UserController.instance.listAdresses(token);
    if (!mounted || res.success != true) return;
    final raw = res.data;
    final list = raw is List
        ? raw
        : (raw is Map && raw['data'] is List ? raw['data'] as List : const []);
    setState(() => _addressCount = list.length);
  }

  Future<void> _openAddresses() async {
    final count = await Navigator.of(context).push<int>(
      MaterialPageRoute(builder: (_) => const ClientAddressesPage()),
    );
    if (!mounted) return;
    if (count != null) {
      setState(() => _addressCount = count);
      return;
    }
    await _loadAddressCount();
  }

  Future<void> _loadUnread() async {
    final token = context.read<UserProvider>().token;
    if (token == null || token.isEmpty) return;
    try {
      final res = await _dio.get(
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
          : (raw is List ? raw : const []);
      var count = 0;
      for (final item in list) {
        if (item is Map && item['lu'] != true) count++;
      }
      setState(() => _unread = count);
    } catch (_) {}
  }

  void _openReferral() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ReferralPage()),
    );
  }

  void _openEdit() => AppNavigation.pushEditInfos(context);

  void _openLanguage() {
    final settings = context.read<SettingsProvider>();
    final current =
        settings.selectedLocale?.languageCode ?? context.locale.languageCode;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
      ),
      builder: (sheetContext) {
        final bottom = MediaQuery.viewPaddingOf(sheetContext).bottom;
        final maxH = MediaQuery.sizeOf(sheetContext).height * 0.78;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 10, 20, 12 + bottom),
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
                    'account_language'.tr(),
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: appLanguages.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (_, i) {
                        final language = appLanguages[i];
                        return _LanguageChoice(
                          label: language.label,
                          selected: language.code == current,
                          onTap: () async {
                            Navigator.of(sheetContext).pop();
                            await applyAppLanguage(
                              context,
                              settings,
                              language.code,
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openCurrency() {
    final settings = context.read<SettingsProvider>();
    final current = settings.currencyCode;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
      ),
      builder: (sheetContext) {
        final bottom = MediaQuery.viewPaddingOf(sheetContext).bottom;
        final maxH = MediaQuery.sizeOf(sheetContext).height * 0.78;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 10, 20, 12 + bottom),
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
                    'account_currency'.tr(),
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: AppCurrency.selectable.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (_, i) {
                        final option = AppCurrency.selectable[i];
                        return _LanguageChoice(
                          label: option.label,
                          selected: option.code == current,
                          onTap: () async {
                            Navigator.of(sheetContext).pop();
                            await settings.setCurrencyCode(option.code);
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openPermissions() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const _PermissionsPage()),
    );
  }

  void _openHelp() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ClientHelpPage()),
    );
  }

  Future<void> _logout() async {
    context.read<AuthResumeProvider>().clear();
    await AppNavigation.signOut(context);
    if (!mounted) return;
    final backHome = widget.onLoggedOut;
    if (backHome != null) {
      backHome();
      return;
    }
    context.go(AppRoutes.particulierHome);
  }

  @override
  Widget build(BuildContext context) {
    SizeConfig().init(context);
    final body = _content(context);
    if (widget.embedded) return body;
    return Scaffold(backgroundColor: _bg, body: body);
  }

  Widget _content(BuildContext context) {
    final user = context.watch<UserProvider>().user;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    if (user == null) {
      return _guest(bottom);
    }
    final prestations = context.watch<PrestationsProvider>().myPrestations;
    final providers = <String>{};
    for (final prestation in prestations) {
      final id = prestation.prestataire?.id.trim() ?? '';
      if (id.isNotEmpty) {
        providers.add(id);
      }
    }
    final address = user.adresse?.toString().trim() ?? '';
    final settings = context.watch<SettingsProvider>();
    final languageCode =
        settings.selectedLocale?.languageCode ?? context.locale.languageCode;

    return ColoredBox(
      color: _bg,
      child: ListView(
        padding: EdgeInsets.only(bottom: (widget.embedded ? 118 : 24) + bottom),
        children: [
          _Header(
            user: user,
            avatarUrl: context.watch<UserProvider>().avatarUrlForDisplay,
            requests: prestations.length,
            providers: providers.length,
            memberSince: _memberSince(user.createdAt),
            showBack: !widget.embedded && context.canPop(),
            onBack: () => context.pop(),
            onEdit: _openEdit,
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _ReferralBanner(
              points: user.points,
              onTap: _openReferral,
            ),
          ),
          _sectionLabel('account_section_account'.tr()),
          _group([
            _Row(
              icon: Icons.person_outline,
              iconBg: const Color(0xFFEEF0FF),
              iconColor: _navy,
              title: 'account_personal'.tr(),
              onTap: _openEdit,
            ),
            _Row(
              icon: Icons.location_on_outlined,
              iconBg: const Color(0xFFE5F6EE),
              iconColor: const Color(0xFF1B8A5A),
              title: 'account_addresses'.tr(),
              value: '${_addressCount ?? (address.isEmpty ? 0 : 1)}',
              onTap: _openAddresses,
            ),
            _Row(
              icon: Icons.card_giftcard_outlined,
              iconBg: const Color(0xFFFFF6DC),
              iconColor: const Color(0xFFE0A100),
              title: 'referral_title'.tr(),
              value: 'account_points'.tr(
                namedArgs: {'count': '${user.points}'},
              ),
              onTap: _openReferral,
            ),
          ]),
          _sectionLabel('account_section_preferences'.tr()),
          _group([
            _Row(
              icon: Icons.language,
              iconBg: const Color(0xFFE7F0FF),
              iconColor: const Color(0xFF3D5AFE),
              title: 'account_language'.tr(),
              value: appLanguageLabel(languageCode),
              onTap: _openLanguage,
            ),
            _Row(
              icon: Icons.payments_outlined,
              iconBg: const Color(0xFFE6F7FB),
              iconColor: const Color(0xFF1493A8),
              title: 'account_currency'.tr(),
              value: AppCurrency.label(settings.currencyCode),
              onTap: _openCurrency,
            ),
            _Row(
              icon: Icons.notifications_none,
              iconBg: const Color(0xFFFDECEC),
              iconColor: const Color(0xFFE53935),
              title: 'notif_title'.tr(),
              value: _unreadLabel(_unread),
              onTap: () => AppNavigation.pushNotifications(context),
            ),
            _Row(
              icon: Icons.settings_outlined,
              iconBg: const Color(0xFFF3EEFF),
              iconColor: const Color(0xFF7B61FF),
              title: 'account_permissions'.tr(),
              onTap: _openPermissions,
            ),
          ]),
          _sectionLabel('account_section_help'.tr()),
          _group([
            _Row(
              icon: Icons.help_outline,
              iconBg: const Color(0xFFE7F6EE),
              iconColor: const Color(0xFF1B8A5A),
              title: 'account_help'.tr(),
              onTap: _openHelp,
            ),
          ]),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                onTap: _logout,
                borderRadius: BorderRadius.circular(18),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'account_logout'.tr(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFE53935),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const DeleteAccountButton(),
        ],
      ),
    );
  }

  Widget _sectionLabel(String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
      child: Text(
        label,
        style: const TextStyle(
          color: _muted,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _group(List<_Row> rows) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0)
                const Divider(height: 1, indent: 68, color: Color(0xFFF0F1F6)),
              rows[i],
            ],
          ],
        ),
      ),
    );
  }

  String? _unreadLabel(int? count) {
    if (count == null || count <= 0) return null;
    if (count == 1) return 'account_unread_one'.tr();
    return 'account_unread'.tr(namedArgs: {'count': '$count'});
  }

  String _memberSince(dynamic raw) {
    final parsed = raw is DateTime
        ? raw
        : DateTime.tryParse(raw?.toString() ?? '');
    if (parsed == null) return '—';
    final text = DateFormat(
      'MMM y',
      context.locale.toString(),
    ).format(parsed.toLocal());
    if (text.isEmpty) return text;
    return text[0].toUpperCase() + text.substring(1);
  }

  Widget _guest(double bottom) {
    return ColoredBox(
      color: _bg,
      child: ListView(
        padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + bottom),
        children: [
          Text(
            'account_title'.tr(),
            style: const TextStyle(
              color: _navy,
              fontSize: 30,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'profil_guest_subtitle'.tr(),
            style: const TextStyle(color: _muted, fontSize: 15, height: 1.35),
          ),
          const SizedBox(height: 24),
          CustomButton(
            onTap: () => AppNavigation.goParticulierLogin(context),
            color: _navy,
            borderColor: _navy,
            width: double.infinity,
            height: 52,
            borderRadius: 16,
            title: Center(
              child: Text(
                'login'.tr(),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          CustomButton(
            onTap: () => AppNavigation.goParticulierSignUp(context),
            color: _gold,
            borderColor: _gold,
            width: double.infinity,
            height: 52,
            borderRadius: 16,
            title: Center(
              child: Text(
                'signup'.tr(),
                style: const TextStyle(
                  color: _navy,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LanguageChoice extends StatelessWidget {
  const _LanguageChoice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFF0F2FF) : Colors.white,
      elevation: selected ? 0 : 1.5,
      shadowColor: const Color(0x1A020B51),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? _ProfilParticulierState._navy
                  : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _ProfilParticulierState._navy,
                    width: 2.2,
                  ),
                ),
                alignment: Alignment.center,
                child: selected
                    ? Container(
                        width: 12,
                        height: 12,
                        decoration: const BoxDecoration(
                          color: _ProfilParticulierState._navy,
                          shape: BoxShape.circle,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: _ProfilParticulierState._navy,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.user,
    required this.avatarUrl,
    required this.requests,
    required this.providers,
    required this.memberSince,
    required this.showBack,
    required this.onBack,
    required this.onEdit,
  });

  final User user;
  final String? avatarUrl;
  final int requests;
  final int providers;
  final String memberSince;
  final bool showBack;
  final VoidCallback onBack;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final name = '${user.prenom ?? ''} ${user.nom ?? ''}'.trim();
    final phone = _phone(user.telephone?.toString() ?? '');
    return Container(
      decoration: const BoxDecoration(
        color: _ProfilParticulierState._navy,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -46,
            top: -18,
            child: Container(
              width: 190,
              height: 190,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF24306E),
              ),
            ),
          ),
          Positioned(
            right: 28,
            top: 36,
            child: Container(
              width: 120,
              height: 120,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF1A245C),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, top + 12, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showBack)
                  IconButton(
                    onPressed: onBack,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    icon: const Icon(
                      Icons.chevron_left,
                      color: Colors.white,
                      size: 30,
                    ),
                  ),
                Text(
                  'account_title'.tr(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 30,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    _Avatar(name: name, url: avatarUrl),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name.isEmpty ? '—' : name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (phone.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              phone,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFC9CDE8),
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Material(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        onTap: onEdit,
                        borderRadius: BorderRadius.circular(20),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Text(
                            'account_edit'.tr(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                  child: Row(
                    children: [
                      _Stat('$requests', 'account_requests'.tr()),
                      _statDivider(),
                      _Stat('$providers', 'account_providers'.tr()),
                      _statDivider(),
                      _Stat(memberSince, 'account_member_since'.tr()),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statDivider() {
    return Container(
      width: 1,
      height: 36,
      color: Colors.white.withValues(alpha: 0.18),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFFC9CDE8),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, required this.url});

  final String name;
  final String? url;

  @override
  Widget build(BuildContext context) {
    const size = 64.0;
    final photo = url != null && url!.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: _ProfilParticulierState._gold, width: 2.5),
      ),
      child: ClipOval(
        child: photo
            ? AppNetworkImage(
                url: url!.trim(),
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _letters(size),
              )
            : _letters(size),
      ),
    );
  }

  Widget _letters(double size) {
    final parts = name
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    final letters = parts.isEmpty
        ? '?'
        : (parts.length == 1
                  ? parts.first.substring(0, 1)
                  : '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}')
              .toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: const Color(0xFF141A4A),
      child: Text(
        letters,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 22,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _ReferralBanner extends StatelessWidget {
  const _ReferralBanner({required this.points, required this.onTap});

  final int points;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final amount = LoyaltyRules.referralPoints * LoyaltyRules.pointValueFcfa;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              colors: [Color(0xFFFFD45A), Color(0xFFFFB703)],
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33FFB703),
                blurRadius: 16,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.card_giftcard,
                    color: Color(0xFFE53935),
                    size: 26,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'account_referral_title'.tr(),
                        style: const TextStyle(
                          color: _ProfilParticulierState._navy,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'account_referral_body'.tr(
                          namedArgs: {'amount': '$amount'},
                        ),
                        style: const TextStyle(
                          color: _ProfilParticulierState._navy,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: _ProfilParticulierState._navy,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'account_points'.tr(namedArgs: {'count': '$points'}),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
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

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    this.value,
    this.onTap,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _ProfilParticulierState._navy,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (value != null && value!.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(
                value!,
                style: const TextStyle(
                  color: _ProfilParticulierState._muted,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (onTap != null) ...[
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right,
                color: Color(0xFFC5C8D4),
                size: 22,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PermissionsPage extends StatelessWidget {
  const _PermissionsPage();

  @override
  Widget build(BuildContext context) {
    final _ = context.locale;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      backgroundColor: _ProfilParticulierState._bg,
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
                              color: _ProfilParticulierState._navy,
                              size: 28,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Text(
                    'account_permissions'.tr(),
                    style: const TextStyle(
                      color: _ProfilParticulierState._navy,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(20, 8, 8, 24 + bottom),
                children: const [AppPermissionsPanel(bare: true)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _phone(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  var digits = trimmed.replaceAll(RegExp(r'\D'), '');
  if (digits.startsWith('00221')) {
    digits = digits.substring(5);
  } else if (digits.startsWith('221') && digits.length > 9) {
    digits = digits.substring(3);
  }
  if (digits.length != 9) return trimmed;
  return '+221 ${digits.substring(0, 2)} ${digits.substring(2, 5)} ${digits.substring(5, 7)} ${digits.substring(7)}';
}
