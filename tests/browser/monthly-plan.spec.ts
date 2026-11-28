import AxeBuilder from '@axe-core/playwright';
import type { Page } from '@playwright/test';
import { test, expect, signInFake } from './fixtures';

// MONTHLY PLANS (PM line 91, 28 Nov 2026), the part a browser can show with the database MOCKED (nothing here touches dev or production; the people are made up): the tutor's switch, the tutor's public page,
// and a family choosing the weekly days and times, reading every date and the agreement, and confirming once. The database rules are supabase/tests/monthly_plans.sql.
// With PLAN_SCREENS=<folder> the screenshot tests save PNGs 390 pixels wide there.

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const TUTOR = '22222222-2222-4222-8222-222222222222';
const CHILD = '44444444-4444-4444-8444-444444444444';
// Dates in South African time, as the page works them out.
const saDate = (n: number) => new Date(Date.now() + 2 * 3_600_000 + n * 86_400_000).toISOString().slice(0, 10);
const weekday = (iso: string) => new Date(`${iso}T00:00:00Z`).getUTCDay();
const A = weekday(saDate(3)); // a weekday whose next four dates are in 3, 10, 17 and 24 days
const B = weekday(saDate(4));
const C = weekday(saDate(5));
const TAKEN = saDate(19); // the third date of the weekday five days ahead: 17:00 is taken then
const short = (iso: string) => {
  const d = new Date(`${iso}T00:00:00Z`);
  return `${['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][d.getUTCDay()]} ${d.getUTCDate()} ${['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.getUTCMonth()]}`;
};

// Open: every day from 2 to 41 days ahead at 09:00, 16:00 and 17:00, except 17:00 on one date.
const TIMES = Array.from({ length: 40 }, (_, i) => saDate(i + 2)).map((date) => ({ date, times: date === TAKEN ? ['09:00', '16:00'] : ['09:00', '16:00', '17:00'] }));

const PAGE = {
  code: 'TESSA', first_name: 'Tessa', level_id: '2C', level_name: 'Academic Mentors', tier_line: null, price: 280, currency: 'ZAR',
  basis: { kind: 'credential', label: 'Student teacher enrolled in a B.Ed or PGCE (proof of enrolment)' }, discount: { percent: 15, lessons: 3 },
  subjects: [{ subject: 'English Home Language', min_grade: 'Grade 4', max_grade: 'Grade 12' }, { subject: 'Geography', min_grade: 'Grade 8', max_grade: 'Grade 12' }],
  hours: 'Monday to Friday, 4pm to 8pm; Saturday and Sunday, 9am to 8pm', taking_requests: true, photo: null,
};
const GRADES = ['Grade R', ...Array.from({ length: 12 }, (_, i) => `Grade ${i + 1}`)].map((name) => ({ name }));

interface World {
  role: 'parent' | 'student';
  sizes: number[];
  credit: number;
  code: boolean;
  confirms: { p_starts: string[]; p_prices: number[]; p_reference: string; p_agreement: string; p_student: string; p_level: string }[];
  singles: unknown[];
  timesAsked: Record<string, unknown>[];
  fails?: 'refused' | 'lost';
  slow?: number;
}

