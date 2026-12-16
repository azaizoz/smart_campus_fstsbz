import { useEffect, useState } from 'react';
import { Calendar, Clock, FileText, GraduationCap, MapPin, Users } from 'lucide-react';
import { TimetableEntry, UserProfile } from '../../contracts/types';
import { DAYS_LABEL, formatMinute, Locale, T } from '../../i18n/translations';
import { apiRequest } from '../../services/apiClient';
import { AttendanceQrView } from './AttendanceQrView';
import { GradesSection } from './GradesSection';
import { ProfessorExamsSection } from './ProfessorExamsSection';
import { ClassesSection } from './ClassesSection';

interface ProfessorDashboardProps {
  locale: Locale;
  profile: UserProfile;
}

interface ClassCancellation {
  id: string;
  timetableEntryId: string;
  occurrenceDate: string;
  reason?: string;
  courseCode: string;
}

function todayStr(): string {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Africa/Tunis',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(new Date());
}

function nextOccurrence(dayOfWeek: number): string {
  const [y, m, d] = todayStr().split('-').map(Number);
  const base = new Date(y, m - 1, d);
  for (let i = 0; i < 14; i++) {
    const dt = new Date(base);
    dt.setDate(base.getDate() + i);
    const js = dt.getDay() === 0 ? 7 : dt.getDay();
    if (js === dayOfWeek) {
      return `${dt.getFullYear()}-${String(dt.getMonth() + 1).padStart(2, '0')}-${String(dt.getDate()).padStart(2, '0')}`;
    }
  }
  return todayStr();
}

