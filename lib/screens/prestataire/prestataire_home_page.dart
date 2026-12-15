import 'dart:async';

import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/controllers/prestatairesController.dart';
import 'package:milleservices/models/prestataire.dart';
import 'package:milleservices/models/prestation.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/auth_resume_provider.dart';
import 'package:milleservices/providers/prestationsProvider.dart';
import 'package:milleservices/providers/settings_provider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/router/app_routes.dart';
import 'package:milleservices/screens/prestataire/prestataire_help_page.dart';
import 'package:milleservices/screens/prestataire/prestataire_complete_documents.dart';
import 'package:milleservices/screens/prestataire/prestataire_demandes_tab.dart';
import 'package:milleservices/screens/prestataire/prestataire_offres.dart';
import 'package:milleservices/screens/prestataire/prestataire_personal_infos_page.dart';
import 'package:milleservices/screens/prestataire/prestataire_service_detail_page.dart';
import 'package:milleservices/screens/prestataire/wallet.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:milleservices/services/app_locale.dart';
import 'package:milleservices/services/deactivate_account_flow.dart';
import 'package:milleservices/services/location_permission_gate.dart';
import 'package:milleservices/services/sizeConfig.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/app_network_image.dart';
import 'package:milleservices/widgets/app_permissions_panel.dart';
import 'package:milleservices/widgets/app_loading_view.dart';
import 'package:milleservices/widgets/prestataire_inbox_empty.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';

/// Accueil prestataire (maquette) : Accueil, Demandes, Missions, Gains, Profil.
class PrestataireHomePage extends StatefulWidget {
  const PrestataireHomePage({super.key});

  @override
  State<PrestataireHomePage> createState() => _PrestataireHomePageState();
}

