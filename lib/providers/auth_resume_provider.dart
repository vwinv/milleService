import 'package:flutter/material.dart';
import 'package:milleservices/router/route_extras.dart';
import 'package:milleservices/services/send_client_demande.dart';

/// Mémorise où envoyer l'utilisateur après connexion / inscription (parcours interrompu).
class AuthResumeProvider extends ChangeNotifier {
  ConfirmPrestationExtra? _confirmPrestation;

  bool get hasIntent => _confirmPrestation != null;

  void setConfirmPrestation(ConfirmPrestationExtra extra) {
    _confirmPrestation = extra;
    notifyListeners();
  }

  void clear() {
    if (_confirmPrestation == null) return;
    _confirmPrestation = null;
    notifyListeners();
  }

  /// Envoie la demande en attente puis ouvre le suivi.
  Future<bool> navigateAfterAuth(BuildContext context) async {
    final extra = _confirmPrestation;
    if (extra == null) return false;
    _confirmPrestation = null;
    notifyListeners();
    await sendClientDemande(context, extra);
    return true;
  }
}
