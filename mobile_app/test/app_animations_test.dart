import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/core/widgets/app_animations.dart';

Widget wrap(Widget child, {bool reduced = false}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  testWidgets('FadeSlideIn settles fully visible', (tester) async {
    await tester.pumpWidget(
      wrap(const FadeSlideIn(index: 2, child: Text('card'))),
    );
    await tester.pumpAndSettle();
    final opacity = tester.widget<Opacity>(find.byType(Opacity).first);
    expect(opacity.opacity, 1);
    expect(find.text('card'), findsOneWidget);
  });

  testWidgets('FadeSlideIn index >= 6 is instant (no stagger tail)',
      (tester) async {
    await tester.pumpWidget(
      wrap(const FadeSlideIn(index: 9, child: Text('late'))),
    );
    expect(find.byType(Opacity), findsNothing);
    expect(find.text('late'), findsOneWidget);
  });

  testWidgets('reduced motion: FadeSlideIn and expand are instant',
      (tester) async {
    await tester.pumpWidget(
      wrap(
        const Column(
          children: [
            FadeSlideIn(child: Text('a')),
            AnimatedExpand(expanded: false, child: Text('hidden')),
            AnimatedExpand(expanded: true, child: Text('shown')),
          ],
        ),
        reduced: true,
      ),
    );
    expect(find.text('a'), findsOneWidget);
    expect(find.text('hidden'), findsNothing);
    expect(find.text('shown'), findsOneWidget);
  });

  testWidgets('ShimmerList renders skeleton cards', (tester) async {
    await tester.pumpWidget(wrap(const ShimmerList(count: 3)));
    expect(find.byType(ShimmerList), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    // Dispose cleanly (controller cancelled with the widget).
    await tester.pumpWidget(wrap(const SizedBox()));
  });

  testWidgets('TickerNumber counts to the final value', (tester) async {
    await tester.pumpWidget(wrap(const TickerNumber(value: 13.5)));
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text('13.50'), findsOneWidget);
  });

  testWidgets('AnimatedProgress reaches its value', (tester) async {
    await tester.pumpWidget(
      wrap(
        const AnimatedProgress(
          value: 0.8,
          color: Colors.teal,
          backgroundColor: Colors.grey,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 800));
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, closeTo(0.8, 0.001));
  });

  testWidgets('toast slides in and dismisses itself', (tester) async {
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showAppToast(context, 'Mrigla'),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Mrigla'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 3000));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Mrigla'), findsNothing);
  });

  testWidgets('splash logo-line completes and calls onDone', (tester) async {
    var done = false;
    await tester.pumpWidget(
      MaterialApp(home: SplashOverlay(onDone: () => done = true)),
    );
    expect(find.text('Mon Campus'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 800));
    expect(done, isTrue);
  });
}
