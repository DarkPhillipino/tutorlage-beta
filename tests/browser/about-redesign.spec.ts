import type { Page } from '@playwright/test';
import { test, expect } from './fixtures';

// The About page redesign (CEO's spec "About page redesign", 10 Dec 2026): hero photograph with a CSS fade, navy founder section, two audience cards,
// four numbered steps (across from 768 px, down the page below), the safety and support panel, a closing call to action, the navy top bar and the footer.
const SIZES = [
  { width: 1920, height: 1080 }, { width: 1648, height: 928 }, { width: 1440, height: 900 }, { width: 1366, height: 768 }, { width: 1280, height: 720 },
  { width: 1280, height: 585 }, { width: 1024, height: 768 }, { width: 768, height: 1024 }, { width: 430, height: 932 }, { width: 390, height: 844 },
  { width: 360, height: 800 }, { width: 320, height: 568 },
];
const sideways = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
const box = async (page: Page, selector: string) => (await page.locator(selector).first().boundingBox())!;

test('the About page: sections in order, photograph loaded, no sideways scroll, cards and steps laid out for each width', async ({ page, problems }) => {
  for (const size of SIZES) {
    await page.setViewportSize(size);
    await page.goto('/about');
    await expect(page.getByRole('heading', { level: 1, name: 'Connecting learners with the right tutors' })).toBeVisible();
    const titles = await page.locator('.about-page h2').allTextContents();
    expect(titles.map((t) => t.trim())).toEqual(['Why Tutorlage exists', 'Who we serve', 'How it works', 'Safety and support', 'Where we are today', 'Help shape Tutorlage', 'Learning without limits']);
    await expect.poll(() => page.locator('.about-hero__image img').evaluate((i) => (i as HTMLImageElement).naturalWidth)).toBeGreaterThan(0);
    expect(await sideways(page), `no sideways scroll at ${size.width}`).toBeLessThanOrEqual(0);

    const [learners, tutors] = [await box(page, '[data-audience="learners"]'), await box(page, '[data-audience="tutors"]')];
    const steps = await page.locator('.about-step').evaluateAll((all) => all.map((s) => s.getBoundingClientRect().top));
    const hero = await box(page, '.about-hero');
    const photo = await box(page, '.about-hero__image');
    const text = await box(page, '.about-hero__text');
    if (size.width >= 768) {
      expect(Math.abs(learners.y - tutors.y), `cards side by side at ${size.width}`).toBeLessThanOrEqual(1);
      expect(Math.abs(learners.height - tutors.height), `cards the same height at ${size.width}`).toBeLessThanOrEqual(1);
      expect(Math.max(...steps) - Math.min(...steps), `steps across at ${size.width}`).toBeLessThanOrEqual(1);
      expect(photo.x + photo.width, 'the photograph runs to the right edge').toBeGreaterThanOrEqual(size.width - 1);
      expect(hero.height).toBeGreaterThanOrEqual(390);
    } else {
      expect(tutors.y, `cards stacked at ${size.width}`).toBeGreaterThan(learners.y + learners.height);
      expect(steps[3], `steps down the page at ${size.width}`).toBeGreaterThan(steps[0] + 100);
      expect(text.y, `the photograph is above the words at ${size.width}`).toBeGreaterThanOrEqual(photo.y + photo.height - 1);
    }
  }
  expect([...problems.pageErrors, ...problems.cspViolations]).toEqual([]);
});

test('the About page: every button and contact link goes somewhere real', async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/about');
  const hero = page.locator('.about-hero');
  await expect(hero.getByRole('link', { name: 'Find a Tutor' })).toHaveAttribute('href', '/');
  await expect(hero.getByRole('link', { name: /Become a Tutor|founding tutors list/ })).toHaveAttribute('href', /^\/(signup\/tutor|teach)$/);
  await expect(page.locator('.about-cta').getByRole('link', { name: 'Get Started' })).toHaveAttribute('href', '/login');
  await expect(page.locator('.about-shape-section').getByRole('link', { name: 'Help shape Tutorlage' })).toHaveAttribute('href', '/support');
  await expect(page.getByRole('link', { name: 'safety@tutorlage.com' })).toHaveAttribute('href', 'mailto:safety@tutorlage.com');
  await expect(page.getByRole('link', { name: 'support@tutorlage.com' }).first()).toHaveAttribute('href', 'mailto:support@tutorlage.com');
  await expect(page.locator('.about-safety').getByRole('link', { name: '+27 76 388 5333' })).toHaveAttribute('href', 'tel:+27763885333');
  // The top bar marks About as the page you are on, and the site footer closes the page.
  await expect(page.locator('header').getByRole('link', { name: 'About' })).toHaveAttribute('aria-current', 'page');
  await expect(page.locator('footer')).toContainText('Registration number');
});

test('the About page on a phone: the menu button opens and closes the links', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto('/about');
  await expect(page.locator('header nav[aria-label="Main"]')).toBeHidden();
  await page.getByRole('button', { name: 'Open menu' }).click();
  const menu = page.locator('#ab-mobile-menu');
  await expect(menu.getByRole('link', { name: 'Find a Tutor' })).toBeVisible();
  await expect(menu.getByRole('link', { name: 'Sign in' })).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(menu).toHaveCount(0);
  const heights = await page.locator('.about-hero__actions > *').evaluateAll((all) => all.map((b) => b.getBoundingClientRect().height));
  for (const h of heights) expect(h).toBeGreaterThanOrEqual(48);
});
