/**
 * SI2-Gr1 (TP1+TP2) S1 2026/2027 — official timetable sent by user
 * 2026-12-21. Idempotent targeted seed: group, Salle 5 (confirmed by
 * this timetable), 11 courses, professors, 27 entries, demo student.
 * PQ (quinzaine) entries carry weekParity:'quinzaine' (app ignores it
 * for now, data is ready). Split TP cells = two entries (-a/-b).
 * Safe to re-run: fixed ids, set() upserts, no deletes.
 */
import { FieldValue } from 'firebase-admin/firestore';
import { adminAuth, adminDb } from '../config/firebase.js';

const DEMO_PASSWORD = process.env.DEMO_PASSWORD ?? 'DemoPassword2026!';
const GROUP = 'grp-si2-g1';

const PROFS: Record<string, { nameFr: string; nameAr: string }> = {
  'prof-manel-badri': { nameFr: 'Manel Badri', nameAr: 'منال بدري' },
  'prof-sara-aloui': { nameFr: 'Sara Aloui', nameAr: 'سارة العلوي' },
  'prof-abdjlil-salhi': { nameFr: 'Abdjlil Salhi', nameAr: 'عبد الجليل الصالحي' },
  'prof-ines-rahmany': { nameFr: 'Ines Rahmany', nameAr: 'إيناس الرحماني' },
  'prof-faten-bouallegui': { nameFr: 'Faten Bouallegui', nameAr: 'فاتن بوعلاقي' },
  'prof-samar-bouazizi': { nameFr: 'Samar Bouazizi', nameAr: 'سمر بوعزيزي' },
  'prof-hela-ltifi': { nameFr: 'Hela Ltifi', nameAr: 'هالة اللطيفي' },
  'prof-adel-ben-ali': { nameFr: 'Adel Ben Ali', nameAr: 'عادل بن علي' },
  'prof-hajlawi-wassim': { nameFr: 'Hajlawi Wassim', nameAr: 'حجلاوي وسيم' },
  'prof-ibtissem-rebhi': { nameFr: 'Ibtissem Rebhi', nameAr: 'ابتسام الربحي' },
  'prof-hanan-omri': { nameFr: 'Hanan Omri', nameAr: 'حنان العمري' },
  'prof-khawla-mabrouk': { nameFr: 'Khawla Mabrouk', nameAr: 'خولة مبروك' },
  'prof-yassine-saoudi': { nameFr: 'Yassine Saoudi', nameAr: 'ياسين السعودي' },
  'prof-ibtissem-brahmi': { nameFr: 'Ibtissem Brahmi', nameAr: 'ابتسام البراهمي' },
};

const COURSES: Record<string, { code: string; titleFr: string; titleAr: string; profId: string }> = {
  'crs-si2-java': { code: 'SI2-JAVA', titleFr: 'Programmation Java', titleAr: 'برمجة جافا', profId: 'prof-samar-bouazizi' },
  'crs-si2-proba': { code: 'SI2-PROBA', titleFr: 'Probabilités et statistique', titleAr: 'الاحتمالات والإحصاء', profId: 'prof-abdjlil-salhi' },
  'crs-si2-lang-auto': { code: 'SI2-LANG-AUTO', titleFr: 'Théorie des langages et automates', titleAr: 'نظرية اللغات والآلات', profId: 'prof-ines-rahmany' },
  'crs-si2-dev-mobile': { code: 'SI2-DEV-MOBILE', titleFr: 'Développement mobile', titleAr: 'تطوير تطبيقات الهاتف', profId: 'prof-faten-bouallegui' },
  'crs-si2-conception': { code: 'SI2-CONCEPTION', titleFr: "Conception des systèmes d'information", titleAr: 'تصميم أنظمة المعلومات', profId: 'prof-hela-ltifi' },
  'crs-si2-ing-bd': { code: 'SI2-ING-BD', titleFr: 'Ingénierie des bases de données', titleAr: 'هندسة قواعد البيانات', profId: 'prof-ines-rahmany' },
  'crs-si2-jee': { code: 'SI2-JEE', titleFr: 'JEE', titleAr: 'JEE', profId: 'prof-yassine-saoudi' },
  'crs-si2-services-reseaux': { code: 'SI2-SERV-RES', titleFr: 'Services des réseaux', titleAr: 'خدمات الشبكات', profId: 'prof-ibtissem-brahmi' },
  'crs-si2-graphe': { code: 'SI2-GRAPHE', titleFr: 'Graphes et optimisation', titleAr: 'الرسوم البيانية والتحسين', profId: 'prof-abdjlil-salhi' },
  'crs-si2-gestion': { code: 'SI2-GESTION', titleFr: "Gestion d'entreprise", titleAr: 'إدارة المؤسسات', profId: 'prof-ibtissem-rebhi' },
  'crs-si2-anglais-3': { code: 'SI2-ANGLAIS-3', titleFr: 'Anglais 3', titleAr: 'الإنجليزية 3', profId: 'prof-khawla-mabrouk' },
};

