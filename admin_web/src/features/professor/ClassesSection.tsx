import { useCallback, useEffect, useState } from 'react';
import {
  AlertTriangle,
  ArrowLeft,
  Calendar,
  Check,
  ChevronLeft,
  ChevronRight,
  Clock,
  MapPin,
  QrCode,
  RefreshCw,
  Users,
  X,
} from 'lucide-react';
import { DAYS_LABEL, formatMinute, Locale, T } from '../../i18n/translations';
import { apiRequest } from '../../services/apiClient';
import { AttendanceQrView } from './AttendanceQrView';

/**
 * Classes & Présence (conception 09): the professor's classes (group x
 * course), each opening a per-session presence sheet backed by
 * /attendance/classes, /attendance/sheet, /attendance/mark,
 * /attendance/sheet/mark-all and /attendance/sheet/validate.
 * Presences and absences are recorded in the DB at QR close / validation.
 */

interface ClassEntry {
  timetableEntryId: string;
  dayOfWeek: number;
  startMinute: number;
  endMinute: number;
  roomLabel: string;
  sessionType: string;
}

interface ProfessorClass {
  groupId: string;
  groupCode: string;
  groupNameFr: string;
  groupNameAr: string;
  courseId: string;
  courseCode: string;
  courseTitleFr: string;
  courseTitleAr: string;
  studentCount: number;
  presenceRate: number | null;
  entries: ClassEntry[];
  nextSession: (ClassEntry & { date: string }) | null;
}

type MarkStatus = 'present' | 'absent' | 'unmarked';

interface SheetStudent {
  uid: string;
  studentCode: string | null;
  fullNameFr: string;
  fullNameAr: string;
  status: MarkStatus;
  source: 'qr' | 'manual' | null;
  scannedAt: string | null;
  absenceTotal: number;
}

interface Sheet {
  timetableEntryId: string;
  sessionDate: string;
  courseId: string;
  courseCode: string;
  courseTitleFr: string;
  courseTitleAr: string;
  groupId: string;
  roomLabel: string;
  sessionType: string;
  dayOfWeek: number;
  startMinute: number;
  endMinute: number;
  cancelled: boolean;
  session: {
    id: string;
    status: string;
    source: string;
    presentCount: number;
    absentCount: number;
    validatedAt: string | null;
  } | null;
  summary: { present: number; absent: number; unmarked: number; total: number };
  students: SheetStudent[];
}

function todayStr(): string {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Africa/Tunis',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(new Date());
}

function isoWeekday(dateStr: string): number {
  const [y, m, d] = dateStr.split('-').map(Number);
  const js = new Date(Date.UTC(y, m - 1, d)).getUTCDay();
  return js === 0 ? 7 : js;
}

function shiftDate(dateStr: string, days: number): string {
  const [y, m, d] = dateStr.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d + days)).toISOString().slice(0, 10);
}

function lastOccurrence(dayOfWeek: number): string {
  const today = todayStr();
  const delta = (isoWeekday(today) - dayOfWeek + 7) % 7;
  return shiftDate(today, -delta);
}

function classKey(cls: ProfessorClass): string {
  return `${cls.groupId}_${cls.courseId}`;
}

