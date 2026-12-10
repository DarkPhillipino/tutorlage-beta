import type { Page } from '@playwright/test';
import { test, expect, signInFake } from './fixtures';
import { json } from './walk-world';

// THE CEO'S PUBLIC TUTOR PROFILE REDESIGN (10 Dec 2026). The database is MOCKED and the tutor is made up. What is checked: the photo banner and the navy gradient over it, the subjects as tiles with
// pictures (long names wrap, nothing scrolls sideways), the hours as one block per group of days, the price panel, the top bar's account buttons keep the visitor on THIS tutor's path, a signed-in
// visitor sees no account buttons and no app menu, the initials stand in for a missing photo, nothing purple, and on a phone a bar with the price and Book appears only after the card's own button
// has scrolled away, and goes to this tutor's booking page.
const LONG = 'Technical Mathematics and Engineering Graphics and Design for the Further Education and Training Phase';
const TUTOR = {
  code: 'NOMA', first_name: 'Nomathemba', level_id: '2C', level_name: 'Established', tier_line: null, price: 280, currency: 'ZAR',
  basis: { kind: 'credential', label: 'Student teacher enrolled in a B.Ed or PGCE (proof of enrolment)' }, discount: null,
  subjects: [
    { subject: 'English First Additional Language', min_grade: 'Grade 4', max_grade: 'Grade 12' },
    { subject: 'Geography', min_grade: 'Grade 10', max_grade: 'Grade 12' },
    { subject: 'Mathematics', min_grade: 'Grade 4', max_grade: 'Grade 8' },
    { subject: LONG, min_grade: 'Grade 10', max_grade: 'Grade 12' },
  ],
  hours: 'Monday to Friday, 4pm to 8pm; Saturday and Sunday, 9am to 8pm', taking_requests: true, books_on_confirm: false, photo: null,
};

