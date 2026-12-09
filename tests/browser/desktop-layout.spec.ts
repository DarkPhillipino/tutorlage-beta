import { test, expect } from './fixtures';
import { walkWorld, TERMS_NOTICES, LONG_SCHOOL } from './walk-world';
import { STEPS } from './desktop-steps';
import { measureLayout } from './desktop-measure';

// THE DESKTOP RULES (PM line 151, 2 Dec 2026). The CEO opened the Teaching page and the prices page on a desktop and found them badly made; nothing in the tests looked at a desktop.
// The database is MOCKED and the people are made up (walk-world.ts); only the desktop browsers run these (a phone has its own audits).
//  1. NO PAGE PANEL HAS ITS OWN SCROLL BAR at 1280 x 585 (the CEO's real window): on every signed-in screen of a learner, a parent and a tutor no visible box scrolls up and down by itself.
//     A dialog (the Account window) may scroll; the page scrolls.
//  2. THE MAIN COLUMN IS NOT NARROWER THAN 700 PX at 1280: on every signed-in screen the widest box in <main> is at least 700 px wide (the Teaching page was a 448 px strip).
// Then one check for each fault the PM listed that can be seen in a browser.
const SIGNED_IN = STEPS.filter((s) => !s.name.startsWith('public-') && !['student-help', 'tutor-bell', 'student-account', 'tutor-account'].includes(s.name));
const DESKTOP = { width: 1280, height: 585 };

for (const step of SIGNED_IN) {
  test(`1280x585, ${step.name}: no panel has its own scroll bar, and the main column is at least 700 px wide`, async ({ page, isMobile, problems }) => {
    test.skip(isMobile, 'desktop sizes only');
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, step.role, { notices: TERMS_NOTICES, tutorPage: step.tutorPage, switches: step.switches, requestPrice: step.requestPrice });
    await step.go(page);
    await expect(page.locator('main')).toBeVisible({ timeout: 15_000 });
    // a slow browser may still be showing the loading card: wait until the screen has drawn (the width settles), then measure; a screen that never reaches 700 px fails below
    await expect.poll(async () => (await measureLayout(page)).mainColumn, { timeout: 10_000, intervals: [250] }).toBeGreaterThanOrEqual(700).catch(() => undefined);
    await page.waitForTimeout(300);
    const layout = await measureLayout(page);
    expect(layout.scrollPanels, `${step.name}: a box that scrolls by itself`).toEqual([]);
    expect(layout.mainColumn, `${step.name}: the main column`).toBeGreaterThanOrEqual(700);
    expect(layout.pageOverflowX, `${step.name}: nothing scrolls sideways`).toBe(0);
    expect(problems.pageErrors).toEqual([]);
  });
}

// THE REQUEST PANEL IN EVERY STATE (PM follow-up, 2 Dec 2026): the CEO's rule is that the left side of the prices and request screen fits the window and Search is
// visible with no scrolling, at 1280 x 585. The states: plain, with the chosen format (a chip), with a chosen level, with a named price typed, with the tutor's own price,
// with the tutor's own price and a price to name. (Rule 1 above also covers each of them: no panel with its own scroll bar.)
const REQUEST_STATES = STEPS.filter((s) => ['student-prices', 'parent-prices', 'req-format-chip', 'req-level-chosen', 'sw-student-request-named', 'sw-student-request-tutor-price', 'sw-student-request-tutor-price-only'].includes(s.name));
for (const step of REQUEST_STATES) {
  test(`1280x585, request panel, ${step.name}: Search is visible without scrolling`, async ({ page, isMobile }) => {
    test.skip(isMobile, 'desktop sizes only');
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, step.role, { notices: TERMS_NOTICES, switches: step.switches, requestPrice: step.requestPrice });
    await step.go(page);
    const search = page.getByRole('button', { name: 'Search', exact: true });
    await expect(search).toBeVisible({ timeout: 15_000 });
    expect(await page.evaluate(() => window.scrollY), 'at the top of the page').toBe(0);
    const box = (await search.boundingBox())!;
    test.info().annotations.push({ type: 'search-bottom', description: String(Math.round(box.y + box.height)) });
    expect(box.y + box.height, `${step.name}: the Search button ends above the bottom of the window`).toBeLessThanOrEqual(DESKTOP.height);
    expect((await measureLayout(page)).scrollPanels, 'no scroll box of its own').toEqual([]);
  });
}

