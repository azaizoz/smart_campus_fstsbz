/**
 * PRODUCTION Seed Script for Mon Campus (Demo Data Only).
 * Writes to the REAL Firebase project mon-compus (USE_EMULATOR=false).
 * Refuses to run if emulator hosts are set. Upsert-safe: re-running is fine.
 */
import { FieldValue } from 'firebase-admin/firestore';
import { adminAuth, adminDb } from '../config/firebase.js';
import { seedTimetables } from './seedTimetables.js';
import { seedFaculty } from './seedFaculty.js';
import { seedClubs } from './seedClubs.js';
import { seedSi2 } from './seedSi2.js';

interface SeedAccount {
  uid: string;
  email: string;
  password: string;
  fullNameFr: string;
  fullNameAr: string;
  role: 'student' | 'professor' | 'admin';
  departmentId: string;
  groupId: string | null;
  studentCode: string | null;
  preferredLocale: 'fr' | 'ar';
}

const DEMO_PASSWORD = 'DemoPassword2026!';

const SEED_ACCOUNTS: SeedAccount[] = [
  {
    uid: 'demo-admin-1',
    email: 'admin@moncampus.local',
    password: DEMO_PASSWORD,
    fullNameFr: 'Administration Demo',
    fullNameAr: 'الإدارة التجريبية',
    role: 'admin',
    departmentId: 'dept-info',
    groupId: null,
    studentCode: null,
    preferredLocale: 'fr',
  },
  {
    uid: 'demo-prof-1',
    email: 'prof.one@moncampus.local',
    password: DEMO_PASSWORD,
    fullNameFr: 'Dr. Sami Demo',
    fullNameAr: 'د. سامي التجريبي',
    role: 'professor',
    departmentId: 'dept-info',
    groupId: null,
    studentCode: null,
    preferredLocale: 'fr',
  },
  {
    uid: 'demo-prof-2',
    email: 'prof.two@moncampus.local',
    password: DEMO_PASSWORD,
    fullNameFr: 'Dr. Nadia Demo',
    fullNameAr: 'د. نادية التجريبية',
    role: 'professor',
    departmentId: 'dept-math',
    groupId: null,
    studentCode: null,
    preferredLocale: 'ar',
  },
  {
    uid: 'demo-student-1',
    email: 'student.one@moncampus.local',
    password: DEMO_PASSWORD,
    fullNameFr: 'Yassine Demo',
    fullNameAr: 'ياسين التجريبي',
    role: 'student',
    departmentId: 'dept-info',
    groupId: 'grp-l2-info-g1',
    studentCode: 'DEMO-2026-001',
    preferredLocale: 'fr',
  },
  {
    uid: 'demo-student-2',
    email: 'student.two@moncampus.local',
    password: DEMO_PASSWORD,
    fullNameFr: 'Amira Demo',
    fullNameAr: 'أميرة التجريبية',
    role: 'student',
    departmentId: 'dept-info',
    groupId: 'grp-l2-info-g1',
    studentCode: 'DEMO-2026-002',
    preferredLocale: 'ar',
  },
  {
    uid: 'demo-student-3',
    email: 'student.three@moncampus.local',
    password: DEMO_PASSWORD,
    fullNameFr: 'Karim Demo',
    fullNameAr: 'كريم التجريبي',
    role: 'student',
    departmentId: 'dept-info',
    groupId: 'grp-l2-info-g2',
    studentCode: 'DEMO-2026-003',
    preferredLocale: 'fr',
  },
];

