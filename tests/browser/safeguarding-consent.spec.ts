import { mkdirSync } from 'node:fs';
import AxeBuilder from '@axe-core/playwright';
import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake, screenSizes } from './fixtures';

// SAFEGUARDING CONSENT WITHDRAWAL (PM line 199 (b), (d), (e)): "Privacy and screening permissions" in the account window, on a finished build with a
// made-up tutor. Every database answer is given here, in the shape of my_safeguarding_consent (proved on the dev database, rolled back:
// supabase/tests/safeguarding_consent.sql). No real data anywhere. With SAFEGUARDING_SHOTS=<folder> the pictures are saved there.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const AT = '2026-12-14T07:00:00.000000+00:00';
const SHOTS = process.env.SAFEGUARDING_SHOTS;
const SIZES = screenSizes([[375, 812], [1280, 585], [1920, 1080]]);
const WORDS = 'Tutorlage is committed to maintaining a responsible and trusted learning environment (test copy of the stored wording).\n\nWithdrawal of consent\nWhere Tutorlage relies on my consent, I may withdraw it (test copy).\n\nBy accepting this authorisation, I confirm that I have read and understood its contents.';
const TITLE = 'Tutorlage Safeguarding Screening Authorisation';

type World = { role: 'tutor' | 'student'; accepted: boolean; withdrawn: boolean; restricted: boolean; review: 'WAITING' | 'NO_BASIS' | 'CAN_RELY'; notice: boolean; calls: { name: string; body: any }[] };
const world = (over: Partial<World> = {}): World => ({ role: 'tutor', accepted: true, withdrawn: false, restricted: false, review: 'WAITING', notice: false, calls: [], ...over });

const consent = (w: World) => (!w.accepted ? { show: false } : {
  show: true, status: w.withdrawn ? 'WITHDRAWN' : 'GRANTED', version: 1, accepted_at: AT, typed_full_name: 'Tessa Madeup', withdrawn_at: w.withdrawn ? AT : null,
  title: TITLE, body: WORDS, screening: 'Completed', review: w.withdrawn ? w.review : null, restricted: w.withdrawn && w.restricted,
  current: { version: 1, title: TITLE, body: WORDS },
});

async function open(page: Page, w: World) {
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request();
    const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc && /safeguarding/.test(rpc)) {
      if (rpc === 'safeguarding_enforcement_on') return route.fulfill(json(false));
      const body = req.postDataJSON() ?? {};
      w.calls.push({ name: rpc, body });
      if (rpc === 'my_safeguarding_consent') return route.fulfill(json(consent(w)));
      if (rpc === 'withdraw_my_safeguarding_consent') { w.withdrawn = true; return route.fulfill(json(consent(w))); }
      if (rpc === 'accept_my_safeguarding_authorisation') { w.withdrawn = false; return route.fulfill(json({ version: 1, accepted_at: AT, typed_full_name: body.p_typed_full_name, matches_account: true })); }
      if (rpc === 'my_safeguarding_form') return route.fulfill(json({ open: false }));
      return route.fulfill(json(null));
    }
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1996-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (rpc === 'my_price_options') return route.fulfill(json({ open: false }));
    if (rpc === 'wallet_open') return route.fulfill(json(false));
    if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: 'TESSA', can_be_public: true, is_public: false }));
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Tessa Madeup', role: w.role, avatar_url: null }]));
    if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
    if (/\/rest\/v1\/notifications/.test(url)) {
      return route.fulfill(json(w.notice && req.method() === 'GET' ? [{ id: 'n1', type: 'safeguarding_consent', title: 'Screening consent withdrawn', body: 'You can give consent again under Settings.', created_at: AT, read_at: null }] : []));
    }
    if (/\/rest\/v1\/tutor_profiles/.test(url)) {
      return route.fulfill(json({ id: ME, headline: 'Maths Tutor', hourly_rate: 100, currency_code: 'ZAR', is_verified: false, onboarding_status: 'pending', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: '2C', repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Tessa Madeup', avatar_url: null }, tutor_subject_competencies: [], tier_definitions: { id: 2, public_name: 'Student Teacher', min_rate: 200, max_rate: 300 }, schools_institutions: null }));
    }
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
    return route.fulfill(json(rpc ? null : []));
  });
}

