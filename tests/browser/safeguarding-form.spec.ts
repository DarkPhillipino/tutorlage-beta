import { mkdirSync } from 'node:fs';
import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake, screenSizes } from './fixtures';

// SAFEGUARDING PHASE 2 (PM lines 187 (d), (e), 191 (a) and 198 (a)): the card on the Teaching page and the five-step form at /safeguarding, on a finished build with a made-up tutor.
// Every database and server answer is given here, in the shapes the real functions returned on the dev database (rolled back, 14 Dec 2026). No real data and
// no real document anywhere. With SAFEGUARDING_SHOTS=<folder> the pictures are saved there.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const AT = '2026-12-14T07:00:00.000000+00:00';
const SHOTS = process.env.SAFEGUARDING_SHOTS;
const SIZES = screenSizes([[375, 812], [1280, 585], [1920, 1080]]);
const AUTH_BODY = "Tutorlage facilitates independent tutoring and coaching services. Depending on the services I intend to provide and the recipients I intend to teach, applicable safeguarding verification may be required.\n\nI authorise Tutorlage and its appropriately authorised representatives, where legally permitted, to collect and process the information and documentation necessary for applicable screening enquiries, prepare and submit authorised applications concerning my particulars, receive information where disclosure is legally permitted, and assess the relevant verification outcomes for the purpose of determining my tutoring eligibility.\n\nI confirm that the information and documentation I provide are accurate to the best of my knowledge.\n\nI understand that incomplete verification may restrict the recipients I am permitted to teach.\n\nI understand that this authorisation does not grant Tutorlage unrestricted access to confidential government registers or permit processing beyond applicable law.\n\nMy information will be handled in accordance with Tutorlage's approved privacy notice and applicable South African legislation.";

type Doc = { id: string; role: string; status: string; file_name: string; bytes: number | null; mime: string | null; uploaded_at: string; reused: boolean; note: null };
type World = {
  open: boolean; approved: boolean; docs: Doc[]; particulars: Record<string, unknown> | null; status: string | null; authorisation: Record<string, unknown> | null;
  corrections: Record<string, unknown>[]; calls: { name: string; body: any }[]; n: number;
};
const world = (over: Partial<World> = {}): World => ({ open: true, approved: true, docs: [], particulars: null, status: null, authorisation: null, corrections: [], calls: [], n: 0, ...over });

function missingFor(w: World): string[] {
  const p = w.particulars ?? {};
  const has = (k: string) => p[k] !== undefined && p[k] !== null && p[k] !== '';
  const out: string[] = [];
  if (!has('title')) out.push('title');
  if (p.has_other_names === undefined || p.has_other_names === null) out.push('other_names');
  if (!has('occupation')) out.push('occupation');
  if (!has('drivers_licence_number') && !p.no_drivers_licence) out.push('drivers_licence');
  if (!has('residential_address')) out.push('residential_address');
  if (!has('postal_address') && !p.postal_same_as_residential) out.push('postal_address');
  if (!w.docs.some((d) => d.role === 'CERTIFIED_IDENTITY_DOCUMENT')) out.push('certified_identity_document');
  if (!w.authorisation) out.push('authorisation');
  return out;
}

function state(w: World) {
  if (!w.open) return { open: false };
  return {
    open: true,
    case: w.status ? { reference: 'TL-SG-000123', status: w.status, submitted_at: w.particulars?.submitted_at ?? null } : null,
    account: { full_name: 'Tessa Madeup', email: 'tessa.madeup@example.invalid', phone_number: '081 234 5678', date_of_birth: '1996-05-05', age: 30, identity_verified: true },
    particulars: w.particulars,
    fields: [],
    pathways: [{ type: 'NRSO_FORM_8_ORGANISATION', status: 'APPROVED' }, { type: 'NCPR_FORM_29_ORGANISATION', status: 'APPROVED' }],
    documents: w.docs,
    on_file: [
      { id: 'old-id', type: 'identity_doc', status: 'verified', uploaded_at: AT, issued_on: null, in_use: w.docs.some((d) => d.reused && d.role === 'CERTIFIED_IDENTITY_DOCUMENT') },
      { id: 'old-police', type: 'police_clearance', status: 'verified', uploaded_at: AT, issued_on: '2026-11-14', in_use: false },
    ],
    authorisation_text: { version: 1, title: 'Tutorlage Safeguarding Screening Authorisation', body: AUTH_BODY, approved: w.approved },
    authorisation: w.authorisation,
    corrections: w.corrections,
    missing: missingFor(w),
    limits: { max_bytes: 10485760, max_files: 5 },
  };
}

