import { mkdirSync } from 'node:fs';
import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake } from './fixtures';

// THE TEACHING PAGE IN FOUR TABS (CEO's "Teaching page redesign: implementation specification", 11 Dec 2026), on a finished build with a database answered here and made-up people.
// With TEACHING_SHOTS=<folder> the pictures are saved there so they can be set beside the reference.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
const json = (body: unknown) => ({ status: 200, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const inDays = (n: number) => new Date(Date.now() + n * 86_400_000).toISOString();
const SHOTS = process.env.TEACHING_SHOTS;
const points = [[600, 60], [900, 90], [1200, 120]].map(([price, rand]) => ({ price, rand }));

interface World { long?: boolean; bare?: boolean; sessions?: number; docs?: { document_type: string; status: string }[]; bank?: boolean; price?: boolean; isPublic?: boolean; saved?: unknown[] }

const LONG_NAME = 'Nomvuyiso Thandiwe Mokoena-van der Westhuizen';
const LONG_SUBJECT = 'Mathematical Literacy and Further Studies Mathematics (Advanced Programme)';

async function open(page: Page, w: World = {}) {
  const name = w.long ? LONG_NAME : 'Tessa Madeup';
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request(); const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'my_price_options') return route.fulfill(json(w.price ? { open: true, level: '4D', min: 600, max: 1200, chosen: null, points, change_days: 30, change_from: null } : { open: false }));
    if (rpc === 'set_my_price') {
      const body = JSON.parse(req.postData() || '{}') as { p_price: number | null };
      w.saved?.push(body.p_price);
      return route.fulfill(json({ open: true, level: '4D', min: 600, max: 1200, chosen: body.p_price, points, change_days: 30, change_from: '2027-01-10' }));
    }
    if (rpc === 'wallet_open') return route.fulfill(json(false));
    // the tutor's own reviews: the five the counts above stand for (average 4.80), newest first, one without words as the platform allows
    if (rpc === 'public_tutor_reviews') return route.fulfill(json(w.bare ? [] : [5, 4, 5, 5, 5].map((rating, i) => ({ id: `r${i}`, rating, comment: ['Clear explanations of algebra.', null, 'Patient and well prepared.', 'My marks went up.', 'Always on time.'][i], created_at: inDays(-2 - i * 5) }))));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1990-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (rpc === 'my_page_books_on_confirm') return route.fulfill(json(true));
    if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: 'TESSA', can_be_public: true, is_public: !!w.isPublic }));
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: name, role: 'tutor', avatar_url: null }]));
    if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) {
      return route.fulfill(json({ id: ME, headline: w.long ? 'Mathematics, Physical Sciences and Accounting Tutor for Senior and FET Phase Learners' : 'Maths Tutor', hourly_rate: 100, currency_code: 'ZAR', is_verified: !w.bare, onboarding_status: w.bare ? 'pending' : 'verified', avg_rating: w.bare ? 0 : 4.8, total_reviews_count: w.bare ? 0 : 5, total_completed_hours: w.bare ? 0 : 12, total_sessions_completed: w.bare ? 0 : 9, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: '4D', repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: name, avatar_url: null }, tutor_subject_competencies: w.bare ? [] : [{ id: 's1', subject_name: w.long ? LONG_SUBJECT : 'Mathematics', curriculum: 'CAPS', min_grade_level: 'Grade 8', max_grade_level: 'Grade 10', verification_status: 'verified' }], tier_definitions: { id: 4, public_name: 'Expert', min_rate: 600, max_rate: 1200 }, schools_institutions: null }));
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
const tab = (page: Page, name: string) => page.locator('[data-teaching-tabs]').getByRole('link', { name, exact: true });
const top = (page: Page, sel: string) => page.evaluate((s) => { const r = document.querySelector(s)!.getBoundingClientRect(); return { x: Math.round(r.x), y: Math.round(r.y + window.scrollY), w: Math.round(r.width) }; }, sel);

