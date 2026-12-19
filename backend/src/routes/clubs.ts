import { Router, json as expressJson } from 'express';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { adminAuth, adminDb } from '../config/firebase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { writeAuditLog } from '../services/audit.js';
import { notifyUsers } from './notifications.js';

export const clubsRouter = Router();

clubsRouter.use(requireAuth);

export const CLUB_CATEGORIES = ['tech', 'culture', 'sport', 'social', 'art', 'autre'] as const;
export const CLUB_MEMBER_ROLES = [
  'president', 'vice_president', 'secretaire', 'tresorier', 'membre',
] as const;
export type ClubMemberRole = (typeof CLUB_MEMBER_ROLES)[number];

// External links must be https (empty string clears the field).
const HttpsUrl = z
  .string()
  .trim()
  .max(500)
  .refine((v) => v === '' || v.startsWith('https://'), 'URL must start with https://');
// logoUrl/coverUrl may also hold an uploaded data URL (see image endpoint).
const ImageUrl = z
  .string()
  .trim()
  .max(900_000)
  .refine(
    (v) =>
      v === '' ||
      v.startsWith('https://') ||
      /^data:image\/(jpeg|png|webp);base64,/.test(v),
    'Image must be an https URL or an uploaded image',
  );

const ActivitySchema = z.object({
  title: z.string().trim().min(1).max(160),
  date: z.string().trim().max(40).optional(),
});

const ClubFields = {
  nameFr: z.string().trim().min(1).max(120),
  nameAr: z.string().trim().min(1).max(120),
  descriptionFr: z.string().trim().max(1000).optional(),
  descriptionAr: z.string().trim().max(1000).optional(),
  // Accept the dashboard's free-text/empty category too: unknown -> 'autre'.
  category: z
    .string()
    .trim()
    .transform((v) => {
      const lower = v.toLowerCase();
      return (CLUB_CATEGORIES as readonly string[]).includes(lower) ? lower : 'autre';
    })
    .optional(),
  shortDescription: z.string().trim().max(300).optional(),
  longDescription: z.string().trim().max(3000).optional(),
  logoUrl: ImageUrl.optional(),
  coverUrl: ImageUrl.optional(),
  websiteUrl: HttpsUrl.optional(),
  facebookUrl: HttpsUrl.optional(),
  instagramUrl: HttpsUrl.optional(),
  contactEmail: z.string().trim().max(160).optional(),
  joinUrl: HttpsUrl.optional(),
  isActive: z.boolean().optional(),
  activities: z.array(ActivitySchema).max(3).optional(),
};

const CreateClubSchema = z.object(ClubFields);
const UpdateClubSchema = z.object(ClubFields).partial();

const UpdateMemberRoleSchema = z.object({
  memberRole: z.enum(CLUB_MEMBER_ROLES),
});

const ClubAdminAccountSchema = z.object({
  email: z.string().trim().email().max(160),
  password: z.string().min(8).max(128),
  fullNameFr: z.string().trim().min(1).max(120).optional(),
  fullNameAr: z.string().trim().min(1).max(120).optional(),
});

// Uploaded cover/profile images are stored as data URLs on the club doc
// (no Firebase Storage bucket is configured for this project). Firestore
// documents cap at 1 MiB, so decoded images are capped well below that;
// the mobile app downscales/compresses before uploading.
const MAX_IMAGE_BYTES = 600_000;
const ImageUploadSchema = z.object({
  kind: z.enum(['logo', 'cover']),
  contentType: z.enum(['image/jpeg', 'image/png', 'image/webp']),
  dataBase64: z.string().min(1).max(1_200_000),
});

function toClubJson(
  id: string,
  d: FirebaseFirestore.DocumentData,
  memberCount: number,
  isMember: boolean,
) {
  const createdAt = d.createdAt?.toDate?.() ?? null;
  const updatedAt = d.updatedAt?.toDate?.() ?? null;
  return {
    id,
    nameFr: (d.nameFr as string) ?? '',
    nameAr: (d.nameAr as string) ?? '',
    descriptionFr: (d.descriptionFr as string) ?? '',
    descriptionAr: (d.descriptionAr as string) ?? '',
    category: (d.category as string) ?? '',
    shortDescription: (d.shortDescription as string) ?? '',
    longDescription: (d.longDescription as string) ?? '',
    logoUrl: (d.logoUrl as string) ?? '',
    coverUrl: (d.coverUrl as string) ?? '',
    websiteUrl: (d.websiteUrl as string) ?? '',
    facebookUrl: (d.facebookUrl as string) ?? '',
    instagramUrl: (d.instagramUrl as string) ?? '',
    contactEmail: (d.contactEmail as string) ?? '',
    joinUrl: (d.joinUrl as string) ?? '',
    activities: Array.isArray(d.activities) ? d.activities : [],
    memberCount,
    isMember,
    isActive: d.isActive !== false,
    createdByUid: (d.createdByUid as string) ?? null,
    createdAt: createdAt ? createdAt.toISOString() : null,
    updatedAt: updatedAt ? updatedAt.toISOString() : null,
  };
}

