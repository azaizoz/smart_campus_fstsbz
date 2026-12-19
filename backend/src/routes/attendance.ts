import { Router } from 'express';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { CAMPUS_TIMEZONE, env } from '../config/env.js';
import { adminDb } from '../config/firebase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { writeAuditLog } from '../services/audit.js';
import {
  QR_WINDOW_SECONDS,
  displayCode,
  generateCode6,
  parseQrToken,
  secondsLeftInWindow,
  signQrToken,
  verifyQrSignature,
  windowExpiresAtMs,
  windowIndexFor,
} from '../services/attendanceQr.js';

/**
 * QR attendance (Phase 4, first Amine integration batch).
 *
 * Implements the endpoints already reserved in `docs/api_contracts.md`:
 *   POST /api/attendance/sessions
 *   GET  /api/attendance/sessions
 *   GET  /api/attendance/sessions/:id
 *   GET  /api/attendance/sessions/:id/qr
 *   POST /api/attendance/scan
 *   POST /api/attendance/sessions/:id/close
 *   GET  /api/attendance/classes        (professor classes + rates)
 *   GET  /api/attendance/sheet          (roster + states per session)
 *   PUT  /api/attendance/mark           (manual present/absent)
 *   POST /api/attendance/sheet/validate (manual sheet, records absents)
 *   POST /api/attendance/sheet/mark-all (whole roster present, one batch)
 *   GET  /api/attendance/mine          (student own presence summary)
 *
 * Storage (collections already reserved in `firebase/firestore.rules` and
 * `firebase/firestore.indexes.json` — no rules change was needed):
 * - `attendance_sessions/{id}` — one open session per timetable entry + date.
 *   Clients may read it only via the backend (professor owner / admin).
 * - `attendance_session_secrets/{sessionId}` — current + previous 60 s code.
 *   Server-only: Firestore rules deny ALL client read/write here.
 * - `attendance_records/{sessionId}_{studentUid}` — one record per student
 *   per session. The deterministic doc id makes a duplicate scan a single
 *   Firestore transaction read (`deja`), not a race.
 *
 * Scan outcomes mirror Amine's `marquerPresence` (`ok` / `deja` / `expire` /
 * `invalide`), but the checks run on the trusted backend against signed
 * tokens and persisted records — not against an in-memory list.
 * - `ok`: signed token valid for the currently issued window, first scan.
 * - `deja`: the student already has a record for this session.
 * - `expire`: the code belongs to a rotated (previous) window, or the
 *   session was closed.
 * - `invalide`: unknown session, bad signature, future window, or a code
 *   that was never issued for the student's group.
 *
 * Amine's manual-entry fallback is kept: a student may type the 6-digit
 * `FACNA-XXXXXX` code shown under the QR. It is resolved server-side
 * against the open sessions of the student's own group only.
 */

export const attendanceRouter = Router();

attendanceRouter.use(requireAuth);

const SessionDateSchema = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'sessionDate must be YYYY-MM-DD')
  .optional();

function todayInTunis(): string {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: CAMPUS_TIMEZONE,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(new Date());
}

type FirestoreData = FirebaseFirestore.DocumentData;

function toIso(value: unknown): string | null {
  if (value == null) return null;
  if (typeof value === 'string') return value;
  if (value instanceof Date) return value.toISOString();
  if (typeof (value as { toDate?: unknown }).toDate === 'function') {
    return (value as { toDate: () => Date }).toDate().toISOString();
  }
  return null;
}

function publicSession(id: string, data: FirestoreData): Record<string, unknown> {
  return {
    id,
    timetableEntryId: data.timetableEntryId,
    courseId: data.courseId,
    courseCode: data.courseCode,
    courseTitleFr: data.courseTitleFr,
    courseTitleAr: data.courseTitleAr,
    professorId: data.professorId,
    professorNameFr: data.professorNameFr,
    professorNameAr: data.professorNameAr,
    groupId: data.groupId,
    roomLabel: data.roomLabel,
    sessionType: data.sessionType,
    sessionDate: data.sessionDate,
    dayOfWeek: data.dayOfWeek,
    startMinute: data.startMinute,
    endMinute: data.endMinute,
    status: data.status,
    presentCount: data.presentCount ?? 0,
    absentCount: data.absentCount ?? 0,
    source: data.source ?? 'qr',
    startedAt: toIso(data.startedAt),
    closedAt: toIso(data.closedAt),
    validatedAt: toIso(data.validatedAt),
  };
}

function publicRecord(data: FirestoreData): Record<string, unknown> {
  return {
    sessionId: data.sessionId,
    studentId: data.studentId,
    studentCode: data.studentCode,
    studentFullNameFr: data.studentFullNameFr,
    studentFullNameAr: data.studentFullNameAr,
    scannedAt: toIso(data.scannedAt),
    scannedAtMs: data.scannedAtMs,
    status: data.status,
    markedBy: data.markedBy ?? 'qr',
  };
}

async function loadSessionOr404(id: string, res: import('express').Response): Promise<FirestoreData | null> {
  const snap = await adminDb.collection('attendance_sessions').doc(id).get();
  if (!snap.exists) {
    res.status(404).json({ error: 'NOT_FOUND', message: 'Attendance session not found.' });
    return null;
  }
  return snap.data()!;
}

function assertSessionOwner(session: FirestoreData, req: import('express').Request, res: import('express').Response): boolean {
  const actor = req.actor!;
  if (actor.role === 'admin') return true;
  if (actor.role === 'professor' && session.professorId === actor.uid) return true;
  res.status(403).json({ error: 'FORBIDDEN', message: 'You do not own this attendance session.' });
  return false;
}

// --- Classes & presence sheets (professor) ---
// A class is a (group x course) the professor teaches, derived from his
// timetable entries. A sheet is one session occurrence
// (timetableEntryId + sessionDate): the group roster joined with the
// attendance records. Absences are recorded in the DB when the session is
// closed (QR) or validated manually; a session that never happened (or was
// cancelled) fabricates no absences.

interface RosterStudent {
  uid: string;
  studentCode: string | null;
  fullNameFr: string;
  fullNameAr: string;
  groupId: string;
}

