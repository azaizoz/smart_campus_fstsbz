import { Router } from 'express';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { adminDb } from '../config/firebase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { notifyGroupStudents, notifyUsers} from './notifications.js';
import { writeAuditLog } from '../services/audit.js';
import { isValidMinuteRange, slotsOverlap } from '../services/timetableLogic.js';

export const academicsRouter = Router();

academicsRouter.use(requireAuth);

// Shared reference read for authenticated active users
academicsRouter.get('/academics/reference', async (_req, res, next) => {
  try {
    const [deptSnap, grpSnap, crsSnap] = await Promise.all([
      adminDb.collection('departments').where('isActive', '==', true).get(),
      adminDb.collection('groups').where('isActive', '==', true).get(),
      adminDb.collection('courses').where('isActive', '==', true).get(),
    ]);

    res.json({
      departments: deptSnap.docs.map((d) => ({ id: d.id, ...d.data() })),
      groups: grpSnap.docs.map((d) => ({ id: d.id, ...d.data() })),
      courses: crsSnap.docs.map((d) => ({ id: d.id, ...d.data() })),
    });
  } catch (err) {
    next(err);
  }
});

// Role-scoped timetable read
academicsRouter.get('/timetable', async (req, res, next) => {
  try {
    const actor = req.actor!;
    let query: FirebaseFirestore.Query = adminDb
      .collection('timetable_entries')
      .where('isActive', '==', true);

    if (actor.role === 'student') {
      if (!actor.groupId) {
        res.json({ entries: [] });
        return;
      }
      query = query.where('groupId', '==', actor.groupId);
    } else if (actor.role === 'professor') {
      query = query.where('professorId', '==', actor.uid);
    } else if (actor.role === 'admin') {
      const { groupId, professorId } = req.query;
      if (typeof groupId === 'string' && groupId.length > 0) {
        query = query.where('groupId', '==', groupId);
      } else if (typeof professorId === 'string' && professorId.length > 0) {
        query = query.where('professorId', '==', professorId);
      }
    }

    const snap = await query.get();
    const entries = snap.docs
      .map((d) => ({ id: d.id, ...d.data() }))
      .sort((a: any, b: any) => a.dayOfWeek - b.dayOfWeek || a.startMinute - b.startMinute);

    res.json({ entries });
  } catch (err) {
    next(err);
  }
});

// --- Admin Academic CRUD ---

const DepartmentSchema = z.object({
  id: z.string().trim().min(2).max(40).optional(),
  code: z.string().trim().min(2).max(20),
  nameFr: z.string().trim().min(2).max(120),
  nameAr: z.string().trim().min(2).max(120),
});

academicsRouter.post('/admin/departments', requireRole('admin'), async (req, res, next) => {
  try {
    const parsed = DepartmentSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }

    const docRef = parsed.data.id
      ? adminDb.collection('departments').doc(parsed.data.id)
      : adminDb.collection('departments').doc();

    const payload = {
      code: parsed.data.code.toUpperCase(),
      nameFr: parsed.data.nameFr,
      nameAr: parsed.data.nameAr,
      isActive: true,
      createdAt: FieldValue.serverTimestamp(),
    };
    await docRef.set(payload);

    await writeAuditLog({
      action: 'DEPARTMENT_CREATED',
      actorId: req.actor!.uid,
      actorRole: req.actor!.role,
      targetCollection: 'departments',
      targetId: docRef.id,
      summary: `Created department ${payload.code}`,
    });

    res.status(201).json({ department: { id: docRef.id, ...payload } });
  } catch (err) {
    next(err);
  }
});

const GroupSchema = z.object({
  id: z.string().trim().min(2).max(50).optional(),
  departmentId: z.string().trim().min(1),
  code: z.string().trim().min(2).max(30),
  level: z.string().trim().min(1).max(30),
  nameFr: z.string().trim().min(2).max(120),
  nameAr: z.string().trim().min(2).max(120),
  academicYear: z.string().trim().min(4).max(20).default('2026-2027'),
});

