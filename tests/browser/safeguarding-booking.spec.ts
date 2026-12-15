import { mkdirSync } from 'node:fs';
import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake, screenSizes } from './fixtures';

// SAFEGUARDING PHASE 5 (15 Dec 2026): what a visitor sees on a tutor's page and booking page while the tutor's checks are or are not complete, and the tutor's
// "Report an issue" in a booked lesson's room. A finished build with made-up people; every answer of the database, the room server and the live channel is given here.
// With SAFEGUARDING_SHOTS=<folder> the pictures are saved there.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const SHOTS = process.env.SAFEGUARDING_SHOTS;
const SIZES = screenSizes([[375, 812], [1280, 585], [1920, 1080]]);
const ME = '00000000-0000-4000-8000-000000000001';

const PAGE = {
  code: 'TESSA', first_name: 'Tessa', level_id: '2C', level_name: 'Academic Mentors', tier_line: null, price: 280, currency: 'ZAR',
  basis: { kind: 'credential', label: 'Student teacher enrolled in a B.Ed or PGCE (proof of enrolment)' }, discount: null,
  subjects: [{ subject: 'English Home Language', min_grade: 'Grade 1', max_grade: 'Grade 12' }, { subject: 'Geography', min_grade: 'Grade 8', max_grade: 'Grade 12' }],
  hours: 'Saturday and Sunday, 8am to 5pm', photo: null,
};

async function shot(page: Page, name: string, w: number) {
  if (!SHOTS) return;
  mkdirSync(SHOTS, { recursive: true });
  // A dialog is fixed to the window: its picture is of the window, not the whole page.
  await page.screenshot({ path: `${SHOTS}/${name}-${w}.png`, fullPage: !name.startsWith('room') });
}
const sideways = (page: Page) => page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);