async function world(page: Page, tutor: Record<string, unknown> = {}) {
  await page.route(/\.(supabase\.co|workers\.dev)\//, (route) => {
    const url = route.request().url();
    if (route.request().method() === 'OPTIONS') return route.fulfill({ status: 204, headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*' } });
    if (/\/rpc\/public_tutor_page/.test(url)) return route.fulfill(json({ ...TUTOR, ...tutor }));
    if (/\/rest\/v1\/profiles\?/.test(url)) {
      const row = { id: '00000000-0000-4000-8000-000000000001', full_name: 'Browser Test', role: 'parent', avatar_url: null };
      return route.fulfill(json((route.request().headers()['accept'] ?? '').includes('vnd.pgrst.object') ? row : [row]));
    }
    return route.fulfill(json(/\/rpc\//.test(url) ? null : []));
  });
}

const sideways = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);

test('the banner, subject tiles, hours blocks and price panel come from the page data, at desktop, tablet and phone widths', async ({ page, problems }) => {
  await world(page);
  for (const [width, height] of [[1920, 1080], [1280, 585], [820, 1180], [360, 640]] as const) {
    await page.setViewportSize({ width, height });
    await page.goto('/t/NOMA');
    await expect(page.getByRole('heading', { level: 1, name: 'Nomathemba' })).toBeVisible({ timeout: 15_000 });
    const hero = page.locator('[data-hero]');
    await expect(hero).toContainText('Tutor for Grades 4 to 12');
    const bg = await hero.evaluate((el) => getComputedStyle(el).backgroundImage);
    expect(bg).toContain('linear-gradient');
    // Tablets and computers: the CEO's library photograph across the whole banner; phones: the approved navy-and-photo banner (CEO's fidelity correction, 10 Dec 2026).
    if (width >= 768) {
      expect(bg).toContain('tutor-profile-hero-desktop.webp');
      expect(await hero.evaluate((el) => getComputedStyle(el).backgroundSize)).toMatch(/^cover(, cover)?$/);
    } else {
      expect(bg).toContain('tutor-profile-hero.webp');
      expect(bg).not.toContain('tutor-profile-hero-desktop.webp');
    }
    // No approved photo: the first letter, never a made-up face.
    await expect(page.locator('[data-initials]')).toHaveText('N');
    await expect(page.getByTestId('tutor-photo')).toHaveCount(0);

    const tiles = page.locator('[data-subject-tile]');
    await expect(tiles).toHaveCount(4);
    await expect(tiles.locator('svg')).toHaveCount(4);
    await expect(tiles.nth(3)).toContainText(LONG);
    // the long name wraps inside its tile
    const tile = await tiles.nth(3).boundingBox();
    const name = await tiles.nth(3).getByText(LONG).boundingBox();
    expect(name!.x + name!.width).toBeLessThanOrEqual(tile!.x + tile!.width);
    expect(await sideways(page)).toBeLessThanOrEqual(0);

    const blocks = page.locator('[data-hours-block]');
    await expect(blocks).toHaveCount(2);
    await expect(blocks.nth(0)).toContainText('Monday to Friday');
    await expect(blocks.nth(0)).toContainText('4pm to 8pm');
    await expect(blocks.nth(1)).toContainText('Saturday and Sunday');
    await expect(blocks.nth(1)).toContainText('9am to 8pm');
    await expect(page.locator('[data-hours-note]')).toHaveText('All times are SAST. Lessons are confirmed once Nomathemba accepts your request.');

    const panel = page.locator('[data-price-panel]');
    await expect(panel).toContainText('R280');
    await expect(panel).toContainText('Established');
    await expect(panel).toContainText('Credential on record');
    await expect(panel).toContainText('Level 2C');
    await expect(panel).toHaveCSS('background-color', 'rgb(20, 34, 56)');
    await expect(page.locator('[data-book]')).toHaveCSS('background-color', 'rgb(21, 128, 61)');
    await expect(page.getByRole('main')).toContainText('send your request to Nomathemba');
  }
  // nothing purple anywhere on the page (violet, purple or indigo hues)
  const purple = await page.evaluate(() => {
    const hits: string[] = [];
    for (const el of Array.from(document.querySelectorAll('body *'))) {
      const s = getComputedStyle(el);
      for (const c of [s.color, s.backgroundColor, s.borderTopColor]) {
        const m = /rgba?\((\d+), (\d+), (\d+)/.exec(c);
        if (!m) continue;
        const [r, g, b] = [Number(m[1]), Number(m[2]), Number(m[3])];
        if (b > 120 && r > g + 30 && b > g + 50) hits.push(`${el.tagName} ${c}`);
      }
    }
    return hits;
  });
  expect(purple).toEqual([]);
  expect(problems.pageErrors).toEqual([]);
});

test('signed out: Sign in and Create account keep the visitor on this tutor; on a phone they are in the menu', async ({ page, problems }) => {
  await world(page);
  await page.setViewportSize({ width: 1280, height: 585 });
  await page.goto('/t/NOMA');
  const bar = page.locator('[data-profile-bar]');
  await expect(bar.getByRole('link', { name: 'Sign in' })).toHaveAttribute('href', '/t/NOMA/book', { timeout: 15_000 });
  await expect(bar.getByRole('link', { name: 'Create account' })).toHaveAttribute('href', '/t/NOMA/signup');
  await expect(bar.getByRole('link', { name: /My bookings|Wallet|Find a tutor/i })).toHaveCount(0);

  await page.setViewportSize({ width: 360, height: 640 });
  await expect(bar.getByRole('link', { name: 'Sign in' })).toBeHidden();
  await bar.getByRole('button', { name: 'Open menu' }).click();
  await expect(bar.getByRole('link', { name: 'Create account' })).toBeVisible();
  await bar.getByRole('link', { name: 'Sign in' }).click();
  await expect(page).toHaveURL(/\/t\/NOMA\/book$/);
  await expect(page.getByRole('heading', { name: 'Welcome back' })).toBeVisible();
  expect(problems.pageErrors).toEqual([]);
});

test('signed in: no account buttons and no app menu on the public page; Book still goes to this tutor', async ({ page }) => {
  await signInFake(page);
  await world(page);
  await page.setViewportSize({ width: 1280, height: 585 });
  await page.goto('/t/NOMA');
  await expect(page.getByRole('heading', { level: 1, name: 'Nomathemba' })).toBeVisible({ timeout: 15_000 });
  const bar = page.locator('[data-profile-bar]');
  await expect(bar.getByRole('link', { name: 'About Tutorlage' })).toBeVisible();
  await expect(bar.getByRole('link', { name: /Sign in|Create account/ })).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'Book a lesson' })).toHaveAttribute('href', '/t/NOMA/book');
});

test('phone: the booking bar appears only once the card\'s Book button has scrolled away, and books this tutor', async ({ page, problems }) => {
  await world(page, { discount: { percent: 10, lessons: 3 } });
  await page.setViewportSize({ width: 360, height: 640 });
  await page.goto('/t/NOMA');
  await expect(page.locator('[data-book]')).toBeVisible({ timeout: 15_000 });
  await expect(page.locator('[data-book-bar]')).toHaveCount(0);
  await page.locator('[data-hours]').scrollIntoViewIfNeeded();
  await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
  const bar = page.locator('[data-book-bar]');
  await expect(bar).toBeVisible();
  await expect(bar).toContainText('R252');
  await expect(bar).toContainText('per hour');
  // the bar never hides the last card
  const hours = await page.locator('[data-hours]').boundingBox();
  const barBox = await bar.boundingBox();
  expect(hours!.y + hours!.height).toBeLessThanOrEqual(barBox!.y);
  await bar.getByRole('link', { name: 'Book a lesson' }).click();
  await expect(page).toHaveURL(/\/t\/NOMA\/book$/);

  // back at the top the bar goes away again; on a laptop it is never drawn
  await page.goto('/t/NOMA');
  await expect(page.locator('[data-book]')).toBeVisible({ timeout: 15_000 });
  await expect(page.locator('[data-book-bar]')).toHaveCount(0);
  await page.setViewportSize({ width: 1280, height: 585 });
  await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
  await expect(page.locator('[data-book-bar]')).toBeHidden();
  expect(problems.pageErrors).toEqual([]);
});

