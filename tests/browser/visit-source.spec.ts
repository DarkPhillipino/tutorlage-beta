import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake } from './fixtures';

// WHERE PEOPLE COME FROM (PM line 118), in a real browser on a finished build, with a database answered by this file: the first source is kept, one
// visit and one sign-up page open are counted per day, a signed-in person is not counted but their account gets the source once, ?nocount=1 counts nothing.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
type Call = { fn: string; body: Record<string, unknown> };

async function watch(page: Page): Promise<Call[]> {
  const calls: Call[] = [];
  // The counter ignores robots; a test browser says it is one.
  await page.addInitScript(() => Object.defineProperty(Navigator.prototype, 'webdriver', { get: () => false }));
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const request = route.request();
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const fn = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(request.url())?.[1];
    if (fn === 'log_visit' || fn === 'record_my_source') {
      calls.push({ fn, body: JSON.parse(request.postData() ?? '{}') as Record<string, unknown> });
      return route.fulfill({ status: 204, headers: CORS, body: '' });
    }
    // A signed-in person has a profile (without one the app signs them out).
    if (/\/rest\/v1\/profiles\?/.test(request.url())) return route.fulfill({ status: 200, contentType: 'application/json', headers: CORS, body: JSON.stringify([{ id: '00000000-0000-4000-8000-000000000001', full_name: 'Browser Test', role: 'student', avatar_url: null }]) });
    return route.fallback();     // everything else is answered by the shared fixtures
  });
  return calls;
}
const visits = (calls: Call[]) => calls.filter((c) => c.fn === 'log_visit').map((c) => `${c.body.p_event} ${c.body.p_source} ${c.body.p_tag} ${c.body.p_page}`);

test('the faculty link: counted once, the first source stays, and the sign-up page open is counted under it', async ({ page, problems }) => {
  const calls = await watch(page);
  await page.goto('/teach?src=f1');
  await expect.poll(() => visits(calls), { timeout: 15_000 }).toEqual(['visit tag f1 teach']);
  await page.goto('/about');
  await page.goto('/signup/tutor');
  await expect.poll(() => visits(calls), { timeout: 15_000 }).toEqual(['visit tag f1 teach', 'signup_open tag f1 teach']);
  const ids = new Set(calls.map((c) => c.body.p_visitor));
  expect(ids.size).toBe(1);
  expect(String([...ids][0])).toMatch(/^[0-9a-f-]{36}$/);
  expect(await page.context().cookies()).toEqual([]);
  expect(problems.pageErrors.filter((e) => !/due to access control checks/.test(e))).toEqual([]);
  expect(problems.cspViolations).toEqual([]);
});

test('from a Google search: only the word "google" is sent, never the address', async ({ page }) => {
  const calls = await watch(page);
  await page.goto('/', { referer: 'https://www.google.co.za/' });
  await expect.poll(() => visits(calls), { timeout: 15_000 }).toEqual(['visit google null home']);
  expect(JSON.stringify(calls)).not.toContain('google.co.za');
});

test('a tutor page counts under the tutor code', async ({ page }) => {
  const calls = await watch(page);
  await page.goto('/t/TESSA');
  await expect.poll(() => visits(calls)[0], { timeout: 15_000 }).toBe('visit tutor tessa tutor');
});

test('?nocount=1 counts nothing, then or later', async ({ page }) => {
  const calls = await watch(page);
  await page.goto('/?nocount=1');
  await expect(page.getByRole('heading').first()).toBeVisible({ timeout: 15_000 });
  await page.goto('/about');
  await expect(page.getByRole('heading').first()).toBeVisible({ timeout: 15_000 });
  await page.waitForTimeout(800);
  expect(calls).toEqual([]);
});

// The shared made-up sign-in, with the day the account was made.
async function signInMade(page: Page, daysAgo: number): Promise<void> {
  await signInFake(page);
  await page.addInitScript((made) => {
    for (const key of Object.keys(localStorage)) {
      if (!/^sb-.+-auth-token$/.test(key)) continue;
      const s = JSON.parse(localStorage.getItem(key)!) as { user: Record<string, unknown> };
      s.user.created_at = made;
      localStorage.setItem(key, JSON.stringify(s));
    }
  }, new Date(Date.now() - daysAgo * 86_400_000).toISOString());
}

test('an account made long ago sends nothing at all', async ({ page }) => {
  await signInMade(page, 40);
  const calls = await watch(page);
  await page.goto('/about');
  await expect(page.getByRole('heading').first()).toBeVisible({ timeout: 15_000 });
  await page.waitForTimeout(1200);
  expect(calls).toEqual([]);
});

test('a signed-in person is not counted as a visitor; a new account gets the source once', async ({ page }) => {
  await signInMade(page, 1);
  const calls = await watch(page);
  await page.goto('/about');
  await expect.poll(() => calls.map((c) => c.fn), { timeout: 15_000 }).toEqual(['record_my_source']);
  await page.goto('/privacy');
  await expect(page.getByRole('heading').first()).toBeVisible({ timeout: 15_000 });
  await page.waitForTimeout(800);
  expect(calls.map((c) => c.fn)).toEqual(['record_my_source']);
});
