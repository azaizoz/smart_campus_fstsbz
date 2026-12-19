import { Router } from 'express';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { adminDb } from '../config/firebase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { writeAuditLog } from '../services/audit.js';
import { notifyUsers } from './notifications.js';

export const announcementsRouter = Router();

announcementsRouter.use(requireAuth);

const TargetScopeSchema = z.enum(['all', 'department', 'group']);

const CreateAnnouncementSchema = z.object({
  titleFr: z.string().trim().min(1).max(200),
  titleAr: z.string().trim().min(1).max(200),
  bodyFr: z.string().trim().min(1).max(2000),
  bodyAr: z.string().trim().min(1).max(2000),
  targetScope: TargetScopeSchema,
  targetIds: z.array(z.string().trim().min(1)).default([]),
  published: z.boolean().optional(),
});

const UpdateAnnouncementSchema = z.object({
  titleFr: z.string().trim().min(1).max(200).optional(),
  titleAr: z.string().trim().min(1).max(200).optional(),
  bodyFr: z.string().trim().min(1).max(2000).optional(),
  bodyAr: z.string().trim().min(1).max(2000).optional(),
  targetScope: TargetScopeSchema.optional(),
  targetIds: z.array(z.string().trim().min(1)).optional(),
});

function toJson(id: string, d: FirebaseFirestore.DocumentData) {
  const createdAt = d.createdAt?.toDate?.() ?? null;
  const updatedAt = d.updatedAt?.toDate?.() ?? null;
  return {
    id,
    titleFr: d.titleFr as string,
    titleAr: d.titleAr as string,
    bodyFr: d.bodyFr as string,
    bodyAr: d.bodyAr as string,
    targetScope: d.targetScope as string,
    targetIds: (d.targetIds as string[]) ?? [],
    published: d.published as boolean,
    createdByUid: d.createdByUid as string,
    createdByName: d.createdByName as string,
    createdAt: createdAt ? createdAt.toISOString() : null,
    updatedAt: updatedAt ? updatedAt.toISOString() : null,
  };
}

// Notify targeted active students+professors (deep-links to the annonce).
async function notifyAnnouncement(id: string, a: {
  titleAr: string; bodyAr: string; targetScope: string; targetIds: string[];
}): Promise<void> {
  try {
    const snap = await adminDb.collection('users').where('isActive', '==', true).get();
    const uids = snap.docs
      .filter((d) => {
        const u = d.data();
        if (u.role !== 'student' && u.role !== 'professor') return false;
        return isTargeted(
          { targetScope: a.targetScope, targetIds: a.targetIds } as ReturnType<typeof toJson>,
          u.role as string,
          (u.departmentId as string) ?? null,
          (u.groupId as string) ?? null,
        );
      })
      .map((d) => d.id);
    await notifyUsers(uids, {
      title: a.titleAr,
      body: a.bodyAr,
      type: 'announcement',
      data: { announcementId: id },
    });
  } catch (err) {
    console.error('[announcements] notify failed:', err);
  }
}

function isTargeted(
  a: ReturnType<typeof toJson>,
  role: string,
  departmentId: string | null,
  groupId: string | null,
): boolean {
  if (a.targetScope === 'all') return true;
  if (a.targetScope === 'department') return departmentId != null && a.targetIds.includes(departmentId);
  if (a.targetScope === 'group') return groupId != null && a.targetIds.includes(groupId);
  return false;
}

// POST /api/announcements — admin (any target) or professor (own classes only)
announcementsRouter.post('/announcements', requireRole('admin', 'professor'), async (req, res, next) => {
  try {
    const parsed = CreateAnnouncementSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const { targetScope, targetIds } = parsed.data;
    if (targetScope !== 'all' && targetIds.length === 0) {
      res.status(400).json({ error: 'TARGET_REQUIRED', message: 'targetIds required for department/group scope.' });
      return;
    }
    const actor = req.actor!;
    if (actor.role === 'professor') {
      // A professor announces only to his own classes (timetable groups).
      if (targetScope !== 'group' || targetIds.length === 0) {
        res.status(403).json({ error: 'FORBIDDEN', message: 'Professors announce to their own classes only.' });
        return;
      }
      const tt = await adminDb.collection('timetable_entries')
        .where('professorId', '==', actor.uid).get();
      const own = new Set(tt.docs.map((d) => String(d.data().groupId ?? '')));
      if (targetIds.some((g) => !own.has(g))) {
        res.status(403).json({ error: 'FORBIDDEN', message: 'You can only announce to your own classes.' });
        return;
      }
    }
    const ref = adminDb.collection('announcements').doc();
    const now = FieldValue.serverTimestamp();
    await ref.set({
      ...parsed.data,
      published: parsed.data.published ?? false,
      createdByUid: actor.uid,
      createdByName: actor.fullNameFr,
      createdAt: now,
      updatedAt: now,
    });
    await writeAuditLog({
      action: 'ANNOUNCEMENT_CREATED',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'announcements',
      targetId: ref.id,
      summary: `Created announcement "${parsed.data.titleFr}" (${targetScope}).`,
    });
    if (parsed.data.published) {
      await notifyAnnouncement(ref.id, {
        titleAr: parsed.data.titleAr,
        bodyAr: parsed.data.bodyAr,
        targetScope,
        targetIds,
      });
    }
    const snap = await ref.get();
    res.status(201).json({ announcement: toJson(ref.id, snap.data()!) });
  } catch (err) {
    next(err);
  }
});