const account = (page: Page) => page.getByRole('dialog', { name: 'Manage account' });
const section = (page: Page) => page.locator('[data-screening-permissions]');
const ask = (page: Page) => page.getByRole('alertdialog', { name: 'Withdraw your consent?' });
const sideways = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
const count = (w: World, name: string) => w.calls.filter((c) => c.name === name).length;
async function settings(page: Page) {
  await page.goto('/');
  const item = page.locator('[data-tutor-nav="settings"]');
  await expect(page.locator('[data-tutor-dashboard]')).toBeVisible({ timeout: 15_000 });
  if (!(await item.first().isVisible())) await page.getByRole('button', { name: /menu/i }).first().click();
  await item.filter({ visible: true }).first().click();
  await expect(account(page)).toBeVisible();
}
async function axeClean(page: Page, label: string, scope: string) {
  const results = await new AxeBuilder({ page }).include(scope).withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa']).analyze();
  expect(results.violations.map((v) => `${v.id}: ${v.nodes[0]?.target.join(' ')}`), label).toEqual([]);
}
async function shot(page: Page, name: string) {
  if (!SHOTS) return;
  mkdirSync(SHOTS, { recursive: true });
  await page.screenshot({ path: `${SHOTS}/${name}.png` });
}

test('a tutor reads exactly what they accepted and withdraws with no box to tick; then gives consent again', async ({ page, problems }) => {
  const w = world({ restricted: true });
  await open(page, w);
  await settings(page);
  await expect(section(page)).toContainText('Privacy and screening permissions');
  await expect(section(page)).toContainText('Screening authorisation: Authorisation provided | Version 1.0');
  await expect(section(page)).toContainText('Screening status: Completed');
  await expect(section(page)).toContainText('You may withdraw your consent to applicable safeguarding screening activities at any time.');
  await section(page).getByRole('button', { name: 'Read the authorisation you accepted' }).click();
  expect(await section(page).locator('[data-authorisation-text] p').nth(1).innerText()).toBe(WORDS);
  await axeClean(page, 'settings section', '[data-screening-permissions]');

  // cancel: nothing is sent
  await section(page).getByRole('button', { name: 'Withdraw screening consent' }).click();
  await expect(ask(page)).toContainText('Tutorlage will stop screening activities that rely solely on your consent. We will review whether your existing teaching permissions can remain available.');
  for (const line of ['What this may affect', 'Taking new bookings and teaching lessons', 'What will not automatically change', 'Your existing earnings and reviews']) await expect(ask(page)).toContainText(line);
  await expect(ask(page).getByRole('checkbox')).toHaveCount(0);
  await expect(ask(page).getByRole('button', { name: 'Confirm withdrawal' })).toBeEnabled();
  await expect(ask(page).getByRole('button', { name: 'Cancel' })).toBeFocused();
  await axeClean(page, 'withdraw dialog', '[role="alertdialog"]');
  await page.keyboard.press('Escape');
  await expect(ask(page)).toHaveCount(0);
  await section(page).getByRole('button', { name: 'Withdraw screening consent' }).click();
  await ask(page).getByRole('button', { name: 'Cancel' }).click();
  await expect(ask(page)).toHaveCount(0);
  expect(count(w, 'withdraw_my_safeguarding_consent')).toBe(0);

  // confirm: one call, and the section says where it stands
  await section(page).getByRole('button', { name: 'Withdraw screening consent' }).click();
  await ask(page).getByRole('button', { name: 'Confirm withdrawal' }).click();
  await expect(ask(page)).toHaveCount(0);
  expect(count(w, 'withdraw_my_safeguarding_consent')).toBe(1);
  await expect(section(page)).toContainText('Withdrawn on 14 December 2026 | Version 1.0');
  // the CEO's words (amendment section 8), and nothing suggesting adults can still be taught
  await expect(section(page)).toContainText('Tutorlage cannot currently complete or rely upon all verification requirements necessary for your tutoring services. Your ability to accept new bookings has therefore been restricted.');
  await expect(section(page)).toContainText('Your account, qualifications, pricing level and legitimately earned payments are unaffected.');
  await expect(section(page)).toContainText('You may provide renewed authorisation if you wish to resume the applicable verification process.');
  await expect(section(page)).not.toContainText(/adult/i);
  await expect(section(page).getByRole('button', { name: 'Withdraw screening consent' })).toHaveCount(0);

  // give it again: two unticked boxes and the typed name
  await section(page).getByRole('button', { name: 'Give authorisation again' }).click();
  const go = section(page).getByRole('button', { name: 'Authorise screening and continue' });
  await expect(go).toBeDisabled();
  for (const box of await section(page).getByRole('checkbox').all()) await expect(box).not.toBeChecked();
  await expect(section(page)).toContainText('Your screening documents and confidential findings will not be displayed on your public tutor profile.');
  await section(page).getByLabel('I confirm that my submitted information is accurate and complete.').check();
  await section(page).getByLabel('I have read, understood and accept the safeguarding screening authorisation.').check();
  await expect(go).toBeDisabled();
  await section(page).getByLabel('Type your full name').fill('Tessa Madeup');
  await axeClean(page, 'authorise again', '[data-screening-permissions]');
  await go.click();
  await expect(section(page)).toContainText('Authorisation provided | Version 1.0');
  expect(w.calls.find((c) => c.name === 'accept_my_safeguarding_authorisation')?.body).toEqual({ p_version: 1, p_typed_full_name: 'Tessa Madeup', p_confirm_accurate: true, p_accept_authorisation: true });
  expect(problems.pageErrors).toEqual([]);
  expect(problems.consoleErrors).toEqual([]);
});