export function ProfessorDashboard({ locale, profile }: ProfessorDashboardProps) {
  const t = T[locale];
  const [entries, setEntries] = useState<TimetableEntry[]>([]);
  const [cancellations, setCancellations] = useState<ClassCancellation[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [activeSessionId, setActiveSessionId] = useState<string | null>(null);
  const [cancelEntryId, setCancelEntryId] = useState<string | null>(null);
  const [cancelDate, setCancelDate] = useState('');
  const [cancelReason, setCancelReason] = useState('');
  const [busy, setBusy] = useState(false);
  const [tab, setTab] = useState<'emploi' | 'devoirs' | 'notes' | 'classes'>('emploi');

  async function loadCancellations() {
    const res = await apiRequest<{ cancellations: ClassCancellation[] }>('/cancellations');
    setCancellations(res.cancellations.filter((c) => c.occurrenceDate >= todayStr()));
  }

  useEffect(() => {
    let cancelled = false;
    async function load() {
      try {
        const [res, _c] = await Promise.all([
          apiRequest<{ entries: TimetableEntry[] }>('/timetable'),
          loadCancellations(),
        ]);
        if (!cancelled) setEntries(res.entries);
      } catch (err) {
        if (!cancelled) setError(err instanceof Error ? err.message : 'Error');
      } finally {
        if (!cancelled) setLoading(false);
      }
    }
    load();
    return () => {
      cancelled = true;
    };
  }, []);

  async function openSession(timetableEntryId: string) {
    try {
      const res = await apiRequest<{ session: { id: string } }>('/attendance/sessions', {
        method: 'POST',
        body: JSON.stringify({ timetableEntryId }),
      });
      setActiveSessionId(res.session.id);
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error');
    }
  }

  function startCancel(entry: TimetableEntry) {
    setCancelEntryId(entry.id);
    setCancelDate(nextOccurrence(entry.dayOfWeek));
    setCancelReason('');
    setError(null);
  }

  async function confirmCancel(entry: TimetableEntry) {
    setBusy(true);
    try {
      await apiRequest('/cancellations', {
        method: 'POST',
        body: JSON.stringify({ timetableEntryId: entry.id, occurrenceDate: cancelDate, reason: cancelReason }),
      });
      await loadCancellations();
      setCancelEntryId(null);
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error');
    } finally {
      setBusy(false);
    }
  }

  async function restoreCancel(id: string) {
    setBusy(true);
    try {
      await apiRequest(`/cancellations/${id}`, { method: 'DELETE' });
      await loadCancellations();
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error');
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="space-y-6">
      <div className="rounded-xl bg-indigo-50 border border-indigo-200 p-4 flex items-center justify-between gap-4">
        <div>
          <h2 className="text-base font-semibold text-indigo-950">
            {locale === 'ar' ? profile.fullNameAr : profile.fullNameFr}
          </h2>
          <p className="text-xs text-indigo-700 mt-1">{t.profUpcomingNotice}</p>
        </div>
        <span className="inline-flex items-center rounded-full bg-indigo-100 px-3 py-1 text-xs font-medium text-indigo-800">
          {t.roleProfessor}
        </span>
      </div>

      {activeSessionId && (
        <AttendanceQrView sessionId={activeSessionId} onClosed={() => setActiveSessionId(null)} />
      )}

      <div className="flex flex-wrap gap-2 border-b border-slate-200 pb-3">
        {(
          [
            { key: 'emploi', label: t.profTabEmploi, Icon: Calendar },
            { key: 'devoirs', label: t.profTabDevoirs, Icon: FileText },
            { key: 'notes', label: t.profTabNotes, Icon: GraduationCap },
            { key: 'classes', label: t.profTabClasses, Icon: Users },
          ] as const
        ).map(({ key, label, Icon }) => (
          <button
            key={key}
            type="button"
            onClick={() => setTab(key)}
            className={`inline-flex items-center gap-2 rounded-lg px-4 py-2 text-sm font-medium ${
              tab === key
                ? 'bg-indigo-600 text-white'
                : 'bg-white text-slate-700 border border-slate-200'
            }`}
          >
            <Icon className="h-4 w-4" />
            {label}
          </button>
        ))}
      </div>

      {tab === 'emploi' && (
      <section className="rounded-2xl bg-white border border-slate-200 p-6 shadow-sm">
        <div className="flex items-center gap-2 mb-4">
          <Calendar className="h-5 w-5 text-indigo-600" />
          <h3 className="text-lg font-semibold text-slate-900">{t.profTabSchedule}</h3>
        </div>

        {loading && <p className="text-sm text-slate-500">{t.loading}</p>}
        {error && <p className="text-sm text-red-600">{error}</p>}

        {!loading && !error && entries.length === 0 && (
          <p className="text-sm text-slate-500">{t.noEntries}</p>
        )}

        <div className="grid gap-3 md:grid-cols-2">
          {entries.map((entry) => {
            const next = nextOccurrence(entry.dayOfWeek);
            const cancelled = cancellations.find(
              (c) => c.timetableEntryId === entry.id && c.occurrenceDate === next,
            );
            return (
              <div
                key={entry.id}
                className="rounded-xl border border-slate-200 p-4 bg-slate-50/70 flex flex-col gap-2"
              >
                <div className="flex items-center justify-between gap-2">
                  <span className="text-xs font-semibold uppercase tracking-wide text-indigo-600">
                    {entry.courseCode} · {entry.sessionType}
                  </span>
                  <span className="rounded-md bg-slate-200 px-2 py-0.5 text-xs font-medium text-slate-700">
                    {entry.groupId}
                  </span>
                </div>
                <h4 className="font-semibold text-slate-900">
                  {locale === 'ar' ? entry.courseTitleAr : entry.courseTitleFr}
                </h4>
                <div className="flex flex-wrap items-center gap-4 text-xs text-slate-600">
                  <span className="inline-flex items-center gap-1">
                    <Calendar className="h-3.5 w-3.5" />
                    {DAYS_LABEL[locale][entry.dayOfWeek]}
                  </span>
                  <span className="inline-flex items-center gap-1" dir="ltr">
                    <Clock className="h-3.5 w-3.5" />
                    {formatMinute(entry.startMinute)} - {formatMinute(entry.endMinute)}
                  </span>
                  <span className="inline-flex items-center gap-1">
                    <MapPin className="h-3.5 w-3.5" />
                    {entry.roomLabel}
                  </span>
                </div>

                {cancelled ? (
                  <div className="mt-2 rounded-lg bg-red-50 border border-red-200 p-3">
                    <p className="text-xs font-medium text-red-700">
                      ملغاة في {cancelled.occurrenceDate}
                      {cancelled.reason ? ` — ${cancelled.reason}` : ''}
                    </p>
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() => restoreCancel(cancelled.id)}
                      className="mt-2 rounded-lg bg-white border border-red-300 text-red-700 px-3 py-1.5 text-xs font-medium"
                    >
                      إرجاع الحصة
                    </button>
                  </div>
                ) : cancelEntryId === entry.id ? (
                  <div className="mt-2 rounded-lg bg-amber-50 border border-amber-200 p-3 flex flex-col gap-2">
                    <label className="text-xs text-slate-600">
                      التاريخ
                      <input
                        type="date"
                        value={cancelDate}
                        min={todayStr()}
                        onChange={(e) => setCancelDate(e.target.value)}
                        className="mt-1 w-full rounded-md border border-slate-300 px-2 py-1.5 text-xs"
                      />
                    </label>
                    <input
                      type="text"
                      value={cancelReason}
                      onChange={(e) => setCancelReason(e.target.value)}
                      placeholder="السبب (اختياري)"
                      className="w-full rounded-md border border-slate-300 px-2 py-1.5 text-xs"
                    />
                    <div className="flex gap-2">
                      <button
                        type="button"
                        disabled={busy || !cancelDate}
                        onClick={() => confirmCancel(entry)}
                        className="rounded-lg bg-red-600 text-white px-3 py-1.5 text-xs font-medium"
                      >
                        تأكيد الإلغاء
                      </button>
                      <button
                        type="button"
                        onClick={() => setCancelEntryId(null)}
                        className="rounded-lg bg-white border border-slate-300 px-3 py-1.5 text-xs font-medium"
                      >
                        تراجع
                      </button>
                    </div>
                  </div>
                ) : (
                  <div className="mt-2 flex gap-2">
                    <button
                      type="button"
                      onClick={() => openSession(entry.id)}
                      className="rounded-lg bg-indigo-600 text-white px-3 py-1.5 text-xs font-medium"
                    >
                      بدء الحضور QR
                    </button>
                    <button
                      type="button"
                      onClick={() => startCancel(entry)}
                      className="rounded-lg bg-white border border-slate-300 px-3 py-1.5 text-xs font-medium"
                    >
                      إلغاء الحصة
                    </button>
                  </div>
                )}
              </div>
            );
          })}
        </div>
      </section>
      )}

      {tab === 'devoirs' && <ProfessorExamsSection locale={locale} />}
      {tab === 'notes' && <GradesSection locale={locale} entries={entries} />}
      {tab === 'classes' && <ClassesSection locale={locale} />}
    </div>
  );
}
