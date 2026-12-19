import { Router } from 'express';
import multer from 'multer';
import { extractText, getDocumentProxy } from 'unpdf';
import { adminDb } from '../config/firebase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { writeAuditLog } from '../services/audit.js';
import { accessibleCourseIds, canAccessCourse, canSeeCoursPdf, getCoursPdf } from '../services/coursAccess.js';
import { FieldValue } from 'firebase-admin/firestore';
import { coursStorage } from '../services/coursStorage.js';
import { notifyUsers } from './notifications.js';

/**
 * « Cours »: professors upload course PDFs for their own courses; the
 * students of the course's groups list + download them. The extracted
 * per-page text (cours_pages) is what the AI route grounds its answers on.
 *
 *   POST   /api/cours               multipart file+courseId+title (professor/admin)
 *   GET    /api/cours?courseId=X    accessible PDFs (all accessible without courseId)
 *   GET    /api/cours/:id/download  PDF bytes, same access check
 *   DELETE /api/cours/:id           owning professor or admin
 */
export const coursRouter = Router();

coursRouter.use(requireAuth);

const MAX_PDF_BYTES = 50 * 1024 * 1024;
// Firestore docs cap at 1 MiB; page text is chunked well below that
// (300k chars ≈ ≤900KB even for 3-byte UTF-8).
const PAGE_TEXT_CHUNK_CHARS = 300_000;

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: MAX_PDF_BYTES, files: 1 },
});

function toCoursJson(d: {
  id: string;
  courseId: string;
  professorId: string;
  professorName: string;
  title: string;
  fileName: string;
  sizeBytes: number;
  pages: number;
  textExtracted: boolean;
  createdAt: string;
  status?: string;
  groupIds?: string[];
  viewCount?: number;
  downloadCount?: number;
}) {
  return {
    id: d.id,
    courseId: d.courseId,
    professorId: d.professorId,
    professorName: d.professorName,
    title: d.title,
    fileName: d.fileName,
    sizeBytes: d.sizeBytes,
    pages: d.pages,
    textExtracted: d.textExtracted,
    createdAt: d.createdAt,
    status: d.status === 'draft' ? 'draft' : 'published',
    groupIds: Array.isArray(d.groupIds) ? d.groupIds.map(String) : [],
    viewCount: Number(d.viewCount ?? 0),
    downloadCount: Number(d.downloadCount ?? 0),
  };
}

function parseGroupIds(raw: unknown): string[] {
  if (Array.isArray(raw)) return [...new Set(raw.map(String).map((g) => g.trim()).filter(Boolean))];
  if (typeof raw === 'string' && raw.trim()) {
    try {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) return parseGroupIds(parsed);
    } catch { /* comma list below */ }
    return [...new Set(raw.split(',').map((g) => g.trim()).filter(Boolean))];
  }
  return [];
}

/** Groups a professor may target for a course: his timetable groups for
 *  the course plus the course's own groupIds when he owns the course. */
async function targetableGroupIds(actorUid: string, courseId: string, course: FirebaseFirestore.DocumentData): Promise<Set<string>> {
  const groups = new Set<string>();
  const tt = await adminDb.collection('timetable_entries')
    .where('professorId', '==', actorUid).get();
  for (const d of tt.docs) {
    if (d.data().courseId === courseId && typeof d.data().groupId === 'string') {
      groups.add(d.data().groupId);
    }
  }
  if (course.professorId === actorUid && Array.isArray(course.groupIds)) {
    for (const g of course.groupIds) groups.add(String(g));
  }
  return groups;
}

