import type { Page, Route } from '@playwright/test';
import { mkdirSync } from 'node:fs';
import { test, expect, signInFake } from './fixtures';

// THE PRICES IN FOUR GROUPS (PM line 160, 9 Dec 2026), on a finished build with a database answered here (made-up people): the first screen is one card a tier
// with its price range, a card opens that tier's own levels with how a tutor gets to each, Back returns to the cards with the search kept, and Advanced and Expert
// show only when a real tutor is in them. With PRICE_SHOTS=<folder> it also saves a picture of each screen at the CEO's window and a big screen and a phone.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const TIERS = [
  { id: 1, name: 'Associate', quote: 'Tutors new to Tutorlage, building their record.' },
  { id: 2, name: 'Established', quote: 'Tutors with a strong record on Tutorlage — high ratings and students who keep coming back — or a teaching qualification.' },
  { id: 3, name: 'Advanced', quote: 'Experienced tutors, including qualified teachers who teach this subject to matric classes or lead it at their school.' },
  { id: 4, name: 'Expert', quote: 'Tutors who mark or moderate NSC, IEB or Cambridge exam papers, and our most established tutors.' },
];
const LEVELS: [string, number, number, number, number, number, number][] = [
  ['1A', 1, 50, 0, 0, 0, 0], ['1B', 1, 80, 10, 4.8, 0, 0], ['1C', 1, 110, 25, 4.85, 60, 0], ['1D', 1, 150, 45, 4.9, 60, 3],
  ['2A', 2, 180, 50, 4.85, 65, 5], ['2B', 2, 230, 75, 4.88, 68, 7], ['2C', 2, 280, 110, 4.9, 72, 10], ['2D', 2, 350, 150, 4.9, 75, 12],
  ['3A', 3, 400, 160, 4.9, 75, 12], ['3B', 3, 460, 210, 4.92, 78, 15], ['3C', 3, 530, 270, 4.93, 82, 20], ['3D', 3, 600, 350, 4.95, 85, 25],
  ['4A', 4, 650, 360, 4.95, 85, 25], ['4B', 4, 720, 420, 4.96, 88, 30], ['4C', 4, 800, 500, 4.97, 90, 35], ['4D', 4, 1200, 600, 4.98, 92, 40],
];

async function world(page: Page, inTiers: { tier_id: number; tutors: number }[] | 'fails') {
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request(); const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'tutors_in_tiers') return inTiers === 'fails' ? route.fulfill(json({ message: 'no such function' }, 404)) : route.fulfill(json(inTiers));
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Browser Test', role: 'student', avatar_url: null }]));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('2000-01-01'));
    if (rpc === 'my_pending_acceptances' || /\/rest\/v1\/(policy_acceptances|parent_student_links)/.test(url)) return route.fulfill(json([]));
    if (rpc === 'wallet_open') return route.fulfill(json(true));
    if (rpc === 'card_checkout_available') return route.fulfill(json(false));
    if (rpc === 'wallet_online_available') return route.fulfill(json(false));
    if (rpc === 'available_price_levels') return route.fulfill(json(LEVELS.map(([id, t, price]) => ({ level_id: id, tier_id: t, tier_name: TIERS[t - 1].name, price, currency_code: 'ZAR', tutors: id === '1A' ? 3 : id.startsWith('2') ? 2 : 0 }))));
    if (/\/rest\/v1\/sub_tier_definitions/.test(url)) {
      return route.fulfill(json(LEVELS.map(([id, t, price, hours, rating, repeat, reviews]) => ({ id, tier_id: t, max_allowed_rate: price, min_hours: hours, min_rating: rating, min_repeat_rate_pct: repeat, min_written_reviews: reviews, min_distinct_students_uplift: 0, required_grade_uplift_pct: 0,
        tier_definitions: { public_name: TIERS[t - 1].name, positioning_quote: TIERS[t - 1].quote, currency_code: 'ZAR' } }))));
    }
    if (/\/rest\/v1\/credential_definitions/.test(url)) return route.fulfill(json([{ label: 'Qualified teacher with a teaching degree or PGCE', entry_sub_tier_id: '2C' }]));
    if (/\/rest\/v1\/wallets/.test(url)) { const row = { available_rand: 400, held_rand: 0 }; return route.fulfill(json((req.headers()['accept'] ?? '').includes('vnd.pgrst.object') ? row : [row])); }
    return route.fulfill(json(rpc ? null : []));
  });
  await page.goto('/');
  await page.getByRole('button', { name: /1-on-1 Tutoring/ }).click({ timeout: 20_000 });
  await page.getByRole('button', { name: 'Find a tutor', exact: true }).click({ timeout: 20_000 });
}

const SHOTS = process.env.PRICE_SHOTS;
const shot = async (page: Page, name: string) => { if (!SHOTS) return; mkdirSync(SHOTS, { recursive: true }); await page.waitForTimeout(400); const s = page.viewportSize()!; await page.screenshot({ path: `${SHOTS}/${name}-${s.width}x${s.height}.png` }); };