async function publicWorld(page: Page, tutor: Record<string, unknown>) {
  await page.route(/\.(supabase\.co|workers\.dev)\//, (route) => {
    const url = route.request().url();
    if (route.request().method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    if (/\/rpc\/public_tutor_page/.test(url)) return route.fulfill(json({ ...PAGE, ...tutor }));
    return route.fulfill(json(/\/rpc\//.test(url) ? null : []));
  });
}

test('a tutor whose checks are not complete: says so in words, no Book action anywhere, hours without an empty box', async ({ page, problems }) => {
  await publicWorld(page, { safeguarding: 'pending', taking_requests: false });
  for (const [w, h] of SIZES) {
    await page.setViewportSize({ width: w, height: h });
    await page.goto('/t/TESSA');
    const notice = page.locator('[data-safeguarding="pending"]');
    await expect(notice).toContainText('Currently completing verification.', { timeout: 15_000 });
    await expect(page.getByRole('link', { name: /Book/ })).toHaveCount(0);
    await expect(page.getByRole('button', { name: /Book/ })).toHaveCount(0);
    await expect(page.locator('[data-hours-note]')).toHaveCount(0);
    await expect(page.locator('body')).not.toContainText(/has not set working hours|police|criminal|offen[cs]e/i);
    expect(await sideways(page)).toBe(0);
    await shot(page, 'public-pending', w);
  }
  // On a phone, scrolled past the notice, the bottom bar says the same and offers nothing to press.
  await page.setViewportSize({ width: 375, height: 700 });
  await page.goto('/t/TESSA');
  await page.locator('[data-hours]').scrollIntoViewIfNeeded();
  await page.evaluate(() => window.scrollTo(0, document.body.scrollHeight));   // an iPhone has no mouse wheel
  await expect(page.getByText('Not yet available for bookings')).toBeVisible();
  expect(problems.pageErrors).toEqual([]);
  expect(problems.cspViolations).toEqual([]);
});

test('a tutor whose checks are complete: the mark with its limits, and Book as before', async ({ page }) => {
  await publicWorld(page, { safeguarding: 'complete', taking_requests: true });
  for (const [w, h] of SIZES) {
    await page.setViewportSize({ width: w, height: h });
    await page.goto('/t/TESSA');
    const mark = page.locator('[data-safeguarding="complete"]');
    await expect(mark).toContainText('Available for eligible bookings.', { timeout: 15_000 });
    await expect(page.getByRole('link', { name: 'Book a lesson' }).first()).toBeVisible();
    await mark.getByText('Safeguarding checks completed').click();
    await expect(mark.locator('details p').first()).toBeVisible();
    await expect(page.locator('[data-hours-note]')).toHaveCount(1);
    expect(await sideways(page)).toBe(0);
    await shot(page, 'public-complete', w);
  }
});

test('nothing changes while the safeguarding rule is off: no notice, no mark', async ({ page }) => {
  await publicWorld(page, { taking_requests: true });
  await page.goto('/t/TESSA');
  await expect(page.getByRole('link', { name: 'Book a lesson' }).first()).toBeVisible({ timeout: 15_000 });
  await expect(page.locator('[data-safeguarding]')).toHaveCount(0);
});

test('the booking page of a tutor whose checks are not complete: the notice and the way back, no form and no price', async ({ page }) => {
  await signInFake(page);
  await page.route(/\.(supabase\.co|workers\.dev)\//, (route: Route) => {
    const req = route.request();
    const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    if (/\/rpc\/(public_tutor_page|tutor_booking_page)/.test(url)) return route.fulfill(json({ ...PAGE, safeguarding: 'pending', taking_requests: false, tutor_id: '22222222-2222-4222-8222-222222222222' }));
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Sam Madeup', role: 'student', avatar_url: null }]));
    if (/\/rpc\/my_date_of_birth/.test(url)) return route.fulfill(json('1990-01-01'));
    if (/\/rpc\/my_needs_surname/.test(url)) return route.fulfill(json(false));
    if (/\/rpc\/my_pending_acceptances/.test(url)) return route.fulfill(json([]));
    if (/\/rest\/v1\/grade_levels/.test(url)) return route.fulfill(json([{ name: 'Grade 10' }]));
    return route.fulfill(json(/\/rpc\//.test(url) ? null : []));
  });
  for (const [w, h] of SIZES) {
    await page.setViewportSize({ width: w, height: h });
    await page.goto('/t/TESSA/book');
    await expect(page.locator('[data-safeguarding="pending"]')).toContainText('Currently completing verification.', { timeout: 15_000 });
    await expect(page.locator('#lessonSubject, #lessonTime')).toHaveCount(0);
    await expect(page.locator('body')).not.toContainText(/Choose the subject|R280/);
    await expect(page.getByRole('link', { name: /Back to Tessa/ })).toHaveAttribute('href', '/t/TESSA');
    expect(await sideways(page)).toBe(0);
    await shot(page, 'booking-pending', w);
  }
});

// The room: the join answer, the room's state, and the live channel (every join is answered "ok").
async function roomWorld(page: Page, isHost: boolean, sessionId: string | null, sent: Record<string, unknown>[]) {
  await signInFake(page);
  await page.addInitScript(() => {
    if (navigator.mediaDevices) navigator.mediaDevices.getUserMedia = async () => new MediaStream();
  });
  await page.routeWebSocket(/\/realtime\/v1\/websocket/, (ws) => {
    ws.onMessage((raw) => {
      if (typeof raw !== 'string') return; // the call's own set-up messages: nobody else is here to get them
      const m = JSON.parse(String(raw));
      const [joinRef, ref, topic] = Array.isArray(m) ? m : [m.join_ref, m.ref, m.topic];
      const payload = { status: 'ok', response: {} };
      ws.send(JSON.stringify(Array.isArray(m) ? [joinRef, ref, topic, 'phx_reply', payload] : { join_ref: joinRef, ref, topic, event: 'phx_reply', payload }));
    });
  });
  const people = [{ id: ME, name: 'Tessa Madeup', status: 'admitted', isHost, cameraAllowed: true }];
  const base = { roomId: 'r1', status: 'admitted', isHost, sessionId, maxParticipants: 2, relayOnly: false, cameraAllowed: true, iceServers: [] };
  // The room server is on the site's own address in this build (no VITE_API_BASE_URL), so /api is matched too.
  await page.route(/\.(supabase\.co|workers\.dev)\/|\/api\/rooms/, (route) => {
    const req = route.request();
    const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    if (/\/api\/rooms\/[^/]+\/join/.test(url)) return route.fulfill(json({ ...base, channel: 'room:r1' }));
    if (/\/api\/rooms\/[^/]+\/state/.test(url)) return route.fulfill(json({ ...base, participants: people }));
    if (/\/api\/rooms\/[^/]+\/heartbeat/.test(url)) return route.fulfill(json({ status: 'admitted' }));
    if (/\/api\//.test(url)) return route.fulfill(json({ ok: true }));
    if (/\/rpc\/report_lesson_recipient_concern/.test(url)) {
      sent.push(req.postDataJSON() as Record<string, unknown>);
      return route.fulfill(json('incident-1'));
    }
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Tessa Madeup', role: isHost ? 'tutor' : 'parent', avatar_url: null }]));
    if (/\/rpc\/my_date_of_birth/.test(url)) return route.fulfill(json('1996-05-05'));
    if (/\/rpc\/my_needs_surname/.test(url)) return route.fulfill(json(false));
    if (/\/rpc\/my_pending_acceptances/.test(url)) return route.fulfill(json([]));
    return route.fulfill(json(/\/rpc\//.test(url) ? null : []));
  });
}

test('the tutor of a booked lesson reports a concern: menu, dialog, one report, the lesson ends', async ({ page }) => {
  const sent: Record<string, unknown>[] = [];
  await roomWorld(page, true, '33333333-3333-4333-8333-333333333333', sent);
  for (const [w, h] of SIZES) {
    await page.setViewportSize({ width: w, height: h });
    await page.goto('/room/AB12-CD34');
    await page.locator('[data-report-issue]').click({ timeout: 20_000 });
    await expect(page.locator('[data-report-menu]')).toBeVisible();
    const menu = (await page.locator('[data-report-menu]').boundingBox())!;
    expect(menu.x).toBeGreaterThanOrEqual(0);
    expect(menu.x + menu.width).toBeLessThanOrEqual(w);
    await shot(page, 'room-menu', w);
    await page.getByRole('button', { name: 'Incorrect or ineligible lesson recipient' }).click();
    const dialog = page.getByRole('dialog', { name: 'Report recipient eligibility concern' });
    await expect(dialog).toContainText('stop the lesson and report the concern');
    await expect(dialog.getByRole('radio')).toHaveCount(5);
    const send = dialog.getByRole('button', { name: 'End lesson and submit report' });
    await expect(send).toBeDisabled();
    await expect(send).toBeInViewport({ ratio: 1 });
    const box = (await dialog.boundingBox())!;
    expect(box.x).toBeGreaterThanOrEqual(0);
    expect(box.width).toBeLessThanOrEqual(Math.min(520, w - 32) + 1);
    expect(box.y + box.height).toBeLessThanOrEqual(h + 1);
    await shot(page, 'room-dialog', w);
    await page.keyboard.press('Escape');
    await expect(dialog).toHaveCount(0);
  }
  await page.locator('[data-report-issue]').click();
  await page.getByRole('button', { name: 'Incorrect or ineligible lesson recipient' }).click();
  await page.getByRole('radio', { name: 'Another person has joined without authorisation.' }).check();
  await page.getByLabel('What you saw or heard (optional)').fill('A made-up adult sat down in front of the camera.');
  await page.getByRole('button', { name: 'End lesson and submit report' }).click();
  await expect(page.getByRole('heading', { name: 'Report sent. The lesson has ended.' })).toBeVisible();
  await shot(page, 'room-sent', 1920);
  expect(sent).toEqual([{ p_session: '33333333-3333-4333-8333-333333333333', p_type: 'unauthorised_person', p_description: 'A made-up adult sat down in front of the camera.' }]);
});

test('nobody else gets the report control: not the other person in the lesson, not a free room', async ({ page }) => {
  await roomWorld(page, false, '33333333-3333-4333-8333-333333333333', []);
  await page.goto('/room/AB12-CD34');
  await expect(page.getByRole('button', { name: 'Leave' })).toBeVisible({ timeout: 20_000 });
  await expect(page.locator('[data-report-issue]')).toHaveCount(0);
});

test('a tutor in a room with no booked lesson has no report control', async ({ page }) => {
  await roomWorld(page, true, null, []);
  await page.goto('/room/AB12-CD34');
  await expect(page.getByRole('button', { name: 'Leave' })).toBeVisible({ timeout: 20_000 });
  await expect(page.locator('[data-report-issue]')).toHaveCount(0);
});
