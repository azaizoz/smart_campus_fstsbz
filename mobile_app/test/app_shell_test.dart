import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mon_campus/app/app_shell.dart';
import 'package:mon_campus/core/widgets/app_bottom_nav.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Page extends StatefulWidget {
  const _Page(this.name);
  final String name;
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  int taps = 0;
  @override
  Widget build(BuildContext context) {
    return ListView(
      key: Key('list-${widget.name}'),
      children: [
        TextButton(
          key: Key('btn-${widget.name}'),
          onPressed: () => setState(() => taps++),
          child: Text('${widget.name}:$taps'),
        ),
        for (var i = 0; i < 40; i++) SizedBox(height: 60, child: Text('row$i')),
      ],
    );
  }
}

void main() {
  testWidgets('shell: bar built once, page state + scroll survive tabs',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/accueil',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) =>
              AppShell(navigationShell: shell),
          branches: [
            for (final path in ['/accueil', '/timetable', '/matieres', '/plus'])
              StatefulShellBranch(routes: [
                GoRoute(
                  path: path,
                  builder: (context, state) => _Page(path),
                ),
              ]),
          ],
        ),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();

    final barElement = tester.element(find.byType(AppBottomNav));
    // Interact + scroll on Accueil.
    await tester.tap(find.byKey(const Key('btn-/accueil')));
    await tester.pump();
    expect(find.text('/accueil:1'), findsOneWidget);
    await tester.drag(
        find.byKey(const Key('list-/accueil')), const Offset(0, -300));
    await tester.pumpAndSettle();
    final scrollBefore = tester
        .state<ScrollableState>(find
            .descendant(
                of: find.byKey(const Key('list-/accueil')),
                matching: find.byType(Scrollable))
            .first)
        .position
        .pixels;
    expect(scrollBefore, greaterThan(0));

    // Switch to Emploi, then back: same bar element, state kept.
    await tester.tap(find.text('Emploi'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('btn-/timetable')), findsOneWidget);
    expect(identical(tester.element(find.byType(AppBottomNav)), barElement),
        isTrue);
    await tester.tap(find.text('Accueil'));
    await tester.pumpAndSettle();
    expect(identical(tester.element(find.byType(AppBottomNav)), barElement),
        isTrue);
    final scrollAfter = tester
        .state<ScrollableState>(find
            .descendant(
                of: find.byKey(const Key('list-/accueil')),
                matching: find.byType(Scrollable))
            .first)
        .position
        .pixels;
    expect(scrollAfter, scrollBefore);
    // Scroll back to top: the tap counter survived too.
    await tester.drag(
        find.byKey(const Key('list-/accueil')), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(find.text('/accueil:1'), findsOneWidget);
    // Let the auth session-restore timeout (secret-tool, 5s) fire
    // so no timer is left pending at teardown.
    await tester.pump(const Duration(seconds: 6));
  });
}
