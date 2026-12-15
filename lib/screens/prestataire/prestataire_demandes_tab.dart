import 'dart:async';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/controllers/prestationsController.dart';
import 'package:milleservices/models/prestataire.dart';
import 'package:milleservices/models/prestation.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/providers/prestationsProvider.dart';
import 'package:milleservices/widgets/app_loading_view.dart';
import 'package:milleservices/widgets/app_network_image.dart';
import 'package:milleservices/widgets/prestataire_inbox_empty.dart';
import 'package:provider/provider.dart';

/// Onglet Demandes (maquette) : liste des prestations EN_ATTENTE.
class PrestataireDemandesTab extends StatefulWidget {
  const PrestataireDemandesTab({
    super.key,
    required this.items,
    required this.online,
    required this.myServices,
    required this.onChanged,
  });

  final List<Prestation> items;
  final bool online;
  final List<PrestataireServiceItem> myServices;
  final VoidCallback onChanged;

  @override
  State<PrestataireDemandesTab> createState() => _PrestataireDemandesTabState();
}

class _PrestataireDemandesTabState extends State<PrestataireDemandesTab> {
  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);
  static const _green = Color(0xFF1DBF73);

  static const _responseWindow = Duration(hours: 3);

  Timer? _tick;
  String? _busyId;
  bool _busyAccept = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String _fmtAmount(double value) =>
      AppCurrency.formatFromXof(value, withSymbol: false);

  String _clientName(Prestation p) {
    final name = p.particulier?.displayName.trim() ?? '';
    return name.isEmpty ? 'presta_client_unknown'.tr() : name;
  }

  String _initials(Prestation p) {
    final a = (p.particulier?.prenom ?? '').trim();
    final b = (p.particulier?.nom ?? '').trim();
    final left = a.isNotEmpty ? a[0] : '';
    final right = b.isNotEmpty ? b[0] : (a.length > 1 ? a[1] : '');
    final value = '$left$right'.toUpperCase();
    return value.isEmpty ? '?' : value;
  }

  static const _pastelAvatars = <Color>[
    Color(0xFFF8C4D4), // rose
    Color(0xFFF6E4A8), // jaune pâle
    Color(0xFFB7D7F5), // bleu clair
    Color(0xFFC9E8D8), // vert menthe
    Color(0xFFE0C8F0), // lilas
  ];

  Color _avatarColor(int index) =>
      _pastelAvatars[index.abs() % _pastelAvatars.length];

  String _category(Prestation p) {
    if (p.prestations.isNotEmpty) return p.prestations.first.libelle;
    final type = p.typeDeTache?.trim();
    if (type != null && type.isNotEmpty) return type;
    return p.service?.libelle?.trim() ?? 'presta_mission_fallback'.tr();
  }

  Duration? _remaining(Prestation p) {
    final created = p.createdAt;
    if (created == null) return null;
    final end = created.toLocal().add(_responseWindow);
    final left = end.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  String _remainingLabel(Duration? left) {
    if (left == null) return '—';
    final mins = left.inMinutes;
    if (mins <= 0) return 'presta_demandes_expired'.tr();
    if (mins >= 60) {
      final hours = mins ~/ 60;
      final rest = mins % 60;
      if (rest == 0) {
        return 'presta_demandes_timer_hour'.tr(namedArgs: {'hour': '$hours'});
      }
      return 'presta_demandes_timer_hour_min'.tr(
        namedArgs: {'hour': '$hours', 'min': '$rest'},
      );
    }
    return 'presta_demandes_timer_min'.tr(namedArgs: {'min': '$mins'});
  }

  String _receivedAgo(Prestation p) {
    final created = p.createdAt?.toLocal();
    if (created == null) return '—';
    final mins = DateTime.now().difference(created).inMinutes;
    if (mins < 1) return 'presta_demandes_just_now'.tr();
    if (mins < 60) {
      return 'presta_demandes_ago_min'.tr(namedArgs: {'min': '$mins'});
    }
    final hours = mins ~/ 60;
    return 'presta_demandes_ago_hour'.tr(namedArgs: {'hour': '$hours'});
  }

  double? _distanceKm(Prestation p, UserProvider user) {
    final lat1 = user.user?.latitude;
    final lng1 = user.user?.longitude;
    final lat2 = p.particulier?.latitude;
    final lng2 = p.particulier?.longitude;
    if (lat1 == null || lng1 == null || lat2 == null || lng2 == null) {
      return null;
    }
    const r = 6371.0;
    final dLat = _rad(lat2 - lat1);
    final dLng = _rad(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_rad(lat1)) *
            math.cos(_rad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * r * math.asin(math.min(1.0, math.sqrt(a)));
  }

  double _rad(double deg) => deg * math.pi / 180;

  String _distanceLabel(double? km) {
    if (km == null) return '—';
    if (km < 1) {
      return '${(km * 1000).round()} m';
    }
    return '${km.toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  String _etaLabel(double? km) {
    if (km == null) return '—';
    final mins = math.max(1, (km / 20 * 60).round());
    return 'presta_demandes_eta'.tr(namedArgs: {'min': '$mins'});
  }

  String _placePrimary(Prestation p) {
    final adresse = (p.adresse ?? '').trim();
    if (adresse.isNotEmpty) {
      final parts = adresse.split(',');
      return parts.first.trim();
    }
    return (p.ville ?? '').trim().isEmpty ? '—' : p.ville!.trim();
  }

  String _placeSecondary(Prestation p) {
    final ville = (p.ville ?? '').trim();
    if (ville.isNotEmpty) return ville;
    return '—';
  }

  PrestataireServiceItem? _serviceFor(Prestation p) {
    final id = p.service?.id;
    if (id == null || id.isEmpty) return null;
    for (final s in widget.myServices) {
      if (s.id == id) return s;
    }
    return null;
  }

  double? _lignesSum(Prestation p) {
    if (p.prestations.isEmpty) return null;
    var sum = 0.0;
    var any = false;
    for (final ligne in p.prestations) {
      final prix = ligne.prix;
      if (prix != null && prix > 0) {
        sum += prix;
        any = true;
      }
    }
    return any ? sum : null;
  }

  double? _total(Prestation p) {
    final base = _serviceFor(p)?.prixDeplacement;
    final lines = p.montantPrestations ?? _lignesSum(p);
    if (base != null && base > 0 && lines != null) return base + lines;
    if (lines != null) return lines;
    if (base != null && base > 0) return base;
    return p.budget;
  }

  String _comment(Prestation p) {
    final note = (p.noteParticulier ?? '').trim();
    if (note.isNotEmpty) return note;
    return (p.description ?? '').trim();
  }

  List<String> _photoUrls(Prestation p) {
    final raw = (p.imageUrl ?? '').trim();
    if (raw.isEmpty) return const [];
    return raw
        .split(RegExp(r'[\s,|;]+'))
        .map((e) => e.trim())
        .where((e) => e.startsWith('http'))
        .toList();
  }

  Future<void> _accepter(Prestation p) async {
    if (_busyId != null) return;
    final user = context.read<UserProvider>();
    final token = user.token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'Session expirée. Reconnectez-vous.',
      );
      return;
    }
    setState(() {
      _busyId = p.id;
      _busyAccept = true;
    });
    try {
      var res = await PrestationsController.instance.accepter(token, p.id);
      if (res.status == 401) {
        await user.refreshToken();
        final t = user.token;
        if (t != null) {
          res = await PrestationsController.instance.accepter(t, p.id);
        }
      }
      if (!mounted) return;
      if (!res.success) {
        Utilities().showMesage(
          context,
          'error',
          Utilities().userMessage(
            res.message,
            'presta_demandes_accept_failed'.tr(),
          ),
        );
        return;
      }
      Prestation updated = p;
      if (res.data is Map) {
        updated = Prestation.fromJson(
          Map<String, dynamic>.from(res.data as Map),
        );
      }
      widget.onChanged();
      Utilities().showMesage(context, 'success', 'Demande acceptée.');
      AppNavigation.goPrestatairePrestation(context, updated);
    } finally {
      if (mounted) {
        setState(() {
          _busyId = null;
          _busyAccept = false;
        });
      }
    }
  }

  Future<void> _refuser(Prestation p) async {
    if (_busyId != null) return;
    final user = context.read<UserProvider>();
    final token = user.token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'Session expirée. Reconnectez-vous.',
      );
      return;
    }
    setState(() {
      _busyId = p.id;
      _busyAccept = false;
    });
    try {
      var res = await PrestationsController.instance.refuser(token, p.id);
      if (res.status == 401) {
        await user.refreshToken();
        final t = user.token;
        if (t != null) {
          res = await PrestationsController.instance.refuser(t, p.id);
        }
      }
      if (!mounted) return;
      if (!res.success) {
        Utilities().showMesage(
          context,
          'error',
          Utilities().userMessage(
            res.message,
            'presta_demandes_refuse_failed'.tr(),
          ),
        );
        return;
      }
      Utilities().showMesage(
        context,
        'success',
        'presta_demandes_refused'.tr(),
      );
      widget.onChanged();
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<UserProvider>();
    final loading =
        context.watch<PrestationsProvider>().isLoading && widget.items.isEmpty;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final count = widget.items.length;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'presta_tab_demandes'.tr(),
                        style: const TextStyle(
                          color: _navy,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (count > 0)
                        Text(
                          'presta_demandes_waiting'.tr(
                            namedArgs: {'count': '$count'},
                          ),
                          style: const TextStyle(
                            color: _muted,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0xFFE4E7F0)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: widget.online ? _green : _muted,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        widget.online
                            ? 'presta_demandes_online'.tr()
                            : 'presta_demandes_offline'.tr(),
                        style: const TextStyle(
                          color: _navy,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: loading
                ? const AppLoadingView(messageKey: 'common_loading_requests')
                : count == 0
                ? ListView(
                    padding: EdgeInsets.only(bottom: 110 + bottom),
                    children: [
                      PrestataireInboxEmpty(
                        title: 'presta_demandes_none'.tr(),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, 110 + bottom),
                    itemCount: count,
                    separatorBuilder: (_, __) => const SizedBox(height: 14),
                    itemBuilder: (context, index) {
                      final p = widget.items[index];
                      final km = _distanceKm(p, user);
                      final service = _serviceFor(p);
                      final deplacement = service?.prixDeplacement;
                      final total = _total(p);
                      final left = _remaining(p);
                      final busy = _busyId == p.id;
                      return _DemandeCard(
                        initials: _initials(p),
                        avatarColor: _avatarColor(index),
                        clientName: _clientName(p),
                        category: _category(p),
                        timerLabel: _remainingLabel(left),
                        timerUrgent:
                            left != null && left.inMinutes <= 10,
                        distance: _distanceLabel(km),
                        eta: _etaLabel(km),
                        receivedAgo: _receivedAgo(p),
                        placePrimary: _placePrimary(p),
                        placeSecondary: _placeSecondary(p),
                        serviceLabel: p.service?.libelle?.trim().isNotEmpty ==
                                true
                            ? p.service!.libelle!
                            : null,
                        deplacement: deplacement,
                        lignes: p.prestations,
                        total: total,
                        comment: _comment(p),
                        photos: _photoUrls(p),
                        busy: busy,
                        busyAccept: busy && _busyAccept,
                        onRefuse: () => _refuser(p),
                        onAccept: () => _accepter(p),
                        fmtAmount: _fmtAmount,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _DemandeCard extends StatelessWidget {
  const _DemandeCard({
    required this.initials,
    required this.avatarColor,
    required this.clientName,
    required this.category,
    required this.timerLabel,
    required this.timerUrgent,
    required this.distance,
    required this.eta,
    required this.receivedAgo,
    required this.placePrimary,
    required this.placeSecondary,
    required this.serviceLabel,
    required this.deplacement,
    required this.lignes,
    required this.total,
    required this.comment,
    required this.photos,
    required this.busy,
    required this.busyAccept,
    required this.onRefuse,
    required this.onAccept,
    required this.fmtAmount,
  });

  final String initials;
  final Color avatarColor;
  final String clientName;
  final String category;
  final String timerLabel;
  final bool timerUrgent;
  final String distance;
  final String eta;
  final String receivedAgo;
  final String placePrimary;
  final String placeSecondary;
  final String? serviceLabel;
  final double? deplacement;
  final List<DemandePrestationLigne> lignes;
  final double? total;
  final String comment;
  final List<String> photos;
  final bool busy;
  final bool busyAccept;
  final VoidCallback onRefuse;
  final VoidCallback onAccept;
  final String Function(double) fmtAmount;

  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);
  static const _green = Color(0xFF1DBF73);
  static const _red = Color(0xFFE53935);
  static const _timerBg = Color(0xFFFFE8EC);
  static const _pricingBg = Color(0xFFEEF1FB);

  @override
  Widget build(BuildContext context) {
    final hasPricing = serviceLabel != null ||
        (deplacement != null && deplacement! > 0) ||
        lignes.isNotEmpty ||
        total != null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14020B51),
            blurRadius: 22,
            offset: Offset(0, 8),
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
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: avatarColor,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  initials,
                  style: const TextStyle(
                    color: _navy,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      clientName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _navy,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      category,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: _timerBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.timer_outlined,
                      size: 15,
                      color: timerUrgent ? _red : const Color(0xFFD32F2F),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      timerLabel,
                      style: TextStyle(
                        color: timerUrgent ? _red : const Color(0xFFD32F2F),
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _InfoCell(
                  icon: Icons.place_outlined,
                  title: distance,
                  subtitle: eta,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _InfoCell(
                  icon: Icons.schedule_outlined,
                  title: 'presta_demandes_received'.tr(),
                  subtitle: receivedAgo,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _InfoCell(
                  icon: Icons.home_outlined,
                  title: placePrimary,
                  subtitle: placeSecondary,
                ),
              ),
            ],
          ),
          if (hasPricing) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              decoration: BoxDecoration(
                color: _pricingBg,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (serviceLabel != null)
                    Text(
                      deplacement != null && deplacement! > 0
                          ? '$serviceLabel ${fmtAmount(deplacement!)} ${AppCurrency.symbol(AppCurrency.currentOrDefault())} +'
                          : '$serviceLabel +',
                      style: const TextStyle(
                        color: _muted,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  if (lignes.isNotEmpty) ...[
                    if (serviceLabel != null) const SizedBox(height: 10),
                    ...lignes.map((ligne) {
                      final prix = ligne.prix;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  ligne.libelle,
                                  style: const TextStyle(
                                    color: _navy,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              if (prix != null && prix > 0)
                                Text(
                                  '${fmtAmount(prix)} ${AppCurrency.symbol(AppCurrency.currentOrDefault())}',
                                  style: const TextStyle(
                                    color: _navy,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                  if (total != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          'presta_demandes_you_receive'.tr(),
                          style: const TextStyle(
                            color: _navy,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${fmtAmount(total!)} ${AppCurrency.symbol(AppCurrency.currentOrDefault())}',
                          style: const TextStyle(
                            color: _green,
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (comment.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'presta_demandes_comment'.tr(),
              style: const TextStyle(
                color: _muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '« $comment »',
              style: const TextStyle(
                color: _navy,
                fontSize: 15,
                height: 1.45,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          if (photos.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'presta_demandes_photos'.tr(),
              style: const TextStyle(
                color: _muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 78,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: photos.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, i) {
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 78,
                      height: 78,
                      child: AppNetworkImage(
                        url: photos[i],
                        fit: BoxFit.cover,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                flex: 5,
                child: OutlinedButton(
                  onPressed: busy ? null : onRefuse,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _red,
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: _red, width: 1.5),
                    minimumSize: const Size.fromHeight(54),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  child: busy && !busyAccept
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          'presta_demandes_refuse'.tr(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 7,
                child: FilledButton.icon(
                  onPressed: busy ? null : onAccept,
                  style: FilledButton.styleFrom(
                    backgroundColor: _green,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: _green.withValues(alpha: 0.65),
                    minimumSize: const Size.fromHeight(54),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  icon: busy && busyAccept
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_rounded, size: 20),
                  label: Text(
                    'presta_demandes_accept'.tr(),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoCell extends StatelessWidget {
  const _InfoCell({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);
  static const _bg = Color(0xFFF4F5F9);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(icon, color: _navy, size: 20),
          const SizedBox(height: 8),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _navy,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _muted,
              fontWeight: FontWeight.w500,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}