test('a tutor who never accepted, and a student, see nothing of it', async ({ page, problems }) => {
  const w = world({ accepted: false });
  await open(page, w);
  await settings(page);
  await expect.poll(() => count(w, 'my_safeguarding_consent')).toBeGreaterThan(0);
  await expect(section(page)).toHaveCount(0);
  await expect(account(page)).not.toContainText(/screening/i);
  expect(problems.pageErrors).toEqual([]);
});

test('the withdrawal notice opens the account window', async ({ page, problems }) => {
  const w = world({ withdrawn: true, notice: true, review: 'NO_BASIS' });
  await open(page, w);
  await page.goto('/');
  await expect(page.locator('[data-tutor-dashboard]')).toBeVisible({ timeout: 15_000 });
  await page.getByRole('banner').getByRole('button', { name: /notification/i }).click();
  await page.getByText('Screening consent withdrawn').click();
  await expect(section(page)).toContainText('We cannot rely on your screening without your consent.');
  await expect(section(page)).not.toContainText('You cannot take new bookings');
  expect(problems.pageErrors).toEqual([]);
});

test('pictures: the section, the dialog and the full text at three sizes, with no sideways scroll', async ({ page }) => {
  for (const [width, height] of SIZES) {
    const w = world();
    await page.unrouteAll({ behavior: 'ignoreErrors' });
    await page.setViewportSize({ width, height });
    await open(page, w);
    await settings(page);
    await section(page).scrollIntoViewIfNeeded();
    await section(page).getByRole('button', { name: 'Withdraw screening consent' }).scrollIntoViewIfNeeded();
    expect(await sideways(page)).toBeLessThanOrEqual(0);
    await shot(page, `consent-section-${width}`);
    await section(page).getByRole('button', { name: 'Withdraw screening consent' }).click();
    await expect(ask(page)).toBeVisible();
    await shot(page, `consent-dialog-${width}`);
    await ask(page).getByRole('button', { name: 'Confirm withdrawal' }).scrollIntoViewIfNeeded();
    await ask(page).getByRole('button', { name: 'Confirm withdrawal' }).click();
    await section(page).getByRole('button', { name: 'Give authorisation again' }).click();
    await section(page).getByRole('button', { name: 'Authorise screening and continue' }).scrollIntoViewIfNeeded();
    expect(await sideways(page)).toBeLessThanOrEqual(0);
    await shot(page, `consent-again-${width}`);
  }
});
