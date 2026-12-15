import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/models/service_category.dart';
import 'package:milleservices/providers/prestatairesProvider.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/app_network_image.dart';
import 'package:provider/provider.dart';

class PrestataireAddedService {
  const PrestataireAddedService({
    required this.serviceId,
    required this.serviceLibelle,
  });

  final String serviceId;
  final String serviceLibelle;
}

/// Bottom sheet (~80 % hauteur) pour choisir un service à ajouter.
Future<PrestataireAddedService?> showPrestataireAddServiceSheet(
  BuildContext context, {
  required Set<String> existingServiceIds,
}) {
  return showModalBottomSheet<PrestataireAddedService>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => PrestataireAddServiceSheet(
      existingServiceIds: existingServiceIds,
    ),
  );
}

class PrestataireAddServiceSheet extends StatefulWidget {
  const PrestataireAddServiceSheet({
    super.key,
    required this.existingServiceIds,
  });

  final Set<String> existingServiceIds;

  @override
  State<PrestataireAddServiceSheet> createState() =>
      _PrestataireAddServiceSheetState();
}

class _PrestataireAddServiceSheetState extends State<PrestataireAddServiceSheet> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);

  final _search = TextEditingController();
  final _ownedIds = <String>{};
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _ownedIds.addAll(widget.existingServiceIds);
    _search.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<PrestatairesProvider>().loadServicesIfNeeded();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<ServiceCategory> _visible(List<ServiceCategory> services) {
    final query = _search.text.trim();
    final sorted = [...services]
      ..sort(
        (a, b) => foldServiceText(a.libelle?.toString() ?? '')
            .compareTo(foldServiceText(b.libelle?.toString() ?? '')),
      );
    if (query.isEmpty) return sorted;
    return sorted
        .where(
          (service) =>
              serviceMatchesQuery(service.libelle?.toString() ?? '', query),
        )
        .toList();
  }

  void _openConfig(ServiceCategory service) {
    final id = service.id?.toString();
    if (id == null || id.isEmpty) return;
    Navigator.of(context).pop(
      PrestataireAddedService(
        serviceId: id,
        serviceLibelle: service.libelle?.toString() ?? '',
      ),
    );
  }

  Future<void> _add(ServiceCategory service) async {
    final id = service.id?.toString();
    if (_busyId != null) {
      Utilities().showMesage(context, 'infos', 'Veuillez patienter.');
      return;
    }
    if (id == null || id.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'Service introuvable. Réessayez.',
      );
      return;
    }

    // Déjà ajouté → ouvrir directement la config (prix déplacement + prestations).
    if (_ownedIds.contains(id)) {
      _openConfig(service);
      return;
    }

    setState(() => _busyId = id);
    try {
      final ids = {..._ownedIds, id}.toList();
      final res = await context.read<UserProvider>().updatePrestataireInfos(
            serviceIds: ids,
          );
      if (!mounted) return;
      if (res.success == true) {
        setState(() => _ownedIds.add(id));
        Utilities().showMesage(context, 'success', 'Service ajouté.');
        _openConfig(service);
      } else {
        Utilities().showMesage(
          context,
          'error',
          Utilities().userMessage(res.message, 'presta_operation_failed'.tr()),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = context.watch<PrestatairesProvider>();
    final services = _visible(catalog.services);
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    final height = MediaQuery.sizeOf(context).height * 0.8;

    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD8DBE6),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'presta_services_add'.tr(),
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded, color: _navy),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 0),
            child: Text(
              'presta_services_add_intro'.tr(
                namedArgs: {
                  'count': '${catalog.services.length}',
                },
              ),
              style: const TextStyle(
                color: _muted,
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: TextField(
              controller: _search,
              style: const TextStyle(
                color: _navy,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                hintText: 'presta_services_search'.tr(),
                hintStyle: const TextStyle(
                  color: _muted,
                  fontWeight: FontWeight.w500,
                ),
                prefixIcon: const Icon(Icons.search_rounded, color: _muted),
                filled: true,
                fillColor: _bg,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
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
          ),
          Expanded(
            child: catalog.servicesLoading && catalog.services.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : services.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'categories_empty'.tr(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: _muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                    : ListView(
                        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + bottom),
                        children: [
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
                            itemCount: services.length,
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 12,
                              mainAxisSpacing: 16,
                              childAspectRatio: 0.78,
                            ),
                            itemBuilder: (context, index) {
                              final service = services[index];
                              final id = service.id?.toString() ?? '';
                              final owned = _ownedIds.contains(id);
                              final busy = _busyId == id;
                              return _ServicePickTile(
                                service: service,
                                owned: owned,
                                busy: busy,
                                onAdd: () => _add(service),
                              );
                            },
                          ),
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}

class _ServicePickTile extends StatelessWidget {
  const _ServicePickTile({
    required this.service,
    required this.owned,
    required this.busy,
    required this.onAdd,
  });

  final ServiceCategory service;
  final bool owned;
  final bool busy;
  final VoidCallback onAdd;

  static const _navy = Color(0xFF020B51);
  static const _card = Color(0xFFF0F2F7);

  @override
  Widget build(BuildContext context) {
    final label = service.libelle?.toString().trim() ?? '';
    return InkWell(
      onTap: busy ? null : onAdd,
      borderRadius: BorderRadius.circular(18),
      child: Column(
        children: [
          Expanded(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: _card,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  padding: const EdgeInsets.all(14),
                  child: _icon(service),
                ),
                Positioned(
                  top: -4,
                  right: -4,
                  child: Material(
                    color: owned ? const Color(0xFF1DBF73) : _navy,
                    shape: const CircleBorder(),
                    elevation: 1,
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: busy
                          ? const Padding(
                              padding: EdgeInsets.all(6),
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              owned ? Icons.check_rounded : Icons.add_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: _navy,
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
        color: _navy,
        size: 32,
      );
    }
    return AppNetworkImage(url: url, fit: BoxFit.contain);
  }
}