// [id, courseId, profId, room, day 1=Lun..6=Sam, startMin, endMin, type, quinzaine?]
const ENTRIES: [string, string, string, string, number, number, number, string, boolean?][] = [
  ['tt-si2-g1-1-0-a', 'crs-si2-java', 'prof-manel-badri', 'Labo Telecom 2', 1, 510, 600, 'TP'],
  ['tt-si2-g1-1-0-b', 'crs-si2-java', 'prof-sara-aloui', 'Info 2', 1, 510, 600, 'TP'],
  ['tt-si2-g1-1-1-a', 'crs-si2-java', 'prof-manel-badri', 'Info 1', 1, 610, 700, 'TP'],
  ['tt-si2-g1-1-1-b', 'crs-si2-java', 'prof-sara-aloui', 'Info 2', 1, 610, 700, 'TP'],
  ['tt-si2-g1-1-3', 'crs-si2-proba', 'prof-abdjlil-salhi', 'Salle 5', 1, 810, 900, 'TD'],
  ['tt-si2-g1-1-4', 'crs-si2-lang-auto', 'prof-ines-rahmany', 'Amphi', 1, 910, 1000, 'CM'],
  ['tt-si2-g1-1-5', 'crs-si2-dev-mobile', 'prof-faten-bouallegui', 'Amphi', 1, 1010, 1100, 'CM'],
  ['tt-si2-g1-2-0', 'crs-si2-lang-auto', 'prof-ines-rahmany', 'Salle 2', 2, 510, 600, 'TD', true],
  ['tt-si2-g1-2-1', 'crs-si2-conception', 'prof-samar-bouazizi', 'Salle A', 2, 610, 700, 'TD'],
  ['tt-si2-g1-2-4', 'crs-si2-java', 'prof-samar-bouazizi', 'Amphi', 2, 910, 1000, 'CM'],
  ['tt-si2-g1-3-0', 'crs-si2-conception', 'prof-hela-ltifi', 'Amphi', 3, 510, 600, 'CM'],
  ['tt-si2-g1-3-1', 'crs-si2-ing-bd', 'prof-ines-rahmany', 'Amphi', 3, 610, 700, 'CM'],
  ['tt-si2-g1-4-0', 'crs-si2-jee', 'prof-adel-ben-ali', 'Labo Telecom 2', 4, 510, 600, 'TP', true],
  ['tt-si2-g1-4-1-a', 'crs-si2-services-reseaux', 'prof-hajlawi-wassim', 'Info 3', 4, 610, 700, 'TP', true],
  ['tt-si2-g1-4-1-b', 'crs-si2-jee', 'prof-adel-ben-ali', 'Info 4', 4, 610, 700, 'TP', true],
  ['tt-si2-g1-4-3-a', 'crs-si2-graphe', 'prof-abdjlil-salhi', 'Salle B', 4, 810, 900, 'TD', true],
  ['tt-si2-g1-4-3-b', 'crs-si2-services-reseaux', 'prof-hajlawi-wassim', 'Info 3', 4, 810, 900, 'TP', true],
  ['tt-si2-g1-4-4-a', 'crs-si2-dev-mobile', 'prof-faten-bouallegui', 'Labo Telecom 2', 4, 910, 1000, 'TP', true],
  ['tt-si2-g1-4-4-b', 'crs-si2-dev-mobile', 'prof-faten-bouallegui', 'Info 2', 4, 910, 1000, 'TP', true],
  ['tt-si2-g1-4-5', 'crs-si2-gestion', 'prof-ibtissem-rebhi', 'Amphi', 4, 1010, 1100, 'CM'],
  ['tt-si2-g1-5-0', 'crs-si2-ing-bd', 'prof-hanan-omri', 'Info 6', 5, 510, 600, 'TP'],
  ['tt-si2-g1-5-1', 'crs-si2-ing-bd', 'prof-hanan-omri', 'Info 2', 5, 610, 700, 'TP'],
  ['tt-si2-g1-5-3', 'crs-si2-anglais-3', 'prof-khawla-mabrouk', 'Salle 1', 5, 810, 900, 'TD'],
  ['tt-si2-g1-5-5', 'crs-si2-jee', 'prof-yassine-saoudi', 'Amphi', 5, 1010, 1100, 'CM'],
  ['tt-si2-g1-6-0', 'crs-si2-graphe', 'prof-abdjlil-salhi', 'Amphi', 6, 510, 600, 'CM'],
  ['tt-si2-g1-6-1', 'crs-si2-proba', 'prof-abdjlil-salhi', 'Amphi', 6, 610, 700, 'CM'],
  ['tt-si2-g1-6-2', 'crs-si2-services-reseaux', 'prof-ibtissem-brahmi', 'Amphi', 6, 710, 800, 'CM'],
];

