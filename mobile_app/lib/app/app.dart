import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import '../core/platform.dart';
import '../core/services/outbox.dart';
import '../features/announcements/announcements_provider.dart';
import '../features/chatbot/chatbot_provider.dart';
import '../features/clubs/clubs_provider.dart';
import '../features/cours/cours_provider.dart';
import '../features/ftouri/ftouri_provider.dart';
import '../features/grades/grades_provider.dart';
import '../features/notifications/notifications_provider.dart';
import '../features/professor/prof_data.dart';
import '../features/reminders/reminders_provider.dart';
import '../features/rooms/rooms_provider.dart';
import '../features/support/support_provider.dart';
import '../features/attendance/presence_provider.dart';
import '../features/auth/auth_provider.dart';
import '../features/exams/exams_provider.dart';
import '../features/pomodoro/pomodoro_provider.dart';
import '../features/pomodoro/desktop_player.dart';
import '../features/timetable/timetable_provider.dart';
import '../features/widgets/home_widgets.dart';
import '../l10n/app_localizations.dart';
import 'desktop_sidebar.dart';
import 'router.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/theme_provider.dart';
import '../core/widgets/app_animations.dart';

class MonCampusApp extends ConsumerStatefulWidget {
  const MonCampusApp({super.key});

  @override
  ConsumerState<MonCampusApp> createState() => _MonCampusAppState();
}

