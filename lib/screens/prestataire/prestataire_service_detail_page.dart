import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:milleservices/controllers/prestatairesController.dart';
import 'package:milleservices/models/prestataire.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:provider/provider.dart';

/// Configuration des prestations d'un service + prix du déplacement.
class PrestataireServiceDetailPage extends StatefulWidget {
  const PrestataireServiceDetailPage({
    super.key,
    required this.serviceId,
    required this.serviceLibelle,
  });

  final String serviceId;
  final String serviceLibelle;

  @override
  State<PrestataireServiceDetailPage> createState() =>
      _PrestataireServiceDetailPageState();
}

class _RowState {
  _RowState({
    required this.catalogueId,
    required this.libelle,
    this.offreId,
    this.enabled = false,
    String price = '',
  }) : priceController = TextEditingController(text: price);

  final String catalogueId;
  String libelle;
  String? offreId;
  bool enabled;
  final TextEditingController priceController;

  bool get isCustom => catalogueId.isEmpty;

  void dispose() => priceController.dispose();
}

class _PrestataireServiceDetailPageState
    extends State<PrestataireServiceDetailPage> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);
  static const _previewBg = Color(0xFFE8F8EF);
  static const _previewFg = Color(0xFF1B7A45);

  final _controller = PrestatairesController.instance;
  final _rows = <_RowState>[];
  final _deplacementController = TextEditingController();
  final _customNameController = TextEditingController();
  final _customPriceController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _removing = false;

  @override
  void initState() {
    super.initState();
    _deplacementController.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    _deplacementController.dispose();
    _customNameController.dispose();
    _customPriceController.dispose();
    super.dispose();
  }

  Future<String?> _token() async {
    final token = context.read<UserProvider>().token;
    if (token == null || token.isEmpty) return null;
    return token;
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final token = await _token();
    if (!mounted) return;
    final lang = context.locale.languageCode;
    final catalogRes = await _controller.getServicePrestations(
      widget.serviceId,
      lang: lang,
    );
    final byCatalogue = <String, OffrePrestationItem>{};
    final allOffres = <OffrePrestationItem>[];
    double? prixDeplacement;
    if (token != null) {
      final mine = await _controller.getMyCatalogue(token);
      final raw = mine.data;
      if (raw is List) {
        for (final item in raw.whereType<Map>()) {
          final service = PrestataireServiceItem.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (service.id != widget.serviceId) continue;
          prixDeplacement = service.prixDeplacement;
          final prestationsRaw = item['prestations'];
          if (prestationsRaw is! List) continue;
          for (final p in prestationsRaw.whereType<Map>()) {
            final offre = OffrePrestationItem.fromJson(
              Map<String, dynamic>.from(p),
            );
            allOffres.add(offre);
            final cat = offre.cataloguePrestationId?.trim();
            if (cat != null && cat.isNotEmpty) {
              byCatalogue[cat] = offre;
            }
          }
        }
      }
    }

    final catalog = <Map<String, String>>[];
    final data = catalogRes.data;
    if (data is List) {
      for (final item in data.whereType<Map>()) {
        final id = item['id']?.toString().trim() ?? '';
        final libelle = item['libelle']?.toString().trim() ?? '';
        if (libelle.isEmpty) continue;
        catalog.add({'id': id, 'libelle': libelle});
      }
    }

    for (final row in _rows) {
      row.dispose();
    }
    _rows.clear();
    final usedOffreIds = <String>{};
    for (final item in catalog) {
      final id = item['id']!;
      final libelle = item['libelle']!;
      OffrePrestationItem? existing = id.isNotEmpty ? byCatalogue[id] : null;
      if (existing == null) {
        for (final offre in allOffres) {
          if (offre.cataloguePrestationId != null &&
              offre.cataloguePrestationId!.trim().isNotEmpty) {
            continue;
          }
          if (offre.libelle.trim().toLowerCase() == libelle.toLowerCase()) {
            existing = offre;
            break;
          }
        }
      }
      if (existing != null && existing.id.isNotEmpty) {
        usedOffreIds.add(existing.id);
      }
      final active = existing != null && existing.actif;
      _rows.add(
        _RowState(
          catalogueId: id,
          libelle: libelle,
          offreId: existing?.id,
          enabled: active,
          price: existing?.prix != null && existing!.prix! > 0
              ? existing.prix!.toStringAsFixed(0)
              : '',
        ),
      );
    }

    for (final offre in allOffres) {
      if (usedOffreIds.contains(offre.id)) continue;
      final cat = offre.cataloguePrestationId?.trim();
      if (cat != null && cat.isNotEmpty) continue;
      _rows.add(
        _RowState(
          catalogueId: '',
          libelle: offre.libelle,
          offreId: offre.id,
          enabled: offre.actif,
          price: offre.prix != null && offre.prix! > 0
              ? offre.prix!.toStringAsFixed(0)
              : '',
        ),
      );
    }

    _deplacementController.text =
        prixDeplacement != null && prixDeplacement > 0
            ? prixDeplacement.toStringAsFixed(0)
            : '';

    if (!mounted) return;
    setState(() => _loading = false);
  }

  int get _activeCount => _rows.where((r) => r.enabled).length;

  String _fmtAmount(double value) => AppCurrency.formatFromXof(value);

  String get _clientPreview {
    final parts = <String>[];
    final deplacement = double.tryParse(_deplacementController.text.trim());
    var total = 0.0;
    if (deplacement != null && deplacement > 0) {
      parts.add('${widget.serviceLibelle} ${_fmtAmount(deplacement)}');
      total += deplacement;
    }
    for (final row in _rows.where((r) => r.enabled)) {
      final price = double.tryParse(row.priceController.text.trim());
      if (price == null || price <= 0) continue;
      parts.add('${row.libelle.toLowerCase()} ${_fmtAmount(price)}');
      total += price;
    }
    if (parts.isEmpty) {
      return 'presta_services_client_preview_empty'.tr();
    }
    return 'presta_services_client_preview'.tr(
      namedArgs: {
        'details': parts.join(' + '),
        'total': _fmtAmount(total),
      },
    );
  }

  void _addCustomPrestation() {
    final name = _customNameController.text.trim();
    final priceText = _customPriceController.text.trim();
    final price = double.tryParse(priceText);
    if (name.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'presta_services_name_required'.tr(),
      );
      return;
    }
    if (price == null || price <= 0) {
      Utilities().showMesage(
        context,
        'error',
        'presta_services_price_required'.tr(),
      );
      return;
    }
    final duplicate = _rows.any(
      (r) => r.libelle.trim().toLowerCase() == name.toLowerCase(),
    );
    if (duplicate) {
      Utilities().showMesage(
        context,
        'error',
        'presta_services_custom_duplicate'.tr(),
      );
      return;
    }
    setState(() {
      _rows.add(
        _RowState(
          catalogueId: '',
          libelle: name,
          enabled: true,
          price: price.toStringAsFixed(0),
        ),
      );
      _customNameController.clear();
      _customPriceController.clear();
    });
  }

  Future<void> _removeService() async {
    if (_saving || _removing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('presta_services_remove_title'.tr()),
        content: Text(
          'presta_services_remove_body'.tr(
            namedArgs: {'service': widget.serviceLibelle},
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('image_crop_cancel'.tr()),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFE53935)),
            child: Text('presta_services_remove'.tr()),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _removing = true);
    try {
      final token = await _token();
      if (!mounted) return;
      if (token == null) {
        Utilities().showMesage(
          context,
          'error',
          'Session expirée. Reconnectez-vous.',
        );
        return;
      }
      final mine = await _controller.getMyCatalogue(token);
      if (!mounted) return;
      final ids = <String>[];
      final raw = mine.data;
      if (raw is List) {
        for (final item in raw.whereType<Map>()) {
          final id = item['id']?.toString() ?? '';
          if (id.isEmpty || id == widget.serviceId) continue;
          ids.add(id);
        }
      }
      final res = await context.read<UserProvider>().updatePrestataireInfos(
            serviceIds: ids,
          );
      if (!mounted) return;
      if (res.success == true) {
        Utilities().showMesage(
          context,
          'success',
          'presta_services_removed'.tr(),
        );
        Navigator.of(context).pop(true);
      } else {
        Utilities().showMesage(
          context,
          'error',
          Utilities().userMessage(res.message, 'presta_operation_failed'.tr()),
        );
      }
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  Future<void> _save() async {
    if (_saving || _removing) return;
    final token = await _token();
    if (token == null) {
      Utilities().showMesage(
        context,
        'error',
        'Session expirée. Reconnectez-vous.',
      );
      return;
    }
    if (!mounted) return;

    final deplacement = double.tryParse(_deplacementController.text.trim());
    if (deplacement == null || deplacement <= 0) {
      Utilities().showMesage(
        context,
        'error',
        'presta_services_deplacement_required'.tr(),
      );
      return;
    }

    for (final row in _rows.where((r) => r.enabled)) {
      final price = double.tryParse(row.priceController.text.trim());
      if (price == null || price <= 0) {
        Utilities().showMesage(
          context,
          'error',
          'presta_services_price_required_named'.tr(
            namedArgs: {'name': row.libelle},
          ),
        );
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final deplacementRes = await _controller.updatePrixDeplacement(
        token: token,
        serviceId: widget.serviceId,
        prixDeplacement: deplacement,
      );
      if (!deplacementRes.success) {
        if (!mounted) return;
        Utilities().showMesage(
          context,
          'error',
          Utilities().userMessage(
            deplacementRes.message,
            'presta_operation_failed'.tr(),
          ),
        );
        return;
      }

      for (final row in _rows) {
        final price = double.tryParse(row.priceController.text.trim());
        if (row.enabled) {
          final res = row.offreId != null && row.offreId!.isNotEmpty
              ? await _controller.updateOffre(
                  token: token,
                  offreId: row.offreId!,
                  libelle: row.libelle,
                  prix: price,
                  cataloguePrestationId:
                      row.isCustom ? null : row.catalogueId,
                )
              : await _controller.createOffre(
                  token: token,
                  serviceId: widget.serviceId,
                  libelle: row.libelle,
                  prix: price,
                  cataloguePrestationId:
                      row.isCustom ? null : row.catalogueId,
                );
          if (!res.success) {
            if (!mounted) return;
            Utilities().showMesage(
              context,
              'error',
              Utilities().userMessage(
                res.message,
                'presta_operation_failed'.tr(),
              ),
            );
            return;
          }
        } else if (row.offreId != null && row.offreId!.isNotEmpty) {
          final res = await _controller.deleteOffre(
            token: token,
            offreId: row.offreId!,
          );
          if (!res.success) {
            if (!mounted) return;
            Utilities().showMesage(
              context,
              'error',
              Utilities().userMessage(
                res.message,
                'presta_operation_failed'.tr(),
              ),
            );
            return;
          }
        }
      }
      if (!mounted) return;
      Utilities().showMesage(
        context,
        'success',
        'presta_services_saved'.tr(),
      );
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _saving || _removing;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: _bg,
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Material(
                    color: const Color(0xFFEDEFF5),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      onTap: busy
                          ? null
                          : () => Navigator.of(context).maybePop(false),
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
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.serviceLibelle,
                      style: const TextStyle(
                        color: _navy,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                    children: [
                        _DeplacementCard(
                          serviceLibelle: widget.serviceLibelle,
                          controller: _deplacementController,
                        ),
                        const SizedBox(height: 22),
                        Row(
                          children: [
                            Text(
                              'presta_services_prestations'.tr(),
                              style: const TextStyle(
                                color: _navy,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              'presta_services_active_count'.tr(
                                namedArgs: {'count': '$_activeCount'},
                              ),
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (_rows.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              'presta_services_catalog_tasks_empty'.tr(),
                              style: const TextStyle(
                                color: _muted,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          )
                        else
                          Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x12020B51),
                                  blurRadius: 16,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              children: [
                                for (var i = 0; i < _rows.length; i++) ...[
                                  if (i > 0)
                                    const Divider(
                                      height: 1,
                                      color: Color(0xFFE8EAF2),
                                    ),
                                  _PrestationRow(
                                    row: _rows[i],
                                    onChanged: () => setState(() {}),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        const SizedBox(height: 16),
                        _CustomPrestationCard(
                          nameController: _customNameController,
                          priceController: _customPriceController,
                          onAdd: _addCustomPrestation,
                        ),
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                          decoration: BoxDecoration(
                            color: _previewBg,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.verified_user_outlined,
                                color: _previewFg,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    style: const TextStyle(
                                      color: _previewFg,
                                      fontSize: 13,
                                      height: 1.35,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    children: _previewSpans(_clientPreview),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Center(
                          child: TextButton(
                            onPressed: busy ? null : _removeService,
                            child: _removing
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(
                                    'presta_services_remove'.tr(),
                                    style: const TextStyle(
                                      color: Color(0xFFE53935),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
          ),
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottomInset),
            child: SizedBox(
              width: double.infinity,
              height: 56,
              child: FilledButton(
                onPressed: busy || _loading ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: _navy.withValues(alpha: 0.65),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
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
          ),
        ],
      ),
    );
  }

  List<InlineSpan> _previewSpans(String text) {
    final marker = RegExp(r'(\d[\d ]*\s*FCFA)');
    final spans = <InlineSpan>[];
    var start = 0;
    for (final match in marker.allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: text.substring(start, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(0),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      );
      start = match.end;
    }
    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start)));
    }
    return spans;
  }
}

class _DeplacementCard extends StatelessWidget {
  const _DeplacementCard({
    required this.serviceLibelle,
    required this.controller,
  });

  final String serviceLibelle;
  final TextEditingController controller;

  static const _navy = Color(0xFF020B51);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: _navy,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'presta_services_deplacement_label'.tr(
              namedArgs: {'service': serviceLibelle},
            ),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(
                    color: _navy,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              const Text(
                'FCFA',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'presta_services_deplacement_hint'.tr(),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 12,
              height: 1.35,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomPrestationCard extends StatelessWidget {
  const _CustomPrestationCard({
    required this.nameController,
    required this.priceController,
    required this.onAdd,
  });

  final TextEditingController nameController;
  final TextEditingController priceController;
  final VoidCallback onAdd;

  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12020B51),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'presta_services_add_prestation_plus'.tr(),
            style: const TextStyle(
              color: _navy,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: nameController,
                  style: const TextStyle(
                    color: _navy,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: _fieldDecoration(
                    'presta_services_custom_name_hint'.tr(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: priceController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(
                    color: _navy,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: _fieldDecoration(
                    'presta_services_custom_price_hint'.tr(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: _navy,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  onTap: onAdd,
                  borderRadius: BorderRadius.circular(12),
                  child: const SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(Icons.add_rounded, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  InputDecoration _fieldDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(
        color: _muted,
        fontWeight: FontWeight.w500,
        fontSize: 13,
      ),
      filled: true,
      fillColor: const Color(0xFFF5F6FB),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
    );
  }
}

class _PrestationRow extends StatelessWidget {
  const _PrestationRow({required this.row, required this.onChanged});

  final _RowState row;
  final VoidCallback onChanged;

  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Row(
        children: [
          Switch.adaptive(
            value: row.enabled,
            activeThumbColor: Colors.white,
            activeTrackColor: _navy,
            onChanged: (value) {
              row.enabled = value;
              onChanged();
            },
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              row.libelle,
              style: const TextStyle(
                color: _navy,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            '+',
            style: TextStyle(
              color: row.enabled ? _navy : _muted,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 78,
            height: 40,
            child: TextField(
              controller: row.priceController,
              enabled: row.enabled,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _navy,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
              decoration: InputDecoration(
                filled: true,
                fillColor: const Color(0xFFF5F6FB),
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                disabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (_) => onChanged(),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            'F',
            style: TextStyle(
              color: row.enabled ? _navy : _muted,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
