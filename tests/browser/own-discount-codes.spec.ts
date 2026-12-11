import type { Page, Route } from '@playwright/test';
import { gotoTeaching } from './teaching';
import { test, expect, signInFake } from './fixtures';
import { audit, blocking, PHONE } from './mobile';

// A TUTOR'S OWN DISCOUNT CODES (PM lines 123 and 124, 30 Nov 2026), on a finished build with a database answered here (made-up people; the rules themselves are
// proven by supabase/tests/tutor_discount_codes.sql, rolled back).
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const TUTOR = '22222222-2222-4222-8222-222222222222';
const CHILD = '44444444-4444-4444-8444-444444444444';
const inDays = (n: number) => new Date(Date.now() + n * 86_400_000).toISOString();
const day = (n: number) => inDays(n).slice(0, 10);
const PREVIEW = [5, 10, 15, 20].map((percent) => {
  const off = 280 - Math.round((280 * (100 - percent)) / 100);
  return { percent, family_pays: 280 - off, discount_rand: off, you_receive: 207 - off };
});
// one lesson at a size: our R73 on a R280 lesson stays ours, and the tutor owes what the family's payment does not cover
const lesson = (percent: number) => { const pays = Math.round((280 * (100 - percent)) / 100); return { percent, family_pays: pays, discount_rand: 280 - pays, you_receive: Math.max(pays - 73, 0), you_pay: Math.max(73 - pays, 0) }; };
const code = (o: Record<string, unknown> = {}) => ({ id: 'c1', code: 'NOMSA-WELCOME-DECEMBER-2026', percent: 15, lessons: 2, join_until: inDays(80), state: 'open', families: 2, lessons_used: 3, discount_rand: 126, ...o });

interface TutorWorld { open: boolean; codes: ReturnType<typeof code>[]; calls: { fn: string; body: Record<string, unknown> }[]; refuse?: boolean; pageOn?: boolean; wide?: boolean; termsOk?: boolean }
async function tutorWorld(page: Page, o: Partial<TutorWorld> = {}, requests: unknown[] = [], discounts: unknown[] = []): Promise<TutorWorld> {
  const w: TutorWorld = { open: true, codes: [], calls: [], pageOn: true, ...o };
  const mine = () => ({ is_tutor: true, open: w.open, can_make: true, percents: [5, 10, 15, 20], max_lessons: 3, join_days: 90, use_days: 90, max_open: 3, price_rand: 280, share_rand: 207, preview: PREVIEW, codes: w.codes, terms_ok: w.termsOk ?? true,
    ...(w.wide ? { percents: [10, 25, 50, 100], max_percent: 100, max_lessons: 1000, balance_rand: 12, preview: [10, 25, 50, 100].map((p) => lesson(p)) } : {}) });
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request(); const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'my_discount_codes') return route.fulfill(json(mine()));
    if (rpc === 'accept_current_policies') { w.calls.push({ fn: rpc, body: {} }); w.termsOk = true; return route.fulfill({ status: 204, headers: CORS, body: '' }); }
    if (rpc === 'tutor_code_preview') return route.fulfill(json(lesson(Number((req.postDataJSON() as { p_percent: number }).p_percent))));
    if (/\/rest\/v1\/wallets/.test(url)) { const row = { available_rand: 12, held_rand: 73 }; return route.fulfill(json((req.headers()['accept'] ?? '').includes('vnd.pgrst.object') ? row : [row])); }
    if (rpc === 'create_discount_code') {
      const body = req.postDataJSON() as Record<string, unknown>;
      w.calls.push({ fn: rpc, body });
      if (w.refuse) return route.fulfill(json({ code: '23505', message: 'That code is taken. Choose another.' }, 409));
      w.codes = [code({ code: String(body.p_code).toUpperCase(), percent: body.p_percent, lessons: body.p_lessons, families: 0, lessons_used: 0, discount_rand: 0 }), ...w.codes];
      return route.fulfill(json(mine()));
    }
    if (rpc === 'change_discount_code') {
      const body = req.postDataJSON() as Record<string, unknown>;
      w.calls.push({ fn: rpc, body });
      w.codes = w.codes.map((c) => (c.id === body.p_id ? { ...c, state: body.p_action === 'off' ? 'off' : 'open' } : c));
      return route.fulfill(json(mine()));
    }
    if (rpc === 'available_requests_for_tutor') return route.fulfill(json(requests));
    if (rpc === 'my_request_discounts') return route.fulfill(json(discounts));
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Nomsa Browser Tutor', role: 'tutor', avatar_url: null }]));
    if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1990-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (rpc === 'my_page_books_on_confirm') return route.fulfill(json(true));
    if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: 'NOMSA', can_be_public: true, is_public: w.pageOn }));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) return route.fulfill(json({ id: ME, headline: 'Maths', hourly_rate: 280, currency_code: 'ZAR', is_verified: true, onboarding_status: 'verified', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: '2C', repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Nomsa Browser Tutor', avatar_url: null }, tutor_subject_competencies: [], tier_definitions: null, schools_institutions: null }));
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
    return route.fulfill(json(rpc ? null : []));
  });
  return w;
}

