/**
 * Public auth — student self-registration (Inscription, Hackathon PDF p5/p7/p9).
 * v1, direct registration: NO admin approval, NO Gemini, NO Face ID,
 * NO signup.ts / signup_requests. This is NOT the admin-created flow
 * (POST /admin/users) and NOT the digital-identity admin flow.
 *
 * - POST /api/auth/register (public): student creates their own account and
 *   chooses their group. Any valid email is accepted in v1.
 * - GET  /api/auth/reference (public): departments + groups for the
 *   registration picker — /academics/reference requires auth, so a
 *   logged-out student could not fetch it otherwise.
 *
 * Login stays client-side Firebase Auth (signInWithEmailAndPassword, then
 * GET /api/me) — there is intentionally NO backend POST /auth/login.
 */
import { Router } from 'express';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { adminAuth, adminDb } from '../config/firebase.js';
import { writeAuditLog, type AuditInput } from '../services/audit.js';
import { isBotRegister, isDisposableEmail, isStrongPassword } from '../services/registerGuard.js';

export const authRouter = Router();

// NOTE: deliberately NO router.use(requireAuth) here — this router is public.

/** Audit that can never fail the request it logs. */
async function safeAudit(input: AuditInput): Promise<void> {
  try {
    await writeAuditLog(input);
  } catch (err) {
    console.error('[auth] audit failed (request still succeeded):', err);
  }
}

// --- GET /api/auth/reference — public ------------------------------------
authRouter.get('/reference', async (_req, res, next) => {
  try {
    const [deptSnap, grpSnap] = await Promise.all([
      adminDb.collection('departments').get(),
      adminDb.collection('groups').get(),
    ]);
    const departments = deptSnap.docs
      .filter((d) => d.data()?.isActive !== false)
      .map((d) => {
        const data = d.data();
        return {
          id: d.id,
          code: String(data.code ?? d.id),
          nameFr: String(data.nameFr ?? ''),
          nameAr: String(data.nameAr ?? ''),
        };
      });
    const groups = grpSnap.docs
      .filter((d) => d.data()?.isActive !== false)
      .map((d) => {
        const data = d.data();
        return {
          id: d.id,
          departmentId: String(data.departmentId ?? ''),
          code: String(data.code ?? d.id),
          level: String(data.level ?? ''),
          nameFr: String(data.nameFr ?? ''),
          nameAr: String(data.nameAr ?? ''),
        };
      });
    res.json({ departments, groups });
  } catch (err) {
    next(err);
  }
});

// --- POST /api/auth/register — public -------------------------------------
const RegisterSchema = z.object({
  firstName: z.string().trim().min(2).max(60),
  lastName: z.string().trim().min(2).max(60),
  fullNameAr: z.string().trim().min(2).max(120).optional(),
  // Any valid email in v1 — do NOT enforce @fstsbz.rnu.tn here.
  email: z.string().trim().toLowerCase().email(),
  // min 8: matches the existing adminUsers CreateUserSchema precedent.
  password: z.string().min(8).max(128),
  groupId: z.string().trim().min(1),
  departmentId: z.string().trim().min(1),
  studentCode: z.string().trim().min(2).max(40),
  preferredLocale: z.enum(['fr', 'ar']).default('fr'),
  website: z.string().max(200).optional(), // honeypot, humans never fill it
  formElapsedMs: z.number().int().min(0).max(86400000).optional(),
});

