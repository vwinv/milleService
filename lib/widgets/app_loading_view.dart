import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:milleservices/services/utilities.dart';

/// Indicateur de chargement centré (listes / détails en attente d’API).
class AppLoadingView extends StatelessWidget {
  const AppLoadingView({
    super.key,
    this.messageKey,
    this.message,
    this.compact = false,
  });

  /// Clé i18n (ex. `common_loading_requests`).
  final String? messageKey;
  final String? message;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final navy = Utilities().colorBlueDark;
    final label = message ?? (messageKey ?? 'common_loading').tr();
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: compact ? 24 : 48, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: compact ? 28 : 36,
              height: compact ? 28 : 36,
              child: CircularProgressIndicator(
                strokeWidth: 2.8,
                color: navy,
              ),
            ),
            SizedBox(height: compact ? 12 : 16),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: navy,
                fontSize: compact ? 13 : 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