function normalizeMemberRole(value: unknown): ClubMemberRole {
  return (CLUB_MEMBER_ROLES as readonly string[]).includes(value as string)
    ? (value as ClubMemberRole)
    : 'membre';
}

function toMemberJson(
  id: string,
  d: FirebaseFirestore.DocumentData,
  user: FirebaseFirestore.DocumentData | null,
  groupCode: string | null = null,
) {
  const joinedAt = d.joinedAt?.toDate?.() ?? null;
  return {
    id,
    userId: d.userId as string,
    fullNameFr: (user?.fullNameFr as string) ?? '',
    fullNameAr: (user?.fullNameAr as string) ?? '',
    role: (user?.role as string) ?? '',
    memberRole: normalizeMemberRole(d.memberRole),
    studentCode: (user?.studentCode as string) ?? null,
    groupId: (user?.groupId as string) ?? null,
    groupCode,
    joinedAt: joinedAt ? joinedAt.toISOString() : null,
  };
}

async function groupCodeForUser(
  user: FirebaseFirestore.DocumentData | null,
  cache = new Map<string, string | null>(),
): Promise<string | null> {
  const groupId = typeof user?.groupId === 'string' ? user.groupId : null;
  if (!groupId) return null;
  if (!cache.has(groupId)) {
    const groupSnap = await adminDb.collection('groups').doc(groupId).get();
    cache.set(
      groupId,
      groupSnap.exists ? ((groupSnap.data()?.code as string) ?? null) : null,
    );
  }
  return cache.get(groupId) ?? null;
}

async function countMembers(clubId: string): Promise<number> {
  const snap = await adminDb.collection('club_memberships').where('clubId', '==', clubId).get();
  return snap.size;
}

/** Admin edits any club; club_admin edits only the club bound to the account. */
function canManageClub(actor: { role: string; clubId: string | null }, clubId: string): boolean {
  return actor.role === 'admin' || (actor.role === 'club_admin' && actor.clubId === clubId);
}


// ---------------------------------------------------------------------------
// Club publications (« Actualités »): a club_admin publishes news for their
// club (événement / recrutement / annonce, optional photo); every student
// and professor is notified. Design approved 2026-12-18 (preview Space
// club-publications-preview).
// ---------------------------------------------------------------------------

export const CLUB_PUBLICATION_TYPES = ['evenement', 'recrutement', 'annonce'] as const;

const PublicationFields = {
  type: z.enum(CLUB_PUBLICATION_TYPES),
  title: z.string().trim().min(1).max(160),
  body: z.string().trim().min(1).max(3000),
  // Uploaded photo as data URL (same storage as club cover/profile),
  // an https URL, or '' for no photo.
  imageUrl: ImageUrl.optional(),
  eventDate: z.string().trim().max(40).nullable().optional(),
  lieu: z.string().trim().max(160).nullable().optional(),
};
const CreatePublicationSchema = z.object(PublicationFields);
const UpdatePublicationSchema = z.object(PublicationFields).partial();

/**
 * Validate an uploaded publication photo: trust the magic bytes, not the
 * declared type (mobile pickers re-encode to JPEG keeping the old name).
 * Returns the normalized imageUrl, '' when empty/https, or an error code.
 */
