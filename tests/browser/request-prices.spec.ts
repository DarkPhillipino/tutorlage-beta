import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake } from './fixtures';
import { audit, blocking, PHONE } from './mobile';

// THE TUTOR'S PRICE ON REQUESTS AND A PRICE THE FAMILY NAMES (PM line 128 F4), on a finished build with a database answered here (made-up people; the rules
// and the money are proved by supabase/tests/request_prices.sql, rolled back): the request screen as before while switched off; with a named price open, the
// price shown, paid and sent is the named one and a wrong one is never sent as the full price; a tutor is told which requests the family priced.
test.use({ viewport: PHONE });

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const inDays = (d: number) => new Date(Date.now() + d * 86_400_000).toISOString();

async function familyWorld(page: Page, options: Record<string, unknown>) {
  const w = { inserts: [] as Record<string, unknown>[], asked: [] as unknown[] };
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request(); const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'request_price_options') { w.asked.push(req.postDataJSON()); return route.fulfill(json(options)); }
    if (/\/rest\/v1\/session_requests/.test(url) && req.method() === 'POST') {
      w.inserts.push(req.postDataJSON() as Record<string, unknown>);
      return route.fulfill(json({ code: '23514', message: 'stopped here by the check' }, 400));
    }
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Browser Test', role: 'student', avatar_url: null }]));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('2000-01-01'));
    if (rpc === 'my_pending_acceptances' || /\/rest\/v1\/(policy_acceptances|parent_student_links)/.test(url)) return route.fulfill(json([]));
    if (rpc === 'wallet_open') return route.fulfill(json(true));
    if (rpc === 'card_checkout_available') return route.fulfill(json(false));
    if (rpc === 'wallet_online_available') return route.fulfill(json(false));
    if (rpc === 'available_price_levels') return route.fulfill(json([{ level_id: '1A', tier_id: 1, tier_name: 'Foundation', price: 180, currency_code: 'ZAR', tutors: 3 }]));
    if (/\/rest\/v1\/sub_tier_definitions/.test(url)) {
      return route.fulfill(json([{ id: '1A', tier_id: 1, max_allowed_rate: 180, min_hours: 0, min_rating: 0, min_repeat_rate_pct: 0, min_written_reviews: 0, min_distinct_students_uplift: 0, required_grade_uplift_pct: 0,
        tier_definitions: { public_name: 'Foundation', positioning_quote: 'Where every tutor starts.', currency_code: 'ZAR' } }]));
    }
    if (/\/rest\/v1\/wallets/.test(url)) { const row = { available_rand: 400, held_rand: 0 }; return route.fulfill(json((req.headers()['accept'] ?? '').includes('vnd.pgrst.object') ? row : [row])); }
    return route.fulfill(json(rpc ? null : []));
  });
  await page.goto('/');
  await page.getByRole('button', { name: /1-on-1 Tutoring/ }).click({ timeout: 20_000 });
  await page.getByRole('button', { name: 'Find a tutor', exact: true }).click({ timeout: 20_000 });
  // the first price screen is one card a tier (9 Dec 2026): open the tier, then pick the level
  await page.locator('[data-tier="1"]').click({ timeout: 20_000 });
  await page.locator('[data-level="1A"]').click({ timeout: 20_000 });
  return w;
}

test('switched off: the request screen is as before, with no price box', async ({ page, problems }) => {
  const w = await familyWorld(page, { open: false });
  await expect(page.getByRole('button', { name: /R180 from your (credit|wallet)/ })).toBeVisible({ timeout: 15_000 });
  await expect.poll(() => w.asked.length).toBeGreaterThan(0);
  await expect(page.locator('[data-request-price]')).toHaveCount(0);
  expect(w.asked[0]).toEqual({ p_level: '1A', p_tutor: null });
  expect(problems.pageErrors).toEqual([]);
});

test('a named price is the price shown, paid and sent; a wrong one is said and never sent as the full price', async ({ page, problems }) => {
  const w = await familyWorld(page, { open: true, tutor_price: null, named: true, min: 50, max: 180 });
  const box = page.locator('[data-request-price]');
  await expect(box).toContainText('from R50 to R179', { timeout: 15_000 });
  await expect(page.getByRole('button', { name: /R180 from your (credit|wallet)/ })).toBeVisible({ timeout: 15_000 });
  const field = box.getByLabel('Name your own price (optional)');
  await field.fill('20');
  await expect(box).toContainText('Name a whole-rand price from R50 to R179');
  await page.getByRole('button', { name: /R180 from your (credit|wallet)/ }).click();
  await expect(page.getByRole('alert')).toContainText('Name a whole-rand price from R50 to R179');
  expect(w.inserts, 'nothing was sent').toEqual([]);
  await field.fill('120');
  await expect(box).toContainText('You are offering R120 an hour.');
  await expect(page.getByText('R120 / hr', { exact: false })).toBeVisible();
  await box.scrollIntoViewIfNeeded();
  expect(blocking(await audit(page, 'request-price')), 'no overflow, no small target, no axe violation').toEqual([]);
  await box.evaluate((el) => el.scrollIntoView({ block: 'center' }));   // clear of the bar that stays at the top
  await page.screenshot({ path: 'test-results/line-128/request-price.png' });
  await page.getByRole('button', { name: /R120 from your (credit|wallet)/ }).click();
  await expect.poll(() => w.inserts.length).toBe(1);
  expect(w.inserts[0].family_price_rand).toBe(120);
  expect(problems.pageErrors).toEqual([]);
});

test('a tutor is told which request the family priced', async ({ page }) => {
  const request = (id: string, amount: number, share: number | null) => ({ id, subject_name: 'Mathematics', grade_level: 'Grade 10', requested_start: inDays(3), duration_hours: 1, level_id: '2C', tier_name: 'Academic Mentors', currency_code: 'ZAR', charged_amount: amount, level_commission_pct: share === null ? 19 : 25.38, exact_share: share, sent_to_you: false, expires_at: null });
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request(); const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'available_requests_for_tutor') return route.fulfill(json([request('r-named', 120, 89.55), request('r-plain', 280, null)]));
    if (rpc === 'family_named_requests') return route.fulfill(json([{ id: 'r-named', price_rand: 120 }]));
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Nomsa Browser Tutor', role: 'tutor', avatar_url: null }]));
    if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1990-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) return route.fulfill(json({ id: ME, headline: 'Maths', hourly_rate: 280, currency_code: 'ZAR', is_verified: true, onboarding_status: 'verified', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: '2C', repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Nomsa Browser Tutor', avatar_url: null }, tutor_subject_competencies: [], tier_definitions: null, schools_institutions: null }));
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
    return route.fulfill(json(rpc ? null : []));
  });
  await page.goto('/');
  const mark = page.locator('[data-family-price]');
  await expect(mark).toHaveText('The family named this price: R120 an hour. Accept it or leave it.', { timeout: 15_000 });
  await expect(mark).toHaveCount(1);
  await expect(page.getByText(/You earn (R|ZAR)89\.55/)).toBeVisible();
});
