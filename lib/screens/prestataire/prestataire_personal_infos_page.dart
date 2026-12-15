import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:milleservices/controllers/authController.dart';
import 'package:milleservices/controllers/geocodingController.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/image_helper.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/address_autocomplete_field.dart';
import 'package:milleservices/widgets/app_network_image.dart';
import 'package:provider/provider.dart';

/// Infos personnelles prestataire (maquette activation → photo).
class PrestatairePersonalInfosPage extends StatefulWidget {
  const PrestatairePersonalInfosPage({super.key});

  @override
  State<PrestatairePersonalInfosPage> createState() =>
      _PrestatairePersonalInfosPageState();
}

class _PrestatairePersonalInfosPageState
    extends State<PrestatairePersonalInfosPage> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);
  static const _gold = Color(0xFFFFC83A);
  static const _link = Color(0xFF003FA4);
  static const _fieldBorder = Color(0xFFE2E5EF);

  final _picker = ImagePicker();
  final _auth = Authcontroller();
  final _prenom = TextEditingController();
  final _nom = TextEditingController();
  final _phone = TextEditingController();
  final _metier = TextEditingController();
  final _experience = TextEditingController();
  final _quartier = TextEditingController();
  AddressSelection? _addressSelection;
  bool _uploading = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _prefill());
  }

  void _prefill() {
    final user = context.read<UserProvider>().user;
    if (user == null) return;
    final full = (user.nom ?? '').toString().trim();
    final prenom = (user.prenom ?? '').toString().trim();
    if (prenom.isNotEmpty) {
      _prenom.text = prenom;
      _nom.text = full;
    } else {
      final parts = full.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
      if (parts.length >= 2) {
        _prenom.text = parts.first;
        _nom.text = parts.sublist(1).join(' ');
      } else {
        _prenom.text = full;
      }
    }
    _phone.text = _displayPhone((user.telephone ?? '').toString());
    _metier.text = (user.bio ?? '').toString().trim();
    final years = user.anneesExperience;
    _experience.text = years == null ? '' : '$years';
    _quartier.text = (user.adresse ?? '').toString().trim();
    setState(() {});
  }

  @override
  void dispose() {
    _prenom.dispose();
    _nom.dispose();
    _phone.dispose();
    _metier.dispose();
    _experience.dispose();
    _quartier.dispose();
    super.dispose();
  }

  String _displayPhone(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    var digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('00221')) {
      digits = digits.substring(5);
    } else if (digits.startsWith('221') && digits.length > 9) {
      digits = digits.substring(3);
    }
    if (digits.length != 9) return trimmed;
    return '+221 ${digits.substring(0, 2)} ${digits.substring(2, 5)} '
        '${digits.substring(5, 7)} ${digits.substring(7)}';
  }

  String _initials() {
    final a = _prenom.text.trim();
    final b = _nom.text.trim();
    if (a.isNotEmpty && b.isNotEmpty) {
      return '${a[0]}${b[0]}'.toUpperCase();
    }
    final raw = '$a $b'.trim();
    if (raw.length >= 2) return raw.substring(0, 2).toUpperCase();
    if (raw.isNotEmpty) return raw[0].toUpperCase();
    return 'MS';
  }

  Future<void> _changePhoto() async {
    if (_uploading || _saving) return;
    final users = context.read<UserProvider>();
    final token = users.token;
    if (token == null) {
      Utilities().showMesage(
        context,
        'error',
        'Session expirée. Reconnectez-vous.',
      );
      return;
    }
    try {
      final picked = await ImageHelper.pickImageWithChoice(
        context,
        _picker,
        cropProfile: true,
      );
      if (picked == null || !mounted) return;
      setState(() => _uploading = true);
      var res = await _auth.uploadPhoto(picked.path, token);
      if (res.status == 401) {
        await users.refreshToken();
        if (users.token != null && mounted) {
          res = await _auth.uploadPhoto(picked.path, users.token);
        }
      }
      if (!mounted) return;
      setState(() => _uploading = false);
      if (res.success == true && res.data != null) {
        String? url;
        if (res.data is String) {
          url = res.data as String?;
        } else if (res.data is Map && (res.data as Map).containsKey('url')) {
          url = (res.data as Map)['url'] as String?;
        }
        if (url != null && url.isNotEmpty) {
          final saved = await users.updateAvatarUrl(url);
          if (!mounted) return;
          Utilities().showMesage(
            context,
            saved ? 'success' : 'error',
            saved
                ? 'presta_photo_updated'.tr()
                : 'presta_avatar_save_failed'.tr(),
          );
          return;
        }
      }
      Utilities().showMesage(
        context,
        'error',
        Utilities().userMessage(res.message, 'presta_upload_failed'.tr()),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _uploading = false);
      Utilities().showMesage(context, 'error', 'presta_photo_change_error'.tr());
    }
  }

  Future<void> _save() async {
    final users = context.read<UserProvider>();
    if (_saving || _uploading) {
      Utilities().showMesage(context, 'infos', 'Veuillez patienter.');
      return;
    }
    if (users.user == null) {
      Utilities().showMesage(
        context,
        'error',
        'Session expirée. Reconnectez-vous.',
      );
      return;
    }
    final prenom = _prenom.text.trim();
    final nom = _nom.text.trim();
    final fullName = '$prenom $nom'.trim();
    if (fullName.isEmpty) {
      Utilities().showMesage(context, 'error', 'signup_lastname_required'.tr());
      return;
    }
    final experienceRaw = _experience.text.trim();
    final experienceYears =
        experienceRaw.isEmpty ? null : int.tryParse(experienceRaw);
    if (experienceRaw.isNotEmpty &&
        (experienceYears == null ||
            experienceYears < 0 ||
            experienceYears > 60)) {
      Utilities().showMesage(
        context,
        'error',
        'edit_experience_invalid'.tr(),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final adresse = _quartier.text.trim();
      double? lat;
      double? lng;
      if (adresse.length >= 3) {
        final coords = await GeocodingController().resolveCoordinates(
          address: adresse,
          selection: _addressSelection,
        );
        lat = coords?.lat;
        lng = coords?.lng;
      }
      final res = await users.updatePrestataireInfos(
        nomEntreprise: fullName,
        telephone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
        adresse: adresse.isEmpty ? null : adresse,
        bio: _metier.text.trim().isEmpty ? null : _metier.text.trim(),
        anneesExperience: experienceYears,
        latitude: lat,
        longitude: lng,
      );
      if (!mounted) return;
      if (res.success == true) {
        Utilities().showMesage(
          context,
          'success',
          'Informations mises à jour.',
        );
        Navigator.of(context).maybePop();
      } else {
        Utilities().showMesage(
          context,
          'error',
          Utilities().userMessage(res.message, 'presta_operation_failed'.tr()),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final users = context.watch<UserProvider>();
    final photo = (users.avatarUrlForDisplay ?? '').trim();
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Material(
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
                  Expanded(
                    child: Text(
                      'account_personal'.tr(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _navy,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 40),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(22, 20, 22, 24 + bottom),
                children: [
                  Center(
                    child: GestureDetector(
                      onTap: _uploading ? null : _changePhoto,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 110,
                            height: 110,
                            decoration: const BoxDecoration(
                              color: Color(0xFFDCE3F5),
                              shape: BoxShape.circle,
                            ),
                            clipBehavior: Clip.antiAlias,
                            alignment: Alignment.center,
                            child: photo.isNotEmpty
                                ? AppNetworkImage(
                                    url: photo,
                                    width: 110,
                                    height: 110,
                                    fit: BoxFit.cover,
                                  )
                                : Text(
                                    _initials(),
                                    style: const TextStyle(
                                      color: _navy,
                                      fontSize: 34,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                          ),
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: _gold,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _bg,
                                  width: 3,
                                ),
                              ),
                              child: _uploading
                                  ? const Padding(
                                      padding: EdgeInsets.all(8),
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: _navy,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.photo_camera_outlined,
                                      color: Colors.black87,
                                      size: 16,
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: TextButton(
                      onPressed: _uploading ? null : _changePhoto,
                      child: Text(
                        'edit_change_photo'.tr(),
                        style: const TextStyle(
                          color: _link,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _labeledField(
                    label: 'edit_first_name'.tr(),
                    controller: _prenom,
                  ),
                  _labeledField(
                    label: 'edit_last_name'.tr(),
                    controller: _nom,
                  ),
                  _labeledField(
                    label: 'edit_phone'.tr(),
                    controller: _phone,
                    keyboard: TextInputType.phone,
                  ),
                  _labeledField(
                    label: 'edit_metier'.tr(),
                    controller: _metier,
                  ),
                  _labeledField(
                    label: 'edit_experience_years'.tr(),
                    controller: _experience,
                    keyboard: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(2),
                    ],
                  ),
                  Text(
                    'edit_quartier'.tr(),
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  AddressAutocompleteField(
                    controller: _quartier,
                    borderColor: _fieldBorder,
                    fillColor: Colors.white,
                    label: '',
                    labelStyle: const TextStyle(fontSize: 0),
                    placeholder: 'edit_quartier'.tr(),
                    textfieldStyle: const TextStyle(
                      color: _navy,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                    placeholderStyle: const TextStyle(
                      color: _muted,
                      fontSize: 15,
                    ),
                    height: 54,
                    width: double.infinity,
                    inset: false,
                    radius: 14,
                    onSelectionChanged: (selection) {
                      _addressSelection = selection;
                    },
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    height: 56,
                    child: FilledButton(
                      onPressed: (_saving || _uploading) ? null : _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: _navy,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: _navy.withValues(alpha: 0.65),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              'edit_save'.tr(),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                  ),
                  SizedBox(height: keyboard > 0 ? 12 : 0),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _labeledField({
    required String label,
    required TextEditingController controller,
    TextInputType? keyboard,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: _navy,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: controller,
            keyboardType: keyboard,
            inputFormatters: inputFormatters,
            style: const TextStyle(
              color: _navy,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white,
              hintText: label,
              hintStyle: const TextStyle(
                color: _muted,
                fontWeight: FontWeight.w500,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 16,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _fieldBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _fieldBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _navy, width: 1.2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