test('Overview: the account\'s own figures, two columns only when the content has room, no Back to Teach, Tips or Suggestions', async ({ page, problems }) => {
  await open(page, { sessions: 2, bank: true, price: true });
  for (const [w, h] of [[1920, 1080], [1440, 900], [1280, 585], [1024, 768]] as const) {
    await page.setViewportSize({ width: w, height: h });
    await page.goto('/teaching');
    await expect(page.getByRole('heading', { name: 'Teaching', exact: true })).toBeVisible({ timeout: 15_000 });
    await expect(page.getByText('Manage your teaching services on Tutorlage.')).toBeVisible();
    await expect(tab(page, 'Overview')).toHaveAttribute('aria-current', 'page');
    for (const name of ['Subjects & pricing', 'Availability', 'Profile & verification']) await expect(tab(page, name)).not.toHaveAttribute('aria-current', 'page');
    await expect(page.locator('[data-profile-card]')).toContainText('Tessa Madeup');
    await expect(page.locator('[data-profile-card]')).toContainText('Verified');
    await expect(page.locator('[data-profile-card]')).toContainText('Expert · Level 4D');
    await expect(page.locator('[data-teaching-metrics]')).toContainText('9');
    await expect(page.locator('[data-teaching-metrics]')).toContainText('4.80');
    const status = page.locator('[data-status-card]');
    await expect(status).toContainText('Online');
    await expect(status).toContainText('3/3 approved');
    await expect(status).toContainText('1 subject');
    await expect(status).toContainText('Verified with your bank');
    await expect(status).toContainText('Onboarding status');
    await expect(page.locator('[data-availability-card] [data-day="Mon"]')).toContainText('09:00–17:00');
    await expect(page.locator('[data-availability-card] [data-day="Sat"]')).toHaveAttribute('data-open', 'false');
    await expect(page.locator('[data-weekly-total]')).toContainText('40 hours');
    await expect(page.locator('[data-upcoming-card]')).toContainText('Sipho Madeup');
    await expect(page.locator('[data-teaching-help]')).toContainText('Need help managing your lessons?');
    await expect(page.getByRole('button', { name: 'Back to Teach' })).toHaveCount(0);
    await expect(page.locator('[data-tips-card]')).toHaveCount(0);
    await expect(page.locator('[data-platform-suggestion-box]')).toHaveCount(0);
    expect(await sideways(page)).toBe(0);
    const left = await top(page, '[data-profile-card]');
    const right = await top(page, '[data-availability-card]');
    console.log(`${w}x${h}`, JSON.stringify({ left, right }));
    if (w >= 1280) expect(right.x).toBeGreaterThan(left.x + left.w - 1); // two columns
    else expect(right.x).toBe(left.x); // one column: the content is narrower than 940px beside the sidebar
    await shot(page, `overview-${w}x${h}`);
    await shot(page, `overview-${w}x${h}-full`, true);
  }
  expect(problems.pageErrors.filter((e) => !/due to access control checks/.test(e))).toEqual([]);
});

test('each tab has its own address: links, refresh, Back and Forward, and the dashboard\'s older addresses', async ({ page }) => {
  await open(page, { bank: true, price: true });
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/teaching');
  await expect(page.locator('[data-profile-card]')).toBeVisible({ timeout: 15_000 });
  await tab(page, 'Subjects & pricing').click();
  await expect(page).toHaveURL(/\/teaching\?tab=subjects-pricing$/);
  await expect(page.locator('[data-subjects-card]')).toContainText('Mathematics');
  await tab(page, 'Availability').click();
  await expect(page).toHaveURL(/\/teaching\?tab=availability$/);
  await expect(page.locator('[data-schedule-summary]')).toBeVisible();
  await page.reload();
  await expect(tab(page, 'Availability')).toHaveAttribute('aria-current', 'page', { timeout: 15_000 });
  await expect(page.locator('[data-schedule-summary]')).toBeVisible();
  await page.goBack();
  await expect(page).toHaveURL(/\/teaching\?tab=subjects-pricing$/);
  await expect(tab(page, 'Subjects & pricing')).toHaveAttribute('aria-current', 'page');
  await page.goForward();
  await expect(tab(page, 'Availability')).toHaveAttribute('aria-current', 'page');
  await page.goto('/teaching#availability');
  await expect(tab(page, 'Availability')).toHaveAttribute('aria-current', 'page', { timeout: 15_000 });
  await page.goto('/teaching#public-page');
  await expect(tab(page, 'Profile & verification')).toHaveAttribute('aria-current', 'page', { timeout: 15_000 });
  await expect(page.locator('[data-public-profile-card]')).toBeInViewport({ timeout: 10_000 });
  await page.goto('/teaching?tab=nonsense');
  await expect(tab(page, 'Overview')).toHaveAttribute('aria-current', 'page', { timeout: 15_000 });
  // Edit hours on the Overview opens the Availability tab, where the editor is
  await page.locator('[data-edit-hours]').click();
  await expect(page).toHaveURL(/\/teaching\?tab=availability$/);
  await expect(page.locator('#tutor-availability-editor')).toBeVisible();
});

