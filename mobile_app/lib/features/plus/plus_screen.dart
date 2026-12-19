import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_bottom_nav.dart';
import '../../core/widgets/v3_widgets.dart';
import '../account/account_sheet.dart';
import '../auth/auth_provider.dart';

/// Écran Plus Design V3 (6e onglet de la barre glass) : carte profil
/// et menu complet — notifications, examens/rappels, ma présence,
/// Ftouri, annonces, assistant IA, support, widget écran d'accueil,
/// actions en attente, profil, paramètres/thèmes, déconnexion.
/// Même contenu que la feuille avatar de l'Accueil ([AccountMenu]).
class PlusScreen extends ConsumerWidget {
  const PlusScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final tokens = McTokens.of(context);
    return Scaffold(
      extendBody: true,
      bottomNavigationBar: const AppBottomNav(current: AppTab.plus),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
              child: BlurFade(
                index: 0,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAr ? 'المزيد' : 'Plus',
                      style: TextStyle(
                        color: tokens.text,
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isAr
                          ? 'حسابك وكل خدمات Mon Campus'
                          : 'Ton compte et tous les services Mon Campus',
                      style: TextStyle(color: tokens.muted, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
            ),
            const Expanded(
              child: BlurFade(
                index: 1,
                child: AccountMenu(embedded: true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
