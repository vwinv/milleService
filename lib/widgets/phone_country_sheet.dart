import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/services/phone_countries.dart';

Future<PhoneCountry?> showPhoneCountryPicker(BuildContext context) {
  return showModalBottomSheet<PhoneCountry>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => const PhoneCountrySheet(),
  );
}

class PhoneCountrySheet extends StatefulWidget {
  const PhoneCountrySheet({super.key});

  @override
  State<PhoneCountrySheet> createState() => _PhoneCountrySheetState();
}

class _PhoneCountrySheetState extends State<PhoneCountrySheet> {
  static const _navy = Color(0xFF020B51);
  static const _muted = Color(0xFF8B8EA3);
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<PhoneCountry> _visible() {
    final raw = _search.text.trim().replaceAll('+', '');
    final query = foldCountryName(raw);
    final digitsOnly = RegExp(r'^\d+$').hasMatch(raw);
    final countries = phoneCountries.where((country) {
      if (query.isEmpty) return true;
      final byName = foldCountryName(country.name).contains(query);
      final byDial = digitsOnly && country.dial.startsWith(raw);
      return byName || byDial;
    }).toList();
    countries.sort((a, b) {
      if (query.isEmpty) {
        if (a.iso == 'SN') return -1;
        if (b.iso == 'SN') return 1;
      }
      return foldCountryName(a.name).compareTo(foldCountryName(b.name));
    });
    return countries;
  }

  @override
  Widget build(BuildContext context) {
    final countries = _visible();
    final height = MediaQuery.sizeOf(context).height * 0.72;
    return SafeArea(
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE7E9F2),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
              child: Text(
                'auth_country_title'.tr(),
                style: const TextStyle(
                  color: _navy,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                  color: _navy,
                  fontWeight: FontWeight.w700,
                ),
                decoration: InputDecoration(
                  hintText: 'auth_country_search'.tr(),
                  hintStyle: const TextStyle(
                    color: _muted,
                    fontWeight: FontWeight.w500,
                  ),
                  prefixIcon: const Icon(Icons.search, color: _navy),
                  filled: true,
                  fillColor: const Color(0xFFF3F5FA),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: countries.length,
                itemBuilder: (context, index) {
                  final country = countries[index];
                  return ListTile(
                    leading: Text(
                      country.flag,
                      style: const TextStyle(fontSize: 22),
                    ),
                    title: Text(
                      country.name,
                      style: const TextStyle(
                        color: _navy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    trailing: Text(
                      '+${country.dial}',
                      style: const TextStyle(
                        color: _navy,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    onTap: () => Navigator.pop(context, country),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
