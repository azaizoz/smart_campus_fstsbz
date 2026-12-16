# Mon Campus — Smart Campus for FST Sidi Bouzid

<p align="center">
  <img src="mobile_app/assets/logo-mark.png" alt="Mon Campus logo" width="180">
</p>

Mon Campus is the digital campus platform for students, professors and the administration of the **Faculty of Sciences and Technologies of Sidi Bouzid (FST Sidi Bouzid), Tunisia**.

Built for the **IZ Academy hackathon (5–6 December 2026)**.

- 📱 **Mobile app (Android)** — students (and professors, for QR attendance)
- 🖥️ **Admin / Professor dashboard (web)** — administration and professors
- ⚙️ **Backend (API)** — Express + Firebase Admin SDK; it checks every sensitive action

## Try it now

### Live demo

| Service | URL |
|---|---|
| Backend API | https://mon-campus-backend.onrender.com |
| Backend health check | https://mon-campus-backend.onrender.com/health |
| Admin dashboard | https://mon-campus-admin.onrender.com |

> Render's free tier puts the backend to sleep after ~15 minutes without traffic. The first request can take 30–60 seconds to wake it up — wait and retry once. The mobile app retries automatically once the backend is warm.

### Android app (APK)

1. **Get the APK** — download `mon-campus-v1.1.1.apk` from the [latest release](https://github.com/azaizoz/smart_campus_fstsbz/releases/latest), or [build it yourself](#build-the-apk).
2. **Uninstall any older Mon Campus build first.** Android refuses to install the APK over an older build signed with a different key ("the package is in conflict with a package already present").
3. Install the APK (allow "Install unknown apps" for your browser or file manager when asked).
4. Log in with a demo account below.

### Demo accounts

Password for every demo account: `DemoPassword2026!`

| Role | Email |
|---|---|
| Admin | `admin@moncampus.local` |
| Professor (demo) | `prof.one@moncampus.local`, `prof.two@moncampus.local` |
| Professor (real) | `<slug>@moncampus.local` for each of the 45 real FSTSBZ professors (see `backend/src/scripts/seedTimetables.ts`) |
| Student — SI1 | `student.si1g1@moncampus.local` … `student.si1g5@moncampus.local` (SI1-Gr1 to SI1-Gr5) |
| Student — TIC1 | `student.tic1g1@moncampus.local` … `student.tic1g3@moncampus.local` (TIC1-Gr1 to TIC1-Grp3) |
| Student — TIC2 | `student.tic2g1@moncampus.local` (TIC2-Gr1) |
| Student (demo) | `student.one@moncampus.local`, `student.two@moncampus.local`, `student.three@moncampus.local` |

> Demo accounts use `@moncampus.local` addresses. They have no real mailbox, so password-reset emails cannot reach them. All demo data is fictional.

**First things to try** (as `student.si1g1@moncampus.local`): the SI1-Gr1 timetable, **Salle libre** (free rooms), **Rappel examen** (exams + countdown), **Mes matières**, **Clubs**, and the **Assistant IA**.

## Features

### Students — mobile app

- **Registration** — students create their own account from the login screen (name, email, password, group).
- **Timetable** — the real FSTSBZ S1 2026/2027 timetables: 9 groups, 27 courses, 246 sessions.
- **QR attendance** — scan the professor's QR code (signed token, rotates every 60 s) or type the 6-digit code.
- **Grades** — TP 20% + DS 30% + Examen 50%, visible once the professor publishes them.
- **Ftouri** — canteen tickets: 5 tickets = 1 DT (student) / 2 DT (personnel).
- **Salle libre** — free rooms for a chosen day and time slot.
- **Rappel examen** — upcoming exams with countdown; one tap adds a reminder.
- **Notifications** — push notifications + in-app inbox (cancellations, new sessions, grades, exams).
- **Clubs** — browse faculty clubs and join / leave.
- **Announcements, reminders, support** — targeted announcements, personal reminders, help tickets answered by the admin.
- **Mes matières** — every subject with its TP/DS/Examen average and the formula breakdown.
- **Offline mode** — timetable, grades, announcements and exams stay readable without a connection; actions made offline are queued and synced when the connection returns.
- **Plus & settings** — profile, notifications, exams, Ftouri, clubs, support, language (FR/AR) and light/dark/system theme.
- **Assistant IA** — answers timetable, grades and Ftouri questions (local intents + Gemini fallback).
- **Forgot password** — reset link sent by email.

### Professors — mobile app + dashboard

- Dashboard organised in tabs — **Emploi / Devoirs (DS & exams) / Notes / Classes**.
- Timetable of their own courses, with a QR code generator per session.
- **Classes & presence** — per class (group × subject) and per session, a presence sheet auto-filled from QR scans, with manual present/absent correction, mark-all-present, validation, and per-student absence counters; presences and absences are recorded in the database when the session happens.
- Cancel / restore a session (students are notified automatically).
- Enter and publish grades; see the list of upcoming DS exams above the grades.
- Browse clubs, read announcements, receive notifications.

### Administration — dashboard

- Manage users (role filters — students / professors / admins — plus search by name, matricule, email or group), departments, groups, courses and timetable slots (with a free-room picker).
- Create exams, clubs and announcements; validate Ftouri tickets; answer support tickets.
- See all grades, attendance sessions and club members.

## Key rules

- Students register themselves from the mobile app (name, email, password, group) — `POST /api/auth/register`. Admin validation of new signups is on the roadmap.
- A student sees only their own data and the timetable of their group.
- A professor sees only their own courses and sessions.
- The administration has wider permissions.
- The **backend checks every sensitive action**. Hiding a button in the UI is not enough.
- Security is **default deny** with least privilege.
- Campus timezone: `Africa/Tunis`.

## Architecture

```text
 Flutter app (Android)  --->\
                             >---> Backend (Express, Render) ---> Firebase Auth + Firestore
 React dashboard (web)  --->/        (project: mon-compus)
```

- The apps log in with Firebase Auth and send the ID token to the backend (`Authorization: Bearer <token>`).
- The backend uses the Firebase Admin SDK. The Admin SDK bypasses Firestore Security Rules, so the backend checks roles and ownership itself.
- Firestore Security Rules are an extra layer. Clients cannot write sensitive data directly.
- Local development uses the Firebase Emulator Suite (see below); production uses the real `mon-compus` Firebase project.

## Tech stack

| Part | Technologies |
|---|---|
| Mobile app | Flutter, Dart, Riverpod, GoRouter, Firebase Messaging, Arabic + French (RTL), package `tn.fstsbz.moncampus` |
| Dashboard | React, TypeScript, Vite, Tailwind CSS |
| Backend | Node.js 22, TypeScript, Express, Firebase Admin SDK, Zod, Gemini API (chatbot) |
| Firebase | Authentication, Cloud Firestore, Cloud Messaging (Spark plan) |
| Hosting | Render (backend web service + admin static site, Blueprint in `render.yaml`) |

## Project structure

```text
smart-campus/
├── render.yaml     Render Blueprint (backend + admin site)
├── run_demo.sh     One command to start emulators + backend + dashboard (+ app)
├── firebase/       Emulator config, Firestore rules + indexes, rules tests
├── backend/        Express API, seed scripts, tests
├── admin_web/      React dashboard for admin and professors
├── mobile_app/     Flutter Android app for students
└── docs/           API contracts and Firestore schema contract
```

Useful documents:

- `docs/api_contracts.md` — the API endpoints.
- `docs/firestore_schema_contract.md` — Firestore collections.

## Run it locally

Prerequisites: Node.js 22 + npm, Java 21 (for the Firebase Emulator), Flutter (stable), Android Studio + Android SDK + one AVD.

Install dependencies once (from the project root):

```bash
npm --prefix firebase install
npm --prefix backend install
npm --prefix admin_web install
cd mobile_app && flutter pub get && cd ..
```

Start everything with one command:

```bash
./run_demo.sh
```

This starts the Firebase emulators (Auth `127.0.0.1:9099`, Firestore `127.0.0.1:8080`, Emulator UI http://127.0.0.1:4000), seeds the demo data, starts the backend (http://localhost:4001) and the dashboard (http://localhost:5173), and optionally launches the Android app. Use `./run_demo.sh --no-app` to skip the app.

> Emulator data is persisted across restarts (import/export on exit, `firebase/emulator-data/`, gitignored) when the stack is stopped cleanly with Ctrl+C.

To run the app on a physical phone over USB, use `adb reverse` (ports 9099, 8080, 4001) with `EMULATOR_HOST=127.0.0.1` — see `mobile_app/lib/core/config/app_config.dart`.

Check the backend:

```bash
curl -i http://127.0.0.1:4001/health
```

You should see `HTTP 200` and `{"status":"ok","project":"mon-compus","timezone":"Africa/Tunis"}`.

## Build the APK

From the project root:

```bash
cd mobile_app
API_KEY=$(python3 -c "import json;d=json.load(open('android/app/google-services.json'));print([c['api_key'][0]['current_key'] for c in d['client'] if c['client_info']['android_client_info']['package_name']=='tn.fstsbz.moncampus'][0])")
flutter build apk --release \
  --dart-define=USE_EMULATOR=false \
  --dart-define=API_BASE_URL=https://mon-campus-backend.onrender.com/api \
  --dart-define=FIREBASE_API_KEY=$API_KEY \
  --dart-define=FIREBASE_APP_ID=1:143692948289:android:26b7b1355cebb000f537c0 \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=143692948289
```

The APK is built at `mobile_app/build/app/outputs/flutter-apk/app-release.apk`.

> The release APK is currently signed with the debug key (see `mobile_app/android/app/build.gradle.kts`). That is fine for demo distribution, but a real release keystore is required before publishing to the Play Store — and all testers must uninstall older builds signed with a different key first.

## Deployment (Render)

The project deploys from the `main` branch of https://github.com/azaizoz/smart_campus_fstsbz via the Blueprint in `render.yaml`:

- **mon-campus-backend** — Node web service (`backend/`), health path `/health`.
- **mon-campus-admin** — static site (`admin_web/`).

Secrets are set in the Render dashboard, never in Git: `FIREBASE_SERVICE_ACCOUNT_JSON`, `GEMINI_API_KEY`, `QR_MASTER_SECRET_V1`, `VITE_FIREBASE_API_KEY`.

Seed the production database after deploying (from `backend/`):

```bash
FIREBASE_SERVICE_ACCOUNT_JSON="$(cat ~/.config/mon-campus/service-account.json)" USE_EMULATOR=false npx tsx src/scripts/seedProduction.ts
```

## Troubleshooting

- **"There is no user record" on login.** Typo in the email (`moncampus`, not `moncompus`), or the emulator was restarted and the seed data is gone — run the seed again.
- **A port is already used.** Check `ss -ltn | grep -E ':(9099|8080|4000|4001|5173)\b'` — 9099/8080/4000 are the emulators, 4001 the backend, 5173 the dashboard. Kill a stale backend with `fuser -k 4001/tcp` before re-running `run_demo.sh`.
- **The Android emulator is not detected.** Run `flutter devices`. `flutter doctor` may warn about several `adb` binaries.
- **APK install fails ("package is in conflict with a package already present").** Uninstall the older Mon Campus build first, then install the APK.
- **First login after idle fails.** The Render free tier sleeps; warm it with `curl https://mon-campus-backend.onrender.com/health` and retry.
- **No notification in the emulator.** Real push needs a production APK + real Firebase. In the emulator, notifications land in the in-app inbox (`notification_outbox` in Firestore).
- **Gradle / Android build errors.** The project uses the new Android Gradle Plugin style (see `mobile_app/android/app/build.gradle.kts`). Do not copy old tutorials that use `kotlinOptions`.

## Security notes

- No secrets in Git or in client code. Keep `.env` files and the service-account key local (the key lives at `~/.config/mon-campus/service-account.json`, never in the repo).
- The backend verifies roles, account status and ownership for sensitive actions.
- The Admin SDK bypasses Firestore Rules, so backend checks are required.
- `npm audit` shows vulnerability warnings. **Do not run `npm audit fix --force`.** It can change dependency versions and break the project.
- The release APK is signed with the debug key — see [Build the APK](#build-the-apk).
- Demo accounts are fictional and must be deleted/disabled before any real use.

## Roadmap

Next, in order:

- **Academic calendar** — holidays, semester dates, exam and vacation dates.
- **Admin validation** — new signups wait for admin approval before they can log in.
- **Rappel du soir** — nightly reminder of tomorrow's exams.

Later: a real release keystore and Play Store publication.

## Team

Built during the IZ Academy hackathon (December 2026) by the Mon Campus team, FST Sidi Bouzid.
