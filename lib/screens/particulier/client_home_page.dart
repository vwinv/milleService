import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:milleservices/models/prestataire.dart';
import 'package:milleservices/models/prestation.dart';
import 'package:milleservices/models/service_category.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/prestatairesProvider.dart';
import 'package:milleservices/providers/prestationsProvider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/screens/particulier/client_categories_page.dart';
import 'package:milleservices/screens/particulier/client_demande_page.dart';
import 'package:milleservices/screens/particulier/profil_particulier.dart';
import 'package:milleservices/screens/particulier/referral_page.dart';
import 'package:milleservices/providers/settings_provider.dart';
import 'package:milleservices/services/app_currency.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/app_loading_view.dart';
import 'package:milleservices/widgets/app_network_image.dart';

/// Accueil client : services, parrainage, demandes.
class ClientHomePage extends StatefulWidget {
  const ClientHomePage({super.key});

  @override
  State<ClientHomePage> createState() => _ClientHomePageState();
}

class _ClientHomePageState extends State<ClientHomePage> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);
  static const _gold = Color(0xFFFFC83A);
  static const _photos = ['ouvrier.jpeg', 'ouvrier2.jpeg', 'ouvrier1.jpeg'];

  final _search = TextEditingController();
  int _tab = 0;
  bool _requestsFinished = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _openCategories({String query = ''}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ClientCategoriesPage(initialQuery: query),
      ),
    );
  }

  List<ServiceCategory> _searchSuggestions(List<ServiceCategory> services) {
    final query = foldServiceText(_search.text.trim());
    if (query.isEmpty) return const [];
    final matches = services.where((service) {
      return serviceMatchesQuery(service.libelle?.toString() ?? '', query);
    }).toList();
    matches.sort((a, b) {
      final left = foldServiceText(a.libelle?.toString() ?? '');
      final right = foldServiceText(b.libelle?.toString() ?? '');
      final leftStarts = left.startsWith(query);
      final rightStarts = right.startsWith(query);
      if (leftStarts != rightStarts) return leftStarts ? -1 : 1;
      return left.compareTo(right);
    });
    if (matches.length <= 6) return matches;
    return matches.sublist(0, 6);
  }

  void _openDemande({String? categoryId}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ClientDemandePage(serviceId: categoryId),
      ),
    );
  }

  void _invite() {
    final user = context.read<UserProvider>();
    if (!user.isAuthenticated || user.user == null) {
      AppNavigation.goParticulierLogin(context);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ReferralPage()),
    );
  }

  void _openRequests() {
    final user = context.read<UserProvider>();
    if (!user.isAuthenticated || user.user == null) {
      AppNavigation.goParticulierLogin(context);
      return;
    }
    setState(() => _tab = 1);
  }

  void _openHistory() {
    final user = context.read<UserProvider>();
    if (!user.isAuthenticated || user.user == null) {
      AppNavigation.goParticulierLogin(context);
      return;
    }
    setState(() {
      _tab = 1;
      _requestsFinished = true;
    });
  }

  void _openRated(List<Prestataire> rated) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          backgroundColor: _bg,
          appBar: AppBar(
            backgroundColor: _bg,
            foregroundColor: _navy,
            elevation: 0,
            title: Text('client_home_top'.tr()),
          ),
          body: ListView.separated(
            padding: const EdgeInsets.all(20),
            itemCount: rated.length,
            separatorBuilder: (context, index) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final prestataire = rated[index];
              return _RatedCard(
                prestataire: prestataire,
                width: double.infinity,
                onTap: () =>
                    AppNavigation.pushPrestataireDetails(context, prestataire),
              );
            },
          ),
        ),
      ),
    );
  }

  void _openAccount() {
    final user = context.read<UserProvider>();
    if (user.isAuthenticated && user.user != null) {
      setState(() => _tab = 2);
      return;
    }
    AppNavigation.goParticulierLogin(context);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<SettingsProvider>().currencyCode;
    final user = context.watch<UserProvider>().user;
    final prenom = user?.prenom?.toString().trim() ?? '';
    final services = context.watch<PrestatairesProvider>().services;
    final favoris = context.watch<PrestatairesProvider>().favoris;
    final shortcuts = context.watch<PrestationsProvider>().shortcutPrestations;
    final reorders = _latestOrders(
      context.watch<PrestationsProvider>().myPrestations,
    );
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final catalog = services.isEmpty
        ? _fallbackServices
        : services.map(_fromCategory).toList();
    final providers = context.watch<PrestatairesProvider>();
    final ranked = providers.popularServices;
    final popular = ranked.isEmpty
        ? catalog
        : ranked.map(_fromCategory).toList();
    final rated = favoris.isEmpty
        ? providers.recentProviders
        : ([...favoris]
          ..sort((a, b) => b.noteMoyenne.compareTo(a.noteMoyenne)));

    return Scaffold(
      backgroundColor: _bg,
      body: Stack(
        clipBehavior: Clip.none,
        children: [
          if (_tab == 0)
          ListView(
            padding: EdgeInsets.only(bottom: 120 + bottom),
            children: [
              Container(
                padding: EdgeInsets.fromLTRB(20, top + 8, 20, 22),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFFD4E4FF), Color(0xFFFFFFFF)],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Header(
                      navy: _navy,
                      initials: _initials(user?.prenom, user?.nom),
                      onBell: () => AppNavigation.pushNotifications(context),
                      onAvatar: _openAccount,
                    ),
                    const SizedBox(height: 18),
                    Text(
                      prenom.isEmpty
                          ? 'client_home_hello'.tr()
                          : 'client_home_hello_name'.tr(
                              namedArgs: {'name': prenom},
                            ),
                      style: const TextStyle(
                        color: _navy,
                        fontSize: 30,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'client_home_subtitle'.tr(),
                      style: const TextStyle(
                        color: _muted,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _SearchField(
                      controller: _search,
                      onSubmit: () =>
                          _openCategories(query: _search.text.trim()),
                    ),
                    if (_searchSuggestions(services).isNotEmpty) ...[
                      const SizedBox(height: 8),
                      _SearchSuggestions(
                        services: _searchSuggestions(services),
                        onTap: (service) => _openCategories(
                          query: service.libelle?.toString().trim() ?? '',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SectionTitle(
                      title: 'client_home_services'.tr(),
                      action: 'client_home_see_all'.tr(),
                      onAction: _openCategories,
                    ),
                    const SizedBox(height: 8),
                    _ServiceGrid(
                      items: catalog,
                      onTap: (item) => _openDemande(categoryId: item.id),
                    ),
                    const SizedBox(height: 18),
                    _ReferralBanner(onInvite: _invite),
                    if (shortcuts.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 188,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final cardWidth = shortcuts.length == 1
                                ? constraints.maxWidth
                                : constraints.maxWidth - 36;
                            return ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: EdgeInsets.zero,
                              itemCount: shortcuts.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 12),
                              itemBuilder: (context, index) {
                                final prestation = shortcuts[index];
                                return SizedBox(
                                  width: cardWidth,
                                  child: _ActiveDemandCard(
                                    prestation: prestation,
                                    onOpen: () =>
                                        AppNavigation.pushParticulierPrestation(
                                          context,
                                          prestation,
                                        ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    Text(
                      'client_home_how'.tr(),
                      style: const TextStyle(
                        color: _navy,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const _StepCard(
                      number: '1',
                      icon: Icons.search,
                      iconBg: Color(0xFFE7EEFF),
                      iconColor: Color(0xFF3D5AFE),
                      titleKey: 'client_home_step1_title',
                      bodyKey: 'client_home_step1_body',
                    ),
                    const SizedBox(height: 10),
                    const _StepCard(
                      number: '2',
                      icon: Icons.verified_user_outlined,
                      iconBg: Color(0xFFE5F6EE),
                      iconColor: Color(0xFF1B8A5A),
                      titleKey: 'client_home_step2_title',
                      bodyKey: 'client_home_step2_body',
                    ),
                    const SizedBox(height: 10),
                    const _StepCard(
                      number: '3',
                      icon: Icons.notifications_none,
                      iconBg: Color(0xFFFFF4D6),
                      iconColor: Color(0xFFE0A100),
                      titleKey: 'client_home_step3_title',
                      bodyKey: 'client_home_step3_body',
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 54,
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _openCategories,
                        style: FilledButton.styleFrom(
                          backgroundColor: _gold,
                          foregroundColor: _navy,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(28),
                          ),
                        ),
                        icon: const Icon(Icons.search, size: 22),
                        label: Text(
                          'client_home_first_request'.tr(),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    if (reorders.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      _SectionTitle(
                        title: 'client_home_reorder'.tr(),
                        action: 'client_home_history'.tr(),
                        onAction: _openHistory,
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 228,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: EdgeInsets.zero,
                          itemCount: reorders.length,
                          separatorBuilder: (context, index) =>
                              const SizedBox(width: 12),
                          itemBuilder: (context, index) {
                            final order = reorders[index];
                            return _ReorderCard(
                              prestation: order,
                              onReorder: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ClientDemandePage(
                                      serviceId: order.service?.id,
                                      reorderProvider: order.prestataire,
                                      initialCatalogueIds: [
                                        for (final line in order.prestations)
                                          if (line.cataloguePrestationId !=
                                              null)
                                            line.cataloguePrestationId!,
                                      ],
                                      previousOffreIds: [
                                        for (final line in order.prestations)
                                          if (line.offrePrestationId != null)
                                            line.offrePrestationId!,
                                      ],
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    _SectionTitle(
                      title: 'client_home_popular'.tr(),
                      action: 'client_home_see_all'.tr(),
                      onAction: () => _openDemande(),
                    ),
                    const SizedBox(height: 12),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: EdgeInsets.zero,
                      itemCount: popular.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.92,
                          ),
                      itemBuilder: (context, index) {
                        final item = popular[index];
                        return _PopularCard(
                          item: item,
                          photo:
                              '${Utilities().imagePath}${_photos[index % _photos.length]}',
                          onTap: () => _openDemande(categoryId: item.id),
                        );
                      },
                    ),
                    const SizedBox(height: 22),
                    _SectionTitle(
                      title: 'client_home_top'.tr(),
                      action: 'client_home_see_rated'.tr(),
                      onAction: rated.isEmpty ? null : () => _openRated(rated),
                    ),
                    const SizedBox(height: 12),
                    if (rated.isEmpty)
                      Text(
                        'client_home_no_providers'.tr(),
                        style: const TextStyle(color: _muted, height: 1.35),
                      )
                    else
                      SizedBox(
                        height: 258,
                        child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.zero,
                      itemCount: rated.length.clamp(0, 8),
                          separatorBuilder: (context, index) =>
                              const SizedBox(width: 12),
                          itemBuilder: (context, index) {
                            return _RatedCard(
                              prestataire: rated[index],
                              onTap: () => AppNavigation.pushPrestataireDetails(
                                context,
                                rated[index],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ],
          )
          else if (_tab == 1)
            _RequestsTab(
              finished: _requestsFinished,
              onSelectFinished: (value) =>
                  setState(() => _requestsFinished = value),
              top: top,
              bottom: bottom,
            )
          else
            ProfilParticulier(
              embedded: true,
              onLoggedOut: () => setState(() {
                _tab = 0;
                _requestsFinished = false;
              }),
            ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 10 + bottom,
            child: _BottomBar(
              selected: _tab,
              onHome: () => setState(() => _tab = 0),
              onRequests: _openRequests,
              onAccount: _openAccount,
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeService {
  const _HomeService(this.label, {this.id, this.iconUrl});

  final String label;
  final String? id;
  final String? iconUrl;
}

const _fallbackServices = [
  _HomeService('Plomberie'),
  _HomeService('Maçonnerie'),
  _HomeService('Peinture'),
  _HomeService('Menuiserie aluminium'),
  _HomeService('Électricité'),
  _HomeService('Carrelage'),
  _HomeService('Menuiserie bois'),
  _HomeService('Menuiserie métallique'),
  _HomeService('Nettoyage'),
];

_HomeService _fromCategory(ServiceCategory category) {
  final raw = category.id?.toString().trim() ?? '';
  final icon = category.icone?.trim() ?? '';
  return _HomeService(
    category.libelle?.toString() ?? '',
    id: raw.isEmpty ? null : raw,
    iconUrl: icon.isEmpty ? null : icon,
  );
}

class _Header extends StatelessWidget {
  const _Header({
    required this.navy,
    required this.initials,
    required this.onBell,
    required this.onAvatar,
  });

  final Color navy;
  final String initials;
  final VoidCallback onBell;
  final VoidCallback onAvatar;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Image.asset(Utilities().brandLogo, height: 34, fit: BoxFit.contain),
        const Spacer(),
        _RoundIconButton(
          onTap: onBell,
          child: const Icon(
            Icons.notifications_none,
            color: _ClientHomePageState._navy,
          ),
        ),
        const SizedBox(width: 8),
        _RoundIconButton(
          onTap: onAvatar,
          color: navy,
          child: Text(
            initials,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
        ),
      ],
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.child,
    required this.onTap,
    this.color = Colors.white,
  });

  final Widget child;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(width: 44, height: 44, child: Center(child: child)),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onSubmit});

  final TextEditingController controller;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A020B51),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => onSubmit(),
        style: const TextStyle(
          color: _ClientHomePageState._navy,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        decoration: InputDecoration(
          hintText: 'client_home_search'.tr(),
          hintStyle: const TextStyle(
            color: Color(0xFF6B7090),
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
          prefixIcon: const Icon(Icons.search, color: Color(0xFF8B90A8)),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(vertical: 20),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(30),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(30),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(30),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}

class _SearchSuggestions extends StatelessWidget {
  const _SearchSuggestions({required this.services, required this.onTap});

  final List<ServiceCategory> services;
  final ValueChanged<ServiceCategory> onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 6,
      shadowColor: const Color(0x1A020B51),
      borderRadius: BorderRadius.circular(18),
      child: Column(
        children: [
          for (var index = 0; index < services.length; index++) ...[
            if (index > 0) const Divider(height: 1, color: Color(0xFFE7E9F2)),
            InkWell(
              onTap: () => onTap(services[index]),
              borderRadius: BorderRadius.vertical(
                top: index == 0 ? const Radius.circular(18) : Radius.zero,
                bottom: index == services.length - 1
                    ? const Radius.circular(18)
                    : Radius.zero,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.search,
                      color: Color(0xFF8B90A8),
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        services[index].libelle?.toString().trim() ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _ClientHomePageState._navy,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.action,
    required this.onAction,
  });

  final String title;
  final String action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: _ClientHomePageState._navy,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            onTap: onAction,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    action,
                    style: const TextStyle(
                      color: _ClientHomePageState._navy,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right,
                    color: _ClientHomePageState._navy,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ServiceGrid extends StatelessWidget {
  const _ServiceGrid({required this.items, required this.onTap});

  final List<_HomeService> items;
  final ValueChanged<_HomeService> onTap;

  static const _tileHeight = 124.0;
  static const _rowGap = 10.0;

  @override
  Widget build(BuildContext context) {
    final columns = (items.length / 2).ceil();
    return SizedBox(
      height: _tileHeight * 2 + _rowGap,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.zero,
        itemCount: columns,
        separatorBuilder: (context, index) => const SizedBox(width: 2),
        itemBuilder: (context, column) {
          final top = column * 2;
          final bottom = top + 1;
          return SizedBox(
            width: 104,
            child: Column(
              children: [
                _ServiceTile(item: items[top], onTap: () => onTap(items[top])),
                const SizedBox(height: _rowGap),
                if (bottom < items.length)
                  _ServiceTile(
                    item: items[bottom],
                    onTap: () => onTap(items[bottom]),
                  )
                else
                  const SizedBox(height: _tileHeight),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile({required this.item, required this.onTap});

  final _HomeService item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final iconUrl = item.iconUrl;
    final visual = _visualFor(item.label);
    return SizedBox(
      height: _ServiceGrid._tileHeight,
      width: double.infinity,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          children: [
            Container(
              width: 86,
              height: 86,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: iconUrl == null
                  ? Icon(visual.icon, color: visual.color, size: 46)
                  : AppNetworkImage(
                      url: iconUrl,
                      fit: BoxFit.contain,
                      placeholder: Icon(
                        visual.icon,
                        color: visual.color,
                        size: 46,
                      ),
                    ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 32,
              child: Text(
                item.label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _ClientHomePageState._navy,
                  fontSize: 13,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActiveDemandCard extends StatelessWidget {
  const _ActiveDemandCard({required this.prestation, required this.onOpen});

  final Prestation prestation;
  final VoidCallback onOpen;

  static const _gold = Color(0xFFFFC83A);
  static const _track = Color(0x66FFFFFF);

  int get _step {
    if (prestation.isTerminee || prestation.isPayee) return 3;
    if (prestation.isEnCours) return 2;
    if (prestation.isAcceptee) return 1;
    return 0;
  }

  String _title() {
    final service = prestation.service?.libelle?.trim() ?? '';
    final name = prestation.prestataire?.nom.trim() ?? '';
    if (service.isNotEmpty && name.isNotEmpty) {
      return 'client_home_job_with'.tr(
        namedArgs: {'service': service, 'name': name},
      );
    }
    if (service.isNotEmpty) return service;
    return name;
  }

  String _when() {
    final created = prestation.createdAt?.toLocal();
    if (created == null) return '';
    final now = DateTime.now();
    final today = created.year == now.year &&
        created.month == now.month &&
        created.day == now.day;
    if (today) return 'suivi_requested_today'.tr();
    return 'suivi_requested_on'.tr(
      namedArgs: {
        'date':
            '${created.day.toString().padLeft(2, '0')}/${created.month.toString().padLeft(2, '0')}',
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final labels = [
      'suivi_step_sent'.tr(),
      'suivi_step_accepted'.tr(),
      'suivi_step_route'.tr(),
      'suivi_step_done'.tr(),
    ];
    final step = _step;
    final name = prestation.prestataire?.nom.trim() ?? '';
    final avatar = prestation.prestataire?.avatarUrl?.trim();

    return Material(
      color: _ClientHomePageState._navy,
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Stack(
          children: [
            Positioned(
              right: -36,
              top: -28,
              child: Container(
                width: 150,
                height: 150,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xFF1A237E),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _avatar(name, avatar),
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
                                color: const Color(0xFF141A4A),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: const BoxDecoration(
                                      color: _gold,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    labels[step],
                                    style: const TextStyle(
                                      color: _gold,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _title(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                height: 1.15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (_when().isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                _when(),
                                style: const TextStyle(
                                  color: Color(0xFFB7B9D1),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 42,
                        height: 42,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.chevron_right,
                          color: _ClientHomePageState._navy,
                          size: 26,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      for (var i = 0; i < labels.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            height: 5,
                            decoration: BoxDecoration(
                              color: i <= step ? _gold : _track,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (var i = 0; i < labels.length; i++)
                        Expanded(
                          child: Text(
                            labels[i],
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: i <= step
                                  ? Colors.white
                                  : const Color(0xFF9AA0C3),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _avatar(String name, String? avatar) {
    const size = 62.0;
    if (avatar != null && avatar.isNotEmpty) {
      return ClipOval(
        child: AppNetworkImage(
          url: avatar,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _initials(name, size),
        ),
      );
    }
    return _initials(name, size);
  }

  Widget _initials(String name, double size) {
    final parts = name
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    final letters = parts.isEmpty
        ? '?'
        : (parts.length == 1
                  ? parts.first.substring(0, 1)
                  : '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}')
              .toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Color(0xFFE8EAF6),
        shape: BoxShape.circle,
      ),
      child: Text(
        letters,
        style: const TextStyle(
          color: _ClientHomePageState._navy,
          fontWeight: FontWeight.w800,
          fontSize: 20,
        ),
      ),
    );
  }
}

class _ReferralBanner extends StatelessWidget {
  const _ReferralBanner({required this.onInvite});

  final VoidCallback onInvite;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          colors: [Color(0xFFFFD45A), Color(0xFFFFB703)],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'client_home_referral_title'.tr(),
                  style: const TextStyle(
                    color: _ClientHomePageState._navy,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'client_home_referral_body'.tr(),
                  style: const TextStyle(
                    color: _ClientHomePageState._navy,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: onInvite,
                  style: FilledButton.styleFrom(
                    backgroundColor: _ClientHomePageState._navy,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  child: Text(
                    'client_home_invite'.tr(),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.card_giftcard, size: 72, color: Color(0xFFE53935)),
        ],
      ),
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.number,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.titleKey,
    required this.bodyKey,
  });

  final String number;
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String titleKey;
  final String bodyKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: iconColor),
              ),
              Positioned(
                left: -4,
                top: -6,
                child: Container(
                  width: 18,
                  height: 18,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: _ClientHomePageState._navy,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    number,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titleKey.tr(),
                  style: const TextStyle(
                    color: _ClientHomePageState._navy,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  bodyKey.tr(),
                  style: const TextStyle(
                    color: _ClientHomePageState._muted,
                    height: 1.3,
                    fontSize: 13.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

List<Prestation> _latestOrders(List<Prestation> orders) {
  final sorted = [...orders]..sort((a, b) {
    final left = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final right = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    return right.compareTo(left);
  });
  final seen = <String>{};
  final result = <Prestation>[];
  for (final order in sorted) {
    if (order.isAnnulee || order.isRefusee || order.isExpiree) continue;
    final provider = order.prestataire;
    if (provider == null || provider.nom.trim().isEmpty) continue;
    final key = provider.id.isNotEmpty ? provider.id : provider.nom;
    if (!seen.add(key)) continue;
    result.add(order);
  }
  return result;
}

class _ReorderCard extends StatelessWidget {
  const _ReorderCard({required this.prestation, required this.onReorder});

  final Prestation prestation;
  final VoidCallback onReorder;

  @override
  Widget build(BuildContext context) {
    final provider = prestation.prestataire;
    final avatar = provider?.avatarUrl?.trim() ?? '';
    final ratingValue = (provider != null && provider.nbAvis > 0)
        ? provider.noteMoyenne
        : (prestation.avisNote?.toDouble() ?? 0);
    final showRating = ratingValue > 0;
    final rating = ratingValue.toStringAsFixed(1).replaceAll('.', ',');
    final service = prestation.service?.libelle?.trim() ?? '';
    final when = prestation.createdAt == null
        ? ''
        : DateFormat('d MMM', context.locale.toString())
            .format(prestation.createdAt!.toLocal());
    final subtitle = [
      if (service.isNotEmpty) service,
      if (when.isNotEmpty) when,
    ].join(' · ');

    return SizedBox(
      width: 168,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(
          fit: StackFit.expand,
          children: [
            avatar.isEmpty
                ? const ColoredBox(color: Color(0xFFD9E2F2))
                : AppNetworkImage(url: avatar, fit: BoxFit.cover),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00020B51), Color(0xE6020B51)],
                  stops: [0.35, 1],
                ),
              ),
            ),
            if (showRating)
              Positioned(
                top: 10,
                left: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.star_rounded,
                        size: 14,
                        color: _ClientHomePageState._navy,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        rating,
                        style: const TextStyle(
                          color: _ClientHomePageState._navy,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    provider?.nom ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 36,
                    child: FilledButton.icon(
                      onPressed: onReorder,
                      style: FilledButton.styleFrom(
                        backgroundColor: _ClientHomePageState._gold,
                        foregroundColor: _ClientHomePageState._navy,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      icon: const Icon(Icons.replay, size: 16),
                      label: Text(
                        'client_home_reorder_action'.tr(),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PopularCard extends StatelessWidget {
  const _PopularCard({
    required this.item,
    required this.photo,
    required this.onTap,
  });

  final _HomeService item;
  final String photo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            image: DecorationImage(image: AssetImage(photo), fit: BoxFit.cover),
          ),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Color(0xCC020B51)],
              ),
            ),
            padding: const EdgeInsets.all(12),
            alignment: Alignment.bottomLeft,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Icon(Icons.chevron_right, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RatedCard extends StatelessWidget {
  const _RatedCard({
    required this.prestataire,
    required this.onTap,
    this.width = 220,
  });

  final Prestataire prestataire;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    final price = _startingPrice(prestataire);
    final place = _shortPlace(
      prestataire.zoneAffichage.isNotEmpty
          ? prestataire.zoneAffichage
          : (prestataire.adresse ?? ''),
    );
    final distance = _formatDistance(prestataire.distanceMetres);
    final placeLine = [
      if (place.isNotEmpty) place,
      if (distance.isNotEmpty) distance,
    ].join(' · ');
    final rating = prestataire.noteMoyenne
        .toStringAsFixed(1)
        .replaceAll('.', ',');
    final avatar = prestataire.avatarUrl?.trim() ?? '';
    final verified = prestataire.statutVerification == 'VERIFIE';

    return SizedBox(
      width: width,
      child: Material(
        color: Colors.white,
        elevation: 2,
        shadowColor: const Color(0x14020B51),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 148,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    avatar.isEmpty
                        ? const ColoredBox(
                            color: Color(0xFFE7EEFF),
                            child: Icon(
                              Icons.person,
                              size: 48,
                              color: _ClientHomePageState._navy,
                            ),
                          )
                        : AppNetworkImage(url: avatar, fit: BoxFit.cover),
                    if (price != null)
                      Positioned(
                        top: 10,
                        right: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: _ClientHomePageState._navy,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            AppCurrency.formatFromXof(price),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            prestataire.nom,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _ClientHomePageState._navy,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (verified) ...[
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.verified,
                            size: 18,
                            color: Color(0xFF2F6BFF),
                          ),
                        ],
                      ],
                    ),
                    if (placeLine.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        placeLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _ClientHomePageState._muted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    if (prestataire.nbAvis > 0) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF4D6),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              size: 16,
                              color: _ClientHomePageState._navy,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'client_home_reviews'.tr(
                                namedArgs: {
                                  'rating': rating,
                                  'count': '${prestataire.nbAvis}',
                                },
                              ),
                              style: const TextStyle(
                                color: _ClientHomePageState._navy,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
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

double? _startingPrice(Prestataire prestataire) {
  final fromOffers = prestataire.tarifMinimum;
  if (fromOffers != null) return fromOffers;
  final hourly = prestataire.services
      .map((service) => service.tarifHoraire)
      .whereType<double>()
      .where((price) => price > 0)
      .toList();
  if (hourly.isEmpty) return null;
  return hourly.reduce((a, b) => a < b ? a : b);
}

String _shortPlace(String raw) {
  final first = raw.split(',').first.trim();
  return first;
}

class _RequestsTab extends StatelessWidget {
  const _RequestsTab({
    required this.finished,
    required this.onSelectFinished,
    required this.top,
    required this.bottom,
  });

  final bool finished;
  final ValueChanged<bool> onSelectFinished;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<PrestationsProvider>();
    final all = provider.myPrestations;
    final loading = provider.isLoading && all.isEmpty;
    final ongoing = all
        .where((item) => item.isEnAttente || item.isAcceptee || item.isEnCours)
        .toList()
      ..sort(_newestFirst);
    final done = all
        .where(
          (item) =>
              item.isTerminee ||
              item.isPayee ||
              item.isRefusee ||
              item.isAnnulee ||
              item.isExpiree,
        )
        .toList()
      ..sort(_newestFirst);
    final items = finished ? done : ongoing;

    return ListView(
      padding: EdgeInsets.fromLTRB(20, top + 12, 20, 120 + bottom),
      children: [
        Text(
          'client_home_tab_requests'.tr(),
          style: const TextStyle(
            color: _ClientHomePageState._navy,
            fontSize: 30,
            height: 1.1,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 16),
        _RequestFilters(
          finished: finished,
          ongoingCount: ongoing.length,
          doneCount: done.length,
          onSelectFinished: onSelectFinished,
        ),
        const SizedBox(height: 16),
        if (loading)
          const AppLoadingView(messageKey: 'common_loading_requests')
        else if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Text(
              finished ? 'requests_done_empty'.tr() : 'requests_ongoing_empty'.tr(),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _ClientHomePageState._muted,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          )
        else
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _RequestCard(
              prestation: items[i],
              onOpen: () => AppNavigation.pushParticulierPrestation(
                context,
                items[i],
              ),
            ),
          ],
      ],
    );
  }
}

int _newestFirst(Prestation a, Prestation b) {
  final aDate = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
  final bDate = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
  return bDate.compareTo(aDate);
}

class _RequestFilters extends StatelessWidget {
  const _RequestFilters({
    required this.finished,
    required this.ongoingCount,
    required this.doneCount,
    required this.onSelectFinished,
  });

  final bool finished;
  final int ongoingCount;
  final int doneCount;
  final ValueChanged<bool> onSelectFinished;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFE7E9F2),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          _chip(
            'requests_ongoing'.tr(namedArgs: {'count': '$ongoingCount'}),
            selected: !finished,
            onTap: () => onSelectFinished(false),
          ),
          _chip(
            'requests_done'.tr(namedArgs: {'count': '$doneCount'}),
            selected: finished,
            onTap: () => onSelectFinished(true),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, {required bool selected, required VoidCallback onTap}) {
    return Expanded(
      child: Material(
        color: selected ? Colors.white : Colors.transparent,
        elevation: selected ? 1 : 0,
        shadowColor: const Color(0x14020B51),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: selected
                    ? _ClientHomePageState._navy
                    : const Color(0xFF5C6078),
                fontSize: 15,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.prestation, required this.onOpen});

  final Prestation prestation;
  final VoidCallback onOpen;

  static const _gold = Color(0xFFFFC83A);
  static const _track = Color(0x66FFFFFF);

  int get _step {
    if (prestation.isRefusee ||
        prestation.isAnnulee ||
        prestation.isExpiree) {
      return -1;
    }
    if (prestation.isTerminee || prestation.isPayee) return 3;
    if (prestation.isEnCours) return 2;
    if (prestation.isAcceptee) return 1;
    return 0;
  }

  String _status() {
    if (prestation.isPayee) return 'requests_paid'.tr();
    if (prestation.isTerminee) return 'suivi_step_done'.tr();
    if (prestation.isEnCours) return 'suivi_step_route'.tr();
    if (prestation.isAcceptee) return 'suivi_step_accepted'.tr();
    if (prestation.isRefusee) return 'requests_refused'.tr();
    if (prestation.isExpiree) return 'requests_expired'.tr();
    if (prestation.isAnnulee) return 'requests_cancelled'.tr();
    return 'suivi_step_sent'.tr();
  }

  String _when() {
    final created = prestation.createdAt?.toLocal();
    if (created == null) return '';
    final now = DateTime.now();
    final today = created.year == now.year &&
        created.month == now.month &&
        created.day == now.day;
    if (today) return 'suivi_requested_today'.tr();
    return 'suivi_requested_on'.tr(
      namedArgs: {
        'date':
            '${created.day.toString().padLeft(2, '0')}/${created.month.toString().padLeft(2, '0')}',
      },
    );
  }

  String _place() {
    final address = prestation.adresse?.trim() ?? '';
    if (address.isNotEmpty) return _shortPlace(address);
    return prestation.ville?.trim() ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final service = prestation.service?.libelle?.trim() ?? '';
    final task = prestation.typeDeTache?.trim() ?? '';
    final title = service.isNotEmpty ? service : task;
    final name = prestation.prestataire?.nom.trim() ?? '';
    final place = _place();
    final when = _when();
    final step = _step;

    return Material(
      color: _ClientHomePageState._navy,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          child: Column(
            children: [
              Row(
                children: [
                  _avatar(name, prestation.prestataire?.avatarUrl?.trim()),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title.isEmpty ? name : title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (name.isNotEmpty && title.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFC5C8DC),
                              fontSize: 14,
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
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: _gold,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _status(),
                      style: const TextStyle(
                        color: _ClientHomePageState._navy,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (var i = 0; i < 4; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        height: 4,
                        decoration: BoxDecoration(
                          color: i <= step ? _gold : _track,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (when.isNotEmpty || place.isNotEmpty) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        when,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFC5C8DC),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (place.isNotEmpty)
                      Flexible(
                        child: Text(
                          place,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                            color: Color(0xFFC5C8DC),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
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

  Widget _avatar(String name, String? avatar) {
    const size = 52.0;
    final photo = avatar != null && avatar.isNotEmpty
        ? ClipOval(
            child: AppNetworkImage(
              url: avatar,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _letters(name, size),
            ),
          )
        : _letters(name, size);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
      child: photo,
    );
  }

  Widget _letters(String name, double size) {
    final parts = name
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    final letters = parts.isEmpty
        ? '?'
        : (parts.length == 1
                  ? parts.first.substring(0, 1)
                  : '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}')
              .toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Color(0xFFE8EAF6),
        shape: BoxShape.circle,
      ),
      child: Text(
        letters,
        style: const TextStyle(
          color: _ClientHomePageState._navy,
          fontWeight: FontWeight.w800,
          fontSize: 18,
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.selected,
    required this.onHome,
    required this.onRequests,
    required this.onAccount,
  });

  final int selected;
  final VoidCallback onHome;
  final VoidCallback onRequests;
  final VoidCallback onAccount;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: Colors.white,
          elevation: 12,
          shadowColor: const Color(0x26020B51),
          borderRadius: BorderRadius.circular(32),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
            child: Row(
              children: [
                Expanded(
                  child: _TabItem(
                    icon: selected == 0
                        ? Icons.home_rounded
                        : Icons.home_outlined,
                    labelKey: 'client_home_tab_home',
                    selected: selected == 0,
                    onTap: onHome,
                  ),
                ),
                Expanded(
                  child: _TabItem(
                    icon: selected == 1
                        ? Icons.list_alt
                        : Icons.list_alt_outlined,
                    labelKey: 'client_home_tab_requests',
                    selected: selected == 1,
                    onTap: onRequests,
                  ),
                ),
                Expanded(
                  child: _TabItem(
                    icon: selected == 2
                        ? Icons.person_rounded
                        : Icons.person_outline,
                    labelKey: 'client_home_tab_account',
                    selected: selected == 2,
                    onTap: onAccount,
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          top: -2,
          left: 0,
          right: 0,
          child: Row(
            children: [
              for (var index = 0; index < 3; index++)
                Expanded(
                  child: Center(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                      width: selected == index ? 28 : 0,
                      height: 4,
                      decoration: BoxDecoration(
                        color: _ClientHomePageState._gold,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.icon,
    required this.labelKey,
    this.selected = false,
    this.onTap,
  });

  final IconData icon;
  final String labelKey;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? _ClientHomePageState._navy
        : const Color(0xFFC5C8D4);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 2),
            Text(
              labelKey.tr(),
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServiceVisual {
  const _ServiceVisual(this.icon, this.color);
  final IconData icon;
  final Color color;
}

_ServiceVisual _visualFor(String label) {
  final text = label.toLowerCase();
  if (text.contains('plomb')) {
    return const _ServiceVisual(Icons.water_drop_outlined, Color(0xFF3D7EFF));
  }
  if (text.contains('maç') || text.contains('macon')) {
    return const _ServiceVisual(Icons.foundation, Color(0xFFE07A3D));
  }
  if (text.contains('peint')) {
    return const _ServiceVisual(Icons.format_paint, Color(0xFF7B61FF));
  }
  if (text.contains('élect') || text.contains('elect')) {
    return const _ServiceVisual(Icons.lightbulb_outline, Color(0xFFF0B429));
  }
  if (text.contains('carrel')) {
    return const _ServiceVisual(Icons.grid_view_rounded, Color(0xFF3CB7A0));
  }
  if (text.contains('métal') || text.contains('metal')) {
    return const _ServiceVisual(Icons.fence, Color(0xFF5C6B8A));
  }
  if (text.contains('bois') || text.contains('menuis')) {
    return const _ServiceVisual(Icons.carpenter, Color(0xFFC47B3A));
  }
  if (text.contains('nettoy') ||
      text.contains('ménage') ||
      text.contains('menage')) {
    return const _ServiceVisual(Icons.cleaning_services, Color(0xFF3D9BE9));
  }
  return const _ServiceVisual(Icons.handyman_outlined, Color(0xFF020B51));
}

String _initials(Object? prenom, Object? nom) {
  final a = prenom?.toString().trim() ?? '';
  final b = nom?.toString().trim() ?? '';
  final first = a.isEmpty ? '' : a[0];
  final second = b.isEmpty ? '' : b[0];
  final value = ('$first$second').toUpperCase();
  return value.isEmpty ? 'MS' : value;
}

String _formatDistance(int metres) {
  if (metres <= 0) return '';
  if (metres < 1000) return '$metres m';
  final km = (metres / 1000).toStringAsFixed(1).replaceAll('.', ',');
  return '$km km';
}