async function family(page: Page, opts: Partial<World> = {}): Promise<World> {
  const w: World = { role: 'parent', sizes: [4, 8], credit: 3000, code: true, confirms: [], singles: [], timesAsked: [], ...opts };
  const tutor = () => ({ ...PAGE, books_on_confirm: true, plan_sizes: w.sizes });
  await signInFake(page);
  await page.route(/\.(supabase\.co|workers\.dev)\//, async (route) => {
    const request = route.request();
    const url = request.url();
    const one = (request.headers()['accept'] ?? '').includes('vnd.pgrst.object');
    const rows = (list: unknown[]) => route.fulfill(json(one ? (list[0] ?? null) : list));
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    if (/\/rpc\/confirm_lesson_plan/.test(url)) {
      const body = request.postDataJSON() as World['confirms'][number];
      w.confirms.push(body);
      if (w.slow) await new Promise((r) => setTimeout(r, w.slow));
      if (w.fails === 'refused') {
        const start = new Date(new Date(body.p_starts[1]).getTime() + 2 * 3_600_000).toISOString();
        return route.fulfill(json({ code: 'P0001', message: "Monday 1 January, 16:00: Tessa isn't available at that time. Choose another time.", details: `lesson_plan_date:${start.slice(0, 10)} ${start.slice(11, 16)}`, hint: null }, 400));
      }
      if (w.fails === 'lost' && w.confirms.length === 1) return route.abort();
      const paid = body.p_prices.reduce((a, b) => a + b, 0);
      return route.fulfill(json({ booked: true, plan_id: 'p-1', paid_rand: paid, discount_rand: 0, available_rand: w.credit - paid, lessons: body.p_starts.map((s, i) => ({ start: s, session_id: `s-${i}`, paid_rand: body.p_prices[i] })), already: false }));
    }
    if (/\/rpc\/confirm_page_booking/.test(url)) { w.singles.push(request.postDataJSON()); return route.fulfill(json(null)); }
    if (/\/rpc\/public_tutor_page/.test(url)) return route.fulfill(json(tutor()));
    if (/\/rpc\/tutor_booking_page/.test(url)) return route.fulfill(json({ ...tutor(), tutor_id: TUTOR }));
    if (/\/rpc\/tutor_page_times/.test(url)) { w.timesAsked.push(request.postDataJSON() as Record<string, unknown>); return route.fulfill(json({ now_ok: false, days: TIMES })); }
    if (/\/rest\/v1\/grade_levels/.test(url)) return rows(GRADES);
    if (/\/rest\/v1\/profiles\?/.test(url)) return rows([{ id: ME, full_name: w.role === 'parent' ? 'Pat Madeup' : 'Nia Madeup', role: w.role, avatar_url: null }]);
    if (/\/rpc\/my_date_of_birth/.test(url)) return route.fulfill(json('1985-01-01'));
    if (/\/rpc\/my_needs_surname/.test(url)) return route.fulfill(json(false));
    if (/\/rpc\/my_pending_acceptances/.test(url)) return route.fulfill(json([]));
    if (/\/rest\/v1\/parent_student_links/.test(url)) {
      if (request.method() === 'HEAD') return route.fulfill({ status: 200, headers: { ...CORS, 'content-range': '*/0' } });
      return rows(w.role === 'parent' ? [{ student_id: CHILD, relationship: 'mother', can_book_sessions: true, student_profiles: { first_name: 'Sipho', surname: 'Madeup', grade_level: 'Grade 9' } }] : []);
    }
    if (/\/rest\/v1\/guardian_consents/.test(url)) return rows([{ learner_profile_id: CHILD, withdrawn_at: null }]);
    if (/\/rest\/v1\/parent_profiles/.test(url)) return rows([{ phone_number: '081 234 5678' }]);
    if (/\/rest\/v1\/student_profiles/.test(url)) return rows([{ grade_level: 'Grade 10' }]);
    if (/\/rest\/v1\/student_subject_enrollments/.test(url)) return rows(request.method() === 'POST' ? [{ id: '55555555-5555-4555-8555-555555555555' }] : []);
    if (/\/rpc\/card_checkout_available/.test(url)) return route.fulfill(json(false));
    if (/\/rpc\/wallet_open/.test(url)) return route.fulfill(json(true));
    if (/\/rpc\/wallet_online_available/.test(url)) return route.fulfill(json(false));
    if (/\/rpc\/my_promo_quote/.test(url)) {
      const list = (request.postDataJSON() as { p_list_rand: number }).p_list_rand;
      // once a plan is booked, the code's three lessons are used
      const applies = w.code && !(w.confirms.length > 0 && !w.fails);
      return route.fulfill(json(applies ? { applies: true, percent: 15, list_rand: list, discount_rand: list - Math.round(list * 0.85), pay_rand: Math.round(list * 0.85), lesson_number: 1, lessons: 3 } : { applies: false }));
    }
    if (/\/rest\/v1\/wallets/.test(url)) return rows([{ available_rand: w.credit, held_rand: 0 }]);
    return route.fulfill(json(/\/rpc\//.test(url) ? null : []));
  });
  return w;
}

const noForbiddenWords = async (page: Page) => expect(await page.locator('body').innerText()).not.toMatch(/\b(free|instant|wallet|vetted|certified|background-checked)\b/i);
const noSideScroll = async (page: Page) => expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);