async function open(page: Page, w: World) {
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request();
    const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (rpc === 'safeguarding_enforcement_on') return route.fulfill(json(false)); // phase 1's switch: OFF throughout this file
    if (rpc && /safeguarding/.test(rpc)) {
      const body = req.postDataJSON() ?? {};
      w.calls.push({ name: rpc, body });
      if (rpc === 'my_safeguarding_form') return route.fulfill(json(state(w)));
      if (rpc === 'save_my_safeguarding_particulars') {
        w.particulars = { other_surnames: [], aliases: [], postal_same_as_residential: false, ...(w.particulars ?? {}), ...body.p_particulars, last_step: body.p_step, saved_at: AT };
        w.status = w.status ?? 'AWAITING_TUTOR_INFORMATION';
        return route.fulfill(json({ saved_at: AT, last_step: body.p_step }));
      }
      if (rpc === 'reuse_my_document_for_safeguarding') {
        const doc: Doc = { id: `doc-${++w.n}`, role: body.p_as, status: 'pending', file_name: 'File already on your account', bytes: 4096, mime: null, uploaded_at: AT, reused: true, note: null };
        w.docs.push(doc);
        return route.fulfill(json(doc));
      }
      if (rpc === 'accept_my_safeguarding_authorisation') {
        w.authorisation = { version: body.p_version, accepted_at: AT, typed_full_name: body.p_typed_full_name };
        return route.fulfill(json({ ...w.authorisation, matches_account: true }));
      }
      if (rpc === 'submit_my_safeguarding_information') {
        const missing = missingFor(w);
        if (missing.length) return route.fulfill(json({ submitted: false, missing }));
        w.particulars = { ...w.particulars, submitted_at: AT };
        w.status = w.docs.some((d) => d.role === 'SAPS_69I_REPORT') ? 'INFORMATION_RECEIVED' : 'AWAITING_FINGERPRINT_REPORT';
        return route.fulfill(json({ submitted: true, status: w.status, missing: [], reference: 'TL-SG-000123' }));
      }
      if (rpc === 'respond_my_safeguarding_correction') {
        w.corrections = w.corrections.map((c) => (c.id === body.p_request ? { ...c, status: 'RESPONDED', tutor_response: body.p_response } : c));
        return route.fulfill(json(null));
      }
      return route.fulfill(json('request-id'));
    }
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1996-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (rpc === 'my_price_options') return route.fulfill(json({ open: false }));
    if (rpc === 'wallet_open') return route.fulfill(json(false));
    if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: 'TESSA', can_be_public: true, is_public: false }));
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Tessa Madeup', role: 'tutor', avatar_url: null }]));
    if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) {
      return route.fulfill(json({ id: ME, headline: 'Maths Tutor', hourly_rate: 100, currency_code: 'ZAR', is_verified: false, onboarding_status: 'pending', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: '2C', repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Tessa Madeup', avatar_url: null }, tutor_subject_competencies: [{ id: 's1', subject_name: 'Mathematics', curriculum: 'CAPS', min_grade_level: 'Grade 8', max_grade_level: 'Grade 10', verification_status: 'verified' }], tier_definitions: { id: 2, public_name: 'Student Teacher', min_rate: 200, max_rate: 300 }, schools_institutions: null }));
    }
    if (/\/rest\/v1\/tutor_availability/.test(url)) return route.fulfill(json([{ id: 'a1', day_of_week: 1, start_time: '09:00:00', end_time: '17:00:00' }]));
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
    return route.fulfill(json(rpc ? null : []));
  });
  // The upload and remove routes of the server (server/safeguardingUploads.ts has its own tests).
  await page.route(/\/api\/safeguarding\/documents/, async (route: Route) => {
    const req = route.request();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const removeId = /documents\/([^/]+)\/remove/.exec(req.url())?.[1];
    if (removeId) {
      w.calls.push({ name: 'remove', body: removeId });
      w.docs = w.docs.filter((d) => d.id !== removeId);
      return route.fulfill(json({ removed: true }));
    }
    const h = req.headers();
    w.calls.push({ name: 'upload', body: { type: h['x-document-type'], name: decodeURIComponent(h['x-file-name'] ?? '') } });
    const doc: Doc = { id: `doc-${++w.n}`, role: h['x-document-type'], status: 'pending', file_name: decodeURIComponent(h['x-file-name'] ?? 'file.pdf'), bytes: 48_213, mime: 'application/pdf', uploaded_at: AT, reused: false, note: null };
    w.docs.push(doc);
    return route.fulfill(json({ document: doc }));
  });
}

