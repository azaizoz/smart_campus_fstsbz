// Smoke test: app theme builds in light and dark with the
// Mon Campus palette.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/core/theme/app_theme.dart';

void main() {
  testWidgets('theme renders a scaffold', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: const Scaffold(body: Center(child: Text('Mon Campus'))),
      ),
    );
    expect(find.text('Mon Campus'), findsOneWidget);
  });
}