function millis(value: unknown): number {
  if (value == null) return 0;
  if (typeof value === 'number') return value;
  const v = value as { toMillis?: unknown; toDate?: unknown };
  if (typeof v.toMillis === 'function') return (v.toMillis as () => number)();
  if (typeof v.toDate === 'function') return (v.toDate as () => Date)().getTime();
  return 0;
}

async function loadRoster(groupId: string): Promise<RosterStudent[]> {
  const snap = await adminDb.collection('users').where('role', '==', 'student').get();
  return snap.docs
    .map((d) => ({ uid: d.id, ...(d.data() as FirestoreData) }) as FirestoreData & { uid: string })
    .filter((u) => u.isActive === true && u.groupId === groupId)
    .map((u) => ({
      uid: u.uid as string,
      studentCode: (u.studentCode as string | null) ?? null,
      fullNameFr: u.fullNameFr as string,
      fullNameAr: u.fullNameAr as string,
      groupId: u.groupId as string,
    }))
    .sort((a, b) => String(a.fullNameFr).localeCompare(String(b.fullNameFr)));
}

async function loadOccurrenceSessions(timetableEntryId: string, sessionDate: string) {
  const snap = await adminDb
    .collection('attendance_sessions')
    .where('timetableEntryId', '==', timetableEntryId)
    .get();
  return snap.docs
    .filter((d) => d.data().sessionDate === sessionDate)
    .sort((a, b) => millis(b.data().createdAt) - millis(a.data().createdAt));
}

async function loadOccurrenceRecords(sessionIds: string[]): Promise<FirestoreData[]> {
  if (sessionIds.length === 0) return [];
  const snap = await adminDb
    .collection('attendance_records')
    .where('sessionId', 'in', sessionIds.slice(0, 30))
    .get();
  return snap.docs.map((d) => d.data());
}

function latestRecordByStudent(records: FirestoreData[]): Map<string, FirestoreData> {
  const byStudent = new Map<string, FirestoreData>();
  for (const record of records) {
    const existing = byStudent.get(record.studentId);
    const recordMs = record.markedAtMs ?? record.scannedAtMs ?? millis(record.markedAt);
    const existingMs = existing
      ? (existing.markedAtMs ?? existing.scannedAtMs ?? millis(existing.markedAt))
      : -1;
    if (!existing || recordMs >= existingMs) byStudent.set(record.studentId, record);
  }
  return byStudent;
}

async function loadOwnedEntry(
  entryId: string,
  req: import('express').Request,
  res: import('express').Response,
): Promise<FirestoreData | null> {
  const snap = await adminDb.collection('timetable_entries').doc(entryId).get();
  if (!snap.exists) {
    res.status(404).json({ error: 'NOT_FOUND', message: 'Timetable entry not found.' });
    return null;
  }
  const entry = snap.data()!;
  const actor = req.actor!;
  if (actor.role !== 'admin' && entry.professorId !== actor.uid) {
    res.status(403).json({ error: 'FORBIDDEN', message: 'Only the course professor can access this sheet.' });
    return null;
  }
  return entry;
}

async function isCancelled(entryId: string, sessionDate: string): Promise<boolean> {
  const snap = await adminDb
    .collection('class_cancellations')
    .doc(`${entryId}_${sessionDate}`)
    .get();
  return snap.exists && snap.data()?.isActive === true;
}

async function buildSheet(entryId: string, entry: FirestoreData, sessionDate: string) {
  const [roster, sessions, cancelled, professorRecordsSnap] = await Promise.all([
    loadRoster(entry.groupId),
    loadOccurrenceSessions(entryId, sessionDate),
    isCancelled(entryId, sessionDate),
    adminDb.collection('attendance_records').where('professorId', '==', entry.professorId).get(),
  ]);
  const records = await loadOccurrenceRecords(sessions.map((d) => d.id));
  const latest = latestRecordByStudent(records);

  const absenceTotals = new Map<string, number>();
  for (const doc of professorRecordsSnap.docs) {
    const r = doc.data();
    if (r.courseId === entry.courseId && r.groupId === entry.groupId && r.status === 'absent') {
      absenceTotals.set(r.studentId, (absenceTotals.get(r.studentId) ?? 0) + 1);
    }
  }

  const students = roster.map((student) => {
    const record = latest.get(student.uid);
    return {
      uid: student.uid,
      studentCode: student.studentCode,
      fullNameFr: student.fullNameFr,
      fullNameAr: student.fullNameAr,
      status: record ? (record.status as string) : 'unmarked',
      source: record ? ((record.markedBy as string) ?? 'qr') : null,
      scannedAt: record ? toIso(record.scannedAt) : null,
      absenceTotal: absenceTotals.get(student.uid) ?? 0,
    };
  });
  const latestSession = sessions[0];
  return {
    timetableEntryId: entryId,
    sessionDate,
    courseId: entry.courseId,
    courseCode: entry.courseCode,
    courseTitleFr: entry.courseTitleFr,
    courseTitleAr: entry.courseTitleAr,
    groupId: entry.groupId,
    roomLabel: entry.roomLabel,
    sessionType: entry.sessionType,
    dayOfWeek: entry.dayOfWeek,
    startMinute: entry.startMinute,
    endMinute: entry.endMinute,
    cancelled,
    session: latestSession ? publicSession(latestSession.id, latestSession.data()) : null,
    summary: {
      present: students.filter((s) => s.status === 'present').length,
      absent: students.filter((s) => s.status === 'absent').length,
      unmarked: students.filter((s) => s.status === 'unmarked').length,
      total: students.length,
    },
    students,
  };
}

// Writes an `absent` record for every roster student with no present record
// in this occurrence. Returns the total absent count for the occurrence.
async function recordAbsences(sessionId: string, session: FirestoreData): Promise<number> {
  const roster = await loadRoster(session.groupId);
  const sessions = await loadOccurrenceSessions(session.timetableEntryId, session.sessionDate);
  const records = await loadOccurrenceRecords(sessions.map((d) => d.id));
  const latest = latestRecordByStudent(records);
  const nowMs = Date.now();
  const batch = adminDb.batch();
  let absentCount = 0;
  for (const student of roster) {
    const record = latest.get(student.uid);
    if (record?.status === 'present') continue;
    absentCount += 1;
    if (record?.status === 'absent') continue;
    const ref = adminDb.collection('attendance_records').doc(`${sessionId}_${student.uid}`);
    batch.set(ref, {
      sessionId,
      timetableEntryId: session.timetableEntryId,
      studentId: student.uid,
      studentCode: student.studentCode,
      studentFullNameFr: student.fullNameFr,
      studentFullNameAr: student.fullNameAr,
      professorId: session.professorId,
      courseId: session.courseId,
      courseCode: session.courseCode,
      groupId: session.groupId,
      sessionDate: session.sessionDate,
      windowIndex: null,
      scannedAt: null,
      scannedAtMs: null,
      status: 'absent',
      markedBy: session.source === 'manual' ? 'manual' : 'qr',
      markedAt: FieldValue.serverTimestamp(),
      markedAtMs: nowMs,
      markedByUid: session.professorId,
    });
  }
  await batch.commit();
  return absentCount;
}

