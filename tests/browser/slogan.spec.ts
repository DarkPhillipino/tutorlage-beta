import type { Page } from '@playwright/test';
import { test, expect } from './fixtures';
import { json } from './walk-world';

// PM line 155 (7 Dec 2026): the slogan sits with the logo on the pages a visitor sees, the About page has five cards with no hole in the grid, and the
// public tutor page names the tutor instead of saying "she".
const SLOGAN = 'Learning without limits';
const TUTOR = {
  code: 'TESSA', first_name: 'Tessa', level_id: '1A', level_name: 'Foundation', price: 50, currency: 'ZAR',
  subjects: [{ subject: 'Mathematics', min_grade: 'Grade 8', max_grade: 'Grade 12' }],
  tier_line: null, basis: null, discount: null, hours: 'Monday to Friday, 5pm to 8pm', taking_requests: true, books_on_confirm: true,
};

async function world(page: Page, tutor: unknown = TUTOR) {
  await page.route(/\/rpc\/public_tutor_page/, (r) => r.fulfill(json(tutor)));
}

const SIZES = [{ width: 360, height: 640 }, { width: 1280, height: 585 }, { width: 1920, height: 1080 }];
const noSideways = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth);

for (const path of ['/', '/login', '/about', '/teach', '/t/TESSA']) {
  test(`the slogan sits with the logo on ${path}`, async ({ page, problems }) => {
    await world(page);
    for (const size of SIZES) {
      await page.setViewportSize(size);
      await page.goto(path);
      const first = page.locator('[data-slogan]').first();
      await expect(first).toHaveText(SLOGAN);
      await expect(first).toBeInViewport({ ratio: 1 });
      // and the logo beside it has really loaded
      await expect.poll(() => page.locator('[data-brand-mark]').first().evaluate((i) => (i as HTMLImageElement).naturalWidth)).toBeGreaterThan(0);
      expect(await noSideways(page), `no sideways scroll at ${size.width}`).toBe(true);
    }
    expect([...problems.pageErrors, ...problems.cspViolations]).toEqual([]);
  });
}

test('the About page: five cards in order, and the fifth takes both columns', async ({ page, problems }) => {
  await world(page);
  for (const size of SIZES) {
    await page.setViewportSize(size);
    await page.goto('/about');
    const cards = page.locator('[data-pillar]');
    await expect(cards.locator('h3')).toHaveText(['Matched to a tutor who fits', 'Checked before they can accept', 'Easy to book', 'One clear price', 'Learning pays']);
    const widths = await cards.evaluateAll((all) => all.map((c) => Math.round(c.getBoundingClientRect().width)));
    const grid = await cards.first().evaluate((c) => Math.round(c.parentElement!.getBoundingClientRect().width));
    expect(widths[4], `the fifth card is as wide as the grid at ${size.width}`).toBe(grid);
    if (size.width >= 640) expect(widths[0]).toBeLessThan(grid / 1.9);
  }
  expect([...problems.pageErrors, ...problems.cspViolations]).toEqual([]);
});

test('the public tutor page names the tutor, never "she" or "he"', async ({ page, problems }) => {
  await world(page);
  await page.goto('/t/TESSA');
  await expect(page.getByRole('heading', { name: 'What Tessa teaches' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'When Tessa teaches' })).toBeVisible();
  expect(await page.locator('body').innerText()).not.toMatch(/\b(she|her|hers|he|him|his)\b/i);
  await page.unroute(/\/rpc\/public_tutor_page/);
  await page.route(/\/rpc\/public_tutor_page/, (r) => r.fulfill(json({ ...TUTOR, subjects: [], hours: null, taking_requests: false })));
  await page.reload();
  await expect(page.locator('[data-page-missing]')).toContainText("Tessa's subjects are being approved.");
  expect(await page.locator('body').innerText()).not.toMatch(/\b(she|her|hers|he|him|his)\b/i);
  await page.unroute(/\/rpc\/public_tutor_page/);
  await page.route(/\/rpc\/public_tutor_page/, (r) => r.fulfill(json(null)));
  await page.reload();
  await expect(page.getByText('the tutor has not made their page public')).toBeVisible();
  expect([...problems.pageErrors, ...problems.cspViolations]).toEqual([]);
});