async function notifyCoursStudents(pdfId: string, courseId: string, course: FirebaseFirestore.DocumentData, title: string, groupIds: string[]): Promise<void> {
  try {
    let targets = new Set<string>(groupIds);
    if (targets.size === 0) {
      if (Array.isArray(course.groupIds)) for (const g of course.groupIds) targets.add(String(g));
      const ttSnap = await adminDb.collection('timetable_entries').where('courseId', '==', courseId).get();
      for (const d of ttSnap.docs) if (typeof d.data().groupId === 'string') targets.add(d.data().groupId);
    }
    const studentUids: string[] = [];
    for (const groupId of targets) {
      const snap = await adminDb.collection('users')
        .where('role', '==', 'student').where('groupId', '==', groupId)
        .where('isActive', '==', true).get();
      studentUids.push(...snap.docs.map((d) => d.id));
    }
    await notifyUsers([...new Set(studentUids)], {
      type: 'cours_published',
      title: 'درس جديد',
      body: `درس جديد في ${course.titleFr ?? courseId}: ${title}`,
      data: { pdfId, courseId },
    });
  } catch (err) {
    console.error('[cours] notify failed:', err instanceof Error ? err.message : err);
  }
}

// POST /api/cours — professor (own course) or admin uploads a PDF.
coursRouter.post('/cours', requireRole('professor', 'admin'), (req, res, next) => {
  upload.single('file')(req, res, async (uploadErr: unknown) => {
    try {
      if (uploadErr) {
        if (uploadErr instanceof multer.MulterError && uploadErr.code === 'LIMIT_FILE_SIZE') {
          res.status(413).json({ error: 'FILE_TOO_LARGE', message: 'PDF must be at most 50MB.' });
          return;
        }
        res.status(400).json({ error: 'UPLOAD_ERROR', message: 'Invalid multipart upload.' });
        return;
      }

      const actor = req.actor!;
      const file = req.file;
      const courseId = typeof req.body?.courseId === 'string' ? req.body.courseId.trim() : '';
      const rawTitle = typeof req.body?.title === 'string' ? req.body.title.trim() : '';
      const status = req.body?.status === 'draft' ? 'draft' : 'published';
      const groupIds = parseGroupIds(req.body?.groupIds);
      const notify = req.body?.notify !== 'false' && req.body?.notify !== false;

      if (!file) {
        res.status(400).json({ error: 'FILE_REQUIRED', message: 'A PDF file is required.' });
        return;
      }
      if (!courseId) {
        res.status(400).json({ error: 'VALIDATION_ERROR', message: 'courseId is required.' });
        return;
      }
      // Trust the magic bytes, not the declared type or file name.
      if (file.buffer.length < 5 || file.buffer.subarray(0, 5).toString('latin1') !== '%PDF-') {
        res.status(400).json({ error: 'INVALID_PDF', message: 'File is not a PDF.' });
        return;
      }

      const courseSnap = await adminDb.collection('courses').doc(courseId).get();
      if (!courseSnap.exists) {
        res.status(404).json({ error: 'COURSE_NOT_FOUND', message: 'Course not found.' });
        return;
      }
      const course = courseSnap.data()!;

      if (actor.role === 'professor' && !(await canAccessCourse(actor, courseId))) {
        res
          .status(403)
          .json({ error: 'FORBIDDEN', message: 'You do not teach this course.' });
        return;
      }

      if (actor.role === 'professor' && groupIds.length > 0) {
        const allowed = await targetableGroupIds(actor.uid, courseId, course);
        if (groupIds.some((g) => !allowed.has(g))) {
          res.status(403).json({ error: 'FORBIDDEN', message: 'You can only target your own classes.' });
          return;
        }
      }
      if (status === 'published' && req.body?.groupIds !== undefined && groupIds.length === 0) {
        res.status(400).json({ error: 'TARGET_REQUIRED', message: 'Choose at least one class to publish to.' });
        return;
      }

      // Per-page text extraction. A scanned PDF parses fine but yields no
      // text: it is still stored, flagged textExtracted=false, and the AI
      // simply cannot ground answers on it.
      let pageTexts: string[] = [];
      try {
        const pdf = await getDocumentProxy(new Uint8Array(file.buffer));
        const extracted = await extractText(pdf, { mergePages: false });
        pageTexts = extracted.text.map((t) => t.trim());
      } catch {
        res.status(400).json({ error: 'INVALID_PDF', message: 'PDF could not be read.' });
        return;
      }
      const pages = pageTexts.length;
      const textExtracted = pageTexts.some((t) => t.length > 0);

      const fileName = file.originalname || 'cours.pdf';
      const title = (rawTitle || fileName.replace(/\.pdf$/i, '')).slice(0, 200);
      // An admin upload belongs to the course's professor when there is one.
      const professorId =
        actor.role === 'admin' && typeof course.professorId === 'string' && course.professorId
          ? course.professorId
          : actor.uid;
      let professorName = actor.fullNameFr;
      if (professorId !== actor.uid) {
        const profSnap = await adminDb.collection('users').doc(professorId).get();
        professorName = String(profSnap.data()?.fullNameFr ?? '');
      }

      const ref = adminDb.collection('cours_pdfs').doc();
      const storagePath = `${courseId}/${ref.id}.pdf`;
      const createdAt = new Date().toISOString();
      const doc = {
        courseId,
        professorId,
        professorName,
        title,
        fileName,
        sizeBytes: file.buffer.length,
        pages,
        textExtracted,
        storagePath,
        createdAt,
        status,
        groupIds,
        viewCount: 0,
        downloadCount: 0,
      };

      await coursStorage.put(storagePath, file.buffer, 'application/pdf');
      try {
        await ref.set(doc);
        // Page texts, chunked under the Firestore 1 MiB doc cap.
        const pageDocs: { page: number; chunk: number; text: string }[] = [];
        pageTexts.forEach((text, idx) => {
          if (!text) return;
          for (let start = 0, chunk = 0; start < text.length; start += PAGE_TEXT_CHUNK_CHARS, chunk++) {
            pageDocs.push({
              page: idx + 1,
              chunk,
              text: text.slice(start, start + PAGE_TEXT_CHUNK_CHARS),
            });
          }
        });
        for (let i = 0; i < pageDocs.length; i += 400) {
          const batch = adminDb.batch();
          for (const p of pageDocs.slice(i, i + 400)) {
            batch.set(adminDb.collection('cours_pages').doc(), { pdfId: ref.id, ...p });
          }
          await batch.commit();
        }
      } catch (err) {
        // Roll back the stored file so a failed upload leaves nothing behind.
        await coursStorage.delete(storagePath).catch(() => undefined);
        await ref.delete().catch(() => undefined);
        throw err;
      }

      await writeAuditLog({
        action: 'COURS_PDF_UPLOADED',
        actorId: actor.uid,
        actorRole: actor.role,
        targetCollection: 'cours_pdfs',
        targetId: ref.id,
        summary: `Uploaded cours PDF "${title}" for course ${courseId}`,
        metadata: { courseId, sizeBytes: doc.sizeBytes, pages, textExtracted },
      });

      // Tell the targeted students (never blocks the upload, never for drafts).
      if (status === 'published' && notify) {
        await notifyCoursStudents(ref.id, courseId, course, title, groupIds);
      }

      res.status(201).json(toCoursJson({ id: ref.id, ...doc }));
    } catch (err) {
      next(err);
    }
  });
});

