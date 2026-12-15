import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:milleservices/controllers/authController.dart';
import 'package:milleservices/controllers/prestatairesController.dart';
import 'package:milleservices/models/prestataire_document.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/document_picker_helper.dart';
import 'package:milleservices/services/pick_file_name.dart';
import 'package:milleservices/services/prestataire_required_documents.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:provider/provider.dart';

/// Même écran que « Fournir mes documents », pour compléter / corriger le dossier.
/// Documents validés : verrouillés. Refusés : rouge + motif, remplaçables.
class PrestataireCompleteDocuments extends StatefulWidget {
  const PrestataireCompleteDocuments({super.key});

  @override
  State<PrestataireCompleteDocuments> createState() =>
      _PrestataireCompleteDocumentsState();
}

class _PrestataireCompleteDocumentsState
    extends State<PrestataireCompleteDocuments> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);
  static const _gold = Color(0xFFFFC83A);

  final Map<String, PlatformFile?> _pickedFiles = {};
  final Map<String, PrestataireDocument> _existingByType = {};
  bool _isSubmitting = false;
  bool _loading = true;

  List<Map<String, String>> get _allDocs => prestataireAllDocsCatalog;

  int get _requiredDoneCount => kPrestataireValidationDocTypeCodes
      .where((code) => _hasFileFor(code) || _isValidated(code))
      .length;

  int get _requiredTotal => kPrestataireValidationDocTypeCodes.length;

  double get _progressPercent =>
      _requiredTotal == 0 ? 0 : _requiredDoneCount / _requiredTotal;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDocuments());
  }

  Future<void> _loadDocuments() async {
    final userProvider = context.read<UserProvider>();
    await userProvider.syncPrestataireVerificationIfNeeded();
    if (!mounted) return;
    final existing = <String, PrestataireDocument>{};
    for (final doc in userProvider.prestataireDocuments) {
      if (doc.fichierUrl.trim().isEmpty) continue;
      existing[doc.typeCode] = doc;
    }
    setState(() {
      _existingByType
        ..clear()
        ..addAll(existing);
      _loading = false;
    });
  }

  PrestataireDocument? _existing(String typeCode) => _existingByType[typeCode];

  String? _displayFileName(String typeCode) {
    final picked = _pickedFiles[typeCode];
    if (picked != null && picked.name.isNotEmpty) return picked.name;
    final existing = _existing(typeCode);
    final name = existing?.nomFichier?.trim();
    if (name != null && name.isNotEmpty) return name;
    if (existing != null) return 'presta_doc_uploaded'.tr();
    return null;
  }

  bool _isValidated(String typeCode) =>
      _existing(typeCode)?.statut.toString().toUpperCase() == 'VALIDE';

  bool _hasFileFor(String typeCode) =>
      _pickedFiles[typeCode] != null || _existingByType.containsKey(typeCode);

  bool _canPick(String typeCode) => !_isValidated(typeCode);

  Future<void> _pickFileFor(String typeCode) async {
    if (!_canPick(typeCode) || _isSubmitting) return;
    final file = await DocumentPickerHelper.pickDocument(context);
    if (!mounted || file == null) return;
    setState(() => _pickedFiles[typeCode] = file);
  }

  Future<void> _onSubmit() async {
    if (_pickedFiles.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'presta_complete_docs_nothing_to_save'.tr(),
      );
      return;
    }

    final userProvider = context.read<UserProvider>();
    final documents = <Map<String, String>>[];
    setState(() => _isSubmitting = true);
    try {
      for (final entry in _pickedFiles.entries) {
        final typeCode = entry.key;
        final picked = entry.value;
        if (picked == null || _isValidated(typeCode)) continue;
        final up = await Authcontroller.instance.uploadDocument(
          path: picked.path,
          bytes: picked.bytes?.isNotEmpty == true ? picked.bytes : null,
          name: safePickFileName(picked),
        );
        if (up.url == null || up.url!.isEmpty) {
          if (!mounted) return;
          final label = kPrestataireDocLabels[typeCode] ?? typeCode;
          Utilities().showMesage(
            context,
            'error',
            up.error ?? 'Échec de l\'upload: $label',
          );
          return;
        }
        documents.add({
          'typeCode': typeCode,
          'fichierUrl': up.url!,
          'nomFichier': picked.name,
        });
      }

      if (documents.isEmpty) {
        if (!mounted) return;
        Utilities().showMesage(
          context,
          'error',
          'presta_complete_docs_nothing_to_save'.tr(),
        );
        return;
      }

      var res = await PrestatairesController.instance.updateMyDocuments(
        token: userProvider.token ?? '',
        documents: documents,
      );
      if (res.status == 401) {
        await userProvider.refreshToken();
        res = await PrestatairesController.instance.updateMyDocuments(
          token: userProvider.token ?? '',
          documents: documents,
        );
      }
      if (!mounted) return;
      if (res.success == true) {
        await userProvider.refreshVerificationStatus();
        if (!mounted) return;
        setState(() {
          _pickedFiles.clear();
          _existingByType
            ..clear()
            ..addEntries(
              userProvider.prestataireDocuments
                  .where((d) => d.fichierUrl.trim().isNotEmpty)
                  .map((d) => MapEntry(d.typeCode, d)),
            );
        });
        Utilities().showMesage(
          context,
          'success',
          'presta_complete_docs_saved'.tr(),
        );
        if (!mounted) return;
        context.pop(true);
      } else {
        Utilities().showMesage(
          context,
          'error',
          Utilities().userMessage(
            res.message,
            'presta_complete_docs_save_failed'.tr(),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final percent = (_progressPercent * 100).round();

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
                      onTap: _isSubmitting
                          ? null
                          : () => Navigator.of(context).maybePop(),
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
                  Text(
                    'presta_docs_title'.tr(),
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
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
                      Container(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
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
                        child: Row(
                          children: [
                            SizedBox(
                              width: 64,
                              height: 64,
                              child: CustomPaint(
                                painter: _RingPainter(
                                  progress: _progressPercent,
                                  trackColor: const Color(0xFFE7E9F2),
                                  progressColor: _gold,
                                ),
                                child: Center(
                                  child: Text(
                                    '$percent%',
                                    style: const TextStyle(
                                      color: _navy,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _progressPercent >= 1
                                        ? 'presta_docs_ready_title'.tr()
                                        : 'presta_docs_todo_title'.tr(),
                                    style: const TextStyle(
                                      color: _navy,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'presta_docs_todo_body'.tr(),
                                    style: const TextStyle(
                                      color: _muted,
                                      fontSize: 13,
                                      height: 1.35,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      for (final doc in _allDocs) ...[
                        _DocStatusCard(
                          title: doc['label']!,
                          optional: !isPrestataireValidationRequiredDocType(
                            doc['typeCode']!,
                          ),
                          fileName: _displayFileName(doc['typeCode']!),
                          statut: _existing(doc['typeCode']!)
                                  ?.statut
                                  .toString()
                                  .toUpperCase() ??
                              '',
                          motifRefus:
                              _existing(doc['typeCode']!)?.motifRefus?.trim(),
                          isPicked: _pickedFiles[doc['typeCode']!] != null,
                          locked: _isValidated(doc['typeCode']!),
                          onPick: () => _pickFileFor(doc['typeCode']!),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ],
                  ),
          ),
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottom),
            child: SizedBox(
              width: double.infinity,
              height: 56,
              child: FilledButton(
                onPressed: (_isSubmitting || _loading || _pickedFiles.isEmpty)
                    ? null
                    : _onSubmit,
                style: FilledButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: _navy.withValues(alpha: 0.65),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                ),
                child: _isSubmitting
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'presta_complete_docs_save'.tr(),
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
}

class _DocStatusCard extends StatelessWidget {
  const _DocStatusCard({
    required this.title,
    required this.optional,
    required this.fileName,
    required this.statut,
    required this.motifRefus,
    required this.isPicked,
    required this.locked,
    required this.onPick,
  });

  final String title;
  final bool optional;
  final String? fileName;
  final String statut;
  final String? motifRefus;
  final bool isPicked;
  final bool locked;
  final VoidCallback onPick;

  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);
  static const _green = Color(0xFF1DBF73);
  static const _red = Color(0xFFE53935);

  bool get _isRefused => statut == 'REFUSE';
  bool get _isValid => statut == 'VALIDE' || locked;
  bool get _isPending => statut == 'EN_ATTENTE' && !isPicked;
  bool get _hasFile => fileName != null && fileName!.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: _isRefused
            ? Border.all(color: _red.withValues(alpha: 0.35))
            : null,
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
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: _isRefused ? _red : _navy,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (optional)
                Text(
                  'presta_doc_optional_label'.tr(),
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _statusChip(),
          if (_isRefused &&
              motifRefus != null &&
              motifRefus!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'presta_docs_refusal_reason'.tr(
                namedArgs: {'reason': motifRefus!},
              ),
              style: const TextStyle(
                color: _red,
                fontSize: 13,
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (_isValid && _hasFile)
            _LockedFileRow(fileName: fileName!)
          else if (_hasFile && !locked)
            _EditableFileRow(
              fileName: fileName!,
              refused: _isRefused,
              onReplace: onPick,
            )
          else
            _AddDashedArea(onTap: onPick, refused: _isRefused),
        ],
      ),
    );
  }

  Widget _statusChip() {
    late final Color bg;
    late final Color fg;
    late final String label;
    if (isPicked) {
      bg = const Color(0xFFFFF3E0);
      fg = const Color(0xFFEF6C00);
      label = 'presta_doc_status_selected'.tr();
    } else if (_isValid) {
      bg = const Color(0xFFE8F8EF);
      fg = _green;
      label = 'presta_doc_status_valid'.tr();
    } else if (_isRefused) {
      bg = const Color(0xFFFFEBEE);
      fg = _red;
      label = 'presta_doc_status_refused'.tr();
    } else if (_isPending) {
      bg = const Color(0xFFFFF3E0);
      fg = const Color(0xFFEF6C00);
      label = 'presta_doc_status_pending'.tr();
    } else {
      bg = const Color(0xFFEEF0F6);
      fg = _muted;
      label = 'presta_doc_missing'.tr();
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _LockedFileRow extends StatelessWidget {
  const _LockedFileRow({required this.fileName});

  final String fileName;

  static const _navy = Color(0xFF020B51);
  static const _green = Color(0xFF1DBF73);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F6FB),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: _green,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.check_rounded, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _navy,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
          const Icon(Icons.lock_outline_rounded, color: Color(0xFF8B8EA3), size: 18),
        ],
      ),
    );
  }
}

class _EditableFileRow extends StatelessWidget {
  const _EditableFileRow({
    required this.fileName,
    required this.refused,
    required this.onReplace,
  });

  final String fileName;
  final bool refused;
  final VoidCallback onReplace;

  static const _navy = Color(0xFF020B51);
  static const _red = Color(0xFFE53935);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: refused ? const Color(0xFFFFEBEE) : const Color(0xFFF5F6FB),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: refused ? _red : _navy,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              refused ? Icons.close_rounded : Icons.insert_drive_file_outlined,
              color: Colors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: refused ? _red : _navy,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
          TextButton(
            onPressed: onReplace,
            child: Text(
              'presta_docs_replace'.tr(),
              style: TextStyle(
                color: refused ? _red : _navy,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddDashedArea extends StatelessWidget {
  const _AddDashedArea({required this.onTap, required this.refused});

  final VoidCallback onTap;
  final bool refused;

  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);
  static const _red = Color(0xFFE53935);

  @override
  Widget build(BuildContext context) {
    final accent = refused ? _red : _navy;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: CustomPaint(
          painter: _DashedBorderPainter(
            color: refused ? _red.withValues(alpha: 0.55) : const Color(0xFFC9CEDD),
            radius: 16,
          ),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
            child: Column(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: refused
                        ? const Color(0xFFFFEBEE)
                        : const Color(0xFFE8ECF8),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.upload_rounded, color: accent, size: 22),
                ),
                const SizedBox(height: 10),
                Text(
                  'presta_docs_add'.tr(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: accent,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'presta_docs_add_hint'.tr(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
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

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide / 2) - 3;
    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    final active = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, track);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.0, 1.0),
      false,
      active,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.progressColor != progressColor;
  }
}

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({
    required this.color,
    required this.radius,
  });

  final Color color;
  final double radius;
  static const strokeWidth = 1.4;
  static const dashWidth = 5.0;
  static const dashSpace = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + dashWidth, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.radius != radius;
  }
}
