import { mkdirSync } from 'node:fs';
import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake, screenSizes } from './fixtures';

// SAFEGUARDING PHASES 4 and 5a (15 Dec 2026): the tutor's verification checklist on the Teaching page and the course at /safeguarding/course, on a finished build with
// a made-up tutor. Every answer of the database is given here, in the shapes the real functions returned on the dev database (rolled back). The course text and questions below are
// made up: the real ones are not in the public repository. With SAFEGUARDING_SHOTS=<folder> the pictures are saved there.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const SHOTS = process.env.SAFEGUARDING_SHOTS;
const SIZES = screenSizes([[375, 812], [1280, 585], [1920, 1080]]);
const TITLES = ['Professional boundaries', 'Communication with learners under 18', 'Recognising concerns', 'Online lessons and gaming safety', 'Privacy and learner information', 'Incident reporting and escalation'];
const TEXT = '## A made-up heading\n\nThis is made-up lesson text for the test, long enough to wrap onto a second line on a phone and on a small laptop screen.\n\n- one made-up point about staying professional with every learner;\n- a second made-up point.\n\n> **Example.** A made-up learner asks a made-up question. Answer kindly and keep to the lesson.\n\n| What it is | What you do |\n|---|---|\n| A made-up case | A made-up action |';

type World = { dashboard: Record<string, unknown> | null; live: boolean; done: Set<string>; passed: boolean; attempts: number; calls: string[] };
const world = (over: Partial<World> = {}): World => ({ dashboard: null, live: true, done: new Set(), passed: false, attempts: 0, calls: [], ...over });

const DASHBOARD = {
  show: true, status: 'published_unavailable', bookable: false, course_live: true, open_requests: 1, form_submitted: false, form_open: true,
  items: [
    { key: 'identity', status: 'done' }, { key: 'discipline', status: 'review' }, { key: 'training', status: 'action' },
    { key: 'criminal', status: 'action' }, { key: 'nrso', status: 'authority' }, { key: 'ncpr', status: 'not_open' },
  ],
  form: { done: 2, total: 4 }, screening: { done: 0, total: 3 },
};

const questions = Array.from({ length: 20 }, (_, i) => ({ n: i + 1, question: `Made-up question ${i + 1}: what should the tutor do when something made-up happens during a lesson?`, options: ['The careful thing', 'A careless thing', 'Another careless thing', 'Nothing at all'] }));

function courseState(w: World) {
  if (!w.live) return { available: false };
  return {
    available: true, version: 1, title: 'Tutorlage safeguarding and professional conduct course', questions_per_attempt: 20, pass_mark: 16,
    modules: TITLES.map((title, i) => ({ id: `m${i + 1}`, sequence: i + 1, title, minutes: 10, required: true, content: TEXT, completed: w.done.has(`m${i + 1}`) })),
    completion: w.passed ? { completed_at: '2026-12-15T08:00:00+00:00', renewal_due_at: '2027-12-15T08:00:00+00:00', current: true, score: 20, total: 20 } : null,
    last_attempt: null,
  };
}

async function open(page: Page, w: World) {
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request();
    const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc) w.calls.push(rpc);
    if (rpc === 'safeguarding_enforcement_on') return route.fulfill(json(false));
    if (rpc === 'my_safeguarding_dashboard') return route.fulfill(json(w.dashboard ?? { show: false }));
    if (rpc === 'my_safeguarding_form') return route.fulfill(json({ open: false }));
    if (rpc === 'my_safeguarding_course') return route.fulfill(json(courseState(w)));
    if (rpc === 'complete_my_course_module') { w.done.add(req.postDataJSON().p_module); return route.fulfill(json(null)); }
    if (rpc === 'start_my_course_assessment') return route.fulfill(json({ attempt_id: `attempt-${++w.attempts}`, questions }));
    if (rpc === 'submit_my_course_assessment') {
      const answers: number[] = req.postDataJSON().p_answers;
      const score = answers.filter((a) => a === 0).length;
      w.passed = score === 20;
      return route.fulfill(json({ passed: w.passed, score, total: 20, pass_mark: 16, critical_passed: score === 20, wrong: w.passed ? [] : [{ n: 1, question: questions[0].question, explanation: 'A made-up explanation of the right answer.', critical: true }] }));
    }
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

const CARD_TAB = '/teaching?tab=profile-verification';
const sideways = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
async function shot(page: Page, name: string, fullPage = true) {
  if (!SHOTS) return;
  mkdirSync(SHOTS, { recursive: true });
  await page.screenshot({ path: `${SHOTS}/${name}.png`, fullPage });
}
const real = (errors: string[]) => errors.filter((e) => !/status of 404/.test(e));
const crashes = (errors: string[]) => errors.filter((e) => !/due to access control checks/.test(e));

