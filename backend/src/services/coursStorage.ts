import { mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { env } from '../config/env.js';

/**
 * Storage for course PDFs (« Cours »), one abstraction, two backends:
 *
 * - Supabase Storage (production target) when SUPABASE_URL +
 *   SUPABASE_SERVICE_KEY are set in backend/.env: plain REST calls with
 *   fetch, no SDK. Bucket name from SUPABASE_BUCKET (default "cours").
 *   The service key stays server-side only; students never get a direct
 *   storage URL — downloads always go through GET /api/cours/:id/download
 *   after the access check.
 * - Local disk fallback (backend/uploads-cours/, git-ignored) when the
 *   Supabase env is absent, so the local demo stack works with no account.
 *
 * Paths are opaque keys like "<courseId>/<pdfId>.pdf".
 */
export interface CoursStorage {
  put(objectPath: string, buffer: Buffer, contentType: string): Promise<void>;
  get(objectPath: string): Promise<Buffer>;
  delete(objectPath: string): Promise<void>;
}

function supabaseConfig(): { url: string; key: string; bucket: string } | null {
  const url = env.SUPABASE_URL?.trim().replace(/\/+$/, '');
  const key = env.SUPABASE_SERVICE_KEY?.trim();
  if (!url || !key) return null;
  return { url, key, bucket: env.SUPABASE_BUCKET?.trim() || 'cours' };
}

class SupabaseStorage implements CoursStorage {
  constructor(private cfg: { url: string; key: string; bucket: string }) {}

  private objectUrl(objectPath: string): string {
    const encoded = objectPath.split('/').map(encodeURIComponent).join('/');
    return `${this.cfg.url}/storage/v1/object/${encodeURIComponent(this.cfg.bucket)}/${encoded}`;
  }

  private headers(extra: Record<string, string> = {}): Record<string, string> {
    return {
      Authorization: `Bearer ${this.cfg.key}`,
      apikey: this.cfg.key,
      ...extra,
    };
  }

  async put(objectPath: string, buffer: Buffer, contentType: string): Promise<void> {
    const res = await fetch(this.objectUrl(objectPath), {
      method: 'POST',
      headers: this.headers({ 'Content-Type': contentType, 'x-upsert': 'true' }),
      body: new Uint8Array(buffer),
    });
    if (!res.ok) {
      throw new Error(`Supabase storage upload failed (HTTP ${res.status})`);
    }
  }

  async get(objectPath: string): Promise<Buffer> {
    const res = await fetch(this.objectUrl(objectPath), { headers: this.headers() });
    if (!res.ok) {
      throw new Error(`Supabase storage download failed (HTTP ${res.status})`);
    }
    return Buffer.from(await res.arrayBuffer());
  }

  async delete(objectPath: string): Promise<void> {
    const res = await fetch(this.objectUrl(objectPath), {
      method: 'DELETE',
      headers: this.headers(),
    });
    // 404 = already gone; deleting twice must stay a no-op.
    if (!res.ok && res.status !== 404) {
      throw new Error(`Supabase storage delete failed (HTTP ${res.status})`);
    }
  }
}

class LocalDiskStorage implements CoursStorage {
  // src/services/ (tsx) and dist/services/ (built) are both two levels
  // below backend/, so this resolves to backend/uploads-cours either way.
  private root = path.resolve(__dirname, '..', '..', 'uploads-cours');

  private resolve(objectPath: string): string {
    const full = path.resolve(this.root, objectPath);
    if (full !== this.root && !full.startsWith(this.root + path.sep)) {
      throw new Error('Invalid storage path');
    }
    return full;
  }

  async put(objectPath: string, buffer: Buffer, _contentType: string): Promise<void> {
    const full = this.resolve(objectPath);
    await mkdir(path.dirname(full), { recursive: true });
    await writeFile(full, buffer);
  }

  async get(objectPath: string): Promise<Buffer> {
    return readFile(this.resolve(objectPath));
  }

  async delete(objectPath: string): Promise<void> {
    await rm(this.resolve(objectPath), { force: true });
  }
}

const supabase = supabaseConfig();
export const coursStorage: CoursStorage = supabase
  ? new SupabaseStorage(supabase)
  : new LocalDiskStorage();
export const coursStorageBackend: 'supabase' | 'local' = supabase ? 'supabase' : 'local';
