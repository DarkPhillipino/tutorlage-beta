import AxeBuilder from '@axe-core/playwright';
import { gotoTeaching } from './teaching';
import type { Page } from '@playwright/test';
import { test, expect, signInFake } from './fixtures';

// MONTHLY PLANS (PM lines 91 to 96, 28 Nov 2026), the part a browser can show with the database MOCKED (nothing here touches dev or production; the people are made up): the tutor's weekly maximums, requests and
// plans; the tutor's public page; and a family choosing a package the tutor has room for or asking for a custom one, reading every date and the agreement with its choices, and confirming once. The database
// rules are supabase/tests/monthly_plans.sql. With PLAN_SCREENS=<folder> the screenshot tests save PNGs 390 pixels wide there (run them on the chromium project).

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const TUTOR = '22222222-2222-4222-8222-222222222222';
const CHILD = '44444444-4444-4444-8444-444444444444';
// Dates in South African time, as the page works them out. The plan's four weeks start two days ahead.
const saDate = (n: number) => new Date(Date.now() + 2 * 3_600_000 + n * 86_400_000).toISOString().slice(0, 10);
const weekday = (iso: string) => new Date(`${iso}T00:00:00Z`).getUTCDay();
const A = weekday(saDate(3));
const B = weekday(saDate(4));
const C = weekday(saDate(6));
const TAKEN = saDate(19); // 17:00 is taken on the third of those weekdays five days ahead
const at = (date: string, time: string) => new Date(`${date}T${time}:00+02:00`).toISOString();
const short = (iso: string) => {
  const d = new Date(`${iso}T00:00:00Z`);
  return `${['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][d.getUTCDay()]} ${d.getUTCDate()} ${['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.getUTCMonth()]}`;
};
// Open: every day of the four weeks at 09:00, 16:00 and 17:00, except 17:00 on one date.
const TIMES = Array.from({ length: 40 }, (_, i) => saDate(i + 2)).map((date) => ({ date, times: date === TAKEN ? ['09:00', '16:00'] : ['09:00', '16:00', '17:00'] }));
const weeksOf = (caps: number[]) => caps.map((capacity, i) => ({ from: saDate(2 + 7 * i), capacity }));
const sizesOf = (capacity: number) => [4, 8, 12, capacity].filter((n, i, all) => n >= 1 && n <= capacity && all.indexOf(n) === i).sort((a, b) => a - b);

const PAGE = {
  code: 'TESSA', first_name: 'Tessa', level_id: '2C', level_name: 'Academic Mentors', tier_line: null, price: 280, currency: 'ZAR',
  basis: { kind: 'credential', label: 'Student teacher enrolled in a B.Ed or PGCE (proof of enrolment)' }, discount: { percent: 15, lessons: 3 },
  subjects: [{ subject: 'English Home Language', min_grade: 'Grade 4', max_grade: 'Grade 12' }, { subject: 'Geography', min_grade: 'Grade 8', max_grade: 'Grade 12' }],
  hours: 'Monday to Friday, 4pm to 8pm; Saturday and Sunday, 9am to 8pm', taking_requests: true, photo: null,
};
const TRAVEL = { rate: 4.95, free_km: 10, max_km: 25, limit_km: 25, tutor_max_km: null };
const GRADES = ['Grade R', ...Array.from({ length: 12 }, (_, i) => `Grade ${i + 1}`)].map((name) => ({ name }));

interface Confirm { p_starts: string[]; p_prices: number[]; p_reference: string; p_agreement: string; p_student: string; p_level: string; p_from: string; p_choices: Record<string, string>; p_request: string | null; p_enrollment: string }
interface World {
  role: 'parent' | 'student';
  plans: boolean;
  caps: number[];
  visit: boolean;
  travel: Record<string, unknown> | null; // travel charging, as the database answers it
  name: string;
  learner: string;
  sessions: Record<string, unknown>[];
  inPerson: { session_id: string; place: string }[];
  credit: number;
  code: boolean;
  requests: Record<string, unknown>[];
  mine: Record<string, unknown>[];
  confirms: Confirm[];
  asks: Record<string, unknown>[];
  calls: { fn: string; body: Record<string, unknown> }[];
  timesAsked: Record<string, unknown>[];
  singles: unknown[];
  fails?: 'refused' | 'lost';
  slow?: number;
}

async function family(page: Page, opts: Partial<World> = {}): Promise<World> {
  const w: World = { role: 'parent', plans: true, caps: [3, 3, 2, 2], visit: false, travel: null, name: 'Tessa', learner: 'Sipho', sessions: [], inPerson: [], credit: 3500, code: true, requests: [], mine: [], confirms: [], asks: [], calls: [], timesAsked: [], singles: [], ...opts };
  const tutor = () => ({ ...PAGE, first_name: w.name, books_on_confirm: true, plans: w.plans });
  await signInFake(page);
  await page.route(/\.(supabase\.co|workers\.dev)\//, async (route) => {
    const request = route.request();
    const url = request.url();
    const one = (request.headers()['accept'] ?? '').includes('vnd.pgrst.object');
    const rows = (list: unknown[]) => route.fulfill(json(one ? (list[0] ?? null) : list));
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'confirm_lesson_plan') {
      const body = request.postDataJSON() as Confirm;
      w.confirms.push(body);
      if (w.slow) await new Promise((r) => setTimeout(r, w.slow));
      if (w.fails === 'refused') {
        const start = new Date(new Date(body.p_starts[1]).getTime() + 2 * 3_600_000).toISOString();
        return route.fulfill(json({ code: 'P0001', message: "Monday 1 January, 16:00: Tessa isn't available at that time. Choose another time.", details: `lesson_plan_date:${start.slice(0, 10)} ${start.slice(11, 16)}`, hint: null }, 400));
      }
      if (w.fails === 'lost' && w.confirms.length === 1) return route.abort();
      const paid = body.p_prices.reduce((a, b) => a + b, 0);
      const travelRand = Number((w.requests.find((r) => r.id === body.p_request) as { travel_rand?: number } | undefined)?.travel_rand ?? 0);
      w.requests = w.requests.filter((r) => r.id !== body.p_request);
      return route.fulfill(json({ booked: true, plan_id: 'p-1', travel_rand: travelRand, paid_rand: paid, discount_rand: 0, available_rand: w.credit - paid, lessons: body.p_starts.map((s, i) => ({ start: s, session_id: `s-${i}`, paid_rand: body.p_prices[i] })), already: false }));
    }
    if (rpc === 'request_custom_plan') {
      const body = request.postDataJSON() as Record<string, unknown>;
      w.asks.push(body);
      if (w.fails === 'refused') return route.fulfill(json({ code: 'P0001', message: 'You already have a custom package waiting with Tessa. Cancel it first to ask for another.' }, 400));
      w.requests = [{ id: 'req-1', status: 'asked', student_id: body.p_student, learner: 'Sipho', enrollment_id: body.p_enrollment, subject: 'Geography', grade: 'Grade 10', level_id: '2C', from: body.p_from, starts: body.p_starts, mode: body.p_mode, place: body.p_place, expires_at: at(saDate(2), '12:00') }];
      return route.fulfill(json({ asked: true, request_id: 'req-1', already: false }));
    }
    if (rpc === 'request_visit_plan') {
      const body = request.postDataJSON() as Record<string, unknown>;
      w.asks.push(body);
      const per = Math.round(Math.max(Number(body.p_distance_km) - 10, 0) * 2 * 4.95);
      const starts = body.p_starts as string[];
      w.requests = [{ id: 'req-2', status: 'asked', student_id: body.p_student, learner: 'Sipho', enrollment_id: body.p_enrollment, subject: 'Geography', grade: 'Grade 10', level_id: '2C', from: body.p_from, starts, mode: 'in_person', place: body.p_place, distance_km: body.p_distance_km, travel_per_visit: per, travel_rand: per * starts.length, expires_at: at(saDate(2), '12:00') }];
      return route.fulfill(json({ asked: true, request_id: 'req-2', already: false, travel_per_visit: per, travel_rand: per * starts.length }));
    }
    if (rpc === 'tutor_plan_offer') {
      const capacity = w.caps.reduce((a, b) => a + b, 0);
      return route.fulfill(json({ on: w.plans, from: saDate(2), weeks: w.plans ? weeksOf(w.caps) : [], capacity: w.plans ? capacity : 0, sizes: w.plans ? sizesOf(capacity) : [], contact_allowed: w.visit, agreement_version: w.visit ? '2026-11-28b' : '2026-11-28-online', requests: w.requests, plans: w.mine, travel: w.travel }));
    }
    if (rpc === 'cancel_plan_request' || rpc === 'set_plan_contact') {
      const body = request.postDataJSON() as Record<string, unknown>;
      w.calls.push({ fn: rpc, body });
      if (rpc === 'cancel_plan_request') w.requests = [];
      else w.mine = w.mine.map((p) => ({ ...p, contact: body.p_contact, contact_detail: body.p_detail }));
      return route.fulfill({ status: 204, headers: CORS });
    }
    if (rpc === 'confirm_page_booking') { w.singles.push(request.postDataJSON()); return route.fulfill(json(null)); }
    if (rpc === 'my_in_person_lessons') return route.fulfill(json(w.inPerson));
    if (/\/rest\/v1\/sessions\?/.test(url)) return rows(w.sessions);
    if (rpc === 'public_tutor_page') return route.fulfill(json(tutor()));
    if (rpc === 'tutor_booking_page') return route.fulfill(json({ ...tutor(), tutor_id: TUTOR }));
    if (rpc === 'tutor_page_times') { w.timesAsked.push(request.postDataJSON() as Record<string, unknown>); return route.fulfill(json({ now_ok: false, days: TIMES })); }
    if (/\/rest\/v1\/grade_levels/.test(url)) return rows(GRADES);
    if (/\/rest\/v1\/profiles\?/.test(url)) return rows([{ id: ME, full_name: w.role === 'parent' ? 'Pat Madeup' : 'Nia Madeup', role: w.role, avatar_url: null }]);
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1985-01-01'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (/\/rest\/v1\/parent_student_links/.test(url)) {
      if (request.method() === 'HEAD') return route.fulfill({ status: 200, headers: { ...CORS, 'content-range': '*/0' } });
      return rows(w.role === 'parent' ? [{ student_id: CHILD, relationship: 'mother', can_book_sessions: true, student_profiles: { first_name: w.learner, surname: 'Madeup', grade_level: 'Grade 9' } }] : []);
    }
    if (/\/rest\/v1\/guardian_consents/.test(url)) return rows([{ learner_profile_id: CHILD, withdrawn_at: null }]);
    if (/\/rest\/v1\/parent_profiles/.test(url)) return rows([{ phone_number: '081 234 5678' }]);
    if (/\/rest\/v1\/student_profiles/.test(url)) return rows([{ grade_level: 'Grade 10' }]);
    if (/\/rest\/v1\/student_subject_enrollments/.test(url)) return rows(request.method() === 'POST' ? [{ id: '55555555-5555-4555-8555-555555555555' }] : []);
    if (rpc === 'card_checkout_available') return route.fulfill(json(false));
    if (rpc === 'wallet_open') return route.fulfill(json(true));
    if (rpc === 'wallet_online_available') return route.fulfill(json(false));
    if (rpc === 'my_promo_quote') {
      const list = (request.postDataJSON() as { p_list_rand: number }).p_list_rand;
      const applies = w.code && !(w.confirms.length > 0 && !w.fails); // once a plan is booked, the code's three lessons are used
      return route.fulfill(json(applies ? { applies: true, percent: 15, list_rand: list, discount_rand: list - Math.round(list * 0.85), pay_rand: Math.round(list * 0.85), lesson_number: 1, lessons: 3 } : { applies: false }));
    }
    if (/\/rest\/v1\/wallets/.test(url)) return rows([{ available_rand: w.credit, held_rand: 0 }]);
    return route.fulfill(json(rpc ? null : []));
  });
  return w;
}

