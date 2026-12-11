import type { Page, Route } from '@playwright/test';
import { openTeachingPanels } from './teaching';
import { test, expect, signInFake } from './fixtures';
import { audit, blocking, PHONE } from './mobile';

// THE TEACH SCREEN AS A BOUNTY DASHBOARD AND THE TEACHING PAGE (CEO, 30 Nov 2026; PM line 122), on a finished build with a database answered here.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const json = (body: unknown) => ({ status: 200, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const inDays = (n: number) => new Date(Date.now() + n * 86_400_000).toISOString();
const request = (id: string, sent: boolean, subject: string, days: number) => ({ id, subject_name: subject, grade_level: 'Grade 10', requested_start: inDays(days), duration_hours: 1, level_id: '2A', tier_name: 'Student tutors', currency_code: 'ZAR', tutor_payout: 200, charged_amount: 250, commission_pct: 20, sent_to_you: sent, expires_at: sent ? inDays(1) : null, created_at: inDays(-1) });

async function open(page: Page, o: { role?: string; requests?: unknown[]; offer?: boolean } = {}) {
  const state = { requests: o.requests ?? [], asked: 0 };
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request(); const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'available_requests_for_tutor') { state.asked += 1; return route.fulfill(json(state.requests)); }
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Browser Tutor With A Rather Long Name', role: o.role ?? 'tutor', avatar_url: null }]));
    // an earlier version of the Terms accepted: a newer one is offered, never forced
    if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1990-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json(o.offer ? [{ document: 'terms', version: '2099-01-01', required: false }] : []));
    if (rpc === 'my_page_books_on_confirm') return route.fulfill(json(!o.offer));
    if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: 'TESSA', can_be_public: true, is_public: true }));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) return route.fulfill(json({ id: ME, headline: 'Maths', hourly_rate: 100, currency_code: 'ZAR', is_verified: true, onboarding_status: 'verified', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: null, repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Browser Tutor', avatar_url: null }, tutor_subject_competencies: [], tier_definitions: null, schools_institutions: null }));
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
    return route.fulfill(json(rpc ? null : []));
  });
  return state;
}

test.use({ viewport: PHONE });

test('a tutor opens on Teach: Your bounties and the Active bounty board, no GO, requests though the online flag is off', async ({ page, problems }) => {
  await open(page, { requests: [request('r1', false, 'Mathematics', 3), request('r2', true, 'Physical Sciences', 2)] });
  await page.goto('/');
  const yours = page.locator('[data-your-bounties]');
  const board = page.locator('[data-bounty-open]');
  await expect(yours).toContainText('Physical Sciences', { timeout: 15_000 });
  await expect(board).toContainText('Mathematics');
  await expect(yours).not.toContainText('Mathematics');
  await expect(page.getByRole('button', { name: /^(GO|END)$/ })).toHaveCount(0);
  await expect(page.getByText(/You're (online|offline)/)).toHaveCount(0);
  expect(blocking(await audit(page, 'teach-bounties'))).toEqual([]);
  expect(problems.pageErrors.filter((e) => !/due to access control checks/.test(e))).toEqual([]);
});

test('nothing waiting: each section says so plainly', async ({ page }) => {
  await open(page);
  await page.goto('/');
  await expect(page.locator('[data-your-bounties]')).toContainText('Nothing has been sent to you right now.', { timeout: 15_000 });
  await expect(page.locator('[data-bounty-open]')).toContainText('No open requests for you right now.');
  await expect(page.locator('[data-teaching-waiting]')).toHaveCount(0);
});

test('the board refreshes while it is open', async ({ page }) => {
  await page.clock.install();
  const state = await open(page);
  await page.goto('/');
  await expect(page.locator('[data-bounty-open]')).toContainText('No open requests', { timeout: 15_000 });
  state.requests = [request('r9', false, 'Accounting', 4)];
  await page.clock.fastForward(31_000);
  await expect(page.locator('[data-bounty-open]')).toContainText('Accounting', { timeout: 15_000 });
});

test('the Teaching page: its own address, from the button and back; a refresh stays there', async ({ page, problems }) => {
  await open(page);
  await page.goto('/');
  await page.getByRole('button', { name: 'Teaching page' }).click({ timeout: 15_000 });
  await expect(page).toHaveURL(/\/teaching$/);
  await expect(page.locator('[data-teaching-page]')).toBeVisible();
  await expect(page.locator('[data-availability-card]')).toBeVisible({ timeout: 10_000 });
  // the public page is on the Profile & verification tab (11 Dec 2026)
  await page.locator('[data-teaching-tabs]').getByRole('link', { name: 'Profile & verification' }).click();
  await expect(page).toHaveURL(/\/teaching\?tab=profile-verification$/);
  await openTeachingPanels(page);
  await expect(page.getByTestId('public-page-card')).toBeVisible();
  await page.reload();
  await expect(page.locator('[data-teaching-page]')).toBeVisible({ timeout: 15_000 });
  await expect(page.getByTestId('public-page-card')).toBeVisible({ timeout: 15_000 });
  expect(blocking(await audit(page, 'teaching-page'))).toEqual([]);
  // "Back to Teach" is gone (it went where the sidebar's Dashboard goes)
  await expect(page.getByRole('button', { name: 'Back to Teach' })).toHaveCount(0);
  // a phone: the sidebar is a drawer behind Menu
  await page.getByRole('button', { name: 'Menu' }).click();
  await page.getByRole('dialog', { name: 'Tutor menu' }).getByRole('button', { name: 'Dashboard' }).click();
  await expect(page).toHaveURL(/\/$/);
  await expect(page.locator('[data-bounty-board]')).toBeVisible();
  await page.goBack();
  await expect(page.locator('[data-teaching-page]')).toBeVisible();
  expect(problems.pageErrors.filter((e) => !/due to access control checks/.test(e))).toEqual([]);
});

test('new Terms waiting: one line on Teach leads to the page where they are accepted', async ({ page }) => {
  await open(page, { offer: true });
  await page.goto('/');
  const line = page.locator('[data-teaching-waiting]');
  await expect(line).toContainText('Waiting for you on your Teaching page: new Terms to accept.', { timeout: 15_000 });
  await line.getByRole('button', { name: 'Open the Teaching page' }).click();
  await openTeachingPanels(page);
  await expect(page.locator('[data-books-offer]')).toBeVisible();
});

test('a family is as before: Learn first, and the teaching address sends them home', async ({ page }) => {
  await open(page, { role: 'parent' });
  await page.goto('/teaching');
  await expect(page).toHaveURL(/\/$/, { timeout: 15_000 });
  await expect(page.locator('[data-teaching-page], [data-bounty-board]')).toHaveCount(0);
});