async function refreshSessionCounts(sessionId: string): Promise<{ present: number; absent: number }> {
  const snap = await adminDb
    .collection('attendance_records')
    .where('sessionId', '==', sessionId)
    .get();
  let present = 0;
  let absent = 0;
  for (const doc of snap.docs) {
    if (doc.data().status === 'present') present += 1;
    else if (doc.data().status === 'absent') absent += 1;
  }
  await adminDb.collection('attendance_sessions').doc(sessionId).update({
    presentCount: present,
    absentCount: absent,
    updatedAt: FieldValue.serverTimestamp(),
  });
  return { present, absent };
}

// Returns the latest session for the occurrence, creating a manual one when
// the professor marks/validates a sheet without ever opening the QR.
async function ensureSession(entryId: string, entry: FirestoreData, sessionDate: string) {
  const sessions = await loadOccurrenceSessions(entryId, sessionDate);
  if (sessions.length > 0) {
    return { id: sessions[0].id, data: sessions[0].data() as FirestoreData, created: false };
  }
  const ref = adminDb.collection('attendance_sessions').doc();
  const payload: FirestoreData = {
    timetableEntryId: entryId,
    courseId: entry.courseId,
    courseCode: entry.courseCode,
    courseTitleFr: entry.courseTitleFr,
    courseTitleAr: entry.courseTitleAr,
    professorId: entry.professorId,
    professorNameFr: entry.professorNameFr,
    professorNameAr: entry.professorNameAr,
    groupId: entry.groupId,
    roomLabel: entry.roomLabel,
    sessionType: entry.sessionType,
    semester: entry.semester,
    sessionDate,
    dayOfWeek: entry.dayOfWeek,
    startMinute: entry.startMinute,
    endMinute: entry.endMinute,
    status: 'closed',
    source: 'manual',
    presentCount: 0,
    absentCount: 0,
    startedAt: FieldValue.serverTimestamp(),
    closedAt: FieldValue.serverTimestamp(),
    validatedAt: null,
    validatedBy: null,
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  };
  await ref.set(payload);
  return { id: ref.id, data: payload, created: true };
}

function tunisNowParts(): { date: string; isoDay: number; minutes: number } {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: CAMPUS_TIMEZONE,
    weekday: 'short',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  }).formatToParts(new Date());
  const weekday = parts.find((p) => p.type === 'weekday')?.value ?? 'Mon';
  const hour = Number(parts.find((p) => p.type === 'hour')?.value ?? 0) % 24;
  const minute = Number(parts.find((p) => p.type === 'minute')?.value ?? 0);
  const isoDays: Record<string, number> = { Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6, Sun: 7 };
  return { date: todayInTunis(), isoDay: isoDays[weekday] ?? 1, minutes: hour * 60 + minute };
}

function addDays(dateStr: string, days: number): string {
  const [y, m, d] = dateStr.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d + days)).toISOString().slice(0, 10);
}

// --- Open a session for a timetable entry (professor) ---

const CreateSessionSchema = z.object({
  timetableEntryId: z.string().trim().min(1),
  sessionDate: SessionDateSchema,
});

attendanceRouter.post('/attendance/sessions', requireRole('professor'), async (req, res, next) => {
  try {
    const parsed = CreateSessionSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }

    const actor = req.actor!;
    const entrySnap = await adminDb.collection('timetable_entries').doc(parsed.data.timetableEntryId).get();
    if (!entrySnap.exists) {
      res.status(404).json({ error: 'NOT_FOUND', message: 'Timetable entry not found.' });
      return;
    }
    const entry = entrySnap.data()!;
    if (!entry.isActive) {
      res.status(400).json({ error: 'ENTRY_INACTIVE', message: 'Timetable entry is inactive.' });
      return;
    }
    if (entry.professorId !== actor.uid) {
      res.status(403).json({ error: 'FORBIDDEN', message: 'Only the course professor can open attendance for this entry.' });
      return;
    }

    const sessionDate = parsed.data.sessionDate ?? todayInTunis();

    const cancellationSnap = await adminDb
      .collection('class_cancellations')
      .doc(`${parsed.data.timetableEntryId}_${sessionDate}`)
      .get();
    if (cancellationSnap.exists && cancellationSnap.data()?.isActive === true) {
      res.status(409).json({ error: 'CLASS_CANCELLED', message: 'This class is cancelled on this date.' });
      return;
    }

    // One open session per entry + date: reopening returns the existing one.
    const existingSnap = await adminDb
      .collection('attendance_sessions')
      .where('timetableEntryId', '==', parsed.data.timetableEntryId)
      .where('sessionDate', '==', sessionDate)
      .where('status', '==', 'open')
      .get();
    if (!existingSnap.empty) {
      const doc = existingSnap.docs[0];
      res.json({ session: publicSession(doc.id, doc.data()), alreadyOpen: true });
      return;
    }

    const nowMs = Date.now();
    const windowIndex = windowIndexFor(nowMs);
    const code6 = generateCode6();

    const sessionRef = adminDb.collection('attendance_sessions').doc();
    const secretRef = adminDb.collection('attendance_session_secrets').doc(sessionRef.id);
    const sessionPayload = {
      timetableEntryId: parsed.data.timetableEntryId,
      courseId: entry.courseId,
      courseCode: entry.courseCode,
      courseTitleFr: entry.courseTitleFr,
      courseTitleAr: entry.courseTitleAr,
      professorId: actor.uid,
      professorNameFr: entry.professorNameFr,
      professorNameAr: entry.professorNameAr,
      groupId: entry.groupId,
      roomLabel: entry.roomLabel,
      sessionType: entry.sessionType,
      semester: entry.semester,
      sessionDate,
      dayOfWeek: entry.dayOfWeek,
      startMinute: entry.startMinute,
      endMinute: entry.endMinute,
      status: 'open',
      source: 'qr',
      presentCount: 0,
      absentCount: 0,
      validatedAt: null,
      validatedBy: null,
      startedAt: FieldValue.serverTimestamp(),
      closedAt: null,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };
    const batch = adminDb.batch();
    batch.set(sessionRef, sessionPayload);
    batch.set(secretRef, {
      sessionId: sessionRef.id,
      windowIndex,
      code6,
      previousCode6: null,
      previousWindowIndex: null,
      expiresAtMs: windowExpiresAtMs(windowIndex),
      updatedAt: FieldValue.serverTimestamp(),
    });
    await batch.commit();

    await writeAuditLog({
      action: 'ATTENDANCE_SESSION_STARTED',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'attendance_sessions',
      targetId: sessionRef.id,
      summary: `Opened attendance for ${entry.courseCode} on ${sessionDate}`,
    });

    res.status(201).json({ session: publicSession(sessionRef.id, { ...sessionPayload, startedAt: null, closedAt: null }), alreadyOpen: false });
  } catch (err) {
    next(err);
  }
});