function normalizePublicationImage(
  imageUrl: string | undefined,
): { ok: true; value: string } | { ok: false; status: number; error: string; message: string } {
  const value = (imageUrl ?? '').trim();
  if (value === '' || value.startsWith('https://')) return { ok: true, value };
  const match = /^data:image\/(jpeg|png|webp);base64,(.+)$/.exec(value);
  if (!match) {
    return { ok: false, status: 400, error: 'INVALID_IMAGE', message: 'File is not a valid JPEG, PNG or WebP image.' };
  }
  const bytes = Buffer.from(match[2], 'base64');
  if (bytes.length === 0 || bytes.length > MAX_IMAGE_BYTES) {
    return {
      ok: false, status: 413, error: 'IMAGE_TOO_LARGE',
      message: `Image must be at most ${MAX_IMAGE_BYTES} bytes after compression.`,
    };
  }
  const isJpeg = bytes[0] === 0xff && bytes[1] === 0xd8;
  const isPng = bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47;
  const isWebp = bytes.subarray(0, 4).toString('ascii') === 'RIFF' &&
    bytes.subarray(8, 12).toString('ascii') === 'WEBP';
  const detectedType = isJpeg ? 'image/jpeg' : isPng ? 'image/png' : isWebp ? 'image/webp' : null;
  if (!detectedType) {
    return { ok: false, status: 400, error: 'INVALID_IMAGE', message: 'File is not a valid JPEG, PNG or WebP image.' };
  }
  return { ok: true, value: `data:${detectedType};base64,${match[2]}` };
}

function toPublicationJson(
  id: string,
  d: FirebaseFirestore.DocumentData,
  club: FirebaseFirestore.DocumentData | null,
) {
  const createdAt = d.createdAt?.toDate?.() ?? null;
  const updatedAt = d.updatedAt?.toDate?.() ?? null;
  return {
    id,
    clubId: d.clubId as string,
    clubNameFr: (club?.nameFr as string) ?? '',
    clubNameAr: (club?.nameAr as string) ?? '',
    clubLogoUrl: (club?.logoUrl as string) ?? '',
    type: (d.type as string) ?? 'annonce',
    title: (d.title as string) ?? '',
    body: (d.body as string) ?? '',
    imageUrl: (d.imageUrl as string) ?? '',
    eventDate: (d.eventDate as string) ?? null,
    lieu: (d.lieu as string) ?? null,
    createdByUid: (d.createdByUid as string) ?? null,
    createdAt: createdAt ? createdAt.toISOString() : null,
    updatedAt: updatedAt ? updatedAt.toISOString() : null,
  };
}

async function listPublications(
  actor: { role: string; clubId: string | null },
  clubId: string | null,
) {
  const [pubSnap, clubSnap] = await Promise.all([
    adminDb.collection('club_publications').get(),
    adminDb.collection('clubs').get(),
  ]);
  const clubsById = new Map(clubSnap.docs.map((d) => [d.id, d.data()]));
  const publications = pubSnap.docs
    .filter((d) => clubId === null || d.data().clubId === clubId)
    .filter((d) => {
      const club = clubsById.get(d.data().clubId as string);
      if (!club) return false;
      // Publications of an inactive club are hidden, except for the app
      // admin and that club's own club_admin.
      return (
        club.isActive !== false ||
        actor.role === 'admin' ||
        (actor.role === 'club_admin' && actor.clubId === d.data().clubId)
      );
    })
    .map((d) => toPublicationJson(d.id, d.data(), clubsById.get(d.data().clubId as string) ?? null));
  publications.sort((a, b) => ((a.createdAt ?? '') < (b.createdAt ?? '') ? 1 : -1));
  return publications.slice(0, 50);
}

// GET /api/clubs/publications — Actualités feed for everyone signed in
// (students, professors, club_admins, app admin), newest first.
// Declared before the /clubs/:id routes so "publications" is never an id.
clubsRouter.get('/clubs/publications', async (req, res, next) => {
  try {
    const publications = await listPublications(req.actor!, null);
    res.json({ publications });
  } catch (err) {
    next(err);
  }
});

// GET /api/clubs/:id/publications — publications of one club.
clubsRouter.get('/clubs/:id/publications', async (req, res, next) => {
  try {
    const clubId = String(req.params.id);
    const clubSnap = await adminDb.collection('clubs').doc(clubId).get();
    if (!clubSnap.exists) {
      res.status(404).json({ error: 'CLUB_NOT_FOUND' });
      return;
    }
    const publications = await listPublications(req.actor!, clubId);
    res.json({ publications });
  } catch (err) {
    next(err);
  }
});

