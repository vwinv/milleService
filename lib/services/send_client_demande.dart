import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/controllers/prestationsController.dart';
import 'package:milleservices/models/prestation.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/providers/userProvider.dart';
import 'package:milleservices/router/route_extras.dart';
import 'package:milleservices/services/utilities.dart';
import 'package:provider/provider.dart';

/// Envoie la demande puis ouvre le suivi. Retourne false si l'envoi a échoué.
Future<bool> sendClientDemande(
  BuildContext context,
  ConfirmPrestationExtra extra,
) async {
  final userProvider = context.read<UserProvider>();
  var token = userProvider.token;
  if (token == null || token.isEmpty) {
    Utilities().showMesage(context, 'error', 'details_need_login'.tr());
    return false;
  }

  final ids = extra.offrePrestationIds
      .map((id) => id.trim())
      .where((id) => id.isNotEmpty)
      .toList();
  final serviceId = extra.prestataireServiceId?.trim();
  if (serviceId == null || serviceId.isEmpty) {
    Utilities().showMesage(context, 'error', 'details_no_service'.tr());
    return false;
  }

  Future<dynamic> create(String authToken) {
    return PrestationsController.instance.createPrestation(
      token: authToken,
      prestataireId: extra.prestataire.id,
      prestataireServiceId: serviceId,
      offrePrestationIds: ids,
      typeDeTache: _resolvedType(extra, ids),
      adresse: extra.adresseParticulier,
      latitude: extra.latitude,
      longitude: extra.longitude,
    );
  }

  var result = await create(token);
  if (result.status == 401 && context.mounted) {
    await userProvider.refreshToken();
    final refreshed = userProvider.token;
    if (refreshed != null && refreshed.isNotEmpty && context.mounted) {
      token = refreshed;
      result = await create(token);
    }
  }
  if (!context.mounted) return false;

  if (result.success != true) {
    final isDuplicate = result.status == 409;
    Utilities().showMesage(
      context,
      'error',
      Utilities().userMessage(
        result.message,
        isDuplicate
            ? 'confirm_duplicate_prestation'.tr()
            : 'confirm_create_failed'.tr(),
      ),
    );
    return false;
  }

  final data = result.data;
  if (data is! Map) {
    Utilities().showMesage(context, 'error', 'confirm_invalid_response'.tr());
    return false;
  }
  final prestation = Prestation.fromJson(Map<String, dynamic>.from(data));
  Utilities().showMesage(context, 'success', 'Votre demande a été envoyée.');
  AppNavigation.goParticulierPrestation(context, prestation);
  return true;
}

String? _resolvedType(ConfirmPrestationExtra extra, List<String> ids) {
  final explicit = extra.typeDeTache?.trim();
  if (explicit != null && explicit.isNotEmpty) return explicit;
  return _typeDeTache(extra, ids);
}

String? _typeDeTache(ConfirmPrestationExtra extra, List<String> ids) {
  final selected = <String>[];
  for (final service in extra.prestataire.services) {
    if (service.prestataireServiceId != extra.prestataireServiceId) continue;
    for (final offre in service.prestations) {
      final label = offre.libelle.trim();
      if (ids.contains(offre.id) && label.isNotEmpty) selected.add(label);
    }
  }
  if (selected.isNotEmpty) return selected.join(', ');
  final libelle = extra.serviceLibelle?.trim();
  if (libelle == null || libelle.isEmpty) return null;
  return libelle;
}