// GET /api/announcements — admin: all; others: published + targeted
announcementsRouter.get('/announcements', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const col = adminDb.collection('announcements');
    if (actor.role === 'admin') {
      let query: FirebaseFirestore.Query = col.orderBy('createdAt', 'desc').limit(50);
      const published = req.query.published as string | undefined;
      if (published === 'true' || published === 'false') {
        query = col.where('published', '==', published === 'true').orderBy('createdAt', 'desc').limit(50);
      }
      const snap = await query.get();
      res.json({ announcements: snap.docs.map((d) => toJson(d.id, d.data())) });
      return;
    }
    const snap = await col.where('published', '==', true).orderBy('createdAt', 'desc').limit(50).get();
    const all = snap.docs.map((d) => toJson(d.id, d.data()));
    const visible = all.filter((a) =>
      a.createdByUid === actor.uid ||
      isTargeted(a, actor.role, actor.departmentId ?? null, actor.groupId ?? null),
    );
    res.json({ announcements: visible });
  } catch (err) {
    next(err);
  }
});

// POST /api/announcements/:id/publish | /unpublish — admin only
for (const [path, value, action] of [
  ['/announcements/:id/publish', true, 'ANNOUNCEMENT_PUBLISHED'],
  ['/announcements/:id/unpublish', false, 'ANNOUNCEMENT_UNPUBLISHED'],
] as const) {
  announcementsRouter.post(path, requireRole('admin'), async (req, res, next) => {
    try {
      const actor = req.actor!;
      const ref = adminDb.collection('announcements').doc(req.params.id as string);
      const snap = await ref.get();
      if (!snap.exists) {
        res.status(404).json({ error: 'ANNOUNCEMENT_NOT_FOUND' });
        return;
      }
      await ref.update({ published: value, updatedAt: FieldValue.serverTimestamp() });
      await writeAuditLog({
        action,
        actorId: actor.uid,
        actorRole: actor.role,
        targetCollection: 'announcements',
        targetId: ref.id,
        summary: `${value ? 'Published' : 'Unpublished'} announcement ${ref.id}.`,
      });
      if (value && snap.data()?.published !== true) {
        const d = snap.data()!;
        await notifyAnnouncement(ref.id, {
          titleAr: d.titleAr as string,
          bodyAr: d.bodyAr as string,
          targetScope: d.targetScope as string,
          targetIds: (d.targetIds as string[]) ?? [],
        });
      }
      res.json({ ok: true });
    } catch (err) {
      next(err);
    }
  });
}

// PATCH /api/announcements/:id — admin only
announcementsRouter.patch('/announcements/:id', requireRole('admin'), async (req, res, next) => {
  try {
    const parsed = UpdateAnnouncementSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const ref = adminDb.collection('announcements').doc(req.params.id as string);
    const snap = await ref.get();
    if (!snap.exists) {
      res.status(404).json({ error: 'ANNOUNCEMENT_NOT_FOUND' });
      return;
    }
    const existing = snap.data()!;
    const nextScope = parsed.data.targetScope ?? (existing.targetScope as string);
    const nextIds = parsed.data.targetIds ?? (existing.targetIds as string[] ?? []);
    if (nextScope !== 'all' && nextIds.length === 0) {
      res.status(400).json({ error: 'TARGET_REQUIRED', message: 'targetIds required for department/group scope.' });
      return;
    }
    await ref.update({ ...parsed.data, updatedAt: FieldValue.serverTimestamp() });
    await writeAuditLog({
      action: 'ANNOUNCEMENT_UPDATED',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'announcements',
      targetId: ref.id,
      summary: `Updated announcement ${ref.id}.`,
    });
    const updated = await ref.get();
    res.json({ announcement: toJson(ref.id, updated.data()!) });
  } catch (err) {
    next(err);
  }
});

// DELETE /api/announcements/:id — admin only
announcementsRouter.delete('/announcements/:id', requireRole('admin'), async (req, res, next) => {
  try {
    const actor = req.actor!;
    const ref = adminDb.collection('announcements').doc(req.params.id as string);
    const snap = await ref.get();
    if (!snap.exists) {
      res.status(404).json({ error: 'ANNOUNCEMENT_NOT_FOUND' });
      return;
    }
    await ref.delete();
    await writeAuditLog({
      action: 'ANNOUNCEMENT_DELETED',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'announcements',
      targetId: ref.id,
      summary: `Deleted announcement ${ref.id}.`,
    });
    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
});
