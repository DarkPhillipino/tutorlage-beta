import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake } from './fixtures';
import { PHONE } from './mobile';

// TWO LEFTOVERS OF THE 28 NOV ORDER (PM line 125), on a finished build with a database answered here (made-up people): the family's Cancelled list says which
// lesson was not refunded; a grade the family picks on a booking page stays when the learner's own grade arrives late.
test.use({ viewport: PHONE });
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
const json = (body: unknown) => ({ status: 200, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const TUTOR = '22222222-2222-4222-8222-222222222222';
const daysAgo = (n: number) => new Date(Date.now() - n * 86_400_000).toISOString();

async function base(page: Page, more: (url: string, rpc: string | undefined, route: Route) => Promise<boolean>) {
  await signInFake(page);
  await page.route(/\.(supabase\.co|workers\.dev)\//, async (route: Route) => {
    const request = route.request(); const url = request.url();
    const one = (request.headers()['accept'] ?? '').includes('vnd.pgrst.object');
    const rows = (list: unknown[]) => route.fulfill(json(one ? (list[0] ?? null) : list));
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (await more(url, rpc, route)) return undefined;
    if (/\/rest\/v1\/profiles\?/.test(url)) return rows([{ id: ME, full_name: 'Browser Test', role: 'student', avatar_url: null }]);
    if (rpc === 'my_date_of_birth') return route.fulfill(json('2000-01-01'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    return route.fulfill(json(rpc ? null : []));
  });
}

test('the Cancelled list: a lesson cancelled on the day says it was not refunded, the other only that it was cancelled', async ({ page, problems }) => {
  const lesson = (id: string, subject: string, n: number) => ({ id, student_id: ME, tutor_id: TUTOR, scheduled_start: daysAgo(n), duration_hours: 1, status: 'cancelled_by_student', meeting_url: null, ended_early_at: null, early_end_ack_at: null,
    profiles: { full_name: 'Sam Learner' }, tutor_profiles: { profiles: { full_name: 'Thandi Mokoena' } }, student_subject_enrollments: { subject_name: subject } });
  const asked: string[] = [];
  await base(page, async (url, rpc, route) => {
    if (rpc === 'my_unrefunded_cancellations') { asked.push(route.request().postData() ?? ''); await route.fulfill(json([{ session_id: 's-kept' }])); return true; }
    if (/\/rest\/v1\/sessions/.test(url)) { await route.fulfill(json([lesson('s-kept', 'Mathematics', 1), lesson('s-back', 'Geography', 5)])); return true; }
    return false;
  });
  await page.goto('/?view=sessions');
  const row = (subject: string) => page.locator('div.bg-white.rounded-2xl.p-4', { hasText: `${subject} with` });
  await expect(row('Mathematics')).toContainText('cancelled on the day · not refunded', { timeout: 15_000 });
  await expect(row('Geography')).toContainText('cancelled');
  await expect(row('Geography')).not.toContainText('not refunded');
  expect(asked[0]).toContain('s-kept');
  expect(problems.pageErrors.filter((e) => !/due to access control checks/.test(e))).toEqual([]);
});

test('a grade picked on the booking page stays when the learner\'s own grade arrives afterwards', async ({ page }) => {
  let release: () => void = () => undefined;
  const late = new Promise<void>((resolve) => { release = resolve; });
  const PAGE = { code: 'TESSA', first_name: 'Tessa', level_id: '2C', level_name: 'Academic Mentors', tier_line: null, price: 280, currency: 'ZAR', basis: { kind: 'credential', label: 'Student teacher' }, discount: null,
    subjects: [{ subject: 'Geography', min_grade: 'Grade 8', max_grade: 'Grade 12' }], hours: 'Saturday and Sunday, 8am to 5pm', taking_requests: true, photo: null, books_on_confirm: true, tutor_id: TUTOR };
  const GRADES = ['Grade R', ...Array.from({ length: 12 }, (_, i) => `Grade ${i + 1}`)].map((name) => ({ name }));
  let answered = false;
  await base(page, async (url, rpc, route) => {
    if (rpc === 'tutor_booking_page' || rpc === 'public_tutor_page') { await route.fulfill(json(PAGE)); return true; }
    if (rpc === 'tutor_page_times') { await route.fulfill(json({ now_ok: false, days: [] })); return true; }
    if (/\/rest\/v1\/grade_levels/.test(url)) { await route.fulfill(json(GRADES)); return true; }
    if (/\/rest\/v1\/student_profiles/.test(url)) { await late; answered = true; await route.fulfill(json({ grade_level: 'Grade 10' })); return true; }
    return false;
  });
  await page.goto('/t/TESSA/book');
  await page.getByLabel('Subject', { exact: true }).selectOption('Geography', { timeout: 15_000 });
  const grade = page.getByLabel('Grade', { exact: true });
  await grade.selectOption('Grade 11');
  release();
  await expect.poll(() => answered).toBe(true);
  await page.waitForTimeout(500);
  await expect(grade).toHaveValue('Grade 11');
});
