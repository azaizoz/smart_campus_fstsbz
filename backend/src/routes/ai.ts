import { createHash } from 'node:crypto';
import { Router } from 'express';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { adminDb } from '../config/firebase.js';
import { CAMPUS_TIMEZONE, env } from '../config/env.js';
import { requireAuth, type AuthenticatedActor } from '../middleware/auth.js';
import {
  accessibleCourseIds,
  canAccessCourse,
  getCoursPdf,
  getPdfPageTexts,
  type CoursPageText,
  canSeeCoursPdf,
  type CoursPdfDoc,
} from '../services/coursAccess.js';

/**
 * Hybrid AI (« Assistant IA »):
 *
 *   POST /api/ai/ask  {question, courseId?, pdfId?, language?}
 *     1. Local intents first (emploi / notes / DS / Ftouri / présence),
 *        answered from the student's own data — no Gemini call.
 *     2. Course question: grounded Gemini answer from the extracted PDF
 *        page texts only, with a [صفحة N] citation; outside the course
 *        text it refuses («هذا ما هوش موجود في الدرس»).
 *        Answers are cached (ai_cache); each student gets 10 Gemini
 *        explanations per day (ai_usage/{uid}_{YYYY-MM-DD}); only
 *        successful Gemini answers count, cache/local never do.
 *   POST /api/ai/quiz {pdfId} — MCQ generated from the PDF text, cached
 *     per PDF (ai_quiz_cache), does not count toward the daily cap.
 *
 * No Gemma fallback: it returned 503s in testing, so a Gemini failure is
 * reported honestly (source "error") instead of silently degrading.
 */
export const aiRouter = Router();

aiRouter.use(requireAuth);

const DAILY_GEMINI_CAP = 30;
const MAX_CONTEXT_CHARS = 12_000;
const NOT_IN_COURSE: Record<Lang, string> = {
  tn: 'هذا ما هوش موجود في الدرس',
  ar: 'هذا غير موجود في الدرس',
  fr: "Ce n'est pas dans le cours.",
};
const AI_RESTING: Record<Lang, string> = {
  tn: 'الـ AI يرتاح، يرجع 9 متاع الصباح',
  ar: 'المساعد الذكي في راحة، يعود على الساعة التاسعة صباحا',
  fr: "L'IA se repose, elle revient à 9h du matin.",
};

const AskSchema = z.object({
  question: z.string().trim().min(1).max(1000),
  courseId: z.string().trim().min(1).optional(),
  pdfId: z.string().trim().min(1).optional(),
  announcementId: z.string().trim().min(1).optional(),
  language: z.enum(['tn', 'ar', 'fr']).optional(),
});

const QuizSchema = z.object({
  pdfId: z.string().trim().min(1),
  language: z.enum(['tn', 'ar', 'fr']).optional(),
});

/** tn = Tunisian Darija (Arabic script), ar = Arabic, fr = French. */
type Lang = 'tn' | 'ar' | 'fr';

// ---------------------------------------------------------------------------
// Gemini (same mechanism as routes/chatbot.ts: env key, header, model env)
// ---------------------------------------------------------------------------

async function askGemini(
  prompt: string,
  maxOutputTokens = 700,
): Promise<{ ok: true; text: string } | { ok: false; status: number }> {
  const key = env.GEMINI_API_KEY;
  if (!key) return { ok: false, status: 0 };
  // Primary, then the fallback model, then primary once more — only on
  // transient 503/429/timeout. Each attempt is capped at 20s so the
  // whole chain stays inside the mobile client's 90s timeout.
  const models = [env.GEMINI_MODEL, env.GEMINI_FALLBACK_MODEL, env.GEMINI_MODEL];
  let lastStatus = 503;
  for (let attempt = 0; attempt < models.length; attempt++) {
    if (attempt > 0) await new Promise((r) => setTimeout(r, 1200));
    const out = await askGeminiOnce(prompt, maxOutputTokens, key, models[attempt]);
    if (out.ok) return out;
    lastStatus = out.status;
    if (out.status !== 503 && out.status !== 429 && out.status !== 0) return out;
  }
  return { ok: false, status: lastStatus };
}

async function askGeminiOnce(
  prompt: string,
  maxOutputTokens: number,
  key: string,
  model: string,
): Promise<{ ok: true; text: string } | { ok: false; status: number }> {
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 20_000);
    const res = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
        body: JSON.stringify({
          contents: [{ parts: [{ text: prompt }] }],
          generationConfig: { maxOutputTokens, temperature: 0.2 },
        }),
        signal: controller.signal,
      },
    );
    clearTimeout(timer);
    if (!res.ok) {
      console.error('[ai] gemini HTTP', res.status, model);
      return { ok: false, status: res.status };
    }
    const data = (await res.json()) as any;
    const text: string =
      data?.candidates?.[0]?.content?.parts?.map((p: any) => p.text ?? '').join('').trim() ?? '';
    return text ? { ok: true, text } : { ok: false, status: res.status };
  } catch (err) {
    console.error('[ai] gemini error:', err instanceof Error ? err.message : err);
    return { ok: false, status: 0 };
  }
}

// ---------------------------------------------------------------------------
// Local intents (duplicated small from chatbot.ts, extended with DS +
// présence; the chatbot route keeps its own copy untouched)
// ---------------------------------------------------------------------------

function fmtMinutes(m: number): string {
  return `${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}`;
}

function tunisWeekday(): number {
  const day = new Intl.DateTimeFormat('en-US', {
    timeZone: CAMPUS_TIMEZONE,
    weekday: 'short',
  }).format(new Date());
  const map: Record<string, number> = { Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6, Sun: 7 };
  return map[day] ?? 1;
}

function tunisToday(): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone: CAMPUS_TIMEZONE }).format(new Date());
}

