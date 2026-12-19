import { mkdirSync } from 'node:fs';
import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake, screenSizes } from './fixtures';

// ACADEMY PART B (PM line 222): the practical task inside /academy, on a finished build with a made-up tutor. Every answer of the database and of storage is given here,
// in the shapes the real ones return (the database side is proved on the dev database, rolled back). The consent words are made up. No real file leaves the browser.
// With ACADEMY_SHOTS=<folder> the pictures are saved there.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const SHOTS = process.env.ACADEMY_SHOTS;
const SIZES = screenSizes([[375, 812], [1280, 585], [1920, 1080]]);
const SENTENCE = 'The recorded demonstration is a required part of the assessment.';

type Item = Record<string, unknown> & { id: string; kind: string; status: string };
type World = { items: Item[]; passedParts: string[]; calls: string[]; args: Record<string, Record<string, unknown>[]>; puts: string[]; putFails: boolean };
const world = (over: Partial<World> = {}): World => ({ items: [], passedParts: [], calls: [], args: {}, puts: [], putFails: false, ...over });

const item = (kind: string, status: string, over: Record<string, unknown> = {}): Item => ({
  id: kind === 'demonstration' ? '11111111-1111-4111-8111-111111111111' : '22222222-2222-4222-8222-222222222222',
  course_code: 'f01', kind, status, booked_for: null, created_at: '2026-12-19T08:00:00+00:00', outcome: null, weak_competencies: null, decided_at: null, meeting_link: null,
  has_recording: false, delete_requested: false, recording_deleted_at: null, training_agreed: false, can_appeal: false, appeal: null, ...over,
});

const consent = [
  {
    kind: 'demonstration', version: 'v1', required: true, heading: 'Made-up recording consent', short: 'A made-up short explanation of who watches the video and for how long it is kept.',
    tick: 'I agree to my made-up demonstration being recorded and reviewed.', details: [{ title: 'Who can watch', text: 'Made-up reviewers only.' }, { title: 'How long', text: 'A made-up length of time.' }],
    booking_notice: SENTENCE,
  },
  { kind: 'reviewer_training', version: 'v1', required: false, heading: 'Made-up training use', short: 'A made-up second choice.', tick: 'You may use it to train made-up reviewers.', details: [], booking_notice: null },
];

function screen(w: World) {
  return {
    available: true, upload_open: true, max_mb: 250, max_minutes: 10, consent,
    subjects: [{ key: 'mathematics', name: 'Mathematics', curriculum: 'caps', grades: ['Grade 9', 'Grade 10', 'Grade 11'] }],
    courses: [{ code: 'f01', title: 'Made-up Foundations one', practical_passed: false, demonstration_passed: w.passedParts.includes('demonstration'), live_passed: w.passedParts.includes('live_scenario') }],
    practicals: w.items,
  };
}
const list = {
  available: true, foundations_done: false,
  courses: [{ code: 'f01', version: 1, title: 'Made-up Foundations one', minutes: 30, can_test_out: true, units_total: 3, units_done: 3, knowledge_passed: true, practical_passed: false, done: false, reviews_due: 0 }],
};