test('a tutor not taking requests: grey Book button, no booking bar on a phone', async ({ page }) => {
  await world(page, { hours: null, taking_requests: false });
  await page.setViewportSize({ width: 360, height: 640 });
  await page.goto('/t/NOMA');
  await expect(page.locator('[data-page-missing]')).toContainText('has not set working hours yet', { timeout: 15_000 });
  await expect(page.locator('button[data-book]')).toBeDisabled();
  await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
  await expect(page.locator('[data-book-bar]')).toHaveCount(0);
  await expect(page.locator('[data-hours]')).toHaveCount(0);
});

test('a tier line and a record sit behind See more under the Book button', async ({ page }) => {
  await world(page, {
    tier_line: 'Tutors with a strong record on Tutorlage.',
    basis: { kind: 'record', min_hours: 200, min_rating: 4.8, min_repeat_rate_pct: 0, min_reviews: 0, min_uplift_students: 0, required_uplift_pct: 0, outside_hours: false },
  });
  await page.setViewportSize({ width: 1280, height: 585 });
  await page.goto('/t/NOMA');
  const more = page.locator('[data-level-more]');
  await expect(more.locator('summary')).toHaveText('See how Nomathemba reached Level 2C', { timeout: 15_000 });
  await expect(page.locator('[data-tier-line]')).toBeHidden();
  await more.locator('summary').click();
  await expect(page.locator('[data-tier-line]')).toBeVisible();
  await expect(page.locator('[data-level-basis="record"]')).toContainText('Nomathemba reached this level with:');
  // the record has no "Credential on record" line in the panel
  await expect(page.locator('[data-price-panel]')).not.toContainText('Credential on record');
});

// CEO's fidelity correction (10 Dec 2026): on a computer the navy price panel is the top of the card itself (no white border around it); on phones it stays the approved inset panel.
// A level name never breaks inside the word: on a 320 px phone the level moves under the price instead.
test('computer: the price panel is the top of the card; phones: inset panel, and the level name never breaks mid-word', async ({ page }) => {
  await world(page);
  await page.setViewportSize({ width: 1731, height: 909 });
  await page.goto('/t/NOMA');
  await expect(page.locator('[data-price-panel]')).toBeVisible({ timeout: 15_000 });
  const card = (await page.locator('[data-level-card]').boundingBox())!;
  const panel = (await page.locator('[data-price-panel]').boundingBox())!;
  expect(Math.abs(panel.x - card.x)).toBeLessThanOrEqual(1);
  expect(Math.abs(panel.y - card.y)).toBeLessThanOrEqual(1);
  expect(Math.abs(panel.width - card.width)).toBeLessThanOrEqual(2);
  for (const width of [320, 360, 375, 390, 412, 430]) {
    for (const tutor of [{}, { level_name: 'Associate', level_id: '1A', price: 180 }, { level_name: 'Expert', level_id: '4C', price: 2400, discount: { percent: 15, lessons: 3 } }]) {
      await world(page, tutor);
      await page.setViewportSize({ width, height: 800 });
      await page.goto('/t/NOMA');
      await expect(page.locator('[data-price-panel]')).toBeVisible({ timeout: 15_000 });
      const facts = await page.evaluate(() => {
        const name = document.querySelector('[data-level-name]')!;
        const panelEl = document.querySelector('[data-price-panel]')!;
        const cardEl = document.querySelector('[data-level-card]')!;
        return { lines: name.getClientRects().length, overflow: panelEl.scrollWidth - panelEl.clientWidth, inset: panelEl.getBoundingClientRect().left - cardEl.getBoundingClientRect().left };
      });
      expect(facts.lines, `${width}px ${JSON.stringify(tutor)}`).toBe(1);
      expect(facts.overflow).toBeLessThanOrEqual(0);
      expect(facts.inset).toBeGreaterThan(10);
      expect(await sideways(page)).toBeLessThanOrEqual(0);
    }
  }
});