const DAY_AR = ['', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
const DAY_FR = ['', 'lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];

type LocalIntent =
  | 'weather'
  | 'greeting'
  | 'timetable_today'
  | 'timetable_tomorrow'
  | 'grades'
  | 'ds'
  | 'ftouri'
  | 'presence'
  | 'announcements';

function detectLocalIntent(question: string): LocalIntent | null {
  const m = question.toLowerCase().replace(/[’‘`´]/g, "'");
  const has = (...words: string[]) => words.some((w) => m.includes(w));
  // "اشرحلي / فسّر / explique" is a course question, never a local intent,
  // unless it also carries a personal marker (متاعي، عندي، mes, mon...).
  const explainy = has('اشرح', 'فسّر', 'فسر', 'explique', 'explain', 'لخّص', 'لخص', 'résume', 'resume',
    'tal5is', 'talkhis', 'faser', 'fassir', 'chra7', 'تلخيص', 'ملخص');
  const personal = has('متاعي', 'عندي', 'mes ', 'mon ', 'ma ', 'my ', 'قداش', 'شنوة عندي');
  if (explainy && !personal) return null;

  if (has('ajwe', 'ajwa', 'météo', 'meteo', 'طقس', 'الجو', 'weather', 'pluie', 'مطر', 'température', 'temperature', 'il fait beau', 'شنوة الجو', 'chnowa il ajwe')) return 'weather';
  if (has('سلام', 'مرحبا', 'عسلامة', 'salut', 'bonjour', 'hello', 'ahla', 'salam', 'أهلا', 'اهلا', 'slm', 'slem', '3aslema', 't7ki', 'ta7ki', 'tahki', 'تحكي', 'تونسي', 'tunsi', 'darija', 'شنوة تنجم', 'شنو تنجم', 'مساعدة', 'aide', 'help'))
    return 'greeting';
  if (has('ftouri', 'فطوري', 'رصيد', 'solde', 'ticket', 'تيكي')) return 'ftouri';
  if (has('حضور', 'غياب', 'présence', 'presence', 'absent', 'point vert', 'النقطة الخضراء'))
    return 'presence';
  if (has(' ds', 'ds ', 'devoir', 'امتحان', 'examen', 'فرض')) return 'ds';
  if (has('نتائج', 'معدل', 'notes', 'moyenne', 'résultat', 'resultat', 'نوتة', 'عدد')) return 'grades';
  if (has('غدوة', 'ghodwa', 'demain', 'tomorrow') && has('3andi', 'عندي', 'cours', 'حصص', 'جدول', 'jadwal', 'na9ra', 'n9ra', 'نقرا', 'emploi'))
    return 'timetable_tomorrow';
  // « chnowa na9ra lypm » (lypm = lyoum typo) is own-data: local, no Gemini.
  if (has('chnowa na9ra', 'chna9ra', 'شنوة نقرا', 'شنو نقرا', 'na9ra lypm', 'na9ra lyoum'))
    return 'timetable_today';
  if (has('اليوم', "aujourd'hui", 'aujourdhui', 'today', 'lyoum', 'lyom', 'lypm', 'جدول', 'emploi', 'quels cours', 'chnowa 3andi', 'شنوة عندي', 'شنو عندي') && has('3andi', 'عندي', 'cours', 'حصص', 'جدول', 'jadwal', 'na9ra', 'n9ra', 'نقرا', 'emploi', 'chnowa', 'شنوة', 'شنو'))
    return 'timetable_today';
  if (has('إعلان', 'اعلان', 'annonce', 'أخبار', 'اخبار', 'news')) return 'announcements';
  return null;
}

async function localAnswer(
  actor: AuthenticatedActor,
  intent: LocalIntent,
  lang: Lang,
): Promise<string> {
  const t = (tn: string, ar: string, fr: string) =>
    lang === 'fr' ? fr : lang === 'ar' ? ar : tn;

  switch (intent) {
    case 'weather':
      return t(
        'بصراحة ما نعرفش طقس اليوم — ما عنديش معلومة حية على الجو وما نحبش نخترعلك. أما نجم نعاونك في جدولك، نتائجك، ولا نفسّرلك درس من دروس الأستاذ.',
        'بصراحة لا أعرف طقس اليوم — ليست لدي معلومة حية عن الجو ولا أريد أن أخترع. لكن يمكنني مساعدتك في جدولك، نتائجك، أو شرح درس من دروس الأستاذ.',
        "Honnêtement, je ne connais pas la météo d'aujourd'hui — je n'ai pas d'info en direct et je ne veux pas inventer. Par contre, je peux t'aider pour ton emploi du temps, tes notes, ou t'expliquer un cours du professeur.",
      );

    case 'greeting':
      return t(
        `أهلا ${actor.fullNameFr}! إي، نحكي بالتونسي. اسألني على جدولك، نتائجك، الـ DS، رصيد Ftouri، حضورك، ولا اختار درس ونفسّرهولك من الـ PDF متاع الأستاذ.`,
        `مرحبا ${actor.fullNameFr}! أنا مساعد Mon Campus. اسألني عن جدولك، نتائجك، الـ DS، رصيد Ftouri، حضورك، أو اختر درسا وأشرحه لك من ملف الأستاذ.`,
        `Bonjour ${actor.fullNameFr} ! Je suis l'assistant Mon Campus. Demande-moi ton emploi du temps, tes notes, tes DS, ton solde Ftouri, ta présence, ou choisis un cours et je te l'explique depuis le PDF du professeur.`,
      );

    case 'timetable_today':
    case 'timetable_tomorrow': {
      const day = intent === 'timetable_today' ? tunisWeekday() : (tunisWeekday() % 7) + 1;
      const col = adminDb.collection('timetable_entries');
      let snap: FirebaseFirestore.QuerySnapshot | null = null;
      if (actor.role === 'student' && actor.groupId) {
        snap = await col.where('groupId', '==', actor.groupId).limit(200).get();
      } else if (actor.role === 'professor') {
        snap = await col.where('professorId', '==', actor.uid).limit(200).get();
      }
      if (!snap) {
        return t(
          'الجدول يتشاف من الـ dashboard متاع الأدمن.',
          'يُعرض الجدول من لوحة تحكم المشرف.',
          "L'emploi du temps se consulte depuis le dashboard admin.",
        );
      }
      const classes = snap.docs
        .map((d) => d.data())
        .filter((e) => e.dayOfWeek === day && e.isActive !== false)
        .sort((a, b) => (a.startMinute as number) - (b.startMinute as number));
      if (classes.length === 0) {
        return t(
          `ما عندك حتى حصة يوم ${DAY_AR[day]}، نهارك فارغ.`,
          `ليست لديك حصص يوم ${DAY_AR[day]}.`,
          `Tu n'as pas de cours le ${DAY_FR[day]}.`,
        );
      }
      const lines = classes
        .map((e) => {
          const title =
            lang === 'fr'
              ? (e.courseTitleFr ?? e.courseCode ?? '')
              : (e.courseTitleAr ?? e.courseTitleFr ?? e.courseCode ?? '');
          const type = e.sessionType ? ` (${e.sessionType})` : '';
          const room = e.roomLabel ? ` | ${e.roomLabel}` : '';
          return `• ${fmtMinutes(e.startMinute as number)} - ${fmtMinutes(e.endMinute as number)} | ${title}${type}${room}`;
        })
        .join('\n');
      return t(
        `عندك ${classes.length} ${classes.length === 1 ? 'حصة' : 'حصص'} يوم ${DAY_AR[day]}:\n${lines}`,
        `حصصك يوم ${DAY_AR[day]}:\n${lines}`,
        `Cours du ${DAY_FR[day]} :\n${lines}`,
      );
    }

    case 'grades':
    case 'ds': {
      if (actor.role !== 'student') {
        return t('النتائج خاصة بالطلبة.', 'النتائج خاصة بالطلبة.', 'Les notes concernent les étudiants.');
      }
      const parts: string[] = [];
      const gradesSnap = await adminDb
        .collection('grades')
        .where('studentId', '==', actor.uid)
        .limit(50)
        .get();
      const rows = gradesSnap.docs.map((d) => d.data()).filter((g) => g.published === true);
      const titled: { title: string; average: number | null; ds: number | null }[] = [];
      for (const g of rows) {
        let title = String(g.courseId ?? '');
        const c = await adminDb.collection('courses').doc(String(g.courseId)).get();
        if (c.exists) title = (c.data()!.titleFr as string) || title;
        titled.push({
          title,
          average: (g.average as number | null) ?? null,
          ds: (g.ds as number | null) ?? null,
        });
      }

      if (intent === 'ds') {
        const dsLines = titled
          .filter((g) => g.ds !== null)
          .map((g) => `• ${g.title}: DS ${g.ds}/20`);
        if (dsLines.length) {
          parts.push(
            t(
              `نتائج الـ DS متاعك:\n${dsLines.join('\n')}`,
              `نتائج الـ DS الخاصة بك:\n${dsLines.join('\n')}`,
              `Tes notes de DS :\n${dsLines.join('\n')}`,
            ),
          );
        }
        if (actor.groupId) {
          const examsSnap = await adminDb
            .collection('exams')
            .where('isActive', '==', true)
            .where('groupId', '==', actor.groupId)
            .limit(50)
            .get();
          const upcoming = examsSnap.docs
            .map((d) => d.data())
            .filter((e) => String(e.date) >= tunisToday())
            .sort((a, b) => String(a.date).localeCompare(String(b.date)))
            .slice(0, 5);
          if (upcoming.length) {
            const lines = upcoming
              .map(
                (e) =>
                  `• ${e.courseTitleFr ?? e.courseCode ?? ''} — ${e.date} ${fmtMinutes(e.startMinute as number)}${e.roomLabel ? ` | ${e.roomLabel}` : ''}`,
              )
              .join('\n');
            parts.push(
              t(
                `الامتحانات الجاية:\n${lines}`,
                `الامتحانات القادمة:\n${lines}`,
                `Examens à venir :\n${lines}`,
              ),
            );
          }
        }
        return parts.length
          ? parts.join('\n')
          : t(
              'مازال ما فماش نتائج DS منشورة ولا امتحانات مبرمجة لفوجك.',
              'لا توجد نتائج DS منشورة ولا امتحانات مبرمجة لفوجك بعد.',
              "Pas encore de notes de DS publiées ni d'examens programmés pour ton groupe.",
            );
      }

      if (titled.length === 0) {
        return t(
          'مازال ما عندكش نتائج منشورة.',
          'ليست لديك نتائج منشورة بعد.',
          "Tu n'as pas encore de notes publiées.",
        );
      }
      const lines = titled.map((g) => `• ${g.title}: ${g.average ?? '—'}/20`).join('\n');
      const avgs = titled.map((g) => g.average).filter((a): a is number => a !== null);
      const general = avgs.length
        ? (avgs.reduce((s, a) => s + a, 0) / avgs.length).toFixed(2)
        : '—';
      return t(
        `هاذي نتائجك المنشورة:\n${lines}\nالمعدل العام متاعك: ${general}/20`,
        `نتائجك المنشورة:\n${lines}\nالمعدل العام: ${general}/20`,
        `Tes notes publiées :\n${lines}\nMoyenne générale : ${general}/20`,
      );
    }

    case 'ftouri': {
      const snap = await adminDb.collection('ftouri_balances').doc(actor.uid).get();
      const balance = snap.exists ? ((snap.data()!.balance as number) ?? 0) : 0;
      return t(
        `رصيد Ftouri متاعك: ${balance} tickets. (5 tickets = 1 DT للطالب — تنجم تشري pack من شاشة Ftouri.)`,
        `رصيد Ftouri الخاص بك: ${balance} تذكرة. (5 تذاكر = 1 دينار للطالب — يمكنك شراء حزمة من شاشة Ftouri.)`,
        `Ton solde Ftouri : ${balance} tickets. (5 tickets = 1 DT pour un étudiant — tu peux acheter un pack depuis l'écran Ftouri.)`,
      );
    }

    case 'presence': {
      if (actor.role !== 'student') {
        return t('الحضور خاص بالطلبة.', 'الحضور خاص بالطلبة.', 'La présence concerne les étudiants.');
      }
      const snap = await adminDb
        .collection('attendance_records')
        .where('studentId', '==', actor.uid)
        .limit(500)
        .get();
      // One record per occurrence; the latest wins (professor corrections).
      const byOccurrence = new Map<string, FirebaseFirestore.DocumentData>();
      for (const doc of snap.docs) {
        const r = doc.data();
        if (r.status !== 'present' && r.status !== 'absent') continue;
        const key = `${r.timetableEntryId}_${r.sessionDate}`;
        const ms = Number(r.markedAtMs ?? r.scannedAtMs ?? 0);
        const existing = byOccurrence.get(key);
        if (!existing || ms >= Number(existing.markedAtMs ?? existing.scannedAtMs ?? 0)) {
          byOccurrence.set(key, r);
        }
      }
      const records = [...byOccurrence.values()];
      const present = records.filter((r) => r.status === 'present').length;
      const absent = records.filter((r) => r.status === 'absent').length;
      if (present + absent === 0) {
        return t(
          'مازال ما عندكش حصص مسجّلة في الحضور.',
          'لا توجد حصص مسجلة في حضورك بعد.',
          "Aucune séance enregistrée dans ta présence pour le moment.",
        );
      }
      const rate = Math.round((present / (present + absent)) * 100);
      return t(
        `حضورك: ${present} حاضر و ${absent} غائب من ${present + absent} حصة — نسبة الحضور ${rate}%.`,
        `حضورك: ${present} حاضر و${absent} غائب من ${present + absent} حصة — نسبة الحضور ${rate}%.`,
        `Ta présence : ${present} présent(s) et ${absent} absent(s) sur ${present + absent} séances — taux de présence ${rate}%.`,
      );
    }

    case 'announcements': {
      const snap = await adminDb
        .collection('announcements')
        .where('published', '==', true)
        .orderBy('createdAt', 'desc')
        .limit(20)
        .get();
      const list = snap.docs
        .map((d) => d.data())
        .filter((a) => {
          if (a.targetScope === 'all') return true;
          if (a.targetScope === 'department')
            return actor.departmentId != null && ((a.targetIds as string[]) ?? []).includes(actor.departmentId);
          if (a.targetScope === 'group')
            return actor.groupId != null && ((a.targetIds as string[]) ?? []).includes(actor.groupId);
          return false;
        })
        .slice(0, 5);
      if (list.length === 0)
        return t('ما فماش إعلانات جديدة.', 'لا توجد إعلانات جديدة.', 'Aucune nouvelle annonce.');
      const lines = list
        .map((a) => `• ${lang === 'fr' ? a.titleFr : (a.titleAr ?? a.titleFr)}`)
        .join('\n');
      return t(`آخر الإعلانات:\n${lines}`, `آخر الإعلانات:\n${lines}`, `Dernières annonces :\n${lines}`);
    }
  }
}

// ---------------------------------------------------------------------------
// Course grounding: pick the relevant pages, cap the context
// ---------------------------------------------------------------------------

const STOPWORDS = new Set([
  'شنوة', 'شنو', 'كيفاش', 'علاش', 'وقتاش', 'هذا', 'هذي', 'الدرس', 'اشرح', 'فسر', 'فسّر',
  'تلخيص', 'ملخص', 'لخص', 'لخّص', 'شرح', 'تفسير',
  'the', 'what', 'how', 'why', 'when', 'does', 'explain', 'cours', 'course',
  'dans', 'avec', 'pour', 'quel', 'quelle', 'est', 'sont', 'une', 'des', 'les', 'sur',
  // Arabizi / meta request words (« a3mli tal5is », « faserli »): these ask
  // FOR a summary/explanation, they are not concepts to look up in the PDF.
  'a3mli', 'a3mel', 'a3ml', 'tal5is', 'tal5iss', 'talkhis', 'tel5is', 'faserli',
  'fasarli', 'fassirli', 'faser', 'fassir', 'chra7li', 'echra7li', 'char7li',
  'résumé', 'resume', 'summarize', 'summary', 'synthèse', 'synthese',
  'explique', 'expliquer', 'dars', 'darss', 'pdf',
]);

/**
 * Course-context meta requests: « a3mli tal5is » (summarize) and
 * « faserli » (explain) are core course requests, in Arabizi, Arabic,
 * French or English. They must never hit the outside-course guard.
 */
type CourseMetaIntent = 'summary' | 'explain';

