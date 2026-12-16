import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

/// Shown when a list fails to load (no connection, server down...).
/// Only a short friendly message + a retry button — never the raw
/// technical exception text (e.g. ClientException / SocketException).
class LoadErrorView extends StatelessWidget {
  const LoadErrorView({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.wifi_off_outlined,
              size: 48,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              isAr
                  ? 'تعذّر تحميل البيانات، تحقّق من الاتصال بالإنترنت'
                  : 'Impossible de charger les données, vérifie ta connexion',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onRetry,
              child: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
  }
}