test('Subjects & pricing: the Add subject window, a typed price kept in step with the slider, the breakdown, and a confirmed save', async ({ page }) => {
  const w: World = { bank: true, price: true, saved: [] };
  await open(page, w);
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/teaching?tab=subjects-pricing');
  await expect(page.locator('[data-subjects-card]')).toContainText('Mathematics', { timeout: 15_000 });
  await page.locator('[data-add-subject]').click();
  const add = page.getByRole('dialog', { name: 'Add a subject' });
  await expect(add).toBeVisible();
  await expect(add).toContainText('teach confidently');
  await expect(add.locator('[data-add-subject-submit]')).toBeDisabled();
  await shot(page, 'subjects-add-dialog');
  await page.keyboard.press('Escape');
  await expect(add).toBeHidden();
  await expect(page.locator('[data-add-subject]')).toBeFocused();

  const card = page.locator('[data-price-slider]');
  await expect(card).toContainText('Your hourly rate');
  await expect(card).toContainText('R600 minimum');
  await expect(card).toContainText('R1200 level maximum');
  await expect(card.getByRole('button', { name: 'Save hourly rate' })).toBeDisabled();
  await expect(card.getByRole('button', { name: /R1 (less|more)/ })).toHaveCount(0);
  const box = card.locator('[data-price-input]');
  await expect(box).toHaveValue('1200');
  await box.fill('700');
  await expect(card.locator('#my-price')).toHaveValue('700');
  await expect(card.locator('[data-price-split]')).toContainText('Learner pays');
  await expect(card.locator('[data-price-split]')).toContainText('R700');
  await expect(card.locator('[data-price-split]')).toContainText('Tutorlage commission (10%)');
  await expect(card.locator('[data-price-split]')).toContainText('R70');
  await expect(card.locator('[data-price-split]')).toContainText('R630');
  await box.fill('700.50');
  await expect(card.locator('[data-price-invalid]')).toHaveText('Enter a whole-rand price between R600 and R1200.');
  await expect(card.getByRole('button', { name: 'Save hourly rate' })).toBeDisabled();
  await box.fill('');
  await expect(card.locator('[data-price-invalid]')).toBeVisible();
  await box.fill('750');
  await card.locator('#my-price').fill('800');
  await expect(box).toHaveValue('800');
  await card.getByRole('button', { name: 'Save hourly rate' }).click();
  const confirm = page.getByRole('dialog', { name: 'Confirm hourly rate change' });
  await expect(confirm).toBeVisible();
  await expect(confirm).toContainText('R1200');
  await expect(confirm).toContainText('R800');
  await expect(confirm).toContainText('cannot be changed again for 30 days');
  await shot(page, 'price-confirm');
  await confirm.getByRole('button', { name: 'Cancel' }).click();
  await expect(confirm).toBeHidden();
  expect(w.saved).toEqual([]);
  await card.getByRole('button', { name: 'Save hourly rate' }).click();
  await page.getByRole('dialog', { name: 'Confirm hourly rate change' }).getByRole('button', { name: 'Confirm change' }).click();
  await expect(card).toContainText('You can change it again from');
  expect(w.saved).toEqual([800]);
  await expect(box).toBeDisabled();
});

test('unsaved changes: the tutor is asked before changing tab, and stays when they say no', async ({ page }) => {
  await open(page, { bank: true, price: true });
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/teaching?tab=subjects-pricing');
  const box = page.locator('[data-price-input]');
  await expect(box).toHaveValue('1200', { timeout: 15_000 });
  await box.fill('900');
  const asked: string[] = [];
  page.once('dialog', (d) => { asked.push(d.message()); void d.dismiss(); });
  await tab(page, 'Availability').click();
  await expect.poll(() => asked.length).toBe(1);
  expect(asked[0]).toContain('not saved');
  await expect(page).toHaveURL(/\/teaching\?tab=subjects-pricing$/);
  await expect(box).toHaveValue('900');
  page.once('dialog', (d) => { asked.push(d.message()); void d.accept(); });
  await tab(page, 'Availability').click();
  await expect(page).toHaveURL(/\/teaching\?tab=availability$/);
  expect(asked.length).toBe(2);
  // Nothing unsaved: no question
  page.once('dialog', () => { asked.push('unexpected'); });
  await tab(page, 'Overview').click();
  await expect(page).toHaveURL(/\/teaching$/);
  expect(asked.length).toBe(2);
});

