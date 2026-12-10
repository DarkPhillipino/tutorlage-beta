import AxeBuilder from '@axe-core/playwright';
import type { Page, Route } from '@playwright/test';
import { test, expect } from './fixtures';

// THE /teach EXPERIMENT AND THE RECRUITMENT COUNTS (CEO's recruitment conversion specification, 10 Dec 2026), in a real browser on a finished build,
// with every database call answered here. E01 runs since 11 Dec 2026: the control side must be the page as it was, the treatment side must change the
// supporting line only, the counts must carry no personal data and the side, a failing count must never stop a sign-up, and the refined design
// (seen only through a tester's preview) must work by keyboard and fit a 320 px phone.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
type Sent = Record<string, unknown>;

async function watch(page: Page, answer: 'ok' | 'error' | 'abort' = 'ok', preview?: 'control' | 'treatment' | 'combined'): Promise<Sent[]> {
  const sent: Sent[] = [];
  // The counts ignore robots; a test browser says it is one.
  await page.addInitScript(() => Object.defineProperty(Navigator.prototype, 'webdriver', { get: () => false }));
  if (preview) await page.addInitScript((p) => localStorage.setItem('tutorlage.teach.preview', p), preview);
  await page.route(/\.supabase\.co\/rest\/v1\/rpc\/log_recruitment_event/, async (route: Route) => {
    const request = route.request();
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    sent.push((JSON.parse(request.postData() ?? '{}') as { p_event: Sent }).p_event);
    if (answer === 'abort') return route.abort('failed');
    if (answer === 'error') return route.fulfill({ status: 500, contentType: 'application/json', headers: CORS, body: '{"message":"boom"}' });
    return route.fulfill({ status: 204, headers: CORS, body: '' });
  });
  return sent;
}
// Places this browser on one side of the running experiment, the way a kept placement is stored (teachExperiment.ts readAssignment).
async function placeOn(page: Page, side: 'control' | 'treatment') {
  await page.addInitScript((v) => localStorage.setItem('tutorlage.teach.assignment', JSON.stringify({ e: 'teach_copy_v1', v })), side);
}
const names = (sent: Sent[]) => sent.map((e) => String(e.event_name) + (e.step_id ? `:${String(e.step_id)}` : '') + (e.error_code ? `:${String(e.error_code)}` : ''));