test.use({ viewport: PHONE });

test('the tutor sees what they receive before saving, makes a code, shares it, switches it off and opens it again', async ({ page, problems }) => {
  const w = await tutorWorld(page);
  await gotoTeaching(page, { tab: 'subjects-pricing' });
  const card = page.locator('[data-own-codes]');
  await expect(card).toContainText('it comes out of your share', { timeout: 15_000 });
  await expect(card.locator('[data-own-codes-none]')).toHaveText('You have no code. Nothing is discounted until you make one.');
  const create = card.getByRole('button', { name: 'Create code' });
  await expect(create).toBeDisabled();
  await card.getByLabel('Your word for the code').fill('nomsa15');
  await expect(create).toBeDisabled();
  await card.getByRole('button', { name: '15%', exact: true }).click();
  await card.getByRole('button', { name: '2', exact: true }).click();
  await expect(card.locator('[data-own-code-sum]')).toHaveText('For a R280 lesson the family pays R238 and you receive R165 (R207 without a code).');
  await create.click();
  const row = card.locator('[data-own-code-row]');
  await expect(row).toContainText('NOMSA15');
  await expect(row).toContainText('15% off, 2 lessons per family');
  expect(w.calls[0]).toEqual({ fn: 'create_discount_code', body: { p_code: 'nomsa15', p_percent: 15, p_lessons: 2 } });
  await expect(row.getByRole('link', { name: 'Share on WhatsApp' })).toHaveAttribute('href', /wa\.me\/\?text=.*tutorlage\.com%2Ft%2FNOMSA%3Fdiscount%3DNOMSA15/);
  await row.getByRole('button', { name: 'Switch off' }).click();
  await expect(row).toContainText('Switched off for new families');
  await expect(row.getByRole('link', { name: 'Share on WhatsApp' })).toHaveCount(0);
  await row.getByRole('button', { name: 'Open for 90 more days' }).click();
  await expect(row).toContainText('Open to new families until');
  expect(w.calls.map((c) => c.body.p_action).filter(Boolean)).toEqual(['off', 'renew']);
  expect(blocking(await audit(page, 'own-codes'))).toEqual([]);
  expect(problems.pageErrors.filter((e) => !/due to access control checks/.test(e))).toEqual([]);
});

test('a long code with its use fits a phone; a taken word is refused in plain words; a page that is off is said', async ({ page }) => {
  await tutorWorld(page, { codes: [code()], refuse: true, pageOn: false });
  await gotoTeaching(page, { tab: 'subjects-pricing' });
  const card = page.locator('[data-own-codes]');
  await expect(card.locator('[data-own-code-use]')).toHaveText('2 families joined · 3 lessons used · cost you R126', { timeout: 15_000 });
  await expect(card.locator('[data-own-codes-page-off]')).toContainText('Your public page is off.');
  await card.getByLabel('Your word for the code').fill('odi');
  await card.getByRole('button', { name: '5%', exact: true }).click();
  await card.getByRole('button', { name: 'Create code' }).click();
  await expect(card.locator('[data-own-code-problem]')).toHaveText('That code is taken. Choose another.');
  expect(blocking(await audit(page, 'own-codes-long'))).toEqual([]);
});

