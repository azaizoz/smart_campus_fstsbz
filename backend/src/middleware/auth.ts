import { NextFunction, Request, Response } from 'express';
import { adminAuth, adminDb } from '../config/firebase.js';

export type UserRole = 'student' | 'professor' | 'admin' | 'club_admin';

export interface AuthenticatedActor {
  uid: string;
  email: string;
  role: UserRole;
  isActive: boolean;
  departmentId: string;
  groupId: string | null;
  fullNameFr: string;
  fullNameAr: string;
  studentCode: string | null;
  clubId: string | null;
  preferredLocale: 'fr' | 'ar';
}

declare global {
  namespace Express {
    interface Request {
      actor?: AuthenticatedActor;
    }
  }
}

export async function requireAuth(req: Request, res: Response, next: NextFunction): Promise<void> {
  const header = req.headers.authorization;
  if (!header || !header.startsWith('Bearer ')) {
    res.status(401).json({ error: 'UNAUTHENTICATED', message: 'Missing bearer token.' });
    return;
  }

  const token = header.slice('Bearer '.length).trim();
  try {
    const decoded = await adminAuth.verifyIdToken(token);
    const userSnap = await adminDb.collection('users').doc(decoded.uid).get();

    if (!userSnap.exists) {
      res.status(403).json({ error: 'PROFILE_NOT_FOUND', message: 'Official account profile missing.' });
      return;
    }

    const data = userSnap.data()!;
    const role = (decoded.role ?? data.role) as UserRole | undefined;
    const isActive = decoded.isActive === true && data.isActive === true;

    if (!role || !['student', 'professor', 'admin', 'club_admin'].includes(role) || !isActive) {
      res.status(403).json({ error: 'ACCOUNT_DISABLED', message: 'Account is disabled or unauthorized.' });
      return;
    }

    req.actor = {
      uid: decoded.uid,
      email: String(data.email ?? decoded.email ?? ''),
      role,
      isActive,
      departmentId: String(data.departmentId ?? ''),
      groupId: data.groupId ? String(data.groupId) : null,
      fullNameFr: String(data.fullNameFr ?? ''),
      fullNameAr: String(data.fullNameAr ?? ''),
      studentCode: data.studentCode ? String(data.studentCode) : null,
      clubId: data.clubId ? String(data.clubId) : (decoded.clubId ? String(decoded.clubId) : null),
      preferredLocale: data.preferredLocale === 'ar' ? 'ar' : 'fr',
    };

    next();
  } catch {
    res.status(401).json({ error: 'INVALID_TOKEN', message: 'Invalid or expired Firebase ID token.' });
  }
}

export function requireRole(...allowedRoles: UserRole[]) {
  return (req: Request, res: Response, next: NextFunction): void => {
    if (!req.actor) {
      res.status(401).json({ error: 'UNAUTHENTICATED', message: 'Authentication required.' });
      return;
    }
    if (!allowedRoles.includes(req.actor.role)) {
      res.status(403).json({ error: 'FORBIDDEN', message: 'Insufficient role permissions.' });
      return;
    }
    next();
  };
}
