import { useEffect, useState } from 'react';
import { QRCodeSVG } from 'qrcode.react';
import { apiRequest } from '../../services/apiClient';

type QrData = {
  sessionId: string;
  token: string;
  code: string;
  windowIndex: number;
  expiresAtMs: number;
  secondsLeft: number;
  presentCount: number;
  status: string;
};

type PresentStudent = {
  studentId: string;
  studentCode: string | null;
  studentFullNameFr: string;
  studentFullNameAr: string;
  scannedAt: string | null;
  status?: string;
};

export function AttendanceQrView({ sessionId, onClosed }: { sessionId: string; onClosed: () => void }) {
  const [qr, setQr] = useState<QrData | null>(null);
  const [left, setLeft] = useState(60);
  const [present, setPresent] = useState<PresentStudent[]>([]);
  const [error, setError] = useState<string | null>(null);

  async function fetchQr() {
    const data = await apiRequest<QrData>(`/attendance/sessions/${sessionId}/qr`);
    setQr(data);
    setLeft(data.secondsLeft);
  }

  async function fetchPresent() {
    const data = await apiRequest<{ present: PresentStudent[] }>(`/attendance/sessions/${sessionId}`);
    // Records now include absences too: the QR view lists presents only.
    setPresent(data.present.filter((s) => !s.status || s.status === 'present'));
  }

  useEffect(() => {
    let cancelled = false;
    fetchQr().catch((e) => !cancelled && setError(e instanceof Error ? e.message : 'Error'));
    fetchPresent().catch(() => {});
    const poll = setInterval(() => {
      fetchQr().catch(() => {});
      fetchPresent().catch(() => {});
    }, 5000);
    const tick = setInterval(() => setLeft((v) => (v <= 1 ? 60 : v - 1)), 1000);
    return () => { cancelled = true; clearInterval(poll); clearInterval(tick); };
  }, [sessionId]);

  async function closeSession() {
    await apiRequest(`/attendance/sessions/${sessionId}/close`, { method: 'POST' });
    onClosed();
  }

  if (error) return <p className="text-sm text-red-600">{error}</p>;
  if (!qr) return <p className="text-sm text-slate-500">Loading...</p>;

  return (
    <div className="rounded-2xl bg-white border border-slate-200 p-6 shadow-sm space-y-4">
      <div className="flex items-center justify-between">
        <h3 className="text-lg font-semibold">QR الحضور — يتبدل كل 60 ثانية</h3>
        <button onClick={closeSession} className="rounded-lg bg-red-600 text-white px-3 py-1.5 text-xs font-medium">إغلاق الحصة</button>
      </div>
      <div className="flex flex-col items-center gap-3">
        <QRCodeSVG value={qr.token} size={256} />
        <p className="text-xl font-mono font-bold tracking-widest" dir="ltr">{qr.code}</p>
        <p className="text-sm text-slate-600">متبقي: {left} ثانية — حاضرين: {qr.presentCount}</p>
        <div className="w-full h-2 rounded bg-slate-200 overflow-hidden">
          <div className="h-full bg-indigo-600" style={{ width: `${(left / 60) * 100}%` }} />
        </div>
      </div>
      <div>
        <h4 className="font-semibold text-sm mb-2">الحاضرون ({present.length})</h4>
        {present.length === 0 ? <p className="text-sm text-slate-500">ما فماش حاضرين توا</p> : (
          <ul className="space-y-1 text-sm">
            {present.map((s) => <li key={s.studentId}>{s.studentFullNameFr} — {s.studentCode ?? ''}</li>)}
          </ul>
        )}
      </div>
    </div>
  );
}
