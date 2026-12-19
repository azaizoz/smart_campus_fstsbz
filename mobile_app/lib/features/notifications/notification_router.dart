/// Central deep-link routing for notifications.
///
/// Every notification — tapped in the in-app inbox or from an FCM push —
/// lands on the screen it talks about, like club publications already did.
/// Unknown / old notifications without ids fall back to a sensible screen,
/// never a dead tap.
library;

/// Set by the app router so push taps (which have no BuildContext) can
/// navigate. Null until the router is built; routes are queued meanwhile.
void Function(String route)? notificationNavigator;

String? _pendingRoute;

/// Queue a route until authenticated (push tap before login).
void queueNotificationRoute(String route) {
  _pendingRoute = route;
}

/// Navigate to [route] now, or queue it until the router exists
/// (app opened from a killed state by a push tap, before login).
void openNotificationRoute(String route) {
  final nav = notificationNavigator;
  if (nav == null) {
    _pendingRoute = route;
  } else {
    nav(route);
  }
}

/// Called by the router once it is ready (and after authentication).
void flushPendingNotificationRoute() {
  final route = _pendingRoute;
  if (route != null && notificationNavigator != null) {
    _pendingRoute = null;
    notificationNavigator!(route);
  }
}

String? _id(Map<String, dynamic> data, String key) {
  final v = data[key]?.toString().trim();
  return (v == null || v.isEmpty) ? null : v;
}

/// Weekday (1=Mon..6=Sat) for the Emploi day selector, from an explicit
/// dayOfWeek or an ISO date. Sunday maps to Monday (selector has no Sun).
int? _emploiDay(Map<String, dynamic> data) {
  final raw = int.tryParse(_id(data, 'dayOfWeek') ?? '');
  if (raw != null && raw >= 1 && raw <= 7) return raw > 6 ? 1 : raw;
  final date = DateTime.tryParse(_id(data, 'date') ?? '');
  if (date != null) return date.weekday > 6 ? 1 : date.weekday;
  return null;
}

/// The destination route for a notification [type] + [data] payload.
/// Always returns a route — there is no dead tap.
String notificationRoute(String type, Map<String, dynamic> data) {
  switch (type) {
    case 'club_publication':
      final pubId = _id(data, 'publicationId');
      if (pubId != null) return '/clubs/publications/$pubId';
      final clubId = _id(data, 'clubId');
      if (clubId != null) return '/clubs/$clubId';
      return '/clubs?tab=actualites';
    case 'cours_published':
      // The matière page holds the Cours section with this PDF.
      final courseId = _id(data, 'courseId');
      if (courseId != null) return '/matieres/$courseId';
      return '/matieres';
    case 'grade_published':
      final courseId = _id(data, 'courseId');
      if (courseId != null) return '/matieres/$courseId';
      return '/matieres';
    case 'cancellation':
    case 'class_restored':
    case 'slot_added':
      final day = _emploiDay(data);
      return day != null ? '/timetable?day=$day' : '/timetable';
    case 'exam_created':
      return '/exams';
    case 'announcement':
      final id = _id(data, 'announcementId');
      return id != null ? '/announcements?id=$id' : '/announcements';
    case 'support_reply':
      final id = _id(data, 'ticketId');
      return id != null ? '/support?ticketId=$id' : '/support';
    case 'ftouri_gift':
    case 'ftouri':
      return '/ftouri';
    case 'presence':
    case 'attendance':
      return '/presence';
    case 'reminder':
      return '/reminders';
    default:
      // general / unknown / old payloads: home, never nowhere.
      // (Router redirect sends club_admin to their own space.)
      return '/accueil';
  }
}
