import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { test, expect } from './fixtures';
import { walkWorld } from './walk-world';
import { UPDATES } from '../../src/content/updates';

// STARTUP POSITIONING, RELEASE 1 (PM lines 182 to 184; plan sections 5.1, 5.2, 5.3, 5.5, 5.6 and 6, stages A and B). Hermetic: every database answer is made here.
//
// THE TUTOR SIGN-UP IS FROZEN while experiment E01 runs (plan C1). The family and student line on the "Check your email" screen must leave the tutor branch
// byte-identical, so the tutor's sign-up page and its "Check your email" card are compared with a copy recorded from a build of the base `b641772`
// (origin/main of 14 Dec 2026, with the SAPS 69(i) wording) WITHOUT any change of this work (tests/browser/snapshots/tutor-signup-b641772.json). Only two
// things are normalised: the resend countdown (it moves every second) and dates (the date-of-birth limits follow today's date). When the base's tutor sign-up
// changes by another release, record it again from a build of that base: STARTUP_RECORD_TUTOR_SNAPSHOT=1, chromium project only.

const SNAPSHOT_FILE = 'tests/browser/snapshots/tutor-signup-b641772.json';

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });

// The sign-up call answers with no session, so the page asks the person to confirm the e-mail ("Check your email").
async function signupWorld(page: import('@playwright/test').Page) {
  await page.route(/\.(supabase\.co|workers\.dev)\//, async (route) => {
    const request = route.request();
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    if (/\/auth\/v1\/signup/.test(request.url())) {
      return route.fulfill(json({ id: '00000000-0000-4000-8000-0000000000aa', aud: 'authenticated', email: 'made.up@example.invalid', identities: [{}] }));
    }
    if (/\/rest\/v1\//.test(request.url())) return route.fulfill(json([]));
    return route.fulfill(json({}));
  });
}

const isoYearsAgo = (years: number): string => {
  const d = new Date();
  d.setFullYear(d.getFullYear() - years);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

async function signUp(page: import('@playwright/test').Page, role: 'tutor' | 'parent' | 'student') {
  await page.goto(`/signup/${role}`);
  await page.getByLabel('First name').fill('Made');
  await page.getByLabel('Surname').fill('Up');
  await page.getByLabel('Email').fill('made.up@example.invalid');
  await page.getByLabel('Phone number').fill('081 234 5678');
  await page.getByLabel('Date of birth').fill(isoYearsAgo(30));
  await page.getByLabel('Password', { exact: true }).fill('made-up-pass-1');
  await page.getByLabel('Confirm password').fill('made-up-pass-1');
  await page.getByRole('checkbox').first().check();
  await page.getByRole('button', { name: /^Create (Tutor|Parent|Student) Account$/ }).click();
  await expect(page.getByRole('heading', { name: 'Check your email' })).toBeVisible();
}

const normalise = (html: string) =>
  html
    .replace(/Send it again in \d+s/g, 'Send it again in Ns')
    .replace(/\d{4}-\d{2}-\d{2}/g, 'DATE');

const rootHtml = (page: import('@playwright/test').Page) => page.evaluate(() => document.getElementById('root')?.innerHTML ?? '');

test.describe('the tutor sign-up is unchanged (E01 freeze)', () => {
  test.skip(({ browserName }) => browserName !== 'chromium', 'one browser is enough for a markup comparison');

  test('the tutor sign-up page and its "Check your email" card are byte-identical to the base', async ({ page, isMobile }) => {
    test.skip(isMobile, 'desktop chromium only');
    await page.setViewportSize({ width: 1280, height: 800 });
    await signupWorld(page);
    await page.goto('/signup/tutor');
    await expect(page.getByRole('heading', { level: 1, name: 'Join Tutorlage' })).toBeVisible();
    const form = normalise(await rootHtml(page));
    await signUp(page, 'tutor');
    const checkEmail = normalise(await rootHtml(page));

    if (process.env.STARTUP_RECORD_TUTOR_SNAPSHOT) {
      mkdirSync('tests/browser/snapshots', { recursive: true });
      writeFileSync(SNAPSHOT_FILE, `${JSON.stringify({ base: 'b641772', form, checkEmail }, null, 2)}\n`);
      return;
    }
    const before = JSON.parse(readFileSync(SNAPSHOT_FILE, 'utf8')) as { form: string; checkEmail: string };
    expect(form, 'the tutor sign-up form').toBe(before.form);
    expect(checkEmail, 'the tutor "Check your email" card').toBe(before.checkEmail);
  });
});

// ---- what release 1 adds ----

const HEADLINE = 'Send one request. A tutor who fits accepts it.';
const DESCRIPTION = 'Tutorlage is an independent South African tutoring platform, founded in 2026.';
const WELCOME = "Welcome to Tutorlage, a growing South African platform. We'd love to hear how your first lesson goes.";
const WIDTHS: [number, number][] = [[320, 568], [375, 812], [390, 844], [430, 932], [768, 1024], [1024, 768], [1280, 585], [1366, 768], [1440, 900], [1920, 1080]];

type Page = import('@playwright/test').Page;
const sideways = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);