function detectCourseMetaIntent(question: string): CourseMetaIntent | null {
  const m = question.toLowerCase().replace(/[’‘`´]/g, "'");
  if (
    /tal5is|talkhis|tel5is|تلخيص|ملخص|لخّص|لخص|شنوة فيه|محتوى الدرس/.test(m) ||
    /(^|\s)(résumé|resume|summarize|summary|synthèse|synthese)(\s|$|[؟?!.])/.test(m)
  ) {
    return 'summary';
  }
  if (
    /faser|fassir|fasir|chra7|echra7|char7|اشرح|فسّر|فسر|تفسير|explique|expliquer|explain/.test(m) ||
    /(^|\s)شرح(\s|$)/.test(m)
  ) {
    return 'explain';
  }
  return null;
}

/** A refusal in any language is re-expressed in the selected language. */
function normalizeRefusal(answer: string, lang: Lang): string {
  const clean = answer.trim().replace(/[.!؟?]+$/u, '').trim();
  const variants = Object.values(NOT_IN_COURSE).map((v) =>
    v.replace(/[.!؟?]+$/u, '').trim(),
  );
  return variants.includes(clean) ? NOT_IN_COURSE[lang] : answer;
}

function questionTokens(question: string): string[] {
  return [
    ...new Set(
      question
        .toLowerCase()
        .split(/[^\p{L}\p{N}]+/u)
        .filter((w) => w.length >= 3 && !STOPWORDS.has(w)),
    ),
  ];
}

/** Token match tolerant to FR/EN spelling variants (algorithme/algorithm). */
function foldAccents(text: string): string {
  return text.normalize('NFD').replace(/[\u0300-\u036f]/g, '');
}

function tokenMatches(token: string, pageTextLower: string): boolean {
  const foldedToken = foldAccents(token);
  const foldedPage = foldAccents(pageTextLower);
  if (foldedPage.includes(foldedToken)) return true;
  if (foldedToken.length >= 6) return foldedPage.includes(foldedToken.slice(0, 5));
  return false;
}

function selectPages(
  question: string,
  pages: CoursPageText[],
): { selected: CoursPageText[]; matched: boolean } {
  const tokens = questionTokens(question);
  const scored = pages
    .map((p) => {
      const lower = p.text.toLowerCase();
      const score = tokens.reduce((s, tok) => s + (tokenMatches(tok, lower) ? 1 : 0), 0);
      return { p, score };
    })
    .sort((a, b) => b.score - a.score || a.p.page - b.p.page);
  const matched = scored.length > 0 && scored[0].score > 0;

  const selected: CoursPageText[] = [];
  let chars = 0;
  // Best-scoring pages first; when nothing matches (e.g. an Arabic
  // question about a French PDF) fall back to the opening pages so the
  // model can still ground — or refuse — from real course text.
  const pool = matched ? scored.filter((s) => s.score > 0).map((s) => s.p) : pages.slice(0, 4);
  for (const p of pool) {
    if (selected.length > 0 && chars + p.text.length > MAX_CONTEXT_CHARS) continue;
    const text = p.text.slice(0, MAX_CONTEXT_CHARS - chars);
    selected.push({ ...p, text });
    chars += text.length;
    if (chars >= MAX_CONTEXT_CHARS) break;
  }
  selected.sort((a, b) => a.page - b.page);
  return { selected, matched };
}

/**
 * Context for a summary (or a topic-less « faserli »): every page is
 * represented, each page getting a proportional share of the cap, so the
 * model can summarize/explain the whole course with page citations.
 */
function selectSpreadPages(pages: CoursPageText[]): CoursPageText[] {
  const total = pages.reduce((sum, p) => sum + p.text.length, 0);
  if (total <= MAX_CONTEXT_CHARS) return [...pages].sort((a, b) => a.page - b.page);
  return pages
    .map((p) => ({
      ...p,
      text: p.text.slice(
        0,
        Math.max(400, Math.floor((p.text.length / total) * MAX_CONTEXT_CHARS)),
      ),
    }))
    .sort((a, b) => a.page - b.page);
}

function normalizeQuestion(q: string): string {
  return q.toLowerCase().replace(/\s+/g, ' ').replace(/[؟?!.،,;:]+$/u, '').trim();
}

function cacheKey(
  question: string,
  pdfId: string | undefined,
  courseId: string | undefined,
  lang: Lang,
  intentKey: string,
): string {
  return createHash('sha256')
    .update(`${normalizeQuestion(question)}|${pdfId ?? ''}|${courseId ?? ''}|${lang}|${intentKey}`)
    .digest('hex');
}


// ---------------------------------------------------------------------------
// AI compagnon complet: persona, general/support answers, briefing,
// smart intents. The companion is a psychological + study companion, NOT
// limited to app data:
//   - course-topic questions (pdfId/courseId context, or a topic found in
//     the student's course PDFs) are answered ONLY from the professor PDF
//     with [صفحة N] citations (existing flow below);
//   - every other topic is explained generally, labelled
//     «شرح عام، موش من الدرس» (localized) — never refused;
//   - support/stress gets a warm, supportive answer (never a diagnosis,
//     never therapy); crisis phrases get a local safe template;
//   - data questions stay local (no quota); general + support + course
//     explanations + announcement summaries share the same daily Gemini
//     cap, cache is always checked before the cap.
// ---------------------------------------------------------------------------

const GENERAL_LABEL: Record<Lang, string> = {
  tn: 'شرح عام، موش من الدرس',
  ar: 'شرح عام، ليس من الدرس',
  fr: "Explication générale, pas du cours",
};

function langRuleFor(lang: Lang): string {
  return lang === 'fr'
    ? 'Réponds UNIQUEMENT en français simple, même si la question est en arabe ou en arabizi.'
    : lang === 'ar'
      ? 'أجب بالعربية الفصحى بحروف عربية فقط، بكلام بسيط ومفهوم، حتى لو كان السؤال بالفرنسية أو بالأرابيزي.'
      : 'جاوب كان بالدارجة التونسية بحروف عربية، بكلام بسيط ومفهوم، حتى كان السؤال بالفرنسية ولا بالأرابيزي. ما تجاوبش بالفرنسية.';
}

function limitMessage(lang: Lang): string {
  const t = (tn: string, ar: string, fr: string) =>
    lang === 'fr' ? fr : lang === 'ar' ? ar : tn;
  return t(
    `وفّيت ${DAILY_GEMINI_CAP} تفسيرات بالـ AI لليوم، والحد يتجدّد بعد نص الليل بتوقيت تونس. أما الأسئلة على بياناتك (جدولك، نتائجك، الـ DS، حضورك، القاعات الفارغة) والأسئلة اللي تجاوبت قبل مازالت تخدم عادي بلا حد.`,
    `لقد استعملت ${DAILY_GEMINI_CAP} تفسيرات بالذكاء الاصطناعي اليوم، ويتجدد الحد بعد منتصف الليل بتوقيت تونس. أما الأسئلة عن بياناتك (جدولك، نتائجك، الـ DS، حضورك، القاعات الفارغة) والأسئلة المجاب عنها سابقا فما زالت تعمل عادي دون حد.`,
    `Tu as utilisé tes ${DAILY_GEMINI_CAP} explications IA du jour ; la limite se renouvelle après minuit, heure de Tunis. Les questions sur tes données (emploi du temps, notes, DS, présence, salles libres) et celles déjà répondues marchent toujours, sans limite.`,
  );
}

/** Shared daily cap: course + general + support + announcement summaries. */
async function dailyCapReached(actor: AuthenticatedActor): Promise<boolean> {
  if (actor.role !== 'student') return false;
  const usage = await adminDb
    .collection('ai_usage')
    .doc(`${actor.uid}_${tunisToday()}`)
    .get();
  const count = usage.exists ? Number(usage.data()!.count ?? 0) : 0;
  return count >= DAILY_GEMINI_CAP;
}

async function recordGeminiUsage(actor: AuthenticatedActor): Promise<void> {
  await adminDb
    .collection('ai_usage')
    .doc(`${actor.uid}_${tunisToday()}`)
    .set(
      {
        uid: actor.uid,
        date: tunisToday(),
        count: FieldValue.increment(1),
        updatedAt: new Date().toISOString(),
      },
      { merge: true },
    );
}

interface GeminiAnswer {
  answer: string;
  source: 'general' | 'support' | 'cache' | 'limit' | 'error';
  label?: string;
}

/**
 * Cache → cap → Gemini → count + cache, shared by general explanations,
 * support answers and announcement summaries. The prompt must contain no
 * personal data: cached answers are shared between students.
 */
async function geminiCachedAnswer(
  actor: AuthenticatedActor,
  lang: Lang,
  opts: {
    intent: 'general' | 'support' | 'announcement';
    cacheParts: string;
    prompt: string;
    prefixLabel?: boolean;
    maxTokens?: number;
  },
): Promise<GeminiAnswer> {
  const key = createHash('sha256')
    .update(`${opts.intent}|${opts.cacheParts}|${lang}`)
    .digest('hex');
  const cacheRef = adminDb.collection('ai_cache').doc(key);
  const cached = await cacheRef.get();
  if (cached.exists) {
    return {
      answer: String(cached.data()!.answer ?? ''),
      source: 'cache',
      ...(opts.prefixLabel ? { label: GENERAL_LABEL[lang] } : {}),
    };
  }
  if (await dailyCapReached(actor)) {
    return { answer: limitMessage(lang), source: 'limit' };
  }
  const gem = await askGemini(opts.prompt, opts.maxTokens ?? 700);
  if (!gem.ok) return { answer: AI_RESTING[lang], source: 'error' };
  const answer = opts.prefixLabel
    ? `«${GENERAL_LABEL[lang]}»\n${gem.text}`
    : gem.text;
  await recordGeminiUsage(actor);
  await cacheRef.set({
    question: opts.cacheParts.slice(0, 500),
    pdfId: null,
    courseId: null,
    language: lang,
    intent: opts.intent,
    answer,
    page: null,
    pdfTitle: null,
    createdAt: new Date().toISOString(),
  });
  return {
    answer,
    source: opts.intent === 'support' ? 'support' : 'general',
    ...(opts.prefixLabel ? { label: GENERAL_LABEL[lang] } : {}),
  };
}

async function generalAnswer(
  actor: AuthenticatedActor,
  question: string,
  lang: Lang,
): Promise<GeminiAnswer> {
  const prompt = [
    "Tu es le compagnon d'étude de Mon Campus : un compagnon bienveillant, psychologique et pédagogique pour un étudiant tunisien. Pas de salutation ni d'introduction : réponds directement.",
    langRuleFor(lang),
    "RÈGLES :",
    "- Explique le sujet de façon générale, simple et claire, avec un petit exemple si possible. Tu n'es pas limité aux données de l'application.",
    "- Ne prétends jamais que cette explication vient du cours du professeur : c'est une explication générale.",
    "- N'écris pas un DS, un examen ou un devoir à la place de l'étudiant : explique et guide-le pour qu'il le fasse lui-même.",
    "- Pour un sujet médical ou juridique, reste général et conseille de voir un professionnel.",
    '- Sois bref : quelques phrases, un ton chaleureux et encourageant.',
    '',
    `QUESTION : ${question}`,
  ].join('\n');
  return geminiCachedAnswer(actor, lang, {
    intent: 'general',
    cacheParts: normalizeQuestion(question),
    prompt,
    prefixLabel: true,
  });
}

const SUPPORT_FALLBACK: Record<Lang, string> = {
  tn: 'نسمع فيك، والتعب والضغط حاجة عادية عند الطلبة، ما انتش وحدك. جرّب تقسّم خدمتك لحاجات صغار، خوذ نفس عميق، اشرب ماء، وارتاح شوية قبل ما تكمّل. كان الإحساس هذا يطوّل ويأثّر عليك برشا، احكي مع شخص تثق فيه ولا مع مختص — طلب المساعدة قوة موش ضعف. أنا هنا نعاونك تنظّم مراجعتك خطوة بخطوة.',
  ar: 'أسمعك، والتعب والضغط أمر عادي عند الطلبة، لست وحدك. جرّب تقسيم عملك إلى مهام صغيرة، خذ نفسا عميقا، اشرب ماء، واسترح قليلا قبل أن تكمل. إذا طال هذا الإحساس وأثّر عليك كثيرا، تحدث مع شخص تثق به أو مع مختص — طلب المساعدة قوة لا ضعف. أنا هنا لمساعدتك على تنظيم مراجعتك خطوة بخطوة.',
  fr: "Je t'entends, la fatigue et la pression sont normales chez les étudiants, tu n'es pas seul. Essaie de découper ton travail en petites tâches, respire profondément, bois de l'eau et repose-toi un peu avant de continuer. Si ce sentiment dure et te pèse beaucoup, parle à une personne de confiance ou à un professionnel — demander de l'aide est une force, pas une faiblesse. Je suis là pour t'aider à organiser tes révisions pas à pas.",
};

async function supportAnswer(
  actor: AuthenticatedActor,
  question: string,
  lang: Lang,
): Promise<GeminiAnswer> {
  const prompt = [
    "Tu es le compagnon psychologique et d'étude de Mon Campus pour un étudiant tunisien. Pas de salutation formelle : réponds directement, avec chaleur.",
    langRuleFor(lang),
    'RÈGLES :',
    "- Écoute et valide ce que ressent l'étudiant, sans minimiser. Ton doux, encourageant, jamais moralisateur.",
    "- Tu n'es pas thérapeute : aucun diagnostic, aucune étiquette médicale, pas de traitement.",
    '- Propose 2 ou 3 petits pas concrets et réalistes (pause, respiration, découper le travail, sommeil, parler à quelqu\'un).',
    "- Si le mal-être semble durer, encourage gentiment à parler à une personne de confiance ou à un professionnel.",
    '- Bref : un court paragraphe, éventuellement 2-3 puces.',
    '',
    `MESSAGE DE L'ÉTUDIANT : ${question}`,
  ].join('\n');
  const out = await geminiCachedAnswer(actor, lang, {
    intent: 'support',
    cacheParts: normalizeQuestion(question),
    prompt,
  });
  // A resting AI — or a reached daily cap — must never leave a stressed
  // student without support: the local template answers instead (no
  // Gemini call, so the cap is still honoured).
  if (out.source === 'error' || out.source === 'limit') {
    return { answer: SUPPORT_FALLBACK[lang], source: 'support' };
  }
  return out;
}

// Crisis / self-harm: local template only, never Gemini, never counted.
const CRISIS: Record<Lang, string> = {
  tn: 'نسمع فيك، وحياتك عندها قيمة كبيرة. اللي تحسّ بيه توّا صعيب، أما ما لازمكش تواجهو وحدك. بالله عليك احكي توّا مع شخص تثق فيه — صاحب، واحد من العائلة، ولا أستاذ — وقولّو شنوة تحسّ. كان تحسّ روحك في خطر مباشر، اتصل بالـ SAMU على 190 ولا بالشرطة على 197، ولا امشي لأقرب استعجالي. أنا هنا معاك، ونحبك تبقى في أمان.',
  ar: 'أسمعك، وحياتك لها قيمة كبيرة. ما تشعر به الآن صعب، لكن لا يجب أن تواجهه وحدك. من فضلك تحدث الآن مع شخص تثق به — صديق، أحد أفراد العائلة، أو أستاذ — وأخبره بما تشعر به. إذا شعرت أنك في خطر مباشر، اتصل بالإسعاف SAMU على 190 أو بالشرطة على 197، أو اذهب إلى أقرب قسم استعجالي. أنا هنا معك، وأريدك أن تبقى في أمان.',
  fr: "Je t'entends, et ta vie a une grande valeur. Ce que tu ressens maintenant est difficile, mais tu ne dois pas l'affronter seul. S'il te plaît, parle maintenant à une personne de confiance — un ami, un membre de ta famille ou un professeur — et dis-lui ce que tu ressens. Si tu te sens en danger immédiat, appelle le SAMU au 190 ou la police au 197, ou va aux urgences les plus proches. Je suis là avec toi, et je veux que tu restes en sécurité.",
};

const CHEATING: Record<Lang, string> = {
  tn: 'ما نجمش نعمل الـ DS ولا الامتحان في بلاصتك، ولا نعاونك تغش — هذي تضرّك انت قبل كل شيء. أما نجم نفسّرلك الدرس، نعملو تمارين مع بعضنا، ونحضّرو خطة مراجعة باش تدخل وانت واثق. شنوة الجزء اللي صعيب عليك؟',
  ar: 'لا أستطيع إنجاز الـ DS أو الامتحان مكانك، ولا مساعدتك على الغش — هذا يضرّك أنت قبل كل شيء. لكن أستطيع أن أشرح لك الدرس، ونحلّ تمارين معا، ونحضّر خطة مراجعة لتدخل واثقا. ما الجزء الصعب عليك؟',
  fr: "Je ne peux pas faire le DS ou l'examen à ta place, ni t'aider à tricher — ça te nuirait avant tout. Par contre, je peux t'expliquer le cours, faire des exercices avec toi et préparer un plan de révision pour que tu entres confiant. Quelle partie te semble difficile ?",
};

function detectCrisis(question: string): boolean {
  const m = question.toLowerCase();
  return /ننتحر|انتحار|نقتل روحي|نحب نموت|نتمنى نموت|ما عادش نحب نعيش|معادش نحب نعيش|نأذي روحي|نضر روحي|ننهي حياتي|suicide|me tuer|en finir avec la vie|me faire du mal|nent7er|n9tel rouhi|ma3adech n7eb n3ich|n7eb nmout|self.?harm|kill myself/.test(m);
}

function detectCheating(question: string): boolean {
  const m = question.toLowerCase().replace(/[’‘`´]/g, "'");
  return /في بلاصتي|اعملي (ال)?(ds|فرض|امتحان|examen|devoir)|حلّلي (ال)?(ds|فرض|امتحان)|حليلي|نغش|الغش|غشّشني|a3mli (el )?(ds|examen|devoir)|a3mel el ds fi blassti|fais (mon|le) (ds|devoir|examen) à ma place|réponds à ma place|tricher|triche|cheat/.test(m);
}

function detectSupport(question: string): boolean {
  const m = question.toLowerCase();
  return /تعبت|تعبان|قلق|قلقان|ضغط|مضغوط|نفسيتي|محبط|إحباط|خايف|نخاف|وحدي|نبكي|بكيت|ما نجمش نركز|منجمش نركز|فقدت الحماس|ما عنديش طاقة|stress|anxieux|anxiété|déprim|triste|fatigué|épuisé|découragé|je n'arrive pas à me concentrer|ta3ebt|ta3ban|9ala9|9al9an|da8t|mad8out|nafsiyti|mo7bat|5ayef|wa7di|nebki/.test(m);
}

// ---------------------------------------------------------------------------
// Shared real-data helpers (briefing + smart intents)
// ---------------------------------------------------------------------------

function addDaysStr(dateStr: string, days: number): string {
  const d = new Date(`${dateStr}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

function diffDays(from: string, to: string): number {
  return Math.round(
    (Date.parse(`${to}T12:00:00Z`) - Date.parse(`${from}T12:00:00Z`)) / 86_400_000,
  );
}

function weekdayOf(dateStr: string): number {
  const js = new Date(`${dateStr}T12:00:00Z`).getUTCDay();
  return js === 0 ? 7 : js;
}

function tunisNowMinutes(): number {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: CAMPUS_TIMEZONE,
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  }).formatToParts(new Date());
  const h = Number(parts.find((p) => p.type === 'hour')?.value ?? 0) % 24;
  const min = Number(parts.find((p) => p.type === 'minute')?.value ?? 0);
  return h * 60 + min;
}

interface NearestExam {
  id: string;
  courseId: string;
  courseNameFr: string;
  courseNameAr: string;
  date: string;
  startMinute: number;
  roomLabel: string;
  daysLeft: number;
}

async function nearestExamFor(actor: AuthenticatedActor): Promise<NearestExam | null> {
  let q: FirebaseFirestore.Query = adminDb
    .collection('exams')
    .where('isActive', '==', true);
  if (actor.role === 'student' && actor.groupId) q = q.where('groupId', '==', actor.groupId);
  else if (actor.role === 'professor') q = q.where('professorId', '==', actor.uid);
  else return null;
  const snap = await q.limit(100).get();
  const today = tunisToday();
  const upcoming = snap.docs
    .map((d) => ({ id: d.id, ...(d.data() as any) }))
    .filter((e) => String(e.date) >= today)
    .sort((a, b) => String(a.date).localeCompare(String(b.date)) || a.startMinute - b.startMinute);
  const e = upcoming[0];
  if (!e) return null;
  return {
    id: e.id,
    courseId: String(e.courseId ?? ''),
    courseNameFr: String(e.courseTitleFr ?? e.courseCode ?? ''),
    courseNameAr: String(e.courseTitleAr ?? e.courseTitleFr ?? e.courseCode ?? ''),
    date: String(e.date),
    startMinute: Number(e.startMinute ?? 0),
    roomLabel: String(e.roomLabel ?? ''),
    daysLeft: diffDays(today, String(e.date)),
  };
}

interface AbsenceAlert {
  courseName: string;
  absent: number;
  present: number;
  rate: number;
}

/** Per-course presence, same rules as GET /attendance/mine (closed only). */
async function absenceAlertsFor(
  actor: AuthenticatedActor,
  lang: Lang,
): Promise<{ alerts: AbsenceAlert[]; present: number; absent: number }> {
  const snap = await adminDb
    .collection('attendance_records')
    .where('studentId', '==', actor.uid)
    .limit(1000)
    .get();
  const byOccurrence = new Map<string, FirebaseFirestore.DocumentData>();
  for (const doc of snap.docs) {
    const r = doc.data();
    if (r.status !== 'present' && r.status !== 'absent') continue;
    const key = `${r.timetableEntryId}_${r.sessionDate}`;
    const ms = Number(r.markedAtMs ?? r.scannedAtMs ?? 0);
    const existing = byOccurrence.get(key);
    if (!existing || ms >= Number(existing.markedAtMs ?? existing.scannedAtMs ?? 0)) {
      byOccurrence.set(key, r);
    }
  }
  const records = [...byOccurrence.values()];
  const sessionIds = [...new Set(records.map((r) => String(r.sessionId)))];
  const sessionsById = new Map<string, FirebaseFirestore.DocumentData>();
  for (let i = 0; i < sessionIds.length; i += 100) {
    const refs = sessionIds
      .slice(i, i + 100)
      .map((id) => adminDb.collection('attendance_sessions').doc(id));
    for (const s of await adminDb.getAll(...refs)) {
      if (s.exists) sessionsById.set(s.id, s.data()!);
    }
  }
  const byCourse = new Map<string, { name: string; present: number; absent: number }>();
  let present = 0;
  let absent = 0;
  for (const r of records) {
    const session = sessionsById.get(String(r.sessionId));
    if (session && session.status !== 'closed') continue;
    const courseId = String(r.courseId ?? r.courseCode ?? '');
    const name =
      lang === 'fr'
        ? String(session?.courseTitleFr ?? r.courseCode ?? courseId)
        : String(session?.courseTitleAr ?? session?.courseTitleFr ?? r.courseCode ?? courseId);
    const entry = byCourse.get(courseId) ?? { name, present: 0, absent: 0 };
    if (r.status === 'present') {
      entry.present += 1;
      present += 1;
    } else {
      entry.absent += 1;
      absent += 1;
    }
    byCourse.set(courseId, entry);
  }
  const alerts: AbsenceAlert[] = [...byCourse.values()]
    .map((c) => ({
      courseName: c.name,
      absent: c.absent,
      present: c.present,
      rate: c.present + c.absent > 0 ? Math.round((c.present / (c.present + c.absent)) * 100) : 100,
    }))
    .filter((c) => c.absent >= 2 || c.rate < 70)
    .sort((a, b) => b.absent - a.absent || a.rate - b.rate);
  return { alerts, present, absent };
}

interface FreeRoom {
  roomName: string;
  freeUntil: string;
}

/** Rooms free right now (Africa/Tunis), cancellations honoured. */
async function freeRoomsNow(): Promise<FreeRoom[]> {
  const today = tunisToday();
  const nowMin = tunisNowMinutes();
  const [roomsSnap, entriesSnap, cancSnap] = await Promise.all([
    adminDb.collection('rooms').where('isActive', '==', true).get(),
    adminDb
      .collection('timetable_entries')
      .where('isActive', '==', true)
      .where('dayOfWeek', '==', weekdayOf(today))
      .get(),
    adminDb
      .collection('class_cancellations')
      .where('occurrenceDate', '==', today)
      .where('isActive', '==', true)
      .get(),
  ]);
  const cancelled = new Set(cancSnap.docs.map((d) => String(d.data().timetableEntryId)));
  const busyUntil = new Map<string, number>();
  const nextStart = new Map<string, number>();
  for (const doc of entriesSnap.docs) {
    if (cancelled.has(doc.id)) continue;
    const e = doc.data();
    const code = String(e.roomLabel ?? '').trim().toLowerCase();
    if (!code) continue;
    const start = Number(e.startMinute ?? 0);
    const end = Number(e.endMinute ?? 0);
    if (start <= nowMin && nowMin < end) busyUntil.set(code, end);
    if (start > nowMin) {
      const cur = nextStart.get(code);
      if (cur === undefined || start < cur) nextStart.set(code, start);
    }
  }
  return roomsSnap.docs
    .map((d) => String(d.data().code ?? d.id))
    .filter((code) => !busyUntil.has(code.trim().toLowerCase()))
    .sort((a, b) => a.localeCompare(b))
    .slice(0, 10)
    .map((code) => {
      const next = nextStart.get(code.trim().toLowerCase());
      return {
        roomName: code,
        freeUntil: next !== undefined ? fmtMinutes(next) : nowMin < 18 * 60 ? '18:00' : '23:59',
      };
    });
}

interface ClubSuggestion {
  clubId: string;
  name: string;
  reason: string;
  latestPublicationTitle: string | null;
}

/**
 * Suggest a club the student has not joined: category/interest match with
 * his group (SI/INFO… → tech), recent publication and member count break
 * ties.
 */
async function clubSuggestionFor(
  actor: AuthenticatedActor,
  lang: Lang,
): Promise<ClubSuggestion | null> {
  const [clubsSnap, membershipsSnap, pubsSnap] = await Promise.all([
    adminDb.collection('clubs').get(),
    adminDb.collection('club_memberships').where('userId', '==', actor.uid).get(),
    adminDb.collection('club_publications').get(),
  ]);
  const myClubIds = new Set(membershipsSnap.docs.map((d) => String(d.data().clubId)));
  if (actor.clubId) myClubIds.add(actor.clubId);

  let groupHint = '';
  if (actor.groupId) {
    const g = await adminDb.collection('groups').doc(actor.groupId).get();
    if (g.exists) {
      const gd = g.data()!;
      groupHint = `${gd.code ?? ''} ${gd.nameFr ?? ''} ${gd.nameAr ?? ''}`.toLowerCase();
    }
  }
  const techGroup = /si|info|gl|rt|se|informatique|computer/.test(groupHint);

  const latestPub = new Map<string, { title: string; createdAt: string }>();
  for (const doc of pubsSnap.docs) {
    const p = doc.data();
    const clubId = String(p.clubId ?? '');
    const createdAt =
      typeof p.createdAt === 'string'
        ? p.createdAt
        : (p.createdAt?.toDate?.()?.toISOString() ?? '');
    const cur = latestPub.get(clubId);
    if (!cur || createdAt > cur.createdAt) {
      latestPub.set(clubId, { title: String(p.title ?? ''), createdAt });
    }
  }

  const candidates = clubsSnap.docs
    .filter((d) => d.data().isActive !== false && !myClubIds.has(d.id))
    .map((d) => {
      const c = d.data();
      const text = `${c.nameFr ?? ''} ${c.nameAr ?? ''} ${c.descriptionFr ?? ''} ${c.shortDescription ?? ''}`.toLowerCase();
      let score = 0;
      if (techGroup && c.category === 'tech') score += 3;
      if (techGroup && /robot|ia\b|intelligence|acm|programm|code|tech|informatique/.test(text)) score += 2;
      const pub = latestPub.get(d.id);
      if (pub) score += 1;
      return { id: d.id, data: c, score, pub };
    })
    .sort((a, b) => b.score - a.score);
  const best = candidates[0];
  if (!best) return null;

  const t = (tn: string, ar: string, fr: string) =>
    lang === 'fr' ? fr : lang === 'ar' ? ar : tn;
  const category = String(best.data.category ?? 'autre');
  const reason = techGroup && (category === 'tech' || best.score >= 2)
    ? t(
        'قريب من اختصاصك في الإعلامية، وينجم يعاونك تطوّر مهاراتك وتتعرّف على طلبة كيفك.',
        'قريب من اختصاصك في الإعلامية، ويمكن أن يساعدك على تطوير مهاراتك والتعرف على طلبة مثلك.',
        "Proche de ta filière informatique, il peut t'aider à développer tes compétences et rencontrer des étudiants comme toi.",
      )
    : t(
        'نادي نشيط في الكلية، فرصة باش تتعرّف على طلبة جدد وتطوّر روحك خارج القراية.',
        'نادي نشيط في الكلية، فرصة للتعرف على طلبة جدد وتطوير نفسك خارج الدراسة.',
        "Un club actif de la faculté, une occasion de rencontrer de nouveaux étudiants et de t'épanouir hors des cours.",
      );
  return {
    clubId: best.id,
    name: lang === 'fr' ? String(best.data.nameFr ?? '') : String(best.data.nameAr ?? best.data.nameFr ?? ''),
    reason,
    latestPublicationTitle: best.pub?.title || null,
  };
}

const REVISION_LABELS: Record<Lang, string[]> = {
  tn: [
    'مراجعة الدروس الأولى + أمثلة من الـ PDF',
    'تمارين تطبيقية على الأجزاء الصعبة',
    'مراجعة الأخطاء الشائعة + تلخيص في ورقة',
    'محاكاة DS بوقت محدد كيما الامتحان',
    'إعادة أهم النقاط + أسئلة سريعة',
  ],
  ar: [
    'مراجعة الدروس الأولى + أمثلة من الملف',
    'تمارين تطبيقية على الأجزاء الصعبة',
    'مراجعة الأخطاء الشائعة + تلخيص في ورقة',
    'محاكاة DS بوقت محدد مثل الامتحان',
    'إعادة أهم النقاط + أسئلة سريعة',
  ],
  fr: [
    'Revoir les premiers chapitres + exemples du PDF',
    'Exercices appliqués sur les parties difficiles',
    'Revoir les erreurs fréquentes + fiche résumé',
    'Simulation de DS en temps limité, comme l\'examen',
    'Reprendre les points clés + questions rapides',
  ],
};

const REVISION_LAST_DAY: Record<Lang, string> = {
  tn: 'مراجعة خفيفة للملخص + نوم بكري، غدوة الـ DS',
  ar: 'مراجعة خفيفة للملخص + نوم مبكر، غدا الـ DS',
  fr: 'Révision légère de la fiche + coucher tôt, DS demain',
};

function revisionPlanFor(
  exam: NearestExam | null,
  lang: Lang,
): { date: string; label: string; courseName: string }[] {
  if (!exam) return [];
  const courseName = lang === 'fr' ? exam.courseNameFr : exam.courseNameAr;
  const today = tunisToday();
  if (exam.daysLeft <= 0) {
    return [{ date: today, label: REVISION_LAST_DAY[lang], courseName }];
  }
  const count = Math.min(exam.daysLeft, 7);
  const start = addDaysStr(exam.date, -count);
  const plan: { date: string; label: string; courseName: string }[] = [];
  for (let i = 0; i < count; i++) {
    const date = addDaysStr(start, i);
    const isLast = i === count - 1;
    plan.push({
      date,
      label: isLast
        ? REVISION_LAST_DAY[lang]
        : REVISION_LABELS[lang][i % REVISION_LABELS[lang].length],
      courseName,
    });
  }
  return plan;
}

async function visibleAnnouncements(
  actor: AuthenticatedActor,
  limit = 20,
): Promise<{ id: string; data: FirebaseFirestore.DocumentData }[]> {
  const snap = await adminDb
    .collection('announcements')
    .where('published', '==', true)
    .orderBy('createdAt', 'desc')
    .limit(50)
    .get();
  return snap.docs
    .map((d) => ({ id: d.id, data: d.data() }))
    .filter(({ data: a }) => {
      if (actor.role === 'admin') return true;
      if (a.targetScope === 'all') return true;
      if (a.targetScope === 'department')
        return actor.departmentId != null && ((a.targetIds as string[]) ?? []).includes(actor.departmentId);
      if (a.targetScope === 'group')
        return actor.groupId != null && ((a.targetIds as string[]) ?? []).includes(actor.groupId);
      return false;
    })
    .slice(0, limit);
}

async function announcementSummaryFor(
  actor: AuthenticatedActor,
  ann: { id: string; data: FirebaseFirestore.DocumentData },
  lang: Lang,
): Promise<GeminiAnswer> {
  const title = lang === 'fr' ? String(ann.data.titleFr ?? '') : String(ann.data.titleAr ?? ann.data.titleFr ?? '');
  const body = lang === 'fr' ? String(ann.data.bodyFr ?? '') : String(ann.data.bodyAr ?? ann.data.bodyFr ?? '');
  const contentHash = createHash('sha256').update(`${title}|${body}`).digest('hex').slice(0, 16);
  const prompt = [
    "Tu résumes une annonce universitaire pour un étudiant. Pas de salutation : le résumé directement.",
    langRuleFor(lang),
    'RÈGLES :',
    "- Résume uniquement à partir du texte de l'annonce, sans rien inventer.",
    '- 2 ou 3 puces courtes : quoi, quand, et ce que l\'étudiant doit faire (si c\'est dit).',
    '',
    `ANNONCE : ${title}\n${body}`,
  ].join('\n');
  return geminiCachedAnswer(actor, lang, {
    intent: 'announcement',
    cacheParts: `${ann.id}|${contentHash}`,
    prompt,
    maxTokens: 400,
  });
}

/**
 * No pdfId/courseId context: is this topic in one of the student's course
 * PDFs? Returns the best-matching PDF id, or null for a general topic.
 */
async function findCoursePdfForTopic(
  actor: AuthenticatedActor,
  question: string,
): Promise<string | null> {
  const tokens = questionTokens(question).filter((tok) => /^[a-zà-ÿ0-9]+$/u.test(tok) && tok.length >= 4);
  if (tokens.length === 0) return null;
  const ids = await accessibleCourseIds(actor);
  let pdfQuery: FirebaseFirestore.Query = adminDb.collection('cours_pdfs');
  const snap = await pdfQuery.limit(100).get();
  const pdfs = snap.docs.filter(
    (d) => (ids === null || ids.has(String(d.data().courseId ?? ''))) &&
      canSeeCoursPdf(actor, {
        status: d.data().status === 'draft' ? 'draft' : 'published',
        groupIds: Array.isArray(d.data().groupIds) ? d.data().groupIds.map(String) : [],
        professorId: String(d.data().professorId ?? ''),
      }),
  );
  let best: { pdfId: string; matched: number } | null = null;
  for (const doc of pdfs.slice(0, 30)) {
    const pdf = await getCoursPdf(doc.id);
    if (!pdf) continue;
    const pages = await getPdfPageTexts(pdf);
    const haystack = pages.map((p) => p.text.toLowerCase()).join('\n');
    if (!haystack.trim()) continue;
    const matched = tokens.filter((tok) => tokenMatches(tok, haystack)).length;
    if (matched > 0 && (!best || matched > best.matched)) best = { pdfId: pdf.id, matched };
  }
  if (!best) return null;
  const meta = detectCourseMetaIntent(question);
  // « faserli la récursivité » with the word in a PDF = course question.
  // A plain question needs a stronger overlap to stay grounded.
  if (meta && best.matched >= 1) return best.pdfId;
  if (best.matched >= 2 || best.matched / tokens.length >= 0.5) return best.pdfId;
  return null;
}


// ---------------------------------------------------------------------------
// Smart intents inside POST /ai/ask (all local except announcement summary)
// ---------------------------------------------------------------------------

interface SmartReply {
  answer: string;
  source: string;
  label?: string;
  reminderCreated?: { id: string; title: string; remindAt: string } | null;
  announcementSummary?: string;
}

async function smartIntentReply(
  actor: AuthenticatedActor,
  question: string,
  lang: Lang,
  announcementId: string | undefined,
): Promise<SmartReply | null> {
  const m = question.toLowerCase().replace(/[’‘`´]/g, "'");
  const has = (...words: string[]) => words.some((w) => m.includes(w));
  const t = (tn: string, ar: string, fr: string) =>
    lang === 'fr' ? fr : lang === 'ar' ? ar : tn;

  // 1. Crisis — local safe template, always.
  if (detectCrisis(question)) return { answer: CRISIS[lang], source: 'support' };

  // 2. Cheating / do-it-in-my-place — polite refusal + guidance offer.
  if (detectCheating(question)) return { answer: CHEATING[lang], source: 'local' };

  // 3. Smart reminder: « ذكّرني نراجع قبل DS » and Arabizi variants.
  const wantsReminder =
    /ذكّرني|ذكرني|فكّرني|فكرني|fakkarni|fakarni|dhakkarni|dhakarni|rappelle-moi|rappelle moi|remind me/.test(m);
  if (wantsReminder) {
    if (actor.role !== 'student') {
      return {
        answer: t(
          'التذكيرات خاصة بالطلبة.',
          'التذكيرات خاصة بالطلبة.',
          'Les rappels concernent les étudiants.',
        ),
        source: 'local',
        reminderCreated: null,
      };
    }
    const exam = await nearestExamFor(actor);
    let remindDate: string;
    let remindMinute = 18 * 60;
    if (exam) {
      remindDate = addDaysStr(exam.date, -1);
      const today = tunisToday();
      if (remindDate < today || (remindDate === today && tunisNowMinutes() >= 18 * 60)) {
        // The DS is too close for "the day before at 18:00": tonight.
        remindDate = today;
        remindMinute = Math.min(tunisNowMinutes() + 60, 22 * 60);
        if (tunisNowMinutes() >= 22 * 60) {
          remindDate = exam.date;
          remindMinute = 7 * 60;
        }
      }
    } else {
      remindDate = addDaysStr(tunisToday(), 1);
    }
    const remindAt = `${remindDate}T${fmtMinutes(remindMinute)}:00+01:00`;
    const courseName = exam ? (lang === 'fr' ? exam.courseNameFr : exam.courseNameAr) : '';
    const title = exam
      ? t(`مراجعة قبل DS ${courseName}`, `مراجعة قبل DS ${courseName}`, `Réviser avant le DS de ${courseName}`)
      : t('وقت المراجعة', 'وقت المراجعة', 'Heure de révision');
    const notes = exam
      ? t(
          `الـ DS متاع ${courseName} نهار ${exam.date} على ${fmtMinutes(exam.startMinute)}${exam.roomLabel ? ` في ${exam.roomLabel}` : ''}. راجع الملخص والتمارين، ونوم بكري.`,
          `الـ DS الخاص بـ ${courseName} يوم ${exam.date} على ${fmtMinutes(exam.startMinute)}${exam.roomLabel ? ` في ${exam.roomLabel}` : ''}. راجع الملخص والتمارين، ونم مبكرا.`,
          `DS de ${courseName} le ${exam.date} à ${fmtMinutes(exam.startMinute)}${exam.roomLabel ? ` en ${exam.roomLabel}` : ''}. Revois la fiche et les exercices, et couche-toi tôt.`,
        )
      : t(
          'ما فماش DS مبرمج توّا، أما المراجعة المنتظمة تعاونك برشا.',
          'لا يوجد DS مبرمج الآن، لكن المراجعة المنتظمة تساعدك كثيرا.',
          "Pas de DS programmé pour le moment, mais réviser régulièrement t'aide beaucoup.",
        );

    // Dedupe: asking twice must not create two identical reminders.
    const existingSnap = await adminDb
      .collection('student_reminders')
      .where('userId', '==', actor.uid)
      .limit(100)
      .get();
    const existing = existingSnap.docs.find(
      (d) => d.data().title === title && d.data().dueDate === remindAt && d.data().done !== true,
    );
    let reminderId: string;
    if (existing) {
      reminderId = existing.id;
    } else {
      const ref = adminDb.collection('student_reminders').doc();
      const now = FieldValue.serverTimestamp();
      await ref.set({
        userId: actor.uid,
        title,
        notes,
        dueDate: remindAt,
        done: false,
        createdAt: now,
        updatedAt: now,
      });
      reminderId = ref.id;
    }
    const when = `${remindDate} ${fmtMinutes(remindMinute)}`;
    return {
      answer: exam
        ? t(
            `تمّ! باش نذكّرك نهار ${when} تراجع قبل DS ${courseName} (الـ DS نهار ${exam.date}). التذكير تسجّل في تذكيراتك، بالتوفيق!`,
            `تم! سأذكّرك يوم ${when} لتراجع قبل DS ${courseName} (الـ DS يوم ${exam.date}). سُجّل التذكير في تذكيراتك، بالتوفيق!`,
            `C'est fait ! Je te rappellerai le ${when} de réviser avant le DS de ${courseName} (DS le ${exam.date}). Le rappel est enregistré, bon courage !`,
          )
        : t(
            `تمّ! عملتلك تذكير مراجعة نهار ${when}. ما فماش DS مبرمج لفوجك توّا، أما المراجعة المنتظمة هي السرّ.`,
            `تم! أنشأت لك تذكير مراجعة يوم ${when}. لا يوجد DS مبرمج لفوجك الآن، لكن المراجعة المنتظمة هي السر.`,
            `C'est fait ! Rappel de révision créé pour le ${when}. Pas de DS programmé pour ton groupe pour le moment, mais réviser régulièrement est la clé.`,
          ),
      source: 'local',
      reminderCreated: { id: reminderId, title, remindAt },
    };
  }

  // 4. Announcement summary (explicit id, or summary + annonce words).
  const summaryWords = /لخّص|لخص|تلخيص|ملخص|tal5is|talkhis|résume|resume|summary|summarize/.test(m);
  const annonceWords = has('إعلان', 'اعلان', 'annonce', 'announcement');
  if (announcementId || (summaryWords && annonceWords)) {
    let ann: { id: string; data: FirebaseFirestore.DocumentData } | null = null;
    if (announcementId) {
      const visible = await visibleAnnouncements(actor, 50);
      ann = visible.find((a) => a.id === announcementId) ?? null;
      if (!ann) {
        return {
          answer: t(
            'ما لقيتش الإعلان هذا ولا ما هوش موجّه ليك.',
            'لم أجد هذا الإعلان أو أنه غير موجّه إليك.',
            "Je n'ai pas trouvé cette annonce, ou elle ne t'est pas destinée.",
          ),
          source: 'local',
          announcementSummary: undefined,
        };
      }
    } else {
      const visible = await visibleAnnouncements(actor, 1);
      ann = visible[0] ?? null;
      if (!ann) {
        return {
          answer: t('ما فماش إعلانات جديدة نلخّصهالك.', 'لا توجد إعلانات جديدة لألخّصها لك.', "Aucune nouvelle annonce à résumer."),
          source: 'local',
        };
      }
    }
    const out = await announcementSummaryFor(actor, ann, lang);
    return { answer: out.answer, source: out.source, announcementSummary: out.answer };
  }

  // 5. Free room now.
  if (
    has('قاعة فارغة', 'قاعات فارغة', 'salle libre', 'salles libres', 'free room', 'وين نجم نقرا', 'وين نقرا', 'بلاصة نقرا فيها', 'salle de révision', '9a3a far8a', 'salle disponible')
  ) {
    const rooms = await freeRoomsNow();
    if (rooms.length === 0) {
      return {
        answer: t(
          'في الوقت هذا ما فماش قاعة فارغة معروفة في الجدول. جرّب المكتبة ولا عاود اسألني بعد شوية.',
          'في هذا الوقت لا توجد قاعة فارغة معروفة في الجدول. جرّب المكتبة أو اسألني بعد قليل.',
          "Aucune salle libre connue dans l'emploi du temps en ce moment. Essaie la bibliothèque ou redemande-moi dans un moment.",
        ),
        source: 'local',
      };
    }
    const lines = rooms
      .slice(0, 8)
      .map((r) => `• ${r.roomName} — ${t('فارغة حتى', 'فارغة حتى', "libre jusqu'à")} ${r.freeUntil}`)
      .join('\n');
    return {
      answer: t(
        `القاعات الفارغة توّا:\n${lines}\nاختار وحدة وابدأ المراجعة، بالتوفيق!`,
        `القاعات الفارغة الآن:\n${lines}\nاختر واحدة وابدأ المراجعة، بالتوفيق!`,
        `Salles libres maintenant :\n${lines}\nChoisis-en une et commence tes révisions, bon courage !`,
      ),
      source: 'local',
    };
  }

  // 6. Grade what-if: TP 20% / DS 30% / Examen 50%, real components.
  const whatIf =
    /قداش لازم|قدّاش لازم|لازمني|لازملي|combien.*(faut|besoin)|what if|إذا جبت|لو جبت|si j'ai|si je|باش نجيب|نحب نجيب|objectif|viser|atteindre|احسبلي معدلي|احسب معدلي|9adech lazem|lazemni|njib/.test(m);
  if (whatIf && actor.role === 'student') {
    return gradeWhatIf(actor, question, lang);
  }

  // 7. Absence alert (per course), before the generic presence intent.
  if (has('غياب', 'غيابات', 'absent', 'absence', 'ghiab', 'تنبيه الحضور')) {
    if (actor.role !== 'student') {
      return {
        answer: t('الحضور خاص بالطلبة.', 'الحضور خاص بالطلبة.', 'La présence concerne les étudiants.'),
        source: 'local',
      };
    }
    const { alerts, present, absent } = await absenceAlertsFor(actor, lang);
    const total = present + absent;
    if (total === 0) {
      return {
        answer: t(
          'مازال ما عندكش حصص مسجّلة في الحضور، ما فماش تنبيه.',
          'لا توجد حصص مسجلة في حضورك بعد، لا تنبيه.',
          "Aucune séance enregistrée dans ta présence, pas d'alerte.",
        ),
        source: 'local',
      };
    }
    if (alerts.length === 0) {
      return {
        answer: t(
          `حضورك مزيان: ${present} حاضر و ${absent} غائب من ${total} حصة، ما فماش مادة في خطر. واصل هكّا!`,
          `حضورك جيد: ${present} حاضر و${absent} غائب من ${total} حصة، لا مادة في خطر. واصل هكذا!`,
          `Ta présence est bonne : ${present} présent(s) et ${absent} absent(s) sur ${total} séances, aucune matière en danger. Continue comme ça !`,
        ),
        source: 'local',
      };
    }
    const lines = alerts
      .map((a) => `• ${a.courseName}: ${a.absent} ${t('غياب', 'غياب', 'absence(s)')}, ${a.present} ${t('حضور', 'حضور', 'présence(s)')} (${a.rate}%)`)
      .join('\n');
    return {
      answer: t(
        `تنبيه غياب — المواد هاذي تستحق انتباهك:\n${lines}\nحاول ما تغيبش على الحصص الجاية فيهم، وكان عندك عذر احكي مع الأستاذ.`,
        `تنبيه غياب — هذه المواد تستحق انتباهك:\n${lines}\nحاول ألا تغيب عن الحصص القادمة فيها، وإذا كان لديك عذر تحدث مع الأستاذ.`,
        `Alerte absence — ces matières demandent ton attention :\n${lines}\nEssaie de ne pas manquer leurs prochaines séances, et si tu as une excuse, parle au professeur.`,
      ),
      source: 'local',
    };
  }

  // 8. Club suggestion.
  if (
    has('نادي', 'club', 'ننضم', 'انضم', 'rejoindre un club', 'suggère un club', 'اقترحلي نادي', 'chnowa club', 'شنوة نادي')
  ) {
    const suggestion = await clubSuggestionFor(actor, lang);
    if (!suggestion) {
      return {
        answer: t(
          'انت ديجا عضو في النوادي المتوفرة، ولا ما فماش نادي جديد نقترحو عليك توّا. شوف شاشة النوادي لآخر النشاطات.',
          'أنت عضو في النوادي المتوفرة، أو لا يوجد نادي جديد أقترحه عليك الآن. انظر شاشة النوادي لآخر النشاطات.',
          "Tu es déjà membre des clubs disponibles, ou je n'ai pas de nouveau club à te proposer. Regarde l'écran Clubs pour les dernières activités.",
        ),
        source: 'local',
      };
    }
    const pub = suggestion.latestPublicationTitle
      ? `\n${t('آخر منشور متاعهم', 'آخر منشور لهم', 'Leur dernière publication')} : « ${suggestion.latestPublicationTitle} »`
      : '';
    return {
      answer: t(
        `نقترح عليك نادي « ${suggestion.name} ». ${suggestion.reason}${pub}\nتنجم تنضم من شاشة النوادي في التطبيق.`,
        `أقترح عليك نادي « ${suggestion.name} ». ${suggestion.reason}${pub}\nيمكنك الانضمام من شاشة النوادي في التطبيق.`,
        `Je te suggère le club « ${suggestion.name} ». ${suggestion.reason}${pub}\nTu peux le rejoindre depuis l'écran Clubs de l'application.`,
      ),
      source: 'local',
    };
  }

  // 9. DS revision plan.
  if (
    /خطة مراجعة|برنامج مراجعة|plan de révision|programme de révision|revision plan|كيفاش نراجع|kifech nraja3|kifach nraja3|نظّملي مراجعتي|نظملي مراجعتي|organise mes révisions/.test(m)
  ) {
    const exam = await nearestExamFor(actor);
    const plan = revisionPlanFor(exam, lang);
    if (!exam || plan.length === 0) {
      return {
        answer: t(
          'ما فماش DS مبرمج لفوجك توّا، أما هذي خطة عامة تعاونك: كل نهار 45 دقيقة مراجعة درس + تمارين، ونهار في الأسبوع محاكاة بوقت محدد. كي يتبرمج DS، اسألني ونعملّك خطة نهار بنهار حتى نهارو.',
          'لا يوجد DS مبرمج لفوجك الآن، لكن هذه خطة عامة تساعدك: كل يوم 45 دقيقة مراجعة درس + تمارين، ويوم في الأسبوع محاكاة بوقت محدد. عندما يُبرمج DS، اسألني وأعمل لك خطة يوما بيوم حتى يومه.',
          "Pas de DS programmé pour ton groupe pour le moment, mais voici un plan général : 45 minutes de révision + exercices chaque jour, et une simulation en temps limité par semaine. Quand un DS sera programmé, demande-moi un plan jour par jour jusqu'à sa date.",
        ),
        source: 'local',
      };
    }
    const courseName = lang === 'fr' ? exam.courseNameFr : exam.courseNameAr;
    const lines = plan.map((p) => `• ${p.date} : ${p.label}`).join('\n');
    return {
      answer: t(
        `خطة مراجعة ${courseName} — الـ DS نهار ${exam.date} (باقي ${exam.daysLeft} ${exam.daysLeft === 1 ? 'نهار' : 'أيام'}):\n${lines}\nخطوة صغيرة كل نهار، وتوصل واثق. أنا معاك!`,
        `خطة مراجعة ${courseName} — الـ DS يوم ${exam.date} (بقي ${exam.daysLeft} ${exam.daysLeft === 1 ? 'يوم' : 'أيام'}):\n${lines}\nخطوة صغيرة كل يوم، وتصل واثقا. أنا معك!`,
        `Plan de révision ${courseName} — DS le ${exam.date} (plus que ${exam.daysLeft} jour(s)) :\n${lines}\nUn petit pas chaque jour, et tu arriveras confiant. Je suis avec toi !`,
      ),
      source: 'local',
    };
  }

  return null;
}

async function gradeWhatIf(
  actor: AuthenticatedActor,
  question: string,
  lang: Lang,
): Promise<SmartReply> {
  const t = (tn: string, ar: string, fr: string) =>
    lang === 'fr' ? fr : lang === 'ar' ? ar : tn;
  const m = question.toLowerCase().replace(/[’‘`´]/g, "'");

  const gradesSnap = await adminDb
    .collection('grades')
    .where('studentId', '==', actor.uid)
    .limit(50)
    .get();
  const rows = gradesSnap.docs.map((d) => d.data()).filter((g) => g.published === true);
  const courses: {
    title: string;
    code: string;
    tp: number | null;
    ds: number | null;
    examen: number | null;
  }[] = [];
  for (const g of rows) {
    let title = String(g.courseId ?? '');
    let code = '';
    const c = await adminDb.collection('courses').doc(String(g.courseId)).get();
    if (c.exists) {
      title = String(c.data()!.titleFr ?? title);
      code = String(c.data()!.code ?? '');
    }
    courses.push({
      title,
      code,
      tp: (g.tp as number | null) ?? null,
      ds: (g.ds as number | null) ?? null,
      examen: (g.examen as number | null) ?? null,
    });
  }

  // Course named in the question? Match title words / code.
  const named = courses.find((c) => {
    if (c.code && m.includes(c.code.toLowerCase())) return true;
    return c.title
      .toLowerCase()
      .split(/[^\p{L}\p{N}]+/u)
      .filter((w) => w.length >= 4)
      .some((w) => m.includes(w));
  });
  const course = named ?? (courses.length === 1 ? courses[0] : null);
  if (!course) {
    const list = courses.map((c) => `• ${c.title}`).join('\n');
    return {
      answer: courses.length
        ? t(
            `المعدل يتحسب هكّا: TP × 20% + DS × 30% + Examen × 50%. قولّي اسم المادة من موادك المنشورة ونحسبهالك بأعدادك الحقيقية:\n${list}`,
            `يُحسب المعدل هكذا: TP × 20% + DS × 30% + Examen × 50%. قل لي اسم المادة من موادك المنشورة وأحسبها لك بأعدادك الحقيقية:\n${list}`,
            `La moyenne se calcule ainsi : TP × 20% + DS × 30% + Examen × 50%. Dis-moi le nom de la matière parmi tes notes publiées et je te la calcule avec tes vraies notes :\n${list}`,
          )
        : t(
            'المعدل يتحسب هكّا: TP × 20% + DS × 30% + Examen × 50%. مازال ما عندكش نتائج منشورة نحسب منها، أما كي تتنشر اسألني ونحسبهالك بأعدادك.',
            'يُحسب المعدل هكذا: TP × 20% + DS × 30% + Examen × 50%. ليست لديك نتائج منشورة بعد لأحسب منها، لكن عندما تُنشر اسألني وأحسبها لك بأعدادك.',
            "La moyenne se calcule ainsi : TP × 20% + DS × 30% + Examen × 50%. Tu n'as pas encore de notes publiées pour calculer, mais dès qu'elles le sont, demande-moi et je te la calcule avec tes notes.",
          ),
      source: 'local',
    };
  }

  const numbers = [...m.replace(',', '.').matchAll(/\d+(?:\.\d+)?/g)]
    .map((x) => Number(x[0]))
    .filter((n) => n >= 0 && n <= 20);
  const wantsTarget = /لازمني|لازملي|قداش لازم|combien.*(faut|besoin)|باش نجيب|نحب نجيب|objectif|viser|atteindre|lazemni/.test(m);
  const hypothetical = /إذا جبت|لو جبت|si j'ai|si je|what if|jbt|jibt/.test(m);
  const target = wantsTarget && numbers.length ? numbers[numbers.length - 1] : null;
  const hypoExamen = hypothetical && numbers.length ? numbers[0] : null;

  const tp = course.tp;
  const ds = course.ds;
  const known = (tp ?? 0) * 20 + (ds ?? 0) * 30;
  const missingNote =
    tp === null || ds === null
      ? t(
          `\nملاحظة: ${tp === null ? 'الـ TP' : ''}${tp === null && ds === null ? ' و' : ''}${ds === null ? 'الـ DS' : ''} مازال ما تنشرش، حسبتو 0 في الحساب هذا — العدد الحقيقي يبدّل النتيجة.`,
          `\nملاحظة: ${tp === null ? 'الـ TP' : ''}${tp === null && ds === null ? ' و' : ''}${ds === null ? 'الـ DS' : ''} لم يُنشر بعد، حسبته 0 في هذا الحساب — العدد الحقيقي يغيّر النتيجة.`,
          `\nNote : ${tp === null ? 'le TP' : ''}${tp === null && ds === null ? ' et ' : ''}${ds === null ? 'le DS' : ''} n'est pas encore publié, je l'ai compté 0 dans ce calcul — la vraie note changera le résultat.`,
        )
      : '';
  const components = `TP ${tp ?? '—'}/20 (20%) + DS ${ds ?? '—'}/20 (30%) + Examen (50%)`;

  if (target !== null) {
    const needed = (target * 100 - known) / 50;
    const neededRounded = Math.ceil(needed * 100) / 100;
    let verdict: string;
    if (needed <= 0) {
      verdict = t(
        `راك ديجا ضامن ${target}/20 حتى كان جبت 0 في الـ examen — أما ما ترخيش، المعدل الأعلى يعاونك.`,
        `أنت ضامن ${target}/20 حتى لو جبت 0 في الـ examen — لكن لا ترخِ، المعدل الأعلى يساعدك.`,
        `Tu as déjà ${target}/20 garanti même avec 0 à l'examen — mais ne relâche pas, une meilleure moyenne t'aidera.`,
      );
    } else if (needed > 20) {
      const maxAvg = (known + 20 * 50) / 100;
      verdict = t(
        `باش توصل ${target}/20 لازمك ${neededRounded.toFixed(2)}/20 في الـ examen، وهذا فوق 20 — ما ينجمش. أقصى معدل تنجم توصلو هو ${maxAvg.toFixed(2)}/20 كان جبت 20 في الـ examen. ركّز على أعلى عدد ممكن، كل نقطة تفرق.`,
        `لتصل إلى ${target}/20 يلزمك ${neededRounded.toFixed(2)}/20 في الـ examen، وهذا فوق 20 — غير ممكن. أقصى معدل يمكنك بلوغه هو ${maxAvg.toFixed(2)}/20 إذا جبت 20 في الـ examen. ركّز على أعلى عدد ممكن، كل نقطة تفرق.`,
        `Pour atteindre ${target}/20, il te faudrait ${neededRounded.toFixed(2)}/20 à l'examen, au-delà de 20 — impossible. La moyenne maximale possible est ${maxAvg.toFixed(2)}/20 avec 20 à l'examen. Vise le maximum, chaque point compte.`,
      );
    } else {
      verdict = t(
        `باش تجيب ${target}/20 في ${course.title}، لازمك على الأقل ${neededRounded.toFixed(2)}/20 في الـ examen. تنجم عليها — حضّر مليح وخطوة بخطوة.`,
        `لتحصل على ${target}/20 في ${course.title}، يلزمك على الأقل ${neededRounded.toFixed(2)}/20 في الـ examen. يمكنك ذلك — حضّر جيدا وخطوة بخطوة.`,
        `Pour obtenir ${target}/20 en ${course.title}, il te faut au moins ${neededRounded.toFixed(2)}/20 à l'examen. C'est faisable — prépare-toi bien, pas à pas.`,
      );
    }
    return {
      answer: `${course.title} : ${components}\n${verdict}${missingNote}`,
      source: 'local',
    };
  }

  if (hypoExamen !== null) {
    const avg = (known + hypoExamen * 50) / 100;
    return {
      answer:
        t(
          `كان جبت ${hypoExamen}/20 في examen ${course.title}، معدّلك يولي ${avg.toFixed(2)}/20.`,
          `إذا جبت ${hypoExamen}/20 في examen ${course.title}، يصبح معدّلك ${avg.toFixed(2)}/20.`,
          `Si tu obtiens ${hypoExamen}/20 à l'examen de ${course.title}, ta moyenne sera ${avg.toFixed(2)}/20.`,
        ) + `\n${components}${missingNote}`,
      source: 'local',
    };
  }

  const current =
    course.examen !== null
      ? ((known + course.examen * 50) / 100).toFixed(2)
      : null;
  return {
    answer:
      t(
        `${course.title} : ${components}.${current ? ` معدّلك الحالي ${current}/20.` : ''} قولّي هدفك (مثلا: قداش لازمني في الـ examen باش نجيب 12؟) ونحسبهالك.`,
        `${course.title} : ${components}.${current ? ` معدّلك الحالي ${current}/20.` : ''} قل لي هدفك (مثلا: كم يلزمني في الـ examen لأحصل على 12؟) وأحسبها لك.`,
        `${course.title} : ${components}.${current ? ` Ta moyenne actuelle est ${current}/20.` : ''} Dis-moi ton objectif (par ex. : combien me faut-il à l'examen pour avoir 12 ?) et je te le calcule.`,
      ) + missingNote,
    source: 'local',
  };
}