test('switched off (as delivered): no card at all', async ({ page }) => {
  await tutorWorld(page, { open: false });
  await page.goto('/teaching?tab=subjects-pricing');
  await expect(page.locator('[data-teaching-page]')).toBeVisible({ timeout: 15_000 });
  await expect(page.locator('[data-subjects-card]')).toBeVisible({ timeout: 10_000 });
  await expect(page.locator('[data-own-codes]')).toHaveCount(0);
});

test('on Teach, a request that carries the tutor\'s code shows what the tutor will receive', async ({ page }) => {
  const request = { id: 'r1', subject_name: 'Mathematics', grade_level: 'Grade 10', requested_start: inDays(3), duration_hours: 1, level_id: '2C', tier_name: 'Academic Mentors', currency_code: 'ZAR', charged_amount: 280, level_commission_pct: 26, sent_to_you: true, expires_at: inDays(1) };
  await tutorWorld(page, {}, [request], [{ request_id: 'r1', discount_rand: 42 }]);
  await page.goto('/');
  const yours = page.locator('[data-your-bounties]');
  await expect(yours.locator('[data-own-discount]')).toContainText(/your code took (R|ZAR)42 off/, { timeout: 15_000 });
  await expect(yours).toContainText(/You earn (R|ZAR)165(?![.\d])/);
});

// ---- the family, on the tutor's page ---------------------------------------------------------------------------------------------------------------------
const PAGE = { code: 'TESSA', first_name: 'Tessa', level_id: '2C', level_name: 'Academic Mentors', tier_line: null, price: 280, currency: 'ZAR', basis: { kind: 'credential', label: 'Student teacher' }, discount: null,
  subjects: [{ subject: 'Geography', min_grade: 'Grade 8', max_grade: 'Grade 12' }], hours: 'Saturday and Sunday, 8am to 5pm', taking_requests: true, photo: null, books_on_confirm: true, tutor_id: TUTOR };
