import { useCallback, useEffect, useState } from 'react';
import { Users } from 'lucide-react';
import { Locale } from '../../i18n/translations';
import { apiRequest } from '../../services/apiClient';

interface Club {
  id: string;
  nameFr: string;
  nameAr: string;
  descriptionFr: string;
  descriptionAr: string;
  category: string;
  memberCount: number;
  isMember: boolean;
  isActive: boolean;
  createdByUid?: string | null;
  createdAt?: string | null;
  updatedAt?: string | null;
}

interface ClubMember {
  id: string;
  userId: string;
  fullNameFr: string;
  fullNameAr: string;
  studentCode: string | null;
  groupId: string | null;
  joinedAt: string | null;
}

const CATEGORIES = ['', 'tech', 'culture', 'sport', 'social', 'art', 'autre'];

export function ClubsSection({ locale }: { locale: Locale }) {
  const [items, setItems] = useState<Club[]>([]);
  const [membersByClub, setMembersByClub] = useState<Record<string, ClubMember[]>>({});
  const [expandedId, setExpandedId] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [msg, setMsg] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const isAr = locale === 'ar';

  const [nameFr, setNameFr] = useState('');
  const [nameAr, setNameAr] = useState('');
  const [descriptionFr, setDescriptionFr] = useState('');
  const [descriptionAr, setDescriptionAr] = useState('');
  const [category, setCategory] = useState('');

  const loadAll = useCallback(async () => {
    const res = await apiRequest<{ clubs: Club[] }>('/clubs');
    setItems(res.clubs);
  }, []);

  useEffect(() => {
    let cancelled = false;
    (async () => {
      try {
        await loadAll();
      } catch (err) {
        if (!cancelled) setError(err instanceof Error ? err.message : 'Error');
      } finally {
        if (!cancelled) setLoading(false);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [loadAll]);

  async function create() {
    if (!nameFr.trim() || !nameAr.trim()) {
      setError(isAr ? 'اسم النادي بالفرنسية والعربية إجباري' : 'Le nom du club en français et en arabe est obligatoire');
      return;
    }
    setBusy(true);
    try {
      await apiRequest('/clubs', {
        method: 'POST',
        body: JSON.stringify({
          nameFr: nameFr.trim(),
          nameAr: nameAr.trim(),
          descriptionFr: descriptionFr.trim(),
          descriptionAr: descriptionAr.trim(),
          category: category.trim(),
        }),
      });
      setMsg(isAr ? 'تم إنشاء النادي' : 'Club créé');
      setError(null);
      setNameFr('');
      setNameAr('');
      setDescriptionFr('');
      setDescriptionAr('');
      setCategory('');
      await loadAll();
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error');
    } finally {
      setBusy(false);
    }
  }

  async function remove(club: Club) {
    if (!window.confirm(isAr ? 'تحذف هذا النادي؟ (الأعضاء يبقاو مسجلين)' : 'Supprimer ce club ? (les membres restent inscrits)')) return;
    setBusy(true);
    try {
      await apiRequest(`/clubs/${club.id}`, { method: 'DELETE' });
      setError(null);
      await loadAll();
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error');
    } finally {
      setBusy(false);
    }
  }

  async function toggleMembers(club: Club) {
    if (expandedId === club.id) {
      setExpandedId(null);
      return;
    }
    setExpandedId(club.id);
    try {
      const res = await apiRequest<{ members: ClubMember[] }>(`/clubs/${club.id}/members`);
      setMembersByClub((prev) => ({ ...prev, [club.id]: res.members }));
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error');
    }
  }

  return (
    <div className="space-y-6">
      <section className="rounded-2xl bg-white border border-slate-200 p-6 shadow-sm">
        <div className="flex items-center gap-2 mb-4">
          <Users className="h-5 w-5 text-indigo-600" />
          <h3 className="text-lg font-semibold text-slate-900">
            {isAr ? 'نادي جديد' : 'Nouveau club'}
          </h3>
        </div>
        {error && <p className="text-sm text-red-600 mb-3">{error}</p>}
        {msg && <p className="text-sm text-green-700 mb-3">{msg}</p>}
        <div className="grid gap-3 md:grid-cols-2">
          <label className="text-xs text-slate-600">
            {isAr ? 'الاسم (فرنسية)' : 'Nom (français)'}
            <input
              type="text"
              value={nameFr}
              onChange={(e) => setNameFr(e.target.value)}
              className="mt-1 w-full rounded-md border border-slate-300 px-2 py-2 text-sm"
              dir="ltr"
            />
          </label>
          <label className="text-xs text-slate-600">
            {isAr ? 'الاسم (عربية)' : 'Nom (arabe)'}
            <input
              type="text"
              value={nameAr}
              onChange={(e) => setNameAr(e.target.value)}
              className="mt-1 w-full rounded-md border border-slate-300 px-2 py-2 text-sm"
            />
          </label>
          <label className="text-xs text-slate-600">
            {isAr ? 'الوصف (فرنسية)' : 'Description (français)'}
            <input
              type="text"
              value={descriptionFr}
              onChange={(e) => setDescriptionFr(e.target.value)}
              className="mt-1 w-full rounded-md border border-slate-300 px-2 py-2 text-sm"
              dir="ltr"
            />
          </label>
          <label className="text-xs text-slate-600">
            {isAr ? 'الوصف (عربية)' : 'Description (arabe)'}
            <input
              type="text"
              value={descriptionAr}
              onChange={(e) => setDescriptionAr(e.target.value)}
              className="mt-1 w-full rounded-md border border-slate-300 px-2 py-2 text-sm"
            />
          </label>
          <label className="text-xs text-slate-600">
            {isAr ? 'الفئة' : 'Catégorie'}
            <select
              value={category}
              onChange={(e) => setCategory(e.target.value)}
              className="mt-1 w-full rounded-md border border-slate-300 px-2 py-2 text-sm"
            >
              {CATEGORIES.map((c) => (
                <option key={c || 'none'} value={c}>
                  {c === '' ? (isAr ? '— بلا فئة —' : '— Sans catégorie —') : c}
                </option>
              ))}
            </select>
          </label>
        </div>
        <div className="mt-4">
          <button
            type="button"
            disabled={busy}
            onClick={create}
            className="rounded-lg bg-indigo-600 text-white px-4 py-2 text-sm font-medium"
          >
            {isAr ? 'إنشاء النادي' : 'Créer le club'}
          </button>
        </div>
      </section>

      <section className="rounded-2xl bg-white border border-slate-200 p-6 shadow-sm">
        <h3 className="text-lg font-semibold text-slate-900 mb-3">
          {isAr ? 'النوادي' : 'Clubs'} ({items.length})
        </h3>
        {loading && <p className="text-sm text-slate-500">...</p>}
        {!loading && items.length === 0 && <p className="text-sm text-slate-500">لا توجد نوادي بعد.</p>}
        <div className="divide-y divide-slate-100">
          {items.map((club) => {
            const members = membersByClub[club.id] ?? [];
            return (
              <div key={club.id} className={`py-3 ${club.isActive ? '' : 'opacity-50'}`}>
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <p className="text-sm font-medium text-slate-900">
                    {isAr ? club.nameAr : club.nameFr}
                    {club.category ? ` · ${club.category}` : ''}
                  </p>
                  <div className="flex items-center gap-2">
                    <span className="rounded-full bg-indigo-100 px-2 py-0.5 text-xs text-indigo-700">
                      {club.memberCount} {isAr ? 'عضو' : 'membres'}
                    </span>
                    {!club.isActive && (
                      <span className="rounded-full bg-slate-100 px-2 py-0.5 text-xs text-slate-600">
                        {isAr ? 'غير نشط' : 'Inactif'}
                      </span>
                    )}
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() => toggleMembers(club)}
                      className="rounded-lg bg-white border border-slate-300 px-2 py-1 text-xs"
                    >
                      {expandedId === club.id ? (isAr ? 'إخفاء الأعضاء' : 'Masquer') : (isAr ? 'الأعضاء' : 'Membres')}
                    </button>
                    <button
                      type="button"
                      disabled={busy}
                      onClick={() => remove(club)}
                      className="rounded-lg bg-white border border-red-300 text-red-600 px-2 py-1 text-xs"
                    >
                      {isAr ? 'حذف' : 'Supprimer'}
                    </button>
                  </div>
                </div>
                {(isAr ? club.descriptionAr : club.descriptionFr) && (
                  <p className="mt-1 text-sm text-slate-600">
                    {isAr ? club.descriptionAr : club.descriptionFr}
                  </p>
                )}
                {expandedId === club.id && (
                  <div className="mt-2 rounded-lg bg-slate-50 border border-slate-200 p-3">
                    {members.length === 0 ? (
                      <p className="text-xs text-slate-500">{isAr ? 'لا يوجد أعضاء بعد' : 'Aucun membre pour le moment'}</p>
                    ) : (
                      members.map((m) => (
                        <p key={m.id} className="text-xs text-slate-700 py-0.5">
                          {isAr ? m.fullNameAr : m.fullNameFr}
                          {m.studentCode ? ` (${m.studentCode})` : ''}
                          {m.groupId ? ` · ${m.groupId}` : ''}
                        </p>
                      ))
                    )}
                  </div>
                )}
              </div>
            );
          })}
        </div>
      </section>
    </div>
  );
}