// ---------------------------------------------------------------------------
// GET /api/ai/briefing?language=tn — the companion's daily briefing.
// Student: full contract. Professor: sensible subset (his sessions/exams,
// ftouri, free rooms, club suggestion; no absence alerts / revision plan).
// Admin / club_admin: 403.
// ---------------------------------------------------------------------------

aiRouter.get('/ai/briefing', async (req, res, next) => {
  try {
    const actor = req.actor!;
    const langParam = typeof req.query.language === 'string' ? req.query.language : 'tn';
    const lang: Lang = langParam === 'ar' || langParam === 'fr' ? langParam : 'tn';
    if (actor.role !== 'student' && actor.role !== 'professor') {
      res.status(403).json({ error: 'FORBIDDEN', message: 'Briefing is for students and professors.' });
      return;
    }
    const today = tunisToday();
    const day = weekdayOf(today);

    const [entriesSnap, cancSnap, exam, ftouriSnap, freeRooms, suggestion] =
      await Promise.all([
        actor.role === 'student' && actor.groupId
          ? adminDb.collection('timetable_entries').where('groupId', '==', actor.groupId).limit(200).get()
          : adminDb.collection('timetable_entries').where('professorId', '==', actor.uid).limit(200).get(),
        adminDb
          .collection('class_cancellations')
          .where('occurrenceDate', '==', today)
          .where('isActive', '==', true)
          .get(),
        nearestExamFor(actor),
        adminDb.collection('ftouri_balances').doc(actor.uid).get(),
        freeRoomsNow(),
        clubSuggestionFor(actor, lang),
      ]);
    const cancelled = new Set(cancSnap.docs.map((d) => String(d.data().timetableEntryId)));
    const sessionsToday = entriesSnap.docs
      .filter((d) => !cancelled.has(d.id))
      .map((d) => d.data())
      .filter((e) => e.dayOfWeek === day && e.isActive !== false)
      .sort((a, b) => Number(a.startMinute) - Number(b.startMinute))
      .map((e) => ({
        courseName:
          lang === 'fr'
            ? String(e.courseTitleFr ?? e.courseCode ?? '')
            : String(e.courseTitleAr ?? e.courseTitleFr ?? e.courseCode ?? ''),
        startTime: fmtMinutes(Number(e.startMinute ?? 0)),
        endTime: fmtMinutes(Number(e.endMinute ?? 0)),
        roomName: String(e.roomLabel ?? ''),
      }));

    const absenceAlerts =
      actor.role === 'student' ? (await absenceAlertsFor(actor, lang)).alerts : [];

    res.json({
      date: today,
      sessionsToday,
      nearestExam: exam
        ? {
            title: lang === 'fr' ? 'Examen' : 'امتحان',
            courseName: lang === 'fr' ? exam.courseNameFr : exam.courseNameAr,
            date: exam.date,
            daysLeft: exam.daysLeft,
          }
        : null,
      ftouriBalance: ftouriSnap.exists ? Number(ftouriSnap.data()!.balance ?? 0) : null,
      absenceAlerts,
      freeRooms,
      clubSuggestion: suggestion,
      revisionPlan: actor.role === 'student' ? revisionPlanFor(exam, lang) : [],
    });
  } catch (err) {
    next(err);
  }
});

