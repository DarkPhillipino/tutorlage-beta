import { mkdirSync } from 'node:fs';
import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake } from './fixtures';

// THE TEACHING PAGE (PM, 9 Dec 2026; the CEO's "Teaching Page Redesign"), on a finished build with a database answered here and made-up people. With TEACHING_SHOTS=<folder> the pictures
// are saved there so they can be set beside the reference.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
const json = (body: unknown) => ({ status: 200, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const inDays = (n: number) => new Date(Date.now() + n * 86_400_000).toISOString();
const SHOTS = process.env.TEACHING_SHOTS;
const points = [[600, 60], [900, 90], [1200, 120]].map(([price, rand]) => ({ price, rand }));

interface World { bare?: boolean; sessions?: number; docs?: { document_type: string; status: string }[]; bank?: boolean; price?: boolean; isPublic?: boolean }

async function open(page: Page, w: World = {}) {
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request(); const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'my_price_options') return route.fulfill(json(w.price ? { open: true, level: '4D', min: 600, max: 1200, chosen: null, points, change_days: 30, change_from: null } : { open: false }));
    if (rpc === 'wallet_open') return route.fulfill(json(false));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1990-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (rpc === 'my_page_books_on_confirm') return route.fulfill(json(true));
    if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: 'TESSA', can_be_public: true, is_public: !!w.isPublic }));
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Tessa Madeup', role: 'tutor', avatar_url: null }]));
    if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) {
      return route.fulfill(json({ id: ME, headline: 'Maths Tutor', hourly_rate: 100, currency_code: 'ZAR', is_verified: !w.bare, onboarding_status: w.bare ? 'pending' : 'verified', avg_rating: w.bare ? 0 : 4.8, total_reviews_count: w.bare ? 0 : 6, total_completed_hours: w.bare ? 0 : 12, total_sessions_completed: w.bare ? 0 : 9, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: '4D', repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Tessa Madeup', avatar_url: null }, tutor_subject_competencies: w.bare ? [] : [{ id: 's1', subject_name: 'Mathematics', curriculum: 'CAPS', min_grade_level: 'Grade 8', max_grade_level: 'Grade 10', verification_status: 'verified' }], tier_definitions: { id: 4, public_name: 'Expert', min_rate: 600, max_rate: 1200 }, schools_institutions: null }));
    }
    if (/\/rest\/v1\/tutor_availability/.test(url)) return route.fulfill(json(w.bare ? [] : [1, 2, 3, 4, 5].map((d) => ({ id: `a${d}`, day_of_week: d, start_time: '09:00:00', end_time: '17:00:00' }))));
    if (/\/rest\/v1\/tutor_verification_documents/.test(url)) return route.fulfill(json(w.bare ? [] : (w.docs ?? [{ document_type: 'police_clearance', status: 'verified' }, { document_type: 'subject_results', status: 'verified' }, { document_type: 'identity_doc', status: 'verified' }]).map((d) => ({ id: d.document_type, ...d, document_url: 'x', admin_notes: null, uploaded_at: inDays(-3), issued_on: null }))));
    if (/\/rest\/v1\/tutor_payout_accounts/.test(url)) return route.fulfill(json(w.bank ? { bank_name: 'African Bank Limited', account_holder_name: 'T Madeup', account_number_last4: '6789', validation_status: 'validated', paystack_subaccount_code: 'ACCT_x' } : null));
    if (/\/rest\/v1\/sessions\?/.test(url) && /status=eq\.completed/.test(url)) return route.fulfill(json([]));
    if (/\/rest\/v1\/sessions\?/.test(url)) {
      return route.fulfill(json(Array.from({ length: w.sessions ?? 0 }, (_, i) => ({ id: `s${i}`, scheduled_start: inDays(1 + i), duration_hours: 1, status: 'scheduled', profiles: { full_name: 'Sipho Madeup' }, student_subject_enrollments: { subject_name: 'Mathematics' } }))));
    }
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
    return route.fulfill(json(rpc ? null : []));
  });
}

const sideways = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
async function shot(page: Page, name: string, fullPage = false) { if (SHOTS) { mkdirSync(SHOTS, { recursive: true }); await page.screenshot({ path: `${SHOTS}/${name}.png`, fullPage }); } }