// POST /api/clubs/:id/publications — club_admin (own club) or app admin.
// Notifies ALL active students and professors (inbox + FCM push).
clubsRouter.post(
  '/clubs/:id/publications',
  expressJson({ limit: '2mb' }),
  async (req, res, next) => {
    try {
      const actor = req.actor!;
      const clubId = String(req.params.id);
      if (!canManageClub(actor, clubId)) {
        res.status(403).json({
          error: 'FORBIDDEN',
          message: 'You can only publish for your own club.',
        });
        return;
      }
      const parsed = CreatePublicationSchema.safeParse(req.body);
      if (!parsed.success) {
        res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
        return;
      }
      const image = normalizePublicationImage(parsed.data.imageUrl);
      if (!image.ok) {
        res.status(image.status).json({ error: image.error, message: image.message });
        return;
      }
      const clubRef = adminDb.collection('clubs').doc(clubId);
      const clubSnap = await clubRef.get();
      if (!clubSnap.exists) {
        res.status(404).json({ error: 'CLUB_NOT_FOUND' });
        return;
      }
      const club = clubSnap.data()!;
      const ref = adminDb.collection('club_publications').doc();
      const now = FieldValue.serverTimestamp();
      await ref.set({
        clubId,
        type: parsed.data.type,
        title: parsed.data.title,
        body: parsed.data.body,
        imageUrl: image.value,
        eventDate: parsed.data.eventDate?.trim() ? parsed.data.eventDate.trim() : null,
        lieu: parsed.data.lieu?.trim() ? parsed.data.lieu.trim() : null,
        createdByUid: actor.uid,
        createdAt: now,
        updatedAt: now,
      });
      await writeAuditLog({
        action: 'CLUB_PUBLICATION_CREATED', actorId: actor.uid, actorRole: actor.role,
        targetCollection: 'club_publications', targetId: ref.id,
        summary: `Published "${parsed.data.title}" for club ${clubId}.`,
      });

      // Notify every active student and professor. Single-field queries
      // + in-memory isActive filter (no composite index needed).
      const [studentsSnap, professorsSnap] = await Promise.all([
        adminDb.collection('users').where('role', '==', 'student').get(),
        adminDb.collection('users').where('role', '==', 'professor').get(),
      ]);
      const recipientUids = [...studentsSnap.docs, ...professorsSnap.docs]
        .filter((d) => d.data().isActive !== false)
        .map((d) => d.id);
      await notifyUsers(recipientUids, {
        title: (club.nameFr as string) ?? 'Club',
        body: `Nouvelle publication : ${parsed.data.title}`,
        type: 'club_publication',
        data: { clubId, publicationId: ref.id },
      });

      const created = await ref.get();
      res.status(201).json({
        publication: toPublicationJson(ref.id, created.data()!, club),
        notifiedCount: recipientUids.length,
      });
    } catch (err) {
      next(err);
    }
  },
);

// PATCH /api/clubs/:id/publications/:pubId — own club_admin or app admin.
clubsRouter.patch(
  '/clubs/:id/publications/:pubId',
  expressJson({ limit: '2mb' }),
  async (req, res, next) => {
    try {
      const actor = req.actor!;
      const clubId = String(req.params.id);
      const pubId = String(req.params.pubId);
      if (!canManageClub(actor, clubId)) {
        res.status(403).json({
          error: 'FORBIDDEN',
          message: 'You can only edit publications of your own club.',
        });
        return;
      }
      const parsed = UpdatePublicationSchema.safeParse(req.body);
      if (!parsed.success) {
        res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
        return;
      }
      const updates: Record<string, unknown> = { ...parsed.data };
      if (parsed.data.imageUrl !== undefined) {
        const image = normalizePublicationImage(parsed.data.imageUrl);
        if (!image.ok) {
          res.status(image.status).json({ error: image.error, message: image.message });
          return;
        }
        updates.imageUrl = image.value;
      }
      if (parsed.data.eventDate !== undefined) {
        updates.eventDate = parsed.data.eventDate?.trim() ? parsed.data.eventDate.trim() : null;
      }
      if (parsed.data.lieu !== undefined) {
        updates.lieu = parsed.data.lieu?.trim() ? parsed.data.lieu.trim() : null;
      }
      const ref = adminDb.collection('club_publications').doc(pubId);
      const snap = await ref.get();
      if (!snap.exists || snap.data()?.clubId !== clubId) {
        res.status(404).json({ error: 'PUBLICATION_NOT_FOUND' });
        return;
      }
      await ref.update({ ...updates, updatedAt: FieldValue.serverTimestamp() });
      await writeAuditLog({
        action: 'CLUB_PUBLICATION_UPDATED', actorId: actor.uid, actorRole: actor.role,
        targetCollection: 'club_publications', targetId: ref.id,
        summary: `Updated publication ${ref.id} of club ${clubId} (${Object.keys(parsed.data).join(', ')}).`,
      });
      const [updated, clubSnap] = await Promise.all([
        ref.get(),
        adminDb.collection('clubs').doc(clubId).get(),
      ]);
      res.json({
        publication: toPublicationJson(
          ref.id, updated.data()!, clubSnap.exists ? clubSnap.data()! : null),
      });
    } catch (err) {
      next(err);
    }
  },
);

