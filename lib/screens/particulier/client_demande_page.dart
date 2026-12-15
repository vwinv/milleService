import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:milleservices/controllers/geocodingController.dart';
import 'package:milleservices/controllers/prestatairesController.dart';
import 'package:milleservices/controllers/userController.dart';
import 'package:milleservices/models/prestataire.dart';
import 'package:milleservices/models/service_category.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/prestatairesProvider.dart';
import 'package:milleservices/router/route_extras.dart';
import 'package:milleservices/services/send_client_demande.dart';
import 'package:milleservices/screens/particulier/client_categories_page.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/address_line_helper.dart';
import 'package:milleservices/services/location_permission_gate.dart';
import 'package:milleservices/services/sizeConfig.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/address_autocomplete_field.dart';
import 'package:milleservices/widgets/app_network_image.dart';
import 'package:provider/provider.dart';

/// Écran « Votre demande », ouvert depuis une catégorie de l'accueil.
class ClientDemandePage extends StatefulWidget {
  const ClientDemandePage({
    super.key,
    this.serviceId,
    this.reorderProvider,
    this.initialCatalogueIds = const [],
    this.previousOffreIds = const [],
  });

  final String? serviceId;

  /// Recommande le même prestataire : la suite ouvre le suivi.
  final Prestataire? reorderProvider;
  final List<String> initialCatalogueIds;
  final List<String> previousOffreIds;

  @override
  State<ClientDemandePage> createState() => _ClientDemandePageState();
}