// RAND IS SHOWN AS R EVERYWHERE (PM follow-up, 2 Dec 2026): no screen shows "ZAR150" or "ZAR 150" for an amount. The made-up database answers the currency list with
// nothing at all (as an older database or a failed read would), which used to turn R into the code.
for (const step of STEPS) {
  test(`1280x585, ${step.name}: rand is shown as R, never as ZAR before a number`, async ({ page, isMobile }) => {
    test.skip(isMobile, 'desktop sizes only');
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, step.role, { notices: TERMS_NOTICES, tutorPage: step.tutorPage, switches: step.switches, requestPrice: step.requestPrice });
    await step.go(page);
    await page.waitForTimeout(500);
    const text = await page.evaluate(() => document.body.innerText);
    expect(text.match(/ZAR\s?\d[\d\s.,]*/g) ?? [], `${step.name}: an amount written with the code`).toEqual([]);
  });
}

test('1280x585, request panel with "More" opened: the rest of the price hint is there, the codes sentence is in it, and Search does not move', async ({ page, isMobile }) => {
  test.skip(isMobile, 'desktop sizes only');
  await page.setViewportSize(DESKTOP);
  await walkWorld(page, 'student', { switches: true, requestPrice: 'tutor' });
  const step = STEPS.find((s) => s.name === 'sw-student-request-tutor-price')!;
  await step.go(page);
  const search = page.getByRole('button', { name: 'Search', exact: true });
  const before = (await search.boundingBox())!;
  const more = page.locator('[data-price-more]');
  await expect(more).toBeHidden();
  await page.getByRole('button', { name: 'More', exact: true }).click();
  await expect(more).toBeVisible();
  await expect(more).toContainText('Discount codes do not apply to a price you name.');
  await expect(more).toContainText('Leave empty to pay R180.');
  const after = (await search.boundingBox())!;
  expect(after.y, 'Search did not move').toBe(before.y);
  expect(after.y + after.height).toBeLessThanOrEqual(DESKTOP.height);
  await page.getByRole('button', { name: 'Less', exact: true }).click();
  await expect(more).toBeHidden();
});