// GET /api/cours?courseId=X — PDFs the actor may see.
coursRouter.get('/cours', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const courseId =
      typeof req.query.courseId === 'string' && req.query.courseId.trim()
        ? req.query.courseId.trim()
        : null;
    const accessible = await accessibleCourseIds(actor);

    if (courseId && accessible !== null && !accessible.has(courseId)) {
      res.json({ cours: [] });
      return;
    }

    const snap = courseId
      ? await adminDb.collection('cours_pdfs').where('courseId', '==', courseId).get()
      : await adminDb.collection('cours_pdfs').get();

    const cours = snap.docs
      .map((d) => {
        const data = d.data();
        return toCoursJson({
          id: d.id,
          courseId: String(data.courseId ?? ''),
          professorId: String(data.professorId ?? ''),
          professorName: String(data.professorName ?? ''),
          title: String(data.title ?? ''),
          fileName: String(data.fileName ?? ''),
          sizeBytes: Number(data.sizeBytes ?? 0),
          pages: Number(data.pages ?? 0),
          textExtracted: data.textExtracted === true,
          status: data.status === 'draft' ? 'draft' : 'published',
          groupIds: Array.isArray(data.groupIds) ? data.groupIds.map(String) : [],
          viewCount: Number(data.viewCount ?? 0),
          downloadCount: Number(data.downloadCount ?? 0),
          createdAt:
            typeof data.createdAt === 'string'
              ? data.createdAt
              : (data.createdAt?.toDate?.()?.toISOString() ?? ''),
        });
      })
      .filter((c) => (accessible === null || accessible.has(c.courseId)) && canSeeCoursPdf(actor, c as never))
      .sort((a, b) => (a.createdAt < b.createdAt ? 1 : -1));

    res.json({ cours });
  } catch (err) {
    next(err);
  }
});

