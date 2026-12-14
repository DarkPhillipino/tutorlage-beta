import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { test, expect } from './fixtures';

// STARTUP POSITIONING, RELEASE 1 (PM lines 182 to 184; plan sections 5.1, 5.2, 5.3, 5.5, 5.6 and 6, stages A and B). Hermetic: every database answer is made here.
//
// THE TUTOR SIGN-UP IS FROZEN while experiment E01 runs (plan C1). The family and student line on the "Check your email" screen must leave the tutor branch
// byte-identical, so the tutor's sign-up page and its "Check your email" card are compared with a copy recorded on the base `cafed72`, BEFORE any change of
// this work (tests/browser/snapshots/tutor-signup-cafed72.json). Only two things are normalised: the resend countdown (it moves every second) and dates
// (the date-of-birth limits follow today's date). To record it again on a new base: STARTUP_RECORD_TUTOR_SNAPSHOT=1 and the chromium project only.

const SNAPSHOT_FILE = 'tests/browser/snapshots/tutor-signup-cafed72.json';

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
      writeFileSync(SNAPSHOT_FILE, `${JSON.stringify({ base: 'cafed72', form, checkEmail }, null, 2)}\n`);
      return;
    }
    const before = JSON.parse(readFileSync(SNAPSHOT_FILE, 'utf8')) as { form: string; checkEmail: string };
    expect(form, 'the tutor sign-up form').toBe(before.form);
    expect(checkEmail, 'the tutor "Check your email" card').toBe(before.checkEmail);
  });
});