// ---------------------------------------------------------------------------
// POST /api/ai/announcement-summary {announcementId?, language}
// ---------------------------------------------------------------------------

const AnnouncementSummarySchema = z.object({
  announcementId: z.string().trim().min(1).optional(),
  language: z.enum(['tn', 'ar', 'fr']).optional(),
});

aiRouter.post('/ai/announcement-summary', async (req, res, next) => {
  try {
    const parsed = AnnouncementSummarySchema.safeParse(req.body ?? {});
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const lang: Lang = parsed.data.language ?? 'tn';
    let ann: { id: string; data: FirebaseFirestore.DocumentData } | null = null;
    if (parsed.data.announcementId) {
      const visible = await visibleAnnouncements(actor, 50);
      ann = visible.find((a) => a.id === parsed.data.announcementId) ?? null;
      if (!ann) {
        res.status(404).json({ error: 'ANNOUNCEMENT_NOT_FOUND' });
        return;
      }
    } else {
      ann = (await visibleAnnouncements(actor, 1))[0] ?? null;
      if (!ann) {
        res.json({
          summary:
            lang === 'fr'
              ? 'Aucune nouvelle annonce.'
              : lang === 'ar'
                ? 'لا توجد إعلانات جديدة.'
                : 'ما فماش إعلانات جديدة.',
          source: 'local',
        });
        return;
      }
    }
    const out = await announcementSummaryFor(actor, ann, lang);
    res.json({ summary: out.answer, source: out.source });
  } catch (err) {
    next(err);
  }
});