async function upsertSeedUser(acc: SeedAccount) {
  try {
    await adminAuth.getUser(acc.uid);
    await adminAuth.updateUser(acc.uid, {
      email: acc.email,
      password: acc.password,
      displayName: acc.fullNameFr,
      disabled: false,
    });
  } catch {
    await adminAuth.createUser({
      uid: acc.uid,
      email: acc.email,
      password: acc.password,
      displayName: acc.fullNameFr,
      disabled: false,
    });
  }

  await adminAuth.setCustomUserClaims(acc.uid, {
    role: acc.role,
    isActive: true,
  });

  await adminDb.collection('users').doc(acc.uid).set({
    uid: acc.uid,
    email: acc.email,
    fullNameFr: acc.fullNameFr,
    fullNameAr: acc.fullNameAr,
    role: acc.role,
    isActive: true,
    departmentId: acc.departmentId,
    groupId: acc.groupId,
    studentCode: acc.studentCode,
    preferredLocale: acc.preferredLocale,
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
}

export async function seedProduction() {
  if (process.env.FIRESTORE_EMULATOR_HOST || process.env.FIREBASE_AUTH_EMULATOR_HOST) {
    throw new Error('Refusing to seed production while emulator hosts are set.');
  }
  console.log('Seeding PRODUCTION mon-compus (real Firebase, NOT emulator)...');

  await adminDb.collection('departments').doc('dept-info').set({
    code: 'INFO',
    nameFr: 'Département Informatique (Démo)',
    nameAr: 'قسم الإعلامية (تجريبي)',
    isActive: true,
    createdAt: FieldValue.serverTimestamp(),
  });
  await adminDb.collection('departments').doc('dept-math').set({
    code: 'MATH',
    nameFr: 'Département Mathématiques (Démo)',
    nameAr: 'قسم الرياضيات (تجريبي)',
    isActive: true,
    createdAt: FieldValue.serverTimestamp(),
  });

  await adminDb.collection('groups').doc('grp-l2-info-g1').set({
    departmentId: 'dept-info',
    code: 'L2-INFO-G1',
    level: 'L2',
    nameFr: 'Licence 2 Informatique - Groupe 1 (Démo)',
    nameAr: 'الإجازة 2 إعلامية - الفوج 1 (تجريبي)',
    academicYear: '2026-2027',
    isActive: true,
    createdAt: FieldValue.serverTimestamp(),
  });
  await adminDb.collection('groups').doc('grp-l2-info-g2').set({
    departmentId: 'dept-info',
    code: 'L2-INFO-G2',
    level: 'L2',
    nameFr: 'Licence 2 Informatique - Groupe 2 (Démo)',
    nameAr: 'الإجازة 2 إعلامية - الفوج 2 (تجريبي)',
    academicYear: '2026-2027',
    isActive: true,
    createdAt: FieldValue.serverTimestamp(),
  });

  await seedFaculty();
  await seedTimetables();
  await seedSi2();
  for (const acc of SEED_ACCOUNTS) {
    await upsertSeedUser(acc);
  }
  await seedClubs(DEMO_PASSWORD);

  await adminDb.collection('courses').doc('crs-algo').set({
    code: 'DEMO-ALGO',
    titleFr: 'Algorithmique Avancée (Démo)',
    titleAr: 'الخوارزميات المتقدمة (تجريبي)',
    departmentId: 'dept-info',
    professorId: 'demo-prof-1',
    groupIds: ['grp-l2-info-g1', 'grp-l2-info-g2'],
    semester: 'S1-2026',
    isActive: true,
    createdAt: FieldValue.serverTimestamp(),
  });

  await adminDb.collection('courses').doc('crs-db').set({
    code: 'DEMO-BDD',
    titleFr: 'Bases de Données (Démo)',
    titleAr: 'قواعد البيانات (تجريبي)',
    departmentId: 'dept-info',
    professorId: 'demo-prof-1',
    groupIds: ['grp-l2-info-g1'],
    semester: 'S1-2026',
    isActive: true,
    createdAt: FieldValue.serverTimestamp(),
  });

  await adminDb.collection('courses').doc('crs-prob').set({
    code: 'DEMO-PROB',
    titleFr: 'Probabilités & Statistiques (Démo)',
    titleAr: 'الاحتمالات والإحصاء (تجريبي)',
    departmentId: 'dept-math',
    professorId: 'demo-prof-2',
    groupIds: ['grp-l2-info-g1', 'grp-l2-info-g2'],
    semester: 'S1-2026',
    isActive: true,
    createdAt: FieldValue.serverTimestamp(),
  });

  const sampleSlots = [
    {
      id: 'tt-demo-1',
      courseId: 'crs-algo',
      courseCode: 'DEMO-ALGO',
      courseTitleFr: 'Algorithmique Avancée (Démo)',
      courseTitleAr: 'الخوارزميات المتقدمة (تجريبي)',
      professorId: 'demo-prof-1',
      professorNameFr: 'Dr. Sami Demo',
      professorNameAr: 'د. سامي التجريبي',
      groupId: 'grp-l2-info-g1',
      roomLabel: 'Salle Démo A1',
      dayOfWeek: 1,
      startMinute: 510,
      endMinute: 600,
      sessionType: 'CM',
    },
    {
      id: 'tt-demo-2',
      courseId: 'crs-db',
      courseCode: 'DEMO-BDD',
      courseTitleFr: 'Bases de Données (Démo)',
      courseTitleAr: 'قواعد البيانات (تجريبي)',
      professorId: 'demo-prof-1',
      professorNameFr: 'Dr. Sami Demo',
      professorNameAr: 'د. سامي التجريبي',
      groupId: 'grp-l2-info-g1',
      roomLabel: 'Labo Démo L2',
      dayOfWeek: 2,
      startMinute: 615,
      endMinute: 705,
      sessionType: 'TP',
    },
    {
      id: 'tt-demo-3',
      courseId: 'crs-prob',
      courseCode: 'DEMO-PROB',
      courseTitleFr: 'Probabilités & Statistiques (Démo)',
      courseTitleAr: 'الاحتمالات والإحصاء (تجريبي)',
      professorId: 'demo-prof-2',
      professorNameFr: 'Dr. Nadia Demo',
      professorNameAr: 'د. نادية التجريبية',
      groupId: 'grp-l2-info-g1',
      roomLabel: 'Salle Démo B3',
      dayOfWeek: 3,
      startMinute: 840,
      endMinute: 930,
      sessionType: 'TD',
    },
    {
      id: 'tt-demo-4',
      courseId: 'crs-algo',
      courseCode: 'DEMO-ALGO',
      courseTitleFr: 'Algorithmique Avancée (Démo)',
      courseTitleAr: 'الخوارزميات المتقدمة (تجريبي)',
      professorId: 'demo-prof-1',
      professorNameFr: 'Dr. Sami Demo',
      professorNameAr: 'د. سامي التجريبي',
      groupId: 'grp-l2-info-g2',
      roomLabel: 'Salle Démo A2',
      dayOfWeek: 1,
      startMinute: 615,
      endMinute: 705,
      sessionType: 'TD',
    },
  ];

  for (const slot of sampleSlots) {
    await adminDb.collection('timetable_entries').doc(slot.id).set({
      ...slot,
      semester: 'S1-2026',
      isActive: true,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  }

  console.log('Seed completed. Demo accounts password:', DEMO_PASSWORD);
}

if (require.main === module) {
  seedProduction().catch((err) => {
    console.error('Seed failed:', err);
    process.exit(1);
  });
}
