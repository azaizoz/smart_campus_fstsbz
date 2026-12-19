import { Router } from 'express';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { adminDb } from '../config/firebase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { notifyUsers } from './notifications.js';
import { writeAuditLog } from '../services/audit.js';

export const gradesRouter = Router();

gradesRouter.use(requireAuth);

const ScoreSchema = z.number().min(0).max(20).nullable().optional();

function computeAverage(
  tp: number | null,
  ds: number | null,
  examen: number | null,
): number | null {
  const parts: Array<[number, number]> = [];
  if (tp != null) parts.push([tp, 20]);
  if (ds != null) parts.push([ds, 30]);
  if (examen != null) parts.push([examen, 50]);
  if (parts.length === 0) return null;
  const totalWeight = parts.reduce((s, [, w]) => s + w, 0);
  const weighted = parts.reduce((s, [score, w]) => s + score * w, 0);
  return Math.round((weighted / totalWeight) * 100) / 100;
}

const UpsertGradeSchema = z.object({
  courseId: z.string().trim().min(1),
  studentId: z.string().trim().min(1),
  tp: ScoreSchema,
  ds: ScoreSchema,
  examen: ScoreSchema,
  published: z.boolean().optional(),
});

gradesRouter.post('/grades', requireRole('professor'), async (req, res, next) => {
  try {
    const parsed = UpsertGradeSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const { courseId, studentId } = parsed.data;
    const actor = req.actor!;

    const courseSnap = await adminDb.collection('courses').doc(courseId).get();
    if (!courseSnap.exists) {
      res.status(404).json({ error: 'COURSE_NOT_FOUND', message: 'Course not found.' });
      return;
    }
    const course = courseSnap.data()!;
    const ownsCourse = course.professorId === actor.uid;
    if (!ownsCourse) {
      // TD/TP professors grade the classes they actually teach.
      const tt = await adminDb.collection('timetable_entries')
        .where('professorId', '==', actor.uid).get();
      const teaches = tt.docs.some((d) => d.data().courseId === courseId);
      if (!teaches) {
        res.status(403).json({ error: 'NOT_YOUR_COURSE', message: 'You can only grade your own courses.' });
        return;
      }
    }

    const studentSnap = await adminDb.collection('users').doc(studentId).get();
    if (!studentSnap.exists || studentSnap.data()?.role !== 'student') {
      res.status(404).json({ error: 'STUDENT_NOT_FOUND', message: 'Student not found.' });
      return;
    }
    const student = studentSnap.data()!;
    let enrolled = Array.isArray(course.groupIds) && course.groupIds.includes(student.groupId);
    if (!enrolled && course.professorId !== actor.uid) {
      const tt = await adminDb.collection('timetable_entries')
        .where('professorId', '==', actor.uid).get();
      enrolled = tt.docs.some((d) => d.data().courseId === courseId && d.data().groupId === student.groupId);
    }
    if (!student.isActive || !enrolled) {
      res.status(403).json({ error: 'NOT_ENROLLED', message: 'Student is not enrolled in this course.' });
      return;
    }

    const id = `${courseId}_${studentId}`;
    const ref = adminDb.collection('grades').doc(id);
    const existingSnap = await ref.get();
    const existing = existingSnap.exists ? existingSnap.data()! : null;

    const tp = parsed.data.tp !== undefined ? parsed.data.tp : (existing?.tp ?? null);
    const ds = parsed.data.ds !== undefined ? parsed.data.ds : (existing?.ds ?? null);
    const examen = parsed.data.examen !== undefined ? parsed.data.examen : (existing?.examen ?? null);
    const published = parsed.data.published !== undefined ? parsed.data.published : (existing?.published ?? false);

    if (tp == null && ds == null && examen == null) {
      res.status(400).json({ error: 'NO_SCORES', message: 'At least one score (tp, ds or examen) is required.' });
      return;
    }

    const payload = {
      courseId,
      courseCode: course.code,
      courseTitleFr: course.titleFr,
      courseTitleAr: course.titleAr,
      professorId: actor.uid,
      professorNameFr: actor.fullNameFr,
      professorNameAr: actor.fullNameAr,
      studentId,
      studentCode: student.studentCode ?? null,
      studentFullNameFr: student.fullNameFr,
      studentFullNameAr: student.fullNameAr,
      groupId: student.groupId,
      semester: course.semester ?? 'S1-2026',
      tp,
      ds,
      examen,
      average: computeAverage(tp, ds, examen),
      published,
      updatedAt: FieldValue.serverTimestamp(),
    };

    if (existing) {
      await ref.update(payload);
    } else {
      await ref.set({ ...payload, createdAt: FieldValue.serverTimestamp() });
    }

    await writeAuditLog({
      action: 'GRADE_SAVED',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'grades',
      targetId: id,
      summary: `Saved grade for ${student.studentCode ?? studentId} in ${course.code} (avg ${payload.average}, published ${published})`,
    });

    res.status(existing ? 200 : 201).json({ grade: { id, ...payload }, created: !existing });
  } catch (err) {
    next(err);
  }
});

