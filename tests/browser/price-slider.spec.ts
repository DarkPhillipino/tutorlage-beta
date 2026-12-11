import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake } from './fixtures';
import { audit, blocking, PHONE } from './mobile';

// A TUTOR'S OWN PRICE (PM line 128 F2), on a finished build with a database answered here (made-up people; the money is proved by
// supabase/tests/tutor_price_slider.sql, rolled back): nothing while the switch is off; with it on, the hourly rate card (Subjects & pricing tab since 11 Dec 2026) shows what the
// learner pays, our commission and the tutor's share to the cent as the typed price or the slider moves, saves one price, says a refusal, and can go back to the level price.
test.use({ viewport: PHONE });

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const points = [[50, 15], [80, 22.4], [110, 28.6], [150, 36], [180, 40.5], [230, 47.725], [280, 53.2]].map(([price, rand]) => ({ price, rand }));

async function tutorWorld(page: Page, open: boolean, refuse = false, limit: { change_days?: number; change_from?: string | null } = {}, needsTerms = false) {
  // needsTerms: the database says the tutor must first accept the Terms that carry own prices (F3); accepting opens the slider
  const w: { chosen: number | null; saves: unknown[]; terms: boolean; accepts: number } = { chosen: null, saves: [], terms: needsTerms, accepts: 0 };
  const options = () => (w.terms ? { open: false, needs_terms: true } : open ? { open: true, level: '2C', min: 50, max: 280, chosen: w.chosen, points, ...limit } : { open: false });
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request(); const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'my_price_options') return route.fulfill(json(options()));
    if (rpc === 'accept_current_policies') {
      w.accepts += 1;
      w.terms = false;
      return route.fulfill(json(null));
    }
    if (rpc === 'set_my_price') {
      const body = req.postDataJSON() as { p_price: number | null };
      w.saves.push(body);
      if (refuse) return route.fulfill(json({ code: '22023', message: 'Choose a price from R50 to R280' }, 400));
      w.chosen = body.p_price;
      return route.fulfill(json(options()));
    }
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Nomsa Browser Tutor', role: 'tutor', avatar_url: null }]));
    if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1990-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (rpc === 'my_page_books_on_confirm') return route.fulfill(json(true));
    if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: 'NOMSA', can_be_public: true, is_public: true }));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) return route.fulfill(json({ id: ME, headline: 'Maths', hourly_rate: 280, currency_code: 'ZAR', is_verified: true, onboarding_status: 'verified', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: '2C', repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Nomsa Browser Tutor', avatar_url: null }, tutor_subject_competencies: [], tier_definitions: null, schools_institutions: null }));
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
    return route.fulfill(json(rpc ? null : []));
  });
  return w;
}

test('switched off: the Teaching page shows no price slider', async ({ page, problems }) => {
  await tutorWorld(page, false);
  const asked = page.waitForResponse(/rpc\/my_price_options/);
  await page.goto('/teaching?tab=subjects-pricing');
  await asked;
  await expect(page.getByRole('heading', { name: 'Teaching', exact: true })).toBeVisible({ timeout: 15_000 });
  await expect(page.locator('[data-price-slider]')).toHaveCount(0);
  expect(problems.pageErrors).toEqual([]);
});

test('switched on: the figures to the cent as the slider moves, one price saved, and back to the level price', async ({ page, problems }) => {
  const w = await tutorWorld(page, true);
  await page.goto('/teaching?tab=subjects-pricing');
  const card = page.locator('[data-price-slider]');
  const box = card.locator('[data-price-input]');
  const split = card.locator('[data-price-split]');
  await expect(box).toHaveValue('280', { timeout: 15_000 });
  await expect(split).toContainText('Learner paysR280');
  await expect(split).toContainText('Tutorlage commission (19%)R53.20');
  await expect(split).toContainText('R226.80');
  await expect(card.getByRole('button', { name: 'Save hourly rate' })).toBeDisabled();
  await card.getByRole('slider').fill('255');
  await expect(box).toHaveValue('255');
  await expect(split).toContainText('Tutorlage commission (19.79%)R50.46');
  await expect(split).toContainText('R204.54');
  await box.fill('254');
  await expect(card.getByRole('slider')).toHaveValue('254');
  await box.fill('255');
  await card.scrollIntoViewIfNeeded();
  expect(blocking(await audit(page, 'price-slider')), 'no overflow, no small target, no axe violation').toEqual([]);
  await card.screenshot({ path: 'test-results/line-128/price-slider.png' });
  await card.getByRole('button', { name: 'Save hourly rate' }).click();
  await expect(card.getByRole('status')).toHaveText('Saved.');
  await expect(card.getByRole('button', { name: 'Save hourly rate' })).toBeDisabled();
  await card.screenshot({ path: 'test-results/line-128/price-slider-saved.png' });
  await card.getByRole('button', { name: 'Use my level price' }).click();
  await expect(box).toHaveValue('280');
  await expect(card.getByRole('button', { name: 'Use my level price' })).toHaveCount(0);
  expect(w.saves).toEqual([{ p_price: 255 }, { p_price: null }]);
  expect(problems.pageErrors).toEqual([]);
});

