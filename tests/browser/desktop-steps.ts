import type { Page } from '@playwright/test';
import type { WalkRole } from './walk-world';

// THE SCREENS (PM line 151): how each signed-in screen of a learner, a parent and a tutor is reached in the browser tests, and the public pages next to them.
// Used by the walk (desktop-walk.spec.ts: pictures) and by the two layout checks (desktop-layout.spec.ts: measurements).
export interface Step { name: string; role: WalkRole; go: (page: Page) => Promise<void>; tutorPage?: 'full' | 'empty'; switches?: boolean; requestPrice?: 'named' | 'tutor' | 'tutor-only' }

const home = async (page: Page) => { await page.goto('/'); await page.waitForTimeout(900); };
const viaNav = (label: string | RegExp) => async (page: Page) => { await home(page); await page.locator('header').getByRole('button', { name: label }).first().click({ timeout: 4000 }); await page.waitForTimeout(700); };
const viaAbout = async (page: Page) => {
  await home(page);
  if ((page.viewportSize()?.width ?? 0) >= 768) {
    await page.locator('header nav').getByRole('button', { name: /about/i }).first().click({ timeout: 4000 });
    await page.getByRole('link', { name: /about tutorlage/i }).first().click({ timeout: 4000 });
  } else {
    await page.locator('header').getByRole('button', { name: /^about$/i }).click({ timeout: 4000 });
  }
  await page.waitForTimeout(700);
};
const url = (u: string) => async (page: Page) => { await page.goto(u); await page.waitForTimeout(1000); };
const seePrices = async (page: Page) => { await home(page); await page.getByRole('button', { name: /see prices/i }).first().click(); await page.waitForTimeout(900); };
const requestScreen = (typed?: string, chooseLevel = true) => async (page: Page) => {
  await home(page);
  await page.getByRole('button', { name: /1-on-1 Tutoring/ }).click({ timeout: 20_000 });
  await page.getByRole('button', { name: 'Find a tutor', exact: true }).click({ timeout: 20_000 });
  if (chooseLevel) {
    // the first price screen is one card a tier (9 Dec 2026): open the tier, then pick the level
    await page.locator('[data-tier="1"]').click({ timeout: 20_000 });
    await page.locator('[data-level="1A"]').click({ timeout: 20_000 });
  }
  await page.waitForTimeout(700);
  if (typed) await page.getByLabel('Name your own price (optional)').fill(typed);
  await page.waitForTimeout(300);
};
const account = async (page: Page) => {
  await home(page);
  await page.getByRole('button', { name: /account|profile/i }).first().click();
  await page.waitForTimeout(800);
};

export const STEPS: Step[] = [
  { name: 'student-home', role: 'student', go: home },
  { name: 'student-prices', role: 'student', go: seePrices },
  { name: 'student-sessions', role: 'student', go: url('/?view=sessions') },
  { name: 'student-wallet', role: 'student', go: url('/?view=wallet') },
  { name: 'student-about', role: 'student', go: viaAbout },
  { name: 'student-account', role: 'student', go: account },
  { name: 'student-teach', role: 'student', go: viaNav(/^teach$/i) },
  { name: 'public-teach-signup', role: 'student', go: url('/teach') },
  { name: 'public-about', role: 'student', go: url('/about') },
  { name: 'public-tutor-page-empty', role: 'student', go: url('/t/LINEO'), tutorPage: 'empty' },
  { name: 'public-tutor-page-full', role: 'student', go: url('/t/LINEO'), tutorPage: 'full' },
  { name: 'student-help', role: 'student', go: async (page) => { await home(page); await page.getByRole('button', { name: /help/i }).first().click(); await page.waitForTimeout(500); } },
  { name: 'parent-home', role: 'parent', go: home },
  { name: 'parent-prices', role: 'parent', go: seePrices },
  { name: 'parent-sessions', role: 'parent', go: url('/?view=sessions') },
  { name: 'parent-wallet', role: 'parent', go: url('/?view=wallet') },
  { name: 'tutor-teach', role: 'tutor', go: home },
  { name: 'tutor-teaching', role: 'tutor', go: url('/teaching') },
  { name: 'tutor-sessions', role: 'tutor', go: url('/?view=sessions') },
  { name: 'tutor-wallet', role: 'tutor', go: url('/?view=wallet') },
  { name: 'tutor-about', role: 'tutor', go: viaAbout },
  { name: 'tutor-account', role: 'tutor', go: account },
  { name: 'tutor-bell', role: 'tutor', go: async (page) => { await home(page); await page.getByRole('button', { name: /notifications/i }).first().click(); await page.waitForTimeout(600); } },
  // the five price switches ON (production, 2 Dec 2026)
  { name: 'sw-tutor-teaching', role: 'tutor', go: url('/teaching'), switches: true },
  { name: 'sw-tutor-teach-waiting', role: 'tutor', go: home, switches: true },
  { name: 'sw-tutor-earnings', role: 'tutor', go: url('/?view=wallet'), switches: true },
  { name: 'sw-tutor-sessions', role: 'tutor', go: url('/?view=sessions'), switches: true },
  { name: 'sw-student-sessions', role: 'student', go: url('/?view=sessions'), switches: true },
  { name: 'sw-student-credit', role: 'student', go: url('/?view=wallet'), switches: true },
  { name: 'sw-student-request-named', role: 'student', go: requestScreen('120'), switches: true, requestPrice: 'named' },
  { name: 'sw-student-request-tutor-price', role: 'student', go: requestScreen(), switches: true, requestPrice: 'tutor' },
  { name: 'sw-student-request-tutor-price-only', role: 'student', go: requestScreen(), switches: true, requestPrice: 'tutor-only' },
  { name: 'sw-student-request-more-open', role: 'student', go: async (page) => { await requestScreen()(page); await page.getByRole('button', { name: 'More', exact: true }).click(); await page.waitForTimeout(300); }, switches: true, requestPrice: 'tutor' },
  { name: 'req-format-chip', role: 'student', go: requestScreen(undefined, false), switches: true },
  { name: 'req-level-chosen', role: 'student', go: requestScreen(), switches: true },
];
