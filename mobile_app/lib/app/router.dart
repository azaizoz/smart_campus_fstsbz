import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/contracts/models.dart';
import '../features/attendance/qr_generator_screen.dart';
import '../features/attendance/qr_scanner_screen.dart';
import '../features/auth/auth_provider.dart';
import '../features/auth/login_screen.dart';
import '../features/grades/grades_screen.dart';
import '../features/matieres/matieres_screen.dart';
import '../features/matieres/matiere_detail_screen.dart';
import '../features/ftouri/ftouri_screen.dart';
import '../features/announcements/announcements_screen.dart';
import '../features/chatbot/chatbot_screen.dart';
import '../features/reminders/reminders_screen.dart';
import '../features/rooms/rooms_free_screen.dart';
import '../features/support/support_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/exams/exams_screen.dart';
import '../features/clubs/clubs_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/auth/register_screen.dart';
import '../features/outbox/outbox_screen.dart';
import '../features/timetable/timetable_screen.dart';
import '../features/home/home_screen.dart';
import '../features/plus/plus_screen.dart';
import '../features/plus/settings_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final authState = ref.watch(authProvider);

  return GoRouter(
    initialLocation: '/accueil',
    redirect: (context, state) {
      final loggingIn = state.matchedLocation == '/login' || state.matchedLocation == '/register';
      if (!authState.isAuthenticated) {
        return loggingIn ? null : '/login';
      }
      if (loggingIn) {
        return '/accueil';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/accueil',
        builder: (context, state) => const AccueilScreen(),
      ),
      GoRoute(
        path: '/timetable',
        builder: (context, state) => const TimetableScreen(),
      ),
      GoRoute(
        path: '/grades',
        builder: (context, state) => const GradesScreen(),
      ),
      GoRoute(
        path: '/matieres',
        builder: (context, state) => const MatieresScreen(),
      ),
      GoRoute(
        path: '/matieres/:courseId',
        builder: (context, state) => MatiereDetailScreen(
          courseId: state.pathParameters['courseId'] ?? '',
        ),
      ),
      GoRoute(
        path: '/ftouri',
        builder: (context, state) => const FtouriScreen(),
      ),
      GoRoute(
        path: '/announcements',
        builder: (context, state) => const AnnouncementsScreen(),
      ),
      GoRoute(
        path: '/rooms/free',
        builder: (context, state) => const RoomsFreeScreen(),
      ),
      GoRoute(
        path: '/chatbot',
        builder: (context, state) => const ChatbotScreen(),
      ),
      GoRoute(
        path: '/reminders',
        builder: (context, state) => const RemindersScreen(),
      ),
      GoRoute(
        path: '/support',
        builder: (context, state) => const SupportScreen(),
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
        builder: (context, state) => const ClubsScreen(),
      ),
      GoRoute(
        path: '/outbox',
        builder: (context, state) => const OutboxScreen(),
      ),
      GoRoute(
        path: '/plus',
        builder: (context, state) => const PlusScreen(),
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
});
