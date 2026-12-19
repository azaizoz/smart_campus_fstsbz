import { Router } from 'express';
import { z } from 'zod';
import { adminDb } from '../config/firebase.js';
import { CAMPUS_TIMEZONE, env } from '../config/env.js';
import { requireAuth } from '../middleware/auth.js';

export const chatbotRouter = Router();

chatbotRouter.use(requireAuth);

const AskSchema = z.object({
  message: z.string().trim().min(1).max(500),
  locale: z.enum(['ar', 'fr']).optional().default('ar'),
  // Reply language chosen in the AI chat chips. Wins over app locale.
  language: z.enum(['tn', 'ar', 'fr']).optional(),
});

/** tn = Tunisian Darija (Arabic script), ar = Arabic, fr = French. */
type Lang = 'tn' | 'ar' | 'fr';

function fmtMinutes(m: number): string {
  const h = Math.floor(m / 60);
  const min = m % 60;
  return `${String(h).padStart(2, '0')}:${String(min).padStart(2, '0')}`;
}

function tunisWeekday(): number {
  const day = new Intl.DateTimeFormat('en-US', {
    timeZone: CAMPUS_TIMEZONE,
    weekday: 'short',
  }).format(new Date());
  const map: Record<string, number> = { Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6, Sun: 7 };
  return map[day] ?? 1;
}

