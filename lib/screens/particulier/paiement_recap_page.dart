import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:milleservices/controllers/prestationsController.dart';
import 'package:milleservices/models/prestation.dart';
import 'package:milleservices/models/response.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/prestationsProvider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:milleservices/services/loyalty_rules.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/paiement_soft_pay_sheet.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:provider/provider.dart';

/// Récapitulatif + choix du moyen de paiement.
class PaiementRecapPage extends StatefulWidget {
  const PaiementRecapPage({super.key, required this.prestation});

  final Prestation prestation;

  @override
  State<PaiementRecapPage> createState() => _PaiementRecapPageState();
}

class _PaiementRecapPageState extends State<PaiementRecapPage> {
  static const _navy = Color(0xFF020B51);
  static const _page = Color(0xFFF5F6FA);
  static const _cardBg = Colors.white;
  static const _muted = Color(0xFF8B8EA3);
  static const _line = Color(0xFFE8EAF2);
  static const _selectedBg = Color(0xFFEEF1FF);
  static const _wave = Color(0xFF1ECAD3);
  static const _om = Color(0xFF1A1A1A);
  static const _omAccent = Color(0xFFFF7900);
  static const _free = Color(0xFFE30613);
  static const _pointsBlue = Color(0xFF3D6BFF);

  String _method = 'wave_sn';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(context.read<UserProvider>().refreshLoyalty());
    });
  }

  double get _montant {
    final work = widget.prestation.montantPrestations;
    if (work == null || work <= 0) return 0;
    return computePrestationBilling(
      baseWorkFcfa: work,
      serviceId: widget.prestation.service?.id,
    ).totalToPayFcfa;
  }

  int _pointsNeeded(double montant) {
    if (montant <= 0) return 0;
    return (montant / LoyaltyRules.pointValueFcfa).ceil();
  }

  bool _canPayWithPoints(int available, double montant) {
    final needed = _pointsNeeded(montant);
    return needed > 0 && available >= needed;
  }

  String _money(double value, {bool withCurrency = true}) =>
      AppCurrency.formatFromXof(value, withSymbol: withCurrency);

  Future<void> _onConfirm() async {
    if (_busy) return;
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
    final montant = _montant;
    if (montant <= 0) {
      Utilities().showMesage(
        context,
        'error',
        'pay_recap_amount_unavailable'.tr(),
      );
      return;
    }

    final availablePoints = userProvider.user?.points ?? 0;
    final payWithPoints = _method == 'points';
    if (payWithPoints && !_canPayWithPoints(availablePoints, montant)) {
      Utilities().showMesage(
        context,
        'error',
        'pay_recap_points_not_enough'.tr(),
      );
      return;
    }
    final pointsToUse =
        payWithPoints ? _pointsNeeded(montant) : 0;

    setState(() => _busy = true);
    try {
      // Carte bancaire → Stripe PaymentSheet (hors flux SamirPay).
      if (_method == 'card') {
        final ok = await _payWithStripe(
          token: token,
          pointsToUse: pointsToUse,
          userProvider: userProvider,
        );
        if (!mounted) return;
        if (ok) context.pop(true);
        return;
      }

      final init = await PrestationsController.instance.initPaydunyaPaiement(
        token,
        widget.prestation.id,
        points: pointsToUse,
      );
      if (!mounted) return;
      if (init.success != true || init.data is! Map) {
        Utilities().showMesage(
          context,
          'error',
          init.message?.toString().isNotEmpty == true
              ? init.message.toString()
              : 'deroulement_mark_paid_error'.tr(),
        );
        return;
      }
      final initMap = Map<String, dynamic>.from(init.data as Map);
      if (initMap['paidWithPoints'] == true) {
        await userProvider.refreshLoyalty();
        if (!mounted) return;
        await context.read<PrestationsProvider>().fetchPrestationOnceAndEmit(
          widget.prestation.id,
          token,
        );
        if (!mounted) return;
        Utilities().showMesage(
          context,
          'success',
          'deroulement_marked_paid'.tr(),
        );
        context.pop(true);
        return;
      }

      final invoiceToken = initMap['invoiceToken']?.toString().trim();
      final checkoutUrlFallback = initMap['checkoutUrl']?.toString().trim();
      if (invoiceToken == null || invoiceToken.isEmpty) {
        Utilities().showMesage(
          context,
          'error',
          'pay_recap_paydunya_unavailable'.tr(),
        );
        return;
      }

      if (mounted) setState(() => _busy = false);
      final user = userProvider.user;
      final ctl = PrestationsController.instance;
      final amountLabel = _money(
        (initMap['amountFcfa'] as num?)?.toDouble() ?? montant,
      );
      final paid = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: false,
        backgroundColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: PaiementSoftPaySheet.topBorderRadius,
        ),
        builder: (ctx) => PaiementSoftPaySheet(
          invoiceToken: invoiceToken,
          checkoutUrlFallback: checkoutUrlFallback ?? '',
          initialPrenom: user?.prenom?.toString() ?? '',
          initialNom: user?.nom?.toString() ?? '',
          initialTelephone: user?.telephone?.toString() ?? '',
          email: user?.email?.toString(),
          montantLabel: amountLabel,
          initialMethod: _method,
          onSoftPay:
              ({
                required String method,
                required String prenom,
                required String nom,
                required String telephone,
                String? email,
              }) async {
                switch (method) {
                  case 'wave_sn':
                    return ctl.payWithWaveSn(
                      token: token,
                      prestationId: widget.prestation.id,
                      invoiceToken: invoiceToken,
                      prenom: prenom,
                      nom: nom,
                      telephone: telephone,
                      email: email,
                    );
                  case 'orange_money_sn':
                    return ctl.payWithOrangeMoneySn(
                      token: token,
                      prestationId: widget.prestation.id,
                      invoiceToken: invoiceToken,
                      prenom: prenom,
                      nom: nom,
                      telephone: telephone,
                      email: email,
                    );
                  case 'free_money_sn':
                    return ctl.payWithFreeMoneySn(
                      token: token,
                      prestationId: widget.prestation.id,
                      invoiceToken: invoiceToken,
                      prenom: prenom,
                      nom: nom,
                      telephone: telephone,
                      email: email,
                    );
                  default:
                    return ResponseData(
                      success: false,
                      message: 'Moyen inconnu',
                      data: null,
                      status: 400,
                      emailNotVerified: false,
                    );
                }
              },
        ),
      );

      if (!mounted || paid != true) return;

      Utilities().showMesage(
        context,
        'success',
        'pay_recap_waiting_confirmation'.tr(),
      );
      final ok = await _pollPayee(token, invoiceToken);
      if (!mounted) return;
      if (ok) context.pop(true);
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  Future<bool> _payWithStripe({
    required String token,
    required int pointsToUse,
    required UserProvider userProvider,
  }) async {
    final currency = await AppCurrency.load();
    final init = await PrestationsController.instance.initStripePaiement(
      token,
      widget.prestation.id,
      points: pointsToUse,
      currency: currency,
    );
    if (!mounted) return false;
    if (init.success != true || init.data is! Map) {
      Utilities().showMesage(
        context,
        'error',
        init.message?.toString().isNotEmpty == true
            ? init.message.toString()
            : 'pay_recap_stripe_unavailable'.tr(),
      );
      return false;
    }
    final initMap = Map<String, dynamic>.from(init.data as Map);
    if (initMap['paidWithPoints'] == true) {
      await userProvider.refreshLoyalty();
      if (!mounted) return false;
      await context.read<PrestationsProvider>().fetchPrestationOnceAndEmit(
        widget.prestation.id,
        token,
      );
      if (!mounted) return false;
      Utilities().showMesage(
        context,
        'success',
        'deroulement_marked_paid'.tr(),
      );
      return true;
    }

    final clientSecret = initMap['clientSecret']?.toString().trim() ?? '';
    final publishableKey = initMap['publishableKey']?.toString().trim() ?? '';
    final paymentIntentId =
        initMap['paymentIntentId']?.toString().trim() ??
        initMap['invoiceToken']?.toString().trim() ??
        '';
    if (clientSecret.isEmpty || publishableKey.isEmpty || paymentIntentId.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'pay_recap_stripe_unavailable'.tr(),
      );
      return false;
    }

    try {
      Stripe.publishableKey = publishableKey;
      await Stripe.instance.applySettings();
      await Stripe.instance.initPaymentSheet(
        paymentSheetParameters: SetupPaymentSheetParameters(
          paymentIntentClientSecret: clientSecret,
          merchantDisplayName: 'Mille Services',
          style: ThemeMode.light,
        ),
      );
      await Stripe.instance.presentPaymentSheet();
    } on StripeException catch (e) {
      if (!mounted) return false;
      final code = e.error.code;
      if (code == FailureCode.Canceled) {
        await PrestationsController.instance.releasePointReservation(
          token: token,
          prestationId: widget.prestation.id,
        );
        return false;
      }
      Utilities().showMesage(
        context,
        'error',
        (e.error.localizedMessage ?? e.error.message ?? 'pay_recap_stripe_failed'.tr())
            .toString(),
      );
      return false;
    } catch (_) {
      if (!mounted) return false;
      Utilities().showMesage(
        context,
        'error',
        'pay_recap_stripe_failed'.tr(),
      );
      return false;
    }

    if (!mounted) return false;
    Utilities().showMesage(
      context,
      'success',
      'pay_recap_waiting_confirmation'.tr(),
    );
    return _pollStripe(token, paymentIntentId);
  }

  Future<bool> _pollStripe(String token, String paymentIntentId) async {
    final provider = context.read<PrestationsProvider>();
    final id = widget.prestation.id;
    for (var i = 0; i < 40; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return false;

      final sync = await PrestationsController.instance.checkStripePaymentStatus(
        token: token,
        prestationId: id,
        paymentIntentId: paymentIntentId,
      );
      if (sync.success == true && sync.data is Map) {
        final inner = Map<String, dynamic>.from(sync.data as Map);
        if (inner['paid'] == true) {
          await provider.fetchPrestationOnceAndEmit(id, token);
          if (!mounted) return false;
          await context.read<UserProvider>().refreshLoyalty();
          if (!mounted) return false;
          Utilities().showMesage(
            context,
            'success',
            'deroulement_marked_paid'.tr(),
          );
          return true;
        }
      }

      final res = await PrestationsController.instance.getPrestationById(
        token,
        id,
      );
      if (res.success == true && res.data is Map) {
        final p = Prestation.fromJson(
          Map<String, dynamic>.from(res.data as Map),
        );
        if (p.isPayee) {
          await provider.fetchPrestationOnceAndEmit(id, token);
          if (!mounted) return false;
          Utilities().showMesage(
            context,
            'success',
            'deroulement_marked_paid'.tr(),
          );
          return true;
        }
      }
    }
    if (mounted) {
      await provider.fetchPrestationOnceAndEmit(id, token);
      Utilities().showMesage(
        context,
        'error',
        'pay_recap_not_confirmed'.tr(),
      );
    }
    return false;
  }

  Future<bool> _pollPayee(String token, String invoiceToken) async {
    final provider = context.read<PrestationsProvider>();
    final id = widget.prestation.id;
    for (var i = 0; i < 40; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(seconds: 4));
      if (!mounted) return false;

      final sync = await PrestationsController.instance
          .checkPaydunyaInvoicePaid(
            token: token,
            prestationId: id,
            invoiceToken: invoiceToken,
          );
      if (sync.success == true && sync.data is Map) {
        final inner = Map<String, dynamic>.from(sync.data as Map);
        if (inner['paid'] == true) {
          await provider.fetchPrestationOnceAndEmit(id, token);
          if (!mounted) return false;
          await context.read<UserProvider>().refreshLoyalty();
          if (!mounted) return false;
          Utilities().showMesage(
            context,
            'success',
            'deroulement_marked_paid'.tr(),
          );
          return true;
        }
      }

      final res = await PrestationsController.instance.getPrestationById(
        token,
        id,
      );
      if (res.success == true && res.data is Map) {
        final p = Prestation.fromJson(
          Map<String, dynamic>.from(res.data as Map),
        );
        if (p.isPayee) {
          await provider.fetchPrestationOnceAndEmit(id, token);
          if (!mounted) return false;
          Utilities().showMesage(
            context,
            'success',
            'deroulement_marked_paid'.tr(),
          );
          return true;
        }
      }
    }
    if (mounted) {
      await provider.fetchPrestationOnceAndEmit(id, token);
      Utilities().showMesage(
        context,
        'error',
        'pay_recap_not_confirmed'.tr(),
      );
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.prestation;
    final serviceFromApi = (p.service?.libelle ?? '').trim();
    final serviceLabel = serviceFromApi.isNotEmpty
        ? serviceFromApi
        : (p.typeDeTache ?? '—').trim();
    final providerName = (p.prestataire?.nom ?? '').trim();
    final address = (p.adresse ?? '').trim();
    final points = context.watch<UserProvider>().user?.points ?? 0;
    final montant = _montant;
    final lines = p.prestations;

    return Scaffold(
      backgroundColor: _page,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => AppNavigation.pop(context),
                    icon: const Icon(Icons.chevron_left, size: 30),
                    color: _navy,
                  ),
                  Expanded(
                    child: Text(
                      'pay_recap_title'.tr(),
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
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                children: [
                  _card(
                    child: Column(
                      children: [
                        _infoRow('pay_recap_service'.tr(), serviceLabel),
                        const Divider(height: 28, color: _line),
                        _infoRow(
                          'pay_recap_provider'.tr(),
                          providerName.isNotEmpty ? providerName : '—',
                        ),
                        const Divider(height: 28, color: _line),
                        _infoRow(
                          'pay_recap_address'.tr(),
                          address.isNotEmpty ? address : '—',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _card(
                    child: Column(
                      children: [
                        if (lines.isNotEmpty)
                          for (final ligne in lines) ...[
                            _priceRow(
                              ligne.libelle,
                              _money(ligne.prix ?? 0, withCurrency: false),
                            ),
                            if (ligne != lines.last)
                              const SizedBox(height: 14),
                          ]
                        else
                          _priceRow(
                            serviceLabel,
                            _money(montant, withCurrency: false),
                          ),
                        const SizedBox(height: 16),
                        const Divider(height: 1, color: _line),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Text(
                              'pay_recap_total'.tr(),
                              style: const TextStyle(
                                color: _navy,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              _money(montant),
                              style: const TextStyle(
                                color: _navy,
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  _pointsInfoBanner(
                    points: points,
                    needed: _pointsNeeded(montant),
                    canPay: _canPayWithPoints(points, montant),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    'pay_recap_via'.tr(),
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_canPayWithPoints(points, montant)) ...[
                    _methodTile(
                      id: 'points',
                      label: 'pay_recap_method_points'.tr(),
                      badge: _brandBadge(
                        bg: _pointsBlue,
                        child: const Icon(
                          Icons.stars_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  _methodTile(
                    id: 'wave_sn',
                    label: 'Wave',
                    badge: _brandBadge(
                      bg: _wave,
                      child: const Text(
                        'W',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _methodTile(
                    id: 'orange_money_sn',
                    label: 'Orange Money',
                    badge: _brandBadge(
                      bg: _om,
                      child: const Text(
                        'OM',
                        style: TextStyle(
                          color: _omAccent,
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _methodTile(
                    id: 'free_money_sn',
                    label: 'Free Money',
                    badge: _brandBadge(
                      bg: _free,
                      child: const Text(
                        'F',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _methodTile(
                    id: 'card',
                    label: 'pay_recap_method_card'.tr(),
                    badge: _brandBadge(
                      bg: _navy,
                      child: const Text(
                        'CB',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                8,
                20,
                12 + MediaQuery.viewPaddingOf(context).bottom,
              ),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  onPressed: _busy ? null : _onConfirm,
                  style: FilledButton.styleFrom(
                    backgroundColor: _navy,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: _navy.withValues(alpha: 0.55),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          'pay_recap_confirm'.tr(
                            namedArgs: {'amount': _money(montant)},
                          ),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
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

  Widget _pointsInfoBanner({
    required int points,
    required int needed,
    required bool canPay,
  }) {
    final body = canPay
        ? 'pay_recap_points_can_pay'.tr()
        : 'pay_recap_points_need'.tr(namedArgs: {'needed': '$needed'});
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3D0),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.card_giftcard_rounded,
              color: Color(0xFFE8A0B8),
              size: 28,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'pay_recap_points_you_have'.tr(
                    namedArgs: {'count': '$points'},
                  ),
                  style: const TextStyle(
                    color: _navy,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  body,
                  style: const TextStyle(
                    color: _muted,
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(18),
      ),
      child: child,
    );
  }

  Widget _infoRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(
            label,
            style: const TextStyle(
              color: _muted,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: _navy,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _priceRow(String label, String value) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: _muted,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: _navy,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _brandBadge({required Color bg, required Widget child}) {
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }

  Widget _methodTile({
    required String id,
    required String label,
    required Widget badge,
  }) {
    final selected = _method == id;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: _busy ? null : () => setState(() => _method = id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: selected ? _selectedBg : _cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? _navy : Colors.transparent,
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: selected ? 0.06 : 0.04),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? _navy : const Color(0xFFC5C8D6),
                    width: 2,
                  ),
                ),
                child: selected
                    ? Center(
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: const BoxDecoration(
                            color: _navy,
                            shape: BoxShape.circle,
                          ),
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              badge,
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: _navy,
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