// --- List recent sessions (professor: own, admin: all) ---

attendanceRouter.get('/attendance/sessions', requireRole('professor', 'admin'), async (req, res, next) => {
  try {
    const actor = req.actor!;
    let query: FirebaseFirestore.Query = adminDb.collection('attendance_sessions');
    if (actor.role === 'professor') {
      query = query.where('professorId', '==', actor.uid);
    }
    // Composite index (professorId, startedAt DESC) already exists in
    // firebase/firestore.indexes.json for this exact query.
    const snap = await query.orderBy('startedAt', 'desc').limit(20).get();
    res.json({ sessions: snap.docs.map((d) => publicSession(d.id, d.data())) });
  } catch (err) {
    next(err);
  }
});

// --- One session + present students (professor owner / admin) ---

attendanceRouter.get('/attendance/sessions/:id', requireRole('professor', 'admin'), async (req, res, next) => {
  try {
    const sessionId = String(req.params.id);
    const session = await loadSessionOr404(sessionId, res);
    if (!session) return;
    if (!assertSessionOwner(session, req, res)) return;

    const recordsSnap = await adminDb
      .collection('attendance_records')
      .where('sessionId', '==', sessionId)
      .get();
    const present = recordsSnap.docs
      .map((d) => publicRecord(d.data()))
      .sort((a, b) => (Number(b.scannedAtMs) || 0) - (Number(a.scannedAtMs) || 0));

    res.json({ session: publicSession(sessionId, session), present });
  } catch (err) {
    next(err);
  }
});

// --- Current signed QR token for a session (professor owner / admin) ---
// Rotates the code when the 60 s window has elapsed, exactly like Amine's
// generator timer, but the rotation happens on the trusted backend.

attendanceRouter.get('/attendance/sessions/:id/qr', requireRole('professor', 'admin'), async (req, res, next) => {
  try {
    const sessionId = String(req.params.id);
    const session = await loadSessionOr404(sessionId, res);
    if (!session) return;
    if (!assertSessionOwner(session, req, res)) return;
    if (session.status !== 'open') {
      res.status(410).json({ error: 'SESSION_CLOSED', message: 'This attendance session is closed.' });
      return;
    }

    const secretRef = adminDb.collection('attendance_session_secrets').doc(sessionId);
    const secretSnap = await secretRef.get();
    if (!secretSnap.exists) {
      res.status(500).json({ error: 'SECRET_MISSING', message: 'Attendance session secret is missing.' });
      return;
    }

    const nowMs = Date.now();
    const currentWindow = windowIndexFor(nowMs);
    const secret = secretSnap.data()!;
    let { windowIndex, code6 } = secret as { windowIndex: number; code6: string };

    if (windowIndex !== currentWindow) {
      let nextCode = generateCode6();
      if (nextCode === code6) nextCode = generateCode6();
      await secretRef.update({
        windowIndex: currentWindow,
        code6: nextCode,
        previousCode6: code6,
        previousWindowIndex: windowIndex,
        expiresAtMs: windowExpiresAtMs(currentWindow),
        updatedAt: FieldValue.serverTimestamp(),
      });
      windowIndex = currentWindow;
      code6 = nextCode;
    }

    const token = signQrToken({ secret: env.QR_MASTER_SECRET_V1, sessionId, windowIndex, code6 });
    res.json({
      sessionId,
      token,
      code: displayCode(code6),
      windowIndex,
      expiresAtMs: windowExpiresAtMs(windowIndex),
      secondsLeft: secondsLeftInWindow(nowMs),
      presentCount: session.presentCount ?? 0,
      status: session.status,
    });
  } catch (err) {
    next(err);
  }
});

// --- Scan / mark presence (student) ---

const ScanSchema = z.object({
  token: z.string().trim().min(1).max(256),
});