class _ClientDemandePageState extends State<ClientDemandePage> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FA);
  static const _card = Color(0xFFF1F3FF);
  static const _muted = Color(0xFF8B8EA3);

  final _address = TextEditingController();
  final _details = TextEditingController();
  final _detailsFocus = FocusNode();
  final _detailsFieldKey = GlobalKey();
  final _picker = ImagePicker();

  AddressSelection? _selection;
  String? _serviceId;
  bool _usingGps = false;
  bool _locating = false;
  bool _locationReady = false;
  List<_DemandeAddress> _savedAddresses = const [];
  String? _pickedAddressId;
  bool _searching = false;
  bool _wishesLoading = false;
  String? _wishesLocale;
  List<_CatalogueWish> _wishes = const [];
  final _selectedWishes = <String>{};
  bool _appliedReorderWishes = false;
  final _photos = <XFile>[];

  @override
  void initState() {
    super.initState();
    _serviceId = widget.serviceId;
    _address.addListener(_onAddressEdited);
    _detailsFocus.addListener(() {
      if (!mounted) return;
      setState(() {});
      if (_detailsFocus.hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final target = _detailsFieldKey.currentContext;
          if (target == null || !mounted) return;
          Scrollable.ensureVisible(
            target,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOut,
            alignment: 0.05,
          );
        });
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final saved = _loadSavedAddresses();
      await context.read<PrestatairesProvider>().refreshServices();
      if (!mounted) return;
      await _useCurrentLocation();
      await saved;
    });
  }

  @override
  void dispose() {
    _address.removeListener(_onAddressEdited);
    _address.dispose();
    _detailsFocus.dispose();
    _details.dispose();
    super.dispose();
  }

  void _onAddressEdited() {
    final text = _address.text.trim();
    final selectedName = _selection?.displayName.trim() ?? '';
    final diverged = _selection != null && text != selectedName;
    final picked = _pickedAddress();
    final pickedDiverged = picked != null && text != picked.label.trim();
    if (!diverged && !pickedDiverged) return;
    setState(() {
      _usingGps = false;
      if (diverged) _selection = null;
      if (pickedDiverged) _pickedAddressId = null;
    });
  }

  _DemandeAddress? _pickedAddress() {
    final id = _pickedAddressId;
    if (id == null) return null;
    for (final item in _savedAddresses) {
      if (item.id == id) return item;
    }
    return null;
  }

  Future<void> _loadSavedAddresses() async {
    final token = context.read<UserProvider>().token;
    if (token == null || token.isEmpty) return;
    final res = await UserController.instance.listAdresses(token);
    if (!mounted || res.success != true) return;
    setState(() => _savedAddresses = _parseSavedAddresses(res.data));
  }

  List<_DemandeAddress> _parseSavedAddresses(dynamic raw) {
    final list = raw is List
        ? raw
        : (raw is Map && raw['data'] is List ? raw['data'] as List : const []);
    return [
      for (final item in list)
        if (item is Map)
          _DemandeAddress(
            id: item['id']?.toString() ?? '',
            label: item['libelle']?.toString().trim() ?? '',
            latitude: _coord(item['latitude']),
            longitude: _coord(item['longitude']),
          ),
    ].where((item) => item.id.isNotEmpty && item.label.isNotEmpty).toList();
  }

  double? _coord(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  void _pickSavedAddress(_DemandeAddress item) {
    FocusManager.instance.primaryFocus?.unfocus();
    _selection = AddressSelection(
      displayName: item.label,
      lat: item.latitude,
      lng: item.longitude,
    );
    _pickedAddressId = item.id;
    _usingGps = false;
    if (_address.text != item.label) {
      _address.text = item.label;
    }
    setState(() {});
  }

  ServiceCategory? _service(List<ServiceCategory> services) {
    final id = _serviceId;
    if (id == null) return null;
    for (final service in services) {
      if (service.id?.toString() == id) return service;
    }
    return null;
  }

  void _toggleCurrentLocation() {
    if (_usingGps) {
      setState(() => _usingGps = false);
      return;
    }
    _useCurrentLocation();
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _locating = true);
    final latLng = await LocationPermissionGate.getCurrentLatLng(
      context: context,
      role: AppLocationRole.particulier,
    );
    if (!mounted) return;
    if (latLng == null) {
      setState(() {
        _locating = false;
        _locationReady = true;
      });
      return;
    }
    final line = await AddressLineHelper.reverseGeocodeFromLatLng(latLng);
    if (!mounted) return;
    final display = (line == null || line.isEmpty) ? '' : line;
    _address.text = display;
    _selection = AddressSelection(
      displayName: display,
      lat: latLng.latitude,
      lng: latLng.longitude,
    );
    setState(() {
      _usingGps = true;
      _locating = false;
      _locationReady = true;
      _pickedAddressId = null;
    });
  }

  Future<void> _changeService() async {
    final picked = await Navigator.of(context).push<ServiceCategory>(
      MaterialPageRoute(
        builder: (_) => const ClientCategoriesPage(returnSelection: true),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _serviceId = picked.id?.toString());
    await _loadWishes();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final code = context.locale.languageCode;
    if (_wishesLocale == code || _wishesLoading) return;
    if (_serviceId == null || _serviceId!.isEmpty) return;
    _loadWishes();
  }

  Future<void> _loadWishes() async {
    final id = _serviceId;
    final lang = context.locale.languageCode;
    if (id == null || id.isEmpty) {
      if (mounted) {
        setState(() {
          _wishes = const [];
          _wishesLoading = false;
        });
      }
      return;
    }
    setState(() => _wishesLoading = true);
    final result = await PrestatairesController().getServicePrestations(
      id,
      lang: lang,
    );
    if (!mounted || _serviceId != id) return;
    if (context.locale.languageCode != lang) {
      setState(() => _wishesLoading = false);
      _loadWishes();
      return;
    }
    final wishes = result.success == true && result.data is List
        ? (result.data as List)
              .whereType<Map>()
              .map((raw) {
                final item = Map<String, dynamic>.from(raw);
                return _CatalogueWish(
                  id: item['id']?.toString().trim() ?? '',
                  label: item['libelle']?.toString().trim() ?? '',
                );
              })
              .where((wish) => wish.id.isNotEmpty && wish.label.isNotEmpty)
              .toList()
        : <_CatalogueWish>[];
    setState(() {
      _wishes = wishes;
      _wishesLocale = lang;
      _wishesLoading = false;
      _selectedWishes.removeWhere(
        (id) => wishes.every((wish) => wish.id != id),
      );
      if (!_appliedReorderWishes && wishes.isNotEmpty) {
        final known = wishes.map((wish) => wish.id).toSet();
        _selectedWishes.addAll(
          widget.initialCatalogueIds.where(known.contains),
        );
        _appliedReorderWishes = true;
      }
    });
  }

  Future<void> _addPhotos() async {
    final files = await _picker.pickMultiImage(imageQuality: 80);
    if (!mounted || files.isEmpty) return;
    setState(() => _photos.addAll(files));
  }

  Future<void> _seeProviders(ServiceCategory? service) async {
    if (service == null) {
      Utilities().showMesage(context, 'error', 'demande_service_required'.tr());
      return;
    }
    final address = _address.text.trim();
    if (address.isEmpty) {
      Utilities().showMesage(context, 'error', 'demande_address_required'.tr());
      return;
    }
    setState(() => _searching = true);
    final coords = await GeocodingController().resolveCoordinates(
      address: address,
      selection: _selection,
    );
    if (!mounted) return;
    if (coords == null) {
      setState(() => _searching = false);
      Utilities().showMesage(
        context,
        'error',
        'demande_address_geocode_failed'.tr(),
      );
      return;
    }
    final users = context.read<UserProvider>();
    final providers = context.read<PrestatairesProvider>();
    await providers.loadSearch(
      serviceId: service.id?.toString(),
      userProvider: users,
      searchLat: coords.lat,
      searchLng: coords.lng,
      searchAddress: address,
      cataloguePrestationIds: _selectedWishes.toList(),
    );
    if (!mounted) return;
    setState(() => _searching = false);
    final error = providers.searchError;
    if (error != null) {
      Utilities().showMesage(
        context,
        'error',
        Utilities().userMessage(error, 'Recherche impossible. Réessayez.'),
      );
      return;
    }
    await AppNavigation.pushParticulierSearch(context);
  }

  Future<void> _sendToChosenProvider(ServiceCategory? service) async {
    final chosen = widget.reorderProvider;
    if (chosen == null) {
      await _seeProviders(service);
      return;
    }
    if (service == null) {
      Utilities().showMesage(context, 'error', 'demande_service_required'.tr());
      return;
    }
    final address = _address.text.trim();
    if (address.isEmpty) {
      Utilities().showMesage(context, 'error', 'demande_address_required'.tr());
      return;
    }
    setState(() => _searching = true);
    final coords = await GeocodingController().resolveCoordinates(
      address: address,
      selection: _selection,
    );
    if (!mounted) return;
    if (coords == null) {
      setState(() => _searching = false);
      Utilities().showMesage(
        context,
        'error',
        'demande_address_geocode_failed'.tr(),
      );
      return;
    }
    final users = context.read<UserProvider>();
    final providers = context.read<PrestatairesProvider>();
    await providers.loadSearch(
      serviceId: service.id?.toString(),
      userProvider: users,
      searchLat: coords.lat,
      searchLng: coords.lng,
      searchAddress: address,
      cataloguePrestationIds: _selectedWishes.toList(),
    );
    if (!mounted) return;
    setState(() => _searching = false);
    final error = providers.searchError;
    if (error != null) {
      Utilities().showMesage(
        context,
        'error',
        Utilities().userMessage(error, 'Recherche impossible. Réessayez.'),
      );
      return;
    }
    Prestataire? match;
    for (final provider in providers.searchResults) {
      if (provider.id == chosen.id) {
        match = provider;
        break;
      }
    }
    if (match == null) {
      Utilities().showMesage(
        context,
        'error',
        'demande_provider_unavailable'.tr(),
      );
      return;
    }
    final serviceId = service.id?.toString();
    PrestataireServiceItem? offered;
    for (final item in match.services) {
      if (serviceId != null && item.id == serviceId) {
        offered = item;
        break;
      }
    }
    offered ??= match.services.isNotEmpty ? match.services.first : null;
    final priced = (offered?.prestations ?? const <OffrePrestationItem>[])
        .where((offre) => (offre.prix ?? 0) > 0)
        .toList();
    final knownPrices = priced.map((offre) => offre.id).toSet();
    final offreIds = <String>[];
    final labels = <String>[];
    for (final catalogueId in _selectedWishes) {
      var label = '';
      for (final wish in _wishes) {
        if (wish.id == catalogueId) {
          label = wish.label.trim();
          break;
        }
      }
      if (label.isNotEmpty) labels.add(label);
      final offre = _pricedOfferFor(priced, catalogueId, label);
      if (offre != null && !offreIds.contains(offre.id)) {
        offreIds.add(offre.id);
      }
    }
    if (offreIds.isEmpty) {
      for (final id in widget.previousOffreIds) {
        if (knownPrices.contains(id) && !offreIds.contains(id)) {
          offreIds.add(id);
        }
      }
    }
    final extra = ConfirmPrestationExtra(
      prestataire: match,
      prestataireServiceId: offered?.prestataireServiceId,
      serviceLibelle: offered?.libelle ?? service.libelle,
      adresseParticulier: address,
      latitude: coords.lat,
      longitude: coords.lng,
      offrePrestationIds: offreIds,
      typeDeTache: labels.isEmpty ? null : labels.join(', '),
    );
    final token = users.token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(context, 'infos', 'details_need_login'.tr());
      AppNavigation.resumeConfirmPrestationAfterAuth(context, extra);
      AppNavigation.goParticulierLogin(context);
      return;
    }
    setState(() => _searching = true);
    await sendClientDemande(context, extra);
    if (mounted) setState(() => _searching = false);
  }

  OffrePrestationItem? _pricedOfferFor(
    List<OffrePrestationItem> priced,
    String catalogueId,
    String label,
  ) {
    for (final offre in priced) {
      if (offre.cataloguePrestationId == catalogueId) return offre;
    }
    final wanted = label.toLowerCase();
    if (wanted.isEmpty) return null;
    for (final offre in priced) {
      if (offre.libelle.trim().toLowerCase() == wanted) return offre;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    SizeConfig().init(context);
    final services = context.watch<PrestatairesProvider>().services;
    final service = _service(services);
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    final detailsFocused = _detailsFocus.hasFocus;
    final keyboardOpen = keyboard > 0;

    return Scaffold(
      backgroundColor: _bg,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.manual,
                padding: EdgeInsets.fromLTRB(
                  20,
                  8,
                  20,
                  detailsFocused ? 28 : 16,
                ),
                children: [
                  SizedBox(
                    height: 44,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _BackButton(
                            onTap: () => Navigator.of(context).maybePop(),
                          ),
                        ),
                        Text(
                          'demande_screen_title'.tr(),
                          style: const TextStyle(
                            color: _navy,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  _label('demande_address_label'),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: _usingGps ? const Color(0xFFE4E7EE) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: 52,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Icon(
                              Icons.location_on_outlined,
                              color: _usingGps ? _navy : _muted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Stack(
                            children: [
                              AddressAutocompleteField(
                                controller: _address,
                                enabled: !_usingGps,
                                inset: false,
                                borderColor: Colors.transparent,
                                fillColor: Colors.transparent,
                                label: '',
                                labelStyle: const TextStyle(fontSize: 0),
                                placeholder: 'demande_address_placeholder'.tr(),
                                textfieldStyle: const TextStyle(
                                  color: _navy,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                                placeholderStyle: const TextStyle(
                                  color: _muted,
                                ),
                                height: 52,
                                width: double.infinity,
                                biasLat: _selection?.lat,
                                biasLng: _selection?.lng,
                                onSelectionChanged: (selection) {
                                  _selection = selection;
                                  if (_usingGps) {
                                    setState(() => _usingGps = false);
                                  }
                                },
                              ),
                              if (_usingGps)
                                Positioned.fill(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => setState(() {
                                      _usingGps = false;
                                    }),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_locationReady &&
                      !_usingGps &&
                      _savedAddresses.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'account_addresses'.tr(),
                      style: const TextStyle(
                        color: _navy,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (
                      var index = 0;
                      index < _savedAddresses.length;
                      index++
                    ) ...[
                      if (index > 0) const SizedBox(height: 8),
                      _SavedAddressChoice(
                        label: _savedAddresses[index].label,
                        selected: _savedAddresses[index].id == _pickedAddressId,
                        onTap: () => _pickSavedAddress(_savedAddresses[index]),
                      ),
                    ],
                  ],
                  const SizedBox(height: 10),
                  Material(
                    color: _card,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      onTap: _locating ? null : _toggleCurrentLocation,
                      borderRadius: BorderRadius.circular(16),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: const BoxDecoration(
                                color: Color(0xFF2F6BFF),
                                shape: BoxShape.circle,
                              ),
                              child: _locating
                                  ? const Padding(
                                      padding: EdgeInsets.all(8),
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.my_location,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'demande_use_location'.tr(),
                                    style: const TextStyle(
                                      color: _navy,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (_usingGps &&
                                      _address.text.trim().isNotEmpty)
                                    Text(
                                      'demande_location_selected'.tr(
                                        namedArgs: {
                                          'address': _address.text.trim(),
                                        },
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: _navy,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (_usingGps)
                              const Icon(Icons.check, color: _navy),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  _label('demande_service_chosen'),
                  const SizedBox(height: 8),
                  Material(
                    color: _card,
                    borderRadius: BorderRadius.circular(18),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: _serviceIcon(service),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              service?.libelle?.toString().trim().isNotEmpty ==
                                      true
                                  ? service!.libelle.toString()
                                  : 'demande_choose_service'.tr(),
                              style: const TextStyle(
                                color: _navy,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: services.isEmpty ? null : _changeService,
                            child: Text(
                              'demande_change'.tr(),
                              style: const TextStyle(
                                color: Color(0xFF2F6BFF),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  _label('demande_wished'),
                  const SizedBox(height: 8),
                  if (_wishesLoading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: _navy,
                          ),
                        ),
                      ),
                    )
                  else if (_wishes.isEmpty)
                    Text(
                      'demande_no_wishes'.tr(),
                      style: const TextStyle(color: _muted, height: 1.35),
                    )
                  else
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        children: [
                          for (
                            var index = 0;
                            index < _wishes.length;
                            index++
                          ) ...[
                            if (index > 0)
                              const Divider(
                                height: 1,
                                color: Color(0xFFEEF0F6),
                              ),
                            _WishRow(
                              label: _wishes[index].label,
                              selected: _selectedWishes.contains(
                                _wishes[index].id,
                              ),
                              onTap: () {
                                setState(() {
                                  final id = _wishes[index].id;
                                  if (!_selectedWishes.add(id)) {
                                    _selectedWishes.remove(id);
                                  }
                                });
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  const SizedBox(height: 22),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _card,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.info_outline, color: _navy, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'demande_sent_note'.tr(),
                            style: const TextStyle(
                              color: _navy,
                              height: 1.35,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  KeyedSubtree(
                    key: _detailsFieldKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label('demande_describe'),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _details,
                          focusNode: _detailsFocus,
                          minLines: detailsFocused ? 5 : 3,
                          maxLines: detailsFocused ? 10 : 5,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          scrollPadding: const EdgeInsets.only(bottom: 120),
                          decoration: InputDecoration(
                            hintText: 'demande_describe_hint'.tr(),
                            hintStyle: const TextStyle(color: _muted),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  _label('demande_photos'),
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: _addPhotos,
                    borderRadius: BorderRadius.circular(16),
                    child: CustomPaint(
                      painter: const _DashedRRectPainter(),
                      child: SizedBox(
                        height: 110,
                        width: double.infinity,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.photo_camera_outlined,
                              color: _navy,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'demande_add_photos'.tr(),
                              style: const TextStyle(
                                color: _navy,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_photos.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 72,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _photos.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.file(
                              File(_photos[index].path),
                              width: 72,
                              height: 72,
                              fit: BoxFit.cover,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (detailsFocused && keyboardOpen)
              Material(
                color: Colors.white,
                elevation: 2,
                child: SafeArea(
                  top: false,
                  bottom: false,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _detailsFocus.unfocus,
                      child: Text(
                        'demande_close_keyboard'.tr(),
                        style: const TextStyle(
                          color: _navy,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (!detailsFocused || !keyboardOpen)
              Container(
                padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + bottom),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x14020B51),
                      blurRadius: 16,
                      offset: Offset(0, -4),
                    ),
                  ],
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: _searching
                        ? null
                        : () => widget.reorderProvider == null
                              ? _seeProviders(service)
                              : _sendToChosenProvider(service),
                    style: FilledButton.styleFrom(
                      backgroundColor: _navy,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(26),
                      ),
                    ),
                    child: Text(
                      widget.reorderProvider == null
                          ? 'demande_see_providers'.tr()
                          : 'demande_send'.tr(),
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
}

Widget _label(String key) {
  return Text(
    key.tr(),
    style: const TextStyle(
      color: _ClientDemandePageState._navy,
      fontWeight: FontWeight.w800,
    ),
  );
}

Widget _serviceIcon(ServiceCategory? service) {
  final url = service?.icone?.trim() ?? '';
  final uri = Uri.tryParse(url);
  final remote =
      uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
  if (!remote) {
    return const Icon(
      Icons.handyman_outlined,
      color: _ClientDemandePageState._navy,
    );
  }
  return AppNetworkImage(url: url, fit: BoxFit.cover);
}

class _CatalogueWish {
  const _CatalogueWish({required this.id, required this.label});

  final String id;
  final String label;
}

class _DemandeAddress {
  const _DemandeAddress({
    required this.id,
    required this.label,
    this.latitude,
    this.longitude,
  });

  final String id;
  final String label;
  final double? latitude;
  final double? longitude;
}

class _SavedAddressChoice extends StatelessWidget {
  const _SavedAddressChoice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? _ClientDemandePageState._navy
                  : Colors.transparent,
              width: 1.6,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? _ClientDemandePageState._navy
                        : const Color(0xFFD5D8E4),
                    width: 2,
                  ),
                ),
                alignment: Alignment.center,
                child: selected
                    ? Container(
                        width: 12,
                        height: 12,
                        decoration: const BoxDecoration(
                          color: _ClientDemandePageState._navy,
                          shape: BoxShape.circle,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        color: _ClientDemandePageState._navy,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'addresses_saved'.tr(),
                      style: const TextStyle(
                        color: _ClientDemandePageState._muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WishRow extends StatelessWidget {
  const _WishRow({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: selected ? _ClientDemandePageState._navy : Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: selected
                      ? _ClientDemandePageState._navy
                      : const Color(0xFFD5D8E6),
                ),
              ),
              child: selected
                  ? const Icon(Icons.check, size: 16, color: Colors.white)
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: _ClientDemandePageState._navy,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFEDEFF5),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: const SizedBox(
          width: 40,
          height: 40,
          child: Icon(
            Icons.chevron_left,
            color: _ClientDemandePageState._navy,
            size: 28,
          ),
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)),
      );
    final paint = Paint()
      ..color = const Color(0xFFD7DBE8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = distance + 7;
        canvas.drawPath(
          metric.extractPath(
            distance,
            end > metric.length ? metric.length : end,
          ),
          paint,
        );
        distance += 12;
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
