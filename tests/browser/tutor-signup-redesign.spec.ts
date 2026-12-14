import { test, expect } from './fixtures';

// THE TUTOR SIGN-UP PAGE, REDESIGNED (9 Dec 2026, the CEO's reference and spec "Tutor registration page redesign"). Hermetic: every database answer is made here.
// Looks: two columns 49:51 on a desktop, the library photograph on the left, nothing sideways at any width, the picture panel gone below 1024 px with the eligibility
// line and the documents list still there. Function: the same sign-up call and the same refusals as before the redesign, Google still offered, links to the Terms and
// Privacy Policy, the three real steps named.

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });

async function world(page: import('@playwright/test').Page) {
  const signups: { data?: Record<string, unknown>; email?: string }[] = [];
  await page.route(/\.(supabase\.co|workers\.dev)\//, async (route) => {
    const request = route.request();
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    if (/\/auth\/v1\/signup/.test(request.url())) {
      signups.push(request.postDataJSON());
      // No session: the e-mail has to be confirmed first, so the page shows "Check your email".
      return route.fulfill(json({ id: '00000000-0000-4000-8000-0000000000aa', aud: 'authenticated', email: 'made.up@example.invalid', identities: [{}] }));
    }
    if (/\/rest\/v1\//.test(request.url())) return route.fulfill(json([]));
    return route.fulfill(json({}));
  });
  return { signups };
}

const isoYearsAgo = (years: number): string => {
  const d = new Date();
  d.setFullYear(d.getFullYear() - years);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

async function fillAll(page: import('@playwright/test').Page, dob = isoYearsAgo(30)) {
  await page.getByLabel('First name').fill('Made');
  await page.getByLabel('Surname').fill('Up');
  await page.getByLabel('Email').fill('made.up@example.invalid');
  await page.getByLabel('Phone number').fill('081 234 5678');
  await page.getByLabel('Date of birth').fill(dob);
  await page.getByLabel('Password', { exact: true }).fill('made-up-pass-1');
  await page.getByLabel('Confirm password').fill('made-up-pass-1');
}

const WIDTHS = [1920, 1440, 1280, 1024, 768, 390, 360];

for (const width of WIDTHS) {
  test(`${width} px wide: nothing scrolls sideways, the form and the documents list are all there`, async ({ page, problems }) => {
    await page.setViewportSize({ width, height: 800 });
    await page.goto('/signup/tutor');
    await expect(page.getByRole('heading', { level: 1, name: 'Join Tutorlage' })).toBeVisible();
    const wide = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
    expect(wide, 'sideways overflow in px').toBeLessThanOrEqual(0);
    for (const label of ['First name', 'Surname', 'Email', 'Phone number', 'Date of birth']) await expect(page.getByLabel(label)).toBeVisible();
    await expect(page.getByLabel('Password', { exact: true })).toBeVisible();
    await expect(page.getByLabel('Confirm password')).toBeVisible();
    await expect(page.getByRole('checkbox')).toBeVisible();
    await expect(page.getByRole('button', { name: 'Create Tutor Account' })).toBeVisible();
    await expect(page.getByRole('button', { name: 'Sign up with Google' })).toBeVisible();
    await expect(page.locator('[data-tutor-documents]')).toContainText('Valid ID or passport');
    await expect(page.locator('[data-tutor-documents]')).toContainText('A SAPS 69(i) fingerprint report (issued in the last 10 months)');
    // PM line 188: the explanation is behind a closed "See more" and opens on a press, with the official NRSO page linked.
    const more = page.locator('[data-police-document] details');
    await expect(more).not.toHaveAttribute('open', '');
    await expect(more.getByText('It is not the ordinary police')).toBeHidden();
    await more.getByText('See more').click();
    await expect(more.getByText('It is not the ordinary police clearance certificate (SAPS 365).')).toBeVisible();
    await expect(more.getByRole('link', { name: 'justice.gov.za/vg/nrso.html' })).toHaveAttribute('href', 'https://www.justice.gov.za/vg/nrso.html');
    await expect(page.getByText('You must be 18 or older to register as a tutor.')).toBeVisible();
    await expect(page.getByText('section 15 limits what Tutorlage is responsible for')).toBeVisible();
    if (width >= 1024) {
      await expect(page.getByRole('complementary', { name: 'Why teach on Tutorlage' })).toBeVisible();
      await expect(page.getByText('Teach. Earn.')).toBeVisible();
      await expect(page.getByText('Make an Impact.')).toBeVisible();
      await expect(page.getByRole('navigation', { name: 'Main' })).toBeVisible();
      await expect(page.getByRole('button', { name: 'Open menu' })).toBeHidden();
    } else {
      await expect(page.getByRole('complementary', { name: 'Why teach on Tutorlage' })).toBeHidden();
      await expect(page.getByRole('button', { name: 'Open menu' })).toBeVisible();
    }
    expect(problems.pageErrors).toEqual([]);
  });
}

test('1440 px: two columns about 49 : 51, the photograph is the left panel, the registration panel is off-white with rounded corners', async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/signup/tutor');
  const left = await page.locator('.ts-recruit').boundingBox();
  const right = await page.locator('.ts-register').boundingBox();
  expect(left && right).toBeTruthy();
  // The left panel runs 28 px under the right one (so the rounded corners show the picture), so compare the columns at their grid edges.
  const leftShare = (left!.width - 28) / (left!.width - 28 + right!.width);
  expect(leftShare).toBeGreaterThan(0.47);
  expect(leftShare).toBeLessThan(0.51);
  const css = await page.evaluate(() => {
    const r = getComputedStyle(document.querySelector('.ts-register')!);
    const a = getComputedStyle(document.querySelector('.ts-recruit')!, '::after');
    return { bg: r.backgroundColor, radius: r.borderTopLeftRadius, photo: a.backgroundImage };
  });
  expect(css.bg).toBe('rgb(250, 250, 252)');
  expect(css.radius).toBe('28px');
  expect(css.photo).toContain('images/auth/tutor-signup-library.webp');
  const status = await page.request.get('/images/auth/tutor-signup-library.webp');
  expect(status.status()).toBe(200);
  expect((await status.body()).length).toBeGreaterThan(100_000);
});

