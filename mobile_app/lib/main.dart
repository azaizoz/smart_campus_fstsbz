import 'dart:io' show Directory, File, Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'app/app.dart';
import 'core/config/app_config.dart';
import 'core/platform.dart';
import 'features/pomodoro/music_audio_handler.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Desktop deep link: `mon_campus /timetable` opens that screen.
  for (final arg in args) {
    if (arg.startsWith('/')) {
      AppConfig.initialRouteOverride = arg;
      break;
    }
  }

  // Weak-phone guard: cap decoded-image memory (club covers are
  // data URLs, album art comes from MediaStore). Default cache can
  // grow to 100MB+, which pushes low-RAM phones to kill the app.
  PaintingBinding.instance.imageCache.maximumSize = 200;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 50 << 20;

  if (isDesktop) {
    // Linux desktop: Firebase has no official Linux implementation.
    // Auth goes through the Identity Toolkit REST API (see
    // AuthService), notifications use the in-app inbox, and
    // just_audio runs on libmpv via just_audio_media_kit.
    try {
      // Prefer the libmpv bundled next to the executable (package_linux.sh
      // ships it in lib/): Fedora does not install libmpv by default, and
      // media_kit_libs_linux bundles nothing, so without this music and
      // YouTube silently fail on a stock Fedora.
      // mpv file cache dir must exist/writable (mkv cache error).
      try {
        final cacheHome = Platform.environment['XDG_CACHE_HOME'] ??
            '${Platform.environment['HOME'] ?? '.'}/.cache/mon-campus';
        Directory('$cacheHome/mpv').createSync(recursive: true);
      } catch (_) {}
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final bundledMpv = File('$exeDir/lib/libmpv.so.2');
      JustAudioMediaKit.bufferSize = 4 * 1024 * 1024;
      JustAudioMediaKit.ensureInitialized(
        linux: isLinuxDesktop,
        windows: isWindowsDesktop,
        libmpv: bundledMpv.existsSync() ? bundledMpv.path : null,
      );
    } catch (_) {
      // libmpv missing (Fedora: sudo dnf install mpv-libs). Never
      // block startup for music: timer/inbox/etc. keep working.
      linuxAudioAvailable = false;
    }
    runApp(const ProviderScope(child: MonCampusApp()));
    return;
  }

  // Android media session for local music: notification and
  // lock-screen play/pause/next/previous + background playback.
  // Failure only loses the notification, never blocks startup.
  await initMusicAudioHandler();

  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: AppConfig.firebaseApiKey,
      appId: AppConfig.firebaseAppId,
      messagingSenderId: AppConfig.firebaseMessagingSenderId,
      projectId: AppConfig.firebaseProjectId,
    ),
  );

  if (AppConfig.useEmulator) {
    await FirebaseAuth.instance.setSettings(
      appVerificationDisabledForTesting: true,
    );
    await FirebaseAuth.instance.useAuthEmulator(
      AppConfig.emulatorHost,
      AppConfig.authEmulatorPort,
    );
    FirebaseFirestore.instance.useFirestoreEmulator(
      AppConfig.emulatorHost,
      AppConfig.firestoreEmulatorPort,
    );
  }

  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
  );

  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
  runApp(const ProviderScope(child: MonCampusApp()));
}
