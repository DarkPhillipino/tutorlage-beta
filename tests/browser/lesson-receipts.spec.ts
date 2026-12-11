import type { Page, Route } from '@playwright/test';
import { gotoTeaching } from './teaching';
import { test, expect, signInFake } from './fixtures';
import { audit, blocking, PHONE } from './mobile';

// LESSON RECEIPTS (PM line 128 F5), on a finished build with a database answered here (made-up people; who may see what and the figures are proved by
// supabase/tests/lesson_receipts.sql, rolled back): nothing while the switch is off; with it on, a tutor saves name and address on the Teaching page, and
// the payer and the tutor see who taught, who collected and our fee on a lesson and open its receipt.
test.use({ viewport: PHONE });

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const TUTOR = '55555555-5555-4555-8555-555555555555';
const SES = '44444444-4444-4444-8444-444444444444';
const DONE = '33333333-3333-4333-8333-333333333333';
const inDays = (d: number) => new Date(Date.now() + d * 86_400_000).toISOString();
const sessionRow = (id: string, status: string, when: string) => ({
  id, student_id: ME, tutor_id: TUTOR, scheduled_start: when, duration_hours: 1, status, meeting_url: null, ended_early_at: null, early_end_ack_at: null,
  profiles: { full_name: 'Sam Learner' }, tutor_profiles: { profiles: { full_name: 'Thandi Mokoena' } }, student_subject_enrollments: { subject_name: 'Mathematics' },
});
const receipt = {
  session_id: SES, number: 'TL-4444444444', booked_at: inDays(-1), lesson_start: inDays(3), hours: 1, subject: 'Mathematics', status: 'booked', tutor_name: 'Thandi N Mokoena',
  price: 280, our_discount: 0, tutor_discount: 28, paid: 252, paid_with: 'credit', refunded_to_credit: 0, refunded_to_card: 0, card_refund_waiting: false, fee: 53.2, fee_given_up: false, fee_returned_to_tutor: 0,
};
const lineFor = (id: string, fee = 53.2) => ({ session_id: id, tutor_name: 'Thandi N Mokoena', fee_rand: fee, fee_given_up: false });

async function world(page: Page, role: 'student' | 'tutor', on: boolean) {
  const w: { saved: { name: string; address: string } | null; saves: unknown[]; opened: unknown[] } = { saved: null, saves: [], opened: [] };
  const details = () => (on && role === 'tutor' ? { open: true, name: w.saved?.name ?? null, address: w.saved?.address ?? null, account_name: 'Thandi Mokoena' } : { open: false });
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request(); const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'my_receipt_details') return route.fulfill(json(details()));
    if (rpc === 'set_my_receipt_details') {
      const body = req.postDataJSON() as { p_name: string; p_address: string };
      w.saves.push(body);
      if (body.p_address.length < 12) return route.fulfill(json({ code: '22023', message: 'Give your home address in full: street, area, town and postal code (10 to 300 characters)' }, 400));
      w.saved = { name: body.p_name, address: body.p_address };
      return route.fulfill(json(details()));
    }
    if (rpc === 'my_lesson_receipt_lines') {
      const ids = (req.postDataJSON() as { p_sessions: string[] }).p_sessions;
      return route.fulfill(json(on ? ids.map((id) => lineFor(id)) : []));
    }
    if (rpc === 'lesson_receipt') { const body = req.postDataJSON() as { p_session: string }; w.opened.push(body); return route.fulfill(json({ ...receipt, session_id: body.p_session })); }
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: role === 'tutor' ? 'Thandi Mokoena' : 'Sam Learner', role, avatar_url: null }]));
    if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1990-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: 'THANDI', can_be_public: true, is_public: true }));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) return route.fulfill(json({ id: ME, headline: 'Maths', hourly_rate: 280, currency_code: 'ZAR', is_verified: true, onboarding_status: 'verified', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: '2C', repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Thandi Mokoena', avatar_url: null }, tutor_subject_competencies: [], tier_definitions: null, schools_institutions: null }));
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
    if (/\/rest\/v1\/sessions/.test(url)) {
      // the tutor's list of past lessons asks for everything that is no longer booked
      if (/status=neq\.scheduled/.test(url)) return route.fulfill(json([{ id: DONE, scheduled_start: inDays(-4) }]));
      return route.fulfill(json([sessionRow(SES, 'scheduled', inDays(3))]));
    }
    return route.fulfill(json(rpc ? null : []));
  });
  return w;
}

test('switched off: the lesson list shows no receipt line', async ({ page, problems }) => {
  await world(page, 'student', false);
  const asked = page.waitForResponse(/rpc\/my_lesson_receipt_lines/);
  await page.goto('/?view=sessions');
  await asked;
  await expect(page.getByText('Mathematics with Thandi Mokoena')).toBeVisible({ timeout: 15_000 });
  await expect(page.locator('[data-receipt-line]')).toHaveCount(0);
  expect(problems.pageErrors).toEqual([]);
});