test.describe('control side of E01', () => {
  test('the page is the original: same words, same link, same See more / See less', async ({ page, problems }) => {
    await watch(page);
    await placeOn(page, 'control');
    await page.goto('/teach?src=f1');
    await expect(page.getByRole('heading', { level: 1, name: 'Get paid to tutor' })).toBeVisible({ timeout: 15_000 });
    await expect(page.getByText('Paid, freelance tutoring on your own hours. Sign up now.')).toBeVisible();
    await expect(page.getByRole('link', { name: 'Sign up', exact: true })).toHaveAttribute('href', '/signup/tutor');
    const more = page.getByRole('button', { name: 'See more' });
    await expect(more).toHaveAttribute('aria-expanded', 'false');
    await expect(page.locator('.teach-page')).toHaveCount(0);
    await expect(page.getByText('Teach what you know')).toHaveCount(0);
    await more.click();
    await expect(page.getByRole('button', { name: 'See less' })).toHaveAttribute('aria-expanded', 'true');
    await expect(page.locator('#founding-more')).toBeVisible();
    expect(problems.pageErrors).toEqual([]);
  });

  test('counts: landing and exposure once, details, sign-up click, with the f1 tag and the control side; no personal data', async ({ page }) => {
    const sent = await watch(page);
    await placeOn(page, 'control');
    await page.goto('/teach?src=f1');
    await expect.poll(() => names(sent), { timeout: 15_000 }).toEqual(['teach_landing_view', 'teach_variant_exposed']);
    await page.getByRole('button', { name: 'See more' }).click();
    await page.getByRole('button', { name: 'See less' }).click();
    await expect.poll(() => names(sent)).toEqual(['teach_landing_view', 'teach_variant_exposed', 'teach_details_open', 'teach_details_close']);
    await page.getByRole('link', { name: 'Sign up', exact: true }).click();
    await expect(page).toHaveURL(/\/signup\/tutor$/);
    await expect.poll(() => names(sent), { timeout: 15_000 }).toEqual(expect.arrayContaining(['teach_signup_click', 'tutor_registration_view', 'tutor_registration_step_view:account_details']));
    for (const e of sent) {
      expect(e.campaign_tag).toBe('f1');
      expect(e.source_kind).toBe('tag');
      expect(e.experiment_id).toBe('teach_copy_v1');
      expect(e.variant_id).toBe('control');
      expect(String(e.visitor_id)).toMatch(/^[0-9a-f-]{36}$/);
    }
    expect(new Set(sent.map((e) => e.visitor_id)).size).toBe(1);
    expect(sent.filter((e) => e.event_name === 'teach_variant_exposed')).toHaveLength(1);
  });

  test('treatment side: only the supporting line changes, and the counts carry the treatment side', async ({ page, problems }) => {
    const sent = await watch(page);
    await placeOn(page, 'treatment');
    await page.goto('/teach?src=f1');
    await expect(page.getByText('Teach what you know, set your own hours and earn money on your terms.')).toBeVisible({ timeout: 15_000 });
    await expect(page.getByText('Paid, freelance tutoring on your own hours. Sign up now.')).toHaveCount(0);
    await expect(page.getByRole('heading', { level: 1, name: 'Get paid to tutor' })).toBeVisible();
    await expect(page.locator('.teach-page')).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Sign up', exact: true })).toHaveAttribute('href', '/signup/tutor');
    await expect.poll(() => names(sent), { timeout: 15_000 }).toEqual(['teach_landing_view', 'teach_variant_exposed']);
    for (const e of sent) {
      expect(e.experiment_id).toBe('teach_copy_v1');
      expect(e.variant_id).toBe('treatment');
    }
    expect(problems.pageErrors).toEqual([]);
  });

  test('a new visitor is placed on a side, the exposure names that side, and the side is kept on reload', async ({ page }) => {
    const sent = await watch(page);
    await page.goto('/teach?src=f1');
    await expect.poll(() => names(sent), { timeout: 15_000 }).toEqual(['teach_landing_view', 'teach_variant_exposed']);
    const kept = await page.evaluate(() => localStorage.getItem('tutorlage.teach.assignment'));
    expect(JSON.parse(kept ?? 'null')).toMatchObject({ e: 'teach_copy_v1' });
    const side = (JSON.parse(kept ?? '{}') as { v: string }).v;
    expect(['control', 'treatment']).toContain(side);
    expect(sent[1].variant_id).toBe(side);
    await page.reload();
    await expect(page.getByRole('heading', { level: 1, name: 'Get paid to tutor' })).toBeVisible({ timeout: 15_000 });
    expect(await page.evaluate(() => localStorage.getItem('tutorlage.teach.assignment'))).toBe(kept);
  });

  for (const answer of ['error', 'abort'] as const) {
    test(`the count service ${answer === 'error' ? 'answering 500' : 'unreachable'} never stops the way to the sign-up form`, async ({ page, problems }) => {
      const sent = await watch(page, answer);
      await page.goto('/teach?src=f1');
      await expect.poll(() => sent.length, { timeout: 15_000 }).toBeGreaterThan(0);
      await page.getByRole('link', { name: 'Sign up', exact: true }).click();
      await expect(page).toHaveURL(/\/signup\/tutor$/);
      await expect(page.getByRole('button', { name: /Create Tutor Account/ })).toBeVisible({ timeout: 15_000 });
      expect(problems.pageErrors).toEqual([]);
    });
  }

  test('?nocount=1 and a preview browser send nothing', async ({ page }) => {
    const sent = await watch(page, 'ok', 'combined');
    await page.goto('/teach?nocount=1');
    await expect(page.getByRole('heading', { level: 1 })).toBeVisible({ timeout: 15_000 });
    await page.getByRole('button', { name: 'How it works' }).click();
    await page.waitForTimeout(800);
    expect(sent).toEqual([]);
  });
});

test.describe('registration counts', () => {
  test('start once on the first box typed in; a password mismatch is counted as a code, never as what was typed', async ({ page }) => {
    const sent = await watch(page);
    await page.goto('/signup/tutor');
    await expect.poll(() => names(sent), { timeout: 15_000 }).toEqual(['tutor_registration_view', 'tutor_registration_step_view:account_details']);
    await page.getByLabel('First name').fill('Secretname');
    await page.getByLabel('Surname').fill('Hiddensurname');
    await page.getByLabel('Email').fill('private.person@example.invalid');
    await page.getByLabel('Phone number').fill('081 234 5678');
    await page.getByLabel('Date of birth').fill(`${new Date().getFullYear() - 30}-05-05`);
    await page.getByLabel('Password', { exact: true }).fill('Correct-Horse-1');
    await page.getByLabel('Confirm password').fill('Different-Horse-2');
    await page.getByRole('checkbox').check();
    await page.getByRole('button', { name: /Create Tutor Account/ }).click();
    await expect.poll(() => names(sent)).toEqual(['tutor_registration_view', 'tutor_registration_step_view:account_details', 'tutor_registration_start:account_details', 'tutor_registration_validation_error:account_details:password_mismatch']);
    const all = JSON.stringify(sent);
    for (const typed of ['Secretname', 'Hiddensurname', 'private.person', '081 234', 'Horse', String(new Date().getFullYear() - 30)]) expect(all).not.toContain(typed);
  });
});