authRouter.post('/register', async (req, res, next) => {
  let createdUid: string | null = null;
  try {
    const parsed = RegisterSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const data = parsed.data;
    if (isBotRegister(data.website, data.formElapsedMs)) {
      console.warn(JSON.stringify({event:'register_bot_rejected',at:new Date().toISOString()}));
      res.status(400).json({ error: 'VALIDATION_ERROR', message: 'Informations invalides.' });
      return;
    }
    if (isDisposableEmail(data.email)) {
      res.status(400).json({ error: 'DISPOSABLE_EMAIL', message: 'Utilise une adresse e-mail permanente.' });
      return;
    }
    if (!isStrongPassword(data.password)) {
      res.status(400).json({ error: 'WEAK_PASSWORD', message: 'Mot de passe: 8 caractères minimum, avec lettres et chiffres.' });
      return;
    }

    // Group must exist, be active, and belong to the given department.
    const groupSnap = await adminDb.collection('groups').doc(data.groupId).get();
    if (!groupSnap.exists || groupSnap.data()?.isActive === false) {
      res.status(400).json({ error: 'INVALID_GROUP', message: 'Group does not exist.' });
      return;
    }
    if (groupSnap.data()?.departmentId !== data.departmentId) {
      res.status(400).json({
        error: 'GROUP_DEPARTMENT_MISMATCH',
        message: 'Group does not belong to the given department.',
      });
      return;
    }
    const deptSnap = await adminDb.collection('departments').doc(data.departmentId).get();
    if (!deptSnap.exists || deptSnap.data()?.isActive === false) {
      res.status(400).json({ error: 'INVALID_DEPARTMENT', message: 'Department does not exist.' });
      return;
    }

    // Duplicate email (409).
    try {
      await adminAuth.getUserByEmail(data.email);
      res.status(409).json({ error: 'EMAIL_EXISTS', message: 'An account already uses this email.' });
      return;
    } catch (err) {
      if ((err as { code?: string }).code !== 'auth/user-not-found') throw err;
    }
    // Duplicate studentCode (409). Single-field == query, no composite index.
    const codeSnap = await adminDb
      .collection('users')
      .where('studentCode', '==', data.studentCode)
      .limit(1)
      .get();
    if (!codeSnap.empty) {
      res.status(409).json({ error: 'STUDENT_CODE_EXISTS', message: 'studentCode already in use.' });
      return;
    }

    const fullNameFr = `${data.firstName} ${data.lastName}`;
    let userRecord;
    try {
      userRecord = await adminAuth.createUser({
        email: data.email,
        password: data.password,
        displayName: fullNameFr,
        disabled: false,
      });
    } catch (err) {
      const code = (err as { code?: string }).code;
      if (code === 'auth/email-already-exists') {
        res.status(409).json({ error: 'EMAIL_EXISTS', message: 'An account already uses this email.' });
        return;
      }
      if (code === 'auth/weak-password' || code === 'auth/invalid-password') {
        res.status(400).json({ error: 'WEAK_PASSWORD', message: 'Password is too weak.' });
        return;
      }
      if (code === 'auth/invalid-email') {
        res.status(400).json({ error: 'VALIDATION_ERROR', message: 'Invalid email address.' });
        return;
      }
      throw err;
    }
    createdUid = userRecord.uid;

    try {
      await adminAuth.setCustomUserClaims(userRecord.uid, { role: 'student', isActive: true });
    } catch (err) {
      throw err;
    }

    // User-doc shape mirrors adminUsers.ts exactly (same field names/types).
    const profile = {
      uid: userRecord.uid,
      email: data.email,
      fullNameFr,
      fullNameAr: data.fullNameAr ?? fullNameFr,
      role: 'student' as const,
      isActive: true,
      departmentId: data.departmentId,
      groupId: data.groupId,
      studentCode: data.studentCode,
      mustChangePassword: false,
      photoBase64: null,
      preferredLocale: data.preferredLocale,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };
    await adminDb.collection('users').doc(userRecord.uid).set(profile);

    await safeAudit({
      action: 'STUDENT_REGISTERED',
      actorId: userRecord.uid,
      actorRole: 'student',
      targetCollection: 'users',
      targetId: userRecord.uid,
      summary: `Student self-registered ${data.email} (${data.studentCode}).`,
      metadata: { groupId: data.groupId, departmentId: data.departmentId },
    });

    // NEVER return the password.
    res.status(201).json({
      uid: userRecord.uid,
      email: data.email,
      fullNameFr,
      groupId: data.groupId,
      departmentId: data.departmentId,
      studentCode: data.studentCode,
    });
  } catch (err) {
    // Roll back the Auth user if the Firestore write / claims failed.
    if (createdUid) {
      try {
        await adminAuth.deleteUser(createdUid);
      } catch {
        /* best-effort rollback */
      }
    }
    next(err);
  }
});