academicsRouter.post('/admin/groups', requireRole('admin'), async (req, res, next) => {
  try {
    const parsed = GroupSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }

    const deptSnap = await adminDb.collection('departments').doc(parsed.data.departmentId).get();
    if (!deptSnap.exists) {
      res.status(400).json({ error: 'INVALID_DEPARTMENT', message: 'Department does not exist.' });
      return;
    }

    const docRef = parsed.data.id
      ? adminDb.collection('groups').doc(parsed.data.id)
      : adminDb.collection('groups').doc();

    const payload = {
      departmentId: parsed.data.departmentId,
      code: parsed.data.code.toUpperCase(),
      level: parsed.data.level,
      nameFr: parsed.data.nameFr,
      nameAr: parsed.data.nameAr,
      academicYear: parsed.data.academicYear,
      isActive: true,
      createdAt: FieldValue.serverTimestamp(),
    };
    await docRef.set(payload);

    await writeAuditLog({
      action: 'GROUP_CREATED',
      actorId: req.actor!.uid,
      actorRole: req.actor!.role,
      targetCollection: 'groups',
      targetId: docRef.id,
      summary: `Created group ${payload.code}`,
    });

    res.status(201).json({ group: { id: docRef.id, ...payload } });
  } catch (err) {
    next(err);
  }
});

const CourseSchema = z.object({
  id: z.string().trim().min(2).max(50).optional(),
  code: z.string().trim().min(2).max(30),
  titleFr: z.string().trim().min(2).max(150),
  titleAr: z.string().trim().min(2).max(150),
  departmentId: z.string().trim().min(1),
  professorId: z.string().trim().min(1),
  groupIds: z.array(z.string().trim().min(1)).min(1),
  semester: z.string().trim().min(2).max(30).default('S1-2026'),
});

academicsRouter.post('/admin/courses', requireRole('admin'), async (req, res, next) => {
  try {
    const parsed = CourseSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }

    const profSnap = await adminDb.collection('users').doc(parsed.data.professorId).get();
    if (!profSnap.exists || profSnap.data()?.role !== 'professor') {
      res.status(400).json({ error: 'INVALID_PROFESSOR', message: 'Assigned user is not an active professor.' });
      return;
    }

    const docRef = parsed.data.id
      ? adminDb.collection('courses').doc(parsed.data.id)
      : adminDb.collection('courses').doc();

    const payload = {
      code: parsed.data.code.toUpperCase(),
      titleFr: parsed.data.titleFr,
      titleAr: parsed.data.titleAr,
      departmentId: parsed.data.departmentId,
      professorId: parsed.data.professorId,
      groupIds: parsed.data.groupIds,
      semester: parsed.data.semester,
      isActive: true,
      createdAt: FieldValue.serverTimestamp(),
    };
    await docRef.set(payload);

    await writeAuditLog({
      action: 'COURSE_CREATED',
      actorId: req.actor!.uid,
      actorRole: req.actor!.role,
      targetCollection: 'courses',
      targetId: docRef.id,
      summary: `Created course ${payload.code}`,
    });

    res.status(201).json({ course: { id: docRef.id, ...payload } });
  } catch (err) {
    next(err);
  }
});

const TimetableEntrySchema = z.object({
  courseId: z.string().trim().min(1),
  professorId: z.string().trim().min(1).optional(),
  groupId: z.string().trim().min(1),
  roomLabel: z.string().trim().min(1).max(60),
  dayOfWeek: z.number().int().min(1).max(7),
  startMinute: z.number().int().min(0).max(1439),
  endMinute: z.number().int().min(1).max(1440),
  sessionType: z.enum(['CM', 'TD', 'TP']),
  semester: z.string().trim().min(2).max(30).default('S1-2026'),
});