test('switched off: the Teaching page asks a tutor for nothing', async ({ page, problems }) => {
  await world(page, 'tutor', false);
  const asked = page.waitForResponse(/rpc\/my_receipt_details/);
  await page.goto('/teaching?tab=profile-verification');
  await asked;
  await expect(page.getByRole('heading', { name: 'Teaching', exact: true })).toBeVisible({ timeout: 15_000 });
  await expect(page.locator('[data-receipt-details]')).toHaveCount(0);
  expect(problems.pageErrors).toEqual([]);
});

test('the payer sees who taught, who collected and our fee, and opens the receipt', async ({ page, problems }) => {
  const w = await world(page, 'student', true);
  await page.goto('/?view=sessions');
  const line = page.locator('[data-receipt-line]');
  await expect(line).toContainText('Taught by Thandi N Mokoena, collected by Tutorlage, our fee R53.20.', { timeout: 15_000 });
  await line.getByRole('button', { name: 'Receipt', exact: true }).click();
  const sheet = page.locator('[data-receipt]');
  for (const words of ['TL-4444444444', 'Collected by', 'Discount from your tutor', '-R28', 'Paid (from credit)', 'R252', 'Our fee, part of the lesson price', 'R53.20']) await expect(sheet).toContainText(words);
  await expect(sheet).not.toContainText(/free|VAT|invoice/i);
  expect(blocking(await audit(page, 'lesson-receipt')), 'no overflow, no small target, no axe violation').toEqual([]);
  await line.screenshot({ path: 'test-results/line-128/lesson-receipt.png' });
  // printing shows the receipt and nothing else
  await page.evaluate(() => { window.print = () => undefined; });
  await line.getByRole('button', { name: 'Print or save' }).click();
  await page.emulateMedia({ media: 'print' });
  await expect(sheet.getByText('TL-4444444444')).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Sessions & history' })).toBeHidden();
  await page.emulateMedia({ media: 'screen' });
  await page.evaluate(() => window.dispatchEvent(new Event('afterprint')));
  await expect(page.getByRole('heading', { name: 'Sessions & history' })).toBeVisible();
  await line.getByRole('button', { name: 'Close receipt' }).click();
  await expect(sheet).toHaveCount(0);
  expect(w.opened).toEqual([{ p_session: SES }]);
  expect(problems.pageErrors).toEqual([]);
});

test('the tutor sees the line on a booked lesson and finds past receipts', async ({ page, problems }) => {
  const w = await world(page, 'tutor', true);
  await page.goto('/?view=sessions');
  await expect(page.locator(`[data-session="${SES}"] [data-receipt-line]`)).toContainText('our fee R53.20', { timeout: 15_000 });
  const past = page.locator('[data-past-receipts]');
  await past.getByText('Receipts for past lessons (1)').click();
  await past.getByRole('button', { name: 'Receipt', exact: true }).click();
  await expect(past.locator('[data-receipt]')).toContainText('Your discount');
  expect(blocking(await audit(page, 'past-receipts')), 'no overflow, no small target, no axe violation').toEqual([]);
  await past.screenshot({ path: 'test-results/line-128/past-receipts.png' });
  expect(w.opened).toEqual([{ p_session: DONE }]);
  expect(problems.pageErrors).toEqual([]);
});

test('a tutor gives name and address on the Teaching page; a refusal is said in the database\'s words', async ({ page, problems }) => {
  const w = await world(page, 'tutor', true);
  await gotoTeaching(page, { tab: 'profile-verification' });
  const card = page.locator('[data-receipt-details]');
  await expect(card).toContainText('Families never see your address.', { timeout: 15_000 });
  await expect(card.getByLabel('Name and surname')).toHaveValue('Thandi Mokoena');
  await expect(card.getByRole('button', { name: 'Save these details' })).toBeDisabled();
  await card.getByLabel(/Home address/).fill('1 Road, XY');
  await card.getByRole('button', { name: 'Save these details' }).click();
  await expect(card.getByRole('status')).toContainText('Give your home address in full');
  await card.getByLabel(/Home address/).fill('12 Sample Street, Hatfield, Pretoria 0083');
  await card.getByRole('button', { name: 'Save these details' }).click();
  await expect(card.getByRole('status')).toHaveText('Saved.');
  await expect(card.getByRole('button', { name: 'Save these details' })).toBeDisabled();
  await expect(card).not.toContainText('Not saved yet.');
  await card.scrollIntoViewIfNeeded();
  expect(blocking(await audit(page, 'receipt-details')), 'no overflow, no small target, no axe violation').toEqual([]);
  await card.screenshot({ path: 'test-results/line-128/receipt-details.png' });
  expect(w.saves).toHaveLength(2);
  expect(problems.pageErrors).toEqual([]);
});
