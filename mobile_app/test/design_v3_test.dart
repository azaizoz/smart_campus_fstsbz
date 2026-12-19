// Design V3: five primary themes, tokens, glass components, splash.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/core/theme/app_theme.dart';
import 'package:mon_campus/core/theme/theme_provider.dart';
import 'package:mon_campus/core/widgets/mc_splash.dart';
import 'package:mon_campus/core/widgets/v3_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('five primary themes match the preview palettes', () {
    expect(PrimaryTheme.values.length, 5);
    expect(PrimaryTheme.royal.primary, const Color(0xFF2563EB));
    expect(PrimaryTheme.emerald.primary, const Color(0xFF0F766E));
    expect(PrimaryTheme.crimson.primary, const Color(0xFFBE123C));
    expect(PrimaryTheme.orange.primary, const Color(0xFFC2410C));
    expect(PrimaryTheme.violet.primary, const Color(0xFF7C3AED));
    // Mint accent everywhere except burnt orange (teal, no clash).
    expect(PrimaryTheme.royal.accent, const Color(0xFF0E9F7A));
    expect(PrimaryTheme.orange.accent, const Color(0xFF0F766E));
    expect(PrimaryTheme.fromId('violet'), PrimaryTheme.violet);
    expect(PrimaryTheme.fromId(null), PrimaryTheme.royal);
    expect(PrimaryTheme.fromId('unknown'), PrimaryTheme.royal);
  });

  test('legacy colour aliases follow the chosen theme', () {
    AppColors.apply(PrimaryTheme.crimson);
    expect(AppColors.teal, PrimaryTheme.crimson.primary);
    expect(AppColors.tealLight, PrimaryTheme.crimson.noir);
    expect(AppColors.lime, PrimaryTheme.crimson.accent);
    AppColors.apply(PrimaryTheme.royal);
  });

  test('dark theme is noir, light is porcelain', () {
    expect(AppTheme.darkFor(PrimaryTheme.royal).scaffoldBackgroundColor,
        const Color(0xFF000000));
    expect(AppTheme.lightFor(PrimaryTheme.royal).scaffoldBackgroundColor,
        const Color(0xFFF7F7F8));
    expect(AppTheme.darkFor(PrimaryTheme.violet).colorScheme.primary,
        PrimaryTheme.violet.noir);
  });

  test('primary theme persists per account and per device', () async {
    SharedPreferences.setMockInitialValues({});
    final notifier = PrimaryThemeNotifier();
    await notifier.loadForUser('user-a');
    await notifier.set(PrimaryTheme.violet);
    expect(notifier.state, PrimaryTheme.violet);

    await notifier.loadForUser('user-b');
    // Device fallback carries the last choice until B picks their own.
    expect(notifier.state, PrimaryTheme.violet);
    await notifier.set(PrimaryTheme.emerald);

    await notifier.loadForUser('user-a');
    expect(notifier.state, PrimaryTheme.violet);
    await notifier.loadForUser('user-b');
    expect(notifier.state, PrimaryTheme.emerald);
  });

  testWidgets('glass tile, duotone icon, QR mark and BlurFade render',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightFor(PrimaryTheme.royal),
        home: const Scaffold(
          body: Column(
            children: [
              GlassIconTile(
                filled: Icons.home_rounded,
                outlined: Icons.home_outlined,
              ),
              QrMark(),
              BlurFade(index: 1, child: Text('Campus OS')),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Campus OS'), findsOneWidget);
    expect(find.byType(GlassIconTile), findsOneWidget);
    expect(find.byType(QrMark), findsOneWidget);
  });

  testWidgets('MC splash draws then reveals', (tester) async {
    var done = false;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.lightFor(PrimaryTheme.royal),
          home: McSplash(onDone: () => done = true),
        ),
      ),
    );
    expect(find.text('Mon Campus'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 520));
    await tester.pump(const Duration(milliseconds: 300));
    expect(done, isTrue);
  });
}
