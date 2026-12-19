import { Router } from 'express';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { adminDb } from '../config/firebase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { notifyGroupStudents } from './notifications.js';
import { writeAuditLog } from '../services/audit.js';

export const cancellationsRouter = Router();

cancellationsRouter.use(requireAuth);

const DateSchema = z.string().regex(/^\d{4}-\d{2}-\d{2}$/);

function todayInTunis(): string {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Africa/Tunis',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(new Date());
}

function dayOfWeekFor(dateStr: string): number {
  const d = new Date(`${dateStr}T12:00:00+01:00`);
  const jsDay = d.getUTCDay();
  return jsDay === 0 ? 7 : jsDay;
}

const CreateCancellationSchema = z.object({
  timetableEntryId: z.string().trim().min(1),
  occurrenceDate: DateSchema,
  reason: z.string().trim().max(300).optional(),
});

cancellationsRouter.post('/cancellations', requireRole('professor'), async (req, res, next) => {
  try {
    const parsed = CreateCancellationSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const { timetableEntryId, occurrenceDate, reason } = parsed.data;
    const actor = req.actor!;

    if (occurrenceDate < todayInTunis()) {
      res.status(400).json({ error: 'DATE_IN_PAST', message: 'Cannot cancel a past date.' });
      return;
    }

    const entrySnap = await adminDb.collection('timetable_entries').doc(timetableEntryId).get();
    if (!entrySnap.exists || entrySnap.data()?.isActive !== true) {
      res.status(404).json({ error: 'ENTRY_NOT_FOUND', message: 'Timetable entry not found.' });
      return;
    }
    const entry = entrySnap.data()!;

    if (entry.professorId !== actor.uid) {
      res.status(403).json({ error: 'NOT_YOUR_CLASS', message: 'You can only cancel your own classes.' });
      return;
    }

    if (dayOfWeekFor(occurrenceDate) !== entry.dayOfWeek) {
      res.status(400).json({ error: 'DATE_DAY_MISMATCH', message: 'This date is not the weekday of this class.' });
      return;
    }

    const id = `${timetableEntryId}_${occurrenceDate}`;
    const ref = adminDb.collection('class_cancellations').doc(id);
    const existing = await ref.get();
    if (existing.exists && existing.data()?.isActive === true) {
      res.status(409).json({ error: 'ALREADY_CANCELLED', message: 'This class is already cancelled on this date.' });
      return;
    }

    const payload = {
      timetableEntryId,
      courseId: entry.courseId,
      courseCode: entry.courseCode,
      courseTitleFr: entry.courseTitleFr,
      courseTitleAr: entry.courseTitleAr,
      professorId: entry.professorId,
      professorNameFr: entry.professorNameFr,
      professorNameAr: entry.professorNameAr,
      groupId: entry.groupId,
      roomLabel: entry.roomLabel,
      dayOfWeek: entry.dayOfWeek,
      startMinute: entry.startMinute,
      endMinute: entry.endMinute,
      sessionType: entry.sessionType,
      occurrenceDate,
      reason: reason ?? '',
      status: 'cancelled',
      isActive: true,
      createdBy: actor.uid,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };
    await ref.set(payload);
    await ref.collection('history').add({
      action: 'CANCELLED',
      actorId: actor.uid,
      reason: reason ?? '',
      createdAt: FieldValue.serverTimestamp(),
    });
    await writeAuditLog({
      action: 'CLASS_CANCELLED',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'class_cancellations',
      targetId: id,
      summary: `Cancelled ${entry.courseCode} for ${entry.groupId} on ${occurrenceDate}`,
    });

    await notifyGroupStudents(payload.groupId, {
      title: 'حصة ملغاة',
      body: `تم إلغاء حصة ${payload.courseTitleFr} (${payload.courseCode}) ليوم ${payload.occurrenceDate}.`,
      type: 'cancellation',
      data: { cancellationId: id, entryId: timetableEntryId, courseId: payload.courseId, groupId: payload.groupId, date: payload.occurrenceDate, dayOfWeek: payload.dayOfWeek },
    });

    res.status(201).json({ cancellation: { id, ...payload } });
  } catch (err) {
    next(err);
  }
});

cancellationsRouter.get('/cancellations', async (req, res, next) => {
  try {
    const actor = req.actor!;
    let query: FirebaseFirestore.Query = adminDb
      .collection('class_cancellations')
      .where('isActive', '==', true);

    if (actor.role === 'student') {
      if (!actor.groupId) {
        res.json({ cancellations: [] });
        return;
      }
      query = query.where('groupId', '==', actor.groupId);
    } else if (actor.role === 'professor') {
      query = query.where('professorId', '==', actor.uid);
    } else if (actor.role === 'admin') {
      const { groupId } = req.query;
      if (typeof groupId === 'string' && groupId.length > 0) {
        query = query.where('groupId', '==', groupId);
      }
    }

    const snap = await query.get();
    let list = snap.docs.map((d) => ({ id: d.id, ...d.data() }));

    const { from, to, timetableEntryId } = req.query;
    if (typeof timetableEntryId === 'string' && timetableEntryId.length > 0) {
      list = list.filter((c: any) => c.timetableEntryId === timetableEntryId);
    }
    if (typeof from === 'string' && from.length > 0) {
      list = list.filter((c: any) => c.occurrenceDate >= from);
    }
    if (typeof to === 'string' && to.length > 0) {
      list = list.filter((c: any) => c.occurrenceDate <= to);
    }
    list.sort((a: any, b: any) =>
      String(a.occurrenceDate).localeCompare(String(b.occurrenceDate)) || a.startMinute - b.startMinute,
    );

    res.json({ cancellations: list });
  } catch (err) {
    next(err);
  }
});

cancellationsRouter.delete('/cancellations/:id', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const id = String(req.params.id);
    const ref = adminDb.collection('class_cancellations').doc(id);
    const snap = await ref.get();
    if (!snap.exists) {
      res.status(404).json({ error: 'NOT_FOUND', message: 'Cancellation not found.' });
      return;
    }
    const data = snap.data()!;
    if (actor.role === 'professor' && data.professorId !== actor.uid) {
      res.status(403).json({ error: 'NOT_YOUR_CLASS', message: 'You can only restore your own classes.' });
      return;
    }
    if (actor.role === 'student') {
      res.status(403).json({ error: 'FORBIDDEN', message: 'Students cannot restore classes.' });
      return;
    }

    await ref.update({
      isActive: false,
      status: 'restored',
      updatedAt: FieldValue.serverTimestamp(),
    });
    await ref.collection('history').add({
      action: 'RESTORED',
      actorId: actor.uid,
      createdAt: FieldValue.serverTimestamp(),
    });
    await writeAuditLog({
      action: 'CLASS_RESTORED',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'class_cancellations',
      targetId: id,
      summary: `Restored class on ${data.occurrenceDate}`,
    });

    // Tell the group the class is back on (deep-links to Emploi that day).
    if (data.groupId) {
      await notifyGroupStudents(data.groupId as string, {
        title: 'الحصة رجعت',
        body: `رجعت حصة ${data.courseTitleFr ?? ''} (${data.courseCode ?? ''}) ليوم ${data.occurrenceDate}.`,
        type: 'class_restored',
        data: {
          cancellationId: id,
          entryId: data.timetableEntryId as string,
          courseId: data.courseId as string,
          groupId: data.groupId as string,
          date: data.occurrenceDate as string,
          dayOfWeek: data.dayOfWeek as number,
        },
      });
    }

    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
});