// No automatic accessibility violation (WCAG A and AA) in the part of the screen named.
async function noViolations(page: Page, within: string) {
  const results = await new AxeBuilder({ page }).include(within).withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa']).analyze();
  expect(results.violations.map((v) => `${v.id}: ${v.help} (${v.nodes[0]?.target.join(' ')})`)).toEqual([]);
}

async function openPlan(page: Page) {
  await page.goto('/t/TESSA/book');
  await page.getByRole('button', { name: 'Monthly plan' }).click({ timeout: 20_000 });
  await page.getByLabel('Subject', { exact: true }).selectOption('Geography');
  await page.getByLabel('Grade', { exact: true }).selectOption('Grade 10');
}

async function slot(page: Page, n: number, day: number, time: string) {
  const box = page.locator(`[data-plan-slot="${n}"]`);
  await box.getByLabel('Day of the week').selectOption(String(day));
  await box.getByLabel('Time (South African time)').selectOption(time);
}

async function chooseEight(page: Page) {
  await page.getByRole('button', { name: /^8 lessons/ }).click();
  await slot(page, 1, A, '16:00');
  await slot(page, 2, B, '09:00');
}

test.describe('monthly plans: the family', () => {
  test('the public page says which plans the tutor offers; without plans it says nothing', async ({ page, problems }) => {
    const w = await family(page);
    await page.goto('/t/TESSA');
    await expect(page.locator('[data-plans-offered]')).toHaveText('Monthly plans: 4 or 8 one-hour lessons with Tessa over 4 weeks, on the same days and times.', { timeout: 20_000 });
    await noForbiddenWords(page);
    w.sizes = [];
    await page.reload();
    await expect(page.getByRole('link', { name: 'Book a lesson' })).toBeVisible({ timeout: 20_000 });
    await expect(page.locator('[data-plans-offered]')).toHaveCount(0);
    expect(problems.pageErrors).toEqual([]);
  });

  test('a tutor without plans: no choice of kind, one lesson as before', async ({ page }) => {
    await family(page, { sizes: [] });
    await page.goto('/t/TESSA/book');
    await expect(page.getByRole('heading', { name: 'Your lesson' })).toBeVisible({ timeout: 20_000 });
    await expect(page.locator('[data-booking-kind]')).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Monthly plan' })).toHaveCount(0);
    await expect(page.getByLabel('Day', { exact: true })).toBeVisible();
  });

  test('a parent books eight lessons: every date, the total, the agreement with a tick, one confirm', async ({ page, problems }) => {
    const w = await family(page);
    await openPlan(page);
    await expect(page.locator('[data-booking-kind] [aria-pressed="true"]')).toHaveText('Monthly plan');
    // the price of the chosen size is said at once, with the code on the first three lessons
    await expect(page.locator('[data-plan-total]')).toHaveText('4 lessons with Tessa: R994');
    await page.getByRole('button', { name: /^8 lessons/ }).click();
    await expect(page.locator('[data-plan-total]')).toHaveText('8 lessons with Tessa: R2114');
    await expect(page.locator('[data-promo-applied]')).toHaveText('15% code applied to your first 3 lessons: R238 each');
    await expect(page.getByRole('button', { name: 'Continue' })).toBeDisabled();
    await expect(page.locator('[data-plan-slot]')).toHaveCount(2);
    expect(w.timesAsked.some((t) => t.p_days === 42 && t.p_hours === 1)).toBe(true);
    await slot(page, 1, A, '16:00');
    // the same weekday cannot be taken twice
    await expect(page.locator('[data-plan-slot="2"]').getByLabel('Day of the week').locator(`option[value="${A}"]`)).toBeDisabled();
    await expect(page.locator('[data-plan-dates]')).toHaveCount(0);
    await slot(page, 2, B, '09:00');
    const dates = page.locator('[data-plan-dates] li');
    await expect(dates).toHaveCount(8);
    const expected = [3, 4, 10, 11, 17, 18, 24, 25].map(saDate);
    for (const [i, date] of expected.entries()) {
      await expect(dates.nth(i)).toContainText(short(date));
      await expect(dates.nth(i)).toContainText(i % 2 === 0 ? '16:00 to 17:00' : '09:00 to 10:00');
      await expect(dates.nth(i)).toContainText(i < 3 ? 'R238' : 'R280');
    }
    await expect(page.locator('[data-wallet-pay]')).toContainText('These 8 lessons are R2114. After booking them you will have R886 available.');
    await noForbiddenWords(page);
    await noViolations(page, 'main');
    await page.getByRole('button', { name: 'Continue' }).click();

    const confirm = page.locator('[data-plan-confirm]');
    await expect(confirm).toContainText('Check your plan');
    await expect(confirm).toContainText('Sipho Madeup');
    await expect(confirm.locator('[data-plan-dates] li')).toHaveCount(8);
    await expect(confirm).toContainText('R2114');
    await expect(confirm.locator('[data-cancel-rule]')).toContainText('Until a session starts, you can cancel it yourself');
    const agreement = page.locator('[data-plan-agreement]');
    await expect(agreement.locator('li')).toHaveCount(8);
    await expect(agreement).toContainText('R280 an hour on the date of this plan, less any code discount');
    await expect(agreement).toContainText('Either side may end this plan at any time');
    await expect(agreement).not.toContainText('You are booking for yourself');
    const go = page.getByRole('button', { name: 'Confirm 8 lessons' });
    await expect(go).toBeDisabled();
    expect(w.confirms).toEqual([]);
    await page.getByLabel('I accept the monthly plan agreement').check();
    await expect(go).toBeEnabled();
    await noForbiddenWords(page);
    await noViolations(page, 'main');
    await go.click();

    const booked = page.locator('[data-plan-booked]');
    await expect(booked).toContainText('Booked');
    await expect(booked).toContainText('Your 8 lessons are in your sessions list.');
    await expect(booked).toContainText('R2114');
    await expect(booked).toContainText('R886');
    await expect(booked).toContainText('A plan does not renew by itself.');
    await noViolations(page, 'main');
    expect(w.confirms).toHaveLength(1);
    const sent = w.confirms[0];
    expect(sent.p_starts).toEqual(expected.map((d, i) => new Date(`${d}T${i % 2 === 0 ? '16:00' : '09:00'}:00+02:00`).toISOString()));
    expect(sent.p_prices).toEqual([238, 238, 238, 280, 280, 280, 280, 280]);
    expect(sent.p_agreement).toBe('2026-11-28');
    expect(sent.p_student).toBe(CHILD);
    expect(sent.p_level).toBe('2C');
    expect(sent.p_reference).toMatch(/^[A-Za-z0-9_-]{8,190}$/);
    expect(w.singles).toEqual([]);
    // back to the form: the code is used up, so the price is asked again
    await page.getByRole('button', { name: 'Book something else' }).click();
    await expect(page.locator('[data-plan-total]')).toHaveText('8 lessons with Tessa: R2240');
    expect(problems.pageErrors).toEqual([]);
  });

  test('a time that is taken in one of the weeks cannot be chosen, and says which date', async ({ page }) => {
    await family(page);
    await openPlan(page);
    await page.locator('[data-plan-slot="1"]').getByLabel('Day of the week').selectOption(String(C));
    const taken = page.locator('[data-plan-slot="1"] option[value="17:00"]');
    await expect(taken).toBeDisabled();
    await expect(taken).toHaveText(`17:00, not open ${short(TAKEN)}`);
    await expect(page.locator('[data-plan-slot="1"] option[value="16:00"]')).toBeEnabled();
  });

  test('two taps book once', async ({ page }) => {
    const w = await family(page, { slow: 800 });
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await page.getByRole('button', { name: 'Continue' }).click();
    await page.getByLabel('I accept the monthly plan agreement').check();
    await page.getByRole('button', { name: 'Confirm 4 lessons' }).dblclick();
    await expect(page.locator('[data-plan-booked]')).toBeVisible({ timeout: 15_000 });
    expect(w.confirms).toHaveLength(1);
  });

  test('a lost answer: confirm again sends the same reference', async ({ page }) => {
    const w = await family(page, { fails: 'lost' });
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await page.getByRole('button', { name: 'Continue' }).click();
    await page.getByLabel('I accept the monthly plan agreement').check();
    await page.getByRole('button', { name: 'Confirm 4 lessons' }).click();
    await expect(page.locator('[data-booking-refusal]')).toHaveText('We did not hear back, so we cannot say yet whether your lessons were booked. Press Confirm 4 lessons again: you will not be charged twice.', { timeout: 20_000 });
    await page.getByRole('button', { name: 'Confirm 4 lessons' }).click();
    await expect(page.locator('[data-plan-booked]')).toBeVisible({ timeout: 15_000 });
    expect(w.confirms).toHaveLength(2);
    expect(w.confirms[1]).toEqual(w.confirms[0]);
  });

  test('a clash: nothing booked, the date named, back to the choice', async ({ page }) => {
    const w = await family(page, { fails: 'refused' });
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await page.getByRole('button', { name: 'Continue' }).click();
    await page.getByLabel('I accept the monthly plan agreement').check();
    await page.getByRole('button', { name: 'Confirm 4 lessons' }).click();
    const refusal = page.locator('[data-booking-refusal]');
    await expect(refusal).toContainText(`at 16:00: Tessa isn't available at that time. Choose another time. Nothing was booked and no credit was taken.`);
    await expect(refusal).toContainText(` ${new Date(`${saDate(10)}T00:00:00Z`).getUTCDate()} `);
    await expect(page.locator('[data-plan-booked]')).toHaveCount(0);
    const before = w.timesAsked.length;
    await page.getByRole('button', { name: 'Change' }).click();
    await expect(page.locator('[data-plan-fields]')).toBeVisible();
    expect(before).toBeGreaterThan(0);
  });

  test('too little credit for the whole plan: the shortfall and Add credit, no Continue', async ({ page }) => {
    const w = await family(page, { credit: 300 });
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await expect(page.locator('[data-wallet-pay]')).toContainText('Your credit has R300. These 4 lessons cost R994. Add R694 or more.');
    await expect(page.getByRole('button', { name: 'Continue' })).toHaveCount(0);
    await page.getByRole('button', { name: 'Add credit' }).click();
    await expect(page.getByRole('dialog', { name: 'Add lesson credit' })).toBeVisible();
    expect(w.confirms).toEqual([]);
  });

  test('an adult learner books for themself and is told who "the parent" is', async ({ page }) => {
    const w = await family(page, { role: 'student', code: false });
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await page.getByRole('button', { name: 'Continue' }).click();
    await expect(page.locator('[data-plan-agreement]')).toContainText('You are booking for yourself, so "the parent" below means you.');
    await page.getByLabel('I accept the monthly plan agreement').check();
    await page.getByRole('button', { name: 'Confirm 4 lessons' }).click();
    await expect(page.locator('[data-plan-booked]')).toBeVisible();
    expect(w.confirms[0].p_student).toBe(ME);
    expect(w.confirms[0].p_prices).toEqual([280, 280, 280, 280]);
  });

  test('on small phones nothing scrolls sideways', async ({ page }) => {
    await page.setViewportSize({ width: 360, height: 640 });
    await family(page);
    await openPlan(page);
    await page.getByRole('button', { name: /^8 lessons/ }).click();
    await slot(page, 1, C, '16:00');
    await slot(page, 2, B, '09:00');
    await noSideScroll(page);
    await page.getByRole('button', { name: 'Continue' }).click();
    await expect(page.locator('[data-plan-agreement]')).toBeVisible();
    await noSideScroll(page);
  });

  test('screenshots 390 wide', async ({ page }) => {
    const dir = process.env.PLAN_SCREENS;
    test.skip(!dir, 'set PLAN_SCREENS to save them');
    await page.setViewportSize({ width: 390, height: 844 });
    const w = await family(page);
    const shot = async (name: string, fullPage = true) => {
      await page.evaluate(() => document.fonts.ready);
      await page.screenshot({ path: `${dir}/${name}.png`, fullPage, animations: 'disabled' });
    };
    await page.goto('/t/TESSA');
    await expect(page.locator('[data-plans-offered]')).toBeVisible({ timeout: 20_000 });
    await shot('1-public-page', false);
    await openPlan(page);
    await chooseEight(page);
    await expect(page.locator('[data-plan-dates] li')).toHaveCount(8);
    await shot('2-choose-days-and-times');
    await page.getByRole('button', { name: 'Continue' }).click();
    await expect(page.locator('[data-plan-agreement]')).toBeVisible();
    await shot('3-check-and-agree');
    await shot('3a-check-first-screen', false);
    await page.getByLabel('I accept the monthly plan agreement').check();
    await page.getByRole('button', { name: 'Confirm 8 lessons' }).click();
    await expect(page.locator('[data-plan-booked]')).toBeVisible();
    await shot('4-booked');
    w.credit = 300;
    w.confirms = [];
    await openPlan(page);
    await slot(page, 1, C, '16:00');
    await expect(page.locator('[data-wallet-pay]')).toContainText('Add R694 or more.');
    await shot('5-not-enough-credit');
    w.credit = 3000;
    w.fails = 'refused';
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await page.getByRole('button', { name: 'Continue' }).click();
    await page.getByLabel('I accept the monthly plan agreement').check();
    await page.getByRole('button', { name: 'Confirm 4 lessons' }).click();
    await expect(page.locator('[data-booking-refusal]')).toBeVisible();
    await shot('6-a-date-taken');
  });
});

