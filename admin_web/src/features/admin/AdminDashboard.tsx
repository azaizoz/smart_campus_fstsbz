import { FormEvent, useCallback, useEffect, useState } from 'react';
import { Calendar, GraduationCap, LifeBuoy, Megaphone, Plus, Search, Trash2, Users, UtensilsCrossed } from 'lucide-react';
import {
  Course,
  Department,
  Group,
  Room,
  TimetableEntry,
  UserProfile,
  UserRole,
} from '../../contracts/types';
import { DAYS_LABEL, formatMinute, Locale, T } from '../../i18n/translations';
import { apiRequest } from '../../services/apiClient';
import { FtouriSection } from './FtouriSection';
import { AnnouncementsSection } from './AnnouncementsSection';
import { ClubsSection } from './ClubsSection';
import { ExamsSection } from './ExamsSection';
import { SupportSection } from './SupportSection';

interface AdminDashboardProps {
  locale: Locale;
}

function parseTimeToMinutes(hhmm: string): number {
  const [h, m] = hhmm.split(':').map(Number);
  return h * 60 + m;
}

export function AdminDashboard({ locale }: AdminDashboardProps) {
  const t = T[locale];
  const [tab, setTab] = useState<'users' | 'timetable' | 'ftouri' | 'announcements' | 'support' | 'clubs' | 'exams'>('users');
  const [users, setUsers] = useState<UserProfile[]>([]);
  const [userSearch, setUserSearch] = useState('');
  const [userRoleFilter, setUserRoleFilter] = useState<'all' | UserRole>('all');
  const [departments, setDepartments] = useState<Department[]>([]);
  const [groups, setGroups] = useState<Group[]>([]);
  const [courses, setCourses] = useState<Course[]>([]);
  const [entries, setEntries] = useState<TimetableEntry[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);

  // Create user form
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('DemoPassword2026!');
  const [fullNameFr, setFullNameFr] = useState('');
  const [fullNameAr, setFullNameAr] = useState('');
  const [role, setRole] = useState<UserRole>('student');
  const [departmentId, setDepartmentId] = useState('dept-info');
  const [groupId, setGroupId] = useState('grp-l2-info-g1');
  const [studentCode, setStudentCode] = useState('');

  // Create timetable slot form
  const [courseId, setCourseId] = useState('');
  const [slotGroupId, setSlotGroupId] = useState('');
  const [roomLabel, setRoomLabel] = useState('');
  const [freeRooms, setFreeRooms] = useState<Room[]>([]);
  const [dayOfWeek, setDayOfWeek] = useState(1);
  const [startTime, setStartTime] = useState('08:30');
  const [endTime, setEndTime] = useState('10:00');
  const [sessionType, setSessionType] = useState<'CM' | 'TD' | 'TP'>('CM');
  const [slotProfessorId, setSlotProfessorId] = useState('');

  const loadAll = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const [usersRes, refRes, ttRes] = await Promise.all([
        apiRequest<{ users: UserProfile[] }>('/admin/users'),
        apiRequest<{ departments: Department[]; groups: Group[]; courses: Course[] }>(
          '/academics/reference',
        ),
        apiRequest<{ entries: TimetableEntry[] }>('/timetable'),
      ]);
      setUsers(usersRes.users);
      setDepartments(refRes.departments);
      setGroups(refRes.groups);
      setCourses(refRes.courses);
      setEntries(ttRes.entries);
      if (!courseId && refRes.courses.length > 0) {
        setCourseId(refRes.courses[0].id);
        setSlotGroupId(refRes.courses[0].groupIds[0] ?? '');
        setSlotProfessorId(refRes.courses[0].professorId ?? '');
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Failed to load data');
    } finally {
      setLoading(false);
    }
  }, [courseId]);

  useEffect(() => {
    loadAll();
  }, [loadAll]);

  const loadFreeRooms = useCallback(async () => {
    try {
      const res = await apiRequest<{ freeRooms: Room[] }>(
        `/rooms/free-weekly?dayOfWeek=${dayOfWeek}&start=${startTime}&end=${endTime}`,
      );
      setFreeRooms(res.freeRooms);
      setRoomLabel((prev) => {
        if (prev && res.freeRooms.some((r) => r.code === prev)) return prev;
        return res.freeRooms[0]?.code ?? '';
      });
    } catch {
      setFreeRooms([]);
    }
  }, [dayOfWeek, startTime, endTime]);

  useEffect(() => {
    loadFreeRooms();
  }, [loadFreeRooms]);

  // Professors of the selected course's department (its specialty),
  // always including the course's own professor.
  const selectedCourse = courses.find((c) => c.id === courseId);
  const normalizeSearch = (value: string) =>
    value
      .toLowerCase()
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .trim();
  const userQuery = normalizeSearch(userSearch);
  const visibleUsers = users.filter(
    (u) =>
      (userRoleFilter === 'all' || u.role === userRoleFilter) &&
      (userQuery.length === 0 ||
        [u.fullNameFr, u.fullNameAr, u.email, u.studentCode ?? '', u.groupId ?? ''].some(
          (field) => normalizeSearch(field).includes(userQuery),
        )),
  );

  const slotProfessors = users.filter(
    (u) =>
      u.role === 'professor' &&
      u.isActive &&
      (u.departmentId === selectedCourse?.departmentId || u.uid === selectedCourse?.professorId),
  );

  async function handleCreateUser(e: FormEvent) {
    e.preventDefault();
    setError(null);
    try {
      await apiRequest('/admin/users', {
        method: 'POST',
        body: JSON.stringify({
          email: email.trim(),
          password,
          fullNameFr: fullNameFr.trim(),
          fullNameAr: fullNameAr.trim(),
          role,
          departmentId,
          groupId: role === 'student' ? groupId : null,
          studentCode: role === 'student' ? studentCode.trim() || null : null,
          preferredLocale: locale,
        }),
      });
      setEmail('');
      setFullNameFr('');
      setFullNameAr('');
      setStudentCode('');
      await loadAll();
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error creating user');
    }
  }

  async function handleToggleUserStatus(user: UserProfile) {
    setError(null);
    try {
      await apiRequest(`/admin/users/${user.uid}`, {
        method: 'PATCH',
        body: JSON.stringify({ isActive: !user.isActive }),
      });
      await loadAll();
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error updating user');
    }
  }

  async function handleCreateSlot(e: FormEvent) {
    e.preventDefault();
    setError(null);
    try {
      await apiRequest('/admin/timetable', {
        method: 'POST',
        body: JSON.stringify({
          courseId,
          professorId: slotProfessorId || undefined,
          groupId: slotGroupId,
          roomLabel: roomLabel.trim(),
          dayOfWeek: Number(dayOfWeek),
          startMinute: parseTimeToMinutes(startTime),
          endMinute: parseTimeToMinutes(endTime),
          sessionType,
          semester: 'S1-2026',
        }),
      });
      await loadAll();
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error creating timetable slot');
    }
  }

  async function handleDeleteSlot(id: string) {
    setError(null);
    try {
      await apiRequest(`/admin/timetable/${id}`, { method: 'DELETE' });
      await loadAll();
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error deactivating slot');
    }
  }

  return (
    <div className="space-y-6">
      <div className="flex gap-2 border-b border-slate-200 pb-3">
        <button
          type="button"
          onClick={() => setTab('users')}
          className={`inline-flex items-center gap-2 rounded-lg px-4 py-2 text-sm font-medium ${
            tab === 'users'
              ? 'bg-indigo-600 text-white'
              : 'bg-white text-slate-700 border border-slate-200'
          }`}
        >
          <Users className="h-4 w-4" />
          {t.adminTabUsers}
        </button>
        <button
          type="button"
          onClick={() => setTab('timetable')}
          className={`inline-flex items-center gap-2 rounded-lg px-4 py-2 text-sm font-medium ${
            tab === 'timetable'
              ? 'bg-indigo-600 text-white'
              : 'bg-white text-slate-700 border border-slate-200'
          }`}
        >
          <Calendar className="h-4 w-4" />
          {t.adminTabTimetable}
        </button>
        <button
          type="button"
          onClick={() => setTab('ftouri')}
          className={`inline-flex items-center gap-2 rounded-lg px-4 py-2 text-sm font-medium ${
            tab === 'ftouri'
              ? 'bg-indigo-600 text-white'
              : 'bg-white text-slate-700 border border-slate-200'
          }`}
        >
          <UtensilsCrossed className="h-4 w-4" />
          Ftouri
        </button>
        <button
          type="button"
          onClick={() => setTab('announcements')}
          className={`inline-flex items-center gap-2 rounded-lg px-4 py-2 text-sm font-medium ${
            tab === 'announcements'
              ? 'bg-indigo-600 text-white'
              : 'bg-white text-slate-700 border border-slate-200'
          }`}
        >
          <Megaphone className="h-4 w-4" />
          {locale === 'ar' ? 'الإعلانات' : 'Annonces'}
        </button>
        <button
          type="button"
          onClick={() => setTab('support')}
          className={`inline-flex items-center gap-2 rounded-lg px-4 py-2 text-sm font-medium ${
            tab === 'support'
              ? 'bg-indigo-600 text-white'
              : 'bg-white text-slate-700 border border-slate-200'
          }`}
        >
          <LifeBuoy className="h-4 w-4" />
          {locale === 'ar' ? 'الدعم' : 'Support'}
        </button>
        <button
          type="button"
          onClick={() => setTab('clubs')}
          className={`inline-flex items-center gap-2 rounded-lg px-4 py-2 text-sm font-medium ${
            tab === 'clubs'
              ? 'bg-indigo-600 text-white'
              : 'bg-white text-slate-700 border border-slate-200'
          }`}
        >
          <Users className="h-4 w-4" />
          {locale === 'ar' ? 'النوادي' : 'Clubs'}
        </button>
        <button
          type="button"
          onClick={() => setTab('exams')}
          className={`inline-flex items-center gap-2 rounded-lg px-4 py-2 text-sm font-medium ${
            tab === 'exams'
              ? 'bg-indigo-600 text-white'
              : 'bg-white text-slate-700 border border-slate-200'
          }`}
        >
          <GraduationCap className="h-4 w-4" />
          {locale === 'ar' ? 'الامتحانات' : 'Examens'}
        </button>
      </div>

      {error && (
        <div className="rounded-lg bg-red-50 border border-red-200 px-4 py-3 text-sm text-red-700">
          {error}
        </div>
      )}

      {loading && <p className="text-sm text-slate-500">{t.loading}</p>}

      {tab === 'users' && (
        <div className="grid gap-6 lg:grid-cols-3">
          <form
            onSubmit={handleCreateUser}
            className="rounded-2xl bg-white border border-slate-200 p-5 space-y-3 shadow-sm"
          >
            <h3 className="font-semibold text-slate-900 flex items-center gap-2">
              <Plus className="h-4 w-4 text-indigo-600" />
              {t.createAccount}
            </h3>
            <input
              type="email"
              required
              dir="ltr"
              placeholder={t.email}
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm"
            />
            <input
              type="password"
              required
              minLength={8}
              dir="ltr"
              placeholder={t.password}
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm"
            />
            <input
              type="text"
              required
              placeholder={t.fullNameFr}
              value={fullNameFr}
              onChange={(e) => setFullNameFr(e.target.value)}
              className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm"
            />
            <input
              type="text"
              required
              dir="rtl"
              placeholder={t.fullNameAr}
              value={fullNameAr}
              onChange={(e) => setFullNameAr(e.target.value)}
              className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm"
            />
            <div className="grid grid-cols-2 gap-2">
              <select
                value={role}
                onChange={(e) => setRole(e.target.value as UserRole)}
                className="rounded-lg border border-slate-300 px-3 py-2 text-sm"
              >
                <option value="student">{t.roleStudent}</option>
                <option value="professor">{t.roleProfessor}</option>
                <option value="admin">{t.roleAdmin}</option>
              </select>
              <select
                value={departmentId}
                onChange={(e) => setDepartmentId(e.target.value)}
                className="rounded-lg border border-slate-300 px-3 py-2 text-sm"
              >
                {departments.map((d) => (
                  <option key={d.id} value={d.id}>
                    {d.code}
                  </option>
                ))}
              </select>
            </div>
            {role === 'student' && (
              <>
                <select
                  value={groupId}
                  onChange={(e) => setGroupId(e.target.value)}
                  className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm"
                >
                  {groups.map((g) => (
                    <option key={g.id} value={g.id}>
                      {g.code}
                    </option>
                  ))}
                </select>
                <input
                  type="text"
                  placeholder={t.studentCode}
                  value={studentCode}
                  onChange={(e) => setStudentCode(e.target.value)}
                  className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm"
                />
              </>
            )}
            <button
              type="submit"
              disabled={freeRooms.length === 0}
              className="w-full rounded-lg bg-indigo-600 px-4 py-2 text-sm font-semibold text-white hover:bg-indigo-700 disabled:opacity-50"
            >
              {t.createAccount}
            </button>
          </form>

          <div className="lg:col-span-2 rounded-2xl bg-white border border-slate-200 p-5 shadow-sm overflow-x-auto">
            <div className="mb-4 flex flex-wrap gap-2">
              {(
                [
                  { value: 'all', label: locale === 'ar' ? 'الكل' : 'Tous', count: users.length },
                  { value: 'student', label: t.roleStudent, count: users.filter((u) => u.role === 'student').length },
                  { value: 'professor', label: t.roleProfessor, count: users.filter((u) => u.role === 'professor').length },
                  { value: 'admin', label: t.roleAdmin, count: users.filter((u) => u.role === 'admin').length },
                ] as const
              ).map(({ value, label, count }) => (
                <button
                  key={value}
                  type="button"
                  onClick={() => setUserRoleFilter(value)}
                  className={`rounded-full px-3.5 py-1.5 text-sm font-medium transition ${
                    userRoleFilter === value
                      ? 'bg-indigo-600 text-white'
                      : 'border border-slate-300 bg-white text-slate-700 hover:bg-slate-50'
                  }`}
                >
                  {label} ({count})
                </button>
              ))}
            </div>
            <div className="relative mb-4">
              <Search className="pointer-events-none absolute start-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-400" />
              <input
                type="search"
                value={userSearch}
                onChange={(event) => setUserSearch(event.target.value)}
                placeholder={
                  locale === 'ar'
                    ? 'ابحث بالاسم أو رقم التسجيل (matricule)…'
                    : 'Rechercher par nom ou matricule…'
                }
                className="w-full rounded-lg border border-slate-300 bg-white py-2 ps-9 pe-3 text-sm text-slate-900 outline-none focus:border-indigo-500 focus:ring-2 focus:ring-indigo-100"
              />
            </div>
            <table className="w-full text-sm text-start">
              <thead className="border-b border-slate-200 text-xs text-slate-500 uppercase">
                <tr>
                  <th className="py-2 px-2 text-start">{t.fullNameFr}</th>
                  <th className="py-2 px-2 text-start">{t.role}</th>
                  <th className="py-2 px-2 text-start">{t.group}</th>
                  <th className="py-2 px-2 text-start">Status</th>
                  <th className="py-2 px-2 text-end">Action</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100">
                {visibleUsers.length === 0 ? (
                  <tr>
                    <td colSpan={5} className="py-6 px-2 text-center text-slate-400">
                      {locale === 'ar' ? 'لا توجد نتائج' : 'Aucun résultat'}
                    </td>
                  </tr>
                ) : (
                  visibleUsers.map((u) => (
                    <tr key={u.uid}>
                      <td className="py-2.5 px-2">
                        <div className="font-medium text-slate-900">
                          {locale === 'ar' ? u.fullNameAr : u.fullNameFr}
                        </div>
                        <div className="text-xs text-slate-500" dir="ltr">
                          {u.email}
                        </div>
                        {u.studentCode && (
                          <div className="text-xs text-slate-400" dir="ltr">
                            {u.studentCode}
                          </div>
                        )}
                      </td>
                      <td className="py-2.5 px-2 capitalize">{u.role}</td>
                      <td className="py-2.5 px-2">{u.groupId ?? '—'}</td>
                      <td className="py-2.5 px-2">
                        <span
                          className={`inline-flex rounded-full px-2 py-0.5 text-xs font-medium ${
                            u.isActive
                              ? 'bg-emerald-100 text-emerald-800'
                              : 'bg-slate-200 text-slate-700'
                          }`}
                        >
                          {u.isActive ? t.active : t.disabled}
                        </span>
                      </td>
                      <td className="py-2.5 px-2 text-end">
                        <button
                          type="button"
                          onClick={() => handleToggleUserStatus(u)}
                          className="rounded-md border border-slate-300 px-2.5 py-1 text-xs hover:bg-slate-50"
                        >
                          {t.toggleStatus}
                        </button>
                      </td>
                    </tr>
                  ))
                )}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {tab === 'timetable' && (
        <div className="grid gap-6 lg:grid-cols-3">
          <form
            onSubmit={handleCreateSlot}
            className="rounded-2xl bg-white border border-slate-200 p-5 space-y-3 shadow-sm"
          >
            <h3 className="font-semibold text-slate-900 flex items-center gap-2">
              <Plus className="h-4 w-4 text-indigo-600" />
              {t.addSlot}
            </h3>
            <select
              value={courseId}
              onChange={(e) => {
                const nextId = e.target.value;
                setCourseId(nextId);
                const found = courses.find((c) => c.id === nextId);
                if (found?.groupIds[0]) setSlotGroupId(found.groupIds[0]);
                if (found?.professorId) setSlotProfessorId(found.professorId);
              }}
              className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm"
            >
              {courses.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.code} — {locale === 'ar' ? c.titleAr : c.titleFr}
                </option>
              ))}
            </select>
            <select
              value={slotGroupId}
              onChange={(e) => setSlotGroupId(e.target.value)}
              className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm"
            >
              {groups.map((g) => (
                <option key={g.id} value={g.id}>
                  {g.code}
                </option>
              ))}
            </select>
            <label className="block text-xs font-medium text-slate-500">{t.roleProfessor}</label>
            <select
              value={slotProfessorId}
              onChange={(e) => setSlotProfessorId(e.target.value)}
              className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm"
            >
              {slotProfessors.map((u) => (
                  <option key={u.uid} value={u.uid}>
                    {locale === 'ar' ? u.fullNameAr : u.fullNameFr}
                  </option>
                ))}
            </select>
            <select
              value={roomLabel}
              onChange={(e) => setRoomLabel(e.target.value)}
              className="w-full rounded-lg border border-slate-300 px-3 py-2 text-sm"
            >
              {freeRooms.length === 0 && (
                <option value="">
                  {locale === 'ar'
                    ? 'لا توجد قاعات فارغة في هذا الوقت'
                    : 'Aucune salle libre à cet horaire'}
                </option>
              )}
              {freeRooms.map((r) => (
                <option key={r.id} value={r.code}>
                  {r.code} — {r.nameFr}
                </option>
              ))}
            </select>
            <div className="grid grid-cols-2 gap-2">
              <select
                value={dayOfWeek}
                onChange={(e) => setDayOfWeek(Number(e.target.value))}
                className="rounded-lg border border-slate-300 px-3 py-2 text-sm"
              >
                {[1, 2, 3, 4, 5, 6].map((d) => (
                  <option key={d} value={d}>
                    {DAYS_LABEL[locale][d]}
                  </option>
                ))}
              </select>
              <select
                value={sessionType}
                onChange={(e) => setSessionType(e.target.value as 'CM' | 'TD' | 'TP')}
                className="rounded-lg border border-slate-300 px-3 py-2 text-sm"
              >
                <option value="CM">CM</option>
                <option value="TD">TD</option>
                <option value="TP">TP</option>
              </select>
            </div>
            <div className="grid grid-cols-2 gap-2" dir="ltr">
              <input
                type="time"
                value={startTime}
                onChange={(e) => setStartTime(e.target.value)}
                className="rounded-lg border border-slate-300 px-3 py-2 text-sm"
              />
              <input
                type="time"
                value={endTime}
                onChange={(e) => setEndTime(e.target.value)}
                className="rounded-lg border border-slate-300 px-3 py-2 text-sm"
              />
            </div>
            <button
              type="submit"
              className="w-full rounded-lg bg-indigo-600 px-4 py-2 text-sm font-semibold text-white hover:bg-indigo-700"
            >
              {t.addSlot}
            </button>
          </form>

          <div className="lg:col-span-2 rounded-2xl bg-white border border-slate-200 p-5 space-y-3 shadow-sm">
            {entries.length === 0 && <p className="text-sm text-slate-500">{t.noEntries}</p>}
            {entries.map((entry) => (
              <div
                key={entry.id}
                className="flex items-center justify-between gap-3 rounded-xl border border-slate-200 p-3 bg-slate-50"
              >
                <div>
                  <div className="text-xs font-semibold text-indigo-600">
                    {entry.courseCode} · {entry.sessionType} · {entry.groupId}
                  </div>
                  <div className="font-medium text-slate-900">
                    {locale === 'ar' ? entry.courseTitleAr : entry.courseTitleFr}
                  </div>
                  <div className="text-xs text-slate-600">
                    {DAYS_LABEL[locale][entry.dayOfWeek]} ·{' '}
                    <span dir="ltr">
                      {formatMinute(entry.startMinute)}-{formatMinute(entry.endMinute)}
                    </span>{' '}
                    · {entry.roomLabel}
                  </div>
                </div>
                <button
                  type="button"
                  onClick={() => handleDeleteSlot(entry.id)}
                  title={t.deactivate}
                  className="rounded-lg border border-red-200 bg-red-50 p-2 text-red-600 hover:bg-red-100"
                >
                  <Trash2 className="h-4 w-4" />
                </button>
              </div>
            ))}
          </div>
        </div>
      )}

      {tab === 'ftouri' && <FtouriSection locale={locale} />}
      {tab === 'announcements' && <AnnouncementsSection locale={locale} />}
      {tab === 'support' && <SupportSection locale={locale} />}
      {tab === 'clubs' && <ClubsSection locale={locale} />}
      {tab === 'exams' && <ExamsSection locale={locale} />}
    </div>
  );
}