// Where the card lives (PM line 198): the Teaching page's Profile & verification tab.
const CARD_TAB = '/teaching?tab=profile-verification';
const profileTab = (page: Page) => page.locator('[data-tab-panel="profile-verification"]');
const sideways = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
const pdf = (name: string) => ({ name, mimeType: 'application/pdf', buffer: Buffer.from('%PDF-1.4\n% made-up test file, not a document\n%%EOF') });
const form = (page: Page) => page.locator('[data-safeguarding-form]');
const stepButton = (page: Page, n: number) => page.getByRole('navigation', { name: 'Form steps' }).getByRole('button').nth(n - 1);
async function shot(page: Page, name: string, fullPage = true) {
  if (!SHOTS) return;
  mkdirSync(SHOTS, { recursive: true });
  await page.screenshot({ path: `${SHOTS}/${name}.png`, fullPage });
}
const real = (errors: string[]) => errors.filter((e) => !/status of 404/.test(e));
// WebKit reports a request cut off by leaving the page as a page error (as in leftovers.spec.ts).
const crashes = (errors: string[]) => errors.filter((e) => !/due to access control checks/.test(e));

test('switch OFF: neither the dashboard nor the Teaching page has a safeguarding card, and the form address is "not found"', async ({ page, problems }) => {
  const w = world({ open: false });
  await open(page, w);
  await page.goto('/');
  await expect(page.locator('[data-tutor-dashboard]')).toBeVisible({ timeout: 15_000 });
  await expect(page.locator('[data-safeguarding-card]')).toHaveCount(0);
  // let the dashboard finish loading first: leaving while it loads cancels its reads, which Safari logs as errors
  await page.waitForLoadState('networkidle');
  await page.goto(CARD_TAB);
  await expect(profileTab(page)).toBeVisible({ timeout: 15_000 });
  await expect.poll(() => w.calls.filter((c) => c.name === 'my_safeguarding_form').length).toBeGreaterThan(0);
  await expect(page.locator('[data-safeguarding-card]')).toHaveCount(0);
  await expect(page.locator('body')).not.toContainText(/safeguarding/i);
  await page.goto('/safeguarding');
  await expect(page.getByRole('heading', { name: "We can't find that page" })).toBeVisible({ timeout: 15_000 });
  await expect(form(page)).toHaveCount(0);
  // nothing but the two questions whether there is anything to show (the checklist's and the form's): no save, no file
  expect([...new Set(w.calls.map((c) => c.name))].sort()).toEqual(['my_safeguarding_dashboard', 'my_safeguarding_form']);
  expect(crashes(problems.pageErrors)).toEqual([]);
  expect(real(problems.consoleErrors)).toEqual([]);
});