class _PrestataireHomePageState extends State<PrestataireHomePage> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);
  static const _gold = Color(0xFFFFC83A);
  static const _green = Color(0xFF1DBF73);

  int _tab = 0;
  bool _missionsShowDone = false;
  bool _hideEarnings = true;
  bool _togglingDisponible = false;
  int? _unread;
  int _enAttente = 0;
  int _missions = 0;
  double? _note;
  int _nbAvis = 0;
  int? _tauxAcceptation;
  int _gainsSemaine = 0;
  List<int> _missionsParJour = List<int>.filled(7, 0);
  List<PrestataireServiceItem> _myServices = [];
  bool _hasPhoto = false;
  bool _hasDocs = false;
  Timer? _pollTimer;
  final _dio = Dio(BaseOptions(baseUrl: Utilities().baseUrl));
  final _prestatairesController = PrestatairesController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_bootstrap());
    });
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      unawaited(_refreshHomeData());
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final user = context.read<UserProvider>();
    await user.syncPrestataireAbonnementIfNeeded();
    if (!mounted) return;
    await _refreshHomeData();
    if (Utilities.useRealtimeLocation) {
      unawaited(_ensureGps());
    }
  }

  Future<void> _ensureGps() async {
    if (!mounted) return;
    final ll = await LocationPermissionGate.getCurrentLatLng(
      context: context,
      role: AppLocationRole.prestataire,
    );
    if (!mounted || ll == null) return;
    await context.read<UserProvider>().pushMyDeviceLocation(
      ll.latitude,
      ll.longitude,
    );
  }

  Future<void> _refreshHomeData() async {
    if (!mounted) return;
    final user = context.read<UserProvider>();
    await Future.wait([
      context.read<PrestationsProvider>().loadMyPrestations(user),
      _loadStats(user),
      _loadUnread(user),
      _loadCatalogueAndDossier(user),
    ]);
  }

  Future<void> _loadCatalogueAndDossier(UserProvider user) async {
    await user.syncPrestataireVerificationIfNeeded();
    if (!mounted) return;
    final photo = (user.avatarUrlForDisplay ?? '').trim().isNotEmpty;
    final refused =
        user.hasRefusedPrestataireDocument ||
        (user.user?.statutVerificationPrestataire ?? '')
                .toString()
                .toUpperCase() ==
            'REFUSE' ||
        (user.user?.statutVerification ?? '').toString().toUpperCase() ==
            'REFUSE';
    final docs = !refused && user.hasAllRequiredPrestataireDocuments;
    final services = <PrestataireServiceItem>[];
    final token = user.token;
    if (token != null && token.isNotEmpty) {
      final res = await _prestatairesController.getMyCatalogue(token);
      final raw = res.data;
      if (res.success == true && raw is List) {
        for (final item in raw.whereType<Map>()) {
          final service = PrestataireServiceItem.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (service.id.isEmpty) continue;
          services.add(service);
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _hasPhoto = photo;
      _hasDocs = docs;
      _myServices = services;
    });
  }

  double get _dossierProgress {
    var done = 0;
    if (_hasPhoto) done++;
    if (_hasDocs) done++;
    if (_myServices.isNotEmpty) done++;
    return done / 3;
  }

  Future<void> _openDossierStep() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const PrestataireCompleteDocuments()),
    );
    if (!mounted) return;
    await _loadCatalogueAndDossier(context.read<UserProvider>());
  }

  Future<void> _openMesServices() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const PrestataireOffres()));
    if (!mounted) return;
    await _loadCatalogueAndDossier(context.read<UserProvider>());
  }

  Future<void> _openServiceDetail(PrestataireServiceItem service) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PrestataireServiceDetailPage(
          serviceId: service.id,
          serviceLibelle: service.libelle,
        ),
      ),
    );
    if (!mounted) return;
    await _loadCatalogueAndDossier(context.read<UserProvider>());
  }

  Future<void> _loadStats(UserProvider user) async {
    var res = await _prestatairesController.getPrestationStats(user.token);
    if (res.status == 401) {
      await user.refreshToken();
      if (user.token != null) {
        res = await _prestatairesController.getPrestationStats(user.token);
      }
    }
    if (!mounted || res.success != true || res.data is! Map) return;
    final data = Map<String, dynamic>.from(res.data as Map);
    final jours = data['missionsParJour'];
    setState(() {
      _enAttente = _asInt(data['enAttente']);
      _missions = _asInt(data['missions'] ?? data['terminee']);
      _note = data['noteMoyenne'] == null
          ? null
          : (data['noteMoyenne'] as num).toDouble();
      _nbAvis = _asInt(data['nbAvis']);
      _tauxAcceptation = data['tauxAcceptation'] == null
          ? null
          : _asInt(data['tauxAcceptation']);
      _gainsSemaine = _asInt(data['gainsSemaineFcfa']);
      if (jours is List && jours.length == 7) {
        _missionsParJour = jours.map((e) => _asInt(e)).toList();
      }
      if (data['disponible'] is bool) {
        user.applyLocalPrestataireDisponible(data['disponible'] as bool);
      }
    });
  }

  Future<void> _loadUnread(UserProvider user) async {
    final token = user.token;
    if (token == null || token.isEmpty) return;
    try {
      final res = await _dio.get(
        '/notifications',
        options: Options(
          headers: {'Authorization': 'Bearer $token'},
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      if (!mounted || res.statusCode != 200) return;
      final raw = res.data;
      final list = raw is Map && raw['data'] is List
          ? raw['data'] as List
          : (raw is List ? raw : const []);
      var count = 0;
      for (final item in list) {
        if (item is Map && item['lu'] != true) count++;
      }
      setState(() => _unread = count);
    } catch (_) {}
  }

  int _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  String _firstName(String? nom) {
    final raw = (nom ?? '').trim();
    if (raw.isEmpty) return '';
    return raw.split(RegExp(r'\s+')).first;
  }

  String _initials(PrestationParticulier? p) {
    final a = (p?.prenom ?? '').trim();
    final b = (p?.nom ?? '').trim();
    final left = a.isNotEmpty ? a[0] : '';
    final right = b.isNotEmpty ? b[0] : (a.length > 1 ? a[1] : '');
    final value = '$left$right'.toUpperCase();
    return value.isEmpty ? '?' : value;
  }

  String _clientShort(PrestationParticulier? p) {
    final prenom = (p?.prenom ?? '').trim();
    final nom = (p?.nom ?? '').trim();
    if (prenom.isEmpty && nom.isEmpty) return 'presta_client_unknown'.tr();
    if (nom.isEmpty) return prenom;
    if (prenom.isEmpty) return nom;
    return '$prenom ${nom[0]}.';
  }

  String _missionTitle(Prestation p) {
    if (p.prestations.isNotEmpty) {
      return p.prestations.first.libelle;
    }
    final service = p.service?.libelle?.trim();
    if (service != null && service.isNotEmpty) return service;
    final type = p.typeDeTache?.trim();
    if (type != null && type.isNotEmpty) return type;
    return 'presta_mission_fallback'.tr();
  }

  String _statusLabel(Prestation p) {
    if (p.isEnCours) return 'presta_status_en_route'.tr();
    if (p.isAcceptee) return 'presta_status_accepted'.tr();
    if (p.isEnAttente) return 'presta_status_pending'.tr();
    if (p.isTerminee || p.isPayee) return 'presta_status_done'.tr();
    return p.statutLibelle;
  }

  static const _pastelAvatars = <Color>[
    Color(0xFFF8C4D4),
    Color(0xFFF6E4A8),
    Color(0xFFB7D7F5),
    Color(0xFFC9E8D8),
    Color(0xFFE0C8F0),
  ];

  Color _avatarPastel(int index) =>
      _pastelAvatars[index.abs() % _pastelAvatars.length];

  String _fmtAmount(double value) =>
      AppCurrency.formatFromXof(value, withSymbol: false);

  PrestataireServiceItem? _serviceForPrestation(Prestation p) {
    final id = p.service?.id;
    if (id == null || id.isEmpty) return null;
    for (final s in _myServices) {
      if (s.id == id) return s;
    }
    return null;
  }

  double? _missionTotal(Prestation p) {
    final base = _serviceForPrestation(p)?.prixDeplacement;
    final lines = p.montantPrestations;
    double? linesSum = lines;
    if (linesSum == null && p.prestations.isNotEmpty) {
      var sum = 0.0;
      var any = false;
      for (final ligne in p.prestations) {
        final prix = ligne.prix;
        if (prix != null && prix > 0) {
          sum += prix;
          any = true;
        }
      }
      linesSum = any ? sum : null;
    }
    if (base != null && base > 0 && linesSum != null) return base + linesSum;
    if (linesSum != null) return linesSum;
    if (base != null && base > 0) return base;
    return p.budget;
  }

  String _missionComment(Prestation p) {
    final note = (p.noteParticulier ?? '').trim();
    if (note.isNotEmpty) return note;
    return (p.description ?? '').trim();
  }

  List<String> _missionPhotos(Prestation p) {
    final raw = (p.imageUrl ?? '').trim();
    if (raw.isEmpty) return const [];
    return raw
        .split(RegExp(r'[\s,|;]+'))
        .map((e) => e.trim())
        .where((e) => e.startsWith('http'))
        .toList();
  }

  String _missionWhen(Prestation p) {
    final dt = (p.acceptedAt ?? p.startedAt ?? p.createdAt)?.toLocal();
    if (dt == null) return '';
    final now = DateTime.now();
    final sameDay =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;
    final time = DateFormat.Hm().format(dt);
    if (sameDay) {
      return 'presta_mission_today'.tr(namedArgs: {'time': time});
    }
    return '${DateFormat.MMMd(context.locale.toString()).format(dt)} $time';
  }

  String _missionPlace(Prestation p) {
    final address = (p.adresse ?? '').trim();
    if (address.isNotEmpty) {
      return address.split(',').first.trim();
    }
    return (p.ville ?? '').trim();
  }

  String _missionRequestedLabel(Prestation p) {
    final dt = p.createdAt?.toLocal();
    if (dt == null) return '';
    final time = DateFormat.Hm().format(dt);
    final place = _missionPlace(p);
    if (place.isNotEmpty) {
      return 'presta_mission_meta'.tr(
        namedArgs: {'time': time, 'place': place},
      );
    }
    return 'presta_mission_time'.tr(namedArgs: {'time': time});
  }

  static int _byCreatedAtDesc(Prestation a, Prestation b) {
    final left = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final right = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    return right.compareTo(left);
  }

  Future<void> _toggleDisponible(bool value) async {
    if (_togglingDisponible) {
      Utilities().showMesage(context, 'infos', 'Veuillez patienter.');
      return;
    }
    setState(() => _togglingDisponible = true);
    final res = await context.read<UserProvider>().setPrestataireDisponible(
      value,
    );
    if (!mounted) return;
    setState(() => _togglingDisponible = false);
    if (res.success != true) {
      Utilities().showMesage(
        context,
        'error',
        Utilities().userMessage(
          res.message,
          'presta_disponibilite_failed'.tr(),
        ),
      );
    } else {
      Utilities().showMesage(
        context,
        'success',
        value ? 'Vous êtes disponible.' : 'Vous êtes indisponible.',
      );
    }
  }

  void _openPrestation(Prestation p) {
    if (p.isEnAttente) {
      AppNavigation.pushPrestataireConfirmPrestation(context, p);
      return;
    }
    context.push(AppRoutes.prestatairePrestation(p.id), extra: p);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<SettingsProvider>().currencyCode;
    final user = context.watch<UserProvider>();
    final prestations = context.watch<PrestationsProvider>();
    final active = prestations.activePrestation;
    final pending = prestations.myPrestations
        .where((p) => p.isEnAttente)
        .toList()
      ..sort(_byCreatedAtDesc);
    final missions = prestations.myPrestations
        .where((p) => p.isAcceptee || p.isEnCours || p.isTerminee || p.isPayee)
        .toList()
      ..sort(_byCreatedAtDesc);

    return Scaffold(
      backgroundColor: _bg,
      extendBody: true,
      body: IndexedStack(
        index: _tab,
        children: [
          _buildAccueil(user, active, pending),
          PrestataireDemandesTab(
            items: pending,
            online: user.isPrestataireDisponible,
            myServices: _myServices,
            onChanged: () => unawaited(_refreshHomeData()),
          ),
          _buildMissionsTab(items: missions),
          const Wallet(),
          _buildProfil(user),
        ],
      ),
      bottomNavigationBar: _BottomNav(
        index: _tab,
        demandesBadge: _enAttente > 0 ? _enAttente : pending.length,
        onChanged: (i) => setState(() => _tab = i),
      ),
    );
  }

  Widget _buildAccueil(
    UserProvider user,
    Prestation? active,
    List<Prestation> pending,
  ) {
    final disponible = user.isPrestataireDisponible;
    final name = _firstName(user.user?.nom);
    final avatar = user.avatarUrlForDisplay;
    final pendingCount = _enAttente > 0 ? _enAttente : pending.length;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 110 + bottom),
        children: [
          Row(
            children: [
              Image.asset(Utilities().brandLogo, height: 40),
              const Spacer(),
              _NotifButton(
                count: _unread ?? 0,
                onTap: () => AppNavigation.pushNotifications(context),
              ),
              const SizedBox(width: 10),
              _Avatar(
                url: avatar,
                size: 42,
                onTap: () => setState(() => _tab = 4),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            name.isEmpty
                ? 'presta_home_hello_generic'.tr()
                : 'presta_home_hello'.tr(namedArgs: {'name': name}),
            style: const TextStyle(
              color: _navy,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 16),
          _DisponibiliteCard(
            disponible: disponible,
            loading: _togglingDisponible,
            onChanged: _toggleDisponible,
          ),
          const SizedBox(height: 14),
          _GainsCard(
            hidden: _hideEarnings,
            amount: _gainsSemaine,
            bars: _missionsParJour,
            missions: _missions,
            note: _note,
            nbAvis: _nbAvis,
            taux: _tauxAcceptation,
            onToggleHide: () => setState(() => _hideEarnings = !_hideEarnings),
          ),
          if (active != null) ...[
            const SizedBox(height: 14),
            _AccueilMissionCard(
              status: _statusLabel(active),
              initials: _initials(active.particulier),
              avatarColor: _avatarPastel(0),
              title: _missionTitle(active),
              clientName: _clientShort(active.particulier),
              meta: _missionRequestedLabel(active),
              onTap: () => _openPrestation(active),
            ),
          ],
          if (pendingCount > 0) ...[
            const SizedBox(height: 14),
            _DemandesBanner(
              count: pendingCount,
              avatars: pending
                  .take(3)
                  .map((p) => _initials(p.particulier))
                  .toList(),
              onTap: () => setState(() => _tab = 1),
            ),
          ],
          if (_dossierProgress < 1) ...[
            const SizedBox(height: 14),
            _DossierProgressCard(
              progress: _dossierProgress,
              onTap: _openDossierStep,
            ),
          ],
          const SizedBox(height: 22),
          _MesServicesSection(
            services: _myServices,
            onManage: _openMesServices,
            onServiceTap: _openServiceDetail,
          ),
        ],
      ),
    );
  }

  Widget _buildMissionsTab({
    required List<Prestation> items,
  }) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final loading =
        context.watch<PrestationsProvider>().isLoading && items.isEmpty;
    final enCours = items.where((p) => p.isAcceptee || p.isEnCours).toList();
    final terminees = items.where((p) => p.isTerminee || p.isPayee).toList();
    final visible = _missionsShowDone ? terminees : enCours;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Text(
              'presta_tab_missions'.tr(),
              style: const TextStyle(
                color: _navy,
                fontSize: 28,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFE8EAF2),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _MissionsSegment(
                      label: 'presta_missions_ongoing'.tr(
                        namedArgs: {'count': '${enCours.length}'},
                      ),
                      selected: !_missionsShowDone,
                      onTap: () => setState(() => _missionsShowDone = false),
                    ),
                  ),
                  Expanded(
                    child: _MissionsSegment(
                      label: 'presta_missions_done_tab'.tr(
                        namedArgs: {'count': '${terminees.length}'},
                      ),
                      selected: _missionsShowDone,
                      onTap: () => setState(() => _missionsShowDone = true),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: loading
                ? const AppLoadingView(messageKey: 'common_loading_requests')
                : visible.isEmpty
                ? ListView(
                    padding: EdgeInsets.only(bottom: 110 + bottom),
                    children: [
                      PrestataireInboxEmpty(
                        title: _missionsShowDone
                            ? 'presta_missions_none_done'.tr()
                            : 'presta_missions_none'.tr(),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, 110 + bottom),
                    itemCount: visible.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (_, i) {
                      final p = visible[i];
                      final client =
                          p.particulier?.displayName.trim().isNotEmpty == true
                          ? p.particulier!.displayName.trim()
                          : _clientShort(p.particulier);
                      return _MissionCard(
                        status: _statusLabel(p),
                        initials: _initials(p.particulier),
                        avatarColor: _avatarPastel(i),
                        title: _missionTitle(p),
                        clientName: client,
                        whenLabel: _missionWhen(p),
                        lignes: p.prestations,
                        total: _missionTotal(p),
                        comment: _missionComment(p),
                        photos: _missionPhotos(p),
                        fmtAmount: _fmtAmount,
                        onTap: () => _openPrestation(p),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _openPersonalInfos() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const PrestatairePersonalInfosPage()),
    );
    if (!mounted) return;
    await _loadCatalogueAndDossier(context.read<UserProvider>());
  }

  void _openLanguageSheet() {
    final settings = context.read<SettingsProvider>();
    final current =
        settings.selectedLocale?.languageCode ?? context.locale.languageCode;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
      ),
      builder: (sheetContext) {
        final bottom = MediaQuery.viewPaddingOf(sheetContext).bottom;
        final maxH = MediaQuery.sizeOf(sheetContext).height * 0.78;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 10, 20, 12 + bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0E3EE),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'account_language'.tr(),
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: appLanguages.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (_, i) {
                        final language = appLanguages[i];
                        return _LanguageChoice(
                          label: language.label,
                          selected: language.code == current,
                          onTap: () async {
                            Navigator.of(sheetContext).pop();
                            await applyAppLanguage(
                              context,
                              settings,
                              language.code,
                            );
                          },
                        );
                      },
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

  void _openCurrencySheet() {
    final settings = context.read<SettingsProvider>();
    final current = settings.currencyCode;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
      ),
      builder: (sheetContext) {
        final bottom = MediaQuery.viewPaddingOf(sheetContext).bottom;
        final maxH = MediaQuery.sizeOf(sheetContext).height * 0.78;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 10, 20, 12 + bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0E3EE),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'account_currency'.tr(),
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: AppCurrency.selectable.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (_, i) {
                        final option = AppCurrency.selectable[i];
                        return _LanguageChoice(
                          label: option.label,
                          selected: option.code == current,
                          onTap: () async {
                            Navigator.of(sheetContext).pop();
                            await settings.setCurrencyCode(option.code);
                          },
                        );
                      },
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

  void _openPermissionsPage() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const _PrestatairePermissionsPage()),
    );
  }

  void _openHelpPage() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const PrestataireHelpPage()),
    );
  }

  Future<void> _logoutPrestataire() async {
    context.read<AuthResumeProvider>().clear();
    await AppNavigation.signOut(context);
    if (!mounted) return;
    AppNavigation.goAccueil(context);
  }

  String? _unreadLabel(int? count) {
    if (count == null || count <= 0) return null;
    if (count == 1) return 'account_unread_one'.tr();
    return 'account_unread'.tr(namedArgs: {'count': '$count'});
  }

  String _experienceLabel(UserProvider user) {
    final declared = user.user?.anneesExperience;
    if (declared != null) {
      if (declared <= 0) return 'presta_profil_exp_lt1'.tr();
      return 'presta_profil_exp_years'.tr(namedArgs: {'count': '$declared'});
    }
    final createdAt = user.user?.createdAt;
    final parsed = createdAt is DateTime
        ? createdAt
        : DateTime.tryParse(createdAt?.toString() ?? '');
    if (parsed == null) return '—';
    final years = DateTime.now().difference(parsed.toLocal()).inDays ~/ 365;
    if (years <= 0) return 'presta_profil_exp_lt1'.tr();
    return 'presta_profil_exp_years'.tr(namedArgs: {'count': '$years'});
  }

  String _profilSubtitle(UserProvider user) {
    final metier = (user.user?.bio ?? '').toString().trim();
    final quartier = (user.user?.adresse ?? '').toString().trim();
    if (metier.isNotEmpty && quartier.isNotEmpty) return '$metier · $quartier';
    if (metier.isNotEmpty) return metier;
    if (quartier.isNotEmpty) return quartier;
    final phone = (user.user?.telephone ?? '').toString().trim();
    return phone;
  }

  bool _isVerified(UserProvider user) {
    final a = (user.user?.statutVerificationPrestataire ?? '')
        .toString()
        .toUpperCase();
    final b = (user.user?.statutVerification ?? '').toString().toUpperCase();
    return a == 'VALIDE' || b == 'VALIDE';
  }

  Widget _buildProfil(UserProvider user) {
    SizeConfig().init(context);
    final padding = MediaQuery.paddingOf(context);
    final bottom = padding.bottom;
    final settings = context.watch<SettingsProvider>();
    final languageCode =
        settings.selectedLocale?.languageCode ?? context.locale.languageCode;
    final name = (user.user?.nom ?? '').toString().trim();
    final subtitle = _profilSubtitle(user);
    final noteText = _note == null
        ? '—'
        : '${_note!.toStringAsFixed(_note! % 1 == 0 ? 0 : 1).replaceAll('.', ',')} ★';
    final docsPct = (_dossierProgress * 100).round();
    final servicesCount = _myServices.length;

    return ListView(
      padding: EdgeInsets.only(bottom: 110 + bottom),
      children: [
        _ProfilHeader(
          topInset: padding.top,
          name: name.isEmpty ? '—' : name,
          subtitle: subtitle,
          avatarUrl: user.avatarUrlForDisplay,
          verified: _isVerified(user),
          missions: '$_missions',
          note: noteText,
          avis: 'presta_profil_reviews'.tr(namedArgs: {'count': '$_nbAvis'}),
          experience: _experienceLabel(user),
          onEdit: _openPersonalInfos,
        ),
        const SizedBox(height: 18),
        _profilSectionLabel('presta_profil_activity'.tr()),
        _ProfilMenuGroup(
          rows: [
            _ProfilMenuRow(
              icon: Icons.bolt_rounded,
              iconBg: const Color(0xFFFFF4D6),
              iconColor: const Color(0xFFE0A100),
              title: 'presta_profil_services'.tr(),
              value: 'presta_profil_services_count'.tr(
                namedArgs: {'count': '$servicesCount'},
              ),
              onTap: _openMesServices,
            ),
            _ProfilMenuRow(
              icon: Icons.description_outlined,
              iconBg: const Color(0xFFE7F0FF),
              iconColor: const Color(0xFF3D5AFE),
              title: 'presta_docs_title'.tr(),
              value: '$docsPct %',
              onTap: _openDossierStep,
            ),
            _ProfilMenuRow(
              icon: Icons.history_rounded,
              iconBg: const Color(0xFFE7F6EE),
              iconColor: const Color(0xFF1B8A5A),
              title: 'presta_profil_history'.tr(),
              onTap: () => setState(() => _tab = 2),
            ),
            _ProfilMenuRow(
              icon: Icons.account_balance_wallet_outlined,
              iconBg: const Color(0xFFE6F7FB),
              iconColor: const Color(0xFF1493A8),
              title: 'presta_profil_wallet'.tr(),
              onTap: () => setState(() => _tab = 3),
            ),
          ],
        ),
        _profilSectionLabel('presta_profil_account'.tr()),
        _ProfilMenuGroup(
          rows: [
            _ProfilMenuRow(
              icon: Icons.person_outline,
              iconBg: const Color(0xFFF3EEFF),
              iconColor: const Color(0xFF7B61FF),
              title: 'account_personal'.tr(),
              onTap: _openPersonalInfos,
            ),
            _ProfilMenuRow(
              icon: Icons.language,
              iconBg: const Color(0xFFE7F0FF),
              iconColor: const Color(0xFF3D5AFE),
              title: 'account_language'.tr(),
              value: appLanguageLabel(languageCode),
              onTap: _openLanguageSheet,
            ),
            _ProfilMenuRow(
              icon: Icons.payments_outlined,
              iconBg: const Color(0xFFE6F7FB),
              iconColor: const Color(0xFF1493A8),
              title: 'account_currency'.tr(),
              value: AppCurrency.label(settings.currencyCode),
              onTap: _openCurrencySheet,
            ),
            _ProfilMenuRow(
              icon: Icons.notifications_none,
              iconBg: const Color(0xFFFDECEC),
              iconColor: const Color(0xFFE53935),
              title: 'notif_title'.tr(),
              value: _unreadLabel(_unread),
              onTap: () => AppNavigation.pushNotifications(context),
            ),
            _ProfilMenuRow(
              icon: Icons.settings_outlined,
              iconBg: const Color(0xFFF3EEFF),
              iconColor: const Color(0xFF7B61FF),
              title: 'account_permissions'.tr(),
              onTap: _openPermissionsPage,
            ),
            _ProfilMenuRow(
              icon: Icons.help_outline,
              iconBg: const Color(0xFFE7F6EE),
              iconColor: const Color(0xFF1B8A5A),
              title: 'account_help'.tr(),
              onTap: _openHelpPage,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              onTap: _logoutPrestataire,
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'account_logout'.tr(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFE53935),
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
        ),
        const DeleteAccountButton(),
      ],
    );
  }

  Widget _profilSectionLabel(String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 8),
      child: Text(
        label,
        style: const TextStyle(
          color: _muted,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _DisponibiliteCard extends StatelessWidget {
  const _DisponibiliteCard({
    required this.disponible,
    required this.loading,
    required this.onChanged,
  });

  final bool disponible;
  final bool loading;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: disponible
                  ? _PrestataireHomePageState._green
                  : _PrestataireHomePageState._muted,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  disponible
                      ? 'presta_available_title'.tr()
                      : 'presta_unavailable_title'.tr(),
                  style: const TextStyle(
                    color: _PrestataireHomePageState._navy,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  disponible
                      ? 'presta_available_body'.tr()
                      : 'presta_unavailable_body'.tr(),
                  style: const TextStyle(
                    color: _PrestataireHomePageState._muted,
                    fontSize: 13,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          if (loading)
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Switch.adaptive(
              value: disponible,
              activeTrackColor: _PrestataireHomePageState._green,
              onChanged: onChanged,
            ),
        ],
      ),
    );
  }
}

class _GainsCard extends StatelessWidget {
  const _GainsCard({
    required this.hidden,
    required this.amount,
    required this.bars,
    required this.missions,
    required this.note,
    required this.nbAvis,
    required this.taux,
    required this.onToggleHide,
  });

  final bool hidden;
  final int amount;
  final List<int> bars;
  final int missions;
  final double? note;
  final int nbAvis;
  final int? taux;
  final VoidCallback onToggleHide;

  static const _cardTop = Color(0xFF0B1870);
  static const _cardBottom = Color(0xFF020B51);
  static const _barIdle = Color(0x66A8B0E0);
  static const _divider = Color(0x33FFFFFF);

  @override
  Widget build(BuildContext context) {
    final maxBar = bars.fold<int>(0, (m, v) => v > m ? v : m);
    final peakIndex = maxBar <= 0
        ? -1
        : bars.lastIndexWhere((v) => v == maxBar);
    const labels = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
    final noteText = note == null
        ? '—'
        : '${note!.toStringAsFixed(note! % 1 == 0 ? 0 : 1).replaceAll('.', ',')} ★';

    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [_cardTop, _cardBottom],
                ),
              ),
            ),
          ),
          Positioned(
            right: -42,
            top: -48,
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.07),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        'presta_week_earnings'.tr(),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontWeight: FontWeight.w500,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    Material(
                      color: Colors.white.withValues(alpha: 0.14),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onToggleHide,
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: Icon(
                            hidden
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  hidden
                      ? '•••••• ${AppCurrency.symbol(AppCurrency.currentOrDefault())}'
                      : AppCurrency.formatFromXof(amount),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 96,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: List.generate(7, (i) {
                      final value = i < bars.length ? bars[i] : 0;
                      final ratio = maxBar <= 0
                          ? 0.22
                          : (0.22 + 0.78 * (value / maxBar));
                      final highlight = i == peakIndex;
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Container(
                                width: double.infinity,
                                height: 68 * ratio,
                                decoration: BoxDecoration(
                                  color: highlight
                                      ? _PrestataireHomePageState._gold
                                      : _barIdle,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                labels[i],
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
                ),
                const SizedBox(height: 14),
                const Divider(height: 1, thickness: 1, color: _divider),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _Stat(
                      value: '$missions',
                      label: 'presta_stat_missions'.tr(),
                    ),
                    Container(width: 1, height: 36, color: _divider),
                    _Stat(
                      value: noteText,
                      label: 'presta_stat_note'.tr(),
                    ),
                    Container(width: 1, height: 36, color: _divider),
                    _Stat(
                      value: taux == null ? '—' : '$taux %',
                      label: 'presta_stat_acceptation'.tr(),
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

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 20,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.68),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _MissionsSegment extends StatelessWidget {
  const _MissionsSegment({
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
      color: selected ? Colors.white : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      elevation: selected ? 1.5 : 0,
      shadowColor: const Color(0x33020B51),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _PrestataireHomePageState._navy,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ),
      ),
    );
  }
}

class _AccueilMissionCard extends StatelessWidget {
  const _AccueilMissionCard({
    required this.status,
    required this.initials,
    required this.avatarColor,
    required this.title,
    required this.clientName,
    required this.meta,
    required this.onTap,
  });

  final String status;
  final String initials;
  final Color avatarColor;
  final String title;
  final String clientName;
  final String meta;
  final VoidCallback onTap;

  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);
  static const _badgeBg = Color(0xFFFFF1C2);
  static const _dot = Color(0xFFFFB020);

  @override
  Widget build(BuildContext context) {
    final heading = [
      if (title.isNotEmpty) title,
      if (clientName.isNotEmpty) clientName,
    ].join(' • ');

    return Material(
      color: Colors.white,
      elevation: 2,
      shadowColor: const Color(0x14020B51),
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xFFE8EAF2)),
          ),
          child: Row(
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
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _badgeBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: _dot,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            status,
                            style: const TextStyle(
                              color: _navy,
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (heading.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        heading,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _navy,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          height: 1.2,
                        ),
                      ),
                    ],
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _muted,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(
                  color: _navy,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.chevron_right_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MissionCard extends StatelessWidget {
  const _MissionCard({
    required this.status,
    required this.initials,
    required this.avatarColor,
    required this.title,
    required this.clientName,
    required this.whenLabel,
    required this.lignes,
    required this.total,
    required this.comment,
    required this.photos,
    required this.fmtAmount,
    required this.onTap,
  });

  final String status;
  final String initials;
  final Color avatarColor;
  final String title;
  final String clientName;
  final String whenLabel;
  final List<DemandePrestationLigne> lignes;
  final double? total;
  final String comment;
  final List<String> photos;
  final String Function(double) fmtAmount;
  final VoidCallback onTap;

  static const _navy = Color(0xFF020B51);
  static const _card = Color(0xFF0A1466);
  static const _soft = Color(0xFFC9CEE8);
  static const _green = Color(0xFF1DBF73);

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (clientName.isNotEmpty) clientName,
      if (whenLabel.isNotEmpty) whenLabel,
    ].join(' · ');
    final showDetails =
        lignes.isNotEmpty || total != null || comment.isNotEmpty || photos.isNotEmpty;

    return Material(
      color: _card,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 14, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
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
                        fontSize: 14,
                      ),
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
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        if (meta.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _soft,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: _PrestataireHomePageState._gold,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      status,
                      style: const TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              if (showDetails) ...[
                if (lignes.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  ...lignes.take(4).map((ligne) {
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
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                ligne.libelle,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            if (prix != null && prix > 0)
                              Text(
                                '${fmtAmount(prix)} ${AppCurrency.symbol(AppCurrency.currentOrDefault())}',
                                style: const TextStyle(
                                  color: _soft,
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
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        'presta_demandes_you_receive'.tr(),
                        style: const TextStyle(
                          color: _soft,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${fmtAmount(total!)} ${AppCurrency.symbol(AppCurrency.currentOrDefault())}',
                        style: const TextStyle(
                          color: _green,
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                    ],
                  ),
                ],
                if (comment.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'presta_demandes_comment'.tr(),
                    style: const TextStyle(
                      color: _soft,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '« $comment »',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
                if (photos.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'presta_demandes_photos'.tr(),
                    style: const TextStyle(
                      color: _soft,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 72,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: photos.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, i) {
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            width: 72,
                            height: 72,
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
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DemandesBanner extends StatelessWidget {
  const _DemandesBanner({
    required this.count,
    required this.avatars,
    required this.onTap,
  });

  final int count;
  final List<String> avatars;
  final VoidCallback onTap;

  static const _pastelAvatars = <Color>[
    Color(0xFFF8C4D4), // rose
    Color(0xFFF6E4A8), // jaune pâle
    Color(0xFFB7D7F5), // bleu clair
  ];

  @override
  Widget build(BuildContext context) {
    final shown = avatars.take(3).toList();
    return Material(
      color: _PrestataireHomePageState._gold,
      borderRadius: BorderRadius.circular(26),
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 14, 20),
          child: Row(
            children: [
              SizedBox(
                width: 84,
                height: 44,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (var i = 0; i < shown.length; i++)
                      Positioned(
                        left: i * 22.0,
                        child: Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _pastelAvatars[i % _pastelAvatars.length],
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _PrestataireHomePageState._gold,
                              width: 2,
                            ),
                          ),
                          child: Text(
                            shown[i],
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: _PrestataireHomePageState._navy,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'presta_new_requests'.tr(namedArgs: {'count': '$count'}),
                      style: const TextStyle(
                        color: _PrestataireHomePageState._navy,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'presta_new_requests_hint'.tr(),
                      style: const TextStyle(
                        color: Color(0xFF5C4A1F),
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 42,
                height: 42,
                decoration: const BoxDecoration(
                  color: _PrestataireHomePageState._navy,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.arrow_forward,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DossierProgressCard extends StatelessWidget {
  const _DossierProgressCard({required this.progress, required this.onTap});

  final double progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pct = (progress.clamp(0.0, 1.0) * 100).round();
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xFFE4E7F0)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 52,
                height: 52,
                child: CustomPaint(
                  painter: _RingProgressPainter(
                    progress: progress,
                    trackColor: const Color(0xFFE8EAF2),
                    progressColor: _PrestataireHomePageState._gold,
                  ),
                  child: Center(
                    child: Text(
                      '$pct%',
                      style: const TextStyle(
                        color: _PrestataireHomePageState._navy,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'presta_home_dossier_title'.tr(),
                      style: const TextStyle(
                        color: _PrestataireHomePageState._navy,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'presta_home_dossier_body'.tr(),
                      style: const TextStyle(
                        color: _PrestataireHomePageState._muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: _PrestataireHomePageState._navy,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingProgressPainter extends CustomPainter {
  _RingProgressPainter({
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
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final active = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, track);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -1.57079632679,
      6.28318530718 * progress.clamp(0.0, 1.0),
      false,
      active,
    );
  }

  @override
  bool shouldRepaint(covariant _RingProgressPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.progressColor != progressColor;
  }
}

class _MesServicesSection extends StatelessWidget {
  const _MesServicesSection({
    required this.services,
    required this.onManage,
    required this.onServiceTap,
  });

  final List<PrestataireServiceItem> services;
  final VoidCallback onManage;
  final ValueChanged<PrestataireServiceItem> onServiceTap;

  String _fmtAmount(double value) => AppCurrency.formatFromXof(value);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'presta_services_title'.tr(),
                style: const TextStyle(
                  color: _PrestataireHomePageState._navy,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                onTap: onManage,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: const Color(0xFFD7DBE8)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'presta_home_services_manage'.tr(),
                        style: const TextStyle(
                          color: _PrestataireHomePageState._navy,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: _PrestataireHomePageState._navy,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 148,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: services.length + 1,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              if (index == services.length) {
                return _AddServiceCard(onTap: onManage);
              }
              final service = services[index];
              final count = service.prestations.length;
              final base = service.prixDeplacement;
              final meta = base != null && base > 0
                  ? 'presta_home_service_meta'.tr(
                      namedArgs: {'price': _fmtAmount(base), 'count': '$count'},
                    )
                  : 'presta_home_service_meta_no_base'.tr(
                      namedArgs: {'count': '$count'},
                    );
              return _HomeServiceCard(
                libelle: service.libelle,
                meta: meta,
                icone: service.icone,
                onTap: () => onServiceTap(service),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _HomeServiceCard extends StatelessWidget {
  const _HomeServiceCard({
    required this.libelle,
    required this.meta,
    required this.onTap,
    this.icone,
  });

  final String libelle;
  final String meta;
  final String? icone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          width: 156,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFFF0F2F7),
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.all(8),
                child: _ServiceThumb(url: icone),
              ),
              const Spacer(),
              Text(
                libelle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _PrestataireHomePageState._navy,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                meta,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _PrestataireHomePageState._muted,
                  fontSize: 12,
                  height: 1.25,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddServiceCard extends StatelessWidget {
  const _AddServiceCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: CustomPaint(
          painter: _DashedRoundedRectPainter(
            color: const Color(0xFFC9CEDD),
            radius: 20,
          ),
          child: SizedBox(
            width: 148,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.add_rounded,
                  color: _PrestataireHomePageState._navy,
                  size: 28,
                ),
                const SizedBox(height: 8),
                Text(
                  'presta_services_add'.tr(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _PrestataireHomePageState._navy,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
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

class _DashedRoundedRectPainter extends CustomPainter {
  _DashedRoundedRectPainter({required this.color, required this.radius});

  final Color color;
  final double radius;
  static const double strokeWidth = 1.4;
  static const double dashWidth = 5;
  static const double dashSpace = 4;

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
        final next = (distance + dashWidth).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRoundedRectPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.radius != radius;
  }
}

class _ServiceThumb extends StatelessWidget {
  const _ServiceThumb({this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final raw = url?.trim() ?? '';
    final uri = Uri.tryParse(raw);
    final remote =
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
    if (!remote) {
      return const Icon(
        Icons.handyman_outlined,
        color: _PrestataireHomePageState._navy,
        size: 24,
      );
    }
    return AppNetworkImage(url: raw, fit: BoxFit.contain);
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({
    required this.index,
    required this.demandesBadge,
    required this.onChanged,
  });

  final int index;
  final int demandesBadge;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 10 + bottom),
      child: Material(
        color: Colors.white,
        elevation: 10,
        shadowColor: const Color(0x33020B51),
        borderRadius: BorderRadius.circular(28),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 10, 6, 10),
          child: Row(
            children: [
              _NavItem(
                icon: Icons.home_rounded,
                label: 'presta_tab_accueil'.tr(),
                selected: index == 0,
                onTap: () => onChanged(0),
              ),
              _NavItem(
                icon: Icons.notifications_none_rounded,
                label: 'presta_tab_demandes'.tr(),
                selected: index == 1,
                badge: demandesBadge,
                onTap: () => onChanged(1),
              ),
              _NavItem(
                icon: Icons.description_outlined,
                label: 'presta_tab_missions'.tr(),
                selected: index == 2,
                onTap: () => onChanged(2),
              ),
              _NavItem(
                icon: Icons.account_balance_wallet_outlined,
                label: 'presta_tab_gains'.tr(),
                selected: index == 3,
                onTap: () => onChanged(3),
              ),
              _NavItem(
                icon: Icons.person_outline,
                label: 'presta_tab_profil'.tr(),
                selected: index == 4,
                onTap: () => onChanged(4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? _PrestataireHomePageState._navy
        : _PrestataireHomePageState._muted;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 4,
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: selected ? 18 : 0,
                    height: 3,
                    decoration: BoxDecoration(
                      color: _PrestataireHomePageState._gold,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, color: color, size: 24),
                  if (badge > 0)
                    Positioned(
                      right: -8,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.red,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          badge > 9 ? '9+' : '$badge',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NotifButton extends StatelessWidget {
  const _NotifButton({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Icon(
                Icons.notifications_none_rounded,
                color: _PrestataireHomePageState._navy,
              ),
              if (count > 0)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.red,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      count > 9 ? '9+' : '$count',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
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

class _Avatar extends StatelessWidget {
  const _Avatar({required this.url, required this.size, this.onTap});

  final String? url;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final has = url != null && url!.trim().isNotEmpty;
    final child = ClipOval(
      child: has
          ? AppNetworkImage(
              url: url!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _fallback(),
            )
          : _fallback(),
    );
    if (onTap == null) return SizedBox(width: size, height: size, child: child);
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(width: size, height: size, child: child),
    );
  }

  Widget _fallback() {
    return Container(
      width: size,
      height: size,
      color: const Color(0xFFE7E9F2),
      child: Icon(
        Icons.person,
        color: _PrestataireHomePageState._muted,
        size: size * 0.5,
      ),
    );
  }
}

class _ProfilHeader extends StatelessWidget {
  const _ProfilHeader({
    required this.topInset,
    required this.name,
    required this.subtitle,
    required this.avatarUrl,
    required this.verified,
    required this.missions,
    required this.note,
    required this.avis,
    required this.experience,
    required this.onEdit,
  });

  final double topInset;
  final String name;
  final String subtitle;
  final String? avatarUrl;
  final bool verified;
  final String missions;
  final String note;
  final String avis;
  final String experience;
  final VoidCallback onEdit;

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
            padding: EdgeInsets.fromLTRB(22, topInset + 12, 22, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'presta_profil_title'.tr(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: _PrestataireHomePageState._gold, width: 2.5),
                      ),
                      child: _Avatar(url: avatarUrl, size: 58),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (subtitle.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _label,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                          if (verified) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.verified_rounded,
                                    color: Colors.white,
                                    size: 14,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    'details_verified_short'.tr(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Material(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        onTap: onEdit,
                        borderRadius: BorderRadius.circular(20),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Text(
                            'account_edit'.tr(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                  child: Row(
                    children: [
                      _ProfilStat(missions, 'presta_profil_missions'.tr()),
                      _profilStatDivider(),
                      _ProfilStat(note, avis),
                      _profilStatDivider(),
                      _ProfilStat(experience, 'presta_profil_experience'.tr()),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _profilStatDivider() {
    return Container(
      width: 1,
      height: 36,
      color: Colors.white.withValues(alpha: 0.18),
    );
  }
}

class _ProfilStat extends StatelessWidget {
  const _ProfilStat(this.value, this.label);

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFFCAD0ED),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfilMenuGroup extends StatelessWidget {
  const _ProfilMenuGroup({required this.rows});

  final List<_ProfilMenuRow> rows;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0)
                const Divider(height: 1, indent: 68, color: Color(0xFFF0F1F6)),
              rows[i],
            ],
          ],
        ),
      ),
    );
  }
}

class _ProfilMenuRow extends StatelessWidget {
  const _ProfilMenuRow({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    this.value,
    this.onTap,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _PrestataireHomePageState._navy,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (value != null && value!.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(
                value!,
                style: const TextStyle(
                  color: _PrestataireHomePageState._muted,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (onTap != null) ...[
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right,
                color: Color(0xFFC5C8D4),
                size: 22,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LanguageChoice extends StatelessWidget {
  const _LanguageChoice({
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
      color: selected ? const Color(0xFFF0F2FF) : Colors.white,
      elevation: selected ? 0 : 1.5,
      shadowColor: const Color(0x1A020B51),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? _PrestataireHomePageState._navy
                  : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _PrestataireHomePageState._navy,
                    width: 2.2,
                  ),
                ),
                alignment: Alignment.center,
                child: selected
                    ? Container(
                        width: 12,
                        height: 12,
                        decoration: const BoxDecoration(
                          color: _PrestataireHomePageState._navy,
                          shape: BoxShape.circle,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: _PrestataireHomePageState._navy,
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

class _PrestatairePermissionsPage extends StatelessWidget {
  const _PrestatairePermissionsPage();

  @override
  Widget build(BuildContext context) {
    final _ = context.locale;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      backgroundColor: _PrestataireHomePageState._bg,
      appBar: AppBar(
        backgroundColor: _PrestataireHomePageState._bg,
        elevation: 0,
        foregroundColor: _PrestataireHomePageState._navy,
        title: Text(
          'account_permissions'.tr(),
          style: const TextStyle(
            color: _PrestataireHomePageState._navy,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + bottom),
        children: const [
          AppPermissionsPanel(
            bare: true,
            locationRole: AppLocationRole.prestataire,
          ),
        ],
      ),
    );
  }
}
