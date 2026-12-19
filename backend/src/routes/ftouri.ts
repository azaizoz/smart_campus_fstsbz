import { Router } from 'express';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { adminDb } from '../config/firebase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { writeAuditLog } from '../services/audit.js';
import { notifyUsers } from './notifications.js';

export const ftouriRouter = Router();

ftouriRouter.use(requireAuth);

type Category = 'student' | 'personnel';

const PRICE_PER_5: Record<Category, number> = { student: 1, personnel: 2 };
const PACK_SIZES = [5, 10, 20] as const;

function categoryForRole(role: string): Category {
  return role === 'student' ? 'student' : 'personnel';
}

function makeCode(): string {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  let code = 'TKT-';
  for (let i = 0; i < 6; i++) code += chars[Math.floor(Math.random() * chars.length)];
  return code;
}

async function getBalance(uid: string, role: string) {
  const snap = await adminDb.collection('ftouri_balances').doc(uid).get();
  const category = categoryForRole(role);
  if (!snap.exists) return { balance: 0, category };
  const d = snap.data()!;
  return { balance: (d.balance as number) ?? 0, category: (d.category as Category) ?? category };
}

function toTxJson(d: FirebaseFirestore.DocumentData) {
  const createdAt = d.createdAt?.toDate?.() ?? null;
  return {
    id: d._id as string,
    type: d.type as string,
    quantity: d.quantity as number,
    amountDt: d.amountDt as number | null,
    fromUid: d.fromUid as string | null,
    fromName: d.fromName as string | null,
    toUid: d.toUid as string | null,
    toName: d.toName as string | null,
    code: d.code as string | null,
    status: d.status as string,
    createdAt: createdAt ? createdAt.toISOString() : null,
  };
}

// GET /api/ftouri/balance
ftouriRouter.get('/ftouri/balance', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const { balance, category } = await getBalance(actor.uid, actor.role);
    res.json({ balance, category, pricePer5: PRICE_PER_5[category] });
  } catch (err) {
    next(err);
  }
});

// POST /api/ftouri/purchase { packSize: 5 | 10 | 20 } — cash, credited instantly
const PurchaseSchema = z.object({
  packSize: z.union([z.literal(5), z.literal(10), z.literal(20)]),
});

ftouriRouter.post('/ftouri/purchase', async (req, res, next) => {
  try {
    const parsed = PurchaseSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const { balance, category } = await getBalance(actor.uid, actor.role);
    const packSize = parsed.data.packSize;
    const amountDt = (packSize / 5) * PRICE_PER_5[category];

    await adminDb.runTransaction(async (tx) => {
      const balRef = adminDb.collection('ftouri_balances').doc(actor.uid);
      tx.set(
        balRef,
        { uid: actor.uid, balance: balance + packSize, category, updatedAt: FieldValue.serverTimestamp() },
        { merge: true },
      );
      const txRef = adminDb.collection('ftouri_transactions').doc();
      tx.set(txRef, {
        type: 'purchase',
        quantity: packSize,
        amountDt,
        fromUid: null,
        fromName: null,
        toUid: actor.uid,
        toName: actor.fullNameFr,
        code: null,
        status: 'validated',
        note: 'cash',
        createdAt: FieldValue.serverTimestamp(),
      });
    });

    await writeAuditLog({
      action: 'FTOURI_PURCHASE',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'ftouri_balances',
      targetId: actor.uid,
      summary: `Purchased ${packSize} Ftouri tickets for ${amountDt} DT (cash).`,
      metadata: { packSize, amountDt },
    });

    res.status(201).json({ balance: balance + packSize, category, packSize, amountDt });
  } catch (err) {
    next(err);
  }
});

