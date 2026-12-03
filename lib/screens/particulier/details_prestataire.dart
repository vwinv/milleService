import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/controllers/notificationController.dart';
import 'package:milleservices/models/prestataire.dart';
import 'package:milleservices/models/prestataire_photo.dart';
import 'package:milleservices/providers/prestatairesProvider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/router/route_extras.dart';
import 'package:milleservices/screens/profile_image_crop_page.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:milleservices/services/send_client_demande.dart';
import 'package:milleservices/services/sizeConfig.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/anonymous_identity.dart';
import 'package:milleservices/widgets/app_network_image.dart';
import 'package:milleservices/widgets/prestataire_catalogue_bottom_sheet.dart';
import 'package:milleservices/widgets/prestataire_catalogue_photo_viewer.dart';
import 'package:provider/provider.dart';

String? _resolveConfirmAddress(
  BuildContext context,
  UserProvider userProvider,
) {
  final fromSearch = context
      .read<PrestatairesProvider>()
      .lastSearchAddress
      ?.trim();
  if (fromSearch != null && fromSearch.isNotEmpty) return fromSearch;
  final profile = userProvider.user?.adresse?.toString().trim();
  if (profile != null && profile.isNotEmpty) return profile;
  return null;
}

({double? lat, double? lng}) _resolveConfirmCoords(BuildContext context) {
  final provider = context.read<PrestatairesProvider>();
  return (lat: provider.lastSearchLat, lng: provider.lastSearchLng);
}

class DetailsPrestataire extends StatefulWidget {
  final Prestataire prestataire;
  const DetailsPrestataire({super.key, required this.prestataire});

  @override
  State<DetailsPrestataire> createState() => _DetailsPrestataireState();
}

