import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/controllers/geocodingController.dart';
import 'package:milleservices/controllers/userController.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/address_autocomplete_field.dart';
import 'package:milleservices/widgets/keyboard_dismiss.dart';
import 'package:provider/provider.dart';

class ClientAddressesPage extends StatefulWidget {
  const ClientAddressesPage({super.key});

  @override
  State<ClientAddressesPage> createState() => _ClientAddressesPageState();
}

class _SavedAddress {
  const _SavedAddress({
    required this.id,
    required this.label,
    required this.selected,
    this.latitude,
    this.longitude,
  });

  final String id;
  final String label;
  final bool selected;
  final double? latitude;
  final double? longitude;
}

class _ClientAddressesPageState extends State<ClientAddressesPage> {
  static const _navy = Color(0xFF020B51);
  static const _bg = Color(0xFFF5F6FB);
  static const _muted = Color(0xFF8B8EA3);

  final _controller = UserController.instance;
  List<_SavedAddress> _items = [];
  bool _loading = true;
  String? _selectingId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  String? get _token => context.read<UserProvider>().token;

  Future<void> _load() async {
    final token = _token;
    if (token == null || token.isEmpty) {
      if (mounted) {
        setState(() => _loading = false);
        Utilities().showMesage(
          context,
          'error',
          'Connectez-vous pour voir vos adresses.',
        );
      }
      return;
    }
    final res = await _controller.listAdresses(token);
    if (!mounted) return;
    if (res.success != true) {
      setState(() => _loading = false);
      Utilities().showMesage(
        context,
        'error',
        Utilities().userMessage(res.message, 'addresses_load_error'.tr()),
      );
      return;
    }
    final items = _parse(res.data);
    setState(() {
      _items = items;
      _loading = false;
    });
    await _syncSelected(items);
  }

  List<_SavedAddress> _parse(dynamic raw) {
    final list = raw is List
        ? raw
        : (raw is Map && raw['data'] is List ? raw['data'] as List : const []);
    return [
      for (final item in list)
        if (item is Map)
          _SavedAddress(
            id: item['id']?.toString() ?? '',
            label: item['libelle']?.toString() ?? '',
            selected: item['principale'] == true,
            latitude: item['latitude'] is num
                ? (item['latitude'] as num).toDouble()
                : null,
            longitude: item['longitude'] is num
                ? (item['longitude'] as num).toDouble()
                : null,
          ),
    ].where((item) => item.id.isNotEmpty && item.label.isNotEmpty).toList();
  }

  Future<void> _syncSelected(List<_SavedAddress> items) async {
    final selected = items.where((item) => item.selected);
    if (selected.isEmpty || !mounted) return;
    final address = selected.first;
    await context.read<UserProvider>().syncSavedAddress(
      adresse: address.label,
      latitude: address.latitude,
      longitude: address.longitude,
    );
  }

  Future<void> _select(_SavedAddress item) async {
    if (item.selected || _selectingId != null) return;
    final token = _token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'Connectez-vous pour choisir une adresse.',
      );
      return;
    }
    setState(() => _selectingId = item.id);
    final res = await _controller.selectAdresse(token, item.id);
    if (!mounted) return;
    setState(() => _selectingId = null);
    if (res.success != true) {
      Utilities().showMesage(
        context,
        'error',
        Utilities().userMessage(res.message, 'addresses_load_error'.tr()),
      );
      return;
    }
    final items = _parse(res.data);
    setState(() => _items = items);
    Utilities().showMesage(context, 'success', 'Adresse sélectionnée.');
    await _syncSelected(items);
  }

  Future<void> _add() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _AddAddressSheet(),
    );
    if (created == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 24 + bottom),
          children: [
            Row(
              children: [
                Material(
                  color: const Color(0xFFEDEFF5),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: () => Navigator.of(context).pop(_items.length),
                    borderRadius: BorderRadius.circular(14),
                    child: const SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(Icons.chevron_left, color: _navy, size: 28),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    'account_addresses'.tr(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 40),
              ],
            ),
            const SizedBox(height: 22),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Text(
                  'addresses_empty'.tr(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else
              for (var i = 0; i < _items.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                _AddressCard(
                  address: _items[i],
                  busy: _selectingId == _items[i].id,
                  onTap: () => _select(_items[i]),
                ),
              ],
            const SizedBox(height: 16),
            Material(
              color: const Color(0xFFEEF0F6),
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                onTap: _add,
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'addresses_add'.tr(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: _navy,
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

class _AddressCard extends StatelessWidget {
  const _AddressCard({
    required this.address,
    required this.onTap,
    required this.busy,
  });

  final _SavedAddress address;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final selected = address.selected;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: busy ? null : onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? _ClientAddressesPageState._navy
                  : Colors.transparent,
              width: 1.6,
            ),
          ),
          child: Row(
            children: [
              _RadioDot(selected: selected),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      address.label,
                      style: const TextStyle(
                        color: _ClientAddressesPageState._navy,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      selected
                          ? 'addresses_current'.tr()
                          : 'addresses_saved'.tr(),
                      style: const TextStyle(
                        color: _ClientAddressesPageState._muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (busy)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RadioDot extends StatelessWidget {
  const _RadioDot({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected
              ? _ClientAddressesPageState._navy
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
                color: _ClientAddressesPageState._navy,
                shape: BoxShape.circle,
              ),
            )
          : null,
    );
  }
}

class _AddAddressSheet extends StatefulWidget {
  const _AddAddressSheet();

  @override
  State<_AddAddressSheet> createState() => _AddAddressSheetState();
}

class _AddAddressSheetState extends State<_AddAddressSheet> {
  final _address = TextEditingController();
  AddressSelection? _selection;
  bool _saving = false;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final label = _address.text.trim();
    if (label.length < 3) {
      Utilities().showMesage(context, 'error', 'addresses_required'.tr());
      return;
    }
    final token = context.read<UserProvider>().token;
    if (token == null || token.isEmpty) {
      Utilities().showMesage(
        context,
        'error',
        'Connectez-vous pour enregistrer une adresse.',
      );
      return;
    }
    setState(() => _saving = true);
    final res = await UserController.instance.addAdresse(
      token,
      libelle: label,
      latitude: _selection?.lat,
      longitude: _selection?.lng,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (res.success == true) {
      Utilities().showMesage(context, 'success', 'Adresse enregistrée.');
      Navigator.of(context).pop(true);
      return;
    }
    Utilities().showMesage(
      context,
      'error',
      Utilities().userMessage(res.message, 'addresses_load_error'.tr()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottom),
      child: KeyboardDismissScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            const SizedBox(height: 16),
            Text(
              'addresses_add_title'.tr(),
              style: const TextStyle(
                color: _ClientAddressesPageState._navy,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            AddressAutocompleteField(
              controller: _address,
              borderColor: const Color(0xFFE6E8F0),
              fillColor: const Color(0xFFF7F8FC),
              label: '',
              labelStyle: const TextStyle(),
              placeholder: 'edit_address'.tr(),
              textfieldStyle: const TextStyle(
                color: _ClientAddressesPageState._navy,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
              placeholderStyle: const TextStyle(color: Color(0xFFB0B4C4)),
              height: 52,
              width: double.infinity,
              inset: false,
              radius: 14,
              onSelectionChanged: (selection) => _selection = selection,
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: _ClientAddressesPageState._navy,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'edit_save'.tr(),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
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