// POST /api/ftouri/use — 1 ticket = 1 meal, generates a TKT- code
ftouriRouter.post('/ftouri/use', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const { balance, category } = await getBalance(actor.uid, actor.role);
    if (balance < 1) {
      res.status(409).json({ error: 'INSUFFICIENT_BALANCE', message: 'Not enough tickets.' });
      return;
    }

    let code = '';
    for (let i = 0; i < 5; i++) {
      const candidate = makeCode();
      const exists = await adminDb.collection('ftouri_tickets').doc(candidate).get();
      if (!exists.exists) {
        code = candidate;
        break;
      }
    }
    if (!code) {
      res.status(500).json({ error: 'CODE_GENERATION_FAILED' });
      return;
    }

    await adminDb.runTransaction(async (tx) => {
      const balRef = adminDb.collection('ftouri_balances').doc(actor.uid);
      tx.set(
        balRef,
        { uid: actor.uid, balance: balance - 1, category, updatedAt: FieldValue.serverTimestamp() },
        { merge: true },
      );
      tx.set(adminDb.collection('ftouri_tickets').doc(code), {
        code,
        ownerUid: actor.uid,
        ownerFullNameFr: actor.fullNameFr,
        status: 'pending',
        createdAt: FieldValue.serverTimestamp(),
        usedAt: null,
        usedByUid: null,
      });
      const txRef = adminDb.collection('ftouri_transactions').doc();
      tx.set(txRef, {
        type: 'use',
        quantity: 1,
        amountDt: null,
        fromUid: actor.uid,
        fromName: actor.fullNameFr,
        toUid: null,
        toName: null,
        code,
        status: 'pending',
        createdAt: FieldValue.serverTimestamp(),
      });
    });

    await writeAuditLog({
      action: 'FTOURI_USE',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'ftouri_tickets',
      targetId: code,
      summary: `Used 1 Ftouri ticket, code ${code}.`,
    });

    res.status(201).json({ code, balance: balance - 1 });
  } catch (err) {
    next(err);
  }
});

// POST /api/ftouri/validate { code } — admin (canteen) only
const ValidateSchema = z.object({ code: z.string().trim().min(1) });

ftouriRouter.post('/ftouri/validate', requireRole('admin'), async (req, res, next) => {
  try {
    const parsed = ValidateSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const code = parsed.data.code.toUpperCase();
    const ticketRef = adminDb.collection('ftouri_tickets').doc(code);
    const snap = await ticketRef.get();
    if (!snap.exists) {
      res.status(404).json({ error: 'TICKET_NOT_FOUND', message: 'Ticket not found.' });
      return;
    }
    const ticket = snap.data()!;
    if (ticket.status !== 'pending') {
      res.status(409).json({ error: 'ALREADY_USED', message: 'Ticket already used.' });
      return;
    }

    await adminDb.runTransaction(async (tx) => {
      tx.update(ticketRef, {
        status: 'used',
        usedAt: FieldValue.serverTimestamp(),
        usedByUid: actor.uid,
      });
      const txRef = adminDb.collection('ftouri_transactions').doc();
      tx.set(txRef, {
        type: 'validate',
        quantity: 1,
        amountDt: null,
        fromUid: ticket.ownerUid as string,
        fromName: ticket.ownerFullNameFr as string,
        toUid: actor.uid,
        toName: actor.fullNameFr,
        code,
        status: 'validated',
        createdAt: FieldValue.serverTimestamp(),
      });
    });

    await writeAuditLog({
      action: 'FTOURI_VALIDATE',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'ftouri_tickets',
      targetId: code,
      summary: `Validated Ftouri ticket ${code} (1 meal).`,
    });

    res.json({ ok: true, code, ownerUid: ticket.ownerUid, ownerFullNameFr: ticket.ownerFullNameFr });
  } catch (err) {
    next(err);
  }
});

// POST /api/ftouri/gift { to, quantity } — to = email or studentCode
const GiftSchema = z.object({
  to: z.string().trim().min(1),
  quantity: z.number().int().min(1).max(50),
});

