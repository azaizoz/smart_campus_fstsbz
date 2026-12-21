import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import type { Server } from 'node:http';

// Phase B: CORS restricted to the admin origin, helmet headers present.
process.env.CORS_ORIGIN = 'https://mon-campus-admin.onrender.com';
process.env.QR_MASTER_SECRET_V1 = 'test-secret-at-least-32-characters-long';

let server: Server;
let base: string;

beforeAll(async () => {
  const { createApp } = await import('../src/app.js');
  server = createApp().listen(0);
  const addr = server.address();
  base = `http://127.0.0.1:${typeof addr === 'object' && addr ? addr.port : 0}`;
});
afterAll(() => server.close());

describe('Phase B transport/web surface', () => {
  it('admin origin gets CORS header, foreign origin does not', async () => {
    const ok = await fetch(`${base}/health`, {
      headers: { Origin: 'https://mon-campus-admin.onrender.com' },
    });
    expect(ok.headers.get('access-control-allow-origin')).toBe(
      'https://mon-campus-admin.onrender.com',
    );
    const bad = await fetch(`${base}/health`, {
      headers: { Origin: 'https://evil.example' },
    });
    expect(bad.headers.get('access-control-allow-origin')).toBeNull();
  });

  it('helmet security headers present', async () => {
    const res = await fetch(`${base}/health`);
    expect(res.headers.get('x-content-type-options')).toBe('nosniff');
    expect(res.headers.get('x-frame-options')).toBeTruthy();
  });
});
