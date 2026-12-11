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

// Since 11 Dec 2026 the page is in four tabs, each with its own address; a test opens the tab that holds what it looks at (the Overview when none is named).
export type TeachingTabId = 'overview' | 'subjects-pricing' | 'availability' | 'profile-verification';
export async function gotoTeaching(page: Page, options: { panels?: boolean; tab?: TeachingTabId } = {}): Promise<void> {
  await page.goto(!options.tab || options.tab === 'overview' ? '/teaching' : `/teaching?tab=${options.tab}`);
  if (options.panels !== false) await openTeachingPanels(page);
}

// The weekly hours: "Edit hours" on the Overview opens the Availability tab, where the editor is (it was a "Set Hours" panel until 11 Dec 2026).
export async function openSetHours(page: Page): Promise<void> {
  await page.locator('[data-edit-hours]').click({ timeout: 15_000 });
  await expect(page.locator('#tutor-availability-editor')).toBeVisible();
}