test('Availability and Profile & verification: the editor and summary, documents, public profile, level and reviews', async ({ page }) => {
  await open(page, { bank: true, isPublic: true });
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/teaching?tab=availability');
  await expect(page.locator('[data-summary-hours]')).toHaveText('40 hours', { timeout: 15_000 });
  await expect(page.locator('[data-schedule-summary]')).toContainText('5 days');
  await expect(page.locator('#tutor-availability-editor')).toContainText('South African Standard Time');
  const editor = await top(page, '#tutor-availability-editor');
  const summary = await top(page, '[data-schedule-summary]');
  expect(summary.x).toBeGreaterThan(editor.x + editor.w - 1);
  await page.goto('/teaching?tab=profile-verification');
  await expect(page.locator('[data-documents-card]')).toContainText('3/3', { timeout: 15_000 });
  await expect(page.locator('[data-public-profile-card]')).toContainText('Tessa Madeup');
  await expect(page.locator('[data-public-profile-card]').getByRole('link', { name: /View public page/ })).toHaveAttribute('href', /TESSA/);
  await expect(page.locator('[data-level-card]')).toContainText('Expert · Level 4D');
  const reviews = page.locator('[data-reviews-card]');
  await expect(reviews).toContainText('4.80 · 5 reviews');
  await expect(reviews.locator('[data-review-list] li')).toHaveCount(3);
  await expect(reviews).toContainText('5/5');
  await expect(reviews).not.toContainText('No reviews yet');
  await reviews.getByRole('button', { name: 'Show all 5 reviews' }).click();
  await expect(reviews.locator('[data-review-list] li')).toHaveCount(5);
  await reviews.getByRole('button', { name: 'Show fewer reviews' }).click();
  await expect(reviews.locator('[data-review-list] li')).toHaveCount(3);
  // the dialogs: focus moves in, Escape closes, focus returns, and the dialog covers the window (not just the page's box)
  await page.locator('[data-documents-card]').getByRole('button', { name: 'Manage documents' }).click();
  const docs = page.getByRole('dialog', { name: 'Manage documents' });
  await expect(docs).toBeVisible();
  const cover = await page.locator('[data-teaching-dialog]').boundingBox();
  expect(cover).toEqual({ x: 0, y: 0, width: 1440, height: 900 });
  await page.keyboard.press('Escape');
  await expect(docs).toBeHidden();
  await page.locator('[data-public-profile-card] [data-edit-profile]').click();
  await expect(page.getByRole('dialog', { name: 'Edit profile' })).toBeVisible();
  await page.keyboard.press('Escape');
  await page.goto('/teaching');
  await page.locator('[data-status-card]').getByRole('button', { name: 'Manage' }).click({ timeout: 15_000 });
  await expect(page.getByRole('dialog', { name: 'Where you get paid' })).toBeVisible();
});

test('a new tutor: no dashes or false ticks, and the status rows say what is missing', async ({ page }) => {
  await open(page, { bare: true });
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto('/teaching');
  await expect(page.locator('[data-teaching-metrics]')).toContainText('Rating', { timeout: 15_000 });
  await expect(page.locator('[data-teaching-metrics]')).not.toContainText('0.00');
  await expect(page.locator('[data-status-card]')).toContainText('Not submitted');
  await expect(page.locator('[data-status-card]')).toContainText('None yet');
  await expect(page.locator('[data-status-card]')).toContainText('Not added');
  await expect(page.locator('[data-upcoming-card]')).toContainText('No upcoming sessions');
  await expect(page.locator('[data-weekly-total]')).toContainText('0 hours');
  const grow = page.locator('[data-growth-card]');
  await expect(grow).toBeVisible({ timeout: 15_000 });
  for (const id of ['verify', 'subjects', 'availability', 'booking']) await expect(grow.locator(`[data-growth-step="${id}"]`)).toHaveAttribute('data-done', 'false');
  await page.goto('/teaching?tab=profile-verification');
  await expect(page.locator('[data-reviews-card]')).toContainText('No reviews yet', { timeout: 15_000 });
  await shot(page, 'overview-new-tutor-1440x900', true);
});

