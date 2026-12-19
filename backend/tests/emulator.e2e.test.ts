import http from 'node:http';
import { AddressInfo } from 'node:net';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createApp } from '../src/app.js';

const AUTH_EMU = process.env.FIREBASE_AUTH_EMULATOR_HOST || '127.0.0.1:9099';
const HAS_EMULATOR =
  Boolean(process.env.FIRESTORE_EMULATOR_HOST) &&
  Boolean(process.env.FIREBASE_AUTH_EMULATOR_HOST);

async function signInWithEmulator(email: string, password: string): Promise<string> {
  const res = await fetch(
    `http://${AUTH_EMU}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    },
  );
  const data = (await res.json()) as { idToken?: string; error?: unknown };
  if (!res.ok || !data.idToken) {
    throw new Error(`Emulator sign-in failed for ${email}: ${JSON.stringify(data)}`);
  }
  return data.idToken;
}

describe.skipIf(!HAS_EMULATOR)('Phase 3 Vertical Slice End-to-End (Auth + Firestore Emulators)', () => {
  let server: http.Server;
  let baseUrl: string;

  beforeAll(async () => {
    const { seedEmulator } = await import('../src/scripts/seedEmulator.js');
    await seedEmulator();

    const app = createApp();
    server = http.createServer(app);
    await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
    const addr = server.address() as AddressInfo;
    baseUrl = `http://127.0.0.1:${addr.port}/api`;
  });

  afterAll(async () => {
    if (server) {
      await new Promise<void>((resolve, reject) =>
        server.close((err) => (err ? reject(err) : resolve())),
      );
    }
  });

  it('rejects unauthenticated requests to /api/me and /api/timetable', async () => {
    const meRes = await fetch(`${baseUrl}/me`);
    expect(meRes.status).toBe(401);

    const ttRes = await fetch(`${baseUrl}/timetable`);
    expect(ttRes.status).toBe(401);
  });

  it('returns group-scoped timetable for student and blocks student from admin routes', async () => {
    const token = await signInWithEmulator('student.one@moncampus.local', 'DemoPassword2026!');

    const meRes = await fetch(`${baseUrl}/me`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(meRes.status).toBe(200);
    const meData = (await meRes.json()) as any;
    expect(meData.user.role).toBe('student');
    expect(meData.user.groupId).toBe('grp-l2-info-g1');

    const ttRes = await fetch(`${baseUrl}/timetable`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(ttRes.status).toBe(200);
    const ttData = (await ttRes.json()) as any;
    expect(ttData.entries.length).toBeGreaterThan(0);
    expect(ttData.entries.every((e: any) => e.groupId === 'grp-l2-info-g1')).toBe(true);

    // Student cannot access admin user creation or timetable creation
    const adminRes = await fetch(`${baseUrl}/admin/users`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(adminRes.status).toBe(403);
  });

  it('returns professor-scoped timetable for professor', async () => {
    const token = await signInWithEmulator('prof.one@moncampus.local', 'DemoPassword2026!');
    const ttRes = await fetch(`${baseUrl}/timetable`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(ttRes.status).toBe(200);
    const ttData = (await ttRes.json()) as any;
    expect(ttData.entries.length).toBeGreaterThan(0);
    expect(ttData.entries.every((e: any) => e.professorId === 'demo-prof-1')).toBe(true);
  });

  it('allows admin to create a non-conflicting timetable slot and rejects overlapping slots', async () => {
    const token = await signInWithEmulator('admin@moncampus.local', 'DemoPassword2026!');

    // Overlapping Monday 08:30-10:00 for grp-l2-info-g1 should return 409
    const conflictRes = await fetch(`${baseUrl}/admin/timetable`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({
        courseId: 'crs-db',
        groupId: 'grp-l2-info-g1',
        roomLabel: 'Labo Démo L9',
        dayOfWeek: 1,
        startMinute: 510,
        endMinute: 600,
        sessionType: 'TD',
        semester: 'S1-2026',
      }),
    });
    expect(conflictRes.status).toBe(409);

    // Non-overlapping Thursday 08:30-10:00 should succeed (201)
    const createRes = await fetch(`${baseUrl}/admin/timetable`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({
        courseId: 'crs-db',
        groupId: 'grp-l2-info-g1',
        roomLabel: 'Labo Démo L9',
        dayOfWeek: 4,
        startMinute: 510,
        endMinute: 600,
        sessionType: 'TD',
        semester: 'S1-2026',
      }),
    });
    expect(createRes.status).toBe(201);

    // Clean up so reruns do not conflict with this entry.
    const created = (await createRes.json()) as { entry?: { id?: string } };
    if (created.entry?.id) {
      const delRes = await fetch(`${baseUrl}/admin/timetable/${created.entry.id}`, {
        method: 'DELETE',
        headers: { Authorization: `Bearer ${token}` },
      });
      expect([200, 204]).toContain(delRes.status);
    }
  });
});
