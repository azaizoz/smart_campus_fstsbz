import { Router } from 'express';
import { z } from 'zod';
import { getMessaging } from 'firebase-admin/messaging';
import { adminDb } from '../config/firebase.js';
import { requireAuth } from '../middleware/auth.js';

export const notificationsRouter = Router();

notificationsRouter.use(requireAuth);

export interface NotifyPayload {
  title: string;
  body: string;
  type: 'cancellation' | 'class_restored' | 'slot_added' | 'grade_published' | 'exam_created' | 'announcement' | 'club_publication' | 'cours_published' | 'support_reply' | 'ftouri_gift' | 'general';
  data?: Record<string, string | number | boolean>;
}

// The phone registers its FCM token after login (one doc per token/device).
const RegisterTokenSchema = z.object({
  token: z.string().min(10).max(500),
  platform: z.enum(['android', 'ios', 'web']).default('android'),
});

notificationsRouter.post('/notifications/token', async (req, res, next) => {
  try {
    const user = req.actor!;
    const parsed = RegisterTokenSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const { token, platform } = parsed.data;
    await adminDb.collection('fcm_tokens').doc(token).set(
      {
        uid: user.uid,
        token,
        platform,
        updatedAt: new Date().toISOString(),
      },
      { merge: true },
    );
    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
});

// Logout: remove this device's token registrations for the caller.
notificationsRouter.delete('/notifications/token', async (req, res, next) => {
  try {
    const user = req.actor!;
    const snap = await adminDb
      .collection('fcm_tokens')
      .where('uid', '==', user.uid)
      .get();
    await Promise.all(snap.docs.map((d) => d.ref.delete()));
    res.json({ ok: true, removed: snap.size });
  } catch (err) {
    next(err);
  }
});

// Inbox: the user's own notifications, newest first (sorted in memory, no composite index).
notificationsRouter.get('/notifications', async (req, res, next) => {
  try {
    const user = req.actor!;
    const snap = await adminDb
      .collection('notification_outbox')
      .where('recipientUid', '==', user.uid)
      .limit(100)
      .get();
    const notifications = snap.docs.map((d) => d.data());
    notifications.sort((a: any, b: any) => (a.createdAt < b.createdAt ? 1 : -1));
    res.json({ notifications: notifications.slice(0, 50) });
  } catch (err) {
    next(err);
  }
});

// Mark one notification as read.
notificationsRouter.post('/notifications/:id/read', async (req, res, next) => {
  try {
    const user = req.actor!;
    const id = String(req.params.id);
    const ref = adminDb.collection('notification_outbox').doc(id);
    const snap = await ref.get();
    if (!snap.exists || (snap.data() as any).recipientUid !== user.uid) {
      res.status(404).json({ error: 'NOTIFICATION_NOT_FOUND' });
      return;
    }
    await ref.update({ isRead: true });
    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
});

// Send a push + an inbox record to a list of users.
// NEVER throws: a failed push (e.g. in the emulator, no real FCM)
// must never break the request that triggered the notification.
export async function notifyUsers(uids: string[], payload: NotifyPayload): Promise<void> {
  try {
    const uniqueUids = [...new Set(uids.filter(Boolean))];
    if (uniqueUids.length === 0) return;

    const now = new Date().toISOString();
    const data: Record<string, string> = { type: payload.type };
    for (const [k, v] of Object.entries(payload.data ?? {})) data[k] = String(v);

    // 1. Inbox record (works everywhere, including the emulator).
    // Chunked: a Firestore batch holds at most 500 writes, and a club
    // publication notifies every student and professor.
    for (let i = 0; i < uniqueUids.length; i += 400) {
      const batch = adminDb.batch();
      for (const uid of uniqueUids.slice(i, i + 400)) {
        const ref = adminDb.collection('notification_outbox').doc();
        batch.set(ref, {
          id: ref.id,
          recipientUid: uid,
          title: payload.title,
          body: payload.body,
          type: payload.type,
          data,
          isRead: false,
          createdAt: now,
        });
      }
      await batch.commit();
    }

    // 2. Push via FCM (real Firebase only).
    try {
      const tokensSnap = await adminDb.collection('fcm_tokens').get();
      const tokens = tokensSnap.docs
        .map((d) => d.data() as any)
        .filter((t) => uniqueUids.includes(t.uid))
        .map((t) => String(t.token));
      if (tokens.length === 0) return;

      const messaging = getMessaging();
      for (let i = 0; i < tokens.length; i += 500) {
        const chunk = tokens.slice(i, i + 500);
        const result = await messaging.sendEachForMulticast({
          tokens: chunk,
          notification: { title: payload.title, body: payload.body },
          data,
        });
        // Delete tokens FCM says are dead.
        const dead: string[] = [];
        result.responses.forEach((r, idx) => {
          const code = (r.error as any)?.code as string | undefined;
          if (
            !r.success &&
            (code === 'messaging/registration-token-not-registered' ||
              code === 'messaging/invalid-registration-token')
          ) {
            dead.push(chunk[idx]);
          }
        });
        for (const token of dead) {
          await adminDb.collection('fcm_tokens').doc(token).delete().catch(() => undefined);
        }
      }
    } catch (err) {
      console.error('[notify] FCM send failed (inbox record kept):', err);
    }
  } catch (err) {
    console.error('[notify] notifyUsers failed:', err);
  }
}

// Notify all active students of one group.
export async function notifyGroupStudents(groupId: string, payload: NotifyPayload): Promise<void> {
  try {
    const snap = await adminDb
      .collection('users')
      .where('role', '==', 'student')
      .where('groupId', '==', groupId)
      .where('isActive', '==', true)
      .get();
    await notifyUsers(
      snap.docs.map((d) => d.id),
      payload,
    );
  } catch (err) {
    console.error('[notify] notifyGroupStudents failed:', err);
  }
}
