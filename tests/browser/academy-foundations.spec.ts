import { mkdirSync } from 'node:fs';
import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake, screenSizes } from './fixtures';

// ACADEMY PHASE 1B (PM line 210 (2)): the dashboard card and the Foundations page at /academy, on a finished build with a made-up tutor. Every answer of the database is given
// here, in the shapes the real functions return (the proof on the dev database, rolled back). The course words and questions are made up: the real ones are not in the public
// repository. With ACADEMY_SHOTS=<folder> the pictures are saved there.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const SHOTS = process.env.ACADEMY_SHOTS;
const SIZES = screenSizes([[375, 812], [1280, 585], [1920, 1080]]);
const TEXT = '## A made-up heading\n\nThis is made-up lesson text for the test, long enough to wrap onto a second line on a phone and on a small laptop screen.\n\n- one made-up point about teaching one learner well;\n- a second made-up point.\n\n> **Example.** A made-up learner asks a made-up question. Answer kindly and keep to the lesson.';

type World = { live: boolean; read: Set<string>; passed: boolean; submitted: number; calls: string[]; args: Record<string, unknown[]> };
const world = (over: Partial<World> = {}): World => ({ live: true, read: new Set(), passed: false, submitted: 0, calls: [], args: {}, ...over });

const UNITS = [1, 2, 3].map((n) => ({ id: `u${n}`, sequence: n, title: `Made-up part ${n}`, minutes: 10, required: true, content: TEXT }));
const questions = Array.from({ length: 10 }, (_, i) => ({ n: i + 1, question: `Made-up question ${i + 1}: what should a tutor do when something made-up happens?`, options: ['The careful thing', 'A careless thing', 'Another careless thing', 'Nothing at all'] }));

function list(w: World) {
  if (!w.live) return { available: false };
  const f = (code: string, title: string, over: Record<string, unknown> = {}) => ({ code, version: 1, title, minutes: 30, can_test_out: code !== 'f06', units_total: 3, units_done: 0, knowledge_passed: false, practical_passed: false, done: false, reviews_due: 0, ...over });
  return {
    available: true, foundations_done: false,
    courses: [
      f('f01', 'Made-up Foundations one', { units_done: w.read.size, knowledge_passed: w.passed }),
      f('f02', 'Made-up Foundations two'),
      f('at01', 'Made-up advanced course', { can_test_out: false }),
    ],
  };
}
function detail(w: World, code: string) {
  if (!w.live) return { available: false };
  return {
    available: true, code, version: 1, title: 'Made-up Foundations one', minutes: 30, can_test_out: true, pass_pct: 80, requires_safeguarding: false,
    units: UNITS.map((u) => ({ ...u, completed: w.read.has(u.id) })),
    knowledge_passed: w.passed, practical_passed: false, done: false, last_attempt: null, needs_readiness: false, remediation: [], reviews_due: [],
  };
}

async function open(page: Page, w: World) {
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request();
    const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc) { w.calls.push(rpc); (w.args[rpc] ??= []).push(req.postDataJSON?.() ?? null); }
    if (rpc === 'my_academy_courses') return route.fulfill(json(list(w)));
    if (rpc === 'my_academy_course') return route.fulfill(json(detail(w, req.postDataJSON().p_code)));
    if (rpc === 'complete_my_academy_unit') { w.read.add(req.postDataJSON().p_unit); return route.fulfill(json(null)); }
    if (rpc === 'start_my_academy_assessment') return route.fulfill(json({ attempt_id: 'attempt-1', questions }));
    if (rpc === 'submit_my_academy_assessment') {
      const answers: number[] = req.postDataJSON().p_answers;
      const score = answers.filter((a) => a === 0).length;
      w.submitted++;
      w.passed = score === 10;
      return route.fulfill(json({ route: 'course', passed: w.passed, score, total: 10, pass_pct: 80, critical_passed: true, failed_objectives: w.passed ? [] : ['o1'], practical_next: w.passed, wrong: w.passed ? [] : [{ n: 1, question: questions[0].question, explanation: 'A made-up explanation of the right answer.', critical: false, objective: 'o1' }] }));
    }
    if (rpc === 'log_my_academy_event') return route.fulfill(json(null));
    if (rpc === 'safeguarding_enforcement_on') return route.fulfill(json(false));
    if (rpc === 'my_safeguarding_dashboard') return route.fulfill(json({ show: false }));
    if (rpc === 'my_safeguarding_form') return route.fulfill(json({ open: false }));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1996-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (rpc === 'my_price_options') return route.fulfill(json({ open: false }));
    if (rpc === 'wallet_open') return route.fulfill(json(false));
    if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: 'TESSA', can_be_public: true, is_public: false }));
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Tessa Madeup', role: 'tutor', avatar_url: null }]));
    if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) {
      return route.fulfill(json({ id: ME, headline: 'Maths Tutor', hourly_rate: 100, currency_code: 'ZAR', is_verified: true, onboarding_status: 'approved', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: '2C', repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Tessa Madeup', avatar_url: null }, tutor_subject_competencies: [{ id: 's1', subject_name: 'Mathematics', curriculum: 'CAPS', min_grade_level: 'Grade 8', max_grade_level: 'Grade 10', verification_status: 'verified' }], tier_definitions: { id: 2, public_name: 'Student Teacher', min_rate: 200, max_rate: 300 }, schools_institutions: null }));
    }
    if (/\/rest\/v1\/tutor_availability/.test(url)) return route.fulfill(json([{ id: 'a1', day_of_week: 1, start_time: '09:00:00', end_time: '17:00:00' }]));
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
    return route.fulfill(json(rpc ? null : []));
  });
}

