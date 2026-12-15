// PRACTICE PAGE for the recruitment standards stage 5 screens (PM line 174 (h) 5). Pretend data only: no database, no sign-in, nothing is sent anywhere.
//   npx --no-install vite --port 3199 --strictPort   then open http://localhost:3199/scripts/dev/standing-preview/?view=teaching  (or ?view=public, ?view=off)
// The pretend api keeps state while the page is open, so a dispute or a request to reopen can be sent and is then shown as waiting for an officer.
// The fixtures are the real answers the database gave in the rolled-back proof (scripts/dev/standing-screens-fixtures.json), with a suspended subject added.
import React from 'react';
import { createRoot } from 'react-dom/client';
import { MemoryRouter, Route, Routes } from 'react-router-dom';
import '../../../src/index.css';
import fx from '../standing-screens-fixtures.json';
import { StandingCards } from '../../../src/components/StandingCards';
import TutorPublicPage from '../../../src/pages/TutorPublicPage';
import {
  parseDisputable, parseRequests, parseStanding, parseWarning,
  type DisputableRating, type RequestsView, type StandingApi, type StandingView,
} from '../../../src/lib/standing';
import type { PublicPageClient } from '../../../src/lib/publicTutorPage';

const view = new URLSearchParams(location.search).get('view') ?? 'teaching';
const now = () => new Date().toISOString();

const standing: StandingView = (() => {
  const s = parseStanding(fx.standing)!;
  return {
    ...s,
    subjects: [
      ...s.subjects,
      { key: 'quilology', name: 'Quilology', status: 'suspended', reason: 'Three low ratings in a row and the lesson plans were not sent', minGrade: null, maxGrade: null, decidedAt: now(), completed: 9, rated: 7, warningCase: null },
      { key: 'mathematics', name: 'Mathematics', status: 'restricted', reason: 'Only the lower grades for now, while we look at the Grade 12 ratings', minGrade: 'Grade 8', maxGrade: 'Grade 10', decidedAt: now(), completed: 14, rated: 11, warningCase: null },
      { key: 'physical sciences', name: 'Physical Sciences', status: 'under_review', reason: 'Automatic review flag: 3 of the latest 10 ratings are 3 stars or below.', minGrade: null, maxGrade: null, decidedAt: now(), completed: 12, rated: 10, warningCase: null },
    ],
  };
})();
let requests: RequestsView = { reinstatements: [], disputes: parseRequests(fx.requests)!.disputes };
let ratings: DisputableRating[] = parseDisputable(fx.disputable);

const api: StandingApi = {
  standing: async () => (view === 'off' ? null : standing),
  requests: async () => requests,
  warning: async () => parseWarning(fx.warning),
  disputable: async () => ratings,
  async dispute(reviewId, ground, reason) {
    if (reason.trim().length < 20) throw new Error('Tell us what is wrong with this rating (at least 20 characters)');
    const r = ratings.find((x) => x.reviewId === reviewId)!;
    ratings = ratings.map((x) => (x.reviewId === reviewId ? { ...x, canDispute: false, disputeStatus: 'pending' } : x));
    requests = { ...requests, disputes: [{ id: crypto.randomUUID(), reviewId, rating: r.rating, subject: r.subject ?? '', ground, status: 'pending', askedAt: now(), decidedAt: null, answer: null }, ...requests.disputes] };
  },
  async reinstate(key, kind) {
    const s = standing.subjects.find((x) => x.key === key)!;
    requests = { ...requests, reinstatements: [{ id: crypto.randomUUID(), subject: s.name, kind, status: 'open', askedAt: now(), decidedAt: null, answer: null, monitoring: null }, ...requests.reinstatements] };
  },
};

const page = {
  code: 'ZZRS5DEMO', first_name: 'thandi', level_id: '2B', level_name: 'Associate 2B', price: 240, currency: 'ZAR',
  subjects: [{ subject: 'Zorology', min_grade: 'Grade 8', max_grade: 'Grade 12' }, { subject: 'Quilology', min_grade: 'Grade 4', max_grade: 'Grade 7' }],
  tier_line: null, basis: null, discount: null, hours: 'Weekday afternoons and Saturday mornings', taking_requests: true, books_on_confirm: true, plans: false, photo: null,
};
const client: PublicPageClient = {
  rpc: async (fn: string) => {
    if (fn === 'public_tutor_page') return { data: page, error: null };
    if (fn === 'public_tutor_ratings') return { data: new URLSearchParams(location.search).get('ratings') === 'none' ? { overall: null, subjects: [] } : { overall: { average: 4.3, count: 4 }, subjects: [{ subject: 'Zorology', average: 4.3, count: 4 }] }, error: null };
    return { data: null, error: null };
  },
};

function Teaching() {
  return (
    <div className="min-h-screen bg-[#FAF7F2] p-4 lg:p-8">
      <div className="max-w-md lg:max-w-6xl mx-auto w-full space-y-4" data-teaching-page>
        <h1 className="text-2xl font-extrabold text-[#0F172A]">Teaching</h1>
        <div className="teaching-columns lg:columns-2 lg:gap-6">
          <div className="bg-[#FAF7F2] rounded-2xl p-4 border border-slate-200 text-xs text-slate-500">(the level card that is already on the page)</div>
          <StandingCards api={api} />
          <div className="bg-[#FAF7F2] rounded-2xl p-4 border border-slate-200 text-xs text-slate-500">(the public page card that is already on the page)</div>
        </div>
      </div>
    </div>
  );
}

createRoot(document.getElementById('root')!).render(
  view === 'public' ? (
    <MemoryRouter initialEntries={['/t/ZZRS5DEMO']}>
      <Routes><Route path="/t/:code" element={<TutorPublicPage client={client} />} /></Routes>
    </MemoryRouter>
  ) : (
    <Teaching />
  ),
);