test('a refusal is said in the database\'s words and the chosen figure stays', async ({ page }) => {
  await tutorWorld(page, true, true);
  await page.goto('/teaching?tab=subjects-pricing');
  const card = page.locator('[data-price-slider]');
  await card.getByRole('slider').fill('60', { timeout: 15_000 });
  await card.getByRole('button', { name: 'Save hourly rate' }).click();
  await expect(card.getByRole('status')).toHaveText('Choose a price from R50 to R280');
  await expect(card.locator('[data-price-input]')).toHaveValue('60');
});

test('after a change within 30 days: the date is said and nothing can be moved', async ({ page, problems }) => {
  const w = await tutorWorld(page, true, false, { change_days: 30, change_from: '2027-01-14' });
  w.chosen = 255;
  await page.goto('/teaching?tab=subjects-pricing');
  const card = page.locator('[data-price-slider]');
  await expect(card.locator('[data-price-limit]')).toHaveText('You changed your hourly rate recently. You can change it again from Thu 14 Jan 2027.', { timeout: 15_000 });
  await expect(card.getByRole('slider')).toBeDisabled();
  await expect(card.locator('[data-price-input]')).toBeDisabled();
  for (const name of ['Save hourly rate', 'Use my level price']) await expect(card.getByRole('button', { name })).toBeDisabled();
  await expect(card.locator('[data-price-split]')).toContainText('Tutorlage commission (19.79%)R50.46');
  await expect(card.locator('[data-price-split]')).toContainText('R204.54');
  expect(blocking(await audit(page, 'price-slider-held')), 'no overflow, no small target, no axe violation').toEqual([]);
  await card.screenshot({ path: 'test-results/line-128/price-slider-held.png' });
  expect(w.saves).toEqual([]);
  expect(problems.pageErrors).toEqual([]);
});

test('Terms not yet accepted: one accept line where the slider would be, then the slider (F3)', async ({ page, problems }) => {
  const w = await tutorWorld(page, true, false, {}, true);
  await page.goto('/teaching?tab=subjects-pricing');
  const line = page.locator('[data-price-terms]');
  await expect(line).toContainText('Set your own price', { timeout: 15_000 });
  await expect(line).toContainText('accept our updated Terms of Service and Privacy Policy');
  await expect(page.locator('[data-price-slider]')).toHaveCount(0);
  await expect(line.getByRole('link', { name: 'Read the Terms of Service' })).toHaveAttribute('href', /\/terms$/);
  await expect(line.getByRole('link', { name: 'Read the Privacy Policy' })).toHaveAttribute('href', /\/privacy$/);
  await line.scrollIntoViewIfNeeded();
  expect(blocking(await audit(page, 'price-terms')), 'no overflow, no small target, no axe violation').toEqual([]);
  await line.screenshot({ path: 'test-results/line-128/price-terms.png' });
  await line.getByRole('button', { name: 'I accept the new Terms and Privacy Policy' }).click();
  await expect(page.locator('[data-price-slider] [data-price-input]')).toHaveValue('280', { timeout: 15_000 });
  await expect(page.locator('[data-price-terms]')).toHaveCount(0);
  expect(w.accepts).toBe(1);
  expect(w.saves).toEqual([]);
  expect(problems.pageErrors).toEqual([]);
});

test('Terms not yet accepted and the acceptance fails: the line stays and says so', async ({ page }) => {
  await tutorWorld(page, true, false, {}, true);
  await page.route(/rpc\/accept_current_policies/, (route) => route.fulfill({ status: 500, contentType: 'application/json', headers: CORS, body: JSON.stringify({ message: 'down' }) }));
  await page.goto('/teaching?tab=subjects-pricing');
  const line = page.locator('[data-price-terms]');
  await line.getByRole('button', { name: 'I accept the new Terms and Privacy Policy' }).click({ timeout: 15_000 });
  await expect(line.getByRole('alert')).toHaveText('We could not save that. Check your connection and try again.');
  await expect(page.locator('[data-price-slider]')).toHaveCount(0);
});
