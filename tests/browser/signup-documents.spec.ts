import type { Page, Route } from '@playwright/test';
import { crc32, deflateSync } from 'node:zlib';
import { test, expect, signInFake } from './fixtures';
import { audit, blocking, PHONE } from './mobile';

// SIGN-UP AUTOMATION, STAGES 0 TO 2 (CEO, 28 Nov 2026), in a real browser on a finished build, with a database answered by this file (nothing real
// is called): "Are you studying to teach?" and the proof it makes required; the safeguarding module inside sign-up; a photo too small to read is
// refused before anything is sent; a readable one is shown first and sent only on the second press; and the Teach screen says what is missing.
test.use({ viewport: PHONE });

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';

// A grey PNG made here: `stripes` gives it sharp edges, as a page of writing has.
function png(width: number, height: number, stripes: boolean): Buffer {
  const raw = Buffer.alloc((width + 1) * height);
  for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) raw[y * (width + 1) + 1 + x] = stripes && Math.floor(x / 4) % 2 === 0 ? 40 : 215;
  const chunk = (type: string, data: Buffer) => {
    const head = Buffer.alloc(4);
    head.writeUInt32BE(data.length);
    const body = Buffer.concat([Buffer.from(type), data]);
    const sum = Buffer.alloc(4);
    sum.writeUInt32BE(crc32(body) >>> 0);
    return Buffer.concat([head, body, sum]);
  };
  const header = Buffer.alloc(13);
  header.writeUInt32BE(width, 0);
  header.writeUInt32BE(height, 4);
  header[8] = 8;   // bits
  header[9] = 0;   // grey
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', header), chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}

interface Doc { id: string; document_type: string; document_url: string; status: string; admin_notes: null; issued_on: string | null; uploaded_at: string }