test.describe('the start page still leads with the service', () => {
  for (const [width, height] of [[1280, 585], [375, 667], [1920, 1080]] as const) {
    test(`the headline and both buttons are in the first screen at ${width}x${height}, the startup line under them`, async ({ page }) => {
      await page.setViewportSize({ width, height });
      await page.goto('/');
      const main = page.locator('main');
      const headline = page.getByRole('heading', { level: 1, name: HEADLINE });
      const signIn = main.getByRole('link', { name: 'Sign in or join' }).first();
      const tutor = main.getByRole('link', { name: /Become a tutor|Join the founding tutors list/ }).first();
      for (const el of [headline, signIn, tutor]) {
        await expect(el).toBeVisible();
        const box = (await el.boundingBox())!;
        expect(box.y + box.height, 'inside the first screen').toBeLessThanOrEqual(height);
      }
      const line = page.locator('[data-startup-line]');
      await expect(line).toHaveText('An independent South African startup, built for South African learners.');
      expect((await line.boundingBox())!.y).toBeGreaterThan((await tutor.boundingBox())!.y);
    });
  }

  test('the navy band and the footer say who is behind Tutorlage', async ({ page }) => {
    await page.goto('/');
    const band = page.locator('[data-startup-section]');
    await expect(band.getByRole('heading', { level: 2, name: 'Built in South Africa, growing with you' })).toBeVisible();
    await expect(band).toHaveCSS('background-color', 'rgb(15, 23, 42)');
    await expect(page.locator('footer [data-company-description]')).toHaveText(DESCRIPTION);
  });
});

test.describe('no sideways scroll', () => {
  test('the start page, About, What\'s New and /support at every width', async ({ page }) => {
    test.setTimeout(90_000);
    for (const path of ['/', '/about', '/updates', '/support']) {
      await page.goto(path);
      await expect(page.locator('footer')).toBeVisible();
      for (const [width, height] of WIDTHS) {
        await page.setViewportSize({ width, height });
        expect(await sideways(page), `${path} at ${width}x${height}`).toBeLessThanOrEqual(0);
      }
    }
  });
});

test.describe('every new link works', () => {
  test('Our story, See what\'s new and both footers', async ({ page, problems }) => {
    await page.goto('/');
    await page.locator('[data-startup-section]').getByRole('link', { name: 'Our story' }).click();
    await expect(page).toHaveURL(/\/about$/);
    await expect(page.getByRole('heading', { level: 2, name: 'Where we are today' })).toBeVisible();
    await expect(page.locator('.about-today__row')).toHaveCount(3);
    await expect(page.locator('footer [data-company-description]')).toHaveText(DESCRIPTION);
    await page.getByRole('link', { name: "See what's new" }).click();
    await expect(page).toHaveURL(/\/updates$/);
    await expect(page.getByRole('heading', { level: 1, name: "What's New" })).toBeVisible();
    await page.locator('footer').getByRole('link', { name: 'About', exact: true }).click();
    await expect(page).toHaveURL(/\/about$/);
    await page.locator('footer').getByRole('link', { name: "What's New" }).click();
    await expect(page).toHaveURL(/\/updates$/);
    await page.goto('/');
    await page.locator('footer').getByRole('link', { name: "What's New" }).click();
    await expect(page).toHaveURL(/\/updates$/);
    expect(problems.pageErrors).toEqual([]);
  });

  test('/updates shows published entries only, and says so when there are none', async ({ page, problems }) => {
    await page.goto('/updates');
    await expect(page).toHaveTitle("What's New | Tutorlage");
    await expect(page.getByRole('heading', { level: 1, name: "What's New" })).toBeVisible();
    for (const entry of UPDATES) await expect(page.locator(`[data-update="${entry.id}"]`)).toHaveCount(entry.status === 'published' ? 1 : 0);
    await expect(page.locator('[data-updates-empty]')).toHaveCount(UPDATES.some((e) => e.status === 'published') ? 0 : 1);
    expect(problems.pageErrors).toEqual([]);
  });
});

test.describe('signed in', () => {
  for (const role of ['student', 'parent', 'tutor'] as const) {
    test(`a ${role} sees the description and What's New in the footer, and Where we are today on About`, async ({ page }) => {
      await page.setViewportSize({ width: 390, height: 844 });
      await walkWorld(page, role);
      await page.goto('/');
      await expect(page.locator('footer [data-company-description]')).toHaveText(DESCRIPTION);
      await expect(page.locator('footer').getByRole('link', { name: "What's New" })).toBeVisible();
      await page.getByRole('button', { name: 'About', exact: true }).click();
      await expect(page.getByRole('heading', { level: 2, name: 'Where we are today' })).toBeVisible();
      expect(await sideways(page)).toBeLessThanOrEqual(0);
      await page.getByRole('link', { name: "See what's new" }).click();
      await expect(page).toHaveURL(/\/updates$/);
      await expect(page.getByRole('heading', { level: 1, name: "What's New" })).toBeVisible();
      // The public top bar knows the person is signed in. Below 1024 px its buttons sit in the closed menu, so they are looked for in the page, not on screen.
      await expect(page.locator('.ab-nav__buttons a', { hasText: 'Open Tutorlage' })).toHaveCount(1);
    });
  }
});

test.describe('the welcome line after sign-up', () => {
  for (const role of ['parent', 'student'] as const) {
    test(`a ${role} is welcomed on "Check your email"`, async ({ page }) => {
      await signupWorld(page);
      await signUp(page, role);
      await expect(page.locator('[data-welcome-line]')).toHaveText(WELCOME);
    });
  }
  test('a tutor is not (the tutor screen is frozen)', async ({ page }) => {
    await signupWorld(page);
    await signUp(page, 'tutor');
    await expect(page.locator('[data-welcome-line]')).toHaveCount(0);
  });
});

