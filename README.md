# Mon Campus — Smart Campus for FST Sidi Bouzid

<p align="center">
  <img src="mobile_app/assets/logo-mark.png" alt="Mon Campus logo" width="180">
</p>

<p align="center">
  <strong>One app for students, professors, club admins and the administration
  of the Faculty of Sciences and Technologies of Sidi Bouzid (FSTSBZ), Tunisia.</strong>
</p>

<p align="center">
  <a href="https://github.com/azaizoz/smart_campus_fstsbz/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/azaizoz/smart_campus_fstsbz"></a>
  <img alt="Platforms" src="https://img.shields.io/badge/platforms-Android%20%7C%20Windows%20%7C%20Linux-blue">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-Dart-02569B">
</p>

Mon Campus replaces scattered timetables, paper attendance, hard-to-find course
PDFs and unofficial club channels with one connected system: a Flutter app
(Android, Windows and Linux from the same codebase), a Node/Express backend,
a React administration dashboard, Firebase Auth/Firestore/FCM and private
Supabase storage for course PDFs.

Built for the **IZ Academy hackathon (5–6 December 2026)** and developed since
into a complete V2 used with real FSTSBZ data — including the full SI2-Gr1
semester-1 timetable (27 sessions) and 44 published course PDFs.

**Current release: [v1.3.24](https://github.com/azaizoz/smart_campus_fstsbz/releases/tag/v1.3.24)**
(25 December 2026).

## Download

| Platform | File | Size | Install |
|---|---|---|---|
| 🤖 Android | [`mon-campus-v1.3.24-android.apk`](https://github.com/azaizoz/smart_campus_fstsbz/releases/download/v1.3.24/mon-campus-v1.3.24-android.apk) | ~34 MB | Download the APK and install it (allow installs from your browser/files app if Android asks). If Android reports a signing conflict with an older build, uninstall the old one first. |
| 🪟 Windows | [`mon-campus-v1.3.24-windows-x64.zip`](https://github.com/azaizoz/smart_campus_fstsbz/releases/download/v1.3.24/mon-campus-v1.3.24-windows-x64.zip) | ~34 MB | Unzip anywhere and run `mon_campus.exe`. If SmartScreen warns, choose **More info → Run anyway**. YouTube uses the official embedded player (WebView2, included in modern Windows) — no `yt-dlp`/`ffmpeg` bundled any more. |
| 🐧 Linux | [`mon-campus-v1.3.24-linux-x64.tar.gz`](https://github.com/azaizoz/smart_campus_fstsbz/releases/download/v1.3.24/mon-campus-v1.3.24-linux-x64.tar.gz) | ~17 MB | `tar xzf mon-campus-v1.3.24-linux-x64.tar.gz`, then run `./mon-campus-linux/mon_campus`. The binary sets up its bundled `libmpv` itself, so every launch path (direct, wrapper, file manager) behaves the same. |

All builds talk to the production backend. The admin dashboard is on the web:

| Service | URL |
|---|---|
| Admin dashboard | https://mon-campus-admin.onrender.com |
| Backend API | https://mon-campus-backend.onrender.com |
| Backend health check | https://mon-campus-backend.onrender.com/health |

> The backend runs on Render's free tier and can take 30–60 seconds to wake
> after idle; a keep-alive ping hits `/health` every 10 minutes. The app shows
> cached data meanwhile — offline is silent, with no alarming banners.

### Demo accounts

Fictional demo data (`@moncampus.local` addresses have no real mailbox).
Password for every demo account: `DemoPassword2026!`

| Role | Email |
|---|---|
| Admin | `admin@moncampus.local` |
| Professor | `prof.one@moncampus.local`, `prof.two@moncampus.local`, plus `<slug>@moncampus.local` for the real FSTSBZ professors |
| Student | `student.si2g1@moncampus.local` (real SI2-Gr1 timetable + cours), `student.si1g1` … `student.si1g5`, `student.tic1g1` … `student.tic1g3`, `student.tic2g1`, `student.one/two/three` |
| Club admin | `club.air@moncampus.local`, `club.acm@moncampus.local`, `club.evox@moncampus.local` |

## What's new in v1.3.24

- **Round bubble with Pomodoro ring** — outside **Focus**, the floating
  bubble is round again, with a ring around it that shrinks with the
  Pomodoro time left (sky in focus, green in break, yellow when paused).
  **Tap = play/pause only** (local music if a song is loaded, otherwise the
  timer); **long-press opens Focus**. Drag, snap-to-edge and dismiss are
  unchanged, and the bubble also shows while the timer runs without music.
- **Timer strip returns to Pomodoro** — in **Musique**, tapping the Focus
  ring/label in the compact timer strip goes back to the Pomodoro page;
  the reset and pause/play buttons keep their behaviour.
- **Back arrow fixed** — opening Focus from the bubble no longer replaces
  the navigation stack, so the back arrow returns to the previous page
  (Accueil fallback), on phone and desktop top bar alike.
- **More room for the music lists** — the "Lecteur YouTube officiel"
  title/subtitle and the amber info banner are gone (only the track name
  stays), and the YouTube and local-music rows, tabs, search and player
  controls are compacted: about 5 YouTube rows and 6 local songs are now
  visible instead of 2–3, with no function removed.
- **Official YouTube player (Android + Windows)** — unchanged from
  v1.3.23: visible IFrame player in Focus/Musique, timer pinned while
  scrolling, add-by-link only, leaving/locking pauses keeping position,
  no extraction/download/background/search, no `yt-dlp`/`ffmpeg` bundled
  (WebView2, included in modern Windows).
- **Linux unchanged** — it keeps its previous YouTube behaviour
  (yt-dlp search/download/background playback and the round bubble).

## Features

Roles are strictly separate: student, professor and club admin each have
their own shell and cannot reach each other's screens.

### 🎓 Students

- **Accueil** — next course, announcements, DS countdown, morning briefing
  with mood check-in, quick tiles (Emploi, Salles libres, Clubs, Assistant IA,
  Calculatrice).
- **Emploi du temps** — real FSTSBZ timetables (Lun–Sam), professor name per
  session, cancellations shown in pink, and a **presence dot** (green present /
  pink absent) on each session.
- **QR attendance** — scan the professor's rotating signed QR (60 s, HMAC) or
  type the 6-digit code. The professor shows, the student scans.
- **Ma présence** — overall and per-subject attendance rate, recent sessions,
  warning under 70%.
- **Mes notes** — TP 20% + DS 30% + Examen 50%, missing components reweighted,
  formula breakdown, general average and mention, professor name per matière.
- **Cours PDF** — the professor's course PDFs per subject, open/download,
  cached per account for offline reading.
- **Assistant IA (compagnon)** — a study and psychological companion speaking
  Tunisian Darija (Arabic script), Arabic or French. Course questions are
  answered **only from the professor's PDFs, with `[صفحة N]` page citations**;
  other topics get a clearly labelled general explanation; questions about
  your own timetable/grades/DS/Ftouri/presence are answered locally from your
  data with no quota. Morning briefing, DS revision plan, quiz from the
  course, grade calculator, absence alert, free-room finder, voice reader and
  voice commands. Cap: 30 AI explanations/day/student.
- **Clubs** — the real faculty clubs (**AIR FST**, **ACM FSTSBZ**, **Club
  Evox**) with activities, member roles, publications feed and join links.
- **Focus (Pomodoro + music)** — subject-linked timer (25/5, 50/10, custom,
  4 cycles + long break), local stats and streak, a full local music player
  (all phone songs, newest/A–Z/manual order, shuffle/repeat), **official YouTube player**
  (Android/Windows, visible in Focus, pauses when you leave) and a
  personal list synced to your account (deletions stay deleted), bundled
  ambient loops (rain/library/sea). Music follows the timer: plays in focus,
  pauses in breaks.
- **Calculatrice Casio** — a faithful COMP-mode Casio: ALPHA variables
  A B C D E F X Y M with STO/RCL and M+/M−, fraction templates, real DMS
  conversion, SHIFT+AC=OFF, account-bound history. Pure Dart, zero packages,
  fully offline.
- **Android home-screen widgets** — Prochain cours, Emploi du jour, Prochain
  DS, Focus + Musique, from a local snapshot. Grades never appear in widgets;
  logout clears them to a login prompt.
- **Ftouri** canteen tickets, **Salle libre**, exam reminders, announcements,
  support tickets, and a notifications inbox where **every notification opens
  the place it is about**.
- **Offline mode** — cached data carries the app; offline actions queue in an
  outbox and sync on reconnect. Friendly error messages only, never raw
  technical text. FR/AR, light/dark/system theme.

### 👨‍🏫 Professors

A dedicated, more professional interface (pétrole/brass identity), fully
separate from the student one — Accueil · Emploi · Mes cours · Classes · Plus:

- **Mes cours** — upload course PDFs, target classes, publish or keep as draft
  (drafts are invisible to students and to the AI), view/download counters,
  students notified on publish.
- **Classes & Présence** — presence sheets only for sessions that happen,
  rotating QR generation, manual present/absent correction with audit,
  absence alerts.
- **Emploi** — sessions, DS/exams, cancel/restore a session.
- Grade entry and publishing, announcements to own classes only.
- **Focus + music** kept, with professor activities (préparation de cours,
  correction, recherche, lecture).

### 🏆 Club admins

A completely separate space: own club page customisation (cover/profile
uploads, descriptions, links), member list with roles (Président, Vice-président,
Secrétaire, Trésorier, Membre), and **publications** (événement / recrutement /
annonce) that notify all students and professors and appear in the
Clubs → Actualités feed. Professors can join clubs too.

### 🖥️ Administration — dashboard

User management with role filters and search, timetable/groups/rooms/subjects,
exams and grades, announcements, clubs, support replies, audit log, and a
professor space for the same teaching work on the web.

### 💻 Desktop (Windows & Linux)

Same Flutter codebase with a real desktop layout — not a stretched phone
screen: role sidebar, Focus in three columns, Musique as table + queue +
player bar with fullscreen, Calculatrice lengthwise (variables centre, history
right), Présence on one page. Differences from Android, absent from the UI
rather than dead buttons: no home-screen widgets, no push (in-app inbox),
no camera scan (manual code instead), no assistant microphone, course PDFs
open in the system reader on Linux, local music from a chosen folder.

**YouTube on desktop**: on **Windows** it uses the official embedded
IFrame player (WebView2), add-by-link only, pausing when you leave Focus.
On **Linux** it still uses bundled **yt-dlp**: paste a URL to listen or
download M4A/MP3 into `Documents/MonCampus/Musique`; downloaded tracks
appear in the local list with a YouTube badge.

## Tech stack

| Layer | Tech |
|---|---|
| App | Flutter (Dart) — Android, Windows, Linux; Riverpod, go_router |
| Audio | just_audio + audio_service (Android media session), media_kit/libmpv (desktop), official YouTube IFrame player (Android/Windows), yt-dlp + ffmpeg (Linux YouTube only) |
| Dashboard | React + Vite + Tailwind |
| Backend | Node.js, Express, TypeScript, Firebase Admin SDK, zod validation, unpdf (PDF text extraction) |
| Data | Firestore, Firebase Auth, FCM push, Supabase Storage (private bucket, course PDFs) |
| AI | Gemini (server-side key, per-student daily cap, answer cache) + local intents |
| Hosting | Render (backend + dashboard), GitHub releases (app builds) |

The app is kept **lite** on purpose: light animations only, repaint isolation,
split-per-ABI arm64 APK (~35 MB), and no heavy packages — the Casio
calculator and the bubble player add zero dependencies.

## Security

- **Server is the only door**: clients never write sensitive data directly.
  Firestore rules are default-deny; role and `isActive` live in Firebase custom
  claims checked by `requireAuth`/`requireRole` on every route.
- **Account isolation**: switching accounts invalidates personal providers;
  every personal local store (stats, lists, downloads, widgets) is uid-scoped,
  so one account never sees another's data on the same phone.
- **Anti-spam / anti-bot** (Security Phases A–C, v1.3.6–v1.3.9): per-IP and
  per-account rate limits (register, AI, uploads, support, publications,
  announcements), registration honeypot + minimum fill time + disposable-email
  blocklist + weak-password rejection, course-upload quotas, an abuse journal
  with hashed IPs, production CORS, dashboard security headers/CSP, cleartext
  HTTP off in production builds, dependency audit and a clean gitleaks scan.
- **Uploads are validated by content** (magic bytes), not by file extension;
  course PDFs live in a **private** Supabase bucket and are served through the
  backend only.
- **QR attendance tokens** are HMAC-signed and rotate every 60 seconds;
  attendance records and secrets are server-only.
- No secrets in this repo: service-account keys, API keys and `.env` files are
  gitignored and live only in Render environment variables / local config.
- Known demo state, by design until the production-ready pass: demo accounts
  with a shared password and debug-key-signed APKs. Both are removed/replaced
  together before a real opening; App Check/CAPTCHA will be added if needed
  after that.

> Android and Windows use the official YouTube embedded player. The Linux
> build still uses unofficial yt-dlp extraction, which can break when
> YouTube changes its player; review before any Play Store publication.

## Run locally

Prerequisites: Node.js, Flutter, Firebase CLI, Java (for the emulators).

```bash
./run_demo.sh            # emulators + backend (4001) + dashboard (5173) + app
./run_demo.sh --no-app   # same without launching the mobile app
```

Local demo data is seeded into the Firebase emulators and persisted across
restarts in `firebase/emulator-data/` (gitignored). Emulator hosts bind
`0.0.0.0` so a physical phone on the same network/Tailscale can reach the
local stack during development.

### Build the APK (production)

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

> ⚠️ A plain `flutter build` uses local-emulator defaults
> (`USE_EMULATOR=true`, `10.0.2.2`) and login will fail on a real phone.
> Always pass the production defines above for a production build.

### Build for Linux

```bash
sudo dnf install clang cmake ninja-build pkgconf-pkg-config gtk3-devel mpv-libs
cd mobile_app
flutter config --enable-linux-desktop
bash tool/build_linux_prod.sh   # production defines + bundle guard, then packages
```

`build_linux_prod.sh` always builds with production defines and verifies the
bundle (production URL present, no local config) before replacing
`~/mon-campus-linux` — added after a local-config bundle once shipped by
mistake. Linux auth uses the Firebase Identity Toolkit REST API directly
(refresh token in KDE Wallet/libsecret, 0600 file fallback), since Firebase
has no official Linux implementation; the backend receives the same ID token
as on Android.

### Build for Windows

Windows builds run on GitHub Actions (`.github/workflows/`) and produce
the release zip (~34 MB, no yt-dlp/ffmpeg — official YouTube player).

### Tests

```bash
cd mobile_app && flutter analyze && flutter test   # 155 tests
cd backend && npx tsc --noEmit && npm test
cd admin_web && npm run build
```

## Repository layout

- `mobile_app/` — Flutter app (student / professor / club-admin, Android + desktop)
- `admin_web/` — React administration/professor dashboard
- `backend/` — Express API (the only door to sensitive data)
- `firebase/` — emulator config, Firestore rules and indexes
- `.github/workflows/` — Windows build (official YouTube player, no yt-dlp)
- `run_demo.sh` — one-command local stack

## Roadmap

- Official pilot with one group (SI2-Gr1 is already seeded and ready), then
  faculty-wide rollout.
- Production-ready pass: remove demo accounts/shared password, shared release
  keystore, Firebase key restriction, 2FA, App Check/CAPTCHA if needed.
- Digital student card (static ID photo + rotating QR — no biometrics),
  statistics and early dropout warning for the administration.
- More student-experience tools in the Pomodoro/music/calculator spirit:
  DS revision plans, flashcards from cours, exam-grade calculator, absence
  warnings.

---

Made by **Mohamed Aziz Riahi** ([@azaizoz](https://github.com/azaizoz)) for
FST Sidi Bouzid. 🇹🇳

## License

Mon Campus is open-source software licensed under the [MIT License](LICENSE).
