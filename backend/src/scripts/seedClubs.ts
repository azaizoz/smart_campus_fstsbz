/**
 * Real FST Sidi Bouzid clubs (collected 2026-12-18 from the clubs' own
 * sites/pages — see workspace mon-campus-concepts/clubs-real-data.md) plus
 * one demo club_admin account per club. Idempotent: club docs are created
 * only when absent so a club admin's own edits (cover, logo, links) are
 * never overwritten by re-running the seed; accounts are upserted like the
 * other demo accounts.
 */
import { FieldValue } from 'firebase-admin/firestore';
import { adminAuth, adminDb } from '../config/firebase.js';

interface SeedClub {
  id: string;
  adminUid: string;
  adminEmail: string;
  fields: Record<string, unknown>;
}

const SEED_CLUBS: SeedClub[] = [
  {
    id: 'club-air-fst',
    adminUid: 'demo-club-air',
    adminEmail: 'club.air@moncampus.local',
    fields: {
      nameFr: 'AIR FST',
      nameAr: 'AIR FST',
      descriptionFr:
        "AIR FST est un club d'étudiants passionnés par l'Intelligence Artificielle, la Robotique et l'énergie verte.",
      descriptionAr: 'نادي طلبة شغوفين بالذكاء الاصطناعي والروبوتيك والطاقة الخضراء.',
      category: 'tech',
      shortDescription:
        "Club Robotique, IA & Énergie Verte — apprendre, créer et innover à la FST Sidi Bouzid.",
      longDescription:
        "Affilié à l'ATEJ, AIR FST offre aux étudiants de la Faculté des Sciences et Techniques de Sidi Bouzid un espace pour apprendre, créer et innover : robotique (Arduino, capteurs, robots autonomes), intelligence artificielle (ML, vision, IA générative), énergie verte (solaire, éolien) et innovation (IoT, villes intelligentes, startups). Slogan : « FST-SBZ, where AI & Robotics fill the AIR ». Actif depuis décembre 2025.",
      logoUrl: '',
      coverUrl: '',
      websiteUrl: 'https://air-fst-club.vercel.app/',
      facebookUrl: '',
      instagramUrl: '',
      contactEmail: '',
      // Recrutement currently closed (waiting list) — join button lands there.
      joinUrl: 'https://air-fst-club.vercel.app/recrutement-clos.html',
      activities: [
        { title: 'Projet Dynamo : économie verte & entrepreneuriat durable', date: '03 déc 2025' },
        { title: 'HackSprint FSTSBZ', date: '25 avr 2026' },
        { title: 'FST-SBZ RoboTech · Green Energy (compétition de robotique)', date: '26 avr 2026' },
      ],
      isActive: true,
    },
  },
  {
    id: 'club-acm-fstsbz',
    adminUid: 'demo-club-acm',
    adminEmail: 'club.acm@moncampus.local',
    fields: {
      nameFr: 'ACM Student Chapter FSTSBZ',
      nameAr: 'ACM Student Chapter FSTSBZ',
      descriptionFr:
        'Bienvenue au chapitre étudiant ACM de la Faculté des Sciences et Techniques de Sidi Bouzid. Un espace pour apprendre, partager des connaissances et explorer les technologies.',
      descriptionAr: 'الفرع الطلابي ACM في كلية العلوم والتقنيات بسيدي بوزيد — فضاء للتعلم وتبادل المعرفة واستكشاف التقنيات.',
      category: 'tech',
      shortDescription:
        'Chapitre étudiant ACM : ateliers techniques, projets collaboratifs, conférences & challenges.',
      longDescription:
        "ACM (Association for Computing Machinery) est une organisation scientifique et éducative internationale qui contribue à faire progresser l'informatique comme science et comme profession. À la FST de Sidi Bouzid, le chapitre présente une communauté étudiante tournée vers l'apprentissage, le partage des connaissances, l'expérimentation et l'innovation : développement web, IA & données, algorithmique & cybersécurité.",
      logoUrl: 'https://web-club-wnt2.vercel.app/logo.png',
      coverUrl: '',
      websiteUrl: 'https://web-club-wnt2.vercel.app/',
      facebookUrl: '',
      instagramUrl: '',
      contactEmail: '',
      joinUrl: 'https://web-club-wnt2.vercel.app/',
      activities: [
        { title: 'Ateliers techniques' },
        { title: 'Projets collaboratifs' },
        { title: 'Conférences & challenges' },
      ],
      isActive: true,
    },
  },
  {
    id: 'club-evox',
    adminUid: 'demo-club-evox',
    adminEmail: 'club.evox@moncampus.local',
    fields: {
      nameFr: 'Club Evox FST Sidi Bouzid',
      nameAr: 'Club Evox — FST سيدي بوزيد',
      // No official description published; written from the club's posts
      // (Tech Day, Django training) — editable by the club admin in-app.
      descriptionFr:
        'Club tech de la FST Sidi Bouzid : formations, Tech Day et activités étudiantes.',
      descriptionAr: 'نادي تقني في FST سيدي بوزيد: تكوينات، Tech Day وأنشطة طلابية.',
      category: 'tech',
      shortDescription: 'Formations tech, Tech Day et activités étudiantes à la FST Sidi Bouzid.',
      longDescription:
        "Club Evox est un club étudiant de la Faculté des Sciences et Techniques de Sidi Bouzid. Il organise des formations techniques (par exemple Django avec le Centre 4C), un Tech Day et des activités étudiantes et environnementales. Suivez le club sur Facebook et Instagram.",
      logoUrl: '',
      coverUrl: '',
      websiteUrl: '',
      facebookUrl: 'https://www.facebook.com/club.evox.fst.sidibouzid',
      instagramUrl: 'https://www.instagram.com/club.evox.fst.sidibouzid/',
      contactEmail: '',
      joinUrl: 'https://www.facebook.com/club.evox.fst.sidibouzid',
      activities: [
        { title: 'Tech Day', date: '04 déc 2026' },
        { title: 'Formation Django avec le Centre 4C', date: '12 nov 2026' },
        { title: "Activité environnementale — fête de l'arbre", date: '09 nov 2026' },
      ],
      isActive: true,
    },
  },
];

export async function seedClubs(demoPassword: string): Promise<void> {
  for (const club of SEED_CLUBS) {
    const ref = adminDb.collection('clubs').doc(club.id);
    const snap = await ref.get();
    if (!snap.exists) {
      await ref.set({
        ...club.fields,
        createdByUid: 'seed',
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      console.log(`Seeded club ${club.id}`);
    }

    try {
      await adminAuth.getUser(club.adminUid);
      await adminAuth.updateUser(club.adminUid, {
        email: club.adminEmail,
        password: demoPassword,
        displayName: String(club.fields.nameFr),
        disabled: false,
      });
    } catch {
      await adminAuth.createUser({
        uid: club.adminUid,
        email: club.adminEmail,
        password: demoPassword,
        displayName: String(club.fields.nameFr),
        disabled: false,
      });
    }
    await adminAuth.setCustomUserClaims(club.adminUid, {
      role: 'club_admin',
      isActive: true,
      clubId: club.id,
    });
    await adminDb.collection('users').doc(club.adminUid).set(
      {
        uid: club.adminUid,
        email: club.adminEmail,
        fullNameFr: String(club.fields.nameFr),
        fullNameAr: String(club.fields.nameAr),
        role: 'club_admin',
        clubId: club.id,
        isActive: true,
        departmentId: '',
        groupId: null,
        studentCode: null,
        preferredLocale: 'fr',
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
  }
  console.log('Seeded 3 real clubs + club_admin demo accounts.');
}