test('nobody real in Advanced or Expert: two cards with their ranges, a card opens its four levels, Back returns', async ({ page, problems }) => {
  await world(page, []);
  const cards = page.locator('[data-tier]');
  await expect(cards).toHaveCount(2, { timeout: 20_000 });
  await expect(page.locator('[data-tier="1"]')).toContainText('Associate');
  await expect(page.locator('[data-tier="1"]')).toContainText('R50 - R150 per hour');
  await expect(page.locator('[data-tier="2"]')).toContainText('Established');
  await expect(page.locator('[data-tier="2"]')).toContainText('R180 - R350 per hour');
  await expect(page.getByText('Advanced')).toHaveCount(0);
  await expect(page.getByText('Expert')).toHaveCount(0);
  await expect(page.locator('[data-level]')).toHaveCount(0);
  await shot(page, 'first-screen');

  await page.locator('[data-tier="1"]').click();
  await expect(page.locator('[data-level]')).toHaveCount(4);
  for (const id of ['1A', '1B', '1C', '1D']) await expect(page.locator(`[data-level="${id}"]`)).toBeVisible();
  await expect(page.locator('[data-level="1B"]')).toContainText('10 or more hours taught on Tutorlage');
  await expect(page.locator('[data-level="1A"]')).toContainText('3 tutors can take this');
  await shot(page, 'second-screen-associate');

  await page.getByRole('button', { name: 'Back to levels' }).click();
  await expect(page.locator('[data-tier]')).toHaveCount(2);
  await expect(page.locator('[data-level]')).toHaveCount(0);
  await page.locator('[data-tier="2"]').click();
  await expect(page.locator('[data-level]')).toHaveCount(4);
  await expect(page.locator('[data-credentials="2C"]')).toContainText('Qualified teacher with a teaching degree or PGCE');
  await shot(page, 'second-screen-established');
  expect(problems.pageErrors).toEqual([]);
});

test('choosing a level on the second screen sends the same level as before, and Change level comes back to that tier', async ({ page, problems }) => {
  await world(page, []);
  await page.locator('[data-tier="1"]').click({ timeout: 20_000 });
  await page.locator('[data-level="1A"]').click();
  await expect(page.getByRole('button', { name: /R50 from your (credit|wallet)/ })).toBeVisible({ timeout: 15_000 });
  await shot(page, 'level-chosen');
  await page.getByRole('button', { name: 'Clear price level' }).click();
  await expect(page.locator('[data-level]')).toHaveCount(4);
  await expect(page.locator('[data-level="1A"]')).toBeVisible();
  expect(problems.pageErrors).toEqual([]);
});

test('a real tutor in Advanced and one in Expert make their cards appear, each with its range', async ({ page, problems }) => {
  await world(page, [{ tier_id: 3, tutors: 1 }, { tier_id: 4, tutors: 1 }]);
  await expect(page.locator('[data-tier]')).toHaveCount(4, { timeout: 20_000 });
  await expect(page.locator('[data-tier="3"]')).toContainText('Advanced');
  await expect(page.locator('[data-tier="3"]')).toContainText('R400 - R600 per hour');
  await expect(page.locator('[data-tier="4"]')).toContainText('Expert');
  await expect(page.locator('[data-tier="4"]')).toContainText('R650 - R1200 per hour');
  await shot(page, 'first-screen-all-four');
  expect(problems.pageErrors).toEqual([]);
});

test('only a tutor in Advanced brings back Advanced alone', async ({ page }) => {
  await world(page, [{ tier_id: 3, tutors: 2 }]);
  await expect(page.locator('[data-tier]')).toHaveCount(3, { timeout: 20_000 });
  await expect(page.locator('[data-tier="3"]')).toBeVisible();
  await expect(page.locator('[data-tier="4"]')).toHaveCount(0);
});

test('a failed count (or a database without the function yet) keeps Advanced and Expert hidden', async ({ page }) => {
  await world(page, 'fails');
  await expect(page.locator('[data-tier]')).toHaveCount(2, { timeout: 20_000 });
  await expect(page.locator('[data-tier="3"]')).toHaveCount(0);
  await expect(page.locator('[data-tier="4"]')).toHaveCount(0);
});

test('pictures: first screen, second screen, a level chosen, at the CEO window, a big screen and a phone', async ({ page }) => {
  test.skip(!SHOTS, 'set PRICE_SHOTS=<folder> to take the pictures');
  for (const [w, h] of [[1280, 585], [1920, 1080], [375, 812]] as const) {
    await page.setViewportSize({ width: w, height: h });
    await world(page, []);
    await expect(page.locator('[data-tier]')).toHaveCount(2, { timeout: 20_000 });
    await shot(page, 'pic-first');
    await page.locator('[data-tier="1"]').click();
    await expect(page.locator('[data-level]')).toHaveCount(4);
    await shot(page, 'pic-second');
    await page.locator('[data-level="1A"]').click();
    await expect(page.getByRole('button', { name: /R50 from your (credit|wallet)/ })).toBeVisible({ timeout: 15_000 });
    await shot(page, 'pic-chosen');
    await page.unrouteAll({ behavior: 'ignoreErrors' });
  }
});
