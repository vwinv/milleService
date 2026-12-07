import 'dart:async';

import 'package:flutter/material.dart';
import 'package:milleservices/controllers/prestationsController.dart';
import 'package:milleservices/models/prestation.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/screens/particulier/paiement_recap_page.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:milleservices/widgets/app_loading_view.dart';
import 'package:provider/provider.dart';

/// Entrée paiement : utilise [initial] si fourni, sinon GET `/prestations/:id`.
///
/// Même cause que [DeroulementPrestationEntry] : `refreshListenable` peut
/// reconstruire la route sans `extra`.
class PaiementRecapEntry extends StatefulWidget {
  const PaiementRecapEntry({
    super.key,
    required this.prestationId,
    this.initial,
  });

  final String prestationId;
  final Prestation? initial;

  @override
  State<PaiementRecapEntry> createState() => _PaiementRecapEntryState();
}

class _PaiementRecapEntryState extends State<PaiementRecapEntry> {
  Prestation? _prestation;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _prestation = widget.initial;
    if (_prestation == null) {
      _loading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_load());
      });
    }
  }

  @override
  void didUpdateWidget(covariant PaiementRecapEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initial != null &&
        widget.initial!.id == widget.prestationId &&
        (_prestation == null || _prestation!.id != widget.initial!.id)) {
      setState(() {
        _prestation = widget.initial;
        _error = null;
        _loading = false;
      });
      return;
    }
    if (widget.prestationId != oldWidget.prestationId) {
      _prestation = widget.initial;
      _error = null;
      if (_prestation == null) {
        _loading = true;
        unawaited(_load());
      } else {
        _loading = false;
      }
      setState(() {});
    }
  }

  Future<void> _load() async {
    final id = widget.prestationId.trim();
    if (id.isEmpty) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Prestation introuvable pour le paiement.';
      });
      return;
    }

    final token = context.read<UserProvider>().token;
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Session expirée. Reconnectez-vous.';
      });
      return;
    }

    final res = await PrestationsController.instance.getPrestationById(
      token,
      id,
    );
    if (!mounted) return;

    if (res.success == true && res.data is Map) {
      setState(() {
        _prestation = Prestation.fromJson(
          Map<String, dynamic>.from(res.data as Map),
        );
        _loading = false;
        _error = null;
      });
      return;
    }

    setState(() {
      _loading = false;
      _error = res.message?.toString().trim().isNotEmpty == true
          ? res.message.toString()
          : 'Prestation introuvable pour le paiement.';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_prestation != null) {
      return PaiementRecapPage(prestation: _prestation!);
    }
    if (_loading) {
      return const Scaffold(
        backgroundColor: Color(0xFFF5F6FA),
        body: AppLoadingView(messageKey: 'common_loading_demande'),
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error ?? 'Prestation introuvable pour le paiement.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Utilities().colorBlueDark,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _error = null;
                  });
                  unawaited(_load());
                },
                child: const Text('Réessayer'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