// DELETE /api/clubs/:id/publications/:pubId — own club_admin or app admin
// (the app admin can delete any club's publication).
clubsRouter.delete('/clubs/:id/publications/:pubId', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const clubId = String(req.params.id);
    const pubId = String(req.params.pubId);
    if (!canManageClub(actor, clubId)) {
      res.status(403).json({
        error: 'FORBIDDEN',
        message: 'You can only delete publications of your own club.',
      });
      return;
    }
    const ref = adminDb.collection('club_publications').doc(pubId);
    const snap = await ref.get();
    if (!snap.exists || snap.data()?.clubId !== clubId) {
      res.status(404).json({ error: 'PUBLICATION_NOT_FOUND' });
      return;
    }
    await ref.delete();
    await writeAuditLog({
      action: 'CLUB_PUBLICATION_DELETED', actorId: actor.uid, actorRole: actor.role,
      targetCollection: 'club_publications', targetId: ref.id,
      summary: `Deleted publication ${ref.id} of club ${clubId}.`,
    });
    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
});

// GET /api/clubs — admin: all; club_admin: active + own club; others: active only.
// Supports ?category=tech and ?q=text. Each club carries memberCount + isMember.
clubsRouter.get('/clubs', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const snap = await adminDb.collection('clubs').get();
    const mySnap = await adminDb
      .collection('club_memberships')
      .where('userId', '==', actor.uid)
      .get();
    const myClubIds = new Set(mySnap.docs.map((d) => d.data().clubId as string));
    const category = typeof req.query.category === 'string' ? req.query.category : '';
    const q = typeof req.query.q === 'string' ? req.query.q.trim().toLowerCase() : '';

    const clubs: ReturnType<typeof toClubJson>[] = [];
    for (const doc of snap.docs) {
      const data = doc.data();
      const isActive = data.isActive !== false;
      const visible =
        actor.role === 'admin' ||
        isActive ||
        (actor.role === 'club_admin' && actor.clubId === doc.id);
      if (!visible) continue;
      if (category && data.category !== category) continue;
      if (q) {
        const haystack = [
          data.nameFr, data.nameAr, data.shortDescription,
          data.descriptionFr, data.descriptionAr, data.category,
        ].filter(Boolean).join(' ').toLowerCase();
        if (!haystack.includes(q)) continue;
      }
      const memberCount = await countMembers(doc.id);
      clubs.push(toClubJson(doc.id, data, memberCount, myClubIds.has(doc.id)));
    }
    clubs.sort((a, b) =>
      Number(b.isMember) - Number(a.isMember) || a.nameFr.localeCompare(b.nameFr));
    res.json({ clubs });
  } catch (err) {
    next(err);
  }
});

// POST /api/clubs — app admin only (club_admin cannot create clubs)
clubsRouter.post('/clubs', requireRole('admin'), async (req, res, next) => {
  try {
    const parsed = CreateClubSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const ref = adminDb.collection('clubs').doc();
    const now = FieldValue.serverTimestamp();
    await ref.set({
      descriptionFr: '', descriptionAr: '', category: 'autre',
      shortDescription: '', longDescription: '', logoUrl: '', coverUrl: '',
      websiteUrl: '', facebookUrl: '', instagramUrl: '', contactEmail: '',
      joinUrl: '', activities: [],
      ...parsed.data,
      isActive: parsed.data.isActive ?? true,
      createdByUid: actor.uid,
      createdAt: now,
      updatedAt: now,
    });
    await writeAuditLog({
      action: 'CLUB_CREATED', actorId: actor.uid, actorRole: actor.role,
      targetCollection: 'clubs', targetId: ref.id,
      summary: `Created club "${parsed.data.nameFr}".`,
    });
    const snap = await ref.get();
    res.status(201).json({ club: toClubJson(ref.id, snap.data()!, 0, false) });
  } catch (err) {
    next(err);
  }
});

