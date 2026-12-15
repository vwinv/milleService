import 'dart:async';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:milleservices/controllers/authController.dart';
import 'package:milleservices/controllers/prestatairesController.dart';
import 'package:milleservices/providers/settings_provider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/router/app_redirect.dart';
import 'package:milleservices/router/app_routes.dart';
import 'package:milleservices/models/prestataire_document.dart';
import 'package:milleservices/services/prestataire_required_documents.dart';
import 'package:milleservices/services/document_picker_helper.dart';
import 'package:milleservices/services/pick_file_name.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:provider/provider.dart';

class PrestataireUploadDocuments extends StatefulWidget {
  const PrestataireUploadDocuments({super.key});

  @override
  State<PrestataireUploadDocuments> createState() =>
      _PrestataireUploadDocumentsState();
}

class _PrestataireUploadDocumentsState extends State<PrestataireUploadDocuments>
    with WidgetsBindingObserver {
  static const _pollInterval = Duration(seconds: 10);

  final Map<String, PlatformFile?> _pickedFiles = {};
  final Map<String, PrestataireDocument> _existingByType = {};
  bool _isSubmitting = false;
  bool _checkingExisting = true;
  bool _statusRequestInFlight = false;
  bool _pickingFile = false;
  Timer? _pollTimer;

  /// Affiché : CNI + optionnels (certificat, diplôme).
  List<Map<String, String>> get _allDocs => prestataireAllDocsCatalog;

  bool get _hasRequiredLocally =>
      kPrestataireValidationDocTypeCodes.every(_hasFileFor);

  int get _requiredDoneCount =>
      kPrestataireValidationDocTypeCodes.where(_hasFileFor).length;

  int get _requiredTotal => kPrestataireValidationDocTypeCodes.length;

  double get _progressPercent =>
      _requiredTotal == 0 ? 0 : _requiredDoneCount / _requiredTotal;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkVerificationStatus(initialLoad: true);
    });
    _pollTimer = Timer.periodic(_pollInterval, (_) {
      _checkVerificationStatus();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_pickingFile && !_isSubmitting) {
      _checkVerificationStatus();
    }
  }

  Future<void> _checkVerificationStatus({bool initialLoad = false}) async {
    if (_statusRequestInFlight || _pickingFile || _isSubmitting) return;
    _statusRequestInFlight = true;

    final userProvider = context.read<UserProvider>();
    final settingsProvider = context.read<SettingsProvider>();
    final data = await userProvider.refreshVerificationStatus();
    _statusRequestInFlight = false;
    if (!mounted) return;

    if (data != null) {
      final statut =
          (data['statutVerification']?.toString().toUpperCase() ?? '');
      final docs = (data['documents'] is List)
          ? data['documents'] as List
          : <dynamic>[];
      final hasRefusedDoc = docs.any((d) {
        final s = d is Map ? d['statut']?.toString().toUpperCase() : null;
        return s == 'REFUSE';
      });

      if (statut == 'REFUSE' || hasRefusedDoc) {
        context.go(AppRoutes.prestataireDocumentsRefused);
        return;
      }
      if (statut == 'VERIFIE') {
        await userProvider.syncPrestataireAbonnementIfNeeded();
        if (!mounted) return;
        context.go(
          homePathForUser(
            userProvider: userProvider,
            settingsProvider: settingsProvider,
          ),
        );
        return;
      }
      if (isPrestatairePastDocumentValidation(userProvider)) {
        context.go(
          homePathForUser(
            userProvider: userProvider,
            settingsProvider: settingsProvider,
          ),
        );
        return;
      }
      // Ne pas quitter automatiquement si CNI complète : l'utilisateur
      // doit pouvoir enchaîner plusieurs sélections puis appuyer sur Enregistrer.
    }

    final existing = <String, PrestataireDocument>{};
    for (final doc in userProvider.prestataireDocuments) {
      if (doc.fichierUrl.trim().isEmpty) continue;
      existing[doc.typeCode] = doc;
    }
    setState(() {
      _existingByType
        ..clear()
        ..addAll(existing);
      if (initialLoad) {
        _checkingExisting = false;
      }
    });
  }

  String? _displayFileName(String typeCode) {
    final picked = _pickedFiles[typeCode];
    if (picked != null && picked.name.isNotEmpty) return picked.name;
    final existing = _existingByType[typeCode];
    final name = existing?.nomFichier?.trim();
    if (name != null && name.isNotEmpty) return name;
    if (existing != null) return 'Document déjà envoyé';
    return null;
  }

  bool _hasFileFor(String typeCode) =>
      _pickedFiles[typeCode] != null || _existingByType.containsKey(typeCode);

  bool _isPendingUpload(String typeCode) => _pickedFiles[typeCode] != null;

  void _syncExistingFromProvider(UserProvider userProvider) {
    final existing = <String, PrestataireDocument>{};
    for (final doc in userProvider.prestataireDocuments) {
      if (doc.fichierUrl.trim().isEmpty) continue;
      existing[doc.typeCode] = doc;
    }
    _existingByType
      ..clear()
      ..addAll(existing);
  }

  List<String> _missingDocLabels() => kPrestataireValidationDocTypeCodes
      .where((code) => !_hasFileFor(code))
      .map((code) => kPrestataireDocLabels[code] ?? code)
      .toList();

  void _leaveToActivation() {
    if (!mounted) return;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    context.go(AppRoutes.prestataireActivation);
  }

  void _mergeUploadedDocumentsLocally(List<Map<String, String>> uploaded) {
    for (final doc in uploaded) {
      final typeCode = doc['typeCode']?.trim();
      final fichierUrl = doc['fichierUrl']?.trim();
      if (typeCode == null || typeCode.isEmpty) continue;
      if (fichierUrl == null || fichierUrl.isEmpty) continue;
      final previous = _existingByType[typeCode];
      _existingByType[typeCode] = PrestataireDocument(
        id: previous?.id ?? '',
        typeCode: typeCode,
        typeLibelle:
            previous?.typeLibelle ??
            kPrestataireDocLabels[typeCode] ??
            typeCode,
        obligatoire: isPrestataireValidationRequiredDocType(typeCode),
        statut: previous?.statut ?? 'EN_ATTENTE',
        fichierUrl: fichierUrl,
        nomFichier: doc['nomFichier'],
        motifRefus: previous?.motifRefus,
        updatedAt: previous?.updatedAt,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF020B51);
    const bg = Color(0xFFF5F6FB);
    const muted = Color(0xFF8B8EA3);
    final bottom = MediaQuery.viewPaddingOf(context).bottom;

    if (_checkingExisting) {
      return const Scaffold(
        backgroundColor: bg,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final percent = (_progressPercent * 100).round();

    return Scaffold(
      backgroundColor: bg,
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
                      onTap: () {
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        } else {
                          context.go(AppRoutes.prestataireActivation);
                        }
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: const SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(Icons.chevron_left, color: navy, size: 28),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'presta_docs_title'.tr(),
                    style: const TextStyle(
                      color: navy,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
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
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              CircularProgressIndicator(
                                value: _progressPercent,
                                strokeWidth: 6,
                                backgroundColor: const Color(0xFFE7E9F2),
                                color: navy,
                              ),
                              Text(
                                '$percent%',
                                style: const TextStyle(
                                  color: navy,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _hasRequiredLocally
                                    ? 'presta_docs_ready_title'.tr()
                                    : 'presta_docs_todo_title'.tr(),
                                style: const TextStyle(
                                  color: navy,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'presta_docs_todo_body'.tr(),
                                style: const TextStyle(
                                  color: muted,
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
                    _DocCard(
                      title: doc['label']!,
                      optional: !isPrestataireValidationRequiredDocType(
                        doc['typeCode']!,
                      ),
                      fileName: _displayFileName(doc['typeCode']!),
                      hasFile: _hasFileFor(doc['typeCode']!),
                      isPending: _isPendingUpload(doc['typeCode']!),
                      isSaved:
                          _existingByType.containsKey(doc['typeCode']!) &&
                          !_isPendingUpload(doc['typeCode']!),
                      onTap: _isSubmitting
                          ? null
                          : () => _pickFileFor(doc['typeCode']!),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
            Container(
              width: double.infinity,
              color: Colors.white,
              padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + bottom),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  onPressed: _isSubmitting ? null : _onSubmit,
                  style: FilledButton.styleFrom(
                    backgroundColor: navy,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: navy.withValues(alpha: 0.65),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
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
      ),
    );
  }

  Future<void> _pickFileFor(String typeCode) async {
    if (_isSubmitting || _pickingFile) return;
    _pickingFile = true;
    try {
      final file = await DocumentPickerHelper.pickDocument(context);
      if (!mounted || file == null || _isSubmitting) return;
      setState(() {
        _pickedFiles[typeCode] = file;
      });
    } finally {
      _pickingFile = false;
    }
  }

  Future<void> _onSubmit() async {
    if (_isSubmitting) return;
    final userProvider = Provider.of<UserProvider>(context, listen: false);

    final pending = <Map<String, dynamic>>[];
    for (final doc in _allDocs) {
      final typeCode = doc['typeCode']!;
      final picked = _pickedFiles[typeCode];
      if (picked == null) continue;
      pending.add({'doc': doc, 'picked': picked});
    }

    if (pending.isEmpty) {
      if (userProvider.hasAllRequiredPrestataireDocuments ||
          _hasRequiredLocally) {
        Utilities().showMesage(
          context,
          'success',
          'Vos documents sont déjà enregistrés.',
        );
        _leaveToActivation();
        return;
      }
      Utilities().showMesage(
        context,
        'error',
        'presta_upload_nothing_selected'.tr(),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final documents = <Map<String, String>>[];
      for (final item in pending) {
        final doc = item['doc'] as Map<String, String>;
        final picked = item['picked'] as PlatformFile;
        final up = await Authcontroller.instance.uploadDocument(
          path: picked.path,
          bytes: picked.bytes?.isNotEmpty == true ? picked.bytes : null,
          name: safePickFileName(picked),
        );
        if (up.url == null || up.url!.isEmpty) {
          if (!mounted) return;
          Utilities().showMesage(
            context,
            'error',
            up.error ?? 'Échec de l\'upload: ${doc['label']}',
          );
          return;
        }
        documents.add({
          'typeCode': doc['typeCode']!,
          'fichierUrl': up.url!,
          'nomFichier': picked.name,
        });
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
          _syncExistingFromProvider(userProvider);
          _mergeUploadedDocumentsLocally(documents);
        });
        final readyForValidation =
            _hasRequiredLocally ||
            userProvider.hasAllRequiredPrestataireDocuments;
        final missing = _missingDocLabels();
        if (readyForValidation) {
          Utilities().showMesage(
            context,
            'success',
            'Documents envoyés. Vérification en cours.',
          );
          _leaveToActivation();
        } else {
          Utilities().showMesage(
            context,
            'success',
            'presta_upload_saved_partial'.tr(
              namedArgs: {'missing': missing.join(', ')},
            ),
          );
        }
      } else {
        Utilities().showMesage(
          context,
          'error',
          Utilities().userMessage(res.message, 'Envoi impossible'),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }
}

class _DocCard extends StatelessWidget {
  const _DocCard({
    required this.title,
    required this.optional,
    required this.fileName,
    required this.hasFile,
    required this.isPending,
    required this.isSaved,
    required this.onTap,
  });

  final String title;
  final bool optional;
  final String? fileName;
  final bool hasFile;
  final bool isPending;
  final bool isSaved;
  final VoidCallback? onTap;

  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);

  String get _statusLabel {
    if (isPending) return 'presta_doc_status_selected'.tr();
    if (isSaved) return 'presta_doc_status_pending'.tr();
    return 'presta_doc_missing'.tr();
  }

  Color get _statusBg {
    if (isPending) return const Color(0xFFFFF3E0);
    if (isSaved) return const Color(0xFFE8F8EF);
    return const Color(0xFFEEF0F6);
  }

  Color get _statusFg {
    if (isPending) return const Color(0xFFEF6C00);
    if (isSaved) return const Color(0xFF1DBF73);
    return _muted;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: _navy,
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
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: _statusBg,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              _statusLabel,
              style: TextStyle(
                color: _statusFg,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(16),
              child: CustomPaint(
                painter: _DashedBorderPainter(
                  color: const Color(0xFFC9CEDD),
                  strokeWidth: 1.4,
                  dashWidth: 5,
                  dashSpace: 4,
                  radius: 16,
                ),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    vertical: 22,
                    horizontal: 16,
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8ECF8),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.upload_rounded,
                          color: _navy,
                          size: 22,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        hasFile
                            ? (fileName ?? 'presta_doc_uploaded'.tr())
                            : 'presta_docs_add'.tr(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: _navy,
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
          ),
        ],
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double dashWidth;
  final double dashSpace;
  final double radius;

  _DashedBorderPainter({
    required this.color,
    this.strokeWidth = 1.5,
    this.dashWidth = 6,
    this.dashSpace = 4,
    this.radius = 0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final next = math.min(distance + dashWidth, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