const GRADES = ['Grade R', ...Array.from({ length: 12 }, (_, i) => `Grade ${i + 1}`)].map((name) => ({ name }));
async function familyWorld(page: Page, o: { ownCodes?: boolean; joined?: boolean; until?: string; whole?: boolean; covered?: boolean } = {}) {
  const w = { joined: o.joined ?? false, joins: [] as Record<string, unknown>[], confirms: [] as Record<string, unknown>[] };
  await signInFake(page);
  await page.route(/\.(supabase\.co|workers\.dev)\//, async (route: Route) => {
    const request = route.request(); const url = request.url();
    const one = (request.headers()['accept'] ?? '').includes('vnd.pgrst.object');
    const rows = (list: unknown[]) => route.fulfill(json(one ? (list[0] ?? null) : list));
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'tutor_booking_page') return route.fulfill(json({ ...PAGE, own_codes: o.ownCodes ?? true }));
    if (rpc === 'public_tutor_page') return route.fulfill(json(PAGE));
    if (rpc === 'tutor_page_times') return route.fulfill(json({ now_ok: false, days: [{ date: day(3), times: ['08:00', '08:30'] }] }));
    if (rpc === 'my_lesson_discount' && o.whole) return route.fulfill(json({ applies: true, source: 'tutor', percent: 100, list_rand: 280, discount_rand: 280, pay_rand: 0, lesson_number: 1, lessons: 10, until: inDays(90), tutor_covered: o.covered ?? true }));
    if (rpc === 'my_lesson_discount') return route.fulfill(json(w.joined ? { applies: true, source: 'tutor', percent: 15, list_rand: 280, discount_rand: 42, pay_rand: 238, lesson_number: 1, lessons: 2, until: o.until ?? inDays(90) } : { applies: false }));
    if (rpc === 'my_promo_quote') return route.fulfill(json({ applies: false }));
    if (rpc === 'join_tutor_code') {
      const body = request.postDataJSON() as Record<string, unknown>;
      w.joins.push(body);
      if (String(body.p_code).toUpperCase() !== 'TESSA15') return route.fulfill(json({ joined: false, reason: 'invalid' }));
      w.joined = true;
      return route.fulfill(json({ joined: true, already: false, percent: 15, lessons: 2, left: 2, until: inDays(90), first_name: 'Tessa' }));
    }
    if (rpc === 'confirm_page_booking') {
      w.confirms.push(request.postDataJSON() as Record<string, unknown>);
      return route.fulfill(json(o.whole ? { booked: true, request_id: 'r-1', session_id: 's-1', paid_rand: 0, discount_rand: 280, available_rand: 900 } : { booked: true, request_id: 'r-1', session_id: 's-1', paid_rand: 238, discount_rand: 42, available_rand: 662 }));
    }
    if (/\/rest\/v1\/grade_levels/.test(url)) return rows(GRADES);
    if (/\/rest\/v1\/profiles\?/.test(url)) return rows([{ id: ME, full_name: 'Browser Test', role: 'parent', avatar_url: null }]);
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1985-01-01'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (/\/rest\/v1\/parent_student_links/.test(url)) {
      if (request.method() === 'HEAD') return route.fulfill({ status: 200, headers: { ...CORS, 'content-range': '*/0' } });
      return rows([{ student_id: CHILD, relationship: 'mother', can_book_sessions: true, student_profiles: { first_name: 'Sipho', surname: 'Madeup', grade_level: 'Grade 9' } }]);
    }
    if (/\/rest\/v1\/guardian_consents/.test(url)) return rows([{ learner_profile_id: CHILD, withdrawn_at: null }]);
    if (/\/rest\/v1\/parent_profiles/.test(url)) return rows([{ phone_number: '081 234 5678' }]);
    if (rpc === 'card_checkout_available') return route.fulfill(json(false));
    if (rpc === 'wallet_open') return route.fulfill(json(true));
    if (rpc === 'wallet_online_available') return route.fulfill(json(false));
    if (/\/rest\/v1\/wallets/.test(url)) return rows([{ available_rand: 900, held_rand: 0 }]);
    return route.fulfill(json(rpc ? null : []));
  });
  return w;
}
async function choose(page: Page) {
  await page.getByLabel('Subject', { exact: true }).selectOption('Geography', { timeout: 15_000 });
  await page.getByLabel('Grade', { exact: true }).selectOption('Grade 10');
  await page.getByLabel('Day', { exact: true }).selectOption({ index: 1 });
  await page.getByLabel('Time (South African time)').selectOption('08:30');
}

test('a family types the tutor\'s code on the tutor\'s page: a wrong word is said, the right one changes the price they confirm', async ({ page, problems }) => {
  const w = await familyWorld(page);
  await page.goto('/t/TESSA/book');
  await choose(page);
  const box = page.locator('[data-own-code]');
  await box.getByRole('button', { name: 'Have a discount code from Tessa?' }).click();
  await box.getByLabel('Discount code').fill('nope99');
  await box.getByRole('button', { name: 'Apply' }).click();
  await expect(box.locator('[data-own-code-answer="note"]')).toHaveText('We don’t recognise that code.');
  await box.getByLabel('Discount code').fill('tessa15');
  await box.getByRole('button', { name: 'Apply' }).click();
  await expect(box.locator('[data-own-code-answer="good"]')).toContainText('Code accepted: 15% off 2 lessons with Tessa');
  expect(w.joins[1]).toEqual({ p_code: 'tessa15', p_tutor: TUTOR });
  await expect(page.getByText('15% off with this tutor: R238 (lesson 1 of 2)')).toBeVisible();
  await page.getByRole('button', { name: 'Continue', exact: true }).click();
  await page.getByRole('button', { name: /Confirm booking/ }).click();
  await expect.poll(() => w.confirms.length).toBe(1);
  expect(w.confirms[0].p_expected_rand).toBe(238);
  expect(problems.pageErrors.filter((e) => !/due to access control checks/.test(e))).toEqual([]);
});

