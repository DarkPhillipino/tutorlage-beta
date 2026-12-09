import { mkdirSync } from 'node:fs';
import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake } from './fixtures';

// THE TUTOR DASHBOARD (PM, 9 Dec 2026; the CEO's "Tutor dashboard redesign"), on a finished build with a database answered here and made-up people. With TUTOR_DASH_SHOTS=<folder> the
// pictures are saved there so they can be set beside the reference.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
const json = (body: unknown) => ({ status: 200, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const inDays = (n: number) => new Date(Date.now() + n * 86_400_000).toISOString();
const SHOTS = process.env.TUTOR_DASH_SHOTS;

interface World { subjects?: boolean; times?: boolean; sessions?: number; wallet?: boolean; credits?: number[]; rating?: number; reviews?: number; requests?: number }

async function open(page: Page, w: World = {}) {
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request(); const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'available_requests_for_tutor') {
      return route.fulfill(json(Array.from({ length: w.requests ?? 0 }, (_, i) => ({ id: `r${i}`, subject_name: 'Mathematics', grade_level: 'Grade 10', requested_start: inDays(3 + i), duration_hours: 1, level_id: '2A', tier_name: 'Student tutors', currency_code: 'ZAR', tutor_payout: 200, charged_amount: 250, commission_pct: 20, sent_to_you: false, expires_at: null, created_at: inDays(-1) }))));
    }
    if (rpc === 'wallet_open') return route.fulfill(json(!!w.wallet));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1990-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (rpc === 'my_page_books_on_confirm') return route.fulfill(json(true));
    if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: 'TESSA', can_be_public: true, is_public: false }));
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Tessa Madeup', role: 'tutor', avatar_url: null }]));
    if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) {
      return route.fulfill(json({ id: ME, headline: 'Maths', hourly_rate: 100, currency_code: 'ZAR', is_verified: true, onboarding_status: 'verified', avg_rating: w.rating ?? 0, total_reviews_count: w.reviews ?? 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: null, repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Tessa Madeup', avatar_url: null }, tutor_subject_competencies: w.subjects ? [{ id: 's1', subject_name: 'Mathematics', curriculum: 'CAPS', min_grade_level: 'Grade 8', max_grade_level: 'Grade 12', verification_status: 'approved' }] : [], tier_definitions: null, schools_institutions: null }));
    }
    if (/\/rest\/v1\/tutor_availability/.test(url)) return route.fulfill(json(w.times ? [{ id: 'a1', day_of_week: 1, start_time: '15:00', end_time: '18:00' }] : []));
    if (/\/rest\/v1\/sessions\?/.test(url)) {
      return route.fulfill(json(Array.from({ length: w.sessions ?? 0 }, (_, i) => ({ id: `s${i}`, scheduled_start: inDays(1 + i), duration_hours: 1, status: 'scheduled', profiles: { full_name: 'Sipho Madeup' }, student_subject_enrollments: { subject_name: 'Mathematics' } }))));
    }
    if (/\/rest\/v1\/wallet_ledger/.test(url)) return route.fulfill(json((w.credits ?? []).map((c, i) => ({ kind: 'session_credit', available_delta: c, created_at: new Date(Date.now() - i * 60_000).toISOString() }))));
    if (/\/rest\/v1\/wallets/.test(url)) return route.fulfill(json({ available_rand: 0, held_rand: 0 }));
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
    return route.fulfill(json(rpc ? null : []));
  });
}

const sideways = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
async function shot(page: Page, name: string, fullPage = false) { if (SHOTS) { mkdirSync(SHOTS, { recursive: true }); await page.screenshot({ path: `${SHOTS}/${name}.png`, fullPage }); } }

