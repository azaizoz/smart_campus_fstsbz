import { adminDb } from '../config/firebase.js';
import type { AuthenticatedActor } from '../middleware/auth.js';

/**
 * Who may see a course's PDFs (« Cours » + AI grounded answers).
 *
 * - admin: every course.
 * - professor: courses he teaches — a timetable entry with his uid, OR
 *   the course's own professorId. Both are checked because the demo
 *   professor (prof.one) owns courses with no timetable entry, and real
 *   TD/TP professors teach a course owned by the CM professor.
 * - student: courses his group takes — a timetable entry for his group,
 *   OR the course's groupIds contains his group (same reason).
 * - club_admin: no course access.
 *
 * Returns null for "all courses" (admin), otherwise the accessible set.
 */
export async function accessibleCourseIds(
  actor: AuthenticatedActor,
): Promise<Set<string> | null> {
  if (actor.role === 'admin') return null;
  const ids = new Set<string>();

  if (actor.role === 'professor') {
    const [ttSnap, courseSnap] = await Promise.all([
      adminDb.collection('timetable_entries').where('professorId', '==', actor.uid).get(),
      adminDb.collection('courses').where('professorId', '==', actor.uid).get(),
    ]);
    for (const d of ttSnap.docs) {
      const courseId = d.data().courseId;
      if (typeof courseId === 'string') ids.add(courseId);
    }
    for (const d of courseSnap.docs) ids.add(d.id);
    return ids;
  }

  if (actor.role === 'student' && actor.groupId) {
    const [ttSnap, courseSnap] = await Promise.all([
      adminDb.collection('timetable_entries').where('groupId', '==', actor.groupId).get(),
      adminDb
        .collection('courses')
        .where('groupIds', 'array-contains', actor.groupId)
        .get(),
    ]);
    for (const d of ttSnap.docs) {
      const courseId = d.data().courseId;
      if (typeof courseId === 'string') ids.add(courseId);
    }
    for (const d of courseSnap.docs) ids.add(d.id);
    return ids;
  }

  return ids;
}

export async function canAccessCourse(
  actor: AuthenticatedActor,
  courseId: string,
): Promise<boolean> {
  const ids = await accessibleCourseIds(actor);
  return ids === null || ids.has(courseId);
}

export interface CoursPdfDoc {
  id: string;
  courseId: string;
  professorId: string;
  professorName: string;
  title: string;
  fileName: string;
  sizeBytes: number;
  pages: number;
  textExtracted: boolean;
  storagePath: string;
  createdAt: string;
  /** 'published' (default for legacy docs) or 'draft' (owner only). */
  status: 'published' | 'draft';
  /** Destination groups; empty = every group of the course (legacy). */
  groupIds: string[];
  viewCount: number;
  downloadCount: number;
}

/**
 * May this actor see this PDF's content? Drafts are owner/admin only;
 * published PDFs reach students of the targeted groups (empty target
 * list = all groups of the course, the pre-professor-interface rule).
 * Course access itself is checked separately via canAccessCourse.
 */
export function canSeeCoursPdf(
  actor: AuthenticatedActor,
  pdf: Pick<CoursPdfDoc, 'status' | 'groupIds' | 'professorId'>,
): boolean {
  if (actor.role === 'admin') return true;
  if (actor.role === 'professor' && pdf.professorId === actor.uid) return true;
  if (pdf.status === 'draft') return false;
  if (actor.role === 'student') {
    return pdf.groupIds.length === 0 ||
      (actor.groupId != null && pdf.groupIds.includes(actor.groupId));
  }
  return actor.role === 'professor';
}

/** Load one cours_pdfs doc, or null when missing. */
export async function getCoursPdf(pdfId: string): Promise<CoursPdfDoc | null> {
  const snap = await adminDb.collection('cours_pdfs').doc(pdfId).get();
  if (!snap.exists) return null;
  const d = snap.data()!;
  return {
    id: snap.id,
    courseId: String(d.courseId ?? ''),
    professorId: String(d.professorId ?? ''),
    professorName: String(d.professorName ?? ''),
    title: String(d.title ?? ''),
    fileName: String(d.fileName ?? ''),
    sizeBytes: Number(d.sizeBytes ?? 0),
    pages: Number(d.pages ?? 0),
    textExtracted: d.textExtracted === true,
    storagePath: String(d.storagePath ?? ''),
    status: d.status === 'draft' ? 'draft' : 'published',
    groupIds: Array.isArray(d.groupIds) ? d.groupIds.map(String) : [],
    viewCount: Number(d.viewCount ?? 0),
    downloadCount: Number(d.downloadCount ?? 0),
    createdAt:
      typeof d.createdAt === 'string'
        ? d.createdAt
        : (d.createdAt?.toDate?.()?.toISOString() ?? ''),
  };
}

export interface CoursPageText {
  pdfId: string;
  pdfTitle: string;
  page: number;
  text: string;
}

/**
 * Page texts for one PDF (cours_pages, chunked docs merged back per page),
 * ordered by page number.
 */
export async function getPdfPageTexts(pdf: CoursPdfDoc): Promise<CoursPageText[]> {
  const snap = await adminDb.collection('cours_pages').where('pdfId', '==', pdf.id).get();
  const byPage = new Map<number, { chunk: number; text: string }[]>();
  for (const doc of snap.docs) {
    const d = doc.data();
    const page = Number(d.page ?? 0);
    if (!page) continue;
    const list = byPage.get(page) ?? [];
    list.push({ chunk: Number(d.chunk ?? 0), text: String(d.text ?? '') });
    byPage.set(page, list);
  }
  return [...byPage.entries()]
    .sort((a, b) => a[0] - b[0])
    .map(([page, chunks]) => ({
      pdfId: pdf.id,
      pdfTitle: pdf.title,
      page,
      text: chunks
        .sort((a, b) => a.chunk - b.chunk)
        .map((c) => c.text)
        .join(''),
    }));
}