academicsRouter.post('/admin/timetable', requireRole('admin'), async (req, res, next) => {
  try {
    const parsed = TimetableEntrySchema.safeParse(req.body);
    if (!parsed.success || !isValidMinuteRange(parsed.data.startMinute, parsed.data.endMinute)) {
      res.status(400).json({ error: 'VALIDATION_ERROR', message: 'Invalid timetable slot input.' });
      return;
    }

    const data = parsed.data;
    const courseSnap = await adminDb.collection('courses').doc(data.courseId).get();
    if (!courseSnap.exists) {
      res.status(404).json({ error: 'COURSE_NOT_FOUND', message: 'Course not found.' });
      return;
    }
    const course = courseSnap.data()!;
    if (!Array.isArray(course.groupIds) || !course.groupIds.includes(data.groupId)) {
      res.status(400).json({ error: 'GROUP_NOT_ENROLLED', message: 'Group is not enrolled in this course.' });
      return;
    }

    const professorId = data.professorId ?? course.professorId;
    const profSnap = await adminDb.collection('users').doc(professorId).get();
    if (!profSnap.exists) {
      res.status(400).json({ error: 'PROFESSOR_NOT_FOUND', message: 'Course professor missing.' });
      return;
    }
    if (profSnap.data()?.role !== 'professor') {
      res.status(400).json({ error: 'INVALID_PROFESSOR', message: 'Assigned user is not a professor.' });
      return;
    }
    const prof = profSnap.data()!;

    // Overlap guard for same dayOfWeek across group, professor, or room
    const sameDaySnap = await adminDb
      .collection('timetable_entries')
      .where('isActive', '==', true)
      .where('dayOfWeek', '==', data.dayOfWeek)
      .get();

    for (const existingDoc of sameDaySnap.docs) {
      const existing = existingDoc.data();
      const candidateSlot = {
        dayOfWeek: data.dayOfWeek,
        startMinute: data.startMinute,
        endMinute: data.endMinute,
      };
      const existingSlot = {
        dayOfWeek: existing.dayOfWeek,
        startMinute: existing.startMinute,
        endMinute: existing.endMinute,
      };
      if (slotsOverlap(candidateSlot, existingSlot)) {
        if (
          existing.groupId === data.groupId ||
          existing.professorId === professorId ||
          existing.roomLabel.toLowerCase() === data.roomLabel.toLowerCase()
        ) {
          res.status(409).json({
            error: 'TIMETABLE_CONFLICT',
            message: 'Time slot conflicts with an existing group, professor, or room session.',
          });
          return;
        }
      }
    }

    const docRef = adminDb.collection('timetable_entries').doc();
    const payload = {
      courseId: data.courseId,
      courseCode: course.code,
      courseTitleFr: course.titleFr,
      courseTitleAr: course.titleAr,
      professorId,
      professorNameFr: prof.fullNameFr,
      professorNameAr: prof.fullNameAr,
      groupId: data.groupId,
      roomLabel: data.roomLabel,
      dayOfWeek: data.dayOfWeek,
      startMinute: data.startMinute,
      endMinute: data.endMinute,
      sessionType: data.sessionType,
      semester: data.semester,
      isActive: true,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };
    await docRef.set(payload);

    await writeAuditLog({
      action: 'TIMETABLE_ENTRY_CREATED',
      actorId: req.actor!.uid,
      actorRole: req.actor!.role,
      targetCollection: 'timetable_entries',
      targetId: docRef.id,
      summary: `Created timetable slot ${course.code} for ${data.groupId}`,
    });

    const dayNamesAr = ['', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
    await notifyGroupStudents(payload.groupId, {
      title: 'حصة جديدة',
      body: `حصة جديدة: ${payload.courseTitleFr} (${payload.courseCode}) — ${dayNamesAr[payload.dayOfWeek]}، ${payload.roomLabel}`,
      type: 'slot_added',
      data: { entryId: docRef.id, courseId: payload.courseId, groupId: payload.groupId, dayOfWeek: payload.dayOfWeek },
    });

    // Notify the professor that the admin added this slot for them
    const profDayAr = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'][data.dayOfWeek % 7];
    const profTime = (m: number) => `${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}`;
    await notifyUsers([professorId], {
      type: 'slot_added',
      title: 'حصة جديدة',
      body: `تمت إضافة حصة ${course.titleFr} (${course.code}) — ${profDayAr} ${profTime(data.startMinute)}–${profTime(data.endMinute)}، قاعة ${data.roomLabel}`,
      data: { entryId: docRef.id, groupId: data.groupId, courseId: data.courseId, dayOfWeek: data.dayOfWeek },
    });

    res.status(201).json({ entry: { id: docRef.id, ...payload } });
  } catch (err) {
    next(err);
  }
});

academicsRouter.delete('/admin/timetable/:id', requireRole('admin'), async (req, res, next) => {
  try {
    const id = String(req.params.id);
    const ref = adminDb.collection('timetable_entries').doc(id);
    const snap = await ref.get();
    if (!snap.exists) {
      res.status(404).json({ error: 'NOT_FOUND', message: 'Timetable entry not found.' });
      return;
    }

    await ref.update({
      isActive: false,
      updatedAt: FieldValue.serverTimestamp(),
    });

    await writeAuditLog({
      action: 'TIMETABLE_ENTRY_DEACTIVATED',
      actorId: req.actor!.uid,
      actorRole: req.actor!.role,
      targetCollection: 'timetable_entries',
      targetId: id,
      summary: `Deactivated timetable entry ${id}`,
    });

    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
});