test('the checklist shows six items with their statuses, who is waited on, and opens the course', async ({ page, problems }) => {
  const w = world({ dashboard: DASHBOARD });
  await open(page, w);
  await page.goto(CARD_TAB);
  const list = page.locator('[data-safeguarding-checklist]');
  await expect(list).toBeVisible({ timeout: 15_000 });
  await expect(list.locator('[data-item]')).toHaveCount(6);
  await expect(list.getByRole('status')).toContainText('Your profile is published. Complete the outstanding verification requirements to start accepting eligible bookings.');
  await expect(list.locator('[data-item="identity"]')).toContainText('Verified');
  await expect(list.locator('[data-item="nrso"]')).toContainText('With the department');
  await expect(list.locator('[data-item="ncpr"] button')).toHaveCount(0);
  await expect(list.locator('[data-waiting-on]')).toContainText('Awaiting you: Safeguarding training, Criminal background screening');
  await expect(list.locator('[data-waiting-on]')).toContainText('Awaiting the authority: Sex offender register (NRSO)');
  for (const [width, height] of SIZES) {
    await page.setViewportSize({ width, height });
    await list.scrollIntoViewIfNeeded();
    expect(await sideways(page), `sideways at ${width}`).toBeLessThanOrEqual(1);
    await shot(page, `checklist-${width}`);
  }
  await list.locator('[data-item="training"] button').click();
  await expect(page).toHaveURL(/\/safeguarding\/course$/);
  await expect(page.locator('[data-safeguarding-course]')).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Professional boundaries' })).toBeVisible();
  expect(crashes(problems.pageErrors)).toEqual([]);
  expect(real(problems.consoleErrors)).toEqual([]);
});

test('a tutor reads six modules, misses once, then passes and sees the completion', async ({ page, problems }) => {
  const w = world({ dashboard: DASHBOARD });
  await open(page, w);
  await page.goto('/safeguarding/course');
  const course = page.locator('[data-safeguarding-course]');
  await expect(course.locator('[data-course-module]')).toBeVisible({ timeout: 15_000 });
  await expect(course.getByRole('button', { name: 'Assessment' })).toBeDisabled();
  for (const [width, height] of SIZES) {
    await page.setViewportSize({ width, height });
    expect(await sideways(page), `module sideways at ${width}`).toBeLessThanOrEqual(1);
    await shot(page, `module-${width}`);
  }
  await page.setViewportSize({ width: 1280, height: 585 });
  for (let i = 0; i < 6; i++) {
    await expect(course.getByRole('heading', { name: TITLES[i] })).toBeVisible();
    await course.getByRole('button', { name: 'I have read this. Continue' }).click();
  }
  await expect(course.locator('[data-course-start]')).toContainText('You need 16 correct');
  await course.getByRole('button', { name: 'Start the assessment' }).click();
  const paper = course.locator('[data-course-assessment]');
  await expect(paper.locator('fieldset')).toHaveCount(20);
  await expect(paper.getByRole('button', { name: 'Send my answers' })).toBeDisabled();
  for (const [width, height] of SIZES) {
    await page.setViewportSize({ width, height });
    expect(await sideways(page), `assessment sideways at ${width}`).toBeLessThanOrEqual(1);
    await shot(page, `assessment-${width}`, false);
  }
  const answer = async (wrongFirst: boolean) => {
    for (let i = 0; i < 20; i++) await paper.locator('fieldset').nth(i).locator('input').nth(wrongFirst && i === 0 ? 1 : 0).check();
    await paper.getByRole('button', { name: 'Send my answers' }).click();
  };
  await answer(true);
  await expect(course.locator('[data-course-result]')).toContainText('19 of 20');
  await expect(course.locator('[data-course-result]')).toContainText('A made-up explanation of the right answer.');
  await shot(page, 'result-1920');
  await course.getByRole('button', { name: 'Try again' }).click();
  await answer(false);
  const done = course.locator('[data-course-done]');
  await expect(done).toContainText('Safeguarding training completed');
  await expect(done).toContainText('15 December 2027');
  for (const [width, height] of SIZES) {
    await page.setViewportSize({ width, height });
    expect(await sideways(page), `done sideways at ${width}`).toBeLessThanOrEqual(1);
    await shot(page, `done-${width}`);
  }
  expect(crashes(problems.pageErrors)).toEqual([]);
  expect(real(problems.consoleErrors)).toEqual([]);
});

test('with no approved course and safeguarding off, nothing new shows', async ({ page, problems }) => {
  const w = world({ live: false });
  await open(page, w);
  await page.goto(CARD_TAB);
  await expect(page.locator('[data-tab-panel="profile-verification"]')).toBeVisible({ timeout: 15_000 });
  await expect.poll(() => w.calls.includes('my_safeguarding_dashboard')).toBe(true);
  await expect(page.locator('[data-safeguarding-checklist]')).toHaveCount(0);
  await expect(page.locator('body')).not.toContainText(/safeguarding/i);
  await page.goto('/safeguarding/course');
  await expect(page.locator('[data-safeguarding-course]')).toContainText('The course is not open yet.', { timeout: 15_000 });
  expect(crashes(problems.pageErrors)).toEqual([]);
  expect(real(problems.consoleErrors)).toEqual([]);
});