test('a shared link fills the word in, even after moving on to the booking page, and joins nothing until the family taps Apply', async ({ page }) => {
  const w = await familyWorld(page);
  await page.goto('/t/TESSA?discount=tessa15');
  await expect(page.getByRole('heading', { level: 1 }).first()).toBeVisible({ timeout: 15_000 });
  await page.goto('/t/TESSA/book');
  const box = page.locator('[data-own-code]');
  await expect(box.getByLabel('Discount code')).toHaveValue('TESSA15', { timeout: 15_000 });
  expect(w.joins).toHaveLength(0);
  expect(blocking(await audit(page, 'family-code'))).toEqual([]);
});

test('a tutor with no open code: the booking page is as before', async ({ page }) => {
  await familyWorld(page, { ownCodes: false });
  await page.goto('/t/TESSA/book');
  await choose(page);
  await expect(page.locator('[data-lesson-total]')).toContainText('R280');
  await expect(page.locator('[data-own-code]')).toHaveCount(0);
});

test("a lesson after the discount's last day is shown and confirmed at the full price, and says why", async ({ page }) => {
  const w = await familyWorld(page, { joined: true, until: inDays(1) });
  await page.goto('/t/TESSA/book');
  await choose(page);
  await expect(page.locator('[data-discount-ended]')).toContainText('this one is after that, so it is full price', { timeout: 15_000 });
  await expect(page.getByText('15% off with this tutor')).toHaveCount(0);
  await page.getByRole('button', { name: 'Continue', exact: true }).click();
  await page.getByRole('button', { name: /Confirm booking/ }).click();
  await expect.poll(() => w.confirms.length).toBe(1);
  expect(w.confirms[0].p_expected_rand).toBe(280);
});

// ---- without a cap (migration 20261210150000) -------------------------------------------------------------------------------------------------------------
test('any size: what the tutor will owe is shown before saving, with how to add money; too large a size is said', async ({ page, problems }) => {
  const w = await tutorWorld(page, { wide: true });
  await gotoTeaching(page, { tab: 'subjects-pricing' });
  const card = page.locator('[data-own-codes]');
  await expect(card).toContainText('up to nothing to pay', { timeout: 15_000 });
  await card.getByLabel('Your word for the code').fill('nomsa90');
  const create = card.getByRole('button', { name: 'Create code' });
  const size = card.getByLabel('Or type your own (percent)');
  await size.fill('150');
  await expect(card.locator('[data-own-code-size-problem]')).toHaveText('Choose a whole number from 1 to 100.');
  await expect(create).toBeDisabled();
  await size.fill('90');
  await expect(card.locator('[data-own-code-sum]')).toContainText('For a R280 lesson the family pays R28 and you receive nothing (R207 without a code), and you pay R45.');
  await expect(card.locator('[data-own-code-owe]')).toContainText('When each such lesson is booked, R45 is taken from your earnings or money you have added. You have R12 now.');
  await expect(card.locator('[data-own-code-owe]')).toContainText('It is not returned if the family cancels on the day and is not refunded.');
  await expect(card.getByRole('link', { name: 'Add money' })).toHaveAttribute('href', '/?view=wallet');
  await card.getByRole('button', { name: '100%', exact: true }).click();
  await expect(card.locator('[data-own-code-uncounted]')).toHaveText('A lesson the family pays nothing for does not count towards your level or your rating.');
  await expect(card.locator('[data-own-code-sum]')).toContainText('the family pays nothing');
  await card.getByLabel('Lessons per family').fill('20');
  expect(blocking(await audit(page, 'own-codes-wide'))).toEqual([]);
  await create.click();
  await expect(card.locator('[data-own-code-row]')).toContainText('100% off, 20 lessons per family');
  expect(w.calls[0].body).toEqual({ p_code: 'nomsa90', p_percent: 100, p_lessons: 20 });
  expect(problems.pageErrors.filter((e) => !/due to access control checks/.test(e))).toEqual([]);
});