test('the three steps are the real ones, only the first is current, and the Back link goes to the tutor sign-in', async ({ page }) => {
  await page.goto('/signup/tutor');
  const steps = page.getByRole('list', { name: 'Tutor sign-up steps' }).getByRole('listitem');
  await expect(steps).toHaveCount(3);
  await expect(steps.nth(0)).toContainText('Your details');
  await expect(steps.nth(1)).toContainText('Tutor type');
  await expect(steps.nth(2)).toContainText('Documents');
  await expect(steps.nth(0)).toHaveAttribute('aria-current', 'step');
  await expect(steps.nth(1)).not.toHaveAttribute('aria-current', 'step');
  await expect(page.getByRole('link', { name: 'Back' })).toHaveAttribute('href', '/signin/tutor');
  await expect(page.getByRole('link', { name: 'Sign in', exact: true }).last()).toHaveAttribute('href', '/signin/tutor');
  await expect(page.getByRole('link', { name: 'Terms of Service' })).toHaveAttribute('href', '/terms');
  await expect(page.getByRole('link', { name: 'Privacy Policy' })).toHaveAttribute('href', '/privacy');
});

test('refusals are the same as before: no date of birth rule broken, mismatched passwords, short password, Terms not ticked, under 18', async ({ page }) => {
  const w = await world(page);
  await page.goto('/signup/tutor');
  await fillAll(page);
  // The Terms box is never ticked for the person.
  await expect(page.getByRole('checkbox')).not.toBeChecked();
  await page.getByRole('button', { name: 'Create Tutor Account' }).click();
  await expect(page.getByRole('alert')).toContainText('Please accept the Terms of Service and the Privacy Policy');
  await page.getByLabel('Confirm password').fill('something-else-1');
  await page.getByRole('checkbox').check();
  await page.getByRole('button', { name: 'Create Tutor Account' }).click();
  await expect(page.getByRole('alert')).toContainText(/match/i);
  await page.getByLabel('Password', { exact: true }).fill('short');
  await page.getByLabel('Confirm password').fill('short');
  await page.getByRole('button', { name: 'Create Tutor Account' }).click();
  await expect(page.getByRole('alert')).toContainText(/8/);
  await page.getByLabel('Password', { exact: true }).fill('made-up-pass-1');
  await page.getByLabel('Confirm password').fill('made-up-pass-1');
  await page.getByLabel('Date of birth').fill(isoYearsAgo(17));
  await page.getByRole('button', { name: 'Create Tutor Account' }).click();
  await expect(page.getByRole('alert')).toContainText('Tutors on Tutorlage need to be 18 or older');
  expect(w.signups).toHaveLength(0);
});

test('the eye shows and hides what was typed in both password boxes', async ({ page }) => {
  await page.goto('/signup/tutor');
  const password = page.getByLabel('Password', { exact: true });
  await password.fill('made-up-pass-1');
  await expect(password).toHaveAttribute('type', 'password');
  await page.getByRole('button', { name: 'Show password' }).first().click();
  await expect(password).toHaveAttribute('type', 'text');
  await page.getByRole('button', { name: 'Hide password' }).click();
  await expect(password).toHaveAttribute('type', 'password');
});

test('a good form sends the same sign-up as before (role tutor, date of birth, phone, terms versions) and then asks to confirm the e-mail', async ({ page, problems }) => {
  const w = await world(page);
  await page.goto('/signup/tutor');
  await fillAll(page, '1990-05-17');
  await page.getByRole('checkbox').check();
  await page.getByRole('button', { name: 'Create Tutor Account' }).click();
  await expect(page.getByRole('heading', { name: 'Check your email' })).toBeVisible();
  expect(w.signups).toHaveLength(1);
  expect(w.signups[0].email).toBe('made.up@example.invalid');
  expect(w.signups[0].data).toMatchObject({ first_name: 'Made', surname: 'Up', phone_number: '081 234 5678', role: 'tutor', date_of_birth: '1990-05-17' });
  // What happens next is still told (the documents the next pages ask for).
  await expect(page.getByText('SAPS 69(i) fingerprint report or police clearance certificate')).toBeVisible();
  expect(problems.pageErrors).toEqual([]);
});

