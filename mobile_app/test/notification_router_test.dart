import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/features/notifications/notification_router.dart';

void main() {
  group('notificationRoute', () {
    test('club publication opens the post', () {
      expect(
        notificationRoute('club_publication', {'publicationId': 'p1', 'clubId': 'c1'}),
        '/clubs/publications/p1',
      );
      expect(notificationRoute('club_publication', {}), '/clubs?tab=actualites');
    });

    test('cours and grade open the matière', () {
      expect(notificationRoute('cours_published', {'courseId': 'algo', 'pdfId': 'x'}),
          '/matieres/algo');
      expect(notificationRoute('grade_published', {'courseId': 'algo'}), '/matieres/algo');
      expect(notificationRoute('cours_published', {}), '/matieres');
    });

    test('cancellation/restored/slot open Emploi on that day', () {
      expect(notificationRoute('cancellation', {'date': '2026-12-21'}), '/timetable?day=1');
      expect(notificationRoute('class_restored', {'dayOfWeek': '3'}), '/timetable?day=3');
      expect(notificationRoute('slot_added', {'dayOfWeek': 6}), '/timetable?day=6');
      expect(notificationRoute('cancellation', {}), '/timetable');
    });

    test('exam, announcement, support, ftouri', () {
      expect(notificationRoute('exam_created', {'examId': 'e1'}), '/exams');
      expect(notificationRoute('announcement', {'announcementId': 'a1'}),
          '/announcements?id=a1');
      expect(notificationRoute('support_reply', {'ticketId': 't1'}), '/support?ticketId=t1');
      expect(notificationRoute('ftouri_gift', {'quantity': '2'}), '/ftouri');
    });

    test('unknown/old never dead-ends', () {
      expect(notificationRoute('general', {}), '/accueil');
      expect(notificationRoute('whatever', {}), '/accueil');
    });
  });
}