ftouriRouter.post('/ftouri/gift', async (req, res, next) => {
  try {
    const parsed = GiftSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const { balance, category } = await getBalance(actor.uid, actor.role);
    if (balance < parsed.data.quantity) {
      res.status(409).json({ error: 'INSUFFICIENT_BALANCE', message: 'Not enough tickets.' });
      return;
    }

    let destSnap: FirebaseFirestore.QueryDocumentSnapshot | null = null;
    const byCode = await adminDb.collection('users').where('studentCode', '==', parsed.data.to).limit(1).get();
    if (!byCode.empty) {
      destSnap = byCode.docs[0];
    } else {
      const byEmail = await adminDb.collection('users').where('email', '==', parsed.data.to).limit(1).get();
      if (!byEmail.empty) destSnap = byEmail.docs[0];
    }
    if (!destSnap) {
      res.status(404).json({ error: 'RECIPIENT_NOT_FOUND', message: 'Student not found.' });
      return;
    }
    const dest = destSnap.data()!;
    if (dest.role !== 'student' || !dest.isActive) {
      res.status(403).json({ error: 'NOT_A_STUDENT', message: 'Recipient must be an active student.' });
      return;
    }
    if (destSnap.id === actor.uid) {
      res.status(400).json({ error: 'CANNOT_GIFT_SELF', message: 'You cannot gift tickets to yourself.' });
      return;
    }
    const destBalance = await getBalance(destSnap.id, dest.role);

    await adminDb.runTransaction(async (tx) => {
      const fromRef = adminDb.collection('ftouri_balances').doc(actor.uid);
      const toRef = adminDb.collection('ftouri_balances').doc(destSnap!.id);
      tx.set(fromRef, { uid: actor.uid, balance: balance - parsed.data.quantity, category, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
      tx.set(toRef, { uid: destSnap!.id, balance: destBalance.balance + parsed.data.quantity, category: destBalance.category, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
      const txRef = adminDb.collection('ftouri_transactions').doc();
      tx.set(txRef, {
        type: 'gift',
        quantity: parsed.data.quantity,
        amountDt: null,
        fromUid: actor.uid,
        fromName: actor.fullNameFr,
        toUid: destSnap!.id,
        toName: dest.fullNameFr as string,
        code: null,
        status: 'validated',
        createdAt: FieldValue.serverTimestamp(),
      });
    });

    await writeAuditLog({
      action: 'FTOURI_GIFT',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'ftouri_balances',
      targetId: destSnap.id,
      summary: `Gifted ${parsed.data.quantity} Ftouri tickets to ${dest.fullNameFr}.`,
      metadata: { quantity: parsed.data.quantity },
    });

    await notifyUsers([destSnap.id], {
      title: 'تذاكر Ftouri جديدة',
      body: `وصلوك ${parsed.data.quantity} تذاكر Ftouri من ${actor.fullNameFr}.`,
      type: 'ftouri_gift',
      data: { quantity: parsed.data.quantity },
    });

    res.status(201).json({ balance: balance - parsed.data.quantity, toName: dest.fullNameFr, quantity: parsed.data.quantity });
  } catch (err) {
    next(err);
  }
});

// GET /api/ftouri/transactions — own history; admin sees all
ftouriRouter.get('/ftouri/transactions', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const col = adminDb.collection('ftouri_transactions');
    let docs: FirebaseFirestore.QueryDocumentSnapshot[] = [];
    if (actor.role === 'admin') {
      const q = req.query.uid as string | undefined;
      let query: FirebaseFirestore.Query = col.orderBy('createdAt', 'desc').limit(50);
      if (q) query = col.where('fromUid', '==', q).orderBy('createdAt', 'desc').limit(50);
      const snap = await query.get();
      docs = snap.docs;
    } else {
      const [fromSnap, toSnap] = await Promise.all([
        col.where('fromUid', '==', actor.uid).orderBy('createdAt', 'desc').limit(50).get(),
        col.where('toUid', '==', actor.uid).orderBy('createdAt', 'desc').limit(50).get(),
      ]);
      const merged = new Map<string, FirebaseFirestore.QueryDocumentSnapshot>();
      for (const d of [...fromSnap.docs, ...toSnap.docs]) merged.set(d.id, d);
      docs = [...merged.values()].sort((a, b) => {
        const at = a.data().createdAt?.toMillis?.() ?? 0;
        const bt = b.data().createdAt?.toMillis?.() ?? 0;
        return bt - at;
      });
    }
    res.json({
      transactions: docs.map((d) => toTxJson({ ...d.data(), _id: d.id })),
    });
  } catch (err) {
    next(err);
  }
});

// GET /api/ftouri/pending — admin only: tickets waiting for validation
ftouriRouter.get('/ftouri/pending', requireRole('admin'), async (req, res, next) => {
  try {
    const snap = await adminDb
      .collection('ftouri_tickets')
      .where('status', '==', 'pending')
      .orderBy('createdAt', 'desc')
      .limit(50)
      .get();
    res.json({
      tickets: snap.docs.map((d) => {
        const data = d.data();
        const createdAt = data.createdAt?.toDate?.() ?? null;
        return {
          code: d.id,
          ownerUid: data.ownerUid,
          ownerFullNameFr: data.ownerFullNameFr,
          status: data.status,
          createdAt: createdAt ? createdAt.toISOString() : null,
        };
      }),
    });
  } catch (err) {
    next(err);
  }
});
