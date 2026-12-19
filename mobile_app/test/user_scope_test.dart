import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/core/services/user_scope.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('keys are scoped per uid and anon never collides', () {
    expect(UserScope.key('pomodoro_stats', 'a'), 'pomodoro_stats_a');
    expect(UserScope.key('pomodoro_stats', 'b'), 'pomodoro_stats_b');
    expect(UserScope.key('pomodoro_stats', null), 'pomodoro_stats_anon');
  });

  test('legacy data is claimed once by first account only', () async {
    SharedPreferences.setMockInitialValues({'pomodoro_stats': 'legacy'});
    final prefs = await SharedPreferences.getInstance();
    expect(await UserScope.readMigrating(prefs, 'pomodoro_stats', 'a'),
        'legacy');
    expect(prefs.getString('pomodoro_stats'), isNull);
    expect(await UserScope.readMigrating(prefs, 'pomodoro_stats', 'b'),
        isNull);
    expect(await UserScope.readMigrating(prefs, 'pomodoro_stats', 'a'),
        'legacy');
  });
}