// GET /api/cours/:id/download — PDF bytes after the same access check.
coursRouter.get('/cours/:id/download', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const pdf = await getCoursPdf(String(req.params.id));
    if (!pdf) {
      res.status(404).json({ error: 'COURS_NOT_FOUND', message: 'Cours PDF not found.' });
      return;
    }
    if (!(await canAccessCourse(actor, pdf.courseId)) || !canSeeCoursPdf(actor, pdf)) {
      res.status(403).json({ error: 'FORBIDDEN', message: 'No access to this cours.' });
      return;
    }
    if (actor.role === 'student') {
      adminDb.collection('cours_pdfs').doc(pdf.id)
        .update({ downloadCount: FieldValue.increment(1) }).catch(() => undefined);
    }
    let bytes: Buffer;
    try {
      bytes = await coursStorage.get(pdf.storagePath);
    } catch {
      res.status(404).json({ error: 'FILE_NOT_FOUND', message: 'Stored PDF is missing.' });
      return;
    }
    const safeName = pdf.fileName.replace(/[^\w.\- ]+/g, '_') || 'cours.pdf';
    res.setHeader('Content-Type', 'application/pdf');
    res.setHeader('Content-Length', String(bytes.length));
    res.setHeader('Content-Disposition', `attachment; filename="${safeName}"`);
    res.send(bytes);
  } catch (err) {
    next(err);
  }
});


// POST /api/cours/:id/view — a student opened the PDF (counter).
coursRouter.post('/cours/:id/view', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const pdf = await getCoursPdf(String(req.params.id));
    if (!pdf) { res.status(404).json({ error: 'COURS_NOT_FOUND' }); return; }
    if (!(await canAccessCourse(actor, pdf.courseId)) || !canSeeCoursPdf(actor, pdf)) {
      res.status(403).json({ error: 'FORBIDDEN' }); return;
    }
    if (actor.role === 'student') {
      await adminDb.collection('cours_pdfs').doc(pdf.id)
        .update({ viewCount: FieldValue.increment(1) });
    }
    res.json({ ok: true });
  } catch (err) { next(err); }
});