test('switch ON: a tutor goes from the Teaching page card through all five steps and submits', async ({ page, problems }) => {
  const w = world();
  await open(page, w);
  await page.goto(CARD_TAB);
  await profileTab(page).locator('[data-safeguarding-card]').getByRole('button', { name: 'Continue' }).click({ timeout: 15_000 });
  await expect(page).toHaveURL(/\/safeguarding$/);
  await expect(page.getByRole('heading', { name: 'Safeguarding verification' })).toBeVisible();
  // the tutor's frame as on the other tutor screens (top bar with the bell), and no free-text suggestion box under a form of personal details
  await expect(page.getByRole('banner').getByRole('button', { name: /notification/i })).toBeVisible();
  await expect(page.getByText('Something you would like Tutorlage to do')).toHaveCount(0);

  // 1. from the account, read only; no identity number field anywhere
  await expect(form(page)).toContainText('Tessa Madeup');
  await expect(form(page)).toContainText('1996-05-05 (age 30)');
  await expect(form(page).locator('input')).toHaveCount(0);

  // 2. particulars: saved as the tutor types
  await page.getByRole('button', { name: 'Save and continue' }).click();
  await page.getByLabel('Title').selectOption('Ms');
  await page.getByLabel('Profession or trade').fill('Student teacher');
  await page.getByLabel('Cell number').fill('12');
  await expect(form(page)).toContainText('Enter a phone number with 9 to 20 digits.');
  await page.getByLabel('Cell number').fill('081 234 5678');
  await page.getByLabel('No', { exact: true }).check();
  await page.getByLabel("I do not have a driver's licence").check();
  const home = page.getByRole('group', { name: 'Residential address' });
  await home.getByLabel('Street address').fill('1 Test Street');
  await home.getByLabel('Suburb').fill('Testville');
  await home.getByLabel('City or town').fill('Testburg');
  await home.getByLabel('Province').selectOption('Gauteng');
  await home.getByLabel('Postal code').fill('0001');
  await home.getByLabel('Country').fill('South Africa');
  await page.getByLabel('Same as residential address').check();
  await expect(form(page)).toContainText('Saved', { timeout: 10_000 });
  await expect.poll(() => (w.particulars as any)?.residential_address?.country).toBe('South Africa');
  await expect.poll(() => (w.particulars as any)?.postal_same_as_residential).toBe(true);
  // nothing typed is kept in the browser: only the step number
  const kept = await page.evaluate(() => JSON.stringify({ ...localStorage, ...sessionStorage }));
  for (const word of ['Test Street', 'Student teacher', '081 234', 'Testville']) expect(kept).not.toContain(word);
  expect(await page.evaluate(() => localStorage.getItem('tutorlage.safeguarding.step'))).toBe('2');

  // 3. documents: the exact s26 wording, no SAPS 365 upload, nothing about Huru
  await page.getByRole('button', { name: 'Save and continue' }).click();
  await expect(form(page)).toContainText('SAPS fingerprint clearance report');
  await expect(form(page)).toContainText('This is different from the standard SAPS 365 Police Clearance Certificate.');
  await expect(form(page)).not.toContainText(/huru/i);
  await expect(page.locator('[data-doc-card]')).toHaveCount(4);
  const idCard = page.locator('[data-doc-card="CERTIFIED_IDENTITY_DOCUMENT"]');
  const saps = page.locator('[data-doc-card="SAPS_69I_REPORT"]');
  await saps.locator('input[type=file]').setInputFiles({ name: 'notes.txt', mimeType: 'text/plain', buffer: Buffer.from('not a document') });
  await expect(saps).toContainText('Upload a PDF, JPG or PNG file.');
  await saps.locator('input[type=file]').setInputFiles({ name: 'huge.pdf', mimeType: 'application/pdf', buffer: Buffer.alloc(10 * 1024 * 1024 + 1) });
  await expect(saps).toContainText('This file is larger than 10 MB.');
  expect(w.calls.filter((c) => c.name === 'upload')).toHaveLength(0);
  await saps.locator('input[type=file]').setInputFiles(pdf('made-up fingerprint report.pdf'));
  await expect(saps).toContainText('made-up fingerprint report.pdf');
  await expect(saps).toContainText('Received, not yet checked');
  await saps.getByRole('button', { name: 'Remove made-up fingerprint report.pdf' }).click();
  await expect(saps).not.toContainText('made-up fingerprint report.pdf');
  await saps.locator('input[type=file]').setInputFiles(pdf('made-up 69i report.pdf'));
  await expect(saps).toContainText('made-up 69i report.pdf');
  await idCard.getByRole('button', { name: 'Use the one on my account' }).click();
  await expect(idCard).toContainText('from your account');

  // 4. authorisation: nothing ticked beforehand; both ticks and the typed name are needed
  await page.getByRole('button', { name: 'Save and continue' }).click();
  const accept = page.getByRole('button', { name: 'Authorise screening and continue' });
  await expect(accept).toBeDisabled();
  // nothing else on the step leads past the authorisation
  await expect(page.getByRole('button', { name: 'Save and continue' })).toHaveCount(0);
  for (const box of await form(page).getByRole('checkbox').all()) await expect(box).not.toBeChecked();
  await form(page).getByRole('checkbox').nth(0).check();
  await page.getByLabel('Type your full name').fill('Tessa Madeup');
  await expect(accept).toBeDisabled();
  await form(page).getByRole('checkbox').nth(1).check();
  await accept.click();

  // 5. review and submit: accepting goes straight on, and step 4 then shows what was accepted
  await expect(form(page)).toContainText('Review and submit');
  await stepButton(page, 4).click();
  await expect(form(page)).toContainText('You accepted version 1 as “Tessa Madeup”');
  await stepButton(page, 5).click();
  await expect(form(page)).toContainText('Review and submit');
  await expect(form(page)).toContainText('Screening checks this is for: NRSO (Form 8) and Child Protection Register (Form 29)');
  await expect(form(page)).not.toContainText(': ready');
  await page.getByRole('button', { name: 'Submit safeguarding information' }).click();
  await expect(form(page)).toContainText('Your information has been received.');
  await expect(form(page)).toContainText('does not mean an application has been sent');
  await expect(form(page)).toContainText('TL-SG-000123');
  await stepButton(page, 2).click();
  await expect(page.getByLabel('Title')).toBeDisabled();
  await expect(form(page)).toContainText('Your information was submitted.');
  await page.getByRole('button', { name: '← Back to profile and verification' }).click();
  await expect(page.locator('[data-safeguarding-card]').getByRole('button', { name: 'View' })).toBeVisible({ timeout: 15_000 });
  expect(crashes(problems.pageErrors)).toEqual([]);
  expect(real(problems.consoleErrors)).toEqual([]);
});

