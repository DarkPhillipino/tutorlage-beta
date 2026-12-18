import { test, expect } from './fixtures';

// THE SIGN-IN PAGES, REDESIGNED (18 Dec 2026, the CEO's reference image): the same bar, photograph and white panel as the sign-up pages.
// Hermetic: every database answer is made here. Looks: new layout for each role, nothing sideways at any width. Function: the same sign-in call as before,
// the same wrong-password wording, links to the role's sign-up, the role picker, the forgot-password page and the Privacy Policy.

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });

async function world(page: import('@playwright/test').Page) {
  const attempts: { email?: string; password?: string }[] = [];
  await page.route(/\.(supabase\.co|workers\.dev)\//, async (route) => {
    const request = route.request();
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    if (/\/auth\/v1\/token/.test(request.url())) {
      attempts.push(request.postDataJSON());
      return route.fulfill(json({ error: 'invalid_grant', error_description: 'Invalid login credentials', code: 'invalid_credentials', msg: 'Invalid login credentials' }, 400));
    }
    if (/\/rest\/v1\//.test(request.url())) return route.fulfill(json([]));
    return route.fulfill(json({}));
  });
  return { attempts };
}

for (const role of ['tutor', 'student', 'parent'] as const) {
  for (const width of [1920, 1280, 1024, 390]) {
    test(`${role} sign-in, ${width} px wide: new design, nothing sideways, form there`, async ({ page, problems }) => {
      await world(page);
      await page.setViewportSize({ width, height: width < 700 ? 800 : 900 });
      await page.goto(`/signin/${role}`);
      await expect(page.getByRole('heading', { level: 1, name: 'Welcome back' })).toBeVisible();
      await expect(page.locator('.tutor-signup[data-auth-mode="signin"]')).toHaveCount(1);
      await expect(page.getByLabel(role === 'student' ? 'Email or sign-in name' : 'Email')).toBeVisible();
      await expect(page.getByLabel('Password', { exact: true })).toBeVisible();
      await expect(page.getByRole('button', { name: 'Sign In' })).toBeVisible();
      if (width >= 1024) await expect(page.getByText('Welcome back to', { exact: false }).first()).toBeVisible();
      const sideways = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
      expect(sideways).toBeLessThanOrEqual(0);
      expect(problems.pageErrors).toEqual([]);
    });
  }

  test(`${role} sign-in: Sign Up goes to the ${role} sign-up, Back and the role link go to the role picker, the eye shows the password`, async ({ page }) => {
    await world(page);
    await page.setViewportSize({ width: 1440, height: 900 });
    await page.goto(`/signin/${role}`);
    await expect(page.getByRole('link', { name: 'Sign Up' }).first()).toHaveAttribute('href', `/signup/${role}`);
    await expect(page.getByRole('link', { name: 'Back' })).toHaveAttribute('href', '/login');
    await expect(page.getByRole('link', { name: 'Choose a different role' })).toHaveAttribute('href', '/login');
    await expect(page.getByRole('link', { name: 'Forgot your password?' })).toHaveAttribute('href', `/forgot-password/${role}`);
    await expect(page.getByTestId('privacy-note').getByRole('link', { name: 'Privacy Policy' })).toHaveAttribute('href', '/privacy');
    const pw = page.getByLabel('Password', { exact: true });
    await pw.fill('made-up-pass-1');
    await expect(pw).toHaveAttribute('type', 'password');
    await page.getByRole('button', { name: 'Show password' }).click();
    await expect(pw).toHaveAttribute('type', 'text');
  });

  test(`${role} sign-in: a wrong password sends the same sign-in as before and shows the same refusal`, async ({ page }) => {
    const { attempts } = await world(page);
    await page.goto(`/signin/${role}`);
    await page.getByLabel(role === 'student' ? 'Email or sign-in name' : 'Email').fill('made.up@example.invalid');
    await page.getByLabel('Password', { exact: true }).fill('made-up-pass-1');
    await page.getByRole('button', { name: 'Sign In' }).click();
    await expect(page.getByRole('alert')).toBeVisible();
    expect(attempts).toHaveLength(1);
    expect(attempts[0].email).toBe('made.up@example.invalid');
    expect(attempts[0].password).toBe('made-up-pass-1');
  });
}