const noForbiddenWords = async (page: Page) => expect((await page.locator('body').innerText()).replace(/free times/g, 'open times')).not.toMatch(/\b(free|instant|wallet|vetted|certified|background-checked)\b/i);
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

const pack = (page: Page, n: number | 'custom') => page.locator(`[data-plan-package="${n}"]`);
const lessonSelects = (page: Page, week?: number) => page.locator(week ? `[data-plan-week="${week}"] select` : '[data-plan-weeks] select');

async function chooseTen(page: Page) {
  await pack(page, 10).click();
  await slot(page, 1, A, '16:00');
  await slot(page, 2, B, '09:00');
  await slot(page, 3, C, '16:00');
}
// weeks of 3, 3, 2, 2: the first three weekly days in weeks one and two, the first two after
const TEN = [3, 4, 6, 10, 11, 13, 17, 18, 24, 25].map((n, i) => ({ date: saDate(n), time: [1, 4, 7, 9].includes(i) ? '09:00' : '16:00' }));

test.describe('monthly plans: the family', () => {
  test('the public page says plans are offered; without plans it says nothing', async ({ page, problems }) => {
    const w = await family(page);
    await page.goto('/t/TESSA');
    await expect(page.locator('[data-plans-offered]')).toHaveText("Monthly plans: book 4 weeks of lessons with Tessa at once, or ask for a custom package, as far as Tessa's free times allow.", { timeout: 20_000 });
    w.plans = false;
    await page.reload();
    await expect(page.getByRole('link', { name: 'Book a lesson' })).toBeVisible({ timeout: 20_000 });
    await expect(page.locator('[data-plans-offered]')).toHaveCount(0);
    // WebKit reports the page-view count call that the reload cuts off as an error; any other error still fails.
    expect(problems.pageErrors.filter((e) => !/count_tutor_page_event due to access control checks/.test(e))).toEqual([]);
  });

  test('a tutor without plans: no choice of kind, one lesson as before', async ({ page }) => {
    await family(page, { plans: false });
    await page.goto('/t/TESSA/book');
    await expect(page.getByRole('heading', { name: 'Your lesson' })).toBeVisible({ timeout: 20_000 });
    await expect(page.locator('[data-booking-kind]')).toHaveCount(0);
    await expect(page.locator('[data-my-plans]')).toHaveCount(0);
    await expect(page.getByLabel('Day', { exact: true })).toBeVisible();
  });

  test('only the packages there is room for, the room itself, and the custom package last', async ({ page }) => {
    const w = await family(page);
    await openPlan(page);
    await expect(page.locator('[data-plan-package]')).toHaveCount(4);
    expect(await page.locator('[data-plan-package]').evaluateAll((els) => els.map((e) => e.getAttribute('data-plan-package')))).toEqual(['4', '8', '10', 'custom']);
    await expect(pack(page, 4)).toContainText('1 a week');
    await expect(pack(page, 8)).toContainText('2 a week');
    await expect(pack(page, 10)).toContainText('3, 3, 2 and 2 in the four weeks');
    await expect(pack(page, 10)).toContainText('R2674');
    await expect(pack(page, 'custom')).toContainText('Choose your own number and days. Tessa says yes or no first.');
    await pack(page, 'custom').click();
    expect(await page.getByLabel('Number of lessons').locator('option').count()).toBe(10);
    expect(w.timesAsked.some((t) => t.p_days === 42 && t.p_hours === 1)).toBe(true);
    await noForbiddenWords(page);
  });

  test('no room: it says so and offers nothing', async ({ page }) => {
    await family(page, { caps: [0, 0, 0, 0] });
    await openPlan(page);
    await expect(page.locator('[data-plan-no-room]')).toHaveText('Tessa has no room for a plan in the next 4 weeks. Book single lessons, or come back later.');
    await expect(page.locator('[data-plan-package]')).toHaveCount(0);
    await expect(page.locator('[data-plan-pay]')).toHaveCount(0);
  });

  test('a parent books ten lessons in weeks of 3, 3, 2 and 2: every date, the total, the agreement, one confirm', async ({ page, problems }) => {
    const w = await family(page);
    await openPlan(page);
    await chooseTen(page);
    await expect(page.locator('[data-plan-slot]')).toHaveCount(3);
    for (const [week, count] of [[1, 3], [2, 3], [3, 2], [4, 2]]) await expect(lessonSelects(page, week)).toHaveCount(count);
    const chosen = await lessonSelects(page).evaluateAll((els) => els.map((e) => (e as HTMLSelectElement).value));
    expect(chosen).toEqual(TEN.map((l) => `${l.date} ${l.time}`));
    await expect(page.locator('[data-plan-total]')).toHaveText('10 lessons with Tessa: R2674');
    await expect(page.locator('[data-wallet-pay]')).toContainText('These 10 lessons are R2674. After booking them you will have R826 available.');
    await noViolations(page, 'main');
    await page.getByRole('button', { name: 'Continue' }).click();

    const confirm = page.locator('[data-plan-confirm]');
    await expect(confirm).toContainText('Sipho Madeup');
    await expect(confirm.locator('[data-plan-dates] li')).toHaveCount(10);
    await expect(confirm.locator('[data-plan-dates] li').first()).toContainText(short(saDate(3)));
    await expect(confirm.locator('[data-cancel-rule]')).toContainText('Cancel before the day of the lesson and the full price goes back to your credit at once');
    const agreement = page.locator('[data-plan-agreement]');
    await expect(agreement.locator('[data-plan-points] > li')).toHaveCount(8);
    await expect(agreement).toContainText('The lessons listed above are booked when the parent confirms.');
    await expect(agreement).toContainText('Lessons are online only.');
    await expect(agreement.locator('input[type="radio"]')).toHaveCount(0);
    const go = page.getByRole('button', { name: 'Confirm 10 lessons' });
    await expect(go).toBeDisabled();
    await page.getByLabel('I accept the monthly plan agreement').check();
    await expect(go).toBeEnabled();
    await noViolations(page, 'main');
    await noForbiddenWords(page);
    await go.click();

    const booked = page.locator('[data-plan-booked]');
    await expect(booked).toContainText('Your 10 lessons are in your sessions list.');
    await expect(booked).toContainText('R826');
    await noViolations(page, 'main');
    expect(w.confirms).toHaveLength(1);
    const sent = w.confirms[0];
    expect(sent.p_starts).toEqual(TEN.map((l) => at(l.date, l.time)));
    expect(sent.p_prices).toEqual([238, 238, 238, 280, 280, 280, 280, 280, 280, 280]);
    expect(sent.p_from).toBe(saDate(2));
    expect(sent.p_agreement).toBe('2026-11-28-online');
    expect(sent.p_choices).toEqual({});
    expect(sent.p_request).toBeNull();
    expect(sent.p_student).toBe(CHILD);
    expect(sent.p_reference).toMatch(/^[A-Za-z0-9_-]{8,190}$/);
    expect(w.singles).toEqual([]);
    await page.getByRole('button', { name: 'Book something else' }).click();
    await expect(page.locator('[data-plan-total]')).toContainText('lessons with Tessa');
    expect(problems.pageErrors).toEqual([]);
  });

  test('a time taken in one week is said, and that one lesson is chosen by hand', async ({ page }) => {
    await family(page);
    await openPlan(page);
    const C5 = weekday(TAKEN);
    await page.locator('[data-plan-slot="1"]').getByLabel('Day of the week').selectOption(String(C5));
    await expect(page.locator('[data-plan-slot="1"] option[value="17:00"]')).toHaveText(`17:00, not open ${short(TAKEN)}`);
    await page.locator('[data-plan-slot="1"]').getByLabel('Time (South African time)').selectOption('17:00');
    await expect(page.locator('[data-plan-missing]')).toHaveText('1 lesson still needs a day and time.');
    await expect(page.getByRole('button', { name: 'Continue' })).toBeDisabled();
    await expect(lessonSelects(page, 3)).toHaveValue('');
    await lessonSelects(page, 3).selectOption(`${TAKEN} 16:00`);
    await expect(page.locator('[data-plan-missing]')).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Continue' })).toBeEnabled();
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
    await family(page, { fails: 'refused' });
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await page.getByRole('button', { name: 'Continue' }).click();
    await page.getByLabel('I accept the monthly plan agreement').check();
    await page.getByRole('button', { name: 'Confirm 4 lessons' }).click();
    await expect(page.locator('[data-booking-refusal]')).toContainText("at 16:00: Tessa isn't available at that time. Choose another time. Nothing was booked and no credit was taken.");
    await expect(page.locator('[data-plan-booked]')).toHaveCount(0);
    await page.getByRole('button', { name: 'Change' }).click();
    await expect(page.locator('[data-plan-fields]')).toBeVisible();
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

  test('a custom package: asked, nothing booked or charged, then shown as waiting and cancellable', async ({ page }) => {
    const w = await family(page);
    await openPlan(page);
    await pack(page, 'custom').click();
    await page.getByLabel('Number of lessons').selectOption('6');
    await expect(page.locator('[data-plan-slot]')).toHaveCount(2);
    await slot(page, 1, A, '16:00');
    await slot(page, 2, B, '09:00');
    await expect(page.locator('[data-wait-note]')).toHaveText('Nothing is booked or charged until Tessa accepts and you confirm.');
    await expect(page.getByRole('button', { name: 'Continue' })).toHaveCount(0);
    await page.getByRole('button', { name: 'Ask Tessa' }).click();
    await expect(page.locator('[data-plan-asked]')).toContainText('Nothing is booked or charged.');
    expect(w.asks).toHaveLength(1);
    expect((w.asks[0].p_starts as string[]).length).toBe(6);
    expect(w.asks[0].p_price).toBe(6 * 280 - 3 * 42);
    expect(w.asks[0].p_mode).toBeNull();
    expect(w.confirms).toEqual([]);
    await page.getByRole('button', { name: "Back to Tessa's page" }).click();
    const waiting = page.locator('[data-my-request="asked"]');
    await expect(waiting).toContainText('Custom package: 6 lessons for Sipho');
    await expect(waiting).toContainText('Waiting for Tessa to answer. Nothing is booked or charged.');
    await waiting.getByRole('button', { name: 'Cancel request' }).click();
    await expect(page.locator('[data-my-plans]')).toHaveCount(0);
    expect(w.calls).toEqual([{ fn: 'cancel_plan_request', body: { p_request: 'req-1' } }]);
  });

  test('a refused request keeps its reason on the screen', async ({ page }) => {
    const w = await family(page, { fails: 'refused' });
    await openPlan(page);
    await pack(page, 'custom').click();
    await slot(page, 1, A, '16:00');
    await page.getByRole('button', { name: 'Ask Tessa' }).click();
    const refusal = page.locator('[data-booking-refusal]');
    await expect(refusal).toContainText('You already have a custom package waiting with Tessa.');
    await expect(refusal).toContainText('Nothing was sent, booked or charged.');
    // the times are asked again; the reason stays
    await expect.poll(() => w.timesAsked.length).toBeGreaterThan(1);
    await expect(page.getByRole('button', { name: 'Ask Tessa' })).toBeVisible();
    await expect(refusal).toBeVisible();
    await expect(page.locator('[data-plan-asked]')).toHaveCount(0);
  });

  test('a custom package accepted before the choices for the tutor changed cannot be confirmed', async ({ page }) => {
    const starts = [3, 5].map((n) => at(saDate(n), '16:00'));
    const w = await family(page, { visit: true, requests: [{ id: 'req-9', status: 'accepted', student_id: CHILD, learner: 'Sipho', enrollment_id: 'e-9', subject: 'Geography', grade: 'Grade 10', level_id: '2C', from: saDate(2), starts, mode: null, place: null, expires_at: starts[0] }] });
    await page.goto('/t/TESSA/book');
    await page.getByRole('button', { name: 'Check and confirm' }).click({ timeout: 20_000 });
    await expect(page.locator('[data-plan-changed]')).toContainText('Cancel this request and ask again.');
    await page.getByLabel('I accept the monthly plan agreement').check();
    await expect(page.getByRole('button', { name: 'Confirm 2 lessons' })).toBeDisabled();
    expect(w.confirms).toEqual([]);
  });

  test('an accepted custom package: check, agree and confirm, with its own dates and id', async ({ page }) => {
    const starts = [3, 5, 12].map((n) => at(saDate(n), '16:00'));
    const w = await family(page, { requests: [{ id: 'req-9', status: 'accepted', student_id: CHILD, learner: 'Sipho', enrollment_id: 'e-9', subject: 'Geography', grade: 'Grade 10', level_id: '2C', from: saDate(2), starts, mode: null, place: null, expires_at: starts[0] }] });
    await page.goto('/t/TESSA/book');
    const card = page.locator('[data-my-request="accepted"]');
    await expect(card).toContainText('Tessa accepted. Check and confirm to book. Nothing is booked yet.', { timeout: 20_000 });
    await card.getByRole('button', { name: 'Check and confirm' }).click();
    await expect(page.locator('[data-plan-confirm] [data-plan-dates] li')).toHaveCount(3);
    await expect(page.locator('[data-plan-confirm]')).toContainText('R714');
    await page.getByLabel('I accept the monthly plan agreement').check();
    await page.getByRole('button', { name: 'Confirm 3 lessons' }).click();
    await expect(page.locator('[data-plan-booked]')).toBeVisible();
    expect(w.confirms[0].p_request).toBe('req-9');
    expect(w.confirms[0].p_enrollment).toBe('e-9');
    expect(w.confirms[0].p_starts).toEqual(starts);
  });

  test('an approved tutor: online or in person and the contact choice, neither pre-ticked, both required', async ({ page, problems }) => {
    const w = await family(page, { visit: true });
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await page.getByRole('button', { name: 'Continue' }).click();
    const agreement = page.locator('[data-plan-agreement]');
    await expect(agreement.locator('[data-plan-points] > li')).toHaveCount(9);
    await expect(agreement).toContainText('online or in person as ticked above');
    await expect(agreement.locator('input[type="radio"]')).toHaveCount(4);
    for (const radio of await agreement.locator('input[type="radio"]').all()) await expect(radio).not.toBeChecked();
    await expect(agreement.locator('[data-plan-travel]')).toContainText('Up to 10 km each way by road the lesson price is all, and Tessa pays their own travel.');
    await expect(agreement.locator('[data-plan-travel]')).toContainText('R4.95 for each km beyond those 10');
    const go = page.getByRole('button', { name: 'Confirm 4 lessons' });
    await page.getByLabel('I accept the monthly plan agreement').check();
    await expect(go).toBeDisabled();
    await agreement.getByRole('radio', { name: 'In person' }).check();
    await expect(agreement).toContainText('you or an adult you choose is there for the whole lesson');
    await agreement.getByLabel('Where will the lessons be?').fill('12 Test Road, Kempton Park');
    await expect(go).toBeDisabled();
    await agreement.getByRole('radio', { name: /may contact the learner directly/ }).check();
    await expect(go).toBeDisabled();
    await agreement.getByLabel('Number or app the tutor may use').fill('WhatsApp 082 000 0000');
    await expect(go).toBeEnabled();
    await noViolations(page, 'main');
    await noForbiddenWords(page);
    await go.click();
    await expect(page.locator('[data-plan-booked]')).toBeVisible();
    expect(w.confirms[0].p_agreement).toBe('2026-11-28b');
    expect(w.confirms[0].p_choices).toEqual({ mode: 'in_person', place: '12 Test Road, Kempton Park', contact: 'direct', contact_detail: 'WhatsApp 082 000 0000' });
    expect(problems.pageErrors).toEqual([]);
  });

  test('in person with travel charged: the distance, what each visit costs, the tutor asked first, then the confirm with the travel', async ({ page, problems }) => {
    const w = await family(page, { visit: true, travel: TRAVEL });
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    const where = page.locator('[data-plan-where]');
    await expect(where.locator('[data-plan-travel]')).toContainText('R4.95 for each km beyond those 10');
    await expect(where.locator('[data-plan-travel]')).toContainText('Tessa teaches in person up to 25 km each way.');
    const go = page.getByRole('button', { name: 'Continue' });
    await expect(go).toBeDisabled();
    await where.getByRole('radio', { name: 'In person' }).check();
    await where.getByLabel('Where will the lessons be?').fill('12 Test Road, Kempton Park');
    await expect(go).toBeDisabled();
    await where.getByLabel('Distance each way by road, in km').fill('30');
    await expect(where.locator('[data-plan-km-answer]')).toHaveText('Tessa teaches in person up to 25 km each way by road. Further away, choose online.');
    await expect(page.locator('[data-need-where]')).toHaveText('Say where the lessons will be and how far it is to continue.');
    await expect(go).toBeDisabled();
    await where.getByLabel('Distance each way by road, in km').fill('14');
    await expect(where.locator('[data-plan-km-answer]')).toHaveText('Travel: R40 a visit.');
    await expect(page.locator('[data-plan-travel-total]')).toHaveText('Travel: R40 a visit, R160 for 4 visits.');
    await expect(go).toHaveCount(0);
    await noViolations(page, 'main');
    await noForbiddenWords(page);
    await noSideScroll(page);
    await page.getByRole('button', { name: 'Ask Tessa' }).click();
    await expect(page.locator('[data-plan-asked]')).toBeVisible();
    expect([w.asks[0].p_distance_km, w.asks[0].p_place]).toEqual([14, '12 Test Road, Kempton Park']);
    // let the page finish asking everything again (a reload that cuts a fetch short is an error in WebKit)
    await page.getByRole('button', { name: "Back to Tessa's page" }).click();
    await expect(page.locator('[data-my-request="asked"] [data-my-travel]')).toBeVisible();
    await expect(page.locator('[data-plan-pay]')).toBeVisible();
    await page.waitForTimeout(1000);
    // the tutor accepted
    w.requests = w.requests.map((r) => ({ ...r, status: 'accepted' }));
    await page.reload();
    await expect(page.locator('[data-my-travel]')).toHaveText('Travel asked: R160 (R40 a visit).', { timeout: 20_000 });
    await page.getByRole('button', { name: 'Check and confirm' }).click();
    const step = page.locator('[data-plan-confirm]');
    await expect(step.locator('[data-plan-travel-back]')).toContainText('A lesson you cancel on the day keeps both.');
    await expect(step).toContainText('R160');
    await expect(step).toContainText('Lessons and travel');
    await expect(page.locator('[data-plan-where-fixed]')).toContainText('Travel agreed by Tessa: R160 (R40 a visit).');
    await page.getByRole('radio', { name: /only through the parent or guardian/ }).check();
    await page.getByLabel('I accept the monthly plan agreement').check();
    await page.getByRole('button', { name: 'Confirm 4 lessons' }).click();
    await expect(page.locator('[data-plan-booked]')).toContainText('Of that, travel');
    expect(w.confirms[0].p_choices).toEqual({ mode: 'in_person', place: '12 Test Road, Kempton Park', distance_km: '14', contact: 'parent' });
    expect(w.confirms[0].p_request).toBe('req-2');
    expect(problems.pageErrors).toEqual([]);
  });

  test('in person within the free distance: no travel, booked in one step with the distance', async ({ page }) => {
    const w = await family(page, { visit: true, travel: TRAVEL });
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await page.getByRole('radio', { name: 'In person' }).check();
    await page.getByLabel('Where will the lessons be?').fill('Test Library');
    await page.getByLabel('Distance each way by road, in km').fill('8,5');
    await expect(page.locator('[data-plan-km-answer]')).toHaveText('No travel to pay at this distance.');
    await page.getByRole('button', { name: 'Continue' }).click();
    await expect(page.locator('[data-plan-where-fixed]')).toContainText('No travel to pay at this distance.');
    await page.getByRole('radio', { name: /only through the parent or guardian/ }).check();
    await page.getByLabel('I accept the monthly plan agreement').check();
    await page.getByRole('button', { name: 'Confirm 4 lessons' }).click();
    await expect(page.locator('[data-plan-booked]')).toBeVisible();
    expect(w.confirms[0].p_choices).toEqual({ mode: 'in_person', place: 'Test Library', distance_km: '8.5', contact: 'parent' });
  });

  test('a custom package with an approved tutor asks where before it is sent', async ({ page }) => {
    const w = await family(page, { visit: true });
    await openPlan(page);
    await pack(page, 'custom').click();
    await slot(page, 1, A, '16:00');
    const ask = page.getByRole('button', { name: 'Ask Tessa' });
    await expect(ask).toBeDisabled();
    await page.getByRole('radio', { name: 'In person' }).check();
    await page.getByLabel('Where will the lessons be?').fill('Test Library');
    await ask.click();
    await expect(page.locator('[data-plan-asked]')).toBeVisible();
    expect(w.asks[0].p_mode).toBe('in_person');
    expect(w.asks[0].p_place).toBe('Test Library');
  });

  test('the parent changes the contact choice of a running plan', async ({ page }) => {
    const w = await family(page, { visit: true, mine: [{ id: 'plan-7', learner: 'Sipho', subject: 'Geography', upcoming: 3, next_start: at(saDate(3), '16:00'), mode: 'online', place: null, contact: 'parent', contact_detail: null }] });
    await page.goto('/t/TESSA/book');
    const mine = page.locator('[data-my-plan]');
    await expect(mine.locator('[data-my-contact]')).toHaveText('Contact only through the parent or guardian.', { timeout: 20_000 });
    await mine.getByRole('button', { name: 'Change contact choice' }).click();
    await expect(mine.getByRole('button', { name: 'Save choice' })).toBeDisabled();
    await mine.getByRole('radio', { name: /may contact the learner directly/ }).check();
    await mine.getByLabel('Number or app the tutor may use').fill('WhatsApp 083 111 1111');
    await mine.getByRole('button', { name: 'Save choice' }).click();
    await expect(mine.locator('[data-my-contact]')).toHaveText('Direct contact allowed, using WhatsApp 083 111 1111.');
    expect(w.calls).toEqual([{ fn: 'set_plan_contact', body: { p_plan: 'plan-7', p_contact: 'direct', p_detail: 'WhatsApp 083 111 1111' } }]);
  });

  test('an adult learner with an approved tutor chooses where and has no contact choice', async ({ page }) => {
    const w = await family(page, { role: 'student', code: false, visit: true });
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await page.getByRole('button', { name: 'Continue' }).click();
    const agreement = page.locator('[data-plan-agreement]');
    await expect(agreement).toContainText('You are booking for yourself, so "the parent" below means you.');
    await expect(agreement).toContainText('This choice is made by a parent or guardian, so there is none for you to make.');
    await expect(agreement.locator('input[type="radio"]')).toHaveCount(2);
    await agreement.getByRole('radio', { name: 'Online' }).check();
    await page.getByLabel('I accept the monthly plan agreement').check();
    await page.getByRole('button', { name: 'Confirm 4 lessons' }).click();
    await expect(page.locator('[data-plan-booked]')).toBeVisible();
    expect(w.confirms[0].p_choices).toEqual({ mode: 'online' });
    expect(w.confirms[0].p_student).toBe(ME);
  });

  test('on small phones nothing scrolls sideways', async ({ page }) => {
    await page.setViewportSize({ width: 360, height: 640 });
    await family(page, { visit: true });
    await openPlan(page);
    await chooseTen(page);
    await noSideScroll(page);
    await page.getByRole('button', { name: 'Continue' }).click();
    await page.getByRole('radio', { name: 'In person' }).check();
    await page.getByRole('radio', { name: /may contact the learner directly/ }).check();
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
    // one 390 x 844 screen with the named part at its top
    const screen = async (name: string, part: string) => {
      await page.locator(part).first().evaluate((el) => el.scrollIntoView({ block: 'start' }));
      await shot(name, false);
    };
    await page.goto('/t/TESSA');
    await expect(page.locator('[data-plans-offered]')).toBeVisible({ timeout: 20_000 });
    await shot('01-public-page', false);
    await openPlan(page);
    await expect(page.locator('[data-plan-packages]')).toBeVisible();
    await screen('02-sizes-limited-to-room-3-3-2-2', '[data-plan-fields]');
    await chooseTen(page);
    await shot('03-ten-lessons-weeks-3-3-2-2');
    await page.getByRole('button', { name: 'Continue' }).click();
    await page.getByLabel('I accept the monthly plan agreement').check();
    await shot('04-agreement-tutor-not-approved');
    await page.getByRole('button', { name: 'Confirm 10 lessons' }).click();
    await expect(page.locator('[data-plan-booked]')).toBeVisible();
    await shot('05-booked');

    w.confirms = [];
    await openPlan(page);
    await pack(page, 'custom').click();
    await page.getByLabel('Number of lessons').selectOption('6');
    await slot(page, 1, A, '16:00');
    await slot(page, 2, B, '09:00');
    await shot('06-custom-package-request');
    await page.getByRole('button', { name: 'Ask Tessa' }).click();
    await expect(page.locator('[data-plan-asked]')).toBeVisible();
    await shot('07-custom-package-sent', false);
    await page.getByRole('button', { name: "Back to Tessa's page" }).click();
    await expect(page.locator('[data-my-request="asked"]')).toBeVisible();
    await screen('08-custom-package-waiting', '[data-my-plans]');
    w.requests = w.requests.map((r) => ({ ...r, status: 'accepted' }));
    await page.reload();
    await expect(page.locator('[data-my-request="accepted"]')).toBeVisible({ timeout: 20_000 });
    await screen('11-custom-package-accepted-family', '[data-my-plans]');
    await page.getByRole('button', { name: 'Check and confirm' }).click();
    await expect(page.locator('[data-plan-agreement]')).toBeVisible();
    await shot('12-custom-package-confirm');

    w.visit = true;
    w.requests = [];
    w.confirms = [];
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await page.getByRole('button', { name: 'Continue' }).click();
    await expect(page.locator('[data-plan-where]')).toBeVisible();
    await shot('13-approved-tutor-agreement-nothing-ticked');
    await page.getByRole('radio', { name: 'In person' }).check();
    await page.getByLabel('Where will the lessons be?').fill('12 Test Road, Kempton Park');
    await page.getByRole('radio', { name: /may contact the learner directly/ }).check();
    await page.getByLabel('Number or app the tutor may use').fill('WhatsApp 082 000 0000');
    await page.getByLabel('I accept the monthly plan agreement').check();
    await shot('14-approved-tutor-choices-made');
    await screen('15-online-or-in-person', '[data-plan-agreement]');
    await screen('16-contact-choice', '[data-plan-points] > li:nth-child(7)');
    w.mine = [{ id: 'plan-7', learner: 'Sipho', subject: 'Geography', upcoming: 3, next_start: at(saDate(3), '16:00'), mode: 'in_person', place: '12 Test Road, Kempton Park', contact: 'direct', contact_detail: 'WhatsApp 082 000 0000' }];
    await page.goto('/t/TESSA/book');
    await expect(page.locator('[data-my-plan]')).toBeVisible({ timeout: 20_000 });
    await screen('17-parent-changes-contact-later', '[data-my-plans]');
    w.credit = 300;
    w.visit = false;
    w.mine = [];
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await expect(page.locator('[data-wallet-pay]')).toContainText('Add R694 or more.');
    await screen('18-not-enough-credit', '[data-plan-pay]');
  });
});

// ---- the tutor ---------------------------------------------------------------------------------------------------------------------------------
interface TutorWorld { agreed?: string; sessions?: Record<string, unknown>[]; inPerson?: { session_id: string; place: string }[]; travel?: Record<string, unknown>; onConfirm: boolean; on: boolean; limits: number[]; approved: boolean; requests: Record<string, unknown>[]; plans: Record<string, unknown>[]; calls: { fn: string; body: Record<string, unknown> }[]; missing?: boolean; refuse?: string }

async function teach(page: Page, opts: Partial<TutorWorld> = {}): Promise<TutorWorld> {
  const w: TutorWorld = { onConfirm: true, on: false, limits: [3, 3, 3, 3], approved: false, requests: [], plans: [], calls: [], ...opts };
  const mine = () => {
    const capacity = w.limits.reduce((a, b) => a + b, 0);
    return { is_tutor: true, page_on: true, books_on_confirm: w.onConfirm, on: w.on, week_limits: w.limits, weeks: weeksOf(w.limits).map((x) => ({ ...x, booked: 0, limit: x.capacity, open_days: 7 })), capacity, sizes: sizesOf(capacity), contact_allowed: w.approved, requests: w.requests, plans: w.plans, travel: w.travel ?? null, price_rand: 280, agreement_version: w.approved ? '2026-11-28b' : '2026-11-28-online', agreed_version: w.agreed ?? (w.on ? (w.approved ? '2026-11-28b' : '2026-11-28-online') : null) };
  };
  await signInFake(page);
  await page.route(/\.(supabase\.co|workers\.dev)\//, async (route) => {
    const request = route.request();
    const url = request.url();
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'my_plan_settings') return w.missing ? route.fulfill(json({ code: 'PGRST202', message: 'Could not find the function' }, 404)) : route.fulfill(json(mine()));
    if (rpc === 'my_in_person_lessons') return route.fulfill(json(w.inPerson ?? []));
    if (/\/rest\/v1\/sessions\?/.test(url)) return route.fulfill(json(w.sessions ?? []));
    if (rpc === 'set_my_travel_limit') {
      const body = request.postDataJSON() as { p_km: number };
      w.calls.push({ fn: rpc, body });
      w.travel = { ...w.travel, tutor_max_km: body.p_km, limit_km: body.p_km };
      return route.fulfill(json(mine()));
    }
    if (rpc === 'set_my_plan_settings' || rpc === 'answer_plan_request') {
      const body = request.postDataJSON() as Record<string, unknown>;
      w.calls.push({ fn: rpc, body });
      if (w.refuse) return route.fulfill(json({ code: 'P0001', message: w.refuse }, 400));
      if (rpc === 'set_my_plan_settings') { w.on = body.p_on as boolean; w.limits = body.p_week_limits as number[]; if (w.on) w.agreed = w.approved ? '2026-11-28b' : '2026-11-28-online'; }
      else w.requests = body.p_accept ? w.requests.map((r) => (r.id === body.p_request ? { ...r, status: 'accepted' } : r)) : w.requests.filter((r) => r.id !== body.p_request);
      return route.fulfill(json(mine()));
    }
    if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: 'TESSA', can_be_public: true, is_public: true }));
    if (rpc === 'my_page_books_on_confirm') return route.fulfill(json(w.onConfirm));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1985-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Tessa Madeup', role: 'tutor', avatar_url: null }]));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) return route.fulfill(json({ id: ME, headline: null, hourly_rate: 280, currency_code: 'ZAR', is_verified: true, onboarding_status: 'approved', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: null, repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Tessa Madeup', avatar_url: null }, tutor_subject_competencies: [], tier_definitions: null, schools_institutions: null }));
    if (/\/rest\/v1\/(policy_acceptances|parent_student_links)/.test(url)) return route.fulfill(json([]));
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
    return route.fulfill(json(rpc ? null : []));
  });
  // A tutor opens on Teach, where package requests are answered; the public page and the plan switch are on the Teaching page.
  if (w.requests.length) {
    await page.goto('/');
    await expect(page.locator('[data-tutor-requests]')).toBeVisible({ timeout: 20_000 });
  } else {
    await gotoTeaching(page, { tab: 'profile-verification' });
    await expect(page.getByTestId('public-page-card')).toBeVisible({ timeout: 20_000 });
  }
  return w;
}