attendanceRouter.post('/attendance/scan', requireRole('student'), async (req, res, next) => {
  try {
    const parsed = ScanSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }

    const actor = req.actor!;
    if (!actor.groupId) {
      res.status(400).json({ error: 'NO_GROUP', message: 'Student has no group assigned.' });
      return;
    }

    const nowMs = Date.now();
    const currentWindow = windowIndexFor(nowMs);
    const scanned = parseQrToken(parsed.data.token);

    // Resolve the session the token refers to.
    let sessionId: string | null = null;
    let session: FirestoreData | null = null;
    let secret: FirestoreData | null = null;
    let scanWindowIndex: number | null = null;
    let scanCode6: string | null = null;

    if (scanned.kind === 'signed') {
      sessionId = scanned.sessionId;
      scanWindowIndex = scanned.windowIndex;
      scanCode6 = scanned.code6;
      const snap = await adminDb.collection('attendance_sessions').doc(sessionId).get();
      if (snap.exists) {
        session = snap.data()!;
        const secretSnap = await adminDb.collection('attendance_session_secrets').doc(sessionId).get();
        secret = secretSnap.exists ? secretSnap.data()! : null;
      }
    } else if (scanned.kind === 'manual') {
      scanCode6 = scanned.code6;
      // Manual codes carry no session id: resolve against the open sessions
      // of the student's own group only. A code from the rotated (previous)
      // window is remembered so it reports `expire`, not `invalide`.
      let expiredSession: FirestoreData | null = null;
      let expiredSessionId: string | null = null;
      const openSnap = await adminDb
        .collection('attendance_sessions')
        .where('groupId', '==', actor.groupId)
        .where('status', '==', 'open')
        .get();
      for (const doc of openSnap.docs) {
        const candidateSecretSnap = await adminDb
          .collection('attendance_session_secrets')
          .doc(doc.id)
          .get();
        if (!candidateSecretSnap.exists) continue;
        const candidateSecret = candidateSecretSnap.data()!;
        if (candidateSecret.code6 === scanCode6) {
          sessionId = doc.id;
          session = doc.data();
          secret = candidateSecret;
          scanWindowIndex = candidateSecret.windowIndex as number;
          break;
        }
        if (candidateSecret.previousCode6 === scanCode6 && expiredSession === null) {
          expiredSession = doc.data();
          expiredSessionId = doc.id;
        }
      }
      if (!session && expiredSession && expiredSessionId) {
        res.json({
          result: 'expire',
          message: 'QR expiré. Scannez le nouveau code affiché.',
          session: {
            id: expiredSessionId,
            courseCode: expiredSession.courseCode,
            courseTitleFr: expiredSession.courseTitleFr,
            courseTitleAr: expiredSession.courseTitleAr,
            sessionDate: expiredSession.sessionDate,
          },
        });
        return;
      }
    }

    const sessionSummary = session && sessionId
      ? {
          id: sessionId,
          courseCode: session.courseCode,
          courseTitleFr: session.courseTitleFr,
          courseTitleAr: session.courseTitleAr,
          sessionDate: session.sessionDate,
        }
      : null;

    if (scanned.kind === 'unknown' || !session || !sessionId || !secret || scanCode6 === null || scanWindowIndex === null) {
      res.json({ result: 'invalide', message: 'QR non reconnu.' });
      return;
    }

    if (session.status !== 'open') {
      res.json({ result: 'expire', message: 'Séance terminée.', session: sessionSummary });
      return;
    }

    if (session.groupId !== actor.groupId) {
      res.status(403).json({ error: 'NOT_ENROLLED', message: 'You are not enrolled in this session group.' });
      return;
    }

    if (scanned.kind === 'signed') {
      if (scanWindowIndex > currentWindow) {
        res.json({ result: 'invalide', message: 'QR non reconnu.', session: sessionSummary });
        return;
      }
      const signatureOk = verifyQrSignature({
        secret: env.QR_MASTER_SECRET_V1,
        sessionId,
        windowIndex: scanWindowIndex,
        code6: scanCode6,
        signature: scanned.signature,
      });
      if (!signatureOk) {
        res.json({ result: 'invalide', message: 'QR non reconnu.', session: sessionSummary });
        return;
      }
    }

    // Window checks against the issued (stored) windows, not the wall clock
    // alone: the generator rotates lazily when its screen polls /qr.
    if (scanWindowIndex === secret.previousWindowIndex && scanCode6 === secret.previousCode6) {
      res.json({ result: 'expire', message: 'QR expiré. Scannez le nouveau code affiché.', session: sessionSummary });
      return;
    }
    if (scanWindowIndex !== secret.windowIndex || scanCode6 !== secret.code6) {
      if (scanWindowIndex < (secret.windowIndex as number)) {
        res.json({ result: 'expire', message: 'QR expiré. Scannez le nouveau code affiché.', session: sessionSummary });
      } else {
        res.json({ result: 'invalide', message: 'QR non reconnu.', session: sessionSummary });
      }
      return;
    }

    // Single-use per student, enforced by the deterministic record id
    // inside one Firestore transaction (no in-memory presence list).
    const recordRef = adminDb.collection('attendance_records').doc(`${sessionId}_${actor.uid}`);
    const sessionRef = adminDb.collection('attendance_sessions').doc(sessionId);
    const outcome = await adminDb.runTransaction(async (tx) => {
      const existing = await tx.get(recordRef);
      if (existing.exists) return 'deja' as const;
      tx.set(recordRef, {
        sessionId,
        timetableEntryId: session!.timetableEntryId,
        studentId: actor.uid,
        studentCode: actor.studentCode,
        studentFullNameFr: actor.fullNameFr,
        studentFullNameAr: actor.fullNameAr,
        professorId: session!.professorId,
        courseId: session!.courseId,
        courseCode: session!.courseCode,
        groupId: session!.groupId,
        sessionDate: session!.sessionDate,
        windowIndex: scanWindowIndex,
        scannedAt: FieldValue.serverTimestamp(),
        scannedAtMs: nowMs,
        status: 'present',
        markedBy: 'qr',
        markedAt: FieldValue.serverTimestamp(),
        markedAtMs: nowMs,
        markedByUid: actor.uid,
      });
      tx.update(sessionRef, {
        presentCount: FieldValue.increment(1),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return 'ok' as const;
    });

    if (outcome === 'deja') {
      res.json({ result: 'deja', message: 'Présence déjà enregistrée pour cette séance.', session: sessionSummary });
      return;
    }

    try {
      await writeAuditLog({
        action: 'ATTENDANCE_MARKED',
        actorId: actor.uid,
        actorRole: actor.role,
        targetCollection: 'attendance_records',
        targetId: recordRef.id,
        summary: `Marked present for ${session!.courseCode} on ${session!.sessionDate}`,
      });
    } catch (auditErr) {
      // Presence is already recorded; a logging failure must not fail the scan.
      console.error('[attendance] audit log failed after marking presence:', auditErr);
    }

    res.json({ result: 'ok', message: 'Présence enregistrée !', session: sessionSummary, scannedAtMs: nowMs });
  } catch (err) {
    next(err);
  }
});

// --- Close a session (professor owner / admin) ---

attendanceRouter.post('/attendance/sessions/:id/close', requireRole('professor', 'admin'), async (req, res, next) => {
  try {
    const sessionId = String(req.params.id);
    const session = await loadSessionOr404(sessionId, res);
    if (!session) return;
    if (!assertSessionOwner(session, req, res)) return;

    if (session.status === 'closed') {
      res.json({ session: publicSession(sessionId, session) });
      return;
    }

    const sessionRef = adminDb.collection('attendance_sessions').doc(sessionId);
    await sessionRef.update({
      status: 'closed',
      closedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });

    // The session happened: record absences for roster students who
    // never scanned, so presences AND absences live in the DB.
    const absentCount = await recordAbsences(sessionId, session);
    await refreshSessionCounts(sessionId);

    await writeAuditLog({
      action: 'ATTENDANCE_SESSION_CLOSED',
      actorId: req.actor!.uid,
      actorRole: req.actor!.role,
      targetCollection: 'attendance_sessions',
      targetId: sessionId,
      summary: `Closed attendance for ${session.courseCode} on ${session.sessionDate} (${absentCount} absent)`,
    });

    const updated = await sessionRef.get();
    res.json({ session: publicSession(sessionId, updated.data()!) });
  } catch (err) {
    next(err);
  }
});

// --- Professor classes: group x course, effectif, next session, rate ---

attendanceRouter.get('/attendance/classes', requireRole('professor'), async (req, res, next) => {
  try {
    const actor = req.actor!;
    const [entriesSnap, groupsSnap, studentsSnap, sessionsSnap, recordsSnap] = await Promise.all([
      adminDb.collection('timetable_entries').where('isActive', '==', true).get(),
      adminDb.collection('groups').where('isActive', '==', true).get(),
      adminDb.collection('users').where('role', '==', 'student').get(),
      adminDb.collection('attendance_sessions').where('professorId', '==', actor.uid).get(),
      adminDb.collection('attendance_records').where('professorId', '==', actor.uid).get(),
    ]);

    const groupLabels = new Map<string, FirestoreData>();
    for (const doc of groupsSnap.docs) groupLabels.set(doc.id, doc.data());

    const studentCounts = new Map<string, number>();
    for (const doc of studentsSnap.docs) {
      const u = doc.data();
      if (u.isActive === true && u.groupId) {
        studentCounts.set(u.groupId, (studentCounts.get(u.groupId) ?? 0) + 1);
      }
    }

    // Presence rate only counts closed/validated sessions: absences exist
    // in the DB only once a session is closed, so open-session scans must
    // not inflate the rate before the absences are recorded.
    const closedSessionIds = new Set<string>();
    for (const doc of sessionsSnap.docs) {
      if (doc.data().status === 'closed') closedSessionIds.add(doc.id);
    }
    const rateCounts = new Map<string, { present: number; absent: number }>();
    for (const doc of recordsSnap.docs) {
      const r = doc.data();
      if (!closedSessionIds.has(r.sessionId)) continue;
      const key = `${r.groupId}_${r.courseId}`;
      const counts = rateCounts.get(key) ?? { present: 0, absent: 0 };
      if (r.status === 'present') counts.present += 1;
      else if (r.status === 'absent') counts.absent += 1;
      rateCounts.set(key, counts);
    }

    interface ClassEntry {
      timetableEntryId: string;
      dayOfWeek: number;
      startMinute: number;
      endMinute: number;
      roomLabel: string;
      sessionType: string;
    }
    interface ProfessorClass {
      groupId: string;
      groupCode: string;
      groupNameFr: string;
      groupNameAr: string;
      courseId: string;
      courseCode: string;
      courseTitleFr: string;
      courseTitleAr: string;
      studentCount: number;
      presenceRate: number | null;
      entries: ClassEntry[];
      nextSession: (ClassEntry & { date: string }) | null;
    }

    const now = tunisNowParts();
    const classes = new Map<string, ProfessorClass>();
    for (const doc of entriesSnap.docs) {
      const entry = doc.data();
      if (entry.professorId !== actor.uid) continue;
      const key = `${entry.groupId}_${entry.courseId}`;
      let cls = classes.get(key);
      if (!cls) {
        const group = groupLabels.get(entry.groupId);
        cls = {
          groupId: entry.groupId,
          groupCode: group?.code ?? entry.groupId,
          groupNameFr: group?.nameFr ?? entry.groupId,
          groupNameAr: group?.nameAr ?? entry.groupId,
          courseId: entry.courseId,
          courseCode: entry.courseCode,
          courseTitleFr: entry.courseTitleFr,
          courseTitleAr: entry.courseTitleAr,
          studentCount: studentCounts.get(entry.groupId) ?? 0,
          presenceRate: null,
          entries: [],
          nextSession: null,
        };
        classes.set(key, cls);
      }
      const classEntry: ClassEntry = {
        timetableEntryId: doc.id,
        dayOfWeek: entry.dayOfWeek,
        startMinute: entry.startMinute,
        endMinute: entry.endMinute,
        roomLabel: entry.roomLabel,
        sessionType: entry.sessionType,
      };
      cls.entries.push(classEntry);
      let delta = (entry.dayOfWeek - now.isoDay + 7) % 7;
      if (delta === 0 && entry.endMinute <= now.minutes) delta = 7;
      const candidate = { ...classEntry, date: addDays(now.date, delta) };
      if (
        !cls.nextSession ||
        candidate.date < cls.nextSession.date ||
        (candidate.date === cls.nextSession.date && candidate.startMinute < cls.nextSession.startMinute)
      ) {
        cls.nextSession = candidate;
      }
    }

    const result = [...classes.values()]
      .map((cls) => {
        const counts = rateCounts.get(`${cls.groupId}_${cls.courseId}`);
        const total = counts ? counts.present + counts.absent : 0;
        return {
          ...cls,
          entries: cls.entries.sort(
            (a, b) => a.dayOfWeek - b.dayOfWeek || a.startMinute - b.startMinute,
          ),
          presenceRate: total > 0 ? Math.round((counts!.present / total) * 100) : null,
        };
      })
      .sort(
        (a, b) =>
          String(a.groupCode).localeCompare(String(b.groupCode)) ||
          String(a.courseCode).localeCompare(String(b.courseCode)),
      );

    res.json({ classes: result });
  } catch (err) {
    next(err);
  }
});


// --- My presence (student) ---
// Point vert: the caller's own attendance, derived from the existing
// attendance_records (present/absent written at QR close / manual
// validation). Rates count CLOSED sessions only, like /attendance/classes:
// absences exist in the DB only once a session is closed, so an open
// session scan must not inflate the rate. The sessions/recent lists keep
// every record so the app can show the green dot right after a scan.
// Cancelled or unheld sessions have no records, so nothing is fabricated.

attendanceRouter.get('/attendance/mine', requireRole('student'), async (req, res, next) => {
  try {
    const actor = req.actor!;
    const recordsSnap = await adminDb
      .collection('attendance_records')
      .where('studentId', '==', actor.uid)
      .get();

    // One record per occurrence (timetableEntryId + sessionDate): if the
    // professor reopened a session, the latest record wins.
    const byOccurrence = new Map<string, FirestoreData>();
    for (const doc of recordsSnap.docs) {
      const r = doc.data();
      if (r.status !== 'present' && r.status !== 'absent') continue;
      const key = `${r.timetableEntryId}_${r.sessionDate}`;
      const existing = byOccurrence.get(key);
      const ms = r.markedAtMs ?? r.scannedAtMs ?? millis(r.markedAt);
      const existingMs = existing
        ? (existing.markedAtMs ?? existing.scannedAtMs ?? millis(existing.markedAt))
        : -1;
      if (!existing || ms >= existingMs) byOccurrence.set(key, r);
    }
    const records = [...byOccurrence.values()];

    // Session docs carry the course titles and the open/closed status.
    const sessionIds = [...new Set(records.map((r) => r.sessionId as string))];
    const sessionsById = new Map<string, FirestoreData>();
    for (let i = 0; i < sessionIds.length; i += 100) {
      const refs = sessionIds
        .slice(i, i + 100)
        .map((id) => adminDb.collection('attendance_sessions').doc(id));
      const snaps = await adminDb.getAll(...refs);
      for (const snap of snaps) {
        if (snap.exists) sessionsById.set(snap.id, snap.data()!);
      }
    }

    interface CoursePresence {
      courseId: string;
      courseCode: string;
      courseName: string;
      courseNameAr: string;
      present: number;
      absent: number;
      lastSession: { date: string; status: string } | null;
    }
    const courses = new Map<string, CoursePresence>();
    let overallPresent = 0;
    let overallAbsent = 0;

    const sorted = [...records].sort((a, b) =>
      String(a.sessionDate).localeCompare(String(b.sessionDate)),
    );
    for (const r of sorted) {
      const session = sessionsById.get(r.sessionId);
      let course = courses.get(r.courseId);
      if (!course) {
        course = {
          courseId: r.courseId,
          courseCode: r.courseCode ?? '',
          courseName: session?.courseTitleFr ?? r.courseCode ?? r.courseId,
          courseNameAr: session?.courseTitleAr ?? session?.courseTitleFr ?? r.courseCode ?? r.courseId,
          present: 0,
          absent: 0,
          lastSession: null,
        };
        courses.set(r.courseId, course);
      }
      course.lastSession = { date: r.sessionDate, status: r.status };
      if (session?.status === 'closed') {
        if (r.status === 'present') {
          course.present += 1;
          overallPresent += 1;
        } else {
          course.absent += 1;
          overallAbsent += 1;
        }
      }
    }

    const rate = (present: number, absent: number): number | null => {
      const total = present + absent;
      return total > 0 ? Math.round((present / total) * 100) : null;
    };

    const recent = [...records]
      .sort((a, b) => {
        const byDate = String(b.sessionDate).localeCompare(String(a.sessionDate));
        if (byDate !== 0) return byDate;
        return (b.markedAtMs ?? 0) - (a.markedAtMs ?? 0);
      })
      .slice(0, 10)
      .map((r) => {
        const session = sessionsById.get(r.sessionId);
        return {
          date: r.sessionDate,
          courseId: r.courseId,
          courseName: session?.courseTitleFr ?? r.courseCode ?? r.courseId,
          courseNameAr: session?.courseTitleAr ?? session?.courseTitleFr ?? r.courseCode ?? r.courseId,
          status: r.status,
          timetableEntryId: r.timetableEntryId,
        };
      });

    res.json({
      overall: {
        present: overallPresent,
        absent: overallAbsent,
        total: overallPresent + overallAbsent,
        rate: rate(overallPresent, overallAbsent),
      },
      courses: [...courses.values()]
        .map((c) => ({
          ...c,
          total: c.present + c.absent,
          rate: rate(c.present, c.absent),
        }))
        .sort((a, b) => a.courseName.localeCompare(b.courseName)),
      recent,
      sessions: records.map((r) => ({
        timetableEntryId: r.timetableEntryId,
        sessionDate: r.sessionDate,
        status: r.status,
        courseId: r.courseId,
      })),
    });
  } catch (err) {
    next(err);
  }
});

// --- Presence sheet for one session occurrence (professor owner / admin) ---

const SheetQuerySchema = z.object({
  timetableEntryId: z.string().trim().min(1),
  date: SessionDateSchema,
});

attendanceRouter.get('/attendance/sheet', requireRole('professor', 'admin'), async (req, res, next) => {
  try {
    const parsed = SheetQuerySchema.safeParse(req.query);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const entry = await loadOwnedEntry(parsed.data.timetableEntryId, req, res);
    if (!entry) return;
    const sessionDate = parsed.data.date ?? todayInTunis();
    res.json({ sheet: await buildSheet(parsed.data.timetableEntryId, entry, sessionDate) });
  } catch (err) {
    next(err);
  }
});

// --- Manual mark: present / absent / unmarked (professor owner / admin) ---

const MarkSchema = z.object({
  timetableEntryId: z.string().trim().min(1),
  sessionDate: SessionDateSchema,
  studentId: z.string().trim().min(1),
  status: z.enum(['present', 'absent', 'unmarked']),
});

attendanceRouter.put('/attendance/mark', requireRole('professor', 'admin'), async (req, res, next) => {
  try {
    const parsed = MarkSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const entryId = parsed.data.timetableEntryId;
    const entry = await loadOwnedEntry(entryId, req, res);
    if (!entry) return;
    const sessionDate = parsed.data.sessionDate ?? todayInTunis();
    if (await isCancelled(entryId, sessionDate)) {
      res.status(409).json({ error: 'CLASS_CANCELLED', message: 'This class is cancelled on this date.' });
      return;
    }
    const roster = await loadRoster(entry.groupId);
    const student = roster.find((s) => s.uid === parsed.data.studentId);
    if (!student) {
      res.status(400).json({ error: 'NOT_IN_CLASS', message: 'Student is not in this class group.' });
      return;
    }

    const session = await ensureSession(entryId, entry, sessionDate);
    const recordRef = adminDb.collection('attendance_records').doc(`${session.id}_${student.uid}`);
    if (parsed.data.status === 'unmarked') {
      // Remove the student's record from every session of this occurrence
      // (QR may have been reopened), not just the latest one.
      const sessions = await loadOccurrenceSessions(entryId, sessionDate);
      const batch = adminDb.batch();
      for (const s of sessions) {
        batch.delete(adminDb.collection('attendance_records').doc(`${s.id}_${student.uid}`));
      }
      await batch.commit();
      for (const s of sessions) await refreshSessionCounts(s.id);
    } else {
      const nowMs = Date.now();
      await recordRef.set({
        sessionId: session.id,
        timetableEntryId: entryId,
        studentId: student.uid,
        studentCode: student.studentCode,
        studentFullNameFr: student.fullNameFr,
        studentFullNameAr: student.fullNameAr,
        professorId: entry.professorId,
        courseId: entry.courseId,
        courseCode: entry.courseCode,
        groupId: entry.groupId,
        sessionDate,
        windowIndex: null,
        scannedAt: null,
        scannedAtMs: null,
        status: parsed.data.status,
        markedBy: 'manual',
        markedAt: FieldValue.serverTimestamp(),
        markedAtMs: nowMs,
        markedByUid: actor.uid,
      });
      await refreshSessionCounts(session.id);
    }

    await writeAuditLog({
      action: 'ATTENDANCE_MANUAL_MARK',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'attendance_records',
      targetId: recordRef.id,
      summary: `Marked ${parsed.data.status} for ${entry.courseCode} on ${sessionDate}`,
    });

    res.json({ sheet: await buildSheet(entryId, entry, sessionDate) });
  } catch (err) {
    next(err);
  }
});

// --- Validate a sheet: record absences without (or after) QR ---

const ValidateSheetSchema = z.object({
  timetableEntryId: z.string().trim().min(1),
  sessionDate: SessionDateSchema,
});

attendanceRouter.post('/attendance/sheet/validate', requireRole('professor', 'admin'), async (req, res, next) => {
  try {
    const parsed = ValidateSheetSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const entryId = parsed.data.timetableEntryId;
    const entry = await loadOwnedEntry(entryId, req, res);
    if (!entry) return;
    const sessionDate = parsed.data.sessionDate ?? todayInTunis();
    if (await isCancelled(entryId, sessionDate)) {
      res.status(409).json({ error: 'CLASS_CANCELLED', message: 'This class is cancelled on this date.' });
      return;
    }

    const session = await ensureSession(entryId, entry, sessionDate);
    const absentCount = await recordAbsences(session.id, session.data);
    await adminDb.collection('attendance_sessions').doc(session.id).update({
      status: 'closed',
      validatedAt: FieldValue.serverTimestamp(),
      validatedBy: actor.uid,
      updatedAt: FieldValue.serverTimestamp(),
    });
    await refreshSessionCounts(session.id);

    await writeAuditLog({
      action: 'ATTENDANCE_SHEET_VALIDATED',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'attendance_sessions',
      targetId: session.id,
      summary: `Validated sheet for ${entry.courseCode} on ${sessionDate} (${absentCount} absent)`,
    });

    res.json({ sheet: await buildSheet(entryId, entry, sessionDate) });
  } catch (err) {
    next(err);
  }
});

// --- Mark whole roster present in one batch (professor owner / admin) ---
// Students who already scanned keep their QR record (source preserved);
// everyone else gets a manual present record the professor can then toggle.

const MarkAllSchema = z.object({
  timetableEntryId: z.string().trim().min(1),
  sessionDate: SessionDateSchema,
});

attendanceRouter.post('/attendance/sheet/mark-all', requireRole('professor', 'admin'), async (req, res, next) => {
  try {
    const parsed = MarkAllSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const entryId = parsed.data.timetableEntryId;
    const entry = await loadOwnedEntry(entryId, req, res);
    if (!entry) return;
    const sessionDate = parsed.data.sessionDate ?? todayInTunis();
    if (await isCancelled(entryId, sessionDate)) {
      res.status(409).json({ error: 'CLASS_CANCELLED', message: 'This class is cancelled on this date.' });
      return;
    }

    const roster = await loadRoster(entry.groupId);
    const session = await ensureSession(entryId, entry, sessionDate);
    const sessions = await loadOccurrenceSessions(entryId, sessionDate);
    const records = await loadOccurrenceRecords(sessions.map((d) => d.id));
    const latest = latestRecordByStudent(records);

    const nowMs = Date.now();
    const batch = adminDb.batch();
    let marked = 0;
    for (const student of roster) {
      if (latest.get(student.uid)?.status === 'present') continue;
      marked += 1;
      const ref = adminDb.collection('attendance_records').doc(`${session.id}_${student.uid}`);
      batch.set(ref, {
        sessionId: session.id,
        timetableEntryId: entryId,
        studentId: student.uid,
        studentCode: student.studentCode,
        studentFullNameFr: student.fullNameFr,
        studentFullNameAr: student.fullNameAr,
        professorId: entry.professorId,
        courseId: entry.courseId,
        courseCode: entry.courseCode,
        groupId: entry.groupId,
        sessionDate,
        windowIndex: null,
        scannedAt: null,
        scannedAtMs: null,
        status: 'present',
        markedBy: 'manual',
        markedAt: FieldValue.serverTimestamp(),
        markedAtMs: nowMs,
        markedByUid: actor.uid,
      });
    }
    await batch.commit();
    await refreshSessionCounts(session.id);

    await writeAuditLog({
      action: 'ATTENDANCE_MARK_ALL_PRESENT',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'attendance_sessions',
      targetId: session.id,
      summary: `Marked all present (${marked}) for ${entry.courseCode} on ${sessionDate}`,
    });

    res.json({ sheet: await buildSheet(entryId, entry, sessionDate) });
  } catch (err) {
    next(err);
  }
});