test('a new tutor: the banner, four dashes and zeros, Get Started at 1 of 3, and nothing hidden', async ({ page, problems }) => {
  await open(page, { wallet: true });
  for (const [w, h] of [[1920, 1080], [1440, 900]] as const) {
    await page.setViewportSize({ width: w, height: h });
    await page.goto('/');
    await expect(page.locator('[data-tutor-banner]')).toContainText('Welcome back, Tessa', { timeout: 15_000 });
    await expect(page.locator('[data-tutor-banner]')).toContainText('You have no upcoming sessions');
    await expect(page.locator('[data-stat="sessions"]')).toContainText('0');
    await expect(page.locator('[data-stat="bounties"]')).toContainText('0');
    await expect(page.locator('[data-stat="earnings"]')).toContainText('R0');
    await expect(page.locator('[data-stat="rating"]')).toContainText('—');
    const gs = page.locator('[data-get-started]');
    await expect(gs).toContainText('1/3');
    await expect(gs.locator('[data-step="account"]')).toHaveAttribute('data-done', 'yes');
    await expect(gs.getByRole('button', { name: 'Set Up' })).toBeVisible();
    await expect(gs.getByRole('button', { name: 'Add Availability' })).toBeVisible();
    await expect(page.locator('[data-video-room]')).toContainText('Open a Video Room');
    await expect(page.locator('[data-tutor-actions] > button')).toHaveCount(4);
    // the old Teach screen is all still here
    await expect(page.locator('[data-your-bounties]')).toBeVisible();
    await expect(page.locator('[data-bounty-open]')).toBeVisible();
    expect(await sideways(page)).toBe(0);
    // the measurements the specification gives
    const m = await page.evaluate(() => {
      const box = (s: string) => { const r = document.querySelector(s)!.getBoundingClientRect(); return { w: Math.round(r.width), h: Math.round(r.height), x: Math.round(r.x), y: Math.round(r.y) }; };
      const stats = Array.from(document.querySelectorAll('[data-stat]')).map((e) => Math.round(e.getBoundingClientRect().width));
      return { header: box('header'), sidebar: box('[data-tutor-sidebar]'), banner: box('[data-tutor-banner]'), getStarted: box('[data-get-started]'), video: box('[data-video-room]'), stats };
    });
    console.log(`${w}x${h}`, JSON.stringify(m));
    expect(m.header.h).toBe(70);
    expect(m.sidebar.w).toBe(245);
    expect(m.banner.h).toBeGreaterThanOrEqual(195);
    expect(m.banner.h).toBeLessThanOrEqual(215);
    expect(Math.max(...m.stats) - Math.min(...m.stats)).toBeLessThanOrEqual(1);
    await shot(page, `tutor-dashboard-${w}x${h}`);
    await shot(page, `tutor-dashboard-${w}x${h}-full`, true);
  }
  expect(problems.pageErrors.filter((e) => !/due to access control checks/.test(e))).toEqual([]);
});

test('a tutor who is set up: real figures, no checklist, the sessions come first', async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await open(page, { wallet: true, subjects: true, times: true, sessions: 2, credits: [180, 150], rating: 4.8, reviews: 6, requests: 3 });
  await page.goto('/');
  await expect(page.locator('[data-up-next]')).toContainText('Mathematics with Sipho', { timeout: 15_000 });
  await expect(page.locator('[data-get-started]')).toHaveCount(0);
  await expect(page.locator('[data-tutor-banner]')).toContainText('You have 2 upcoming sessions');
  await expect(page.locator('[data-stat="sessions"]')).toContainText('2');
  await expect(page.locator('[data-stat="bounties"]')).toContainText('3');
  await expect(page.locator('[data-stat="earnings"]')).toContainText('R330');
  await expect(page.locator('[data-stat="rating"]')).toContainText('4.8');
  await shot(page, 'tutor-dashboard-set-up-1440x900', true);
});

test('the buttons lead to places that exist', async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await open(page, { wallet: true });
  await page.goto('/');
  await page.locator('[data-get-started]').getByRole('button', { name: 'Set Up' }).click({ timeout: 15_000 });
  await expect(page).toHaveURL(/\/teaching$/);
  await expect(page.locator('[data-teaching-page]')).toBeVisible();
  await expect(page.locator('[data-tutor-sidebar]')).toBeVisible();
  await page.locator('[data-tutor-sidebar]').getByRole('button', { name: 'Dashboard' }).click();
  await page.locator('[data-get-started]').getByRole('button', { name: 'Add Availability' }).click();
  await expect(page).toHaveURL(/\/teaching#availability$/);
  await expect(page.getByRole('dialog', { name: 'Set Hours' })).toBeVisible();
  await page.keyboard.press('Escape');
  await page.locator('[data-tutor-sidebar]').getByRole('button', { name: 'Sessions' }).click();
  await expect(page.locator('[data-tutor-sidebar]')).toBeVisible();
  await page.locator('[data-tutor-sidebar]').getByRole('button', { name: 'Dashboard' }).click();
  await page.locator('[data-action="earnings"]').click();
  await expect(page.locator('[data-tutor-sidebar]').getByRole('button', { name: 'Earnings' })).toHaveAttribute('aria-current', 'page');
  await page.locator('[data-tutor-sidebar]').getByRole('button', { name: 'Dashboard' }).click();
  await page.locator('[data-tutor-sidebar]').getByRole('link', { name: 'Video Room' }).click();
  await expect(page).toHaveURL(/\/room/);
});

test('a phone: the sidebar is a drawer, the sections stack and nothing scrolls sideways', async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 812 });
  await open(page, { wallet: true });
  await page.goto('/');
  await expect(page.locator('[data-tutor-banner]')).toContainText('Welcome back, Tessa', { timeout: 15_000 });
  await expect(page.locator('[data-tutor-sidebar]')).toBeHidden();
  expect(await sideways(page)).toBe(0);
  await shot(page, 'tutor-dashboard-375', true);
  await page.getByRole('button', { name: 'Menu' }).click();
  await expect(page.getByRole('dialog', { name: 'Tutor menu' })).toBeVisible();
  await shot(page, 'tutor-dashboard-375-menu');
  await page.keyboard.press('Escape');
  await expect(page.getByRole('dialog', { name: 'Tutor menu' })).toHaveCount(0);
  await page.setViewportSize({ width: 820, height: 1100 });
  expect(await sideways(page)).toBe(0);
  await shot(page, 'tutor-dashboard-820', true);
});
