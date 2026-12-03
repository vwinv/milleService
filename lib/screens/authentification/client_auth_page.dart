import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:milleservices/controllers/geocodingController.dart';
import 'package:milleservices/models/user.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/router/app_routes.dart';
import 'package:milleservices/services/default_phone_country.dart';
import 'package:milleservices/services/phone_countries.dart';
import 'package:milleservices/widgets/phone_country_sheet.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/address_autocomplete_field.dart';
import 'package:provider/provider.dart';

enum ClientAuthRole { particulier, prestataire }

/// Connexion et inscription (particulier ou prestataire), même écran.
class ClientAuthPage extends StatefulWidget {
  const ClientAuthPage({
    super.key,
    this.initialSignUp = false,
    this.role = ClientAuthRole.particulier,
  });

  final bool initialSignUp;
  final ClientAuthRole role;

  @override
  State<ClientAuthPage> createState() => _ClientAuthPageState();
}

class _ClientAuthPageState extends State<ClientAuthPage> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);
  static const _field = Color(0xFFF3F5FA);

  late bool _signUp;
  final _first = TextEditingController();
  final _last = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _address = TextEditingController();
  final _referral = TextEditingController();
  final _referralFocus = FocusNode();
  AddressSelection? _addressSelection;
  PhoneCountry _country = syncDefaultPhoneCountry();
  bool _hidePassword = true;
  bool _hideConfirm = true;
  bool _formattingPhone = false;
  bool _userPickedCountry = false;

  @override
  void initState() {
    super.initState();
    _signUp = widget.initialSignUp;
    _phone.addListener(_formatPhone);
    _resolveCountryFromLocation();
  }

  Future<void> _resolveCountryFromLocation() async {
    final resolved = await resolveDefaultPhoneCountry();
    if (!mounted || _userPickedCountry || _phone.text.trim().isNotEmpty) {
      return;
    }
    if (resolved.iso == _country.iso) return;
    setState(() => _country = resolved);
    _formatPhone();
  }

  @override
  void dispose() {
    _phone.removeListener(_formatPhone);
    _first.dispose();
    _last.dispose();
    _phone.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    _address.dispose();
    _referralFocus.dispose();
    _referral.dispose();
    super.dispose();
  }

  String _digits(String raw) => raw.replaceAll(RegExp(r'\D'), '');

  void _formatPhone() {
    if (_formattingPhone) return;
    var digits = _digits(_phone.text);
    if (digits.startsWith('0')) digits = digits.substring(1);
    if (digits.length > _country.max) {
      digits = digits.substring(0, _country.max);
    }
    final formatted = _country.iso == 'SN' ? _group(digits) : _groupLoose(digits);
    if (_phone.text == formatted) return;
    _formattingPhone = true;
    _phone.value = TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
    _formattingPhone = false;
  }

  String _group(String digits) {
    final parts = <String>[];
    const sizes = [2, 3, 2, 2];
    var index = 0;
    for (final size in sizes) {
      if (index >= digits.length) break;
      final end = index + size > digits.length ? digits.length : index + size;
      parts.add(digits.substring(index, end));
      index = end;
    }
    return parts.join(' ');
  }

  String _groupLoose(String digits) {
    final parts = <String>[];
    for (var index = 0; index < digits.length; index += 3) {
      final end = index + 3 > digits.length ? digits.length : index + 3;
      parts.add(digits.substring(index, end));
    }
    return parts.join(' ');
  }

  String _nationalDigits() {
    var digits = _digits(_phone.text);
    if (digits.startsWith('0')) digits = digits.substring(1);
    return digits;
  }

  /// Numéro enregistré : indicatif inclus, par exemple +221771234567.
  String? _internationalNumber() {
    final digits = _nationalDigits();
    if (digits.length < _country.min || digits.length > _country.max) {
      return null;
    }
    return '+${_country.dial}$digits';
  }

  String _phoneHint() {
    if (_country.iso == 'SN') return 'auth_phone_hint'.tr();
    return _groupLoose('0' * _country.max);
  }

  Future<void> _openCountries() async {
    final selected = await showPhoneCountryPicker(context);
    if (selected == null || !mounted) return;
    setState(() {
      _country = selected;
      _userPickedCountry = true;
    });
    _formatPhone();
  }

  void _error(String message) {
    Utilities().showMesage(context, 'error', message);
  }

  bool get _isPrestataire => widget.role == ClientAuthRole.prestataire;

  String get _apiRole => _isPrestataire ? 'PRESTATAIRE' : 'PARTICULIER';

  void _close() {
    if (_isPrestataire) {
      if (context.canPop()) {
        context.pop();
        return;
      }
      AppNavigation.goChooseProfile(context);
      return;
    }
    AppNavigation.closeParticulierLogin(context);
  }

  Future<void> _login() async {
    final users = context.read<UserProvider>();
    if (users.isLoading) return;
    final phone = _internationalNumber();
    if (phone == null) {
      _error('auth_phone_invalid'.tr());
      return;
    }
    if (_password.text.isEmpty) {
      _error('signup_password_required'.tr());
      return;
    }
    final res = await users.login(phone, _password.text, role: _apiRole);
    if (!mounted) return;
    if (res.success == true) {
      if (!_isPrestataire) {
        await AppNavigation.markParticulierOnboardingDone(context);
        if (!mounted) return;
      }
      Utilities().showMesage(context, 'success', 'login_success'.tr());
      AppNavigation.continueAfterAuth(context);
      return;
    }
    final message = res.message?.toString().trim() ?? '';
    _error(message.isEmpty ? 'login_failed'.tr() : message);
  }

  Future<void> _register() async {
    final users = context.read<UserProvider>();
    if (users.isLoading) return;
    final first = _first.text.trim();
    final last = _last.text.trim();
    final phone = _internationalNumber();
    final email = _email.text.trim();
    final address = _address.text.trim();
    if (first.isEmpty) {
      _error('signup_firstname_required'.tr());
      return;
    }
    if (last.isEmpty) {
      _error('signup_lastname_required'.tr());
      return;
    }
    if (phone == null) {
      _error('auth_phone_invalid'.tr());
      return;
    }
    if (email.isNotEmpty &&
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _error('edit_email_invalid'.tr());
      return;
    }
    if (_password.text.length < 8) {
      _error(
        _password.text.isEmpty
            ? 'signup_password_required'.tr()
            : 'signup_password_min_length'.tr(),
      );
      return;
    }
    if (_confirm.text != _password.text) {
      _error('signup_passwords_not_matching'.tr());
      return;
    }
    if (address.length < 3) {
      _error('signup_address_required'.tr());
      return;
    }

    users.setLoading(true);
    try {
      final coords = await GeocodingController().resolveCoordinates(
        address: address,
        selection: _addressSelection,
      );
      if (!mounted) return;
      final user = User.fromJson({
        'email': email,
        'prenom': first,
        'nom': last,
        'telephone': phone,
        'adresse': address,
        if (coords != null) 'latitude': coords.lat,
        if (coords != null) 'longitude': coords.lng,
        'role': _apiRole,
      });
      final res = await users.signUp(
        user,
        _password.text,
        codeParrain: _referral.text,
        manageLoading: false,
      );
      if (!mounted) return;
      if (res.success == true) {
        if (!_isPrestataire) {
          await AppNavigation.markParticulierOnboardingDone(context);
          if (!mounted) return;
        }
        Utilities().showMesage(context, 'success', 'signup_success'.tr());
        AppNavigation.continueAfterAuth(context);
        return;
      }
      final message = res.message?.toString().trim() ?? '';
      _error(message.isEmpty ? 'signup_failed'.tr() : message);
    } catch (_) {
      if (!mounted) return;
      _error('signup_failed'.tr());
    } finally {
      users.setLoading(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loading = context.watch<UserProvider>().isLoading;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      backgroundColor: _bg,
      body: Stack(
        children: <Widget>[
          const Positioned(
            top: -78,
            right: -46,
            child: _SoftBlob(size: 220, color: Color(0xFFF4E4D0)),
          ),
          const Positioned(
            top: 150,
            left: -90,
            child: _SoftBlob(size: 170, color: Color(0xFFF7EBDD)),
          ),
        ].followedBy([
          SafeArea(
            child: ListView(
              // Pas de onDrag : sinon le scroll pour voir les adresses
              // ferme le clavier et fait disparaître les suggestions.
              padding: EdgeInsets.fromLTRB(20, 6, 20, 32 + bottom),
              children: [
                Row(
                  children: [
                    Image.asset(Utilities().brandLogo, height: 52),
                    if (!_isPrestataire) ...[
                      const Spacer(),
                      Material(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        elevation: 2,
                        shadowColor: const Color(0x1A020B51),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: _close,
                          child: const SizedBox(
                            width: 42,
                            height: 42,
                            child: Icon(Icons.close, color: _navy, size: 22),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: Image.asset(
                    '${Utilities().imagePath}auth_hero.jpg',
                    height: 196,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: 18),
            Text(
              _signUp ? 'auth_signup_title'.tr() : 'auth_login_title'.tr(),
              style: const TextStyle(
                color: _navy,
                fontSize: 28,
                height: 1.15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _signUp
                  ? (_isPrestataire
                      ? 'auth_signup_subtitle_prestataire'.tr()
                      : 'auth_signup_subtitle'.tr())
                  : (_isPrestataire
                      ? 'auth_login_subtitle_prestataire'.tr()
                      : 'auth_login_subtitle'.tr()),
              style: const TextStyle(
                color: _muted,
                fontSize: 15,
                height: 1.35,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 18),
            _Segment(
              signUp: _signUp,
              onChanged: (value) => setState(() => _signUp = value),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                children: [
                  if (_signUp) ...[
                    Row(
                      children: [
                        Expanded(
                          child: _box(
                            controller: _first,
                            hint: 'signup_firstname_label'.tr(),
                            icon: Icons.person_outline,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _box(
                            controller: _last,
                            hint: 'signup_lastname_label'.tr(),
                            icon: Icons.person_outline,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  _phoneBox(),
                  if (_signUp) ...[
                    const SizedBox(height: 10),
                    _box(
                      controller: _email,
                      hint: 'auth_email_optional'.tr(),
                      icon: Icons.mail_outline,
                      keyboard: TextInputType.emailAddress,
                    ),
                  ],
                  const SizedBox(height: 10),
                  _box(
                    controller: _password,
                    hint: 'signup_password_label'.tr(),
                    icon: Icons.lock_outline,
                    obscure: _hidePassword,
                    suffix: _eye(
                      hidden: _hidePassword,
                      onTap: () =>
                          setState(() => _hidePassword = !_hidePassword),
                    ),
                  ),
                  if (_signUp) ...[
                    const SizedBox(height: 10),
                    _box(
                      controller: _confirm,
                      hint: 'signup_password_confirm_label'.tr(),
                      icon: Icons.lock_outline,
                      obscure: _hideConfirm,
                      suffix: _eye(
                        hidden: _hideConfirm,
                        onTap: () =>
                            setState(() => _hideConfirm = !_hideConfirm),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _addressBox(),
                    const SizedBox(height: 10),
                    _referralBox(),
                  ] else
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () =>
                            context.push(AppRoutes.forgotPassword),
                        child: Text(
                          'login_forgot_password'.tr(),
                          style: const TextStyle(
                            color: _navy,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 56,
              child: FilledButton(
                onPressed: loading ? null : (_signUp ? _register : _login),
                style: FilledButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: _navy.withValues(alpha: 0.6),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                child: loading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _signUp
                                ? 'auth_create_account'.tr()
                                : 'auth_sign_in'.tr(),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.arrow_forward, size: 18),
                        ],
                      ),
              ),
            ),
          ],
            ),
          ),
        ]).toList(),
      ),
    );
  }

  Widget _phoneBox() {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: _field,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.phone_outlined, color: _navy, size: 20),
          const SizedBox(width: 6),
          InkWell(
            onTap: _openCountries,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_country.flag, style: const TextStyle(fontSize: 18)),
                  const SizedBox(width: 4),
                  Text(
                    '+${_country.dial}',
                    style: const TextStyle(
                      color: _navy,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  const Icon(Icons.expand_more, color: _navy, size: 18),
                ],
              ),
            ),
          ),
          Container(
            width: 1,
            height: 22,
            margin: const EdgeInsets.symmetric(horizontal: 10),
            color: const Color(0xFFD5D8E4),
          ),
          Expanded(
            child: TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d ]'))],
              style: const TextStyle(
                color: _navy,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: _phoneHint(),
                hintStyle: const TextStyle(
                  color: _muted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _addressBox() {
    return Container(
      padding: const EdgeInsets.only(left: 14),
      decoration: BoxDecoration(
        color: _field,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.location_on_outlined, color: _navy, size: 20),
          Expanded(
            child: AddressAutocompleteField(
              controller: _address,
              inset: false,
              radius: 16,
              borderColor: Colors.transparent,
              fillColor: Colors.transparent,
              label: '',
              labelStyle: const TextStyle(fontSize: 0),
              placeholder: 'signup_address_label'.tr(),
              textfieldStyle: const TextStyle(
                color: _navy,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
              placeholderStyle: const TextStyle(
                color: _muted,
                fontWeight: FontWeight.w500,
              ),
              height: 56,
              width: double.infinity,
              onSelectionChanged: (selection) => _addressSelection = selection,
            ),
          ),
        ],
      ),
    );
  }

  Widget _referralBox() {
    return Container(
      height: 64,
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF6D4),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          const Text('🎁', style: TextStyle(fontSize: 30, height: 1)),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onTap: () => _referralFocus.requestFocus(),
              child: Container(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: TextField(
                  focusNode: _referralFocus,
                  controller: _referral,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.none,
                  inputFormatters: const [_ReferralCodeFormatter()],
                  scrollPadding: const EdgeInsets.only(bottom: 160),
                  style: const TextStyle(
                    color: _navy,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: 'auth_referral_optional'.tr(),
                    hintStyle: const TextStyle(
                      color: Color(0xFFB0B3C0),
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _box({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    Widget? suffix,
    TextInputType? keyboard,
  }) {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: _field,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, color: _navy, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              obscureText: obscure,
              keyboardType: keyboard,
              style: const TextStyle(
                color: _navy,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: const TextStyle(
                  color: _muted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          ?suffix,
        ],
      ),
    );
  }

  Widget _eye({required bool hidden, required VoidCallback onTap}) {
    return IconButton(
      onPressed: onTap,
      icon: Icon(
        hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        color: _muted,
        size: 20,
      ),
    );
  }
}

/// Majuscules sans TextCapitalization.characters : sur iPhone, ce mode
/// avale les frappes dans un champ court.
class _ReferralCodeFormatter extends TextInputFormatter {
  const _ReferralCodeFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text.toUpperCase();
    return newValue.copyWith(
      text: text,
      selection: newValue.selection,
      composing: TextRange.empty,
    );
  }
}

class _SoftBlob extends StatelessWidget {
  const _SoftBlob({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.signUp, required this.onChanged});

  final bool signUp;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFE7E9F2),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          _tab('auth_tab_login'.tr(), !signUp, () => onChanged(false)),
          _tab('auth_tab_signup'.tr(), signUp, () => onChanged(true)),
        ],
      ),
    );
  }

  Widget _tab(String label, bool selected, VoidCallback onTap) {
    return Expanded(
      child: Material(
        color: selected ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(13),
        elevation: selected ? 1 : 0,
        shadowColor: const Color(0x14000000),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(13),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: selected
                    ? _ClientAuthPageState._navy
                    : _ClientAuthPageState._muted,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