// PATCH /api/clubs/:id — app admin (any club) or club_admin (own club only)
clubsRouter.patch('/clubs/:id', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const clubId = String(req.params.id);
    if (!canManageClub(actor, clubId)) {
      res.status(403).json({ error: 'FORBIDDEN', message: 'You can only edit your own club.' });
      return;
    }
    const parsed = UpdateClubSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const ref = adminDb.collection('clubs').doc(clubId);
    const snap = await ref.get();
    if (!snap.exists) {
      res.status(404).json({ error: 'CLUB_NOT_FOUND' });
      return;
    }
    await ref.update({ ...parsed.data, updatedAt: FieldValue.serverTimestamp() });
    await writeAuditLog({
      action: 'CLUB_UPDATED', actorId: actor.uid, actorRole: actor.role,
      targetCollection: 'clubs', targetId: ref.id,
      summary: `Updated club ${ref.id} (${Object.keys(parsed.data).join(', ')}).`,
    });
    const updated = await ref.get();
    const memberCount = await countMembers(ref.id);
    res.json({ club: toClubJson(ref.id, updated.data()!, memberCount, false) });
  } catch (err) {
    next(err);
  }
});

// POST /api/clubs/:id/image — upload cover/profile image (base64).
// App admin (any club) or club_admin (own club only).
clubsRouter.post(
  '/clubs/:id/image',
  expressJson({ limit: '2mb' }),
  async (req, res, next) => {
    try {
      const actor = req.actor!;
      const clubId = String(req.params.id);
      if (!canManageClub(actor, clubId)) {
        res.status(403).json({ error: 'FORBIDDEN', message: 'You can only edit your own club.' });
        return;
      }
      const parsed = ImageUploadSchema.safeParse(req.body);
      if (!parsed.success) {
        res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
        return;
      }
      const bytes = Buffer.from(parsed.data.dataBase64, 'base64');
      if (bytes.length === 0 || bytes.length > MAX_IMAGE_BYTES) {
        res.status(413).json({
          error: 'IMAGE_TOO_LARGE',
          message: `Image must be at most ${MAX_IMAGE_BYTES} bytes after compression.`,
        });
        return;
      }
      // Magic-byte check so the declared content type cannot lie.
      const isJpeg = bytes[0] === 0xff && bytes[1] === 0xd8;
      const isPng = bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47;
      const isWebp = bytes.subarray(0, 4).toString('ascii') === 'RIFF' &&
        bytes.subarray(8, 12).toString('ascii') === 'WEBP';
      // Trust the magic bytes, not the declared type: mobile pickers
      // re-encode to JPEG while keeping the original file name, so a
      // .png name can legitimately carry JPEG bytes.
      const detectedType = isJpeg
        ? 'image/jpeg'
        : isPng
          ? 'image/png'
          : isWebp
            ? 'image/webp'
            : null;
      if (!detectedType) {
        res.status(400).json({ error: 'INVALID_IMAGE', message: 'File is not a valid JPEG, PNG or WebP image.' });
        return;
      }
      const ref = adminDb.collection('clubs').doc(clubId);
      const snap = await ref.get();
      if (!snap.exists) {
        res.status(404).json({ error: 'CLUB_NOT_FOUND' });
        return;
      }
      const field = parsed.data.kind === 'cover' ? 'coverUrl' : 'logoUrl';
      const dataUrl = `data:${detectedType};base64,${parsed.data.dataBase64}`;
      await ref.update({ [field]: dataUrl, updatedAt: FieldValue.serverTimestamp() });
      await writeAuditLog({
        action: 'CLUB_IMAGE_UPDATED', actorId: actor.uid, actorRole: actor.role,
        targetCollection: 'clubs', targetId: ref.id,
        summary: `Updated ${parsed.data.kind} image of club ${ref.id} (${bytes.length} bytes).`,
      });
      const updated = await ref.get();
      const memberCount = await countMembers(ref.id);
      res.json({ club: toClubJson(ref.id, updated.data()!, memberCount, false) });
    } catch (err) {
      next(err);
    }
  },
);