gradesRouter.get('/grades/students', requireRole('professor', 'admin'), async (req, res, next) => {
  try {
    const actor = req.actor!;
    let coursesSnap;
    const taughtGroupCourses = new Map<string, string[]>();
    if (actor.role === 'professor') {
      coursesSnap = await adminDb
        .collection('courses')
        .where('professorId', '==', actor.uid)
        .where('isActive', '==', true)
        .get();
      const tt = await adminDb.collection('timetable_entries')
        .where('professorId', '==', actor.uid).get();
      for (const d of tt.docs) {
        const gid = String(d.data().groupId ?? '');
        const cid = String(d.data().courseId ?? '');
        if (!gid || !cid) continue;
        const list = taughtGroupCourses.get(gid) ?? [];
        if (!list.includes(cid)) list.push(cid);
        taughtGroupCourses.set(gid, list);
      }
    } else {
      coursesSnap = await adminDb.collection('courses').where('isActive', '==', true).get();
    }
    const groupToCourses = new Map<string, string[]>(taughtGroupCourses);
    for (const doc of coursesSnap.docs) {
      const c = doc.data();
      for (const gid of (c.groupIds as string[] ?? [])) {
        const list = groupToCourses.get(gid) ?? [];
        if (!list.includes(doc.id)) list.push(doc.id);
        groupToCourses.set(gid, list);
      }
    }

    const usersSnap = await adminDb
      .collection('users')
      .where('role', '==', 'student')
      .where('isActive', '==', true)
      .get();

    const { groupId } = req.query;
    let students = usersSnap.docs
      .map((d) => ({ uid: d.id, ...d.data() }))
      .filter((u: any) => u.groupId && groupToCourses.has(u.groupId))
      .map((u: any) => ({
        uid: u.uid,
        studentCode: u.studentCode ?? null,
        fullNameFr: u.fullNameFr,
        fullNameAr: u.fullNameAr,
        groupId: u.groupId,
        courseIds: groupToCourses.get(u.groupId) ?? [],
      }))
      .sort((a: any, b: any) => String(a.fullNameFr).localeCompare(String(b.fullNameFr)));

    if (typeof groupId === 'string' && groupId.length > 0) {
      students = students.filter((s) => s.groupId === groupId);
    }

    res.json({ students });
  } catch (err) {
    next(err);
  }
});

gradesRouter.get('/grades', async (req, res, next) => {
  try {
    const actor = req.actor!;
    let query: FirebaseFirestore.Query = adminDb.collection('grades');

    if (actor.role === 'student') {
      query = query.where('studentId', '==', actor.uid);
    } else if (actor.role === 'professor') {
      query = query.where('professorId', '==', actor.uid);
    }

    const snap = await query.get();
    let list = snap.docs.map((d) => ({ id: d.id, ...d.data() }));

    if (actor.role === 'student') {
      list = list.filter((g: any) => g.published === true);
    } else {
      const { courseId, studentId, groupId, published } = req.query;
      if (typeof courseId === 'string' && courseId.length > 0) {
        list = list.filter((g: any) => g.courseId === courseId);
      }
      if (typeof studentId === 'string' && studentId.length > 0) {
        list = list.filter((g: any) => g.studentId === studentId);
      }
      if (typeof groupId === 'string' && groupId.length > 0) {
        list = list.filter((g: any) => g.groupId === groupId);
      }
      if (published === 'true' || published === 'false') {
        list = list.filter((g: any) => g.published === (published === 'true'));
      }
    }

    list.sort((a: any, b: any) =>
      String(a.courseCode).localeCompare(String(b.courseCode)) ||
      String(a.studentFullNameFr).localeCompare(String(b.studentFullNameFr)),
    );

    res.json({ grades: list });
  } catch (err) {
    next(err);
  }
});

async function setPublished(req: any, res: any, next: any, value: boolean) {
  try {
    const actor = req.actor!;
    const id = String(req.params.id);
    const ref = adminDb.collection('grades').doc(id);
    const snap = await ref.get();
    if (!snap.exists) {
      res.status(404).json({ error: 'NOT_FOUND', message: 'Grade not found.' });
      return;
    }
    const data = snap.data()!;
    if (actor.role === 'professor' && data.professorId !== actor.uid) {
      res.status(403).json({ error: 'NOT_YOUR_COURSE', message: 'You can only publish your own grades.' });
      return;
    }
    if (actor.role === 'student') {
      res.status(403).json({ error: 'FORBIDDEN', message: 'Students cannot publish grades.' });
      return;
    }
    await ref.update({ published: value, updatedAt: FieldValue.serverTimestamp() });
    await writeAuditLog({
      action: value ? 'GRADE_PUBLISHED' : 'GRADE_UNPUBLISHED',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'grades',
      targetId: id,
      summary: `${value ? 'Published' : 'Unpublished'} grade ${id}`,
    });

    if (value) {
      await notifyUsers([data.studentId], {
        title: 'نتيجة جديدة',
        body: `تم نشر نتيجتك في ${data.courseCode ?? data.courseId}${data.average != null ? ` — المعدل: ${data.average}` : ''}`,
        type: 'grade_published',
        data: { gradeId: id, courseId: data.courseId, studentId: data.studentId },
      });
    }
    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
}

gradesRouter.post('/grades/:id/publish', (req, res, next) => setPublished(req, res, next, true));
gradesRouter.post('/grades/:id/unpublish', (req, res, next) => setPublished(req, res, next, false));

gradesRouter.delete('/grades/:id', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const id = String(req.params.id);
    const ref = adminDb.collection('grades').doc(id);
    const snap = await ref.get();
    if (!snap.exists) {
      res.status(404).json({ error: 'NOT_FOUND', message: 'Grade not found.' });
      return;
    }
    const data = snap.data()!;
    if (actor.role === 'professor' && data.professorId !== actor.uid) {
      res.status(403).json({ error: 'NOT_YOUR_COURSE', message: 'You can only delete your own grades.' });
      return;
    }
    if (actor.role === 'student') {
      res.status(403).json({ error: 'FORBIDDEN', message: 'Students cannot delete grades.' });
      return;
    }
    await ref.delete();
    await writeAuditLog({
      action: 'GRADE_DELETED',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'grades',
      targetId: id,
      summary: `Deleted grade ${id}`,
    });
    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
});