const REQUEST = () => ({ id: 'req-1', status: 'asked', learner: 'Sipho', subject: 'Geography', grade: 'Grade 10', starts: [3, 5, 10, 12, 17, 24].map((n) => at(saDate(n), '16:00')), price_rand: 1554, mode: 'in_person', place: '12 Test Road, Kempton Park', expires_at: at(saDate(2), '12:00') });

test.describe('monthly plans: the tutor', () => {
  test('travel: the tutor reads what accepting agrees and sets how far they teach in person', async ({ page, problems }) => {
    const w = await teach(page, { on: true, approved: true, travel: TRAVEL, requests: [{ ...REQUEST(), distance_km: 14, travel_per_visit: 40, travel_rand: 240 }] });
    await expect(page.locator('[data-request-travel]')).toHaveText('14 km each way. Travel: R240 (R40 a visit), added to your earnings in full, visit by visit. Accepting agrees it.');
    await gotoTeaching(page, { tab: 'profile-verification' });
    const limit = page.locator('[data-travel-limit]');
    await expect(limit.getByRole('spinbutton')).toHaveValue('25');
    await expect(limit.getByRole('button', { name: 'Save distance' })).toBeDisabled();
    await limit.getByRole('spinbutton').fill('15');
    await limit.getByRole('button', { name: 'Save distance' }).click();
    await expect(limit.getByRole('spinbutton')).toHaveValue('15');
    expect(w.calls.at(-1)).toEqual({ fn: 'set_my_travel_limit', body: { p_km: 15 } });
    await noViolations(page, '[data-testid="monthly-plan-switch"]');
    await noSideScroll(page);
    expect(problems.pageErrors).toEqual([]);
  });

  test('off by default; the tutor switches plans on, sets each week, sees what families can book, switches off', async ({ page, problems }) => {
    const w = await teach(page);
    const card = page.getByTestId('monthly-plan-switch');
    await expect(card.locator('[data-plans-state="off"]')).toBeVisible();
    await expect(card.getByRole('combobox')).toHaveCount(4);
    for (const box of await card.getByRole('combobox').all()) await expect(box).toHaveValue('3');
    await card.getByRole('button', { name: 'Switch on monthly plans' }).click();
    await expect(card.locator('[data-plans-state="on"]')).toBeVisible();
    await expect(card.locator('[data-plans-offers]')).toHaveText('Families can book 4, 8 or 12 lessons, or ask for a custom package.');
    await expect(card.getByRole('button', { name: 'Save weekly maximums' })).toBeDisabled();
    await card.getByRole('combobox').nth(2).selectOption('2');
    await card.getByRole('combobox').nth(3).selectOption('2');
    await card.getByRole('button', { name: 'Save weekly maximums' }).click();
    await expect(card.locator('[data-plans-offers]')).toHaveText('Families can book 4, 8 or 10 lessons, or ask for a custom package.');
    // the four week boxes clear of the sticky header: a control half under it is reported as too small a target
    await card.getByRole('combobox').first().evaluate((el) => el.closest('fieldset')!.scrollIntoView({ block: 'center' }));
    await noViolations(page, '[data-testid="monthly-plan-switch"]');
    await card.getByRole('button', { name: 'Switch off monthly plans' }).click();
    await expect(card.locator('[data-plans-state="off"]')).toBeVisible();
    expect(w.calls.map((c) => c.body)).toEqual([{ p_on: true, p_week_limits: [3, 3, 3, 3] }, { p_on: true, p_week_limits: [3, 3, 2, 2] }, { p_on: false, p_week_limits: [3, 3, 2, 2] }]);
    await noForbiddenWords(page);
    expect(problems.pageErrors).toEqual([]);
  });

  test('a custom package: the tutor reads dates and place, and says yes', async ({ page }) => {
    const w = await teach(page, { on: true, approved: true, requests: [REQUEST()] });
    const card = page.locator('[data-tutor-request="asked"]');
    await expect(card).toContainText('Sipho: Geography, Grade 10');
    await expect(card).toContainText("6 lessons, R1554 from the family's lesson credit");
    await expect(card).toContainText('In person: 12 Test Road, Kempton Park');
    await expect(card).toContainText('Up to 10 km each way by road you pay your own travel. To refuse a place, decline.');
    await noViolations(page, '[data-tutor-requests]');
    await card.getByRole('button', { name: 'Accept' }).click();
    await expect(page.locator('[data-tutor-request="accepted"]')).toContainText('You accepted. Waiting for the family to confirm: nothing is booked yet.');
    expect(w.calls).toEqual([{ fn: 'answer_plan_request', body: { p_request: 'req-1', p_accept: true } }]);
  });

  test('or says no; a refusal from the database is shown in its words', async ({ page }) => {
    const w = await teach(page, { on: true, requests: [REQUEST()], refuse: 'You cannot accept: Tue 1 Dec 16:00 is no longer open. Decline, so the family can choose again.' });
    await page.getByRole('button', { name: 'Accept' }).click();
    await expect(page.locator('[data-tutor-request] [data-request-problem]')).toContainText('is no longer open. Decline'); // beside the buttons that were pressed
    w.refuse = undefined;
    await page.getByRole('button', { name: 'Decline' }).click();
    await expect(page.locator('[data-tutor-requests]')).toHaveCount(0);
    expect(w.calls[1].body).toEqual({ p_request: 'req-1', p_accept: false });
  });

  test('each running plan shows where and how contact is allowed', async ({ page }) => {
    await teach(page, { on: true, approved: true, plans: [
      { id: 'p1', learner: 'Sipho', subject: 'Geography', upcoming: 4, next_start: at(saDate(3), '16:00'), mode: 'in_person', place: '12 Test Road', contact: 'direct', contact_detail: 'WhatsApp 082 000 0000' },
      { id: 'p2', learner: 'Lebo', subject: 'English Home Language', upcoming: 2, next_start: at(saDate(4), '09:00'), mode: 'online', place: null, contact: 'parent', contact_detail: null },
    ] });
    const plans = page.locator('[data-tutor-plan]');
    await expect(plans).toHaveCount(2);
    await expect(plans.first()).toContainText('In person: 12 Test Road');
    await expect(plans.first()).toContainText('Direct contact allowed, using WhatsApp 082 000 0000.');
    await expect(plans.nth(1)).toContainText('Contact only through the parent or guardian.');
    await expect(page.locator('[data-plans-approved]')).toBeVisible();
  });

  test('a tutor whose page does not book on confirm is told why, with no switch', async ({ page }) => {
    await teach(page, { onConfirm: false });
    const card = page.getByTestId('monthly-plan-switch');
    await expect(card).toContainText('Monthly plans need a page where families book without asking you first');
    await expect(card.getByRole('combobox')).toHaveCount(0);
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
    const w = await teach(page, { approved: false });
    // one 390 x 844 screen with the named part in view
    const shot = async (name: string, part: string) => {
      await page.locator(part).first().evaluate((el) => el.scrollIntoView({ block: 'center' }));
      await page.screenshot({ path: `${dir}/${name}.png`, animations: 'disabled' });
    };
    const again = async () => {
      await gotoTeaching(page, { tab: 'profile-verification' });
      await expect(page.getByTestId('monthly-plan-switch')).toBeVisible({ timeout: 20_000 });
    };
    await shot('19-tutor-switch-off', '[data-plans-state]');
    w.on = true;
    w.limits = [3, 3, 2, 2];
    await again();
    await shot('20-tutor-weekly-maximums', '[data-plans-offers]');
    w.approved = true;
    w.requests = [REQUEST()];
    await page.goto('/');
    await expect(page.locator('[data-tutor-requests]')).toBeVisible({ timeout: 20_000 });
    await shot('09-tutor-sees-custom-request', '[data-tutor-requests]');
    await page.getByRole('button', { name: 'Accept' }).click();
    await expect(page.locator('[data-tutor-request="accepted"]')).toBeVisible();
    await shot('10-tutor-accepted', '[data-tutor-requests]');
    w.requests = [];
    w.plans = [{ id: 'p1', learner: 'Sipho', subject: 'Geography', upcoming: 4, next_start: at(saDate(3), '16:00'), mode: 'in_person', place: '12 Test Road, Kempton Park', contact: 'direct', contact_detail: 'WhatsApp 082 000 0000' }];
    await again();
    await shot('21-tutor-running-plan', '[data-tutor-plans]');
    await noSideScroll(page);
  });
});

