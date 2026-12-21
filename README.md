# Mon Campus — Smart Campus for FST Sidi Bouzid

<p align="center">
  <img src="mobile_app/assets/logo-mark.png" alt="Mon Campus logo" width="180">
</p>

Mon Campus is the digital campus platform for students, professors, club
admins and the administration of the **Faculty of Sciences and Technologies
of Sidi Bouzid (FST Sidi Bouzid), Tunisia**.

Built for the **IZ Academy hackathon (5–6 December 2026)**, then extended
with a full V2: course PDFs with an AI companion, real clubs, Pomodoro with
music, Android home-screen widgets and a dedicated professor interface.

- 📱 **Mobile app (Android, Flutter)** — separate interfaces per role:
  student, professor, club admin
- 🖥️ **Admin / Professor dashboard (web, React)** — administration and professors
- ⚙️ **Backend (Node/Express + Firebase Admin SDK)** — every sensitive
  action is checked server-side
- 🗄️ **Firebase** (Auth, Firestore, FCM) + **Supabase Storage** for course PDFs

## Try it now

| Service | URL |
|---|---|
| Backend API | https://mon-campus-backend.onrender.com |
| Backend health check | https://mon-campus-backend.onrender.com/health |
| Admin dashboard | https://mon-campus-admin.onrender.com |

> Render's free tier puts the backend to sleep after ~15 minutes without
> traffic. The first request can take 30–60 seconds to wake it up.

### Android app (APK)