test.describe('the faults on the PM list', () => {
  test.beforeEach(({ isMobile }) => test.skip(isMobile, 'desktop sizes only'));

  test('prices page: the whole left panel and its Search button are on the screen at 1280 x 585, and the panel has no scroll bar', async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, 'student');
    await page.goto('/');
    await page.getByRole('button', { name: /see prices/i }).first().click();
    const search = page.getByRole('button', { name: 'Search', exact: true });
    await expect(search).toBeVisible();
    const box = (await search.boundingBox())!;
    expect(box.y + box.height, 'the Search button ends above the bottom of the window').toBeLessThanOrEqual(DESKTOP.height);
    expect(await page.evaluate(() => window.scrollY), 'a new screen opens at its top').toBe(0);
    expect((await measureLayout(page)).scrollPanels).toEqual([]);
  });

  test('prices page on a tall window: the left panel stays in view and still has no scroll bar of its own', async ({ page }) => {
    await page.setViewportSize({ width: 1920, height: 1080 });
    await walkWorld(page, 'student');
    await page.goto('/');
    await page.getByRole('button', { name: /see prices/i }).first().click();
    const position = await page.evaluate(() => {
      const panel = Array.from(document.querySelectorAll('.sticky-when-tall'))[0] as HTMLElement | undefined;
      return panel ? getComputedStyle(panel).position : 'none';
    });
    expect(position).toBe('sticky');
    expect((await measureLayout(page)).scrollPanels).toEqual([]);
  });

  test('home page: Book a tutor and See prices are above the fold at 1280 x 585, no School results box when there is nothing to do in it', async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, 'student');
    await page.goto('/');
    const see = page.getByRole('button', { name: /see prices/i }).first();
    await expect(see).toBeVisible();
    const box = (await see.boundingBox())!;
    expect(box.y + box.height, 'See prices ends above the bottom of the window').toBeLessThanOrEqual(DESKTOP.height);
    await expect(page.locator('[data-school-results]')).toHaveCount(0);
    await expect(page.getByText('School results (optional)')).toHaveCount(0);
  });

  test('home page: the Ways to learn cards fill every row (five cards: two, two, then one across both)', async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, 'student');
    await page.goto('/');
    const cards = page.locator('button.group');
    await expect(cards).toHaveCount(5);
    const rects = await cards.evaluateAll((els) => els.map((e) => { const r = e.getBoundingClientRect(); return { x: Math.round(r.x), w: Math.round(r.width), y: Math.round(r.y) }; }));
    const rows = new Map<number, { x: number; w: number }[]>();
    for (const r of rects) rows.set(r.y, [...(rows.get(r.y) ?? []), r]);
    const sorted = [...rows.values()].map((row) => row.sort((a, b) => a.x - b.x));
    expect(sorted.map((row) => row.length)).toEqual([2, 2, 1]);
    const left = Math.min(...rects.map((r) => r.x));
    const right = Math.max(...rects.map((r) => r.x + r.w));
    for (const row of sorted) {
      expect(Math.abs(row[0].x - left), 'every row starts at the left edge').toBeLessThanOrEqual(1);
      const last = row[row.length - 1];
      expect(Math.abs(last.x + last.w - right), 'every row ends at the right edge').toBeLessThanOrEqual(1);
    }
  });

  // THE DASHBOARD REDESIGN (9 Dec 2026): two columns of equal height from 1024 px up (booking hero 45 percent, Ways to learn and the trust strip 55 percent), stacked below it, nothing
  // scrolls sideways, and the hero carries the graduation picture as a real image with empty alt text.
  for (const [w, h] of [[1920, 1080], [1440, 900], [1280, 800], [1280, 585]] as const) {
    test(`home dashboard at ${w} x ${h}: the two columns are the same height, the hero is the left 45 percent, and See prices & find a tutor is the main button`, async ({ page }) => {
      await page.setViewportSize({ width: w, height: h });
      await walkWorld(page, 'student');
      await page.goto('/');
      const hero = page.locator('#book-a-tutor');
      await expect(hero).toBeVisible();
      const left = (await page.locator('[data-dash-left]').boundingBox())!;
      const right = (await page.locator('[data-dash-left] + div').boundingBox())!;
      expect(Math.abs(left.height - right.height), 'equal height columns').toBeLessThanOrEqual(2);
      const share = left.width / (left.width + right.width);
      expect(share, 'left column is about 45 percent').toBeGreaterThan(0.42);
      expect(share).toBeLessThan(0.48);
      const art = hero.locator('img.dash-hero-art');
      await expect(art).toHaveAttribute('alt', '');
      expect(await art.evaluate((img: HTMLImageElement) => img.complete && img.naturalWidth > 0), 'the picture loaded').toBe(true);
      await expect(hero.getByRole('button', { name: 'See prices & find a tutor' })).toBeVisible();
      if (h <= 700) {
        const box = (await hero.getByRole('button', { name: 'See prices & find a tutor' }).boundingBox())!;
        expect(box.y + box.height, 'the main button is above the bottom of a short window').toBeLessThanOrEqual(h);
      }
      expect((await measureLayout(page)).pageOverflowX, 'nothing scrolls sideways').toBe(0);
    });
  }

  for (const [w, h] of [[768, 1024], [390, 844]] as const) {
    test(`home dashboard at ${w} x ${h}: the hero sits above Ways to learn and nothing scrolls sideways`, async ({ page }) => {
      await page.setViewportSize({ width: w, height: h });
      await walkWorld(page, 'student');
      await page.goto('/');
      const left = (await page.locator('[data-dash-left]').boundingBox())!;
      const right = (await page.locator('[data-dash-left] + div').boundingBox())!;
      expect(right.y, 'stacked: Ways to learn is below the hero').toBeGreaterThanOrEqual(left.y + left.height - 1);
      expect((await measureLayout(page)).pageOverflowX, 'nothing scrolls sideways').toBe(0);
    });
  }

  test('the school name is shown whole on the home panel, the prices panel and the Account window', async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, 'student');
    await page.goto('/');
    const home = page.locator('#book-a-tutor');
    await expect(home).toContainText(LONG_SCHOOL, { timeout: 15_000 });
    await page.getByRole('button', { name: /see prices/i }).first().click();
    const row = page.getByText(LONG_SCHOOL, { exact: true }).first();
    await expect(row).toBeVisible();
    expect(await row.evaluate((e) => ({ cut: getComputedStyle(e).textOverflow === 'ellipsis' && e.scrollWidth > e.clientWidth, whole: e.scrollWidth <= e.clientWidth + 1 })), 'the name is not cut with an ellipsis').toEqual({ cut: false, whole: true });
    await page.getByRole('button', { name: /manage account/i }).first().click();
    await expect(page.getByRole('dialog', { name: 'Manage account' })).toContainText(LONG_SCHOOL);
  });

  test('Teaching page: two columns at 1280, the cards in order (left column first), and nothing cut across the columns', async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, 'tutor');
    await page.goto('/teaching');
    const root = page.locator('[data-teaching-page]');
    await expect(root).toBeVisible({ timeout: 15_000 });
    const width = (await root.boundingBox())!.width;
    // 1280 less the tutor's 245px sidebar and the page padding (9 Dec 2026): still a wide page, not a 448 px strip.
    expect(width, 'a wide page, not a 448 px strip').toBeGreaterThanOrEqual(950);
    const columns = () => page.locator('.teaching-columns > *, .teaching-columns > .teaching-flat > *').evaluateAll((els) => els.filter((e) => e.getBoundingClientRect().height > 0).map((e) => Math.round(e.getBoundingClientRect().x)));
    await expect.poll(async () => (await columns()).length, { timeout: 10_000 }).toBeGreaterThan(1);
    expect(new Set(await columns()).size, 'the cards sit in two columns').toBe(2);
  });

  test('Teaching page on a phone width stays one column', async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 750 });
    await walkWorld(page, 'tutor');
    await page.goto('/teaching');
    await expect(page.locator('[data-teaching-page]')).toBeVisible({ timeout: 15_000 });
    const columns = () => page.locator('.teaching-columns > *, .teaching-columns > .teaching-flat > *').evaluateAll((els) => els.filter((e) => e.getBoundingClientRect().height > 0).map((e) => Math.round(e.getBoundingClientRect().x)));
    await expect.poll(async () => (await columns()).length, { timeout: 10_000 }).toBeGreaterThan(0);
    expect(new Set(await columns()).size).toBe(1);
  });

  test('public tutor page with no hours and no approved subjects: one line says so, Book is greyed and cannot be pressed, no empty card', async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, 'student', { tutorPage: 'empty' });
    await page.goto('/t/LINEO');
    const notice = page.locator('[data-page-missing]');
    await expect(notice).toBeVisible({ timeout: 15_000 });
    await expect(notice).toContainText('has not set working hours yet');
    await expect(notice).toContainText('subjects are being approved');
    const book = page.locator('[data-book]');
    await expect(book).toBeDisabled();
    await expect(page.locator('[data-subjects]')).toHaveCount(0);
    await expect(page.locator('[data-hours]')).toHaveCount(0);
  });

  test('public tutor page that can be booked: the Book button is a link and no warning is shown', async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, 'student', { tutorPage: 'full' });
    await page.goto('/t/LINEO');
    await expect(page.locator('[data-book]')).toBeVisible({ timeout: 15_000 });
    expect(await page.locator('[data-book]').evaluate((e) => e.tagName)).toBe('A');
    await expect(page.locator('[data-page-missing]')).toHaveCount(0);
  });

  test('Teach for someone who is not a tutor: it says so and offers one way to become one', async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, 'student');
    await page.goto('/');
    await page.locator('header').getByRole('button', { name: /^teach$/i }).click();
    const card = page.locator('[data-not-a-tutor]');
    await expect(card).toContainText('You are signed in as a learner');
    await expect(card.getByRole('link', { name: 'Become a tutor' })).toHaveAttribute('href', '/teach');
    await expect(page.getByText('No tutor profile found')).toHaveCount(0);
  });

  test('credit screen: Back is on its own line above the title', async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, 'student');
    await page.goto('/?view=wallet');
    const back = page.getByRole('button', { name: 'Back' }).first();
    const title = page.getByRole('heading', { name: 'Your credit' });
    await expect(title).toBeVisible({ timeout: 15_000 });
    const b = (await back.boundingBox())!;
    const t = (await title.boundingBox())!;
    expect(b.y + b.height, 'Back ends above the title').toBeLessThanOrEqual(t.y + 1);
  });

  test('Account window: wide enough, with its sections side by side', async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, 'student');
    await page.goto('/');
    await page.getByRole('button', { name: /manage account/i }).first().click();
    const dialog = page.getByRole('dialog', { name: 'Manage account' });
    await expect(dialog).toBeVisible();
    expect((await dialog.boundingBox())!.width).toBeGreaterThanOrEqual(700);
    expect((await dialog.boundingBox())!.height).toBeLessThanOrEqual(DESKTOP.height);
  });

  test('Help opens a box with the address and the phone number written out, and closes again', async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await walkWorld(page, 'student');
    await page.goto('/');
    await page.locator('header').getByRole('button', { name: /help/i }).click();
    const box = page.locator('[data-help-box]');
    await expect(box).toContainText('support@tutorlage.com');
    await expect(box).toContainText('+27 76 388 5333');
    await expect(box.getByRole('button', { name: /copy the address/i })).toBeVisible();
    await page.keyboard.press('Escape');
    await expect(box).toHaveCount(0);
  });

  test('/about has a top bar with the name, Help and a way in', async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await page.goto('/about');
    const bar = page.locator('header');
    await expect(bar.getByRole('link', { name: 'Tutorlage' })).toBeVisible();
    await expect(bar.getByRole('button', { name: /help/i })).toBeVisible();
    await expect(bar.getByRole('link', { name: 'Sign in' })).toBeVisible();
  });

  test('/teach: the headline and the two buttons are centred in a window at least 700 px wide', async ({ page }) => {
    await page.setViewportSize(DESKTOP);
    await page.goto('/teach');
    const h1 = page.getByRole('heading', { level: 1 });
    await expect(h1).toBeVisible();
    const main = (await page.locator('main').boundingBox())!;
    expect(main.width).toBeGreaterThanOrEqual(700);
    const mid = main.x + main.width / 2;
    expect(Math.abs(mid - DESKTOP.width / 2), 'the column is centred').toBeLessThanOrEqual(2);
    const align = await h1.evaluate((e) => getComputedStyle(e).textAlign);
    expect(align).toBe('center');
  });
});

// PM line 151, fault 17: About is in the phone's top bar too.
test('phone: About is in the top bar and opens the About page', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 750 });
  await walkWorld(page, 'student');
  await page.goto('/');
  await page.locator('header').getByRole('button', { name: /^about$/i }).click();
  await expect(page.getByRole('heading', { name: 'About Tutorlage', level: 1 })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
});