async function answer(page: Page, module7 = true, oneUpload = false, consent = '2026-11-30') {
  const state = { studying: null as boolean | null, documents: [] as Doc[], uploads: [] as string[], consent, agreed: [] as string[] };
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const request = route.request();
    const url = request.url();
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    if (/\/storage\/v1\/object\//.test(url)) {
      if (request.method() === 'POST') state.uploads.push(url);
      return route.fulfill(json({ Key: 'k', Id: 'i' }));
    }
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Browser Test', role: 'tutor', avatar_url: null }]));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('2004-05-05'));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'set_my_studying_to_teach') {
      state.studying = (JSON.parse(request.postData() ?? '{}') as { p_studying: boolean }).p_studying;
      return route.fulfill({ status: 204, headers: CORS, body: '' });
    }
    if (rpc === 'my_verification_checklist') return route.fulfill(json({ verified: false, ready: false, track: 'beginner', reasons: ['police_missing', 'identity_not_verified'], police: null }));
    if (rpc === 'record_my_documents_consent') {
      state.consent = (JSON.parse(request.postData() ?? '{}') as { p_version: string }).p_version;
      state.agreed.push(state.consent);
      return route.fulfill({ status: 204, headers: CORS, body: '' });
    }
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'beginner', grandfathered: false, consented_at: '2026-11-29T08:00:00Z', consent_version: state.consent, studying_to_teach: state.studying }));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) {
      return route.fulfill(json({ id: ME, headline: 'Maths', hourly_rate: 50, currency_code: 'ZAR', is_verified: false, onboarding_status: 'pending_academic', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: true, current_sub_tier_id: null, repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Browser Test', avatar_url: null }, tutor_subject_competencies: [], tier_definitions: null, schools_institutions: null }));
    }
    if (/\/rest\/v1\/tutor_verification_documents/.test(url)) {
      if (request.method() === 'POST') {
        const body = JSON.parse(request.postData() ?? '{}') as { document_type: string; document_url: string; issued_on: string | null };
        state.documents.push({ id: `d${state.documents.length}`, status: 'pending', admin_notes: null, uploaded_at: '2026-11-29T09:00:00Z', ...body });
        return route.fulfill(json([{ id: `d${state.documents.length - 1}` }], 201));
      }
      return route.fulfill(json(state.documents));
    }
    if (/\/rest\/v1\/tier1_modules/.test(url)) return route.fulfill(json([{ module: 7, title: 'Safeguarding', kind: 'self_paced', needs_check: true, summary: 'Keeping learners safe', content: 'Never meet a learner alone without the parent knowing.' }]));
    if (rpc === 'tier1_module_check') return route.fulfill(json([]));
    if (rpc === 'module7_offered') return route.fulfill(json(module7));
    if (rpc === 'signup_one_upload_open') return route.fulfill(json(oneUpload));
    return route.fulfill(json(/\/rpc\//.test(url) ? null : []));
  });
  return state;
}

test('the documents page: the study question, the safeguarding module, and a photo that is checked and shown before it is sent', async ({ page, problems }) => {
  const state = await answer(page);
  await page.goto('/tutor-documents');
  const question = page.locator('[data-study-question]');
  await expect(question).toBeVisible({ timeout: 15_000 });
  await expect(page.getByText('Answer “Are you studying to teach?” to finish.')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Submit my documents' })).toBeDisabled();
  await question.getByLabel('Yes, I am studying to teach').check();
  await expect(page.getByRole('region', { name: 'Proof that you are studying to teach' })).toContainText('Required');
  expect(state.studying).toBe(true);

  const safeguarding = page.locator('[data-safeguarding]');
  await safeguarding.getByRole('button', { name: 'Read it and answer the check' }).click();
  await expect(safeguarding).toContainText('Never meet a learner alone');

  const id = page.getByRole('region', { name: 'ID or passport' });
  await page.locator('#file-identity').setInputFiles({ name: 'tiny.png', mimeType: 'image/png', buffer: png(240, 160, true) });
  await expect(id.getByRole('alert')).toContainText('too small');
  expect(state.uploads).toEqual([]);

  await page.locator('#file-identity').setInputFiles({ name: 'blank.png', mimeType: 'image/png', buffer: png(1600, 1200, false) });
  await expect(id.getByRole('alert')).toContainText('looks blank');
  expect(state.uploads).toEqual([]);

  await page.locator('#file-identity').setInputFiles({ name: 'id.png', mimeType: 'image/png', buffer: png(1600, 1200, true) });
  const preview = id.locator('[data-photo-preview]');
  await expect(preview).toBeVisible();
  await expect(preview.getByRole('img', { name: 'The picture you are about to send' })).toBeVisible();
  expect(state.uploads).toEqual([]);
  const record = await audit(page, 'signup-documents-preview');
  expect(blocking(record), 'documents page with a preview: no overflow, no small target, no axe violation').toEqual([]);

  await preview.getByRole('button', { name: 'Yes, send this picture' }).click();
  await expect(id).toContainText('Waiting for review');
  await expect(preview).toHaveCount(0);
  expect(state.uploads.length).toBe(1);
  expect(state.documents.map((d) => d.document_type)).toEqual(['identity_doc']);
  expect(state.documents[0].document_url).toMatch(new RegExp(`^${ME}/[0-9a-f-]+\\.jpg$`));
  expect(problems.pageErrors).toEqual([]);
  expect(problems.cspViolations).toEqual([]);
});

test('while Module 7 is not offered the documents page shows nothing of it', async ({ page, problems }) => {
  await answer(page, false);
  await page.goto('/tutor-documents');
  await expect(page.locator('[data-study-question]')).toBeVisible({ timeout: 15_000 });
  await page.waitForLoadState('networkidle');
  await expect(page.locator('[data-safeguarding]')).toHaveCount(0);
  await expect(page.getByText(/Module 7|safeguarding/i)).toHaveCount(0);
  expect(problems.pageErrors).toEqual([]);
});

test('the Teach screen of an applicant says what is missing and what is being checked', async ({ page, problems }) => {
  await answer(page);
  await page.addInitScript((me) => sessionStorage.setItem('tutorlage.tutorOnboarding.skippedFor', me), ME);
  await page.goto('/');
  await page.getByRole('button', { name: 'Teach', exact: true }).first().click();
  const card = page.locator('[data-tutor-status]');
  await expect(card).toBeVisible({ timeout: 15_000 });
  await expect(card).toContainText('Upload your police check document (SAPS 69(i) fingerprint report or police clearance certificate).');
  await expect(card).toContainText('Your ID or passport is waiting to be checked.');
  await expect(card.getByRole('link', { name: 'Open your documents' })).toHaveAttribute('href', '/tutor-documents');
  expect(problems.pageErrors).toEqual([]);
});

// ONE UPLOAD FOR EDUCATION STUDENTS (PM line 125, plan item D3), switched on by the database.
test('switched on, a student is asked for the proof of study and not for results; answering no brings results back', async ({ page, problems }) => {
  await answer(page, false, true);
  await page.goto('/tutor-documents');
  const question = page.locator('[data-study-question]');
  await question.getByLabel('Yes, I am studying to teach').check({ timeout: 15_000 });
  const study = page.getByRole('region', { name: 'Proof that you are studying to teach' });
  await expect(study).toContainText('It also counts as your results record, so this one upload is enough.');
  await expect(page.locator('#file-results')).toHaveCount(0);
  await expect(page.locator('#file-identity')).toHaveCount(1);
  expect(blocking(await audit(page, 'signup-one-upload'))).toEqual([]);
  await question.getByLabel('No', { exact: true }).check();
  await expect(page.locator('#file-results')).toHaveCount(1);
  await expect(study).toHaveCount(0);
  expect(problems.pageErrors).toEqual([]);
});

test('switched off, a student is asked for both', async ({ page }) => {
  await answer(page, false, false);
  await page.goto('/tutor-documents');
  await page.locator('[data-study-question]').getByLabel('Yes, I am studying to teach').check({ timeout: 15_000 });
  await expect(page.getByRole('region', { name: 'Proof that you are studying to teach' })).toBeVisible();
  await expect(page.locator('#file-results')).toHaveCount(1);
});

test('a tutor who agreed to the earlier wording: no software check on a photo, asked for the new consent, and checks follow only after it', async ({ page, problems }) => {
  const state = await answer(page, false, false, '2026-10-17');
  await page.goto('/tutor-documents');
  await expect(page.locator('[data-earlier-consent]')).toContainText('If you do not, nothing changes: a person checks your documents.', { timeout: 15_000 });
  const box = page.getByRole('checkbox', { name: /keep these documents/ });
  await expect(box).not.toBeChecked();
  const id = page.getByRole('region', { name: 'ID or passport' });
  // a picture the check would refuse goes straight to the person, and nothing is shown to confirm
  await page.locator('#file-identity').setInputFiles({ name: 'blank.png', mimeType: 'image/png', buffer: png(1600, 1200, false) });
  await expect(id).toContainText('Waiting for review');
  await expect(id.locator('[data-photo-preview]')).toHaveCount(0);
  expect(state.uploads.length).toBe(1);
  expect(state.agreed).toEqual([]);
  expect(blocking(await audit(page, 'signup-documents-earlier-consent'))).toEqual([]);
  await box.click();  // it ticks once the agreement is saved
  await expect(page.locator('[data-earlier-consent]')).toHaveCount(0);
  await expect(box).toBeChecked();
  expect(state.agreed).toEqual(['2026-11-30']);
  expect(problems.pageErrors).toEqual([]);
});

