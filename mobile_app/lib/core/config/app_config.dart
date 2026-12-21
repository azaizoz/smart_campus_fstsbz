class AppConfig {
  static const String firebaseProjectId = 'mon-compus';

  static const bool useEmulator = bool.fromEnvironment(
    'USE_EMULATOR',
    defaultValue: true,
  );

  // Android Emulator maps host localhost to 10.0.2.2
  static const String emulatorHost = String.fromEnvironment(
    'EMULATOR_HOST',
    defaultValue: '10.0.2.2',
  );

  static const int authEmulatorPort = 9099;
  static const int firestoreEmulatorPort = 8080;

  /// First screen: `mon_campus /timetable` on desktop, or the
  /// INITIAL_ROUTE dart-define, else Accueil.
  static String initialRouteOverride = '';
  static String get initialRoute => initialRouteOverride.isNotEmpty
      ? initialRouteOverride
      : const String.fromEnvironment(
          'INITIAL_ROUTE',
          defaultValue: '/accueil',
        );

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:4001/api',
  );

  // Real Firebase client keys (production APK). Defaults are the local
  // emulator demo values; override with --dart-define for a release build.
  static const String firebaseApiKey = String.fromEnvironment(
    'FIREBASE_API_KEY',
    defaultValue: 'demo-api-key-local-emulator',
  );

  static const String firebaseAppId = String.fromEnvironment(
    'FIREBASE_APP_ID',
    defaultValue: '1:000000000000:android:moncampuslocal',
  );

  static const String firebaseMessagingSenderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
    defaultValue: '000000000000',
  );
}
