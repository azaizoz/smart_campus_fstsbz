import { Router } from 'express';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { adminDb } from '../config/firebase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';

export const youtubeListRouter = Router();

youtubeListRouter.use(requireAuth);

const VideoSchema = z.object({
  id: z.string().regex(/^[A-Za-z0-9_-]{6,20}$/),
  titleAr: z.string().trim().max(300).default(''),
  titleFr: z.string().trim().max(300).default(''),
  channel: z.string().trim().max(200).default(''),
  tag: z.string().trim().max(200).default(''),
  thumbnailUrl: z
    .string()
    .trim()
    .max(500)
    .refine(
      (u) =>
        u === '' ||
        (u.startsWith('https://') && !u.includes('googlevideo.com')),
      'thumbnail must be an https image url, never a stream url',
    )
    .nullable()
    .optional(),
});

const PutSchema = z.object({
  videos: z.array(VideoSchema).max(200),
});

function dedupe(videos: z.infer<typeof VideoSchema>[]) {
  const seen = new Set<string>();
  return videos.filter((v) => {
    if (seen.has(v.id)) return false;
    seen.add(v.id);
    return true;
  });
}

// GET /api/me/youtube-list — own list only, keyed by uid.
youtubeListRouter.get(
  '/me/youtube-list',
  requireRole('student', 'professor'),
  async (req, res, next) => {
    try {
      const snap = await adminDb
        .collection('user_youtube_lists')
        .doc(req.actor!.uid)
        .get();
      if (!snap.exists) {
        res.json({ exists: false, videos: null });
        return;
      }
      res.json({ exists: true, videos: snap.data()!.videos ?? [] });
    } catch (err) {
      next(err);
    }
  },
);

// PUT /api/me/youtube-list — replace own whole list.
youtubeListRouter.put(
  '/me/youtube-list',
  requireRole('student', 'professor'),
  async (req, res, next) => {
    try {
      const parsed = PutSchema.safeParse(req.body);
      if (!parsed.success) {
        res
          .status(400)
          .json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
        return;
      }
      const videos = dedupe(parsed.data.videos).map((v) => ({
        id: v.id,
        titleAr: v.titleAr,
        titleFr: v.titleFr,
        channel: v.channel,
        tag: v.tag,
        thumbnailUrl: v.thumbnailUrl ? v.thumbnailUrl : null,
      }));
      await adminDb
        .collection('user_youtube_lists')
        .doc(req.actor!.uid)
        .set({ videos, updatedAt: FieldValue.serverTimestamp() });
      res.json({ exists: true, videos });
    } catch (err) {
      next(err);
    }
  },
);
