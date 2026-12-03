import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:milleservices/models/service_category.dart';
import 'package:milleservices/providers/prestatairesProvider.dart';
import 'package:milleservices/screens/particulier/client_demande_page.dart';
import 'package:milleservices/widgets/app_network_image.dart';

/// Liste de tous les métiers. Ouverte depuis « Tout voir » ou « Changer ».
class ClientCategoriesPage extends StatefulWidget {
  const ClientCategoriesPage({
    super.key,
    this.returnSelection = false,
    this.initialQuery = '',
  });

  /// Vrai depuis une demande déjà ouverte : le métier choisi y revient.
  final bool returnSelection;

  /// Texte saisi depuis l'accueil : la liste s'ouvre déjà filtrée.
  final String initialQuery;

  @override
  State<ClientCategoriesPage> createState() => _ClientCategoriesPageState();
}

class _ClientCategoriesPageState extends State<ClientCategoriesPage> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FA);
  static const _muted = Color(0xFF8B8EA3);

  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.text = widget.initialQuery;
    _search.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<PrestatairesProvider>().refreshServices();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<ServiceCategory> _visible(List<ServiceCategory> services) {
    final query = foldServiceText(_search.text.trim());
    final sorted = [...services]
      ..sort(
        (a, b) => foldServiceText(a.libelle?.toString() ?? '')
            .compareTo(foldServiceText(b.libelle?.toString() ?? '')),
      );
    if (query.isEmpty) return sorted;
    return sorted.where((service) {
      return serviceMatchesQuery(service.libelle?.toString() ?? '', query);
    }).toList();
  }

  void _choose(ServiceCategory service) {
    if (widget.returnSelection) {
      Navigator.of(context).pop(service);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ClientDemandePage(serviceId: service.id?.toString()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = _visible(context.watch<PrestatairesProvider>().services);
    final top = MediaQuery.viewPaddingOf(context).top;

    return Scaffold(
      backgroundColor: _bg,
      body: ListView(
        padding: EdgeInsets.fromLTRB(20, top + 8, 20, 24),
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
                  'categories_title'.tr(),
                  style: const TextStyle(
                    color: _navy,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _search,
            style: const TextStyle(
              color: _navy,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              hintText: 'categories_search'.tr(),
              hintStyle: const TextStyle(color: _muted, fontWeight: FontWeight.w500),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 22),
          if (services.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 32),
              child: Text(
                'categories_empty'.tr(),
                textAlign: TextAlign.center,
                style: const TextStyle(color: _muted, fontWeight: FontWeight.w600),
              ),
            )
          else ...[
            Text(
              'categories_group_home'.tr(),
              style: const TextStyle(
                color: _navy,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 14),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              itemCount: services.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 12,
                mainAxisSpacing: 16,
                childAspectRatio: 0.78,
              ),
              itemBuilder: (context, index) {
                final service = services[index];
                return _CategoryTile(
                  service: service,
                  onTap: () => _choose(service),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.service, required this.onTap});

  final ServiceCategory service;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = service.libelle?.toString().trim() ?? '';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              padding: const EdgeInsets.all(16),
              child: _icon(service),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: _ClientCategoriesPageState._navy,
              fontSize: 13,
              height: 1.15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _icon(ServiceCategory service) {
    final url = service.icone?.trim() ?? '';
    final uri = Uri.tryParse(url);
    final remote = uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
    if (!remote) {
      return const Icon(
        Icons.handyman_outlined,
        color: _ClientCategoriesPageState._navy,
        size: 32,
      );
    }
    return AppNetworkImage(url: url, fit: BoxFit.contain);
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
            color: _ClientCategoriesPageState._navy,
            size: 28,
          ),
        ),
      ),
    );
  }
}