// ---- the tutor ---------------------------------------------------------------------------------------------------------------------------------
interface TutorWorld { onConfirm: boolean; pageOn: boolean; sizes: number[]; saved: number[][]; missing?: boolean }

async function teach(page: Page, opts: Partial<TutorWorld> = {}): Promise<TutorWorld> {
  const w: TutorWorld = { onConfirm: true, pageOn: true, sizes: [], saved: [], ...opts };
  const mine = () => ({ is_tutor: true, page_on: w.pageOn, books_on_confirm: w.onConfirm, sizes: w.sizes });
  await signInFake(page);
  await page.route(/\.(supabase\.co|workers\.dev)\//, async (route) => {
    const request = route.request();
    const url = request.url();
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'my_plan_settings') return w.missing ? route.fulfill(json({ code: 'PGRST202', message: 'Could not find the function' }, 404)) : route.fulfill(json(mine()));
    if (rpc === 'set_my_plan_sizes') {
      const sizes = (request.postDataJSON() as { p_sizes: number[] }).p_sizes;
      w.saved.push(sizes);
      w.sizes = sizes;
      return route.fulfill(json(mine()));
    }
    if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: 'TESSA', can_be_public: true, is_public: w.pageOn }));
    if (rpc === 'my_page_books_on_confirm') return route.fulfill(json(w.onConfirm));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1985-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Tessa Madeup', role: 'tutor', avatar_url: null }]));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) return route.fulfill(json({ id: ME, headline: null, hourly_rate: 280, currency_code: 'ZAR', is_verified: true, onboarding_status: 'approved', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: null, repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Tessa Madeup', avatar_url: null }, tutor_subject_competencies: [], tier_definitions: null, schools_institutions: null }));
    if (/\/rest\/v1\/(policy_acceptances|parent_student_links)/.test(url)) return route.fulfill(json([]));
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
    return route.fulfill(json(/\/rpc\//.test(url) ? null : []));
  });
  await page.goto('/');
  if (page.viewportSize() && page.viewportSize()!.width < 640) await page.getByRole('button', { name: /^Teach$/ }).last().click();
  else await page.getByRole('navigation').getByRole('button', { name: 'Teach' }).first().click();
  await expect(page.getByTestId('public-page-card')).toBeVisible({ timeout: 20_000 });
  return w;
}