// ---- the lesson lists and the tutor's agreement (publish preparation, 29 Nov 2026) ----------------------------------------------------------------
const hoursAhead = (n: number) => new Date(Date.now() + n * 3_600_000).toISOString();
const familyLesson = (id: string, tutor: string, start: string) => ({ id, student_id: CHILD, tutor_id: TUTOR, scheduled_start: start, duration_hours: 1, status: 'scheduled', meeting_url: null, ended_early_at: null, early_end_ack_at: null, tutor_profiles: { profiles: { full_name: `${tutor} Madeup` } }, student_subject_enrollments: { subject_name: 'Geography' } });
const tutorLesson = (id: string, learner: string, start: string) => ({ id, student_id: CHILD, scheduled_start: start, duration_hours: 1, status: 'scheduled', meeting_url: null, ended_early_at: null, profiles: { full_name: `${learner} Madeup` }, student_subject_enrollments: { subject_name: 'Geography' } });
const LONG_TUTOR = 'Nkosazana-Thandolwethu';
const LONG_LEARNER = 'Siphosethu-Bonginkosikazi';
const LONG_PLACE = 'Unit 1402, Block C, Heritage Gardens Retirement and Family Estate, 1187 Corner of Aventino Lane and Great North Road Extension, Glen Erasmia, Kempton Park';

