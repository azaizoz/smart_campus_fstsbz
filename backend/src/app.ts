import compression from 'compression';
import cors from 'cors';
import express, { NextFunction, Request, Response } from 'express';
import helmet from 'helmet';
import { env } from './config/env.js';
import { academicsRouter } from './routes/academics.js';
import { adminUsersRouter } from './routes/adminUsers.js';
import { attendanceRouter } from './routes/attendance.js';
import { cancellationsRouter } from './routes/cancellations.js';
import { gradesRouter } from './routes/grades.js';
import { announcementsRouter } from './routes/announcements.js';
import { remindersRouter } from './routes/reminders.js';
import { supportRouter } from './routes/support.js';
import { ftouriRouter } from './routes/ftouri.js';
import { meRouter } from './routes/me.js';
import { chatbotRouter } from './routes/chatbot';
import { clubsRouter } from './routes/clubs.js';
import { notificationsRouter } from './routes/notifications.js';
import { examsRouter } from './routes/exams.js';
import { roomsRouter } from './routes/rooms.js';
import { authRouter } from './routes/auth.js';
import { coursRouter } from './routes/cours.js';
import { aiRouter } from './routes/ai.js';
import { youtubeListRouter } from './routes/youtubeList.js';
import { phaseALimits } from './middleware/rateLimit.js';

export function createApp() {
  const app = express();
  app.set('trust proxy', 1); // Render: one proxy hop, req.ip = real client

  app.use(helmet());
  // gzip JSON responses: timetable/clubs payloads shrink well on
  // slow mobile networks; PDFs are streamed elsewhere.
  app.use(compression({ threshold: 1024 }));
  app.use(
    cors({
      origin: env.CORS_ORIGIN.split(',').map((s) => s.trim()),
      credentials: false,
    }),
  );
  // Club image uploads carry base64 and get their own larger parser
  // on the route (see routes/clubs.ts); everything else stays at 256kb.
  const jsonParser = express.json({ limit: '256kb' });
  app.use((req, res, next) => {
    if (/^\/api\/clubs\/[^/]+\/(image|publications(\/[^/]+)?)$/.test(req.path)) return next();
    return jsonParser(req, res, next);
  });

  app.get('/health', (_req, res) => {
    res.json({
      status: 'ok',
      project: env.FIREBASE_PROJECT_ID,
      timezone: 'Africa/Tunis',
    });
  });

  app.get('/', (_req, res) => {
    res.type('html').send(`<!doctype html>
<html lang="fr">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Mon Campus — Backend API</title>
<style>body{font-family:system-ui,sans-serif;max-width:640px;margin:8vh auto;padding:0 20px;color:#111}h1{font-size:1.6rem}.ok{color:#15803d;font-weight:700}a{color:#1d4ed8}</style>
</head>
<body>
<h1>Mon Campus — Backend API</h1>
<p><span class="ok">● En ligne</span> — Projet : ${env.FIREBASE_PROJECT_ID} — Fuseau : Africa/Tunis</p>
<p>API : <a href="/health">/health</a> · Tableau de bord : <a href="https://mon-campus-admin.onrender.com">mon-campus-admin.onrender.com</a></p>
</body>
</html>`);
  });

  app.use('/api', phaseALimits);
  app.use('/api/me', meRouter);
  app.use('/api/admin/users', adminUsersRouter);
  app.use('/api/auth', authRouter);
app.use('/api', academicsRouter);
  app.use('/api', attendanceRouter);
  app.use('/api', cancellationsRouter);
  app.use('/api', gradesRouter);
  app.use('/api', announcementsRouter);
  app.use('/api', remindersRouter);
  app.use('/api', supportRouter);
  app.use('/api', ftouriRouter);
app.use('/api', chatbotRouter);
  app.use('/api', clubsRouter);
app.use('/api', notificationsRouter);
app.use('/api', examsRouter);
app.use('/api', roomsRouter);
  app.use('/api', coursRouter);
  app.use('/api', aiRouter);
  app.use('/api', youtubeListRouter);

  app.use((err: unknown, _req: Request, res: Response, _next: NextFunction) => {
    const type = (err as { type?: string })?.type;
    if (type === 'entity.too.large') {
      res.status(413).json({ error: 'PAYLOAD_TOO_LARGE', message: 'Request body too large.' });
      return;
    }
    if (type === 'entity.parse.failed') {
      res.status(400).json({ error: 'INVALID_JSON', message: 'Request body is not valid JSON.' });
      return;
    }
    const message = err instanceof Error ? err.message : 'Internal server error';
    res.status(500).json({ error: 'INTERNAL_ERROR', message });
  });

  return app;
}