// POST /api/clubs/:id/admin-account — app admin creates the club_admin login
// for a club (the club then manages its own page from the mobile app).
clubsRouter.post('/clubs/:id/admin-account', requireRole('admin'), async (req, res, next) => {
  try {
    const parsed = ClubAdminAccountSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const clubRef = adminDb.collection('clubs').doc(String(req.params.id));
    const clubSnap = await clubRef.get();
    if (!clubSnap.exists) {
      res.status(404).json({ error: 'CLUB_NOT_FOUND' });
      return;
    }
    let userRecord;
    try {
      userRecord = await adminAuth.createUser({
        email: parsed.data.email,
        password: parsed.data.password,
        displayName: parsed.data.fullNameFr ?? clubSnap.data()!.nameFr,
        disabled: false,
      });
    } catch (err: any) {
      if (err?.code === 'auth/email-already-exists') {
        res.status(409).json({ error: 'EMAIL_ALREADY_EXISTS' });
        return;
      }
      throw err;
    }
    await adminAuth.setCustomUserClaims(userRecord.uid, {
      role: 'club_admin', isActive: true, clubId: clubRef.id,
    });
    await adminDb.collection('users').doc(userRecord.uid).set({
      uid: userRecord.uid,
      email: parsed.data.email,
      fullNameFr: parsed.data.fullNameFr ?? clubSnap.data()!.nameFr,
      fullNameAr: parsed.data.fullNameAr ?? clubSnap.data()!.nameAr ?? '',
      role: 'club_admin',
      clubId: clubRef.id,
      isActive: true,
      departmentId: '',
      groupId: null,
      studentCode: null,
      preferredLocale: 'fr',
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    await writeAuditLog({
      action: 'CLUB_ADMIN_CREATED', actorId: actor.uid, actorRole: actor.role,
      targetCollection: 'users', targetId: userRecord.uid,
      summary: `Created club_admin account for club ${clubRef.id}.`,
    });
    res.status(201).json({ uid: userRecord.uid, email: parsed.data.email, clubId: clubRef.id });
  } catch (err) {
    next(err);
  }
});

// DELETE /api/clubs/:id — app admin only (soft delete, memberships kept)
clubsRouter.delete('/clubs/:id', requireRole('admin'), async (req, res, next) => {
  try {
    const actor = req.actor!;
    const ref = adminDb.collection('clubs').doc(String(req.params.id));
    const snap = await ref.get();
    if (!snap.exists) {
      res.status(404).json({ error: 'CLUB_NOT_FOUND' });
      return;
    }
    await ref.update({ isActive: false, updatedAt: FieldValue.serverTimestamp() });
    await writeAuditLog({
      action: 'CLUB_DELETED', actorId: actor.uid, actorRole: actor.role,
      targetCollection: 'clubs', targetId: ref.id,
      summary: `Deactivated club ${ref.id}.`,
    });
    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
});

// GET /api/clubs/:id/members — app admin, or club_admin of that club
clubsRouter.get('/clubs/:id/members', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const clubId = String(req.params.id);
    if (!canManageClub(actor, clubId)) {
      res.status(403).json({ error: 'FORBIDDEN', message: 'You can only view your own club members.' });
      return;
    }
    const ref = adminDb.collection('clubs').doc(clubId);
    const snap = await ref.get();
    if (!snap.exists) {
      res.status(404).json({ error: 'CLUB_NOT_FOUND' });
      return;
    }
    const memSnap = await adminDb
      .collection('club_memberships')
      .where('clubId', '==', ref.id)
      .get();
    const members: ReturnType<typeof toMemberJson>[] = [];
    const groupCache = new Map<string, string | null>();
    for (const m of memSnap.docs) {
      const data = m.data();
      const userSnap = await adminDb.collection('users').doc(data.userId as string).get();
      const user = userSnap.exists ? userSnap.data()! : null;
      members.push(
        toMemberJson(m.id, data, user, await groupCodeForUser(user, groupCache)),
      );
    }
    members.sort((a, b) => a.fullNameFr.localeCompare(b.fullNameFr));
    res.json({ members });
  } catch (err) {
    next(err);
  }
});

// PATCH /api/clubs/:id/members/:userId — assign a member role.
// App admin (any club) or club_admin (own club only).
clubsRouter.patch('/clubs/:id/members/:userId', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const clubId = String(req.params.id);
    const userId = String(req.params.userId);
    if (!canManageClub(actor, clubId)) {
      res.status(403).json({
        error: 'FORBIDDEN',
        message: 'You can only manage members of your own club.',
      });
      return;
    }
    const parsed = UpdateMemberRoleSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const clubRef = adminDb.collection('clubs').doc(clubId);
    const clubSnap = await clubRef.get();
    if (!clubSnap.exists) {
      res.status(404).json({ error: 'CLUB_NOT_FOUND' });
      return;
    }
    const memRef = adminDb
      .collection('club_memberships')
      .doc(`${clubId}_${userId}`);
    const memSnap = await memRef.get();
    if (!memSnap.exists || memSnap.data()?.clubId !== clubId || memSnap.data()?.userId !== userId) {
      res.status(404).json({ error: 'MEMBER_NOT_FOUND' });
      return;
    }
    const previousRole = normalizeMemberRole(memSnap.data()?.memberRole);
    await memRef.update({
      memberRole: parsed.data.memberRole,
      updatedAt: FieldValue.serverTimestamp(),
    });
    await writeAuditLog({
      action: 'CLUB_MEMBER_ROLE_UPDATED', actorId: actor.uid, actorRole: actor.role,
      targetCollection: 'club_memberships', targetId: memRef.id,
      summary: `Set member ${userId} role in club ${clubId} from ${previousRole} to ${parsed.data.memberRole}.`,
    });
    const [updated, userSnap] = await Promise.all([
      memRef.get(),
      adminDb.collection('users').doc(userId).get(),
    ]);
    const user = userSnap.exists ? userSnap.data()! : null;
    res.json({
      member: toMemberJson(
        updated.id,
        updated.data()!,
        user,
        await groupCodeForUser(user),
      ),
    });
  } catch (err) {
    next(err);
  }
});

