import { Router } from 'express';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { adminDb } from '../config/firebase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { writeAuditLog } from '../services/audit.js';
import { notifyUsers } from './notifications.js';

export const supportRouter = Router();

supportRouter.use(requireAuth);

const CreateTicketSchema = z.object({
  subject: z.string().trim().min(1).max(200),
  message: z.string().trim().min(1).max(2000),
});

const UpdateTicketSchema = z.object({
  status: z.enum(['open', 'in_progress', 'closed']).optional(),
  adminReply: z.string().trim().max(2000).nullable().optional(),
});

function toJson(id: string, d: FirebaseFirestore.DocumentData) {
  const createdAt = d.createdAt?.toDate?.() ?? null;
  const updatedAt = d.updatedAt?.toDate?.() ?? null;
  const closedAt = d.closedAt?.toDate?.() ?? null;
  return {
    id,
    studentId: d.studentId as string,
    studentName: d.studentName as string,
    subject: d.subject as string,
    message: d.message as string,
    status: d.status as string,
    adminReply: (d.adminReply as string | null) ?? null,
    createdAt: createdAt ? createdAt.toISOString() : null,
    updatedAt: updatedAt ? updatedAt.toISOString() : null,
    closedAt: closedAt ? closedAt.toISOString() : null,
  };
}

// POST /api/support/tickets — student only
supportRouter.post('/support/tickets', requireRole('student'), async (req, res, next) => {
  try {
    const parsed = CreateTicketSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const ref = adminDb.collection('support_tickets').doc();
    const now = FieldValue.serverTimestamp();
    await ref.set({
      studentId: actor.uid,
      studentName: actor.fullNameFr,
      subject: parsed.data.subject,
      message: parsed.data.message,
      status: 'open',
      adminReply: null,
      createdAt: now,
      updatedAt: now,
      closedAt: null,
    });
    const snap = await ref.get();
    res.status(201).json({ ticket: toJson(ref.id, snap.data()!) });
  } catch (err) {
    next(err);
  }
});

// GET /api/support/tickets — student: own; admin: all (optional ?status=)
supportRouter.get('/support/tickets', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const col = adminDb.collection('support_tickets');
    let query: FirebaseFirestore.Query;
    if (actor.role === 'admin') {
      const status = req.query.status as string | undefined;
      query = status
        ? col.where('status', '==', status).orderBy('createdAt', 'desc').limit(100)
        : col.orderBy('createdAt', 'desc').limit(100);
    } else if (actor.role === 'student') {
      query = col.where('studentId', '==', actor.uid).orderBy('createdAt', 'desc').limit(100);
    } else {
      res.status(403).json({ error: 'FORBIDDEN' });
      return;
    }
    const snap = await query.get();
    res.json({ tickets: snap.docs.map((d) => toJson(d.id, d.data())) });
  } catch (err) {
    next(err);
  }
});

// GET /api/support/tickets/:id — owner student or admin
supportRouter.get('/support/tickets/:id', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const ref = adminDb.collection('support_tickets').doc(req.params.id as string);
    const snap = await ref.get();
    if (!snap.exists) {
      res.status(404).json({ error: 'TICKET_NOT_FOUND' });
      return;
    }
    const data = snap.data()!;
    if (actor.role !== 'admin' && data.studentId !== actor.uid) {
      res.status(403).json({ error: 'FORBIDDEN' });
      return;
    }
    res.json({ ticket: toJson(ref.id, data) });
  } catch (err) {
    next(err);
  }
});

// PATCH /api/support/tickets/:id — admin only (reply / change status)
supportRouter.patch('/support/tickets/:id', requireRole('admin'), async (req, res, next) => {
  try {
    const parsed = UpdateTicketSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const ref = adminDb.collection('support_tickets').doc(req.params.id as string);
    const snap = await ref.get();
    if (!snap.exists) {
      res.status(404).json({ error: 'TICKET_NOT_FOUND' });
      return;
    }
    const update: Record<string, unknown> = {
      ...parsed.data,
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (parsed.data.status === 'closed') update.closedAt = FieldValue.serverTimestamp();
    if (parsed.data.status && parsed.data.status !== 'closed') update.closedAt = null;
    await ref.update(update);
    await writeAuditLog({
      action: 'SUPPORT_TICKET_UPDATED',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'support_tickets',
      targetId: ref.id,
      summary: `Updated support ticket ${ref.id} (${parsed.data.status ?? 'reply'}).`,
    });
    // Notify the student (deep-links to their ticket).
    const studentId = snap.data()?.studentId as string | undefined;
    if (studentId && (parsed.data.adminReply || parsed.data.status)) {
      await notifyUsers([studentId], {
        title: 'رد على تذكرتك',
        body: parsed.data.adminReply
          ? `رد الأدمن على «${snap.data()?.subject ?? ''}»`
          : `تغيّرت حالة تذكرتك «${snap.data()?.subject ?? ''}»`,
        type: 'support_reply',
        data: { ticketId: ref.id },
      });
    }
    const updated = await ref.get();
    res.json({ ticket: toJson(ref.id, updated.data()!) });
  } catch (err) {
    next(err);
  }
});