// PATCH /api/cours/:id — owner edits title / status / destination classes.
// Publishing a draft notifies the targeted students (notify !== false).
coursRouter.patch('/cours/:id', requireRole('professor', 'admin'), async (req, res, next) => {
  try {
    const actor = req.actor!;
    const pdf = await getCoursPdf(String(req.params.id));
    if (!pdf) { res.status(404).json({ error: 'COURS_NOT_FOUND' }); return; }
    if (actor.role === 'professor' && pdf.professorId !== actor.uid) {
      res.status(403).json({ error: 'FORBIDDEN', message: 'Only the owning professor can edit this cours.' });
      return;
    }
    const courseSnap = await adminDb.collection('courses').doc(pdf.courseId).get();
    const course = courseSnap.data() ?? {};
    const updates: Record<string, unknown> = {};
    if (typeof req.body?.title === 'string' && req.body.title.trim()) {
      updates.title = req.body.title.trim().slice(0, 200);
    }
    let groupIds = pdf.groupIds;
    if (req.body?.groupIds !== undefined) {
      groupIds = parseGroupIds(req.body.groupIds);
      if (actor.role === 'professor' && groupIds.length > 0) {
        const allowed = await targetableGroupIds(actor.uid, pdf.courseId, course);
        if (groupIds.some((g) => !allowed.has(g))) {
          res.status(403).json({ error: 'FORBIDDEN', message: 'You can only target your own classes.' });
          return;
        }
      }
      updates.groupIds = groupIds;
    }
    let publishing = false;
    if (req.body?.status === 'draft' || req.body?.status === 'published') {
      if (req.body.status === 'published' && groupIds.length === 0 && req.body?.groupIds !== undefined) {
        res.status(400).json({ error: 'TARGET_REQUIRED', message: 'Choose at least one class to publish to.' });
        return;
      }
      publishing = pdf.status === 'draft' && req.body.status === 'published';
      updates.status = req.body.status;
    }
    if (Object.keys(updates).length === 0) {
      res.status(400).json({ error: 'VALIDATION_ERROR', message: 'Nothing to update.' });
      return;
    }
    await adminDb.collection('cours_pdfs').doc(pdf.id).update(updates);
    await writeAuditLog({
      action: 'COURS_PDF_UPDATED', actorId: actor.uid, actorRole: actor.role,
      targetCollection: 'cours_pdfs', targetId: pdf.id,
      summary: `Updated cours PDF "${String(updates.title ?? pdf.title)}" (${String(updates.status ?? pdf.status)})`,
      metadata: { courseId: pdf.courseId },
    });
    if (publishing && req.body?.notify !== false) {
      await notifyCoursStudents(pdf.id, pdf.courseId, course, String(updates.title ?? pdf.title), groupIds);
    }
    const fresh = await getCoursPdf(pdf.id);
    res.json(toCoursJson(fresh!));
  } catch (err) { next(err); }
});

// POST /api/cours/:id/replace — owner swaps the PDF file (re-extracts text).
coursRouter.post('/cours/:id/replace', requireRole('professor', 'admin'), (req, res, next) => {
  upload.single('file')(req, res, async (uploadErr: unknown) => {
    try {
      if (uploadErr) {
        const tooLarge = uploadErr instanceof multer.MulterError && uploadErr.code === 'LIMIT_FILE_SIZE';
        res.status(tooLarge ? 413 : 400).json({ error: tooLarge ? 'FILE_TOO_LARGE' : 'UPLOAD_ERROR' });
        return;
      }
      const actor = req.actor!;
      const pdf = await getCoursPdf(String(req.params.id));
      if (!pdf) { res.status(404).json({ error: 'COURS_NOT_FOUND' }); return; }
      if (actor.role === 'professor' && pdf.professorId !== actor.uid) {
        res.status(403).json({ error: 'FORBIDDEN' }); return;
      }
      const file = req.file;
      if (!file || file.buffer.length < 5 || file.buffer.subarray(0, 5).toString('latin1') !== '%PDF-') {
        res.status(400).json({ error: 'INVALID_PDF', message: 'File is not a PDF.' }); return;
      }
      let pageTexts: string[] = [];
      try {
        const doc = await getDocumentProxy(new Uint8Array(file.buffer));
        const extracted = await extractText(doc, { mergePages: false });
        pageTexts = extracted.text.map((t) => t.trim());
      } catch {
        res.status(400).json({ error: 'INVALID_PDF', message: 'PDF could not be read.' }); return;
      }
      await coursStorage.put(pdf.storagePath, file.buffer, 'application/pdf');
      const oldPages = await adminDb.collection('cours_pages').where('pdfId', '==', pdf.id).get();
      for (let i = 0; i < oldPages.docs.length; i += 400) {
        const batch = adminDb.batch();
        for (const d of oldPages.docs.slice(i, i + 400)) batch.delete(d.ref);
        await batch.commit();
      }
      const pageDocs: { page: number; chunk: number; text: string }[] = [];
      pageTexts.forEach((text, idx) => {
        if (!text) return;
        for (let start = 0, chunk = 0; start < text.length; start += PAGE_TEXT_CHUNK_CHARS, chunk++) {
          pageDocs.push({ page: idx + 1, chunk, text: text.slice(start, start + PAGE_TEXT_CHUNK_CHARS) });
        }
      });
      for (let i = 0; i < pageDocs.length; i += 400) {
        const batch = adminDb.batch();
        for (const p of pageDocs.slice(i, i + 400)) {
          batch.set(adminDb.collection('cours_pages').doc(), { pdfId: pdf.id, ...p });
        }
        await batch.commit();
      }
      const cacheSnap = await adminDb.collection('ai_cache').where('pdfId', '==', pdf.id).get();
      for (let i = 0; i < cacheSnap.docs.length; i += 400) {
        const batch = adminDb.batch();
        for (const d of cacheSnap.docs.slice(i, i + 400)) batch.delete(d.ref);
        await batch.commit();
      }
      await adminDb.collection('ai_quiz_cache').doc(pdf.id).delete().catch(() => undefined);
      await adminDb.collection('cours_pdfs').doc(pdf.id).update({
        fileName: file.originalname || pdf.fileName,
        sizeBytes: file.buffer.length,
        pages: pageTexts.length,
        textExtracted: pageTexts.some((t) => t.length > 0),
      });
      await writeAuditLog({
        action: 'COURS_PDF_REPLACED', actorId: actor.uid, actorRole: actor.role,
        targetCollection: 'cours_pdfs', targetId: pdf.id,
        summary: `Replaced cours PDF "${pdf.title}"`, metadata: { courseId: pdf.courseId },
      });
      const fresh = await getCoursPdf(pdf.id);
      res.json(toCoursJson(fresh!));
    } catch (err) { next(err); }
  });
});