// POST /api/clubs/:id/join — student or professor, idempotent
clubsRouter.post('/clubs/:id/join', requireRole('student', 'professor'), async (req, res, next) => {
  try {
    const actor = req.actor!;
    const clubRef = adminDb.collection('clubs').doc(String(req.params.id));
    const clubSnap = await clubRef.get();
    if (!clubSnap.exists || clubSnap.data()!.isActive === false) {
      res.status(404).json({ error: 'CLUB_NOT_FOUND' });
      return;
    }
    const memRef = adminDb
      .collection('club_memberships')
      .doc(`${clubRef.id}_${actor.uid}`);
    const memSnap = await memRef.get();
    if (memSnap.exists) {
      res.json({ membership: toMemberJson(memRef.id, memSnap.data()!, null), alreadyMember: true });
      return;
    }
    const now = FieldValue.serverTimestamp();
    await memRef.set({
      clubId: clubRef.id,
      userId: actor.uid,
      status: 'active',
      memberRole: 'membre',
      joinedAt: now,
      createdAt: now,
      updatedAt: now,
    });
    await writeAuditLog({
      action: 'CLUB_MEMBER_JOINED', actorId: actor.uid, actorRole: actor.role,
      targetCollection: 'club_memberships', targetId: memRef.id,
      summary: `${actor.role} ${actor.uid} joined club ${clubRef.id}.`,
    });
    const created = await memRef.get();
    res.json({ membership: toMemberJson(memRef.id, created.data()!, null), alreadyMember: false });
  } catch (err) {
    next(err);
  }
});

// POST /api/clubs/:id/leave — student or professor, idempotent
clubsRouter.post('/clubs/:id/leave', requireRole('student', 'professor'), async (req, res, next) => {
  try {
    const actor = req.actor!;
    const clubRef = adminDb.collection('clubs').doc(String(req.params.id));
    const clubSnap = await clubRef.get();
    if (!clubSnap.exists) {
      res.status(404).json({ error: 'CLUB_NOT_FOUND' });
      return;
    }
    const memRef = adminDb
      .collection('club_memberships')
      .doc(`${clubRef.id}_${actor.uid}`);
    const memSnap = await memRef.get();
    if (!memSnap.exists) {
      res.json({ ok: true, wasMember: false });
      return;
    }
    await memRef.delete();
    await writeAuditLog({
      action: 'CLUB_MEMBER_LEFT', actorId: actor.uid, actorRole: actor.role,
      targetCollection: 'club_memberships', targetId: memRef.id,
      summary: `${actor.role} ${actor.uid} left club ${clubRef.id}.`,
    });
    res.json({ ok: true, wasMember: true });
  } catch (err) {
    next(err);
  }
});