test.describe('monthly plans: booked lessons and the agreement', () => {
  test('the family: an in-person lesson says where and offers no video call; an online one is as before', async ({ page, problems }) => {
    await family(page, { sessions: [familyLesson('s-there', 'Tessa', hoursAhead(0.1)), familyLesson('s-online', 'Tessa', hoursAhead(0.15))], inPerson: [{ session_id: 's-there', place: '12 Test Road, Kempton Park' }] });
    await page.goto('/?view=sessions');
    await expect(page.locator('[data-in-person]')).toHaveCount(1, { timeout: 20_000 });
    await expect(page.locator('[data-in-person]')).toContainText('In person: 12 Test Road, Kempton Park');
    await expect(page.locator('[data-in-person]')).toContainText('There is no video call for this lesson.');
    await expect(page.getByRole('button', { name: 'Join video call' })).toHaveCount(1);
    await expect(page.locator('[data-in-person]').locator('xpath=..')).not.toContainText('link to join');
    await noViolations(page, 'main');
    await noSideScroll(page);
    expect(problems.pageErrors).toEqual([]);
  });

  test('the tutor: the agreement can be read, saving accepts it, a changed one is asked again', async ({ page, problems }) => {
    const w = await teach(page, { on: true, approved: true, agreed: '2026-11-28-online', travel: TRAVEL });
    const box = page.locator('[data-tutor-agreement]');
    await box.getByText('Read the monthly plan agreement').click();
    await expect(box.locator('ol > li')).toHaveCount(9);
    await expect(box).toContainText('The parent or guardian ticks one for each plan');
    await expect(box.locator('[data-agreement-changed]')).toBeVisible();
    await noViolations(page, '[data-testid="monthly-plan-switch"]');
    await noSideScroll(page);
    await box.getByRole('button', { name: 'Accept the new agreement' }).click();
    await expect(box.locator('[data-agreement-accept]')).toContainText('accepts this agreement for every plan');
    expect(w.calls.at(-1)?.fn).toBe('set_my_plan_settings');
    expect(problems.pageErrors).toEqual([]);
  });

  // The phone pictures of every new screen (PLAN_SCREENS=<folder>, chromium): read them by eye before publishing.
  test('publish pictures: the family', async ({ page }) => {
    const dir = process.env.PLAN_SCREENS;
    test.skip(!dir, 'set PLAN_SCREENS to save them');
    test.setTimeout(180_000);
    await page.setViewportSize({ width: 390, height: 844 });
    const shot = async (name: string, part?: string) => {
      await page.evaluate(() => document.fonts.ready);
      if (part) await page.locator(part).first().evaluate((el) => el.scrollIntoView({ block: 'start' }));
      await page.screenshot({ path: `${dir}/${name}.png`, fullPage: !part, animations: 'disabled' });
    };
    for (const long of [false, true]) {
      const p = long ? 'L' : 'F';
      const name = long ? LONG_TUTOR : 'Tessa';
      const place = long ? LONG_PLACE : '12 Test Road, Kempton Park';
      const w = await family(page, { visit: true, travel: TRAVEL, name, learner: long ? LONG_LEARNER : 'Sipho' });
      await openPlan(page);
      await pack(page, 8).click();
      await slot(page, 1, A, '16:00');
      await slot(page, 2, B, '09:00');
      await shot(`${p}01-packages-and-dates`);
      await page.getByRole('radio', { name: 'In person' }).check();
      await page.getByLabel('Where will the lessons be?').fill(place);
      await page.getByLabel('Distance each way by road, in km').fill('about 14');
      await shot(`${p}02-distance-not-a-number`, '[data-plan-where]');
      await page.getByLabel('Distance each way by road, in km').fill('31');
      await shot(`${p}03-distance-too-far`, '[data-plan-where]');
      await page.getByLabel('Distance each way by road, in km').fill('14');
      await shot(`${p}04-travel-per-visit`, '[data-plan-where]');
      await shot(`${p}05-travel-total-and-ask`, '[data-plan-pay]');
      await page.getByRole('button', { name: `Ask ${name}` }).click();
      await expect(page.locator('[data-plan-asked]')).toBeVisible();
      await shot(`${p}06-request-sent`);
      await page.getByRole('button', { name: `Back to ${name}'s page` }).click();
      await expect(page.locator('[data-my-travel]')).toBeVisible();
      await shot(`${p}07-request-waiting`, '[data-my-plans]');
      await page.waitForTimeout(800);
      w.requests = w.requests.map((r) => ({ ...r, status: 'accepted' }));
      await page.reload();
      await expect(page.locator('[data-my-request="accepted"]')).toBeVisible({ timeout: 20_000 });
      await shot(`${p}08-request-accepted`, '[data-my-plans]');
      await page.getByRole('button', { name: 'Check and confirm' }).click();
      await expect(page.locator('[data-plan-agreement]')).toBeVisible();
      await shot(`${p}09-confirm-with-travel`);
      await page.getByRole('radio', { name: /may contact the learner directly/ }).check();
      await page.getByLabel('Number or app the tutor may use').fill(long ? 'WhatsApp or Signal, number 082 000 0000 (after 4 pm only please)' : 'WhatsApp 082 000 0000');
      await page.getByLabel('I accept the monthly plan agreement').check();
      await shot(`${p}10-choices-made`, '[data-plan-contact]');
      await page.getByRole('button', { name: 'Confirm 8 lessons' }).click();
      await expect(page.locator('[data-plan-booked]')).toBeVisible();
      await shot(`${p}11-booked-with-travel`);
      w.mine = [{ id: 'plan-7', learner: long ? LONG_LEARNER : 'Sipho', subject: 'Geography', upcoming: 8, next_start: at(saDate(3), '16:00'), mode: 'in_person', place, contact: 'direct', contact_detail: 'WhatsApp 082 000 0000' }];
      await page.goto('/t/TESSA/book');
      await expect(page.locator('[data-my-plan]')).toBeVisible({ timeout: 20_000 });
      await shot(`${p}12-running-plan`, '[data-my-plans]');
      await page.getByRole('button', { name: 'Change contact choice' }).click();
      await shot(`${p}13-change-contact`, '[data-my-plans]');
      w.sessions = [familyLesson('s-there', name, hoursAhead(0.1)), familyLesson('s-online', name, hoursAhead(30))];
      w.inPerson = [{ session_id: 's-there', place }];
      await page.goto('/?view=sessions');
      await expect(page.locator('[data-in-person]')).toBeVisible({ timeout: 20_000 });
      await shot(`${p}14-lessons-in-person-and-online`);
      await page.unrouteAll({ behavior: 'ignoreErrors' });
    }
    // refusals and empty states
    let w = await family(page, { visit: true, travel: TRAVEL });
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await page.getByRole('radio', { name: 'In person' }).check();
    await page.getByLabel('Where will the lessons be?').fill('Test Library');
    await page.getByLabel('Distance each way by road, in km').fill('8');
    await shot('F15-no-travel-at-this-distance', '[data-plan-where]');
    await page.getByRole('button', { name: 'Continue' }).click();
    await page.getByRole('radio', { name: /only through the parent or guardian/ }).check();
    await page.getByLabel('I accept the monthly plan agreement').check();
    w.fails = 'refused';
    await page.getByRole('button', { name: 'Confirm 4 lessons' }).click();
    await expect(page.locator('[data-booking-refusal]')).toBeVisible();
    await shot('F16-a-date-refused', '[data-plan-agreement]');
    await shot('F16b-a-date-refused-full');
    await page.unrouteAll({ behavior: 'ignoreErrors' });
    w = await family(page, { fails: 'lost' });
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await page.getByRole('button', { name: 'Continue' }).click();
    await page.getByLabel('I accept the monthly plan agreement').check();
    await page.getByRole('button', { name: 'Confirm 4 lessons' }).click();
    await expect(page.locator('[data-booking-refusal]')).toBeVisible({ timeout: 20_000 });
    await shot('F17-no-answer', '[data-plan-agreement]');
    await shot('F17b-no-answer-full');
    await page.unrouteAll({ behavior: 'ignoreErrors' });
    await family(page, { credit: 1150, visit: true, travel: TRAVEL });
    await openPlan(page);
    await slot(page, 1, A, '16:00');
    await page.getByRole('radio', { name: 'In person' }).check();
    await page.getByLabel('Where will the lessons be?').fill('Test Library');
    await page.getByLabel('Distance each way by road, in km').fill('20');
    await shot('F18-credit-covers-lessons-not-travel', '[data-plan-pay]');
    await page.unrouteAll({ behavior: 'ignoreErrors' });
    await family(page, { caps: [0, 0, 0, 0] });
    await openPlan(page);
    await shot('F19-no-room', '[data-plan-fields]');
    await page.unrouteAll({ behavior: 'ignoreErrors' });
  });

  test('publish pictures: the tutor', async ({ page }) => {
    const dir = process.env.PLAN_SCREENS;
    test.skip(!dir, 'set PLAN_SCREENS to save them');
    test.setTimeout(180_000);
    await page.setViewportSize({ width: 390, height: 844 });
    const shot = async (name: string, part?: string) => {
      await page.evaluate(() => document.fonts.ready);
      if (part) await page.locator(part).first().evaluate((el) => el.scrollIntoView({ block: 'start' }));
      await page.screenshot({ path: `${dir}/${name}.png`, fullPage: !part, animations: 'disabled' });
    };
    const request = { ...REQUEST(), learner: LONG_LEARNER, place: LONG_PLACE, distance_km: 14, travel_per_visit: 40, travel_rand: 240 };
    const w = await teach(page, { approved: true, travel: TRAVEL });
    await shot('T01-switch-off', '[data-testid="monthly-plan-switch"]');
    await page.getByText('Read the monthly plan agreement').click();
    await shot('T02-agreement-open', '[data-tutor-agreement]');
    await shot('T02b-agreement-open-full');
    w.on = true;
    w.agreed = '2026-11-28-online';
    w.requests = [request];
    w.plans = [{ id: 'p1', learner: LONG_LEARNER, subject: 'Geography', upcoming: 4, next_start: at(saDate(3), '16:00'), mode: 'in_person', place: LONG_PLACE, contact: 'direct', contact_detail: 'WhatsApp 082 000 0000' }];
    w.sessions = [tutorLesson('s-there', LONG_LEARNER, hoursAhead(0.1)), tutorLesson('s-online', 'Sipho', hoursAhead(30))];
    w.inPerson = [{ session_id: 's-there', place: LONG_PLACE }];
    await gotoTeaching(page, { tab: 'profile-verification' });
    await expect(page.getByTestId('monthly-plan-switch')).toBeVisible({ timeout: 20_000 });
    await shot('T03-agreement-changed', '[data-tutor-agreement]');
    await shot('T04-travel-limit', '[data-travel-limit]');
    await shot('T06-running-plan', '[data-tutor-plans]');
    await page.goto('/');
    await expect(page.locator('[data-tutor-requests]')).toBeVisible({ timeout: 20_000 });
    await shot('T05-request-with-travel', '[data-tutor-requests]');
    await expect(page.locator('[data-section="tutor-next-sessions"] [data-in-person]')).toBeVisible();
    await shot('T07-next-lessons', '[data-section="tutor-next-sessions"]');
    w.refuse = 'You cannot accept: Tue 1 Dec 16:00 is no longer open. Decline, so the family can choose again.';
    await page.locator('[data-tutor-request="asked"]').getByRole('button', { name: 'Accept' }).click();
    await expect(page.getByRole('alert').filter({ hasText: 'You cannot accept' })).toBeVisible();
    await shot('T08-cannot-accept', '[data-tutor-requests]');
    await shot('T08b-cannot-accept-full');
    w.refuse = undefined;
    await page.locator('[data-tutor-request="asked"]').getByRole('button', { name: 'Accept' }).click();
    await expect(page.locator('[data-tutor-request="accepted"]')).toBeVisible();
    await shot('T09-accepted', '[data-tutor-requests]');
    await page.getByRole('button', { name: /More about my sessions|See all/ }).click();
    await expect(page.locator('[data-session="s-there"] [data-in-person]')).toBeVisible({ timeout: 20_000 });
    await shot('T10-my-sessions');
    await shot('T10b-my-sessions-in-person', '[data-session="s-there"]');
  });
});