Download the APK from the
[latest release](https://github.com/azaizoz/smart_campus_fstsbz/releases/latest)
or [build it yourself](#build-the-apk). Uninstall any older Mon Campus build
first if Android reports a signing conflict, then log in with a demo account.

### Demo accounts

Password for every demo account: `DemoPassword2026!` (fictional demo data,
`@moncampus.local` addresses have no real mailbox).

| Role | Email |
|---|---|
| Admin | `admin@moncampus.local` |
| Professor | `prof.one@moncampus.local`, `prof.two@moncampus.local`, plus `<slug>@moncampus.local` for the 45 real FSTSBZ professors |
| Student | `student.si1g1@moncampus.local` … `student.si1g5`, `student.tic1g1` … `student.tic1g3`, `student.tic2g1`, `student.one/two/three` |
| Club admin | `club.air@moncampus.local`, `club.acm@moncampus.local`, `club.evox@moncampus.local` |

## Features

### Students — mobile app

- **Accueil** — next course, announcements, DS countdown, morning briefing
  with mood check-in, quick tiles (Emploi, Salles libres, Clubs, Assistant IA).
- **Emploi du temps** — real FSTSBZ S1 2026/2027 timetables (9 groups,
  27 courses, 246 sessions), professor name per session, cancellations,
  and a **presence dot** (green present / pink absent) on each session.
- **Ma présence** — overall and per-subject attendance rate, recent
  sessions, warning under 70%.
- **QR attendance** — scan the professor's rotating signed QR (60 s) or
  type the 6-digit code.
- **Mes notes / matières** — TP 20% + DS 30% + Examen 50% with the formula
  breakdown, general average and mention.
- **Cours PDF** — open or download the professor's course PDFs per subject,
  cached for offline reading.
- **Assistant IA (compagnon)** — speaks Tunisian Darija (Arabic script),
  Arabic or French. Course questions are answered **only from the
  professor's PDFs with page citations**; other topics get a labelled
  general explanation; timetable/grades/DS/Ftouri/presence questions are
  answered locally from your data. Voice reader, voice commands, quiz
  generated from the course, DS revision plan, grade calculator, smart
  reminders, free-room finder.
- **Clubs** — real faculty clubs (AIR FST, ACM FSTSBZ, Club Evox) with
  activities, member roles, publications feed and join links.
- **Focus (Pomodoro + music)** — subject-linked timer (25/5, 50/10,
  custom, 4 cycles + long break), full local music player (all phone
  songs, sort newest/A-Z/manual drag order, shuffle/repeat), **YouTube
  audio in the background** with notification/lock-screen controls and a
  personal list saved to your account, ambient sounds (rain/library/sea),
  local stats and streak. Music follows the timer: plays in focus,
  pauses in breaks.
- **Android home-screen widgets** — Prochain cours, Emploi du jour,
  Prochain DS, Focus + Musique (start/stop and music controls without
  opening the app). Grades never appear in widgets.
- **Ftouri** canteen tickets, **Salle libre**, exam reminders,
  announcements, support tickets, notifications inbox where **every
  notification opens the place it is about**.
- **Offline mode** — cached data carries the app without alarming banners;
  offline actions queue and sync on reconnect.
- **Account isolation** — switching accounts on the same phone never leaks
  the previous account's data, stats, lists or notifications.
- FR/AR, light/dark/system theme, friendly error messages (never raw
  technical text).

### Professors — mobile app + dashboard

A dedicated, more professional interface (pétrole/brass identity), fully
separate from the student one:

- Bottom navigation **Accueil · Emploi · Mes cours · Classes · Plus**
  (no student Notes tab).
- **Mes cours** — upload course PDFs, choose destination classes, publish
  or keep as draft (drafts are invisible to students and to the AI),
  view/download counters, notify students on publish.
- **Classes** — presence sheets per session, QR generation, manual
  present/absent correction with audit, absence alerts (≥3).
- **Emploi** with Séances / Devoirs (DS & exams), cancel/restore sessions.
- Grade entry and publishing, announcements to own classes only.
- **Focus + music** kept, with professor activities (préparation de cours,
  correction, recherche, lecture).
- Dashboard tabs Emploi / Devoirs / Notes / Classes for the same work on web.

### Club admins — mobile app

A completely separate space: own club page customisation (cover/profile
uploads, descriptions, links), member list with role assignment
(Président, Vice-président, Secrétaire, Trésorier, Membre), and
**publications** (événement/recrutement/annonce) that notify all students
and professors and appear in the Clubs → Actualités feed.

### Administration — dashboard

User management with role filters and search, timetable/groups/rooms,
exams, announcements, clubs, support replies, audit log.

## Tech stack

| Layer | Tech |
|---|---|
| Mobile | Flutter (Dart), Riverpod, go_router, just_audio + audio_service, home_widget (Kotlin RemoteViews) |
| Dashboard | React + Vite + Tailwind |
| Backend | Node.js, Express, TypeScript, Firebase Admin SDK, unpdf (PDF text extraction) |
| Data | Firestore, Firebase Auth, FCM push, Supabase Storage (course PDFs) |
| AI | Gemini Flash-Lite (server-side key, per-student daily cap, answer cache) + local intents |
| Hosting | Render (backend + dashboard), GitHub releases (APK) |

## Run locally

Prerequisites: Node.js, Flutter, Firebase CLI, Java (for the emulators).

```bash
./run_demo.sh            # emulators + backend (4001) + dashboard (5173) + app
./run_demo.sh --no-app   # same without launching the mobile app
```

Local demo data (accounts above) is seeded into the Firebase emulators and
persisted across restarts in `firebase/emulator-data/` (gitignored).
The emulator hosts bind `0.0.0.0` so a physical phone on the same network /
Tailscale can reach the local stack during development.

### Build the APK

Production build (points at the Render backend):

```bash
cd mobile_app
flutter build apk --release --split-per-abi --target-platform android-arm64 \
  --obfuscate --split-debug-info=build/debug-info \
  --dart-define=USE_EMULATOR=false \
  --dart-define=API_BASE_URL=https://mon-campus-backend.onrender.com/api \
  --dart-define=FIREBASE_API_KEY=<from android/app/google-services.json> \
  --dart-define=FIREBASE_APP_ID=1:143692948289:android:26b7b1355cebb000f537c0 \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=143692948289
```

The light arm64 release APK is ~34 MB. It is signed with the debug key for
the demo; a shared release keystore is planned after the demo.

### Linux desktop (Fedora)

Same Flutter codebase, old design, sidebar layout at >= 820 px wide
(mobile layout below). Firebase has no official Linux implementation,
so Linux auth uses the Identity Toolkit REST API directly
(`signInWithPassword` + refresh token in KDE Wallet/libsecret via
`secret-tool`, 0600 file fallback in `~/.config/mon-campus/`); the
backend receives the same Firebase ID token as on Android.

```bash
sudo dnf install clang cmake ninja-build pkgconf-pkg-config gtk3-devel mpv-libs
cd mobile_app
flutter config --enable-linux-desktop
flutter build linux --release \
  --dart-define=USE_EMULATOR=false \
  --dart-define=API_BASE_URL=https://mon-campus-backend.onrender.com/api \
  --dart-define=FIREBASE_API_KEY=<from android/app/google-services.json> \
  --dart-define=FIREBASE_APP_ID=1:143692948289:android:26b7b1355cebb000f537c0 \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=143692948289
bash tool/package_linux.sh   # dist/mon-campus-linux-x64.tar.gz
tar xzf dist/mon-campus-linux-x64.tar.gz
./mon-campus-linux/mon-campus.sh            # or: .../mon-campus.sh /timetable
```

Desktop v1 differences (absent from the UI, never dead buttons):
no camera scan (manual FACNA code), no FCM push (in-app inbox +
60 s polling), no home-screen widgets, no assistant microphone/TTS,
course PDFs open in the system reader (pdfx has no Linux build),
local music = a user-chosen folder scanned recursively, audio via
just_audio_media_kit/libmpv (bundled into the tar.gz when found on
the build machine, else `mpv-libs` above). Without libmpv the app
still starts; only music playback is unavailable.

### Tests

```bash
cd mobile_app && flutter analyze && flutter test   # 72 tests
cd backend && npx tsc --noEmit && npm test         # 10 tests (emulators up)
cd admin_web && npm run build
```

## Production notes

- Backend env on Render: Firebase service account JSON, `GEMINI_API_KEY`,
  and for course PDFs `SUPABASE_URL`, `SUPABASE_SERVICE_KEY`,
  `SUPABASE_BUCKET=cours`.
- A keep-alive ping hits `/health` every 10 minutes (Render free tier).
- YouTube background audio uses direct stream extraction: unofficial,
  may break when YouTube changes its player; the app falls back with a
  friendly message. Fine for demo/internal use, review before any
  Play Store publication.

## Repository

- `mobile_app/` — Flutter app (student / professor / club-admin interfaces)
- `admin_web/` — React dashboard
- `backend/` — Express API
- `firebase/` — emulator config, Firestore rules and indexes
- `run_demo.sh` — one-command local stack