test('before submission the review step lists what is missing and jumps to it; an unapproved wording cannot be accepted', async ({ page, problems }) => {
  const w = world({ approved: false });
  await open(page, w);
  await page.goto('/safeguarding');
  await expect(page.getByRole('heading', { name: 'Safeguarding verification' })).toBeVisible({ timeout: 15_000 });
  await stepButton(page, 5).click();
  await expect(form(page)).toContainText('Still needed before you can submit:');
  await page.getByRole('button', { name: 'Your residential address' }).click();
  await expect(page.getByRole('group', { name: 'Residential address' })).toBeVisible();
  await stepButton(page, 4).click();
  await expect(form(page)).toContainText('This wording is being finalised.');
  await expect(page.getByRole('button', { name: 'Authorise screening and continue' })).toHaveCount(0);
  await stepButton(page, 5).click();
  await page.getByRole('button', { name: 'Submit safeguarding information' }).click();
  await expect(form(page)).not.toContainText('Your information has been received.');
  expect(crashes(problems.pageErrors)).toEqual([]);
});

test('an officer\'s request: the card says so, the form shows the words and takes an answer, and the locked part opens', async ({ page, problems }) => {
  const w = world({
    status: 'AWAITING_TUTOR_INFORMATION',
    particulars: { title: 'Ms', occupation: 'Student teacher', has_other_names: false, other_surnames: [], aliases: [], no_drivers_licence: true, cell_number: '081 234 5678', residential_address: { street: '1 Test Street' }, postal_same_as_residential: true, saved_at: AT, submitted_at: AT },
    corrections: [{ id: 'c1', direction: 'officer_to_tutor', section: 'particulars', document_type: null, document_role: null, message: 'Please add your postal code.', status: 'OPEN', tutor_response: null, requested_at: AT }],
  });
  await open(page, w);
  await page.goto(CARD_TAB);
  await expect(page.locator('[data-safeguarding-card]')).toContainText('Tutorlage asked you to check', { timeout: 15_000 });
  await page.getByRole('button', { name: 'Check what to change' }).click();
  await expect(form(page)).toContainText('Please add your postal code.');
  await stepButton(page, 2).click();
  await expect(page.getByLabel('Title')).toBeEnabled();
  await page.getByLabel('Your answer (after you have made the change)').fill('Added.');
  await page.getByRole('button', { name: 'Send answer' }).click();
  await expect(form(page)).not.toContainText('Tutorlage asked you to check');
  expect(w.calls.find((c) => c.name === 'respond_my_safeguarding_correction')?.body).toEqual({ p_request: 'c1', p_response: 'Added.' });
  expect(crashes(problems.pageErrors)).toEqual([]);
});

test('pictures and fit at 375, 1280x585 and 1920x1080: the card and each step, nothing scrolls sideways', async ({ page }) => {
  test.setTimeout(120_000);
  const w = world();
  await open(page, w);
  for (const [width, height] of SIZES) {
    Object.assign(w, world({ calls: w.calls }));
    await page.setViewportSize({ width, height });
    await page.goto(CARD_TAB);
    await page.evaluate(() => localStorage.removeItem('tutorlage.safeguarding.step'));
    await expect(page.locator('[data-safeguarding-card]')).toBeVisible({ timeout: 15_000 });
    expect(await sideways(page)).toBe(0);
    await shot(page, `${width}-0-card`, false);
    await page.locator('[data-safeguarding-card]').getByRole('button').click();
    await expect(page.getByRole('heading', { name: 'Safeguarding verification' })).toBeVisible();
    for (let step = 1; step <= 5; step += 1) {
      // by step 3 a document is on the SAPS card, and by step 5 the authorisation is accepted, so the pictures show filled states
      if (step === 3) w.docs = [{ id: 'doc-a', role: 'SAPS_69I_REPORT', status: 'pending', file_name: 'made-up 69i report.pdf', bytes: 48_213, mime: 'application/pdf', uploaded_at: AT, reused: false, note: null }];
      if (step === 5) w.authorisation = { version: 1, accepted_at: AT, typed_full_name: 'Tessa Madeup' };
      if (step === 3 || step === 5) await page.reload();
      await stepButton(page, step).click();
      await expect(form(page)).toContainText(`Step ${step} of 5`);
      expect(await sideways(page)).toBe(0);
      await shot(page, `${width}-${step}-full`);
      if (width > 375) await shot(page, `${width}-${step}-screen`, false);
    }
  }
});