async function open(page: Page, w: World) {
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request();
    const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    if (/\/storage\/v1\/object\/upload\/sign\/academy-demonstrations\//.test(url)) {
      const path = url.split('/academy-demonstrations/')[1].split('?')[0];
      if (req.method() === 'POST') return route.fulfill(json({ url: `/object/upload/sign/academy-demonstrations/${path}?token=made-up` }));
      w.puts.push(path);
      return w.putFails ? route.fulfill(json({ message: 'made-up failure' }, 500)) : route.fulfill(json({ Key: path }));
    }
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    const body = rpc ? (req.postDataJSON?.() ?? {}) : {};
    if (rpc) { w.calls.push(rpc); (w.args[rpc] ??= []).push(body); }
    if (rpc === 'my_academy_courses') return route.fulfill(json(list));
    if (rpc === 'my_academy_practical_screen') return route.fulfill(json(screen(w)));
    if (rpc === 'book_my_academy_practical') {
      w.items.push(body.p_kind === 'demonstration' ? item('demonstration', 'awaiting_upload') : item('live_scenario', 'booked', { booked_for: body.p_when }));
      return route.fulfill(json(w.items[w.items.length - 1].id));
    }
    if (rpc === 'register_my_academy_demonstration') {
      const it = w.items.find((x) => x.id === body.p_submission)!;
      Object.assign(it, { status: 'ready', has_recording: true, training_agreed: body.p_training_version !== null });
      return route.fulfill(json(null));
    }
    if (rpc === 'delete_my_academy_recording') {
      Object.assign(w.items.find((x) => x.id === body.p_submission)!, { delete_requested: true, status: 'withdrawn' });
      return route.fulfill(json(null));
    }
    if (rpc === 'my_academy_recording_views') return route.fulfill(json([{ at: '2026-12-19T09:30:00+00:00', who: 'reviewer' }]));
    if (rpc === 'cancel_my_academy_practical') {
      Object.assign(w.items.find((x) => x.id === body.p_submission)!, { status: 'withdrawn' });
      return route.fulfill(json(null));
    }
    if (rpc === 'appeal_my_academy_practical') {
      Object.assign(w.items.find((x) => x.id === body.p_submission)!, { can_appeal: false, appeal: { status: 'open', outcome: null } });
      return route.fulfill(json('appeal-1'));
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
      return route.fulfill(json({ id: ME, headline: 'Maths Tutor', hourly_rate: 100, currency_code: 'ZAR', is_verified: true, onboarding_status: 'approved', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, current_tier_id: 1, current_sub_tier_id: '1A' }));
    }
    return route.fulfill(json(rpc ? null : []));
  });
}

const sideways = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
async function sizes(page: Page, name: string) {
  for (const [width, height] of SIZES) {
    await page.setViewportSize({ width, height });
    expect(await sideways(page), `${name} sideways at ${width}`).toBeLessThanOrEqual(1);
    if (SHOTS) { mkdirSync(SHOTS, { recursive: true }); await page.screenshot({ path: `${SHOTS}/practical-${name}-${width}.png`, fullPage: true }); }
  }
  await page.setViewportSize({ width: 1280, height: 585 });
}
const real = (errors: string[]) => errors.filter((e) => !/status of (404|500)/.test(e));
const crashes = (errors: string[]) => errors.filter((e) => !/due to access control checks/.test(e));
const video = (name: string, type = 'video/mp4') => ({ name, mimeType: type, buffer: Buffer.from('a made-up file that is not really a video') });

async function openPractical(page: Page, w: World) {
  await open(page, w);
  await page.goto('/academy');
  await page.locator('[data-practical-entry] button').click();
  await expect(page.locator('[data-practical-course="f01"]')).toBeVisible({ timeout: 15_000 });
}

test('the required sentence shows before anything starts, and the upload needs consent A and a video', async ({ page, problems }) => {
  const w = world();
  await openPractical(page, w);
  const root = page.locator('[data-practical]');
  await expect(root.locator('[data-required-sentence]')).toHaveText(SENTENCE);
  expect(w.calls).not.toContain('book_my_academy_practical');
  await sizes(page, 'start');
  const demo = root.locator('[data-part="f01:demonstration"]');
  await demo.getByRole('button', { name: 'Start the demonstration' }).click();
  const form = demo.locator('[data-upload]');
  await expect(form).toContainText(SENTENCE);
  const a = form.locator('[data-consent="demonstration"] input');
  const b = form.locator('[data-consent="reviewer_training"] input');
  const send = form.getByRole('button', { name: 'Upload and send for review' });
  await expect(a).not.toBeChecked();
  await expect(b).not.toBeChecked();
  await expect(send).toBeDisabled();
  await form.locator('input[type="file"]').setInputFiles(video('notes.pdf', 'application/pdf'));
  await expect(form.getByRole('alert')).toContainText('MP4, WebM or MOV');
  await a.check();
  await expect(send).toBeDisabled();
  await a.uncheck();
  await form.locator('input[type="file"]').setInputFiles(video('lesson.mp4'));
  await expect(form.getByRole('alert')).toHaveCount(0, { timeout: 15_000 });
  await expect(send).toBeDisabled();
  await sizes(page, 'upload');
  await a.check();
  await expect(send).toBeEnabled({ timeout: 15_000 });
  await send.click();
  await expect(demo.locator('[data-part-state]')).toHaveText('Waiting for review', { timeout: 15_000 });
  expect(w.puts).toHaveLength(1);
  expect(w.puts[0]).toMatch(new RegExp(`^${ME}/11111111-1111-4111-8111-111111111111-[a-z0-9]{8}\\.mp4$`));
  expect(w.args.register_my_academy_demonstration[0]).toMatchObject({ p_path: w.puts[0], p_consent_version: 'v1', p_training_version: null });
  expect(crashes(problems.pageErrors)).toEqual([]);
  expect(real(problems.consoleErrors)).toEqual([]);
});