test('long names, headlines and subject labels wrap inside their cards on a small phone and a desktop', async ({ page }) => {
  await open(page, { long: true, bank: true, price: true, isPublic: true, sessions: 2 });
  const expectText: Record<string, string> = { overview: 'Westhuizen', 'subjects-pricing': 'Advanced Programme', 'profile-verification': 'Westhuizen' };
  for (const [width, height] of [[320, 568], [1280, 585], [1920, 1080]]) {
    await page.setViewportSize({ width, height });
    for (const id of Object.keys(expectText)) {
      await page.goto(`/teaching?tab=${id}`);
      await expect(page.locator(`[data-tab-panel="${id}"]`)).toContainText(expectText[id], { timeout: 15_000 });
      await page.waitForTimeout(300);
      expect(await sideways(page), `${id} at ${width}: nothing scrolls sideways`).toBe(0);
      const spill = await page.evaluate(() => [...document.querySelectorAll('[data-tab-panel] section')]
        .filter((el) => el.scrollWidth > el.clientWidth + 1).map((el) => el.getAttribute('aria-label') || el.className.slice(0, 50)));
      expect(spill, `${id} at ${width}: no card is wider inside than out`).toEqual([]);
      if (SHOTS && width === 320) await page.screenshot({ path: `${SHOTS}/long-${id}-320.png`, fullPage: true });
    }
  }
});

test('a phone: the drawer, tabs that scroll on their own, the specified Overview order, and nothing scrolls sideways at 390, 375, 360 and 320', async ({ page }) => {
  await open(page, { sessions: 1, bank: true, price: true });
  for (const [w, h] of [[390, 844], [375, 812], [360, 800], [320, 568]] as const) {
    await page.setViewportSize({ width: w, height: h });
    await page.goto('/teaching');
    await expect(page.locator('[data-profile-card]')).toBeVisible({ timeout: 15_000 });
    await expect(page.locator('[data-tutor-sidebar]')).toBeHidden();
    expect(await sideways(page)).toBe(0);
    const tabsBox = await page.locator('[data-teaching-tabs]').boundingBox();
    expect(tabsBox!.height).toBeLessThan(60); // one line, never wrapped
    const order = await page.evaluate(() => ['[data-profile-card]', '[data-status-card]', '[data-upcoming-card]', '[data-availability-card]', '[data-teaching-metrics]', '[data-teaching-help]']
      .map((s) => document.querySelector(s)!.getBoundingClientRect().top + window.scrollY));
    expect([...order].sort((a, b) => a - b)).toEqual(order);
    await shot(page, `overview-${w}x${h}-full`, true);
    for (const [id, name] of [['subjects-pricing', 'Subjects & pricing'], ['availability', 'Availability'], ['profile-verification', 'Profile & verification']] as const) {
      await page.goto(`/teaching?tab=${id}`);
      await expect(tab(page, name)).toHaveAttribute('aria-current', 'page', { timeout: 15_000 });
      await expect(tab(page, name)).toBeInViewport({ ratio: 1 });
      await expect(page.locator(`[data-tab-panel="${id}"]`)).toBeVisible({ timeout: 15_000 });
      await page.waitForTimeout(300);
      expect(await sideways(page)).toBe(0);
      await shot(page, `${id}-${w}x${h}-full`, true);
    }
  }
});

test('pictures of the four tabs for the report (desktop 1280x585 and 1920x1080, phone 375x812)', async ({ page }) => {
  test.skip(!SHOTS, 'only when pictures are asked for');
  await open(page, { sessions: 2, bank: true, price: true, isPublic: true });
  for (const [w, h] of [[1280, 585], [1920, 1080], [375, 812]] as const) {
    await page.setViewportSize({ width: w, height: h });
    for (const id of ['overview', 'subjects-pricing', 'availability', 'profile-verification'] as const) {
      await page.goto(id === 'overview' ? '/teaching' : `/teaching?tab=${id}`);
      await expect(page.locator(`[data-tab-panel="${id}"]`)).toBeVisible({ timeout: 15_000 });
      await page.waitForTimeout(600);
      await shot(page, `report-${id}-${w}x${h}`);
      await shot(page, `report-${id}-${w}x${h}-full`, true);
    }
  }
});