class _MonCampusAppState extends ConsumerState<MonCampusApp>
    with WidgetsBindingObserver {
  StreamSubscription<Uri?>? _widgetClicks;
  Timer? _syncDebounce;
  Timer? _inboxPoll;
  String? _pendingWidgetRoute;
  bool _splashDone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!isDesktop) {
      // Focus widget button (background isolate) + widget taps.
      HomeWidget.registerInteractivityCallback(homeWidgetBackgroundCallback);
      _widgetClicks = HomeWidget.widgetClicked.listen(_openWidgetRoute);
      HomeWidget.initiallyLaunchedFromHomeWidget().then(_openWidgetRoute);
    } else {
      // No FCM on Linux: light inbox polling while the app is open
      // (plus refresh on resume / opening the inbox).
      _inboxPoll = Timer.periodic(const Duration(seconds: 60), (_) {
        if (ref.read(authProvider).isAuthenticated) {
          ref.read(notificationsProvider.notifier).refresh();
        }
      });
    }
    // Keep the home-screen snapshot in step with the data. Debounced
    // so a burst of provider updates writes once.
    String? lastUid;
    ref.listenManual(authProvider, (_, next) {
      // Account switch (or logout): every personal provider is
      // recreated so the previous account's data can never render
      // for the new one, even briefly.
      final uid = next.profile?.uid;
      if (uid != lastUid) {
        lastUid = uid;
        {
          // Also on first restore: some providers (timetable/presence
          // listened to below) are created before the profile arrives
          // and would otherwise stay empty for the whole session.
          for (final provider in [
            timetableProvider,
            presenceProvider,
            examsProvider,
            announcementsProvider,
            clubsProvider,
            publicationsProvider,
            ftouriProvider,
            gradesProvider,
            notificationsProvider,
            remindersProvider,
            freeRoomsProvider,
            supportProvider,
            chatbotProvider,
            profDataProvider,
            pomodoroProvider,
            outboxProvider,
          ]) {
            ref.invalidate(provider);
          }
          ref.invalidate(coursProvider);
        }
      }
      _scheduleSync();
      if (next.profile != null && _pendingWidgetRoute != null) {
        final route = _pendingWidgetRoute!;
        _pendingWidgetRoute = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) ref.read(routerProvider).push(route);
        });
      }
    });
    ref.listenManual(timetableProvider, (_, __) => _scheduleSync());
    ref.listenManual(presenceProvider, (_, __) => _scheduleSync());
    ref.listenManual(examsProvider, (_, __) => _scheduleSync());
    ref.listenManual(localeProvider, (_, __) => _scheduleSync());
  }

  void _openWidgetRoute(Uri? uri) {
    if (uri == null) return;
    final route = widgetRoute(uri);
    if (ref.read(authProvider).profile == null) {
      // Cold start: auth is still restoring, wait for the profile.
      _pendingWidgetRoute = route;
      return;
    }
    ref.read(routerProvider).push(route);
  }

  void _scheduleSync() {
    _syncDebounce?.cancel();
    _syncDebounce = Timer(const Duration(milliseconds: 400), _syncWidgets);
  }

  void _syncWidgets() {
    final profile = ref.read(authProvider).profile;
    // A null profile here is usually auth still restoring on cold
    // start; wiping then would blank the widgets. Explicit logout
    // clears the snapshot in AuthNotifier.signOut.
    if (profile == null) return;
    if (profile.role == 'club_admin') return;
    if (profile.role == 'professor') {
      // Student home-screen widgets must not show under a professor
      // login: clear any previous student snapshot once.
      HomeWidgets.clear();
      return;
    }
    final isAr = ref.read(localeProvider).languageCode == 'ar';
    final timetable = ref.read(timetableProvider);
    if (!timetable.loading) {
      HomeWidgets.syncTimetable(
        entries: timetable.entries,
        cancellations: timetable.cancellations,
        presenceByOccurrence: ref.read(presenceProvider).presence.byOccurrence,
        isAr: isAr,
      );
    }
    final exams = ref.read(examsProvider);
    if (!exams.loading) {
      HomeWidgets.syncExams(exams: exams.exams, isAr: isAr);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // The Focus widget may have toggled the timer while we were away.
      ref.read(pomodoroProvider.notifier).reloadEngineFromPrefs();
      _scheduleSync();
      if (isDesktop && ref.read(authProvider).isAuthenticated) {
        ref.read(notificationsProvider.notifier).refresh();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _widgetClicks?.cancel();
    _syncDebounce?.cancel();
    _inboxPoll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final isAuthenticated = ref.watch(authProvider).isAuthenticated;
    final hidePlayer = ref.watch(authProvider).profile?.role == 'club_admin';

    return Stack(
      alignment: Alignment.topLeft,
      children: [
        RepaintBoundary(
          key: ThemeReveal.boundaryKey,
          child: MaterialApp.router(
            title: 'Mon Campus',
            debugShowCheckedModeBanner: false,
            locale: locale,
            supportedLocales: const [
              Locale('fr'),
              Locale('ar'),
            ],
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: themeMode,
            routerConfig: router,
            // Desktop layout: sidebar at >= 820px wide (role navigation,
            // profile + logout at the bottom), mobile layout below.
            // Content keeps a readable max width on wide windows.
            builder: (context, child) {
              if (child == null) return const SizedBox.shrink();
              if (!isAuthenticated) return child;
              return LayoutBuilder(
                builder: (context, constraints) {
                  return ListenableBuilder(
                    listenable: router.routerDelegate,
                    builder: (context, _) {
                      final path =
                          router.routerDelegate.currentConfiguration.uri.path;
                      if (path == '/login' || path == '/register') return child;
                      // Hybrid player: full bar only inside Focus
                      // (embedded shell / phone card), floating
                      // bubble on every other page, phone + desktop.
                      if (constraints.maxWidth < 820) {
                        return DesktopPlayerShell(
                          currentPath: path,
                          hideOnPomodoro: true,
                          hidePlayer: hidePlayer,
                          // push (not go): go() replaced the whole stack, so
                          // the Focus back arrow had nothing to pop.
                          onOpenFocus: () => router.push('/pomodoro'),
                          child: child,
                        );
                      }
                      return ColoredBox(
                        color: Theme.of(context).scaffoldBackgroundColor,
                        child: DesktopPlayerShell(
                          currentPath: path,
                          hideOnPomodoro: true,
                          hidePlayer: hidePlayer,
                          onOpenFocus: () => router.push('/pomodoro'),
                          child: Row(
                            children: [
                              // Material: the sidebar sits outside the Navigator,
                              // without it text inherits the debug underline style.
                              Material(
                                type: MaterialType.transparency,
                                child: DesktopSidebar(
                                  currentPath: path,
                                  router: router,
                                ),
                              ),
                              Expanded(
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 1600),
                                    child: child,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
        if (!_splashDone)
          Positioned.fill(
            child: SplashOverlay(
              onDone: () {
                if (mounted) setState(() => _splashDone = true);
              },
            ),
          ),
      ],
    );
  }
}
