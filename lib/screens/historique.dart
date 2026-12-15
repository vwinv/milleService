import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/models/prestation.dart';
import 'package:milleservices/providers/prestationsProvider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:milleservices/services/sizeConfig.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/app_loading_view.dart';
import 'package:provider/provider.dart';

/// Page d'historique des prestations.
/// Elle reçoit une liste de prestations et les affiche
/// sous forme de cartes. Carte différente selon le rôle :
/// - PARTICULIER : prestataire, service, date, total des prestations.
/// - PRESTATAIRE : nom client, type de prestation, budget, adresse, icône détail.
class Historique extends StatefulWidget {
  final List<Prestation> prestations;

  /// `en_attente` ou `terminee` : rechargement périodique pour retirer
  /// une demande annulée pendant que la liste est ouverte.
  final String? refreshFilter;

  const Historique({
    super.key,
    required this.prestations,
    this.refreshFilter,
  });

  @override
  State<Historique> createState() => _HistoriqueState();
}

class _HistoriqueState extends State<Historique> {
  late List<Prestation> _items;
  Timer? _timer;
  bool _reloading = false;
  bool _initialLoading = false;

  @override
  void initState() {
    super.initState();
    _items = _applyFilter(widget.prestations);
    if (widget.refreshFilter != null) {
      _initialLoading = _items.isEmpty;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_reload());
      });
      _timer = Timer.periodic(const Duration(seconds: 4), (_) {
        unawaited(_reload());
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  List<Prestation> _applyFilter(List<Prestation> source) {
    switch (widget.refreshFilter) {
      case 'en_attente':
        return source.where((p) => p.isEnAttente).toList();
      case 'terminee':
        return source.where((p) => p.isTerminee || p.isPayee).toList();
      default:
        return List<Prestation>.from(source);
    }
  }

  Future<void> _reload() async {
    if (_reloading || !mounted || widget.refreshFilter == null) return;
    _reloading = true;
    try {
      final provider = context.read<PrestationsProvider>();
      final user = context.read<UserProvider>();
      await provider.loadMyPrestations(user);
      if (!mounted) return;
      setState(() {
        _items = _applyFilter(provider.myPrestations);
        _initialLoading = false;
      });
      if (provider.error != null) {
        Utilities().showMesage(
          context,
          'error',
          Utilities().userMessage(
            provider.error,
            'Impossible de charger l’historique. Réessayez.',
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _initialLoading = false);
        Utilities().showMesage(
          context,
          'error',
          'Impossible de charger l’historique. Réessayez.',
        );
      }
    } finally {
      _reloading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<UserProvider>().user;
    final role = user?.role?.toString() ?? '';
    final isParticulier = role == 'PARTICULIER';

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
        title: Text(
          'profil_history'.tr(),
          style: TextStyle(
            color: Colors.black,
            fontSize: SizeConfig.fontSize(SizeConfig.blockSizeHorizontal * 4),
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      backgroundColor: Colors.white,
      body: _initialLoading
          ? const AppLoadingView(messageKey: 'common_loading_requests')
          : _items.isEmpty
          ? Center(
              child: Text(
                'hist_empty'.tr(),
                style: TextStyle(
                  color: Utilities().colorGreyDark,
                  fontSize: SizeConfig.fontSize(
                    SizeConfig.blockSizeHorizontal * 3.5,
                  ),
                ),
              ),
            )
          : ListView.separated(
              padding: EdgeInsets.symmetric(
                horizontal: SizeConfig.blockSizeHorizontal * 5,
                vertical: SizeConfig.blockSizeVertical * 2,
              ),
              itemCount: _items.length,
              separatorBuilder: (_, __) =>
                  SizedBox(height: SizeConfig.blockSizeVertical * 1.5),
              itemBuilder: (context, index) {
                final p = _items[index];
                if (isParticulier) {
                  return _buildParticulierCard(context, p);
                }
                return _buildPrestataireCard(context, p);
              },
            ),
    );
  }

  Widget _buildParticulierCard(BuildContext context, Prestation p) {
    final prestataireNom = p.prestataire?.nom ?? '—';
    final serviceLibelle = p.service?.libelle ?? '';
    final date = _formatDate(p.createdAt ?? p.acceptedAt ?? p.completedAt);
    final total = p.montantPrestations;
    final montant = total != null ? AppCurrency.formatFromXof(total) : '—';

    return GestureDetector(
      onTap: () {
        AppNavigation.pushParticulierPrestation(context, p);
      },
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: SizeConfig.blockSizeHorizontal * 4,
          vertical: SizeConfig.blockSizeVertical * 1.5,
        ),
        decoration: BoxDecoration(
          color: const Color(0xFFF3F9FF),
          borderRadius: BorderRadius.circular(
            SizeConfig.blockSizeHorizontal * 4,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: SizeConfig.blockSizeHorizontal * 10,
              height: SizeConfig.blockSizeHorizontal * 10,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.person,
                color: Utilities().colorYellow,
                size: SizeConfig.blockSizeHorizontal * 6,
              ),
            ),
            SizedBox(width: SizeConfig.blockSizeHorizontal * 4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'hist_provider'.tr(namedArgs: {'name': prestataireNom}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w600,
                      fontSize: SizeConfig.fontSize(
                        SizeConfig.blockSizeHorizontal * 3.5,
                      ),
                    ),
                  ),
                  SizedBox(height: SizeConfig.blockSizeVertical * 0.5),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          serviceLibelle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Utilities().colorGreyDark,
                            fontSize: SizeConfig.fontSize(
                              SizeConfig.blockSizeHorizontal * 3,
                            ),
                          ),
                        ),
                      ),
                      if (date.isNotEmpty) ...[
                        SizedBox(width: SizeConfig.blockSizeHorizontal * 2),
                        Text(
                          date,
                          style: TextStyle(
                            color: Utilities().colorGreyDark,
                            fontSize: SizeConfig.fontSize(
                              SizeConfig.blockSizeHorizontal * 3,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(width: SizeConfig.blockSizeHorizontal * 3),
            Text(
              montant,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: Colors.black,
                fontWeight: FontWeight.w700,
                fontSize: SizeConfig.fontSize(
                  SizeConfig.blockSizeHorizontal * 3.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Carte pour un PRESTATAIRE : client, type de prestation, budget, adresse, icône œil.
  Widget _buildPrestataireCard(BuildContext context, Prestation p) {
    final clientNom = p.particulier?.displayName ?? '—';
    final serviceLibelle = p.service?.libelle ?? '—';
    final adresse =
        p.adresse ?? (p.ville != null && p.ville!.isNotEmpty ? p.ville : '—');

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          if (p.isEnAttente) {
            AppNavigation.pushPrestataireConfirmPrestation<bool>(context, p)
                .then((value) {
              if (!context.mounted) return;
              if (value == true) {
                AppNavigation.pop(context, true);
                return;
              }
              unawaited(_reload());
            });
          } else {
            AppNavigation.pushPrestatairePrestation(context, p);
          }
        },
        borderRadius: BorderRadius.circular(SizeConfig.blockSizeHorizontal * 4),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: SizeConfig.blockSizeHorizontal * 4,
            vertical: SizeConfig.blockSizeVertical * 1.5,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F9FF),
            borderRadius: BorderRadius.circular(
              SizeConfig.blockSizeHorizontal * 4,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: SizeConfig.blockSizeHorizontal * 10,
                height: SizeConfig.blockSizeHorizontal * 10,
                decoration: BoxDecoration(
                  color: const Color(0xFFB4DBFF).withOpacity(0.5),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.person,
                  color: const Color(0xFFB4DBFF),
                  size: SizeConfig.blockSizeHorizontal * 6,
                ),
              ),
              SizedBox(width: SizeConfig.blockSizeHorizontal * 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'hist_names'.tr(namedArgs: {'name': clientNom}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.w600,
                        fontSize: SizeConfig.fontSize(
                          SizeConfig.blockSizeHorizontal * 3.5,
                        ),
                      ),
                    ),
                    SizedBox(height: SizeConfig.blockSizeVertical * 0.5),
                    Text(
                      'hist_type'.tr(namedArgs: {'type': serviceLibelle}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.w600,
                        fontSize: SizeConfig.fontSize(
                          SizeConfig.blockSizeHorizontal * 3.2,
                        ),
                      ),
                    ),
                    SizedBox(height: SizeConfig.blockSizeVertical * 0.5),
                    Text(
                      'hist_status'.tr(namedArgs: {'status': p.statutLibelle}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Utilities().colorBlueDark,
                        fontWeight: FontWeight.w500,
                        fontSize: SizeConfig.fontSize(
                          SizeConfig.blockSizeHorizontal * 3.2,
                        ),
                      ),
                    ),
                    SizedBox(height: SizeConfig.blockSizeVertical * 0.5),
                    Text(
                      'hist_budget'.tr(
                        namedArgs: {
                          'amount': p.budget != null
                              ? AppCurrency.formatFromXof(p.budget!)
                              : '—',
                        },
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.green[700],
                        fontWeight: FontWeight.w700,
                        fontSize: SizeConfig.fontSize(
                          SizeConfig.blockSizeHorizontal * 3.2,
                        ),
                      ),
                    ),
                    SizedBox(height: SizeConfig.blockSizeVertical * 0.5),
                    Text(
                      'hist_address'.tr(namedArgs: {'address': adresse ?? '—'}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Utilities().colorGreyDark,
                        fontSize: SizeConfig.fontSize(
                          SizeConfig.blockSizeHorizontal * 3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: SizeConfig.blockSizeHorizontal * 2),

              Icon(
                Icons.visibility,
                color: Utilities().colorBlueDark,
                size: SizeConfig.blockSizeHorizontal * 6,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime? d) {
    if (d == null) return '';
    final day = d.day.toString().padLeft(2, '0');
    final month = d.month.toString().padLeft(2, '0');
    final year = d.year.toString();
    return '$day/$month/$year';
  }
}