// DELETE /api/cours/:id — owning professor or admin; storage + pages go too.
coursRouter.delete('/cours/:id', requireRole('professor', 'admin'), async (req, res, next) => {
  try {
    const actor = req.actor!;
    const pdf = await getCoursPdf(String(req.params.id));
    if (!pdf) {
      res.status(404).json({ error: 'COURS_NOT_FOUND', message: 'Cours PDF not found.' });
      return;
    }
    if (actor.role === 'professor' && pdf.professorId !== actor.uid) {
      res
        .status(403)
        .json({ error: 'FORBIDDEN', message: 'Only the owning professor can delete this cours.' });
      return;
    }

    await coursStorage.delete(pdf.storagePath).catch((err) => {
      console.error('[cours] storage delete failed:', err instanceof Error ? err.message : err);
    });

    const pagesSnap = await adminDb
      .collection('cours_pages')
      .where('pdfId', '==', pdf.id)
      .get();
    for (let i = 0; i < pagesSnap.docs.length; i += 400) {
      const batch = adminDb.batch();
      for (const d of pagesSnap.docs.slice(i, i + 400)) batch.delete(d.ref);
      await batch.commit();
    }
    // Cached AI answers/quiz for this PDF are stale once it is gone.
    const cacheSnap = await adminDb.collection('ai_cache').where('pdfId', '==', pdf.id).get();
    for (let i = 0; i < cacheSnap.docs.length; i += 400) {
      const batch = adminDb.batch();
      for (const d of cacheSnap.docs.slice(i, i + 400)) batch.delete(d.ref);
      await batch.commit();
    }
    await adminDb.collection('ai_quiz_cache').doc(pdf.id).delete().catch(() => undefined);
    await adminDb.collection('cours_pdfs').doc(pdf.id).delete();

    await writeAuditLog({
      action: 'COURS_PDF_DELETED',
      actorId: actor.uid,
      actorRole: actor.role,
      targetCollection: 'cours_pdfs',
      targetId: pdf.id,
      summary: `Deleted cours PDF "${pdf.title}" from course ${pdf.courseId}`,
      metadata: { courseId: pdf.courseId },
    });

    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
});