test.describe('monthly plans: the tutor', () => {
  test('off by default; the tutor ticks sizes and switches plans on, changes them, switches off', async ({ page, problems }) => {
    const w = await teach(page);
    const card = page.getByTestId('monthly-plan-switch');
    await expect(card.locator('[data-plans-state="off"]')).toBeVisible();
    for (const box of await card.getByRole('checkbox').all()) await expect(box).not.toBeChecked();
    await expect(card.getByRole('button', { name: 'Switch on monthly plans' })).toBeDisabled();
    await card.getByLabel('8 lessons (2 a week)').check();
    await card.getByLabel('4 lessons (1 a week)').check();
    await card.getByRole('button', { name: 'Switch on monthly plans' }).click();
    await expect(card.locator('[data-plans-state="on"]')).toHaveText('Switched on: families can book 4 or 8 lessons over 4 weeks from your page.');
    await expect(card.getByRole('button', { name: 'Save sizes' })).toBeDisabled();
    await card.getByLabel('12 lessons (3 a week)').check();
    await card.getByRole('button', { name: 'Save sizes' }).click();
    await expect(card.locator('[data-plans-state="on"]')).toContainText('4, 8 or 12');
    await noViolations(page, '[data-testid="monthly-plan-switch"]');
    await card.getByRole('button', { name: 'Switch off monthly plans' }).click();
    await expect(card.locator('[data-plans-state="off"]')).toBeVisible();
    expect(w.saved).toEqual([[4, 8], [4, 8, 12], []]);
    await noForbiddenWords(page);
    expect(problems.pageErrors).toEqual([]);
  });

  test('a tutor whose page does not book on confirm is told why, with no switch', async ({ page }) => {
    await teach(page, { onConfirm: false });
    const card = page.getByTestId('monthly-plan-switch');
    await expect(card).toContainText('Monthly plans need a page where families book without asking you first');
    await expect(card.getByRole('checkbox')).toHaveCount(0);
    await expect(card.getByRole('button')).toHaveCount(0);
  });

  test('a database without monthly plans: nothing extra on the screen', async ({ page }) => {
    await teach(page, { missing: true });
    await page.waitForTimeout(1500);
    await expect(page.getByTestId('monthly-plan-switch')).toHaveCount(0);
  });

  test('screenshots 390 wide', async ({ page }) => {
    const dir = process.env.PLAN_SCREENS;
    test.skip(!dir, 'set PLAN_SCREENS to save them');
    await page.setViewportSize({ width: 390, height: 844 });
    const w = await teach(page);
    // the whole 390-wide screen, with the card's lower end (where the switch is) in view
    const shot = async (name: string) => {
      await page.getByTestId('monthly-plan-switch').evaluate((el) => el.scrollIntoView({ block: 'center' }));
      await page.screenshot({ path: `${dir}/${name}.png`, animations: 'disabled' });
    };
    await expect(page.getByTestId('monthly-plan-switch')).toBeVisible();
    await shot('7-tutor-switch-off');
    await page.getByLabel('4 lessons (1 a week)').check();
    await page.getByLabel('8 lessons (2 a week)').check();
    await page.getByRole('button', { name: 'Switch on monthly plans' }).click();
    await expect(page.locator('[data-plans-state="on"]')).toBeVisible();
    await shot('8-tutor-switch-on');
    await noSideScroll(page);
    w.onConfirm = false;
    w.sizes = [];
    await page.reload();
    if (page.viewportSize()!.width < 640) await page.getByRole('button', { name: /^Teach$/ }).last().click();
    await expect(page.locator('[data-plans-need]')).toBeVisible({ timeout: 20_000 });
    await shot('9-tutor-needs-booking-on-confirm');
  });
});
