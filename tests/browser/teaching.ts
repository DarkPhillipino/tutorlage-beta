import { expect, type Page } from '@playwright/test';

// The Teaching page keeps its working cards in panels that open and close (the 9 Dec redesign). A test that looks inside one opens them all first.
export async function openTeachingPanels(page: Page): Promise<void> {
  await page.locator('[data-teaching-page]').waitFor({ state: 'attached', timeout: 20_000 });
  await page.waitForTimeout(400);
  const buttons = page.locator('[data-teaching-accordion] > h3 > button[aria-expanded="false"]');
  for (let guard = 0; guard < 12; guard += 1) {
    const n = await buttons.count();
    let clicked = false;
    for (let i = 0; i < n; i += 1) {
      const b = buttons.nth(i);
      if (await b.isVisible()) { await b.click(); clicked = true; break; }
    }
    if (!clicked) break;
  }
}

export async function gotoTeaching(page: Page, options: { panels?: boolean } = {}): Promise<void> {
  await page.goto('/teaching');
  if (options.panels !== false) await openTeachingPanels(page);
}

// "Set Hours" opens the weekly hours in a panel of their own.
export async function openSetHours(page: Page): Promise<void> {
  await page.getByRole('button', { name: 'Set Hours' }).click();
  await expect(page.getByRole('dialog', { name: /hours/i })).toBeVisible();
}