const sideways = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
async function shot(page: Page, name: string, fullPage = true) {
  if (!SHOTS) return;
  mkdirSync(SHOTS, { recursive: true });
  await page.screenshot({ path: `${SHOTS}/${name}.png`, fullPage });
}
const real = (errors: string[]) => errors.filter((e) => !/status of 404/.test(e));
const crashes = (errors: string[]) => errors.filter((e) => !/due to access control checks/.test(e));

test('the list shows the Foundations courses and keeps advanced training separate and optional', async ({ page, problems }) => {
  const w = world();
  await open(page, w);
  await page.goto('/academy');
  const root = page.locator('[data-academy]');
  await expect(root.locator('[data-academy-course]')).toHaveCount(3, { timeout: 15_000 });
  await expect(root.getByRole('list', { name: 'Foundations courses' }).locator('[data-academy-course]')).toHaveCount(2);
  await expect(root.getByRole('heading', { name: 'Advanced training' })).toBeVisible();
  await expect(root).toContainText('Optional. You do not need these before your first lesson.');
  await expect(root.locator('[data-academy-course="at01"]')).toBeVisible();
  for (const [width, height] of SIZES) {
    await page.setViewportSize({ width, height });
    expect(await sideways(page), `list sideways at ${width}`).toBeLessThanOrEqual(1);
    await shot(page, `list-${width}`);
  }
  expect(crashes(problems.pageErrors)).toEqual([]);
  expect(real(problems.consoleErrors)).toEqual([]);
});

test('a tutor reads three parts, misses the check once, then passes and is told the practical is next', async ({ page, problems }) => {
  const w = world();
  await open(page, w);
  await page.goto('/academy');
  await page.locator('[data-academy-course="f01"] button').click();
  const root = page.locator('[data-academy]');
  await expect(root.locator('[data-academy-unit]')).toBeVisible({ timeout: 15_000 });
  for (const [width, height] of SIZES) {
    await page.setViewportSize({ width, height });
    expect(await sideways(page), `unit sideways at ${width}`).toBeLessThanOrEqual(1);
    await shot(page, `unit-${width}`);
  }
  await page.setViewportSize({ width: 1280, height: 585 });
  for (let i = 1; i <= 3; i++) {
    await expect(root.getByRole('heading', { name: `Made-up part ${i}` })).toBeVisible();
    await root.locator('[data-academy-unit] button').first().click();
  }
  await expect(root.locator('[data-academy-start]')).toContainText('Knowledge check');
  await expect(root.getByRole('button', { name: 'Skip ahead and take the check' })).toBeVisible();
  await shot(page, 'start-1280');
  await root.getByRole('button', { name: 'Start the knowledge check' }).click();
  const fieldsets = root.locator('fieldset');
  await expect(fieldsets).toHaveCount(10);
  const answer = async (wrongFirst: boolean) => {
    for (let i = 0; i < 10; i++) await fieldsets.nth(i).locator('input').nth(wrongFirst && i === 0 ? 1 : 0).check();
    await root.getByRole('button', { name: /Send my answers/ }).click();
  };
  await answer(true);
  await expect(root.locator('[data-academy-result]')).toContainText('9 of 10');
  await expect(root.locator('[data-academy-result]')).toContainText('A made-up explanation of the right answer.');
  await shot(page, 'result-1280');
  expect(w.submitted).toBe(1);
  expect(crashes(problems.pageErrors)).toEqual([]);
  expect(real(problems.consoleErrors)).toEqual([]);
});

test('with the academy switch off nothing shows, and the page says it is not open yet', async ({ page, problems }) => {
  const w = world({ live: false });
  await open(page, w);
  await page.goto('/');
  await page.getByRole('banner').getByRole('button', { name: 'Teach' }).click();
  await expect.poll(() => w.calls.includes('my_academy_courses'), { timeout: 15_000 }).toBe(true);
  await expect(page.locator('[data-academy-card]')).toHaveCount(0);
  await expect(page.locator('body')).not.toContainText(/academy/i);
  await page.goto('/academy');
  await expect(page.locator('[data-academy]')).toContainText('not open yet', { timeout: 15_000 });
  expect(crashes(problems.pageErrors)).toEqual([]);
  expect(real(problems.consoleErrors)).toEqual([]);
});

test('the dashboard card appears when the courses are open and opens the page', async ({ page, problems }) => {
  const w = world();
  await open(page, w);
  await page.goto('/');
  await page.getByRole('banner').getByRole('button', { name: 'Teach' }).click();
  const card = page.locator('[data-academy-card]');
  await expect(card).toBeVisible({ timeout: 15_000 });
  for (const [width, height] of SIZES) {
    await page.setViewportSize({ width, height });
    expect(await sideways(page), `card sideways at ${width}`).toBeLessThanOrEqual(1);
    await card.scrollIntoViewIfNeeded();
    await shot(page, `card-${width}`, false);
  }
  await card.getByRole('button').first().click();
  await expect(page).toHaveURL(/\/academy$/);
  expect(crashes(problems.pageErrors)).toEqual([]);
  expect(real(problems.consoleErrors)).toEqual([]);
});