test.describe('previews (what a placed visitor would see)', () => {
  test('treatment E01: only the supporting line changes, the layout stays', async ({ page }) => {
    await watch(page, 'ok', 'treatment');
    await page.goto('/teach');
    await expect(page.getByText('Teach what you know, set your own hours and earn money on your terms.')).toBeVisible({ timeout: 15_000 });
    await expect(page.getByText('Paid, freelance tutoring on your own hours. Sign up now.')).toHaveCount(0);
    await expect(page.locator('.teach-page')).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Sign up', exact: true })).toHaveAttribute('href', '/signup/tutor');
    await expect(page.getByRole('button', { name: 'See more' })).toBeVisible();
  });

  test('combined: the refined design, its words, and the details by keyboard', async ({ page, problems }) => {
    await watch(page, 'ok', 'combined');
    await page.goto('/teach');
    const main = page.locator('.teach-page');
    await expect(main).toBeVisible({ timeout: 15_000 });
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Get paid to tutor');
    await expect(page.getByText('Become a Tutor')).toBeVisible();
    await expect(page.getByText('Teach what you know, set your own hours and earn money on your terms.')).toBeVisible();
    await expect(page.locator('.teach-benefits li')).toHaveText(['Flexible hours', 'Teach your skills', 'Earn independently']);
    await expect(page.getByRole('link', { name: 'Sign up to tutor' })).toHaveAttribute('href', '/signup/tutor');
    await expect(page.locator('footer.teach-footer')).toBeVisible();
    // No navigation bar, photo or video: the only picture is the existing logo in the header.
    await expect(page.locator('nav, video, main img, footer img')).toHaveCount(0);
    const how = page.getByRole('button', { name: 'How it works' });
    await expect(how).toHaveAttribute('aria-expanded', 'false');
    await expect(how).toHaveAttribute('aria-controls', 'founding-more');
    await how.focus();
    await page.keyboard.press('Enter');
    await expect(how).toHaveAttribute('aria-expanded', 'true');
    await expect(page.locator('#founding-more')).toBeVisible();
    await page.keyboard.press('Space');
    await expect(how).toHaveAttribute('aria-expanded', 'false');
    // Tab order: the sign-up link comes before "How it works".
    await page.getByRole('link', { name: 'Sign up to tutor' }).focus();
    await page.keyboard.press('Tab');
    await expect(how).toBeFocused();
    expect(problems.pageErrors).toEqual([]);
  });

  test('combined: axe finds no WCAG A/AA violation (closed and open)', async ({ page, browserName }) => {
    test.skip(browserName !== 'chromium', 'axe runs in chromium');
    await watch(page, 'ok', 'combined');
    await page.goto('/teach');
    await expect(page.locator('.teach-page')).toBeVisible({ timeout: 15_000 });
    await page.waitForLoadState('networkidle');
    const tags = ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa'];
    const sum = (r: Awaited<ReturnType<AxeBuilder['analyze']>>) => r.violations.map((v) => `${v.id}: ${v.nodes.length} e.g. ${v.nodes[0]?.target.join(' ')}`);
    expect(sum(await new AxeBuilder({ page }).withTags(tags).analyze())).toEqual([]);
    await page.getByRole('button', { name: 'How it works' }).click();
    expect(sum(await new AxeBuilder({ page }).withTags(tags).analyze())).toEqual([]);
  });

  for (const preview of ['control', 'treatment', 'combined'] as const) {
    test(`${preview}: nothing is wider than a 320 px phone`, async ({ page }) => {
      await page.setViewportSize({ width: 320, height: 568 });
      await watch(page, 'ok', preview);
      await page.goto('/teach');
      await expect(page.getByRole('heading', { level: 1 })).toBeVisible({ timeout: 15_000 });
      const over = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
      expect(over).toBe(0);
    });
  }
});
