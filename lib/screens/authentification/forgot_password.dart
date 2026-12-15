import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/default_phone_country.dart';
import 'package:milleservices/services/phone_countries.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/phone_country_sheet.dart';
import 'package:provider/provider.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);
  static const _field = Color(0xFFF3F5FA);

  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  PhoneCountry _country = syncDefaultPhoneCountry();
  bool _hidePassword = true;
  bool _formattingPhone = false;
  bool _userPickedCountry = false;
  /// 0 = demande OTP, 1 = code + nouveau mot de passe
  int _step = 0;
  String? _feedback;
  bool _feedbackOk = false;

  @override
  void initState() {
    super.initState();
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
    _phone.dispose();
    _code.dispose();
    _password.dispose();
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

  String? _internationalNumber() {
    var digits = _digits(_phone.text);
    if (digits.startsWith('0')) digits = digits.substring(1);
    if (digits.length < _country.min || digits.length > _country.max) {
      return null;
    }
    return '+${_country.dial}$digits';
  }

  String _phoneHint() {
    if (_country.iso == 'SN') return 'auth_phone_hint'.tr();
    return _groupLoose('0' * _country.max);
  }

  void _show(String type, String message) {
    final text = Utilities().userMessage(
      message,
      type == 'success'
          ? 'Opération réussie.'
          : 'Une erreur est survenue. Réessayez.',
    );
    if (mounted) {
      setState(() {
        _feedback = text;
        _feedbackOk = type == 'success';
      });
    }
    Utilities().showMesage(context, type, text);
  }

  void _error(String message) => _show('error', message);

  Future<void> _openCountries() async {
    final selected = await showPhoneCountryPicker(context);
    if (selected == null || !mounted) return;
    setState(() {
      _country = selected;
      _userPickedCountry = true;
    });
    _formatPhone();
  }

  Future<void> _requestCode() async {
    final users = context.read<UserProvider>();
    if (users.isLoading) {
      _error('Veuillez patienter.');
      return;
    }
    final phone = _internationalNumber();
    if (phone == null) {
      _error('auth_phone_invalid'.tr());
      return;
    }

    final res = await users.requestPasswordReset(telephone: phone);
    if (!mounted) return;
    final ok = res.success == true;
    _show(
      ok ? 'success' : 'error',
      Utilities().userMessage(
        res.message,
        ok
            ? 'Un code a été envoyé par SMS.'
            : 'Impossible d’envoyer le code. Réessayez.',
      ),
    );
    if (ok) {
      setState(() => _step = 1);
    }
  }

  Future<void> _confirmReset() async {
    final users = context.read<UserProvider>();
    if (users.isLoading) {
      _error('Veuillez patienter.');
      return;
    }
    final phone = _internationalNumber();
    final code = _code.text.trim();
    if (phone == null) {
      _error('auth_phone_invalid'.tr());
      return;
    }
    if (code.length != 6) {
      _error('Entrez le code à 6 chiffres reçu.');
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

    final res = await users.confirmPasswordReset(
      telephone: phone,
      code: code,
      newPassword: _password.text,
    );
    if (!mounted) return;
    final ok = res.success == true;
    _show(
      ok ? 'success' : 'error',
      Utilities().userMessage(
        res.message,
        ok ? 'forgot_success'.tr() : 'forgot_failed'.tr(),
      ),
    );
    if (ok) AppNavigation.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final loading = context.watch<UserProvider>().isLoading;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      backgroundColor: _bg,
      body: Stack(
        children: [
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
          SafeArea(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(20, 6, 20, 32 + bottom),
              children: [
                Row(
                  children: [
                    Image.asset(Utilities().brandLogo, height: 52),
                    const Spacer(),
                    Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      elevation: 2,
                      shadowColor: const Color(0x1A020B51),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => AppNavigation.pop(context),
                        child: const SizedBox(
                          width: 42,
                          height: 42,
                          child: Icon(Icons.close, color: _navy, size: 22),
                        ),
                      ),
                    ),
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
                  'forgot_title'.tr(),
                  style: const TextStyle(
                    color: _navy,
                    fontSize: 28,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _step == 0
                      ? 'Entrez votre téléphone pour recevoir un code par SMS.'
                      : 'Saisissez le code reçu, puis votre nouveau mot de passe.',
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 15,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Column(
                    children: [
                      _phoneBox(),
                      if (_step == 1) ...[
                        const SizedBox(height: 10),
                        _box(
                          controller: _code,
                          hint: 'Code à 6 chiffres',
                          icon: Icons.pin_outlined,
                          keyboard: TextInputType.number,
                        ),
                        const SizedBox(height: 10),
                        _box(
                          controller: _password,
                          hint: 'forgot_new_password'.tr(),
                          icon: Icons.lock_outline,
                          obscure: _hidePassword,
                          suffix: IconButton(
                            onPressed: () =>
                                setState(() => _hidePassword = !_hidePassword),
                            icon: Icon(
                              _hidePassword
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              color: _muted,
                              size: 20,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_feedback != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _feedback!,
                    style: TextStyle(
                      color: _feedbackOk
                          ? const Color(0xFF1B8F3A)
                          : const Color(0xFFD21F1F),
                      fontSize: 14,
                      height: 1.35,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                if (_step == 1) ...[
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: loading ? null : _requestCode,
                    child: const Text(
                      'Renvoyer le code',
                      style: TextStyle(
                        color: _navy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  height: 56,
                  child: FilledButton(
                    onPressed: loading
                        ? null
                        : (_step == 0 ? _requestCode : _confirmReset),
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
                                _step == 0
                                    ? 'Recevoir le code'
                                    : 'forgot_submit'.tr(),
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
        ],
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
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[\d ]')),
              ],
              scrollPadding: const EdgeInsets.only(bottom: 120),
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
              scrollPadding: const EdgeInsets.only(bottom: 120),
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