async function upsertUser(uid: string, email: string, nameFr: string, nameAr: string, role: string, extra: Record<string, unknown>) {
  try {
    await adminAuth.getUser(uid);
    await adminAuth.updateUser(uid, { email, password: DEMO_PASSWORD, displayName: nameFr, disabled: false });
  } catch {
    await adminAuth.createUser({ uid, email, password: DEMO_PASSWORD, displayName: nameFr, disabled: false });
  }
  await adminAuth.setCustomUserClaims(uid, { role, isActive: true });
  await adminDb.collection('users').doc(uid).set({
    uid, email, fullNameFr: nameFr, fullNameAr: nameAr, role, isActive: true,
    departmentId: 'dept-math-info', preferredLocale: 'fr',
    createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(), ...extra,
  }, { merge: true });
}

export async function seedSi2() {
  await adminDb.collection('groups').doc(GROUP).set({
    departmentId: 'dept-math-info', code: 'SI2-Gr1', level: 'SI2',
    nameFr: 'SI2 — Groupe 1 (TP1+TP2)', nameAr: 'سنة ثانية إعلامية — الفوج 1',
    academicYear: '2026-2027', semester: 1, isActive: true,
    createdAt: FieldValue.serverTimestamp(),
  }, { merge: true });
  await adminDb.collection('rooms').doc('room-salle-5').set({
    code: 'Salle 5', nameFr: 'Salle 5', type: 'salle', isActive: true,
    createdAt: FieldValue.serverTimestamp(),
  }, { merge: true });
  for (const [slug, prof] of Object.entries(PROFS)) {
    await upsertUser(slug, `${slug}@moncampus.local`, prof.nameFr, prof.nameAr, 'professor', { groupId: null, studentCode: null });
  }
  for (const [id, course] of Object.entries(COURSES)) {
    await adminDb.collection('courses').doc(id).set({
      code: course.code, titleFr: course.titleFr, titleAr: course.titleAr,
      departmentId: 'dept-math-info', professorId: course.profId,
      groupIds: [GROUP], semester: 'S1-2026', isActive: true,
      createdAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  }
  for (const [id, courseId, profId, room, day, start, end, type, pq] of ENTRIES) {
    const course = COURSES[courseId];
    const prof = PROFS[profId];
    await adminDb.collection('timetable_entries').doc(id).set({
      courseId, courseCode: course.code, courseTitleFr: course.titleFr, courseTitleAr: course.titleAr,
      professorId: profId, professorNameFr: prof.nameFr, professorNameAr: prof.nameAr,
      groupId: GROUP, roomLabel: room, dayOfWeek: day, startMinute: start, endMinute: end,
      sessionType: type, semester: 'S1-2026', isActive: true,
      ...(pq ? { weekParity: 'quinzaine' } : {}),
      createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  }
  await upsertUser('demo-student-si2-g1', 'student.si2g1@moncampus.local',
    'Étudiant Démo SI2-Gr1', 'طالب تجريبي SI2-Gr1', 'student',
    { groupId: GROUP, studentCode: 'SI2-2026-001' });
  console.log(`Seeded SI2-Gr1: ${Object.keys(COURSES).length} courses, ${ENTRIES.length} entries, ${Object.keys(PROFS).length} professors, 1 student.`);
}

if (process.argv[1]?.endsWith('seedSi2.ts')) {
  seedSi2().then(() => process.exit(0)).catch((err) => { console.error(err); process.exit(1); });
}
