import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/controllers/walletController.dart';
import 'package:milleservices/models/wallet.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/keyboard_dismiss.dart';
import 'package:provider/provider.dart';

class Wallet extends StatefulWidget {
  const Wallet({super.key});

  @override
  State<Wallet> createState() => _WalletState();
}

class _WalletState extends State<Wallet> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);
  static const _red = Color(0xFFE53935);

  bool _obscureBalance = true;
  double _balance = 0;
  bool _loadingBalance = true;
  bool _balanceLoadFailed = false;
  bool _isRequestingWithdrawal = false;
  List<WalletTransactionModel> _transactions = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadWallet());
  }

  String _fmt(double value) =>
      AppCurrency.formatFromXof(value, withSymbol: false);

  String get _balanceAmountText {
    if (_balanceLoadFailed) return '—';
    return _fmt(_balance);
  }

  double get _weekAmount {
    final now = DateTime.now();
    final start = now.subtract(Duration(days: now.weekday - 1));
    final from = DateTime(start.year, start.month, start.day);
    return _sumCreditsSince(from);
  }

  double get _monthAmount {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, 1);
    return _sumCreditsSince(from);
  }

  double _sumCreditsSince(DateTime from) {
    var sum = 0.0;
    for (final t in _transactions) {
      if (t.createdAt.isBefore(from)) continue;
      if (t.type.toUpperCase() != 'PRESTATION') continue;
      if (t.amount > 0) sum += t.amount;
    }
    return sum;
  }

  String _chipAmountText(double value) => _fmt(value);

  Future<void> _loadWallet() async {
    final userProvider = context.read<UserProvider>();
    var token = userProvider.token;
    if (token == null || token.isEmpty) {
      if (mounted) {
        setState(() {
          _loadingBalance = false;
          _balanceLoadFailed = true;
        });
        Utilities().showMesage(
          context,
          'error',
          'Connectez-vous pour voir votre portefeuille.',
        );
      }
      return;
    }

    if (mounted) {
      setState(() {
        _loadingBalance = true;
        _balanceLoadFailed = false;
      });
    }

    var res = await WalletController.instance.getMyWallet(token: token);
    if (res.status == 401 && mounted) {
      await userProvider.refreshToken();
      token = userProvider.token;
      if (token != null && token.isNotEmpty) {
        res = await WalletController.instance.getMyWallet(token: token);
      }
    }

    if (!mounted) return;

    if (res.success == true && res.data != null) {
      final parsed = WalletController.instance.parseWalletPayload(res.data);
      setState(() {
        _balance = parsed.wallet?.balance ?? 0;
        _transactions = parsed.transactions;
        _loadingBalance = false;
        _balanceLoadFailed = parsed.wallet == null;
      });
    } else {
      setState(() {
        _loadingBalance = false;
        _balanceLoadFailed = true;
      });
      Utilities().showMesage(
        context,
        'error',
        Utilities().userMessage(
          res.message,
          'Impossible de charger le solde. Réessayez.',
        ),
      );
    }
  }

  String _methodLabelFr(String method) {
    switch (method) {
      case 'ORANGE_MONEY':
        return 'Orange Money';
      case 'WAVE':
        return 'Wave';
      case 'FREE_MONEY':
        return 'Free Money';
      default:
        return method;
    }
  }

  double? _parseMontant(String raw) {
    if (raw.trim().isEmpty) return null;
    final cleaned = raw
        .replaceAll(RegExp(r'[\s\u00A0]'), '')
        .replaceAll(',', '.');
    return double.tryParse(cleaned);
  }

  Future<double?> _showRetraitMontantDialog({
    required String method,
    required double soldeMax,
  }) {
    return showDialog<double>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _RetraitMontantDialog(
        methodLabel: _methodLabelFr(method),
        soldeMax: soldeMax,
        parseMontant: _parseMontant,
      ),
    );
  }

  Future<void> _onRequestWithdrawal(String method) async {
    final userProvider = context.read<UserProvider>();
    final token = userProvider.token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'Session expirée. Veuillez vous reconnecter.',
      );
      return;
    }

    if (_loadingBalance) {
      Utilities().showMesage(context, 'infos', 'Chargement du solde…');
      return;
    }

    if (_balance <= 0) {
      Utilities().showMesage(
        context,
        'error',
        'Solde insuffisant pour une demande de retrait.',
      );
      return;
    }

    final montant = await _showRetraitMontantDialog(
      method: method,
      soldeMax: _balance,
    );
    if (!mounted || montant == null) return;

    setState(() => _isRequestingWithdrawal = true);
    var res = await WalletController.instance.requestWithdrawal(
      token: token,
      method: method,
      amount: montant,
    );
    if (res.status == 401 && mounted) {
      await userProvider.refreshToken();
      final newToken = userProvider.token;
      if (newToken != null && newToken.isNotEmpty) {
        res = await WalletController.instance.requestWithdrawal(
          token: newToken,
          method: method,
          amount: montant,
        );
      }
    }
    if (!mounted) return;
    setState(() => _isRequestingWithdrawal = false);

    if (res.success == true) {
      Utilities().showMesage(
        context,
        'success',
        'Votre demande a été prise en compte. Nous vous reviendrons sous un délai de 48h',
      );
      await _loadWallet();
    } else {
      Utilities().showMesage(
        context,
        'error',
        Utilities().userMessage(
          res.message,
          'Impossible d\'enregistrer la demande de retrait.',
        ),
      );
    }
  }

  String _historyTitle(WalletTransactionModel t) {
    final type = t.type.toUpperCase();
    final meta = t.meta ?? const {};
    if (type == 'PRESTATION') {
      final client = (meta['clientName'] ??
              meta['particulierNom'] ??
              meta['client'] ??
              '')
          .toString()
          .trim();
      if (client.isNotEmpty) {
        return 'presta_gains_history_payment_named'.tr(
          namedArgs: {'name': client},
        );
      }
      return 'presta_gains_history_payment'.tr();
    }
    if (type == 'RETRAIT_PLATEFORME' || type.contains('RETRAIT')) {
      final method = (meta['method'] ?? meta['canal'] ?? '').toString();
      final label = _methodLabelFr(method.isEmpty ? 'WAVE' : method);
      return 'presta_gains_history_withdraw_named'.tr(
        namedArgs: {'method': label},
      );
    }
    return type;
  }

  bool _isCredit(WalletTransactionModel t) {
    final type = t.type.toUpperCase();
    if (type.contains('RETRAIT')) return false;
    return t.amount >= 0 && type == 'PRESTATION';
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final bottom = padding.bottom;

    return Scaffold(
      backgroundColor: _bg,
      body: RefreshIndicator(
        color: _navy,
        onRefresh: _loadWallet,
        child: KeyboardDismissScrollView(
          padding: EdgeInsets.only(bottom: 110 + bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _GainsHeader(
                topInset: padding.top,
                loading: _loadingBalance,
                failed: _balanceLoadFailed,
                obscure: _obscureBalance,
                amountText: _balanceAmountText,
                weekAmount: _chipAmountText(_weekAmount),
                monthAmount: _chipAmountText(_monthAmount),
                onToggleObscure: () =>
                    setState(() => _obscureBalance = !_obscureBalance),
                onRetry: _loadWallet,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
                child: Text(
                  'presta_gains_withdraw_title'.tr(),
                  style: const TextStyle(
                    color: _navy,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Expanded(
                      child: _WithdrawTile(
                        label: 'Orange\nMoney',
                        background: Colors.black,
                        borderColor: Colors.black,
                        labelColor: Colors.white,
                        badgeText: 'OM',
                        badgeBackground: const Color(0xFFEE8131),
                        badgeForeground: Colors.black,
                        busy: _isRequestingWithdrawal || _loadingBalance,
                        onTap: () => _onRequestWithdrawal('ORANGE_MONEY'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _WithdrawTile(
                        label: 'Wave',
                        background: const Color(0xFF5EC5ED),
                        borderColor: const Color(0xFF5EC5ED),
                        labelColor: _navy,
                        badgeText: 'W',
                        badgeBackground: Colors.white,
                        badgeForeground: const Color(0xFF5EC5ED),
                        busy: _isRequestingWithdrawal || _loadingBalance,
                        onTap: () => _onRequestWithdrawal('WAVE'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _WithdrawTile(
                        label: 'Free\nMoney',
                        background: Colors.white,
                        borderColor: const Color(0xFFEBB4B9),
                        labelColor: _red,
                        badgeText: 'F',
                        badgeBackground: const Color(0xFFD03237),
                        badgeForeground: Colors.white,
                        busy: _isRequestingWithdrawal || _loadingBalance,
                        onTap: () => _onRequestWithdrawal('FREE_MONEY'),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 26, 20, 12),
                child: Text(
                  'presta_gains_history'.tr(),
                  style: const TextStyle(
                    color: _navy,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Container(
                  width: double.infinity,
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
                  child: _transactions.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(22),
                          child: Text(
                            'presta_gains_history_empty'.tr(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: _muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )
                      : Column(
                          children: [
                            for (var i = 0; i < _transactions.length; i++) ...[
                              if (i > 0)
                                const Divider(
                                  height: 1,
                                  color: Color(0xFFE8EAF2),
                                ),
                              _HistoryRow(
                                title: _historyTitle(_transactions[i]),
                                date: DateFormat(
                                  'd MMM',
                                  context.locale.toString(),
                                ).format(_transactions[i].createdAt.toLocal()),
                                amountLabel:
                                    '${_isCredit(_transactions[i]) ? '+' : '-'}${_fmt(_transactions[i].amount.abs())} F',
                                credit: _isCredit(_transactions[i]),
                              ),
                            ],
                          ],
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

class _GainsHeader extends StatelessWidget {
  const _GainsHeader({
    required this.topInset,
    required this.loading,
    required this.failed,
    required this.obscure,
    required this.amountText,
    required this.weekAmount,
    required this.monthAmount,
    required this.onToggleObscure,
    required this.onRetry,
  });

  final double topInset;
  final bool loading;
  final bool failed;
  final bool obscure;
  final String amountText;
  final String weekAmount;
  final String monthAmount;
  final VoidCallback onToggleObscure;
  final VoidCallback onRetry;

  /// Bleu maquette Gains (plus clair que le navy global #020B51).
  static const _headerBlue = Color(0xFF0C1771);
  static const _label = Color(0xFFCAD0ED);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: _headerBlue,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(36)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            top: -90,
            right: -70,
            child: IgnorePointer(
              child: Container(
                width: 280,
                height: 280,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.10),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(24, topInset + 12, 24, 26),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'presta_gains_title'.tr(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'presta_gains_available'.tr(),
                  style: const TextStyle(
                    color: _label,
                    fontWeight: FontWeight.w500,
                    fontSize: 15,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: loading
                          ? const Align(
                              alignment: Alignment.centerLeft,
                              child: SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              ),
                            )
                          : _AmountWithCurrency(
                              obscure: obscure && !failed,
                              amountText: failed ? '—' : amountText,
                              showCurrency: !failed,
                              amountSize: 30,
                              currencySize: 26,
                              dotCount: 7,
                              dotSize: 10,
                              dotGap: 7,
                            ),
                    ),
                    if (!failed && !loading) ...[
                      const SizedBox(width: 8),
                      Material(
                        color: Colors.white.withValues(alpha: 0.16),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: onToggleObscure,
                          child: SizedBox(
                            width: 42,
                            height: 42,
                            child: Icon(
                              obscure
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (failed)
                  TextButton(
                    onPressed: onRetry,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.zero,
                    ),
                    child: Text('presta_gains_retry'.tr()),
                  ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: _SummaryChip(
                        label: 'presta_gains_week'.tr(),
                        amountText: weekAmount,
                        obscure: obscure && !failed,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _SummaryChip(
                        label: 'presta_gains_month'.tr(),
                        amountText: monthAmount,
                        obscure: obscure && !failed,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AmountWithCurrency extends StatelessWidget {
  const _AmountWithCurrency({
    required this.obscure,
    required this.amountText,
    required this.showCurrency,
    required this.amountSize,
    required this.currencySize,
    required this.dotCount,
    required this.dotSize,
    required this.dotGap,
  });

  final bool obscure;
  final String amountText;
  final bool showCurrency;
  final double amountSize;
  final double currencySize;
  final int dotCount;
  final double dotSize;
  final double dotGap;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (obscure)
          _MaskedDots(count: dotCount, size: dotSize, gap: dotGap)
        else
          Flexible(
            child: Text(
              amountText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: amountSize,
                fontWeight: FontWeight.w800,
                height: 1.05,
                letterSpacing: 0.2,
              ),
            ),
          ),
        if (showCurrency)
          Text(
            ' ${AppCurrency.symbol(AppCurrency.currentOrDefault())}',
            style: TextStyle(
              color: Colors.white,
              fontSize: currencySize,
              fontWeight: FontWeight.w800,
              height: 1.05,
            ),
          ),
      ],
    );
  }
}

class _MaskedDots extends StatelessWidget {
  const _MaskedDots({
    required this.count,
    required this.size,
    required this.gap,
  });

  final int count;
  final double size;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Container(
            width: size,
            height: size,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
        ],
      ],
    );
  }
}

class _SummaryChip extends StatelessWidget {
  const _SummaryChip({
    required this.label,
    required this.amountText,
    required this.obscure,
  });

  final String label;
  final String amountText;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.72),
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          _AmountWithCurrency(
            obscure: obscure,
            amountText: amountText,
            showCurrency: true,
            amountSize: 16,
            currencySize: 16,
            dotCount: 4,
            dotSize: 7,
            dotGap: 5,
          ),
        ],
      ),
    );
  }
}

class _WithdrawTile extends StatelessWidget {
  const _WithdrawTile({
    required this.label,
    required this.background,
    required this.borderColor,
    required this.labelColor,
    required this.badgeText,
    required this.badgeBackground,
    required this.badgeForeground,
    required this.onTap,
    required this.busy,
  });

  final String label;
  final Color background;
  final Color borderColor;
  final Color labelColor;
  final String badgeText;
  final Color badgeBackground;
  final Color badgeForeground;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          onTap: busy ? null : onTap,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: borderColor, width: 1.2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: badgeBackground,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    badgeText,
                    style: TextStyle(
                      color: badgeForeground,
                      fontWeight: FontWeight.w900,
                      fontSize: badgeText.length > 1 ? 15 : 18,
                      height: 1,
                    ),
                  ),
                ),
                Text(
                  label,
                  textAlign: TextAlign.left,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: labelColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    height: 1.15,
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

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.title,
    required this.date,
    required this.amountLabel,
    required this.credit,
  });

  final String title;
  final String date;
  final String amountLabel;
  final bool credit;

  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);
  static const _green = Color(0xFF1DBF73);
  static const _red = Color(0xFFE53935);

  @override
  Widget build(BuildContext context) {
    final color = credit ? _green : _red;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: credit ? const Color(0xFFE8F8EF) : const Color(0xFFFFEBEE),
              shape: BoxShape.circle,
            ),
            child: Icon(
              credit ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
              color: color,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _navy,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  date,
                  style: const TextStyle(
                    color: _muted,
                    fontWeight: FontWeight.w500,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Text(
            amountLabel,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

typedef _ParseMontant = double? Function(String raw);

class _RetraitMontantDialog extends StatefulWidget {
  const _RetraitMontantDialog({
    required this.methodLabel,
    required this.soldeMax,
    required this.parseMontant,
  });

  final String methodLabel;
  final double soldeMax;
  final _ParseMontant parseMontant;

  @override
  State<_RetraitMontantDialog> createState() => _RetraitMontantDialogState();
}

class _RetraitMontantDialogState extends State<_RetraitMontantDialog> {
  late final TextEditingController _controller;
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currency = AppCurrency.currentOrDefault();
    final symbol = AppCurrency.symbol(currency);
    final maxDisplay = AppCurrency.fromXof(widget.soldeMax, currency);
    final maxStr = AppCurrency.formatFromXof(
      widget.soldeMax,
      code: currency,
      withSymbol: false,
    );
    return AlertDialog(
      title: Text('Retrait — ${widget.methodLabel}'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Solde disponible : $maxStr $symbol',
              style: const TextStyle(fontSize: 13, color: Colors.black54),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _controller,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Montant à retirer',
                suffixText: symbol,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
                ),
              ),
              validator: (value) {
                final entered = widget.parseMontant(value ?? '');
                if (entered == null || entered <= 0) {
                  return 'Saisissez un montant valide.';
                }
                if (entered > maxDisplay + 1e-9) {
                  return 'Le montant ne peut pas dépasser votre solde ($maxStr $symbol).';
                }
                return null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        TextButton(
          onPressed: () {
            if (_formKey.currentState?.validate() != true) return;
            final entered = widget.parseMontant(_controller.text);
            if (entered == null || entered <= 0) return;
            final xof = AppCurrency.toXof(entered, currency);
            if (xof > widget.soldeMax + 1) return;
            Navigator.of(context).pop(xof);
          },
          child: const Text('Confirmer'),
        ),
      ],
    );
  }
}
