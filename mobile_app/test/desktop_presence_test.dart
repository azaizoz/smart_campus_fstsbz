import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/core/services/api_client.dart';
import 'package:mon_campus/core/services/connectivity_service.dart';
import 'package:mon_campus/features/attendance/presence_provider.dart';
import 'package:mon_campus/features/attendance/presence_screen.dart';
import 'package:mon_campus/features/auth/auth_provider.dart';
import 'package:mon_campus/l10n/app_localizations.dart';

class _FakePresenceNotifier extends PresenceNotifier {
  _FakePresenceNotifier(super.ref, this._fixed);

  final PresenceState _fixed;
  int loads = 0;

  @override
  Future<void> loadPresence() async {
    loads++;
    state = _fixed;
  }
}

class _FakeApiClient extends ApiClient {
  String? lastPath;
  Map<String, dynamic>? lastBody;

  @override
  Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body,
      {Duration timeout = const Duration(seconds: 10)}) async {
    lastPath = path;
    lastBody = body;
    return {
      'result': 'ok',
      'session': {'courseTitleFr': 'Algorithmique', 'courseCode': 'ALGO'},
    };
  }
}

const _presence = MyPresence(
  present: 8,
  absent: 2,
  rate: 80,
  courses: [
    PresenceCourse(
      courseId: 'c1',
      courseCode: 'ALGO',
      courseName: 'Algorithmique',
      courseNameAr: 'خوارزميات',
      present: 8,
      absent: 2,
      rate: 80,
      lastDate: '2026-12-20',
      lastStatus: 'present',
    ),
  ],
  recent: [
    PresenceRecent(
      date: '2026-12-20',
      courseName: 'Algorithmique',
      courseNameAr: 'خوارزميات',
      status: 'present',
    ),
  ],
);

Future<_FakePresenceNotifier> _pump(
  WidgetTester tester, {
  required Size size,
  PresenceState state = const PresenceState(presence: _presence),
  _FakeApiClient? api,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late _FakePresenceNotifier notifier;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        presenceProvider.overrideWith((ref) {
          notifier = _FakePresenceNotifier(ref, state);
          return notifier;
        }),
        connectivityProvider.overrideWith((ref) => _OnlineNotifier()),
        if (api != null) apiClientProvider.overrideWithValue(api),
      ],
      child: const MaterialApp(
        locale: Locale('fr'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: DesktopPresenceScreen(),
      ),
    ),
  );
  await tester.pump();
  return notifier;
}

class _OnlineNotifier extends ConnectivityNotifier {
  @override
  bool get state => true;
}

void main() {
  testWidgets('desktop wide: code left, par matière centre, séances right',
      (tester) async {
    await _pump(tester, size: const Size(1600, 900));

    expect(find.text('Présence'), findsOneWidget);
    expect(find.text('Saisis le code de la séance'), findsOneWidget);
    expect(find.text('Valider ma présence'), findsOneWidget);
    expect(find.text('Par matière'), findsOneWidget);
    expect(find.text('Dernières séances'), findsOneWidget);
    expect(find.text('80% de présence ce semestre'), findsOneWidget);
    // No QR anywhere on the merged desktop page.
    expect(find.byIcon(Icons.qr_code_2_outlined), findsNothing);
    expect(find.textContaining('QR'), findsNothing);

    final codeX = tester.getTopLeft(find.byType(TextField)).dx;
    final matiereX = tester.getTopLeft(find.text('Par matière')).dx;
    final seancesX = tester.getTopLeft(find.text('Dernières séances')).dx;
    expect(codeX, lessThan(matiereX));
    expect(matiereX, lessThan(seancesX));
  });

  testWidgets('desktop narrow window: same merged page stacked',
      (tester) async {
    await _pump(tester, size: const Size(700, 900));
    expect(find.text('Saisis le code de la séance'), findsOneWidget);
    expect(find.text('Par matière'), findsOneWidget);
    expect(find.text('Dernières séances'), findsOneWidget);
  });

  testWidgets('validating a code posts the scan and refreshes the lists',
      (tester) async {
    final api = _FakeApiClient();
    final notifier = await _pump(tester, size: const Size(1600, 900), api: api);
    final loadsBefore = notifier.loads;

    await tester.enterText(find.byType(TextField), 'FACNA-123456');
    await tester.tap(find.text('Valider ma présence'));
    await tester.pumpAndSettle();

    expect(api.lastPath, '/attendance/scan');
    expect(api.lastBody, {'token': 'FACNA-123456'});
    expect(find.text('Présence validée'), findsOneWidget);
    expect(notifier.loads, greaterThan(loadsBefore));
  });

  testWidgets('lists failing to load keeps the code entry usable',
      (tester) async {
    await _pump(
      tester,
      size: const Size(1600, 900),
      state: const PresenceState(hasError: true),
    );
    expect(find.text('Saisis le code de la séance'), findsOneWidget);
    expect(find.text('Valider ma présence'), findsOneWidget);
    expect(
      find.text('Impossible de charger les données, vérifie ta connexion'),
      findsOneWidget,
    );
  });
}
