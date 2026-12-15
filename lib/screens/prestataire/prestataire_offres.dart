import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/controllers/prestatairesController.dart';
import 'package:milleservices/models/prestataire.dart';
import 'package:milleservices/providers/prestatairesProvider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/screens/prestataire/prestataire_add_service_page.dart';
import 'package:milleservices/screens/prestataire/prestataire_service_detail_page.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/app_network_image.dart';
import 'package:provider/provider.dart';

/// Mes services — prestations du prestataire (maquette activation).
class PrestataireOffres extends StatefulWidget {
  const PrestataireOffres({super.key});

  @override
  State<PrestataireOffres> createState() => _PrestataireOffresState();
}

class _PrestataireOffresState extends State<PrestataireOffres> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);

  final _controller = PrestatairesController.instance;
  List<PrestataireServiceItem> _services = [];
  bool _loading = true;
  bool _addingService = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<PrestatairesProvider>().loadServicesIfNeeded();
    });
    _load();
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
    if (token == null) {
      setState(() => _loading = false);
      Utilities().showMesage(
        context,
        'error',
        'Connectez-vous pour voir vos services.',
      );
      return;
    }
    final res = await _controller.getMyCatalogue(token);
    if (!mounted) return;
    final raw = res.data;
    final services = raw is List
        ? raw
              .whereType<Map>()
              .map(
                (e) => PrestataireServiceItem.fromJson(
                  Map<String, dynamic>.from(e),
                ),
              )
              .toList()
        : <PrestataireServiceItem>[];
    setState(() {
      _services = services;
      _loading = false;
    });
    if (!res.success && mounted) {
      Utilities().showMesage(
        context,
        'error',
        Utilities().userMessage(res.message, 'presta_services_load_error'.tr()),
      );
    }
  }

  Future<void> _addService() async {
    if (_addingService) return;
    setState(() => _addingService = true);
    try {
      final added = await showPrestataireAddServiceSheet(
        context,
        existingServiceIds: _services.map((e) => e.id).toSet(),
      );
      if (!mounted) return;
      if (added != null) {
        await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => PrestataireServiceDetailPage(
              serviceId: added.serviceId,
              serviceLibelle: added.serviceLibelle,
            ),
          ),
        );
      }
      if (!mounted) return;
      await _load();
    } finally {
      if (mounted) setState(() => _addingService = false);
    }
  }

  Future<void> _openService(PrestataireServiceItem service) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PrestataireServiceDetailPage(
          serviceId: service.id,
          serviceLibelle: service.libelle,
        ),
      ),
    );
    if (!mounted) return;
    if (changed == true) await _load();
  }

  Future<void> _deleteService(PrestataireServiceItem service) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('presta_services_remove_title'.tr()),
        content: Text(
          'presta_services_remove_body'.tr(
            namedArgs: {'service': service.libelle},
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('image_crop_cancel'.tr()),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFE53935),
            ),
            child: Text('presta_services_delete_btn'.tr()),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final ids = _services
        .map((e) => e.id)
        .where((id) => id.isNotEmpty && id != service.id)
        .toList();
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
      await _load();
    } else {
      Utilities().showMesage(
        context,
        'error',
        Utilities().userMessage(res.message, 'presta_operation_failed'.tr()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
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
                  const SizedBox(width: 12),
                  Text(
                    'presta_services_title'.tr(),
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
              child: Text(
                'presta_services_intro'.tr(),
                style: const TextStyle(
                  color: _muted,
                  fontSize: 14,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      color: _navy,
                      onRefresh: _load,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(20, 18, 20, 24 + bottom),
                        children: [
                          if (_services.isEmpty) ...[
                            const _EmptyStateCard(),
                            const SizedBox(height: 14),
                            _AddServiceButton(
                              loading: _addingService,
                              onTap: _addService,
                            ),
                          ] else ...[
                            for (final service in _services) ...[
                              _ServiceCard(
                                service: service,
                                onTap: () => _openService(service),
                                onDelete: () => _deleteService(service),
                              ),
                              const SizedBox(height: 12),
                            ],
                            _AddServiceButton(
                              loading: _addingService,
                              onTap: _addService,
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyStateCard extends StatelessWidget {
  const _EmptyStateCard();

  @override
  Widget build(BuildContext context) {
    final _ = context.locale;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 34, 22, 34),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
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
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              color: Color(0xFFE8ECF8),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.handyman_outlined,
              color: Color(0xFF020B51),
              size: 28,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'presta_services_empty_title'.tr(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF020B51),
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'presta_services_empty_body'.tr(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF8B8EA3),
              fontSize: 13.5,
              height: 1.4,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _AddServiceButton extends StatelessWidget {
  const _AddServiceButton({required this.onTap, required this.loading});

  final VoidCallback onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: loading ? null : onTap,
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
            padding: const EdgeInsets.symmetric(vertical: 16),
            alignment: Alignment.center,
            child: loading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.add_rounded,
                        color: Color(0xFF020B51),
                        size: 22,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'presta_services_add'.tr(),
                        style: const TextStyle(
                          color: Color(0xFF020B51),
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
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

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    required this.service,
    required this.onTap,
    required this.onDelete,
  });

  final PrestataireServiceItem service;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);
  static const _tagBg = Color(0xFFEEF1F8);
  static const _iconBg = Color(0xFFF0F2F7);
  static const int _maxVisibleTags = 4;

  String _fmtAmount(double value) => AppCurrency.formatFromXof(value);

  @override
  Widget build(BuildContext context) {
    final prestations = service.prestations;
    final activeCount = prestations.length;
    final deplacement = service.prixDeplacement;
    final meta = deplacement != null && deplacement > 0
        ? 'presta_services_card_meta'.tr(
            namedArgs: {
              'price': _fmtAmount(deplacement),
              'count': '$activeCount',
            },
          )
        : (activeCount == 0
            ? 'presta_services_no_prestation'.tr()
            : 'presta_services_card_meta_no_base'.tr(
                namedArgs: {'count': '$activeCount'},
              ));
    final visible = prestations.take(_maxVisibleTags).toList();
    final hidden = activeCount - visible.length;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      elevation: 0,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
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
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: _iconBg,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    padding: const EdgeInsets.all(10),
                    child: _ServiceIcon(url: service.icone),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          service.libelle,
                          style: const TextStyle(
                            color: _navy,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          meta,
                          style: const TextStyle(
                            color: _muted,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Material(
                        color: const Color(0xFFE8ECF8),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          onTap: onTap,
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Text(
                              'account_edit'.tr(),
                              style: const TextStyle(
                                color: _navy,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Material(
                        color: const Color(0xFFFFEBEE),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          onTap: onDelete,
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Text(
                              'presta_services_delete_btn'.tr(),
                              style: const TextStyle(
                                color: Color(0xFFE53935),
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (visible.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final p in visible)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: _tagBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          p.prix != null && p.prix! > 0
                              ? '${p.libelle} · ${_fmtAmount(p.prix!)}'
                              : p.libelle,
                          style: const TextStyle(
                            color: _navy,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (hidden > 0)
                      Text(
                        'presta_services_card_more'.tr(
                          namedArgs: {'count': '$hidden'},
                        ),
                        style: const TextStyle(
                          color: _muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ServiceIcon extends StatelessWidget {
  const _ServiceIcon({this.url});

  final String? url;

  static const _navy = Color(0xFF020B51);

  @override
  Widget build(BuildContext context) {
    final raw = url?.trim() ?? '';
    final uri = Uri.tryParse(raw);
    final remote = uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
    if (!remote) {
      return const Icon(Icons.handyman_outlined, color: _navy, size: 26);
    }
    return AppNetworkImage(url: raw, fit: BoxFit.contain);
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
