import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/widgets/app_bottom_nav.dart';
import '../features/auth/auth_provider.dart';
import '../features/professor/prof_theme.dart';

/// Persistent navigation shell for the four main tabs
/// (Accueil · Emploi · Notes · Plus).
///
/// The bottom bar is built ONCE here and only its active bubble
/// morphs on tab switches; the pages live in an IndexedStack
/// (StatefulShellRoute.indexedStack), so scroll position and page
/// state survive switching instead of every screen rebuilding its
/// own bar and restarting from the top. Screens pushed on top
/// (Pomodoro, Clubs, scanner…) still cover the bar as before.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _goBranch(int index) {
    navigationShell.goBranch(
      index,
      // Tapping the current tab returns to its root (e.g. Notes
      // detail -> Notes list), like a native tab bar.
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(authProvider).profile?.role;
    final index = navigationShell.currentIndex;
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: role == 'professor'
          ? ProfBottomNav(
              current: switch (index) {
                0 => ProfTab.accueil,
                1 => ProfTab.emploi,
                _ => ProfTab.plus,
              },
              onTab: (tab) => switch (tab) {
                ProfTab.accueil => _goBranch(0),
                ProfTab.emploi => _goBranch(1),
                ProfTab.plus => _goBranch(3),
                // Mes cours / Classes live outside the shell.
                ProfTab.cours => context.go('/mes-cours'),
                ProfTab.classes => context.go('/classes'),
              },
            )
          : AppBottomNav(
              current: AppTab.values[index],
              onTab: _goBranch,
            ),
    );
  }
}