test('the tutor\'s wallet: money held for our fee is named, and money can be added', async ({ page }) => {
  await tutorWorld(page, { wide: true });
  await page.goto('/?view=wallet');
  await expect(page.locator('[data-wallet-fee-held]')).toHaveText('R73 is held for our fee on discounted lessons waiting to be accepted', { timeout: 15_000 });
  await expect(page.getByText('is in a payout request')).toHaveCount(0);
  await page.locator('[data-tutor-add-money]').getByRole('button', { name: 'Add money' }).click();
  await expect(page.getByRole('dialog', { name: 'Add money' })).toBeVisible();
});

test('before the current Terms are accepted the accept line stands where the form would be; one tap and the form is there', async ({ page, problems }) => {
  const w = await tutorWorld(page, { wide: true, termsOk: false, codes: [code({ state: 'off' })] });
  await gotoTeaching(page, { tab: 'subjects-pricing' });
  const card = page.locator('[data-own-codes]');
  await expect(card.locator('[data-own-codes-accept]')).toContainText('Before you make or reopen a code, accept the current Terms of Service.', { timeout: 15_000 });
  await expect(card.locator('[data-own-code-form]')).toHaveCount(0);
  await expect(card.getByRole('button', { name: 'Open for 90 more days' })).toHaveCount(0);
  expect(w.calls).toEqual([]);
  expect(blocking(await audit(page, 'own-codes-accept'))).toEqual([]);
  await card.getByRole('button', { name: 'I accept the new Terms and Privacy Policy' }).click();
  await expect(card.locator('[data-own-code-form]')).toBeVisible();
  await expect(card.locator('[data-own-codes-accept]')).toHaveCount(0);
  await expect(card.getByRole('button', { name: 'Open for 90 more days' })).toBeVisible();
  expect(w.calls.map((c) => c.fn)).toEqual(['accept_current_policies']);
  expect(problems.pageErrors.filter((e) => !/due to access control checks/.test(e))).toEqual([]);
});

test('a whole discount: nothing to pay, confirmed at nothing; the word free is not used', async ({ page, problems }) => {
  const w = await familyWorld(page, { whole: true });
  await page.goto('/t/TESSA/book');
  await choose(page);
  await expect(page.getByText('100% off with this tutor: nothing to pay (lesson 1 of 10)')).toBeVisible({ timeout: 15_000 });
  await expect(page.locator('[data-nothing-to-pay]')).toHaveText('Nothing is taken from your credit for this lesson.');
  await page.getByRole('button', { name: 'Continue', exact: true }).click();
  await page.getByRole('button', { name: /Confirm booking/ }).click();
  await expect.poll(() => w.confirms.length).toBe(1);
  expect(w.confirms[0].p_expected_rand).toBe(0);
  await expect(page.getByRole('heading', { name: 'Booked' })).toBeVisible();
  await expect(page.locator('body')).not.toContainText(/\bfree lesson\b|\blesson is free\b/i);
  expect(problems.pageErrors.filter((e) => !/due to access control checks/.test(e))).toEqual([]);
});

test('a discount the tutor cannot cover yet: said, and nothing can be booked', async ({ page }) => {
  const w = await familyWorld(page, { whole: true, covered: false });
  await page.goto('/t/TESSA/book');
  await choose(page);
  await expect(page.locator('[data-discount-blocked]')).toContainText('Tessa has to add money first', { timeout: 15_000 });
  await expect(page.getByRole('button', { name: 'Continue', exact: true })).toHaveCount(0);
  expect(blocking(await audit(page, 'family-code-blocked'))).toEqual([]);
  expect(w.confirms).toHaveLength(0);
});