const DAY_AR = ['', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
const DAY_FR = ['', 'lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];

function detectIntent(msg: string): string {
  // Normalise curly apostrophes (aujourd’hui) so intents still match.
  const m = msg.toLowerCase().replace(/[’‘`´]/g, "'");
  const has = (...words: string[]) => words.some((w) => m.includes(w));
  if (has('ajwe', 'ajwa', 'météo', 'meteo', 'طقس', 'الجو', 'weather', 'pluie', 'مطر', 'température', 'temperature', 'il fait beau', 'شنوة الجو', 'chnowa il ajwe')) return 'weather';
  if (has('سلام', 'مرحبا', 'عسلامة', 'salut', 'bonjour', 'hello', 'ahla', 'salam', 'saha', 'أهلا', 'اهلا', 'slm', 'slem', '3aslema', 'aslema', 't7ki', 'ta7ki', 'tahki', 'تحكي', 'تونسي', 'tunsi', 'darija', 'بالعربية', 'bil 3arbi')) return 'greeting';
  if (has('غدوة', 'ghodwa', 'demain', 'tomorrow') && has('3andi', 'عندي', 'cours', 'حصص', 'جدول', 'jadwal', 'na9ra', 'n9ra', 'نقرا', 'emploi', 'chnowa', 'شنوة', 'شنو')) return 'timetable_tomorrow';
  if (has('chnowa na9ra', 'chna9ra', 'شنوة نقرا', 'شنو نقرا', 'na9ra lypm', 'na9ra lyoum')) return 'timetable_today';
  if (has('اليوم', "aujourd'hui", 'aujourdhui', 'today', 'lyoum', 'lyom', 'lypm', 'جدول', 'emploi', 'quels cours', 'chnowa 3andi', 'شنوة عندي', 'شنو عندي') && has('3andi', 'عندي', 'cours', 'حصص', 'جدول', 'jadwal', 'na9ra', 'n9ra', 'نقرا', 'emploi', 'chnowa', 'شنوة', 'شنو')) return 'timetable_today';
  if (has('نتائج', 'معدل', 'notes', 'moyenne', 'résultat', 'resultat')) return 'grades';
  if (has('ftouri', 'فطوري', 'رصيد', 'solde', 'ticket', 'تيكي')) return 'ftouri';
  if (has('إعلان', 'اعلان', 'annonce', 'أخبار', 'اخبار', 'news')) return 'announcements';
  if (has('امتحان', 'examen', 'devoir')) return 'exams';
  if (has('مساعدة', 'aide', 'help', 'شنوة تنجم', 'شنو تنجم', 'شنوة تعرف')) return 'help';
  return 'unknown';
}

function classLine(e: FirebaseFirestore.DocumentData, lang: Lang): string {
  const title =
    lang === 'fr'
      ? (e.courseTitleFr ?? e.courseCode ?? '')
      : (e.courseTitleAr ?? e.courseTitleFr ?? e.courseCode ?? '');
  const type = e.sessionType ? ` (${e.sessionType})` : '';
  const room = e.roomLabel ? ` | ${e.roomLabel}` : '';
  return `${fmtMinutes(e.startMinute as number)} - ${fmtMinutes(e.endMinute as number)} | ${title}${type}${room}`;
}

async function getClassesForDay(
  actor: NonNullable<import('express').Request['actor']>,
  dayOfWeek: number,
): Promise<FirebaseFirestore.DocumentData[] | null> {
  const col = adminDb.collection('timetable_entries');
  let snap: FirebaseFirestore.QuerySnapshot;
  if (actor.role === 'student' && actor.groupId) {
    snap = await col.where('groupId', '==', actor.groupId).limit(100).get();
  } else if (actor.role === 'professor') {
    snap = await col.where('professorId', '==', actor.uid).limit(100).get();
  } else {
    return null;
  }
  const day = snap.docs.map((d) => d.data()).filter((e) => e.dayOfWeek === dayOfWeek);
  day.sort((a, b) => (a.startMinute as number) - (b.startMinute as number));
  return day;
}

async function getGrades(
  actor: NonNullable<import('express').Request['actor']>,
): Promise<{ title: string; average: number | null }[] | null> {
  if (actor.role !== 'student') return null;
  const snap = await adminDb
    .collection('grades')
    .where('studentId', '==', actor.uid)
    .limit(50)
    .get();
  const rows = snap.docs.map((d) => d.data()).filter((g) => g.published === true);
  const out: { title: string; average: number | null }[] = [];
  for (const g of rows) {
    let title = String(g.courseId ?? '');
    try {
      const c = await adminDb.collection('courses').doc(String(g.courseId)).get();
      if (c.exists) {
        const cd = c.data()!;
        title = (cd.titleFr as string) || title;
      }
    } catch {
      // keep courseId as title
    }
    out.push({ title, average: (g.average as number | null) ?? null });
  }
  return out;
}

async function getFtouriBalance(
  actor: NonNullable<import('express').Request['actor']>,
): Promise<number> {
  const snap = await adminDb.collection('ftouri_balances').doc(actor.uid).get();
  if (!snap.exists) return 0;
  return (snap.data()!.balance as number) ?? 0;
}

async function getAnnouncements(
  actor: NonNullable<import('express').Request['actor']>,
): Promise<FirebaseFirestore.DocumentData[]> {
  const snap = await adminDb
    .collection('announcements')
    .where('published', '==', true)
    .orderBy('createdAt', 'desc')
    .limit(20)
    .get();
  return snap.docs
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
}

async function askGemini(prompt: string): Promise<string | null> {
  const key = env.GEMINI_API_KEY;
  if (!key) return null;
  // Primary, fallback model, primary again on transient 503/429/
  // timeout: a single Gemini hiccup must not dead-end the chat.
  const models = [env.GEMINI_MODEL, env.GEMINI_FALLBACK_MODEL, env.GEMINI_MODEL];
  for (let attempt = 0; attempt < models.length; attempt++) {
    if (attempt > 0) await new Promise((r) => setTimeout(r, 1200));
    const out = await askGeminiOnce(prompt, key, models[attempt]);
    if (out.text) return out.text;
    if (!out.retryable) return null;
  }
  return null;
}

async function askGeminiOnce(
  prompt: string,
  key: string,
  model: string,
): Promise<{ text: string | null; retryable: boolean }> {
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 20000);
    const res = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
        body: JSON.stringify({
          contents: [{ parts: [{ text: prompt }] }],
          generationConfig: { maxOutputTokens: 400, temperature: 0.3 },
        }),
        signal: controller.signal,
      },
    );
    clearTimeout(timer);
    if (!res.ok) {
      console.error('[chatbot] gemini HTTP', res.status, model);
      return { text: null, retryable: res.status === 503 || res.status === 429 };
    }
    const data = (await res.json()) as any;
    const text: string =
      data?.candidates?.[0]?.content?.parts?.map((p: any) => p.text ?? '').join('').trim() ?? '';
    return { text: text || null, retryable: !text };
  } catch (err) {
    console.error('[chatbot] gemini error:', err instanceof Error ? err.message : err);
    return { text: null, retryable: true };
  }
}

// POST /api/chatbot/ask — any logged-in user
chatbotRouter.post('/chatbot/ask', async (req, res, next) => {
  try {
    const parsed = AskSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({ error: 'VALIDATION_ERROR', details: parsed.error.flatten() });
      return;
    }
    const actor = req.actor!;
    // The chat language chip wins; app locale is only a fallback for
    // old clients. Default: Tunisian Darija.
    const lang: Lang =
      parsed.data.language ?? (parsed.data.locale === 'fr' ? 'fr' : 'tn');
    const message = parsed.data.message;
    const intent = detectIntent(message);
    const t = (tn: string, ar: string, fr: string) =>
      lang === 'fr' ? fr : lang === 'ar' ? ar : tn;
    const suggestions =
      lang === 'fr'
        ? ['Quels cours ai-je aujourd’hui ?', 'Mes notes ?', 'Solde Ftouri ?', 'Dernières annonces ?']
        : lang === 'ar'
          ? ['ما هي حصصي اليوم؟', 'ما هي نتائجي؟', 'كم رصيد Ftouri؟', 'ما هي آخر الإعلانات؟']
          : ['شنوة عندي اليوم؟', 'شنوة نتائجي؟', 'قداش رصيد Ftouri؟', 'شنوة آخر الإعلانات؟'];

    let reply: string | null = null;
    let source: 'local' | 'gemini' | 'fallback' = 'local';

    switch (intent) {
      case 'weather':
        reply = t(
          'بصراحة ما نعرفش طقس اليوم — ما عنديش معلومة حية على الجو وما نحبش نخترعلك. أما نجم نعاونك في جدولك، نتائجك، ولا نفسّرلك درس من دروس الأستاذ.',
          'بصراحة لا أعرف طقس اليوم — ليست لدي معلومة حية عن الجو ولا أريد أن أخترع. لكن يمكنني مساعدتك في جدولك، نتائجك، أو شرح درس من دروس الأستاذ.',
          "Honnêtement, je ne connais pas la météo d'aujourd'hui — je n'ai pas d'info en direct et je ne veux pas inventer. Par contre, je peux t'aider pour ton emploi du temps, tes notes, ou t'expliquer un cours du professeur.",
        );
        break;

      case 'greeting':
      case 'help':
        reply = t(
          `أهلا ${actor.fullNameFr}! إي، نحكي بالتونسي. أنا رفيقك في Mon Campus — اسألني على حصص اليوم ولا غدوة، نتائجك، رصيد Ftouri، ولا آخر الإعلانات.`,
          `مرحبا ${actor.fullNameFr}! أنا مساعد Mon Campus. يمكنك أن تسألني عن حصص اليوم أو الغد، نتائجك ومعدلك، رصيد Ftouri، وآخر الإعلانات.`,
          `Bonjour ${actor.fullNameFr} ! Je suis l'assistant Mon Campus. Tu peux me demander : tes cours du jour ou de demain, tes notes et ta moyenne, ton solde Ftouri, et les dernières annonces.`,
        );
        break;

      case 'timetable_today':
      case 'timetable_tomorrow': {
        const day = intent === 'timetable_today' ? tunisWeekday() : (tunisWeekday() % 7) + 1;
        const classes = await getClassesForDay(actor, day);
        if (classes === null) {
          reply = t(
            'الجدول يتشاف من الـ dashboard متاع الأدمن.',
            'يُعرض الجدول من لوحة تحكم المشرف.',
            'L’emploi du temps se consulte depuis le dashboard admin.',
          );
        } else if (classes.length === 0) {
          reply = t(
            `ما عندك حتى حصة يوم ${DAY_AR[day]}، نهارك فارغ.`,
            `ليست لديك حصص يوم ${DAY_AR[day]}.`,
            `Tu n’as pas de cours le ${DAY_FR[day]}.`,
          );
        } else {
          const lines = classes.map((c) => `• ${classLine(c, lang)}`).join('\n');
          reply = t(
            `عندك ${classes.length} ${classes.length === 1 ? 'حصة' : 'حصص'} يوم ${DAY_AR[day]}:\n${lines}`,
            `حصصك يوم ${DAY_AR[day]}:\n${lines}`,
            `Cours du ${DAY_FR[day]} :\n${lines}`,
          );
        }
        break;
      }

      case 'grades': {
        const grades = await getGrades(actor);
        if (grades === null) {
          reply = t('النتائج خاصة بالطلبة.', 'النتائج خاصة بالطلبة.', 'Les notes concernent les étudiants.');
        } else if (grades.length === 0) {
          reply = t('مازال ما عندكش نتائج منشورة.', 'ليست لديك نتائج منشورة بعد.', 'Tu n’as pas encore de notes publiées.');
        } else {
          const lines = grades
            .map((g) => `• ${g.title}: ${g.average ?? '—'}/20`)
            .join('\n');
          const avgs = grades.map((g) => g.average).filter((a): a is number => a !== null);
          const general = avgs.length
            ? (avgs.reduce((s, a) => s + a, 0) / avgs.length).toFixed(2)
            : '—';
          reply = t(
            `هاذي نتائجك المنشورة:\n${lines}\nالمعدل العام متاعك: ${general}/20`,
            `نتائجك المنشورة:\n${lines}\nالمعدل العام: ${general}/20`,
            `Tes notes publiées :\n${lines}\nMoyenne générale : ${general}/20`,
          );
        }
        break;
      }

      case 'ftouri': {
        const balance = await getFtouriBalance(actor);
        reply = t(
          `رصيد Ftouri متاعك: ${balance} tickets. (5 tickets = 1 DT للطالب — تنجم تشري pack من شاشة Ftouri.)`,
          `رصيد Ftouri الخاص بك: ${balance} تذكرة. (5 تذاكر = 1 دينار للطالب — يمكنك شراء حزمة من شاشة Ftouri.)`,
          `Ton solde Ftouri : ${balance} tickets. (5 tickets = 1 DT pour un étudiant — tu peux acheter un pack depuis l’écran Ftouri.)`,
        );
        break;
      }

      case 'announcements': {
        const list = await getAnnouncements(actor);
        if (list.length === 0) {
          reply = t('ما فماش إعلانات جديدة.', 'لا توجد إعلانات جديدة.', 'Aucune nouvelle annonce.');
        } else {
          const lines = list
            .map((a) => `• ${lang === 'fr' ? a.titleFr : a.titleAr ?? a.titleFr}`)
            .join('\n');
          reply = t(`آخر الإعلانات:\n${lines}`, `آخر الإعلانات:\n${lines}`, `Dernières annonces :\n${lines}`);
        }
        break;
      }

      case 'exams':
        reply = t(
          'مازال ما فماش امتحانات مبرمجة. ميزة Rappel examen جاية قريب.',
          'لا توجد امتحانات مبرمجة حاليا. ميزة تذكير الامتحان قادمة قريبا.',
          'Aucun examen programmé pour le moment. La fonction Rappel examen arrive bientôt.',
        );
        break;

      default:
        break;
    }

    if (reply === null) {
      // Gemini fallback, grounded in the student's real data
      const classes = await getClassesForDay(actor, tunisWeekday());
      const grades = await getGrades(actor);
      const balance = await getFtouriBalance(actor);
      const general =
        grades && grades.length
          ? (
              grades
                .map((g) => g.average)
                .filter((a): a is number => a !== null)
                .reduce((s, a, _, arr) => s + a / arr.length, 0)
            ).toFixed(2)
          : '—';
      const context = [
        `Étudiant: ${actor.fullNameFr} (${actor.groupId ?? 'sans groupe'})`,
        `Cours aujourd'hui: ${
          classes && classes.length
            ? classes.map((c) => classLine(c, 'fr')).join(' ; ')
            : 'aucun'
        }`,
        `Moyenne générale: ${general}`,
        `Solde Ftouri: ${balance} tickets`,
      ].join('\n');
      const langRule =
        lang === 'fr'
          ? 'Réponds UNIQUEMENT en français, même si la question est en arabe ou en arabizi.'
          : lang === 'ar'
            ? 'أجب بالعربية الفصحى بحروف عربية فقط، حتى لو كان السؤال بالفرنسية أو بالأرابيزي.'
            : 'جاوب كان بالدارجة التونسية بحروف عربية، حتى كان السؤال بالفرنسية ولا بالأرابيزي (حروف لاتينية). ما تجاوبش بالفرنسية.';
      const prompt = `Tu es l'assistant de l'application Mon Campus (Faculté des Sciences et Techniques de Sidi Bouzid).\n${langRule}\nEn 3 phrases maximum, de façon simple, directe et amicale.\nNe jamais inventer des horaires, des notes ou des dates : utilise uniquement le contexte ci-dessous. Si l'info n'est pas dans le contexte, dis que tu ne sais pas.\n${context}\nQuestion: ${message}`;
      const gem = await askGemini(prompt);
      if (gem) {
        reply = gem;
        source = 'gemini';
      } else {
        reply = t(
          'الـ AI ما جاوبش توا، ينجم يكون يرتاح شوية. عاود جرّب بعد لحظات، ولا اسألني على: حصص اليوم، النتائج، رصيد Ftouri، ولا الإعلانات.',
          'لم يجب الذكاء الاصطناعي الآن، ربما يستريح قليلا. حاول مجددا بعد لحظات، أو اسألني عن: حصص اليوم، النتائج، رصيد Ftouri، أو الإعلانات.',
          "L'IA n'a pas répondu pour le moment, elle se repose peut-être. Réessaie dans quelques instants, ou demande-moi : emploi du temps, notes, solde Ftouri ou annonces.",
        );
        source = 'fallback';
      }
    }

    res.json({ reply, source, suggestions });
  } catch (err) {
    next(err);
  }
});
