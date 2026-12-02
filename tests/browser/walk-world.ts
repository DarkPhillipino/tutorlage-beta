import type { Page, Route } from '@playwright/test';
import { signInFake } from './fixtures';

// A MADE-UP SIGNED-IN WORLD for looking at the screens on a desktop (PM line 151). The database is answered here; the people are made up. One learner
// (student), one parent with two learners, one tutor. The same world is used by the walk (desktop-walk.spec.ts) and by the two layout checks
// (desktop-layout.spec.ts), so what the checks measure is what the pictures show.

export type WalkRole = 'student' | 'parent' | 'tutor';

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
export const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
export const ME = '00000000-0000-4000-8000-000000000001';
const TUTOR = '55555555-5555-4555-8555-555555555555';
const SES = '44444444-4444-4444-8444-444444444444';
const inDays = (d: number) => new Date(Date.now() + d * 86_400_000).toISOString();
const NAMES: Record<WalkRole, string> = { student: 'Sam Learner', parent: 'Pat Parent', tutor: 'Thandi Mokoena' };

export interface WalkOptions {
  // the 2 Oceans name the PM saw cut off on the home and prices panels
  institution?: string | null;
  // notices in the bell
  // what /t/CODE shows: a page with everything, or the page the PM saw (no hours, no subjects approved yet)
  tutorPage?: 'full' | 'empty';
  // PM follow-up to line 151: the five price switches are ON in production (cents, slider, prices on requests, family price, receipts); answer as the database does with them on.
  switches?: boolean;
  // on the request screen: a price the family may name only ('named'), or the tutor's own price as well ('tutor')
  requestPrice?: 'named' | 'tutor' | 'tutor-only';
  notices?: { id: string; type: string; title: string; body: string; created_at: string; read_at: string | null }[];
}

const SLIDER_POINTS = [[50, 15], [80, 22.4], [110, 28.6], [150, 36], [180, 40.5], [230, 47.725], [280, 53.2]].map(([price, rand]) => ({ price, rand }));
const cent = (o: Record<string, unknown>) => ({ at: '2026-12-10T10:00:00Z', kind: 'session_credit', amount: 226.8, wallet_rand: 227, carry_after: 60, lesson_start: '2026-12-10T08:00:00Z', note: null, ...o });
const waiting = (id: string, amount: number, share: number | null) => ({ id, subject_name: 'Mathematics', grade_level: 'Grade 10', requested_start: inDays(3), duration_hours: 1, level_id: '2C', tier_name: 'Academic Mentors', currency_code: 'ZAR', charged_amount: amount, level_commission_pct: share === null ? 19 : 25.38, exact_share: share, sent_to_you: false, expires_at: null });

export const LONG_SCHOOL = '2 Oceans Education Operations Company (Pty) Ltd';

const sessionRow = (id: string, status: string, when: string) => ({
  id, student_id: ME, tutor_id: TUTOR, scheduled_start: when, duration_hours: 1, status, meeting_url: null, ended_early_at: null, early_end_ack_at: null,
  profiles: { full_name: 'Sam Learner' }, tutor_profiles: { profiles: { full_name: 'Thandi Mokoena' } }, student_subject_enrollments: { subject_name: 'Mathematics' },
});

export const TERMS_NOTICES = [
  { id: 'n4', user_id: ME, type: 'terms_updated', title: 'We updated our Terms and Privacy Policy', body: 'Please read the new version.', created_at: inDays(0), read_at: null },
  { id: 'n3', user_id: ME, type: 'terms_updated', title: 'We updated our Terms and Privacy Policy', body: 'Please read the new version.', created_at: inDays(-1), read_at: null },
  { id: 'n2', user_id: ME, type: 'terms_updated', title: 'We updated our Terms and Privacy Policy', body: 'Please read the new version.', created_at: inDays(-2), read_at: null },
  { id: 'n1', user_id: ME, type: 'terms_updated', title: 'We updated our Terms and Privacy Policy', body: 'Please read the new version.', created_at: inDays(-3), read_at: inDays(-3) },
];

