import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/controllers/prestationsController.dart';
import 'package:milleservices/models/prestation.dart';
import 'package:milleservices/providers/prestationsProvider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/anonymous_identity.dart';
import 'package:provider/provider.dart';

/// Bottom sheet « Notez la prestation » (après paiement confirmé).
Future<bool> showPrestationAvisSheet(
  BuildContext context, {
  required Prestation prestation,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => PrestationAvisSheet(prestation: prestation),
  ).then((value) => value == true);
}

class PrestationAvisSheet extends StatefulWidget {
  const PrestationAvisSheet({super.key, required this.prestation});

  final Prestation prestation;

  @override
  State<PrestationAvisSheet> createState() => _PrestationAvisSheetState();
}

class _PrestationAvisSheetState extends State<PrestationAvisSheet> {
  static const _navy = Color(0xFF020B51);
  static const _yellow = Color(0xFFF6C431);
  static const _muted = Color(0xFF8B8EA3);
  static const _fieldBorder = Color(0xFFE4E6F0);
  static const _anonBg = Color(0xFFEEF0FA);

  int _note = 1;
  bool _anonyme = false;
  bool _submitting = false;
  final _commentaire = TextEditingController();

  @override
  void dispose() {
    _commentaire.dispose();
    super.dispose();
  }

  String get _serviceLabel {
    final fromService = widget.prestation.service?.libelle?.trim();
    if (fromService != null && fromService.isNotEmpty) return fromService;
    final tache = widget.prestation.typeDeTache?.trim();
    if (tache != null && tache.isNotEmpty) return tache;
    return 'Prestation';
  }

  String get _prestataireLabel {
    final nom = widget.prestation.prestataire?.nom?.trim();
    if (nom != null && nom.isNotEmpty) return nom;
    return 'Prestataire';
  }

  String _publicPreviewName(UserProvider user) {
    final prenom = (user.user?.prenom ?? '').toString().trim();
    final nom = (user.user?.nom ?? '').toString().trim();
    if (prenom.isNotEmpty && nom.isNotEmpty) {
      return '$prenom ${nom.substring(0, 1).toUpperCase()}.';
    }
    if (prenom.isNotEmpty) return prenom;
    if (nom.isNotEmpty) return nom;
    return 'Client';
  }

  Future<void> _submit() async {
    if (_note < 1 || _note > 5) {
      Utilities().showMesage(context, 'error', 'deroulement_rate_pick'.tr());
      return;
    }
    final userProvider = context.read<UserProvider>();
    final token = userProvider.token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'deroulement_session_expired'.tr(),
      );
      return;
    }
    setState(() => _submitting = true);
    final res = await PrestationsController.instance.noterPrestation(
      token,
      widget.prestation.id,
      note: _note,
      commentaire: _commentaire.text,
      anonyme: _anonyme,
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (res.success != true) {
      Utilities().showMesage(
        context,
        'error',
        res.message?.toString().isNotEmpty == true
            ? res.message.toString()
            : 'deroulement_rate_error'.tr(),
      );
      return;
    }
    await context.read<PrestationsProvider>().fetchPrestationOnceAndEmit(
      widget.prestation.id,
      token,
    );
    if (!mounted) return;
    Utilities().showMesage(context, 'success', 'deroulement_rate_success'.tr());
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final userProvider = context.watch<UserProvider>();
    final previewName = _publicPreviewName(userProvider);
    final avatarUrl = (userProvider.user?.avatarUrl ?? '').toString().trim();

    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE0E3EE),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'avis_sheet_title'.tr(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _navy,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '$_serviceLabel · $_prestataireLabel',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(5, (index) {
                    final filled = index < _note;
                    return IconButton(
                      onPressed: _submitting
                          ? null
                          : () => setState(() => _note = index + 1),
                      icon: Icon(
                        filled ? Icons.star_rounded : Icons.star_border_rounded,
                        color: filled ? _yellow : const Color(0xFFC5C8D6),
                        size: 40,
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _commentaire,
                  minLines: 3,
                  maxLines: 5,
                  maxLength: 2000,
                  enabled: !_submitting,
                  decoration: InputDecoration(
                    hintText: 'avis_sheet_comment_hint'.tr(),
                    counterText: '',
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.all(16),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: _fieldBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: _fieldBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: _navy, width: 1.4),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  decoration: BoxDecoration(
                    color: _anonBg,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    children: [
                      AnonymousAvatar(
                        name: previewName,
                        avatarUrl: avatarUrl.isEmpty ? null : avatarUrl,
                        anonyme: _anonyme,
                        size: 44,
                        fallbackBackground: Colors.white,
                        initialsSize: 13,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'avis_sheet_hide_identity'.tr(),
                              style: const TextStyle(
                                color: _navy,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 4),
                            AnonymousBlurredText(
                              text: 'avis_sheet_publish_as'.tr(
                                namedArgs: {'name': previewName},
                              ),
                              anonyme: _anonyme,
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 13,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: _anonyme,
                        activeColor: _navy,
                        onChanged: _submitting
                            ? null
                            : (value) => setState(() => _anonyme = value),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton(
                    onPressed: _submitting ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _yellow,
                      foregroundColor: _navy,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(28),
                      ),
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.4),
                          )
                        : Text(
                            'avis_sheet_submit'.tr(),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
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

