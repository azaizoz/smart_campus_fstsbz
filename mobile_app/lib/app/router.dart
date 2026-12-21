import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/config/app_config.dart';
import '../core/platform.dart';
import 'app_shell.dart';
import '../core/contracts/models.dart';
import '../features/attendance/qr_generator_screen.dart';
import '../features/attendance/qr_scanner_screen.dart';
import '../features/attendance/presence_screen.dart';
import '../features/auth/auth_provider.dart';
import '../features/auth/login_screen.dart';
import '../features/grades/grades_screen.dart';
import '../features/matieres/matieres_screen.dart';
import '../features/matieres/matiere_detail_screen.dart';
import '../features/ftouri/ftouri_screen.dart';
import '../features/announcements/announcements_screen.dart';
import '../features/chatbot/chatbot_provider.dart';
import '../features/chatbot/chatbot_screen.dart';
import '../features/cours/pdf_viewer_screen.dart';
import '../features/reminders/reminders_screen.dart';
import '../features/rooms/rooms_free_screen.dart';
import '../features/support/support_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/exams/exams_screen.dart';
import '../features/clubs/clubs_screen.dart';
import '../features/clubs/club_detail_screen.dart';
import '../features/clubs/club_edit_screen.dart';
import '../features/clubs/club_admin_plus_screen.dart';
import '../features/clubs/club_publish_screen.dart';
import '../features/clubs/club_publication_screen.dart';
import '../features/notifications/notification_router.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/auth/register_screen.dart';
import '../features/outbox/outbox_screen.dart';
import '../features/timetable/timetable_screen.dart';
import '../features/home/home_screen.dart';
import '../features/plus/plus_screen.dart';
import '../features/calculator/calculator_screen.dart';
import '../features/pomodoro/pomodoro_screen.dart';
import '../features/plus/settings_screen.dart';
import '../features/professor/prof_sheets.dart';
import '../features/professor/professor_screens.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final authState = ref.watch(authProvider);

  final router = GoRouter(
    initialLocation: AppConfig.initialRoute,
    redirect: (context, state) {
      final loggingIn = state.matchedLocation == '/login' ||
          state.matchedLocation == '/register';
      if (!authState.isAuthenticated) {
        return loggingIn ? null : '/login';
      }
      if (loggingIn) {
        return authState.profile?.role == 'club_admin' ? '/clubs' : '/accueil';
      }
      // A club_admin lives in a completely separate space: clubs list,
      // own club page/edit, own Plus page, settings, assistant.
      // Student screens (Accueil/Emploi/Notes/Ftouri/Plus étudiant…)
      // are unreachable for this role.
      final loc = state.matchedLocation;
      if (authState.profile?.role == 'club_admin') {
        final allowed = loc == '/clubs' ||
            loc.startsWith('/clubs/') ||
            loc == '/club-plus' ||
            loc == '/settings' ||
            loc == '/chatbot';
        if (!allowed) return loc == '/plus' ? '/club-plus' : '/clubs';
      } else if (loc == '/club-plus') {
        return '/plus';
      }
      // Desktop has no camera/QR: the scanner route lands on the
      // merged Présence page (code entry + lists). Android unchanged.
      if (isDesktop && loc == '/attendance/scan') return '/presence';
      // Professor space is separate too: no student Notes / Ma présence /
      // AI compagnon / student widgets; students cannot open prof pages.
      final role = authState.profile?.role;
      if (role == 'professor') {
        const blocked = [
          '/matieres',
          '/grades',
          '/presence',
          '/chatbot',
          '/reminders',
          '/support',
          '/attendance/scan',
          '/rooms/free',
        ];
        if (blocked.any((b) => loc == b || loc.startsWith('$b/'))) {
          return '/accueil';
        }
      } else if (role == 'student') {
        if (loc == '/classes' ||
            loc == '/mes-cours' ||
            loc.startsWith('/professeur')) {
          return '/accueil';
        }
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      // Persistent tab shell: Accueil · Emploi · Notes · Plus.
      // The bottom bar is built once (AppShell) and pages keep
      // their scroll/state in an IndexedStack on tab switches.
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/accueil',
                builder: (context, state) =>
                    ref.read(authProvider).profile?.role == 'professor'
                        ? const ProfHomeScreen()
                        : const AccueilScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/timetable',
                builder: (context, state) =>
                    ref.read(authProvider).profile?.role == 'professor'
                        ? ProfEmploiScreen(
                            initialDay: int.tryParse(
                                state.uri.queryParameters['day'] ?? ''),
                            initialTab:
                                state.uri.queryParameters['tab'] == 'devoirs'
                                    ? 1
                                    : 0,
                          )
                        : TimetableScreen(
                            initialDay: int.tryParse(
                                state.uri.queryParameters['day'] ?? ''),
                          ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/matieres',
                builder: (context, state) => const MatieresScreen(),
                routes: [
                  GoRoute(
                    path: ':courseId',
                    builder: (context, state) => MatiereDetailScreen(
                      courseId: state.pathParameters['courseId'] ?? '',
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/plus',
                builder: (context, state) =>
                    ref.read(authProvider).profile?.role == 'professor'
                        ? const ProfPlusScreen()
                        : const PlusScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/grades',
        builder: (context, state) => const GradesScreen(),
      ),
      GoRoute(
        path: '/ftouri',
        builder: (context, state) => const FtouriScreen(),
      ),
      GoRoute(
        path: '/announcements',
        builder: (context, state) => AnnouncementsScreen(
          highlightId: state.uri.queryParameters['id'],
        ),
      ),
      GoRoute(
        path: '/rooms/free',
        builder: (context, state) => const RoomsFreeScreen(),
      ),
      GoRoute(
        path: '/chatbot',
        builder: (context, state) => ChatbotScreen(
          scope: ChatScope(
            courseId: state.uri.queryParameters['courseId'],
            pdfId: state.uri.queryParameters['pdfId'],
            pdfTitle: state.uri.queryParameters['pdfTitle'],
            courseTitle: state.uri.queryParameters['courseTitle'],
          ),
        ),
      ),
      GoRoute(
        path: '/mes-cours',
        builder: (context, state) => const ProfCoursScreen(),
      ),
      GoRoute(
        path: '/classes',
        builder: (context, state) => ProfClassesScreen(
          initialEntryId: state.uri.queryParameters['entry'],
          initialDate: state.uri.queryParameters['date'],
        ),
      ),
      GoRoute(
        path: '/professeur/notes',
        builder: (context, state) => const ProfGradesScreen(),
      ),
      GoRoute(
        path: '/cours/view',
        builder: (context, state) {
          final extra = state.extra as Map<String, String>?;
          return PdfViewerScreen(
            filePath: extra?['path'] ?? '',
            title: extra?['title'] ?? 'Cours',
            heroId: extra?['id'] ?? '',
          );
        },
      ),
      GoRoute(
        path: '/reminders',
        builder: (context, state) => const RemindersScreen(),
      ),
      GoRoute(
        path: '/support',
        builder: (context, state) => SupportScreen(
          highlightTicketId: state.uri.queryParameters['ticketId'],
        ),
      ),
      GoRoute(
        path: '/profile',
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: '/exams',
        builder: (context, state) => const ExamsScreen(),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationsScreen(),
      ),
      GoRoute(
        path: '/clubs',
        builder: (context, state) => ClubsScreen(
          initialTab: state.uri.queryParameters['tab'] == 'actualites' ? 1 : 0,
        ),
      ),
      GoRoute(
        path: '/clubs/publications/:id',
        builder: (context, state) => ClubPublicationScreen(
          publicationId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: '/clubs/:id',
        builder: (context, state) =>
            ClubDetailScreen(clubId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: '/clubs/:id/publish',
        builder: (context, state) =>
            ClubPublishScreen(clubId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: '/clubs/:id/publish/:pubId',
        builder: (context, state) => ClubPublishScreen(
          clubId: state.pathParameters['id'] ?? '',
          publicationId: state.pathParameters['pubId'],
        ),
      ),
      GoRoute(
        path: '/clubs/:id/edit',
        builder: (context, state) =>
            ClubEditScreen(clubId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: '/outbox',
        builder: (context, state) => const OutboxScreen(),
      ),
      GoRoute(
        path: '/pomodoro',
        builder: (context, state) => PomodoroScreen(
          professorMode: ref.read(authProvider).profile?.role == 'professor',
          initialPage: state.uri.queryParameters['tab'] == 'musique' ? 1 : 0,
        ),
      ),
      GoRoute(
        path: '/club-plus',
        builder: (context, state) => const ClubAdminPlusScreen(),
      ),
      GoRoute(
        path: '/calculator',
        builder: (context, state) => const CalculatorScreen(),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/presence',
        builder: (context, state) => const PresenceScreen(),
      ),
      GoRoute(
        path: '/attendance/scan',
        builder: (context, state) => const QrScannerScreen(),
      ),
      GoRoute(
        path: '/attendance/generate',
        builder: (context, state) {
          final entry = state.extra as TimetableEntry?;
          if (entry == null) return const TimetableScreen();
          return QrGeneratorScreen(entry: entry);
        },
      ),
    ],
  );
  // Push taps navigate through here (queued until authenticated).
  notificationNavigator = (route) {
    if (authState.isAuthenticated) {
      router.push(route);
    } else {
      queueNotificationRoute(route);
    }
  };
  if (authState.isAuthenticated) {
    Future.microtask(flushPendingNotificationRoute);
  }
  return router;
});