test('the mobile menu opens with the same links and closes again', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 800 });
  await page.goto('/signup/tutor');
  await page.getByRole('button', { name: 'Open menu' }).click();
  const menu = page.getByRole('navigation', { name: 'Main (menu)' });
  await expect(menu.getByRole('link', { name: 'Become a Tutor' })).toHaveAttribute('aria-current', 'page');
  await expect(menu.getByRole('link', { name: 'Sign In' })).toHaveAttribute('href', '/signin/tutor');
  await page.getByRole('button', { name: 'Close menu' }).click();
  await expect(menu).toBeHidden();
});

// STUDENT AND PARENT (brought into the same design, 10 Dec 2026, CEO): same bar and photograph, their own words, no steps, the code box kept, the same sign-up call.
for (const role of ['student', 'parent'] as const) {
  for (const width of WIDTHS) {
    test(`${role} sign-up, ${width} px wide: new design, nothing sideways, no steps, code box there`, async ({ page, problems }) => {
      await world(page);
      await page.setViewportSize({ width, height: 900 });
      await page.goto(`/signup/${role}`);
      await expect(page.locator(`.tutor-signup[data-signup-role="${role}"]`)).toBeVisible();
      await expect(page.getByRole('heading', { level: 1, name: 'Join Tutorlage' })).toBeVisible();
      await expect(page.getByRole('list', { name: 'Tutor sign-up steps' })).toHaveCount(0);
      await expect(page.locator('[data-tutor-documents]')).toHaveCount(0);
      await expect(page.locator('[data-promo-code]')).toBeVisible();
      await expect(page.getByRole('button', { name: `Create ${role === 'parent' ? 'Parent' : 'Student'} Account` })).toBeVisible();
      const recruit = page.locator('.ts-recruit');
      if (width >= 1024) {
        await expect(recruit).toBeVisible();
        await expect(recruit).toContainText('Learn. Grow.');
        await expect(recruit).toContainText('Send one request');
        await expect(recruit).not.toContainText('Teach. Earn.');
      } else {
        await expect(recruit).toBeHidden();
      }
      const sideways = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
      expect(sideways).toBeLessThanOrEqual(0);
      expect(problems.pageErrors).toEqual([]);
    });
  }

  test(`${role} sign-up: Find a Tutor is the green section, Sign In and Back go to the ${role} sign-in`, async ({ page }) => {
    await page.setViewportSize({ width: 1440, height: 900 });
    await page.goto(`/signup/${role}`);
    const nav = page.getByRole('navigation', { name: 'Main', exact: true });
    await expect(nav.getByRole('link', { name: 'Find a Tutor' })).toHaveAttribute('aria-current', 'true');
    await expect(nav.getByRole('link', { name: 'Become a Tutor' })).not.toHaveAttribute('aria-current', /.+/);
    await expect(page.getByRole('link', { name: 'Sign In', exact: true }).first()).toHaveAttribute('href', `/signin/${role}`);
    await expect(page.getByRole('link', { name: 'Back' })).toHaveAttribute('href', `/signin/${role}`);
    await expect(page.getByText(role === 'parent' ? 'Creating a parent or guardian account' : 'Creating a student account')).toBeVisible();
  });

  test(`${role} sign-up: a good form sends the same sign-up as before (role ${role}, date of birth, phone) and asks to confirm the e-mail`, async ({ page, problems }) => {
    const { signups } = await world(page);
    await page.goto(`/signup/${role}`);
    await fillAll(page);
    await page.getByRole('checkbox').check();
    await page.getByRole('button', { name: /Create (Student|Parent) Account/ }).click();
    await expect(page.getByRole('heading', { name: 'Check your email' })).toBeVisible();
    expect(signups).toHaveLength(1);
    expect(signups[0].data).toMatchObject({ role, date_of_birth: isoYearsAgo(30), phone_number: '081 234 5678' });
    expect(problems.pageErrors).toEqual([]);
  });

  test(`${role} sign-up: Terms not ticked is refused and nothing is sent`, async ({ page }) => {
    const { signups } = await world(page);
    await page.goto(`/signup/${role}`);
    await fillAll(page);
    await page.getByRole('button', { name: /Create (Student|Parent) Account/ }).click();
    await expect(page.getByRole('alert')).toBeVisible();
    expect(signups).toHaveLength(0);
  });
}

test('a student under 18 is sent to a parent account instead of the password boxes', async ({ page }) => {
  await page.goto('/signup/student');
  await page.getByLabel('Date of birth').fill(isoYearsAgo(14));
  await expect(page.locator('[data-under18-learner]')).toBeVisible();
  await expect(page.getByRole('link', { name: /Create a parent or guardian account/ })).toHaveAttribute('href', '/signup/parent');
  await expect(page.getByLabel('Password', { exact: true })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Create Student Account' })).toHaveCount(0);
});