// ---------------------------------------------------------------------------
// POST /api/ai/ask
// ---------------------------------------------------------------------------

aiRouter.post('/ai/ask', async (req, res, next) => {
  try {
    const parsed = AskSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const { question, courseId, announcementId } = parsed.data;
    let pdfId = parsed.data.pdfId;
    // The chat language chip wins; default Tunisian Darija.
    const lang: Lang = parsed.data.language ?? 'tn';
    const t = (tn: string, ar: string, fr: string) =>
      lang === 'fr' ? fr : lang === 'ar' ? ar : tn;

    // 0. Smart intents (crisis, cheating, smart reminder, announcement
    //    summary, free room, grade what-if, absence alert, club
    //    suggestion, revision plan) — local, no quota, except the
    //    announcement summary which is cached Gemini.
    const smart = await smartIntentReply(actor, question, lang, announcementId);
    if (smart) {
      const { announcementSummary, ...rest } = smart;
      res.json({
        ...rest,
        ...(announcementSummary !== undefined ? { announcementSummary } : {}),
      });
      return;
    }

    // Support / stress — warm companion answer (a course explanation
    // request with a stressed tone still goes to the course flow).
    if (detectSupport(question) && !detectCourseMetaIntent(question)) {
      const out = await supportAnswer(actor, question, lang);
      res.json({ answer: out.answer, source: out.source });
      return;
    }

    // 1. Local intents first — own data, no Gemini, no quota.
    const intent = detectLocalIntent(question);
    if (intent) {
      res.json({ answer: await localAnswer(actor, intent, lang), source: 'local' });
      return;
    }

    // 2. No explicit course context: a topic found in the student's
    //    course PDFs stays grounded in the professor PDF; anything else
    //    is a general explanation, labelled, never refused.
    if (!pdfId && !courseId) {
      const meta = detectCourseMetaIntent(question);
      if (meta && questionTokens(question).length === 0) {
        res.json({
          answer: t(
            'اختار درس (ولا PDF) ونلخّصهولك ولا نفسّرهولك من كلام الأستاذ. ولا اسألني على أي موضوع آخر ونفسّرهولك شرح عام.',
            'اختر درسا (أو ملف PDF) وألخّصه أو أشرحه لك من كلام الأستاذ. أو اسألني عن أي موضوع آخر وأشرحه لك شرحا عاما.',
            "Choisis un cours (ou un PDF) et je te le résume ou te l'explique depuis le texte du professeur. Ou demande-moi n'importe quel autre sujet, je te l'explique de façon générale.",
          ),
          source: 'local',
        });
        return;
      }
      const foundPdfId = await findCoursePdfForTopic(actor, question);
      if (!foundPdfId) {
        const out = await generalAnswer(actor, question, lang);
        res.json({
          answer: out.answer,
          source: out.source,
          ...(out.label ? { label: out.label } : {}),
        });
        return;
      }
      pdfId = foundPdfId;
    }

    // Resolve target PDFs + access BEFORE cache/quota, so a cached answer
    // never leaks to a student outside the course.
    let pdfs: CoursPdfDoc[] = [];
    if (pdfId) {
      const pdf = await getCoursPdf(pdfId);
      if (!pdf) {
        res.status(404).json({ error: 'COURS_NOT_FOUND', message: 'Cours PDF not found.' });
        return;
      }
      if (!(await canAccessCourse(actor, pdf.courseId)) || !canSeeCoursPdf(actor, pdf)) {
        res.status(403).json({ error: 'FORBIDDEN', message: 'No access to this cours.' });
        return;
      }
      pdfs = [pdf];
    } else {
      if (!(await canAccessCourse(actor, courseId!))) {
        res.status(403).json({ error: 'FORBIDDEN', message: 'No access to this course.' });
        return;
      }
      const snap = await adminDb.collection('cours_pdfs').where('courseId', '==', courseId).get();
      pdfs = (
        await Promise.all(snap.docs.map((d) => getCoursPdf(d.id)))
      ).filter((p): p is CoursPdfDoc => p !== null && canSeeCoursPdf(actor, p));
    }

    const allPages: CoursPageText[] = [];
    for (const pdf of pdfs) allPages.push(...(await getPdfPageTexts(pdf)));
    const withText = allPages.filter((p) => p.text.trim().length > 0);
    if (withText.length === 0) {
      res.json({
        answer: t(
          'الدرس هذا ما فيهش نص يتقرا (PDF مسكانّي ولا ما فماش PDF)، ما نجمش نجاوب عليه.',
          'هذا الدرس لا يحتوي على نص قابل للقراءة (ملف ممسوح أو لا يوجد ملف)، لا أستطيع الإجابة عنه.',
          "Ce cours n'a pas de texte lisible (PDF scanné ou aucun PDF), je ne peux pas répondre dessus.",
        ),
        source: 'course',
        ...(pdfs[0] ? { pdfTitle: pdfs[0].title } : {}),
      });
      return;
    }

    // Course meta requests (« a3mli tal5is », « faserli ») summarize /
    // explain the course itself; canonicalize them so every phrasing in
    // the same language shares one cache entry.
    const metaIntent = detectCourseMetaIntent(question);
    const substantiveTokens = questionTokens(question);
    const explainMain = metaIntent === 'explain' && substantiveTokens.length === 0;
    const intentKey =
      metaIntent === 'summary'
        ? 'summary'
        : explainMain
          ? 'explain-main'
          : metaIntent === 'explain'
            ? 'explain'
            : 'question';
    const canonicalQuestion =
      metaIntent === 'summary'
        ? '__summary__'
        : explainMain
          ? '__explain_main__'
          : question;

    // 3. Cache — free, no Gemini, no quota.
    const key = cacheKey(canonicalQuestion, pdfId, courseId, lang, intentKey);
    const cacheRef = adminDb.collection('ai_cache').doc(key);
    const cached = await cacheRef.get();
    if (cached.exists) {
      const c = cached.data()!;
      res.json({
        answer: normalizeRefusal(String(c.answer ?? ''), lang),
        source: 'cache',
        ...(typeof c.page === 'number' ? { page: c.page } : {}),
        ...(c.pdfTitle ? { pdfTitle: String(c.pdfTitle) } : {}),
      });
      return;
    }

    const wholeCourse = metaIntent === 'summary' || explainMain;
    const { selected, matched } = wholeCourse
      ? { selected: selectSpreadPages(withText), matched: true }
      : selectPages(question, withText);
    const latinTokens = substantiveTokens.filter((tok) => /^[a-zà-ÿ0-9]+$/u.test(tok));
    if (!matched && !metaIntent && latinTokens.length > 0) {
      // The question names a Latin-script concept that appears nowhere in
      // the course text: it is a general topic, explained generally and
      // labelled — never refused. (Pure Arabic questions still go to
      // Gemini grounded — the PDF is usually French, so token overlap
      // would be a false negative there; a grounded refusal there also
      // falls back to a general explanation below.)
      const out = await generalAnswer(actor, question, lang);
      res.json({
        answer: out.answer,
        source: out.source,
        ...(out.label ? { label: out.label } : {}),
      });
      return;
    }

    // 4. Daily cap, shared by course + general + support + announcement
    //    summaries (students; professors/admin are not capped, but their
    //    usage is still recorded). Cache was already checked above.
    if (await dailyCapReached(actor)) {
      res.json({ answer: limitMessage(lang), source: 'limit' });
      return;
    }

    // 5. Grounded Gemini answer.
    const context = selected
      .map((p) => `[${p.pdfTitle} — صفحة ${p.page}]\n${p.text}`)
      .join('\n\n');
    const langRule = langRuleFor(lang);
    const taskRule =
      metaIntent === 'summary'
        ? "- L'étudiant demande un RÉSUMÉ du cours entier : résume tout le texte fourni en points clairs et structurés, avec la page de chaque point. Ne refuse pas : le résumé du texte fourni est toujours possible."
        : explainMain
          ? "- L'étudiant demande une explication sans sujet précis : explique le concept principal du cours (son titre / son idée centrale) simplement, avec un exemple du texte. Ne refuse pas."
          : metaIntent === 'explain'
            ? "- L'étudiant demande une explication : explique simplement, avec un exemple du texte si possible."
            : null;
    const prompt = [
      "Tu expliques un cours à un étudiant. Pas de salutation ni d'introduction : réponds directement à la question.",
      langRule,
      ...(taskRule ? [taskRule] : []),
      'RÈGLES STRICTES :',
      "- Réponds UNIQUEMENT à partir du texte du cours ci-dessous. N'utilise aucune connaissance extérieure.",
      `- Si la réponse n'est pas dans le texte, réponds exactement : « ${NOT_IN_COURSE[lang]} » et rien d'autre.`,
      '- Cite la page de chaque information importante sous la forme [صفحة N] (le N de la page du texte).',
      '- Sois bref et clair : quelques phrases, un exemple du texte si possible.',
      '',
      'TEXTE DU COURS :',
      context,
      '',
      `QUESTION : ${question}`,
    ].join('\n');

    const gem = await askGemini(prompt);
    if (!gem.ok) {
      res.json({
        answer: AI_RESTING[lang],
        source: 'error',
      });
      return;
    }

    const answerText = normalizeRefusal(gem.text, lang);
    if (
      answerText === NOT_IN_COURSE[lang] &&
      metaIntent !== 'summary' &&
      !explainMain
    ) {
      // Not a course topic after all: explain generally, labelled,
      // instead of refusing. One counted explanation for this ask.
      const out = await generalAnswer(actor, question, lang);
      res.json({
        answer: out.answer,
        source: out.source,
        ...(out.label ? { label: out.label } : {}),
      });
      return;
    }
    const pageMatch = /\[صفحة\s*(\d+)\]|\[page\s*(\d+)\]/i.exec(answerText);
    const page = pageMatch ? Number(pageMatch[1] ?? pageMatch[2]) : undefined;
    const pdfTitle = selected[0]?.pdfTitle;

    // Count only successful explanations, then cache for everyone in the course.
    await recordGeminiUsage(actor);
    await cacheRef.set({
      question: normalizeQuestion(canonicalQuestion),
      pdfId: pdfId ?? null,
      courseId: courseId ?? pdfs[0]?.courseId ?? null,
      language: lang,
      intent: intentKey,
      answer: answerText,
      page: page ?? null,
      pdfTitle: pdfTitle ?? null,
      createdAt: new Date().toISOString(),
    });

    res.json({
      answer: answerText,
      source: 'course',
      ...(page ? { page } : {}),
      ...(pdfTitle ? { pdfTitle } : {}),
    });
  } catch (err) {
    next(err);
  }
});