class _DetailsPrestataireState extends State<DetailsPrestataire> {
  List<PrestatairePhoto> _cataloguePhotos = [];
  bool _catalogueLoading = true;
  bool _sendingDemande = false;
  String? _selectionForId;
  final Set<String> _lockedOffreIds = {};
  final Set<String> _addedOffreIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<PrestatairesProvider>().loadAvisPrestataire(
        widget.prestataire.id,
      );
      _loadCatalogue();
      _trackServiceBrowse();
    });
  }

  Future<void> _trackServiceBrowse() async {
    if (!mounted) return;
    final user = context.read<UserProvider>();
    final token = user.token;
    if (token == null || token.isEmpty || user.isPrestataire) return;
    final search = context.read<PrestatairesProvider>();
    final serviceId = search.lastSearchServiceId?.trim();
    await NotificationController.instance.trackServiceBrowse(
      token,
      serviceId: (serviceId != null && serviceId.isNotEmpty)
          ? serviceId
          : null,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_selectionForId == widget.prestataire.id) return;
    _lockedOffreIds.clear();
    _addedOffreIds.clear();
    final search = context.read<PrestatairesProvider>();
    final service = _serviceFor(search.lastSearchServiceId);
    final chosen = search.selectedCatalogueIds;
    if (service != null) {
      for (final offre in service.prestations) {
        final catalogueId = offre.cataloguePrestationId;
        final prix = offre.prix;
        if (catalogueId != null &&
            chosen.contains(catalogueId) &&
            prix != null &&
            prix > 0) {
          _lockedOffreIds.add(offre.id);
        }
      }
    }
    _selectionForId = widget.prestataire.id;
  }

  PrestataireServiceItem? _serviceFor(String? serviceId) {
    final services = widget.prestataire.services;
    final wanted = serviceId?.trim() ?? '';
    if (wanted.isNotEmpty) {
      for (final service in services) {
        if (service.id == wanted) return service;
      }
      return null;
    }
    return services.isNotEmpty ? services.first : null;
  }

  List<OffrePrestationItem> _pricedLines(PrestataireServiceItem? service) {
    if (service == null) return const [];
    return service.prestations.where((offre) => (offre.prix ?? 0) > 0).toList();
  }

  double? _selectedTotal(List<OffrePrestationItem> lines) {
    var total = 0.0;
    var any = false;
    for (final line in lines) {
      final prix = line.prix;
      if (prix == null || prix <= 0) continue;
      if (_lockedOffreIds.contains(line.id) ||
          _addedOffreIds.contains(line.id)) {
        total += prix;
        any = true;
      }
    }
    return any ? total : null;
  }

  void _toggleOffre(OffrePrestationItem offre, bool? checked) {
    if (_lockedOffreIds.contains(offre.id)) return;
    setState(() {
      if (checked == true) {
        _addedOffreIds.add(offre.id);
      } else {
        _addedOffreIds.remove(offre.id);
      }
    });
  }

  Future<void> _loadCatalogue() async {
    final list = await context
        .read<PrestatairesProvider>()
        .fetchPrestatairePhotos(widget.prestataire.id);
    if (!mounted) return;
    list.sort((a, b) => a.ordre.compareTo(b.ordre));
    setState(() {
      _cataloguePhotos = list;
      _catalogueLoading = false;
    });
  }

  void _openPrestataireMainPhotoViewer() {
    final imageUrl = widget.prestataire.avatarUrl?.trim();
    if (imageUrl == null || imageUrl.isEmpty) return;
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.9),
      builder: (ctx) {
        return GestureDetector(
          onTap: () => AppNavigation.pop(ctx),
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: SafeArea(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: InteractiveViewer(
                      minScale: 1,
                      maxScale: 4,
                      child: Center(
                        child: AppNetworkImage(
                          url: imageUrl,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => Icon(
                            Icons.broken_image,
                            color: Colors.white70,
                            size: SizeConfig.blockSizeHorizontal * 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: SizeConfig.blockSizeVertical * 1.5,
                    right: SizeConfig.blockSizeHorizontal * 4,
                    child: IconButton(
                      onPressed: () => AppNavigation.pop(ctx),
                      icon: const Icon(Icons.close),
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final search = context.watch<PrestatairesProvider>();
    final service = _serviceFor(search.lastSearchServiceId);
    final lines = _pricedLines(service);
    final travelFee = service?.prixDeplacement;
    final total = _selectedTotal(lines);
    final person = widget.prestataire;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => AppNavigation.pop(context),
                    icon: const Icon(Icons.chevron_left, size: 30),
                    color: const Color(0xFF020B51),
                  ),
                  Expanded(
                    child: Text(
                      'details_title'.tr(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFF020B51),
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                _photoCard(person),
                const SizedBox(height: 18),
                _nameRow(person),
                const SizedBox(height: 6),
                Text(
                  _subtitle(person, service),
                  style: const TextStyle(
                    color: Color(0xFF8B8EA3),
                    fontSize: 14,
                    height: 1.3,
                  ),
                ),
                if (person.statutVerification == 'VERIFIE') ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(
                        Icons.verified_user_outlined,
                        size: 18,
                        color: Color(0xFF285030),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'details_verified_short'.tr(),
                        style: const TextStyle(
                          color: Color(0xFF285030),
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                _statRow(person, travelFee),
                if (person.bio != null && person.bio!.trim().isNotEmpty) ...[
                  const SizedBox(height: 22),
                  Text(
                    'details_about'.tr(),
                    style: const TextStyle(
                      color: Color(0xFF020B51),
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    person.bio!.trim(),
                    style: const TextStyle(
                      color: Color(0xFF6E7288),
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                ],
                if (_chipLabels(person, service).isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final label in _chipLabels(person, service))
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0xFFE4E7F0)),
                          ),
                          child: Text(
                            label,
                            style: const TextStyle(
                              color: Color(0xFF020B51),
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                _buildCatalogueSection(),
                if (lines.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  Text(
                    'details_rates_of'.tr(namedArgs: {'name': person.nom}),
                    style: const TextStyle(
                      color: Color(0xFF020B51),
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _ratesCard(lines),
                  const SizedBox(height: 10),
                  Text(
                    'details_add_hint'.tr(),
                    style: const TextStyle(
                      color: Color(0xFF8B8EA3),
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                Text(
                  'details_reviews'.tr(),
                  style: const TextStyle(
                    color: Color(0xFF020B51),
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                _buildAvisList(),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: SizedBox(
                width: double.infinity,
                height: 54,
                child: FilledButton(
                  onPressed: _sendingDemande
                      ? null
                      : () => _onChoisirPrestataire(service, lines),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF020B51),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                    ),
                  ),
                  child: _sendingDemande
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          total == null
                              ? 'details_choose_named'.tr(
                                  namedArgs: {'name': person.nom},
                                )
                              : 'details_choose_priced'.tr(
                                  namedArgs: {
                                    'name': person.nom,
                                    'amount': AppCurrency.formatFromXof(total),
                                  },
                                ),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _photoCard(Prestataire person) {
    final url = person.avatarUrl?.trim();
    final hasPhoto = url != null && url.isNotEmpty;
    return Container(
      height: kPrestataireBannerHeight,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFFE8EAF6),
        borderRadius: BorderRadius.circular(kPrestataireBannerRadius),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasPhoto
          ? GestureDetector(
              onTap: _openPrestataireMainPhotoViewer,
              child: AppNetworkImage(
                url: url,
                fit: BoxFit.cover,
                alignment: Alignment.center,
                width: double.infinity,
                height: double.infinity,
              ),
            )
          : Center(child: _initials(person.nom)),
    );
  }

  Widget _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    final letters = parts.isEmpty
        ? '?'
        : (parts.length == 1
                  ? parts.first.substring(0, 1)
                  : '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}')
              .toUpperCase();
    return CircleAvatar(
      radius: 56,
      backgroundColor: const Color(0xFFE8EAF6),
      child: Text(
        letters,
        style: const TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.w800,
          color: Color(0xFF020B51),
        ),
      ),
    );
  }

  Widget _nameRow(Prestataire person) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            person.nom,
            style: const TextStyle(
              color: Color(0xFF020B51),
              fontSize: 22,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
        ),
        if (person.nbAvis > 0) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF6DC),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.star, size: 16, color: Color(0xFFFFC83A)),
                const SizedBox(width: 4),
                Text(
                  'search_reviews'.tr(
                    namedArgs: {
                      'note': _note(person.noteMoyenne),
                      'count': '${person.nbAvis}',
                    },
                  ),
                  style: const TextStyle(
                    color: Color(0xFF020B51),
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _statRow(Prestataire person, double? travelFee) {
    final cards = <Widget>[
      _statCard(
        person.nbAvis > 0
            ? '${_note(person.noteMoyenne)} / ${person.noteSur}'
            : '—',
        'details_note_label'.tr(),
      ),
      _statCard('${person.nbMissions}', 'details_missions_label'.tr()),
      if (travelFee != null && travelFee > 0)
        _statCard(
          AppCurrency.formatFromXof(travelFee, withSymbol: false),
          'details_travel_fee'.tr(
            namedArgs: {
              'currency': AppCurrency.symbol(AppCurrency.currentOrDefault()),
            },
          ),
        ),
    ];
    return Row(
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: cards[i]),
        ],
      ],
    );
  }

  Widget _statCard(String value, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Text(
            value,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF020B51),
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF8B8EA3), fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _ratesCard(List<OffrePrestationItem> lines) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          for (var i = 0; i < lines.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: Color(0xFFE8EAF2)),
            _rateRow(lines[i]),
          ],
        ],
      ),
    );
  }

  Widget _rateRow(OffrePrestationItem offre) {
    final locked = _lockedOffreIds.contains(offre.id);
    final checked = locked || _addedOffreIds.contains(offre.id);
    return InkWell(
      onTap: locked ? null : () => _toggleOffre(offre, !checked),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
        child: Row(
          children: [
            IgnorePointer(
              child: Checkbox(
                value: checked,
                activeColor: const Color(0xFF020B51),
                side: const BorderSide(color: Color(0xFFC9CDDC), width: 1.6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4),
                ),
                onChanged: (_) {},
              ),
            ),
            Expanded(
              child: Text(
                offre.libelle,
                style: const TextStyle(
                  color: Color(0xFF020B51),
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '+ ${AppCurrency.formatFromXof(offre.prix!)}',
              style: const TextStyle(
                color: Color(0xFF020B51),
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<String> _chipLabels(
    Prestataire person,
    PrestataireServiceItem? service,
  ) {
    final labels = <String>[];
    void add(String raw) {
      final name = raw.trim();
      if (name.isEmpty || labels.contains(name)) return;
      labels.add(name);
    }

    if (service != null) {
      add(service.libelle);
      for (final offre in service.prestations) {
        add(offre.libelle);
      }
    } else {
      for (final item in person.services) {
        add(item.libelle);
      }
    }
    if (labels.length > 6) return labels.sublist(0, 6);
    return labels;
  }

  String _subtitle(Prestataire person, PrestataireServiceItem? service) {
    final parts = <String>[];
    final metier = service?.libelle.trim() ?? '';
    if (metier.isNotEmpty) parts.add(metier);
    final place = (person.adresse ?? '').split(',').first.trim();
    if (place.isNotEmpty) {
      parts.add(place);
    } else {
      final zone = person.zoneAffichage.split(',').first.trim();
      if (zone.isNotEmpty) parts.add(zone);
    }
    if (person.distanceMetres > 0) parts.add(_distance(person.distanceMetres));
    return parts.join(' · ');
  }

  String _distance(int metres) {
    if (metres < 1000) return '$metres m';
    final km = metres / 1000;
    final text = km >= 10
        ? km.toStringAsFixed(0)
        : km.toStringAsFixed(1).replaceAll('.', ',');
    return '$text km';
  }

  String _note(double note) =>
      note.toStringAsFixed(note % 1 == 0 ? 0 : 1).replaceAll('.', ',');

  Widget _buildCatalogueSection() {
    if (_catalogueLoading) {
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: SizeConfig.blockSizeHorizontal * 5,
          vertical: SizeConfig.blockSizeVertical * 2,
        ),
        child: SizedBox(
          height: SizeConfig.blockSizeVertical * 10,
          child: const Center(
            child: SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      );
    }
    if (_cataloguePhotos.isEmpty) {
      return const SizedBox.shrink();
    }

    final photos = _cataloguePhotos;
    final height = SizeConfig.blockSizeVertical * 10;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 22),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'presta_catalog'.tr(),
                style: TextStyle(
                  fontSize: SizeConfig.fontSize(
                    SizeConfig.blockSizeHorizontal * 3.5,
                  ),
                  fontWeight: FontWeight.normal,
                ),
              ),
              if (photos.length > 4)
                GestureDetector(
                  onTap: () =>
                      showPrestataireCatalogueBottomSheet(context, photos),
                  child: Text(
                    'presta_see_more'.tr(),
                    style: TextStyle(
                      fontSize: SizeConfig.fontSize(
                        SizeConfig.blockSizeHorizontal * 3,
                      ),
                      color: Utilities().colorBlue,
                      fontWeight: FontWeight.w500,
                      decoration: TextDecoration.underline,
                      decorationColor: Utilities().colorBlue,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(
            children: List.generate(4, (index) {
              final hasPhoto = index < photos.length;
              if (hasPhoto) {
                final photo = photos[index];
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: index == 0 ? 0 : 8),
                    child: GestureDetector(
                      onTap: () => showPrestataireCataloguePhotoViewer(
                        context,
                        photos,
                        initialIndex: index,
                      ),
                      child: Container(
                        height: height,
                        decoration: BoxDecoration(
                          color: Utilities().colorGreyLightDark,
                          borderRadius: BorderRadius.circular(
                            SizeConfig.blockSizeHorizontal * 2,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: AppNetworkImage(
                          url: photo.url,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Icon(
                            Icons.image_not_supported,
                            color: Utilities().colorGreyDark,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(left: index == 0 ? 0 : 8),
                  child: Container(
                    height: height,
                    decoration: BoxDecoration(
                      color: Utilities().colorGreyLightDark,
                      borderRadius: BorderRadius.circular(
                        SizeConfig.blockSizeHorizontal * 2,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }

  Future<void> _onChoisirPrestataire(
    PrestataireServiceItem? service,
    List<OffrePrestationItem> lines,
  ) async {
    final userProvider = context.read<UserProvider>();
    final prestataireServiceId = service?.prestataireServiceId;
    if (service == null ||
        prestataireServiceId == null ||
        prestataireServiceId.isEmpty) {
      if (mounted) {
        Utilities().showMesage(context, 'error', 'details_no_service'.tr());
      }
      return;
    }
    final known = lines.map((offre) => offre.id).toSet();
    final ids = [..._lockedOffreIds, ..._addedOffreIds].where(known.contains);
    if (lines.isNotEmpty && ids.isEmpty) {
      Utilities().showMesage(context, 'error', 'details_select_offer'.tr());
      return;
    }
    final coords = _resolveConfirmCoords(context);
    final extra = ConfirmPrestationExtra(
      prestataire: widget.prestataire,
      prestataireServiceId: prestataireServiceId,
      serviceLibelle: service.libelle,
      adresseParticulier: _resolveConfirmAddress(context, userProvider),
      latitude: coords.lat,
      longitude: coords.lng,
      offrePrestationIds: ids.toList(),
    );
    final token = userProvider.token;
    if (token == null || token.isEmpty) {
      if (mounted) {
        Utilities().showMesage(context, 'infos', 'details_need_login'.tr());
        AppNavigation.resumeConfirmPrestationAfterAuth(context, extra);
        AppNavigation.goParticulierLogin(context);
      }
      return;
    }
    setState(() => _sendingDemande = true);
    await sendClientDemande(context, extra);
    if (mounted) setState(() => _sendingDemande = false);
  }

  Widget _buildAvisList() {
    final provider = context.watch<PrestatairesProvider>();
    if (provider.avisLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final avis = provider.prestataireAvis;
    if (avis.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          'details_no_reviews'.tr(),
          style: const TextStyle(color: Color(0xFF8B8EA3), fontSize: 14),
        ),
      );
    }
    return Column(
      children: [
        for (final review in avis) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AnonymousAvatar(
                      name: review.nomClient,
                      avatarUrl: review.avatarUrl,
                      anonyme: review.anonyme,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AnonymousBlurredText(
                        text: review.nomClient,
                        anonyme: review.anonyme,
                        style: const TextStyle(
                          color: Color(0xFF020B51),
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    Row(
                      children: List.generate(5, (index) {
                        return Icon(
                          index < review.note ? Icons.star : Icons.star_border,
                          size: 16,
                          color: const Color(0xFF020B51),
                        );
                      }),
                    ),
                  ],
                ),
                if (review.commentaire != null &&
                    review.commentaire!.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    review.commentaire!.trim(),
                    style: const TextStyle(
                      color: Color(0xFF6E7288),
                      fontSize: 14,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