export function ClassesSection({ locale }: { locale: Locale }) {
  const t = T[locale];
  const [classes, setClasses] = useState<ProfessorClass[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [selectedKey, setSelectedKey] = useState<string | null>(null);
  const [entryId, setEntryId] = useState<string | null>(null);
  const [sheetDate, setSheetDate] = useState<string>(todayStr());
  const [sheet, setSheet] = useState<Sheet | null>(null);
  const [sheetLoading, setSheetLoading] = useState(false);
  const [busy, setBusy] = useState<string | null>(null);
  const [qrSessionId, setQrSessionId] = useState<string | null>(null);

  const loadClasses = useCallback(async () => {
    const res = await apiRequest<{ classes: ProfessorClass[] }>('/attendance/classes');
    setClasses(res.classes);
  }, []);

  useEffect(() => {
    let cancelled = false;
    loadClasses()
      .catch((err) => {
        if (!cancelled) setError(err instanceof Error ? err.message : 'Error');
      })
      .finally(() => {
        if (!cancelled) setLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [loadClasses]);

  const selected = classes.find((c) => classKey(c) === selectedKey) ?? null;

  const loadSheet = useCallback(async (id: string, date: string) => {
    setSheetLoading(true);
    try {
      const res = await apiRequest<{ sheet: Sheet }>(
        `/attendance/sheet?timetableEntryId=${encodeURIComponent(id)}&date=${date}`,
      );
      setSheet(res.sheet);
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error');
    } finally {
      setSheetLoading(false);
    }
  }, []);

  useEffect(() => {
    if (entryId) loadSheet(entryId, sheetDate);
  }, [entryId, sheetDate, loadSheet]);

  function openClass(cls: ProfessorClass) {
    const entry =
      cls.entries.find((e) => e.timetableEntryId === cls.nextSession?.timetableEntryId) ??
      cls.entries[0];
    setSelectedKey(classKey(cls));
    setQrSessionId(null);
    setSheet(null);
    if (entry) {
      setEntryId(entry.timetableEntryId);
      setSheetDate(lastOccurrence(entry.dayOfWeek));
    }
  }

  function backToClasses() {
    setSelectedKey(null);
    setEntryId(null);
    setSheet(null);
    setQrSessionId(null);
    loadClasses().catch(() => {});
  }

  function pickEntry(entry: ClassEntry) {
    setQrSessionId(null);
    setEntryId(entry.timetableEntryId);
    setSheetDate(lastOccurrence(entry.dayOfWeek));
  }

  async function runAction(key: string, action: () => Promise<{ sheet: Sheet }>) {
    setBusy(key);
    try {
      const res = await action();
      setSheet(res.sheet);
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error');
    } finally {
      setBusy(null);
    }
  }

  function mark(student: SheetStudent, status: MarkStatus) {
    if (!entryId) return;
    const next: MarkStatus = student.status === status ? 'unmarked' : status;
    runAction(student.uid, () =>
      apiRequest<{ sheet: Sheet }>('/attendance/mark', {
        method: 'PUT',
        body: JSON.stringify({
          timetableEntryId: entryId,
          sessionDate: sheetDate,
          studentId: student.uid,
          status: next,
        }),
      }),
    );
  }

  function markAll() {
    if (!entryId) return;
    runAction('all', () =>
      apiRequest<{ sheet: Sheet }>('/attendance/sheet/mark-all', {
        method: 'POST',
        body: JSON.stringify({ timetableEntryId: entryId, sessionDate: sheetDate }),
      }),
    );
  }

  function validate() {
    if (!entryId) return;
    runAction('validate', () =>
      apiRequest<{ sheet: Sheet }>('/attendance/sheet/validate', {
        method: 'POST',
        body: JSON.stringify({ timetableEntryId: entryId, sessionDate: sheetDate }),
      }),
    );
  }

  async function openQr() {
    if (!entryId) return;
    setBusy('qr');
    try {
      const res = await apiRequest<{ session: { id: string } }>('/attendance/sessions', {
        method: 'POST',
        body: JSON.stringify({ timetableEntryId: entryId, sessionDate: sheetDate }),
      });
      setQrSessionId(res.session.id);
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error');
    } finally {
      setBusy(null);
    }
  }

  function rateColor(rate: number): string {
    if (rate >= 80) return 'bg-emerald-800';
    if (rate >= 60) return 'bg-amber-700';
    return 'bg-red-600';
  }

  if (!selected) {
    return (
      <section className="rounded-2xl bg-white border border-slate-200 p-6 shadow-sm">
        <div className="flex items-center gap-2 mb-4">
          <Users className="h-5 w-5 text-indigo-600" />
          <h3 className="text-lg font-semibold text-slate-900">{t.classesTitle}</h3>
        </div>
        {loading && <p className="text-sm text-slate-500">{t.loading}</p>}
        {error && <p className="text-sm text-red-600">{error}</p>}
        {!loading && !error && classes.length === 0 && (
          <p className="text-sm text-slate-500">{t.noClasses}</p>
        )}
        <div className="grid gap-3 md:grid-cols-2">
          {classes.map((cls) => (
            <button
              key={classKey(cls)}
              type="button"
              onClick={() => openClass(cls)}
              className="rounded-xl border border-slate-200 p-4 bg-slate-50/70 flex flex-col gap-2 text-start hover:border-indigo-200"
            >
              <div className="flex items-center justify-between gap-2">
                <span className="rounded-md bg-indigo-100 px-2 py-0.5 text-xs font-semibold text-indigo-800">
                  {cls.groupCode}
                </span>
                <span className="text-xs font-semibold uppercase tracking-wide text-indigo-600">
                  {cls.courseCode}
                </span>
              </div>
              <h4 className="font-semibold text-slate-900">
                {locale === 'ar' ? cls.courseTitleAr : cls.courseTitleFr}
              </h4>
              <div className="flex flex-wrap items-center gap-4 text-xs text-slate-600">
                <span className="inline-flex items-center gap-1">
                  <Users className="h-3.5 w-3.5" />
                  {cls.studentCount} {t.studentsLabel}
                </span>
                {cls.nextSession && (
                  <span className="inline-flex items-center gap-1">
                    <Calendar className="h-3.5 w-3.5" />
                    {t.nextSessionLabel}: {DAYS_LABEL[locale][cls.nextSession.dayOfWeek]}{' '}
                    <span dir="ltr">{cls.nextSession.date}</span>
                  </span>
                )}
                {cls.nextSession && (
                  <span className="inline-flex items-center gap-1" dir="ltr">
                    <Clock className="h-3.5 w-3.5" />
                    {formatMinute(cls.nextSession.startMinute)} -{' '}
                    {formatMinute(cls.nextSession.endMinute)}
                  </span>
                )}
                {cls.nextSession && (
                  <span className="inline-flex items-center gap-1">
                    <MapPin className="h-3.5 w-3.5" />
                    {cls.nextSession.roomLabel}
                  </span>
                )}
              </div>
              <div className="mt-1">
                {cls.presenceRate === null ? (
                  <p className="text-xs text-slate-500">
                    {t.presenceRateLabel}: {t.noRateYet}
                  </p>
                ) : (
                  <>
                    <div className="flex items-center justify-between text-xs text-slate-600">
                      <span>{t.presenceRateLabel}</span>
                      <span className="font-semibold text-slate-900">{cls.presenceRate}%</span>
                    </div>
                    <div className="mt-1 h-2 rounded bg-slate-200 overflow-hidden">
                      <div
                        className={`h-full ${rateColor(cls.presenceRate)}`}
                        style={{ width: `${cls.presenceRate}%` }}
                      />
                    </div>
                  </>
                )}
              </div>
            </button>
          ))}
        </div>
      </section>
    );
  }

  const isToday = sheetDate === todayStr();
  const sessionOpen = sheet?.session?.status === 'open';
  const validated = Boolean(sheet?.session?.validatedAt) && sheet?.summary.unmarked === 0;

  return (
    <div className="space-y-4">
      <section className="rounded-2xl bg-white border border-slate-200 p-6 shadow-sm">
        <button
          type="button"
          onClick={backToClasses}
          className="inline-flex items-center gap-1 text-sm font-medium text-indigo-600"
        >
          <ArrowLeft className="h-4 w-4" />
          {t.backToClasses}
        </button>

        <div className="mt-3 flex flex-wrap items-center gap-3">
          <span className="rounded-md bg-indigo-100 px-2 py-0.5 text-xs font-semibold text-indigo-800">
            {selected.groupCode}
          </span>
          <h3 className="text-lg font-semibold text-slate-900">
            {locale === 'ar' ? selected.courseTitleAr : selected.courseTitleFr}
          </h3>
          <span className="text-xs font-semibold uppercase tracking-wide text-indigo-600">
            {selected.courseCode}
          </span>
        </div>

        {selected.entries.length > 1 && (
          <div className="mt-4 flex flex-wrap gap-2">
            {selected.entries.map((entry) => (
              <button
                key={entry.timetableEntryId}
                type="button"
                onClick={() => pickEntry(entry)}
                className={`rounded-lg px-3 py-1.5 text-xs font-medium ${
                  entryId === entry.timetableEntryId
                    ? 'bg-indigo-600 text-white'
                    : 'bg-white text-slate-700 border border-slate-200'
                }`}
              >
                {DAYS_LABEL[locale][entry.dayOfWeek]} · {entry.sessionType} ·{' '}
                <span dir="ltr">
                  {formatMinute(entry.startMinute)}-{formatMinute(entry.endMinute)}
                </span>{' '}
                · {entry.roomLabel}
              </button>
            ))}
          </div>
        )}

        <div className="mt-4 flex flex-wrap items-end gap-3">
          <label className="text-xs text-slate-600">
            {t.sessionDateLabel}
            <input
              type="date"
              value={sheetDate}
              onChange={(e) => e.target.value && setSheetDate(e.target.value)}
              className="mt-1 block rounded-md border border-slate-300 bg-white px-2 py-1.5 text-sm"
            />
          </label>
          <button
            type="button"
            onClick={() => setSheetDate(shiftDate(sheetDate, -7))}
            className="inline-flex items-center gap-1 rounded-lg bg-white border border-slate-300 px-3 py-1.5 text-xs font-medium"
          >
            <ChevronLeft className="h-3.5 w-3.5" />
            {t.prevSession}
          </button>
          <button
            type="button"
            onClick={() => setSheetDate(shiftDate(sheetDate, 7))}
            className="inline-flex items-center gap-1 rounded-lg bg-white border border-slate-300 px-3 py-1.5 text-xs font-medium"
          >
            {t.nextSessionBtn}
            <ChevronRight className="h-3.5 w-3.5" />
          </button>
          <button
            type="button"
            disabled={sheetLoading}
            onClick={() => entryId && loadSheet(entryId, sheetDate)}
            className="inline-flex items-center gap-1 rounded-lg bg-white border border-slate-300 px-3 py-1.5 text-xs font-medium"
          >
            <RefreshCw className="h-3.5 w-3.5" />
            {t.refreshLabel}
          </button>
          <span className="text-xs text-slate-600">
            {DAYS_LABEL[locale][isoWeekday(sheetDate)]}{' '}
            <span dir="ltr">{sheetDate}</span>
            {sheet && (
              <>
                {' · '}
                <span dir="ltr">
                  {formatMinute(sheet.startMinute)}-{formatMinute(sheet.endMinute)}
                </span>{' '}
                · {sheet.roomLabel} · {sheet.sessionType}
              </>
            )}
          </span>
        </div>

        {error && <p className="mt-3 text-sm text-red-600">{error}</p>}
        {sheetLoading && <p className="mt-3 text-sm text-slate-500">{t.loading}</p>}

        {sheet && !sheetLoading && (
          <>
            {sheet.cancelled ? (
              <div className="mt-4 rounded-lg bg-red-50 border border-red-200 p-3">
                <p className="text-sm font-medium text-red-700">{t.cancelledSessionLabel}</p>
              </div>
            ) : (
              <>
                <div className="mt-4 flex flex-wrap items-center gap-2">
                  <span className="rounded-full bg-emerald-100 px-3 py-1 text-xs font-medium text-emerald-800">
                    {t.presentsLabel}: {sheet.summary.present}
                  </span>
                  <span className="rounded-full bg-red-50 border border-red-200 px-3 py-1 text-xs font-medium text-red-700">
                    {t.absentsLabel}: {sheet.summary.absent}
                  </span>
                  <span className="rounded-full bg-slate-100 px-3 py-1 text-xs font-medium text-slate-600">
                    {t.unmarkedPluralLabel}: {sheet.summary.unmarked}
                  </span>
                  <span className="rounded-full bg-indigo-100 px-3 py-1 text-xs font-medium text-indigo-800">
                    {sessionOpen
                      ? t.sessionOpenLabel
                      : sheet.session
                        ? t.sessionClosedLabel
                        : t.noSessionYet}
                  </span>
                </div>

                <div className="mt-4 flex flex-wrap gap-2">
                  <button
                    type="button"
                    disabled={busy !== null || sheet.students.length === 0}
                    onClick={markAll}
                    className="inline-flex items-center gap-1 rounded-lg bg-emerald-100 text-emerald-800 px-3 py-1.5 text-xs font-medium disabled:opacity-50"
                  >
                    <Check className="h-3.5 w-3.5" />
                    {t.markAllPresent}
                  </button>
                  {validated ? (
                    <span className="inline-flex items-center gap-1 rounded-lg bg-indigo-100 text-indigo-800 px-3 py-1.5 text-xs font-medium">
                      <Check className="h-3.5 w-3.5" />
                      {t.sheetValidated}
                    </span>
                  ) : (
                    <button
                      type="button"
                      disabled={busy !== null || sheet.students.length === 0}
                      onClick={validate}
                      className="rounded-lg bg-indigo-600 text-white px-3 py-1.5 text-xs font-medium disabled:opacity-50"
                    >
                      {t.validateSheet}
                    </button>
                  )}
                  {isToday && !sessionOpen && !qrSessionId && (
                    <button
                      type="button"
                      disabled={busy !== null}
                      onClick={openQr}
                      className="inline-flex items-center gap-1 rounded-lg bg-white border border-slate-300 px-3 py-1.5 text-xs font-medium disabled:opacity-50"
                    >
                      <QrCode className="h-3.5 w-3.5" />
                      {t.openQrLabel}
                    </button>
                  )}
                </div>
              </>
            )}

            {qrSessionId && (
              <div className="mt-4">
                <AttendanceQrView
                  sessionId={qrSessionId}
                  onClosed={() => {
                    setQrSessionId(null);
                    if (entryId) loadSheet(entryId, sheetDate);
                    loadClasses().catch(() => {});
                  }}
                />
              </div>
            )}

            <div className="mt-4 divide-y divide-slate-200">
              {sheet.students.length === 0 && (
                <p className="py-3 text-sm text-slate-500">{t.noStudentsLabel}</p>
              )}
              {sheet.students.map((student) => (
                <div
                  key={student.uid}
                  className="flex flex-wrap items-center justify-between gap-3 py-3"
                >
                  <div className="min-w-0">
                    <p className="font-medium text-slate-900">
                      {locale === 'ar' ? student.fullNameAr : student.fullNameFr}
                    </p>
                    <p className="text-xs text-slate-500" dir="ltr">
                      {student.studentCode ?? ''}
                    </p>
                  </div>
                  <div className="flex flex-wrap items-center gap-2">
                    {student.absenceTotal > 0 && (
                      <span
                        className={`inline-flex items-center gap-1 text-xs ${
                          student.absenceTotal >= 3
                            ? 'font-semibold text-red-700'
                            : 'text-slate-500'
                        }`}
                      >
                        {student.absenceTotal >= 3 && <AlertTriangle className="h-3.5 w-3.5" />}
                        {student.absenceTotal} {t.absencesLabel}
                      </span>
                    )}
                    {student.source && (
                      <span
                        className={`rounded-md px-2 py-0.5 text-xs font-medium ${
                          student.source === 'qr'
                            ? 'bg-indigo-100 text-indigo-800'
                            : 'bg-amber-50 border border-amber-200 text-amber-700'
                        }`}
                      >
                        {student.source === 'qr' ? t.sourceQr : t.sourceManual}
                      </span>
                    )}
                    <div className="flex overflow-hidden rounded-lg border border-slate-300">
                      <button
                        type="button"
                        disabled={sheet.cancelled || busy !== null}
                        onClick={() => mark(student, 'present')}
                        className={`inline-flex items-center gap-1 px-3 py-1.5 text-xs font-medium disabled:opacity-50 ${
                          student.status === 'present'
                            ? 'bg-emerald-100 text-emerald-800'
                            : 'bg-white text-slate-600'
                        }`}
                      >
                        <Check className="h-3.5 w-3.5" />
                        {t.presentLabel}
                      </button>
                      <button
                        type="button"
                        disabled={sheet.cancelled || busy !== null}
                        onClick={() => mark(student, 'absent')}
                        className={`inline-flex items-center gap-1 px-3 py-1.5 text-xs font-medium disabled:opacity-50 ${
                          student.status === 'absent'
                            ? 'bg-red-50 text-red-700'
                            : 'bg-white text-slate-600'
                        }`}
                      >
                        <X className="h-3.5 w-3.5" />
                        {t.absentLabel}
                      </button>
                    </div>
                  </div>
                </div>
              ))}
            </div>
          </>
        )}
      </section>
    </div>
  );
}