test('a failed upload says so and registers nothing', async ({ page }) => {
  const w = world({ items: [item('demonstration', 'awaiting_upload')], putFails: true });
  await openPractical(page, w);
  const form = page.locator('[data-upload]');
  await form.locator('[data-consent="demonstration"] input').check();
  await form.locator('input[type="file"]').setInputFiles(video('lesson.webm', 'video/webm'));
  await form.getByRole('button', { name: 'Upload and send for review' }).click();
  await expect(form.getByRole('alert')).toContainText('did not finish uploading', { timeout: 15_000 });
  expect(w.calls).not.toContain('register_my_academy_demonstration');
});

test('the live scenario is booked, shows the link, and the video can be checked and deleted', async ({ page, problems }) => {
  const w = world({ items: [item('demonstration', 'ready', { has_recording: true })] });
  await openPractical(page, w);
  const live = page.locator('[data-part="f01:live_scenario"]');
  await live.locator('input[type="datetime-local"]').fill('2027-01-12T15:30');
  await live.getByRole('button', { name: 'Book the live scenario' }).click();
  await expect(live.locator('[data-part-state]')).toHaveText('Booked', { timeout: 15_000 });
  await expect(live).toContainText('A reviewer will send you the link');
  expect(w.args.book_my_academy_practical[0]).toMatchObject({ p_kind: 'live_scenario', p_subject_key: 'mathematics', p_curriculum: 'caps', p_grade: 'Grade 9' });
  w.items.find((x) => x.kind === 'live_scenario')!.meeting_link = 'https://example.invalid/call';
  await page.reload();
  await page.locator('[data-practical-entry] button').click();
  await expect(page.getByRole('link', { name: 'Open the call link' })).toHaveAttribute('href', 'https://example.invalid/call', { timeout: 15_000 });
  const rec = page.locator('[data-recording]');
  await rec.getByRole('button', { name: 'See when it was watched' }).click();
  await expect(rec.locator('[data-views]')).toContainText('a reviewer');
  await rec.getByRole('button', { name: 'Delete my video' }).click();
  await expect(rec).toContainText('no longer ask for it to be looked at again');
  expect(w.calls).not.toContain('delete_my_academy_recording');
  await sizes(page, 'booked');
  await rec.getByRole('button', { name: 'Yes, delete it' }).click();
  await expect(rec).toContainText('You asked for it to be deleted', { timeout: 15_000 });
  expect(crashes(problems.pageErrors)).toEqual([]);
  expect(real(problems.consoleErrors)).toEqual([]);
});

test('a not-yet shows what to work on, takes one appeal and offers another try', async ({ page, problems }) => {
  const w = world({
    passedParts: ['demonstration'],
    items: [item('live_scenario', 'decided', { outcome: 'not_yet', weak_competencies: ['diagnostic_judgement'], can_appeal: true, decided_at: '2026-12-19T08:00:00+00:00' })],
  });
  await openPractical(page, w);
  await expect(page.locator('[data-part="f01:demonstration"] [data-part-state]')).toHaveText('Passed');
  const live = page.locator('[data-part="f01:live_scenario"]');
  await expect(live).toContainText('To work on: diagnostic judgement.');
  const sendAppeal = live.getByRole('button', { name: 'Send my appeal' });
  await expect(sendAppeal).toBeDisabled();
  await live.locator('textarea').fill('A made-up reason that is comfortably longer than twenty characters.');
  await sizes(page, 'not-yet');
  await sendAppeal.click();
  await expect(live).toContainText('waiting for a reviewer who took no part', { timeout: 15_000 });
  await live.getByRole('button', { name: 'Try this part again' }).click();
  await expect(live.getByRole('button', { name: 'Book the live scenario' })).toBeVisible();
  expect(crashes(problems.pageErrors)).toEqual([]);
  expect(real(problems.consoleErrors)).toEqual([]);
});