// ---------------------------------------------------------------------------
// POST /api/ai/quiz — MCQ from one PDF, cached per PDF, no daily cap
// ---------------------------------------------------------------------------

interface QuizQuestion {
  question: string;
  options: string[];
  answerIndex: number;
  page: number;
}

function parseQuiz(raw: string): QuizQuestion[] | null {
  const cleaned = raw.replace(/```(?:json)?/gi, '').trim();
  const start = cleaned.indexOf('[');
  const end = cleaned.lastIndexOf(']');
  if (start < 0 || end <= start) return null;
  let parsed: unknown;
  try {
    parsed = JSON.parse(cleaned.slice(start, end + 1));
  } catch {
    return null;
  }
  if (!Array.isArray(parsed)) return null;
  const questions: QuizQuestion[] = [];
  for (const item of parsed) {
    const q = item as any;
    if (
      typeof q?.question === 'string' &&
      Array.isArray(q.options) &&
      q.options.length === 4 &&
      q.options.every((o: unknown) => typeof o === 'string' && o.trim().length > 0) &&
      Number.isInteger(q.answerIndex) &&
      q.answerIndex >= 0 &&
      q.answerIndex <= 3
    ) {
      questions.push({
        question: q.question.trim(),
        options: q.options.map((o: string) => o.trim()),
        answerIndex: q.answerIndex,
        page: Number.isInteger(q.page) && q.page > 0 ? q.page : 1,
      });
    }
  }
  return questions.length >= 3 ? questions.slice(0, 10) : null;
}

aiRouter.post('/ai/quiz', async (req, res, next) => {
  try {
    const parsed = QuizSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    const lang: Lang = parsed.data.language ?? 'tn';
    const pdf = await getCoursPdf(parsed.data.pdfId);
    if (!pdf) {
      res.status(404).json({ error: 'COURS_NOT_FOUND', message: 'Cours PDF not found.' });
      return;
    }
    if (!(await canAccessCourse(actor, pdf.courseId))) {
      res.status(403).json({ error: 'FORBIDDEN', message: 'No access to this cours.' });
      return;
    }

    const cacheRef = adminDb.collection('ai_quiz_cache').doc(`${pdf.id}_${lang}`);
    const cached = await cacheRef.get();
    if (cached.exists && Array.isArray(cached.data()!.questions)) {
      res.json({ questions: cached.data()!.questions });
      return;
    }

    const pages = (await getPdfPageTexts(pdf)).filter((p) => p.text.trim().length > 0);
    if (pages.length === 0) {
      res.status(422).json({
        error: 'NO_TEXT',
        message:
          lang === 'fr'
            ? "Ce cours n'a pas de texte lisible, je ne peux pas créer de quiz dessus."
            : lang === 'ar'
              ? 'هذا الدرس لا يحتوي على نص قابل للقراءة، لا أستطيع إنشاء اختبار عنه.'
              : 'الدرس هذا ما فيهش نص يتقرا، ما نجمش نعملّك quiz عليه.',
      });
      return;
    }

    // Spread the context over the whole PDF (first pages of each third),
    // capped like the ask context.
    const contextParts: string[] = [];
    let chars = 0;
    for (const p of pages) {
      if (chars >= MAX_CONTEXT_CHARS) break;
      const text = p.text.slice(0, MAX_CONTEXT_CHARS - chars);
      contextParts.push(`[صفحة ${p.page}]\n${text}`);
      chars += text.length;
    }

    const prompt = [
      "Tu es l'assistant pédagogique de Mon Campus. Crée un quiz QCM à partir du texte du cours ci-dessous.",
      'RÈGLES :',
      '- Exactement 5 questions, uniquement sur le texte fourni, aucune connaissance extérieure.',
      '- Chaque question : 4 options, une seule bonne réponse.',
      lang === 'fr'
        ? '- Questions et options en français.'
        : lang === 'ar'
          ? '- الأسئلة والاختيارات بالعربية الفصحى بحروف عربية.'
          : '- الأسئلة والاختيارات بالدارجة التونسية بحروف عربية.',
      '- "page" = numéro de la page du texte où se trouve la réponse.',
      '- Réponds avec UNIQUEMENT un tableau JSON valide, sans texte autour, au format :',
      '[{"question":"...","options":["...","...","...","..."],"answerIndex":0,"page":1}]',
      '',
      'TEXTE DU COURS :',
      contextParts.join('\n\n'),
    ].join('\n');

    // One retry: a transient Gemini 429/503 or a malformed JSON reply
    // should not fail the whole quiz (it is cached afterwards anyway).
    let questions: QuizQuestion[] | null = null;
    for (let attempt = 0; attempt < 2 && !questions; attempt++) {
      if (attempt > 0) await new Promise((r) => setTimeout(r, 2500));
      const gem = await askGemini(prompt, 1600);
      questions = gem.ok ? parseQuiz(gem.text) : null;
    }
    if (!questions) {
      res.status(502).json({ error: 'AI_UNAVAILABLE', message: AI_RESTING[lang] });
      return;
    }

    await cacheRef.set({
      pdfId: pdf.id,
      language: lang,
      courseId: pdf.courseId,
      questions,
      createdAt: new Date().toISOString(),
    });
    res.json({ questions });
  } catch (err) {
    next(err);
  }
});