// Registers the answers. Call BEFORE page.goto. Returns nothing; the newest registration wins, so a check may register its own afterwards.
export async function walkWorld(page: Page, role: WalkRole, o: WalkOptions = {}): Promise<void> {
  await signInFake(page);
  const school = o.institution === undefined ? LONG_SCHOOL : o.institution;
  const schoolRow = school ? { id: 'aaaaaaaa-0000-4000-8000-000000000001', name: school } : null;
  const learners = [
    { student_id: '44444444-4444-4444-8444-444444444440', relationship: 'mother', can_book_sessions: true, student_profiles: { first_name: 'Sipho', surname: 'Madeup', grade_level: 'Grade 9', institution_id: schoolRow?.id ?? null, schools_institutions: schoolRow ? { name: schoolRow.name } : null } },
    { student_id: '44444444-4444-4444-8444-444444444441', relationship: 'mother', can_book_sessions: true, student_profiles: { first_name: 'Lerato', surname: 'Madeup', grade_level: 'Grade 5', institution_id: null, schools_institutions: null } },
  ];
  await page.route(/\.(supabase\.co|workers\.dev)\//, async (route: Route) => {
    const req = route.request(); const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    const one = (req.headers()['accept'] ?? '').includes('vnd.pgrst.object');
    const rows = (list: unknown[]) => route.fulfill(json(one ? (list[0] ?? null) : list));
    if (rpc === 'public_tutor_page' || rpc === 'tutor_page_times') {
      const empty = o.tutorPage === 'empty';
      if (rpc === 'tutor_page_times') return route.fulfill(json({ now_ok: false, days: empty ? [] : [{ date: new Date(Date.now() + 3 * 86_400_000).toISOString().slice(0, 10), times: ['08:00', '08:30'] }] }));
      return route.fulfill(json({
        code: 'LINEO', first_name: 'Lineo', level_id: '2D', level_name: 'Academic Mentors', tier_line: null, price: 290, currency: 'ZAR',
        basis: { kind: 'credential', label: 'Student teacher enrolled in a B.Ed or PGCE (proof of enrolment)' }, discount: { percent: 10, lessons: 3 },
        subjects: empty ? [] : [{ subject: 'Mathematics', min_grade: 'Grade 4', max_grade: 'Grade 9' }, { subject: 'Natural Sciences', min_grade: 'Grade 4', max_grade: 'Grade 9' }],
        hours: empty ? null : 'Monday to Friday, 3pm to 9pm', taking_requests: !empty, photo: null,
      }));
    }
    if (o.switches) {
      const body = req.method() === 'POST' ? (req.postDataJSON() as Record<string, unknown> | null) : null;
      if (rpc === 'my_price_options') return route.fulfill(json({ open: true, level: '2C', min: 50, max: 280, chosen: null, points: SLIDER_POINTS }));
      if (rpc === 'request_price_options') return route.fulfill(json(o.requestPrice ? { open: true, tutor_price: o.requestPrice === 'named' ? null : 150, named: o.requestPrice !== 'tutor-only', min: 50, max: 180 } : { open: false }));
      if (rpc === 'available_requests_for_tutor') return route.fulfill(json([waiting('r-named', 120, 89.55), waiting('r-plain', 280, null)]));
      if (rpc === 'family_named_requests') return route.fulfill(json([{ id: 'r-named', price_rand: 120 }]));
      if (rpc === 'my_tutor_cents') return route.fulfill(json({ carry_cents: 20, lines: [cent({ kind: 'closing_round_up', amount: 0.8, wallet_rand: 1, carry_after: 0, lesson_start: null }), cent({ kind: 'refund_reversal', amount: -113.4, wallet_rand: -114, carry_after: 20 }), cent({ amount: 0.4, wallet_rand: 0, carry_after: 60, lesson_start: '2026-12-08T08:00:00Z' }), cent({})] }));
      if (rpc === 'my_lesson_receipt_lines') return route.fulfill(json(((body?.p_sessions as string[] | undefined) ?? []).map((id) => ({ session_id: id, tutor_name: 'Thandi N Mokoena', fee_rand: 53.2, fee_given_up: false }))));
      if (rpc === 'wallet_open') return route.fulfill(json(true));
      if (rpc === 'card_checkout_available' || rpc === 'wallet_online_available') return route.fulfill(json(false));
      if (/\/rest\/v1\/wallets/.test(url)) { const row = { available_rand: 400, held_rand: 0 }; return route.fulfill(json(one ? row : [row])); }
      if (rpc === 'available_price_levels') return route.fulfill(json([{ level_id: '1A', tier_id: 1, tier_name: 'Foundation', price: 180, currency_code: 'ZAR', tutors: 3 }]));
      if (/\/rest\/v1\/sub_tier_definitions/.test(url)) return route.fulfill(json([{ id: '1A', tier_id: 1, max_allowed_rate: 180, min_hours: 0, min_rating: 0, min_repeat_rate_pct: 0, min_written_reviews: 0, min_distinct_students_uplift: 0, required_grade_uplift_pct: 0, tier_definitions: { public_name: 'Foundation', positioning_quote: 'Where every tutor starts.', currency_code: 'ZAR' } }]));
    }
    if (/\/rest\/v1\/profiles\?/.test(url)) return rows([{ id: ME, full_name: NAMES[role], role, avatar_url: null }]);
    if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
    if (rpc === 'my_date_of_birth') return route.fulfill(json(role === 'parent' ? '1980-02-02' : role === 'tutor' ? '1990-05-05' : '2000-01-01'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: 'THANDI', can_be_public: true, is_public: true }));
    if (rpc === 'my_receipt_details') return route.fulfill(json({ open: true, name: null, address: null, account_name: 'Thandi Mokoena' }));
    if (/\/rest\/v1\/notifications/.test(url)) return route.fulfill(json(o.notices ?? []));
    if (/\/rest\/v1\/parent_student_links/.test(url)) {
      if (req.method() === 'HEAD') return route.fulfill({ status: 200, headers: { ...CORS, 'content-range': `*/${role === 'parent' ? 2 : 0}` } });
      return route.fulfill(json(role === 'parent' ? learners : []));
    }
    if (/\/rest\/v1\/guardian_consents/.test(url)) return route.fulfill(json(role === 'parent' ? learners.map((l) => ({ learner_profile_id: l.student_id, withdrawn_at: null })) : []));
    if (/\/rest\/v1\/student_profiles/.test(url)) return rows([{ id: ME, first_name: 'Sam', surname: 'Learner', grade_level: 'Grade 9', school_id: schoolRow?.id ?? null, institution_id: schoolRow?.id ?? null, schools_institutions: schoolRow ? { name: schoolRow.name } : null }]);
    if (/\/rest\/v1\/schools_institutions/.test(url)) return rows(schoolRow ? [{ id: schoolRow.id, name: schoolRow.name, institution_type: 'school', curricula: { name: 'CAPS' } }] : []);
    if (/\/rest\/v1\/grade_levels/.test(url)) return rows(Array.from({ length: 12 }, (_, i) => ({ name: `Grade ${i + 1}`, id: i + 1 })));
    if (/\/rest\/v1\/tutor_profiles/.test(url) && role !== 'tutor') return route.fulfill(json(one ? null : []));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) return rows([{ id: ME, headline: 'Maths', hourly_rate: 280, currency_code: 'ZAR', is_verified: true, onboarding_status: 'verified', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: '2C', repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Thandi Mokoena', avatar_url: null }, tutor_subject_competencies: [], tier_definitions: null, schools_institutions: null }]);
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return rows([{ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }]);
    if (/\/rest\/v1\/sessions/.test(url)) {
      if (/status=neq\.scheduled/.test(url)) return route.fulfill(json([]));
      return route.fulfill(json([sessionRow(SES, 'scheduled', inDays(3))]));
    }
    if (/\/rest\/v1\//.test(url)) return route.fulfill(json(one ? null : []));
    return route.fulfill(json(rpc ? null : {}));
  });
}

// The made-up school used by the name checks.
export const SCHOOL = LONG_SCHOOL;
