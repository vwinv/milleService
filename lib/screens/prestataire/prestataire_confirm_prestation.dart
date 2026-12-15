import 'dart:async';

import 'package:flutter/material.dart';
import 'package:milleservices/controllers/prestationsController.dart';
import 'package:milleservices/models/prestation.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/services/phone_launch_helper.dart';
import 'package:milleservices/services/sizeConfig.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/app_network_image.dart';
import 'package:milleservices/widgets/customButton.dart';
import 'package:provider/provider.dart';

/// Récap d'une prestation en attente : le prestataire voit les infos client,
/// type, adresse, description, image(s), et peut Accepter ou Refuser.
/// Accepter → DeroulementPrestation. Refuser → retour à la liste (mise à jour).
class PrestataireConfirmPrestation extends StatefulWidget {
  final Prestation prestation;

  const PrestataireConfirmPrestation({super.key, required this.prestation});

  @override
  State<PrestataireConfirmPrestation> createState() =>
      _PrestataireConfirmPrestationState();
}

class _PrestataireConfirmPrestationState
    extends State<PrestataireConfirmPrestation> {
  static final _prestationsController = PrestationsController.instance;
  bool _isAccepting = false;
  bool _isRefusing = false;
  bool _hasNewNotifications = false;
  Timer? _watchTimer;
  bool _closedBecauseCancelled = false;
  late Prestation _prestation;

  @override
  void initState() {
    super.initState();
    _prestation = widget.prestation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_refreshPrestation());
      unawaited(_watchCancellation());
    });
    _watchTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(_watchCancellation());
    });
  }

  Future<void> _refreshPrestation() async {
    final token = context.read<UserProvider>().token;
    if (token == null || token.isEmpty) return;
    final res = await _prestationsController.getPrestationById(
      token,
      widget.prestation.id,
    );
    if (!mounted || res.success != true || res.data is! Map) return;
    setState(() {
      _prestation = Prestation.fromJson(
        Map<String, dynamic>.from(res.data as Map),
      );
    });
  }

  @override
  void dispose() {
    _watchTimer?.cancel();
    super.dispose();
  }

  Future<void> _watchCancellation() async {
    if (!mounted || _closedBecauseCancelled || _isAccepting || _isRefusing) {
      return;
    }
    final token = context.read<UserProvider>().token;
    if (token == null || token.isEmpty) return;
    final res = await _prestationsController.getPrestationById(
      token,
      widget.prestation.id,
    );
    if (!mounted || _closedBecauseCancelled) return;
    if (res.success != true || res.data is! Map) return;
    final updated = Prestation.fromJson(
      Map<String, dynamic>.from(res.data as Map),
    );
    if (!updated.isAnnulee) return;
    _closedBecauseCancelled = true;
    _watchTimer?.cancel();
    Utilities().showMesage(
      context,
      'info',
      'Le client a annulé cette prestation.',
    );
    AppNavigation.pop(context, false);
  }

  Future<void> _accepter() async {
    if (_isAccepting || _isRefusing) return;
    final userProvider = context.read<UserProvider>();
    final token = userProvider.token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'Session expirée. Reconnectez-vous.',
      );
      return;
    }
    setState(() => _isAccepting = true);
    var res = await _prestationsController.accepter(
      token,
      widget.prestation.id,
    );
    if (res.status == 401 && mounted) {
      await userProvider.refreshToken();
      final newToken = userProvider.token;
      if (newToken != null && mounted) {
        res = await _prestationsController.accepter(
          newToken,
          widget.prestation.id,
        );
      }
    }
    if (!mounted) return;
    setState(() => _isAccepting = false);
    if (!res.success) {
      Utilities().showMesage(
        context,
        'error',
        Utilities().userMessage(
          res.message,
          'Impossible d\'accepter la prestation.',
        ),
      );
      return;
    }
    Prestation updated = _prestation;
    final data = res.data;
    if (data is Map) {
      try {
        updated = Prestation.fromJson(Map<String, dynamic>.from(data));
      } catch (_) {
        updated = _prestation;
      }
    }
    Utilities().showMesage(context, 'success', 'Demande acceptée.');
    AppNavigation.goPrestatairePrestation(context, updated);
  }

  Future<void> _refuser() async {
    if (_isAccepting || _isRefusing) return;
    final userProvider = context.read<UserProvider>();
    final token = userProvider.token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'Session expirée. Reconnectez-vous.',
      );
      return;
    }
    setState(() => _isRefusing = true);
    var res = await _prestationsController.refuser(token, widget.prestation.id);
    if (res.status == 401 && mounted) {
      await userProvider.refreshToken();
      final newToken = userProvider.token;
      if (newToken != null && mounted) {
        res = await _prestationsController.refuser(
          newToken,
          widget.prestation.id,
        );
      }
    }
    if (!mounted) return;
    setState(() => _isRefusing = false);
    if (!res.success) {
      Utilities().showMesage(
        context,
        'error',
        Utilities().userMessage(
          res.message,
          'Impossible de refuser la prestation.',
        ),
      );
      return;
    }
    if (!mounted) return;
    Utilities().showMesage(context, 'success', 'Demande refusée.');
    AppNavigation.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    SizeConfig().init(context);
    final p = _prestation;
    final clientNom = p.particulier?.displayName ?? '—';
    final typeTache = p.prestations.isNotEmpty
        ? p.prestations
              .map((ligne) {
                final price = ligne.prix;
                if (price == null || price <= 0) return ligne.libelle;
                return '${ligne.libelle} (${price.toStringAsFixed(0)} F)';
              })
              .join(', ')
        : (p.typeDeTache ?? p.service?.libelle ?? '—');
    final adresse =
        p.adresse ?? (p.ville != null && p.ville!.isNotEmpty ? p.ville! : '—');
    final description = p.description ?? 'Aucune description.';
    final imageUrl = p.imageUrl;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios),
          color: Colors.black,
          onPressed: () => AppNavigation.pop(context),
        ),
        title: Text(
          clientNom,
          style: TextStyle(
            color: Colors.black,
            fontSize: SizeConfig.fontSize(SizeConfig.blockSizeHorizontal * 4),
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          IconButton(
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.notifications),
                if (_hasNewNotifications)
                  Positioned(
                    top: 3,
                    right: 2,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: Utilities().colorYellow,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1),
                      ),
                    ),
                  ),
              ],
            ),
            color: Colors.black,
            onPressed: () {},
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: SizeConfig.blockSizeHorizontal * 5,
        ),
        child: Column(
          children: [
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: SizeConfig.blockSizeHorizontal * 5,
                vertical: SizeConfig.blockSizeVertical * 5,
              ),
              decoration: BoxDecoration(
                color: Utilities().colorBlueLight.withOpacity(0.2),
                borderRadius: BorderRadius.circular(
                  SizeConfig.blockSizeHorizontal * 3,
                ),
                border: Border.all(color: Utilities().colorGreyLight),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: EdgeInsets.only(
                      bottom: SizeConfig.blockSizeVertical * 2,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: Utilities().colorGreyDark.withOpacity(0.5),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Noms : $clientNom',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: SizeConfig.fontSize(
                                SizeConfig.blockSizeHorizontal * 3.8,
                              ),
                              color: Colors.black,
                            ),
                          ),
                        ),
                        _contactIcon(
                          Icons.phone,
                          color: Utilities().colorYellow,
                          onTap: () {
                            unawaited(
                              PhoneLaunchHelper.call(
                                context,
                                _prestation.particulier?.telephone,
                              ),
                            );
                          },
                        ),
                        SizedBox(width: SizeConfig.blockSizeHorizontal * 2),
                        _contactIcon(
                          Icons.chat,
                          color: Colors.green[700]!,
                          onTap: () {
                            unawaited(
                              PhoneLaunchHelper.sms(
                                context,
                                _prestation.particulier?.telephone,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: EdgeInsets.symmetric(
                      vertical: SizeConfig.blockSizeVertical * 2,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: Utilities().colorGreyDark.withOpacity(0.5),
                        ),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        SizedBox(
                          width: SizeConfig.blockSizeHorizontal * 26,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Type de prestation',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: SizeConfig.fontSize(
                                    SizeConfig.blockSizeHorizontal * 3.2,
                                  ),

                                  color: Colors.black87,
                                ),
                              ),
                              Text(
                                typeTache,
                                style: TextStyle(
                                  fontWeight: FontWeight.normal,
                                  fontSize: SizeConfig.fontSize(
                                    SizeConfig.blockSizeHorizontal * 3.2,
                                  ),

                                  color: Colors.black87,
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: SizeConfig.blockSizeHorizontal * 28,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Adresse',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: SizeConfig.fontSize(
                                    SizeConfig.blockSizeHorizontal * 3.2,
                                  ),
                                  color: Colors.black87,
                                ),
                              ),
                              Text(
                                adresse,
                                style: TextStyle(
                                  fontWeight: FontWeight.normal,
                                  fontSize: SizeConfig.fontSize(
                                    SizeConfig.blockSizeHorizontal * 3.2,
                                  ),
                                  color: Colors.black87,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: SizeConfig.blockSizeVertical * 2,
                    ),
                    child: Text(
                      'Description',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: SizeConfig.fontSize(
                          SizeConfig.blockSizeHorizontal * 3.5,
                        ),
                        color: Colors.black,
                      ),
                    ),
                  ),
                  Container(
                    padding: EdgeInsets.only(
                      bottom: SizeConfig.blockSizeVertical * 2,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: Utilities().colorGreyDark.withOpacity(0.5),
                        ),
                      ),
                    ),
                    child: Text(
                      description,
                      style: TextStyle(
                        fontSize: SizeConfig.fontSize(
                          SizeConfig.blockSizeHorizontal * 3.2,
                        ),
                        color: Colors.black87,
                        height: 1.4,
                      ),
                    ),
                  ),

                  Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: SizeConfig.blockSizeVertical * 2,
                    ),
                    child: Text(
                      'Image de la tâche à exécuter',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: SizeConfig.fontSize(
                          SizeConfig.blockSizeHorizontal * 3.5,
                        ),
                        color: Colors.black,
                      ),
                    ),
                  ),
                  if (imageUrl != null && imageUrl.isNotEmpty)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(
                        SizeConfig.blockSizeHorizontal * 2,
                      ),
                      child: AppNetworkImage(
                        url: imageUrl,
                        height: SizeConfig.blockSizeVertical * 25,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _imagePlaceholder(),
                      ),
                    )
                  else
                    _imagePlaceholder(),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(
                vertical: SizeConfig.blockSizeVertical * 5,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  CustomButton(
                    title: Center(
                      child: Text(
                        'Accepter',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: SizeConfig.fontSize(
                            SizeConfig.blockSizeHorizontal * 3.5,
                          ),
                        ),
                      ),
                    ),
                    color: Utilities().colorBlueDark,
                    borderColor: Utilities().colorBlueDark,
                    borderRadius: SizeConfig.blockSizeHorizontal * 10,
                    width: SizeConfig.blockSizeHorizontal * 40,
                    height: SizeConfig.blockSizeVertical * 6,
                    isLoading: _isAccepting,
                    onTap: (_isAccepting || _isRefusing) ? null : _accepter,
                  ),
                  CustomButton(
                    title: Center(
                      child: Text(
                        'Refuser',
                        style: TextStyle(
                          color: Color(0xFFE10606),
                          fontWeight: FontWeight.bold,
                          fontSize: SizeConfig.fontSize(
                            SizeConfig.blockSizeHorizontal * 3.5,
                          ),
                        ),
                      ),
                    ),
                    color: Colors.transparent,
                    borderColor: Color(0xFFE10606),
                    borderRadius: SizeConfig.blockSizeHorizontal * 10,
                    width: SizeConfig.blockSizeHorizontal * 40,
                    height: SizeConfig.blockSizeVertical * 6,
                    isLoading: _isRefusing,
                    loadingColor: const Color(0xFFE10606),
                    onTap: (_isAccepting || _isRefusing) ? null : _refuser,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _contactIcon(
    IconData icon, {
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: color,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Padding(
          padding: EdgeInsets.all(SizeConfig.blockSizeHorizontal * 2),
          child: Icon(
            icon,
            color: Colors.white,
            size: SizeConfig.blockSizeHorizontal * 5,
          ),
        ),
      ),
    );
  }

  Widget _detailRow(String label, String? value) {
    return Padding(
      padding: EdgeInsets.only(bottom: SizeConfig.blockSizeVertical * 0.8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: SizeConfig.blockSizeHorizontal * 38,
            child: Text(
              '$label : ',
              style: TextStyle(
                fontWeight: FontWeight.w500,
                fontSize: SizeConfig.fontSize(
                  SizeConfig.blockSizeHorizontal * 3.2,
                ),
                color: Colors.black87,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value ?? '—',
              style: TextStyle(
                fontSize: SizeConfig.fontSize(
                  SizeConfig.blockSizeHorizontal * 3.2,
                ),
                color: Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _imagePlaceholder() {
    return Container(
      height: SizeConfig.blockSizeVertical * 20,
      decoration: BoxDecoration(
        color: Colors.grey.shade200,
        borderRadius: BorderRadius.circular(SizeConfig.blockSizeHorizontal * 2),
        border: Border.all(color: Colors.grey.shade400),
      ),
      child: Center(
        child: Icon(
          Icons.image_outlined,
          size: SizeConfig.blockSizeHorizontal * 12,
          color: Colors.grey.shade500,
        ),
      ),
    );
  }
}