test('a set-up tutor: every card shows the account\'s own figures, in two columns, and nothing scrolls sideways', async ({ page, problems }) => {
  await open(page, { sessions: 2, bank: true, price: true });
  for (const [w, h] of [[1920, 1080], [1706, 780], [1440, 900], [1366, 768], [1280, 720], [1280, 585], [1024, 768]] as const) {
    await page.setViewportSize({ width: w, height: h });
    await page.goto('/teaching');
    await expect(page.getByRole('heading', { name: 'Teaching', exact: true })).toBeVisible({ timeout: 15_000 });
    await expect(page.locator('[data-profile-card]')).toContainText('Tessa Madeup');
    await expect(page.locator('[data-profile-card]')).toContainText('Verified');
    await expect(page.locator('[data-profile-card]')).toContainText('Expert · Level 4D');
    await expect(page.locator('[data-teaching-metrics]')).toContainText('9');
    await expect(page.locator('[data-teaching-metrics]')).toContainText('4.80');
    await expect(page.locator('[data-status-card]')).toContainText('Online');
    await expect(page.locator('[data-subjects-card]')).toContainText('Mathematics');
    await expect(page.locator('[data-price-slider]')).toContainText('Families pay R1200 an hour');
    await expect(page.locator('[data-availability-card] [data-day="Mon"]')).toContainText('09:00–17:00');
    await expect(page.locator('[data-availability-card] [data-day="Sat"]')).toHaveAttribute('data-open', 'false');
    await expect(page.locator('[data-upcoming-card]')).toContainText('Sipho Madeup');
    await expect(page.locator('[data-documents-card]')).toContainText('3/3 Approved');
    await expect(page.locator('[data-payout-card]')).toContainText('African Bank Limited');
    await expect(page.locator('[data-payout-card]')).toContainText('••6789');
    expect(await sideways(page)).toBe(0);
    const m = await page.evaluate(() => {
      const box = (s: string) => { const r = document.querySelector(s)!.getBoundingClientRect(); return { w: Math.round(r.width), h: Math.round(r.height), x: Math.round(r.x), y: Math.round(r.y) }; };
      return { left: box('[data-teaching-left]'), right: box('[data-teaching-right]'), sidebar: box('[data-tutor-sidebar]') };
    });
    console.log(`${w}x${h}`, JSON.stringify(m));
    if (w >= 1024) expect(m.right.x).toBeGreaterThan(m.left.x + m.left.w - 1);
    await shot(page, `teaching-${w}x${h}`);
    await shot(page, `teaching-${w}x${h}-full`, true);
  }
  expect(problems.pageErrors.filter((e) => !/due to access control checks/.test(e))).toEqual([]);
});

test('a new tutor: dashes and false ticks are not shown, and the sidebar card reflects real progress', async ({ page }) => {
  await open(page, { bare: true });
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/teaching');
  await expect(page.locator('[data-teaching-metrics]')).toContainText('Rating');
  await expect(page.locator('[data-teaching-metrics]')).not.toContainText('0.00');
  await expect(page.locator('[data-documents-card]')).toContainText('not added any documents');
  await expect(page.locator('[data-upcoming-card]')).toContainText('No upcoming sessions');
  const grow = page.locator('[data-growth-card]');
  await expect(grow).toBeVisible({ timeout: 15_000 });
  for (const id of ['verify', 'subjects', 'availability', 'booking']) await expect(grow.locator(`[data-growth-step="${id}"]`)).toHaveAttribute('data-done', 'false');
  await shot(page, 'teaching-new-tutor-1440x900', true);
});

test('Set Hours, Manage Documents and Edit Profile open as panels and close with Escape', async ({ page }) => {
  await open(page, { bank: true });
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/teaching');
  await page.getByRole('button', { name: 'Set Hours' }).click({ timeout: 15_000 });
  const dlg = page.getByRole('dialog', { name: 'Set Hours' });
  await expect(dlg).toBeVisible();
  expect((await dlg.boundingBox())!.width).toBeLessThanOrEqual(560);
  await shot(page, 'teaching-set-hours');
  await page.keyboard.press('Escape');
  await expect(dlg).toBeHidden();
  await page.getByRole('button', { name: 'Manage Documents' }).click();
  await expect(page.getByRole('dialog', { name: 'Manage Documents' })).toBeVisible();
  await page.keyboard.press('Escape');
  await page.getByRole('button', { name: 'Change Bank Details' }).click();
  await expect(page.getByRole('dialog', { name: 'Where you get paid' })).toBeVisible();
  await page.keyboard.press('Escape');
  await page.getByRole('button', { name: 'Edit teaching profile' }).click();
  await expect(page.getByRole('dialog', { name: 'Edit Profile' })).toBeVisible();
  await shot(page, 'teaching-edit-profile');
});

test('a phone: the drawer, the specified order, and nothing scrolls sideways at 390, 360 and 320', async ({ page }) => {
  await open(page, { sessions: 1, bank: true, price: true });
  for (const [w, h] of [[390, 844], [360, 800], [320, 568]] as const) {
    await page.setViewportSize({ width: w, height: h });
    await page.goto('/teaching');
    await expect(page.locator('[data-profile-card]')).toBeVisible({ timeout: 15_000 });
    await expect(page.locator('[data-tutor-sidebar]')).toBeHidden();
    expect(await sideways(page)).toBe(0);
    const order = await page.evaluate(() => ['[data-profile-card]', '[data-teaching-metrics]', '[data-upcoming-card]', '[data-availability-card]', '[data-status-card]', '[data-subjects-card]', '[data-price-slider]', '[data-documents-card]', '[data-payout-card]', '[data-tips-card]']
      .map((s) => document.querySelector(s)!.getBoundingClientRect().top + window.scrollY));
    expect([...order].sort((a, b) => a - b)).toEqual(order);
    await shot(page, `teaching-${w}`, true);
  }
});
