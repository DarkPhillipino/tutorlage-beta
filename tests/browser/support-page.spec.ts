import AxeBuilder from '@axe-core/playwright';
import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake } from './fixtures';
import { UPDATES } from '../../src/content/updates';

// "HELP SHAPE TUTORLAGE" (/support) AND THE COMMUNITY COUNTS (release 2, stages C and D), with the database MOCKED: nothing here touches dev or production.
// Every action of the page, what a count carries, and that a "sent" or "copied" count follows only a real success.

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const ALLOWED = ['action', 'campaign_tag', 'component_version', 'device', 'event_id', 'event_name', 'page', 'role', 'source_kind', 'visitor_id'];

type Count = Record<string, unknown>;
interface World { counts: Count[]; sent: Record<string, unknown>[] }

async function open(page: Page, o: { signedIn?: boolean; send?: 'ok' | 'refused'; share?: 'none' | 'device'; clipboard?: 'ok' | 'fails' } = {}): Promise<World> {
  const { signedIn = false, send = 'ok', share = 'none', clipboard = 'ok' } = o;
  const world: World = { counts: [], sent: [] };
  if (signedIn) await signInFake(page);
  await page.addInitScript(([shareMode, clipboardMode]) => {
    // The counter ignores robots; a test browser says it is one.
    Object.defineProperty(Navigator.prototype, 'webdriver', { get: () => false });
    Object.defineProperty(Navigator.prototype, 'userAgent', { get: () => 'Mozilla/5.0 (X11; Linux x86_64) Gecko/20100101' });
    const w = window as unknown as { __shared: unknown[]; __copied: string[] };
    w.__shared = [];
    w.__copied = [];
    Object.defineProperty(Navigator.prototype, 'share', { configurable: true, value: shareMode === 'device' ? async (data: unknown) => void w.__shared.push(data) : undefined });
    Object.defineProperty(Navigator.prototype, 'clipboard', {
      configurable: true,
      get: () => ({ writeText: async (text: string) => { if (clipboardMode === 'fails') throw new Error('no'); w.__copied.push(text); } }),
    });
  }, [share, clipboard] as const);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const request = route.request();
    const url = request.url();
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    if (/\/rpc\/log_community_event/.test(url)) {
      world.counts.push(JSON.parse(request.postData() ?? '{}').p_event);
      return route.fulfill({ status: 204, headers: CORS });
    }
    if (/\/rpc\/send_platform_suggestion/.test(url)) {
      world.sent.push(JSON.parse(request.postData() ?? '{}'));
      if (send === 'refused') return route.fulfill(json({ code: '54000', message: 'You can send up to 5 suggestions a day.' }, 400));
      return route.fulfill(json('FB-7K3Q'));
    }
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Browser Test', role: 'student', avatar_url: null }]));
    if (/\/rpc\/my_date_of_birth/.test(url)) return route.fulfill(json('2000-01-01'));
    return route.fulfill(json(/\/rpc\//.test(url) ? null : []));
  });
  return world;
}

const names = (w: World) => w.counts.map((c) => c.event_name);
const card = (page: Page, action: string) => page.locator(`[data-support-card="${action}"]`);

test('signed out: five actions, sign-in for a message, and the links', async ({ page, problems }) => {
  const world = await open(page);
  await page.goto('/support');
  await expect(page).toHaveTitle(/Tutorlage/);
  await expect(page.getByRole('heading', { level: 1, name: 'Help shape Tutorlage' })).toBeVisible();
  await expect(page.locator('[data-support-card]')).toHaveCount(5);
  await expect(card(page, 'recommend_tutor')).toHaveCount(0);
  for (const action of ['share_feedback', 'suggest_feature']) {
    await expect(card(page, action).getByRole('link', { name: 'Sign in to send us a suggestion' })).toHaveAttribute('href', /\/login$/);
    await expect(card(page, action).getByRole('link', { name: 'support@tutorlage.com' })).toHaveAttribute('href', 'mailto:support@tutorlage.com');
  }
  await expect(page.locator('[data-support-urgent] a[href^="mailto:"]')).toHaveCount(2);
  await expect.poll(() => names(world)).toEqual(['support_journey_viewed']);
  expect(world.counts[0]).toMatchObject({ page: 'support', role: 'visitor', action: null });
  expect(Object.keys(world.counts[0]).sort()).toEqual(ALLOWED);

  await card(page, 'follow_progress').getByRole('link', { name: "See what's new" }).click();
  await expect(page).toHaveURL(/\/updates$/);
  await expect.poll(() => names(world)).toContain('changelog_viewed');
  await page.goBack();
  await card(page, 'learn_with_us').getByRole('link', { name: 'Find a tutor' }).click();
  await expect(page).toHaveURL(/\/login$/);
  await expect.poll(() => world.counts.filter((c) => c.event_name === 'support_action_selected').map((c) => c.action)).toEqual(['follow_progress', 'learn_with_us']);
  expect(problems.pageErrors).toEqual([]);
});

test('sharing where the device has no share sheet: the address is copied, then said and counted', async ({ page }) => {
  const world = await open(page);
  await page.goto('/support');
  await card(page, 'spread_word').getByRole('button', { name: 'Share Tutorlage' }).click();
  await expect(page.locator('[data-link-copied]')).toHaveText('Link copied');
  const copied = await page.evaluate(() => (window as unknown as { __copied: string[] }).__copied);
  expect(copied).toHaveLength(1);
  expect(new URL(copied[0]).pathname).toBe('/');
  await expect.poll(() => names(world)).toEqual(['support_journey_viewed', 'support_action_selected', 'platform_share_initiated', 'platform_link_copied']);
});

test('a copy that fails shows the address to copy by hand, and is not counted as copied', async ({ page }) => {
  const world = await open(page, { clipboard: 'fails' });
  await page.goto('/support');
  await card(page, 'spread_word').getByRole('button', { name: 'Share Tutorlage' }).click();
  await expect(card(page, 'spread_word').getByText('Copy this address:')).toBeVisible();
  await expect.poll(() => names(world)).toContain('platform_share_initiated');
  await page.waitForTimeout(500);
  expect(names(world)).not.toContain('platform_link_copied');
});

test('where the device has its own share sheet, it is used and nothing is copied', async ({ page }) => {
  const world = await open(page, { share: 'device' });
  await page.goto('/support');
  await card(page, 'spread_word').getByRole('button', { name: 'Share Tutorlage' }).click();
  await expect.poll(() => page.evaluate(() => (window as unknown as { __shared: unknown[] }).__shared.length)).toBe(1);
  await expect(page.locator('[data-link-copied]')).toHaveCount(0);
  await expect.poll(() => names(world)).toContain('platform_share_initiated');
  expect(names(world)).not.toContain('platform_link_copied');
});

test('signed in: a message and a feature suggestion are sent from the page, and counted only when the database has taken them', async ({ page, problems }) => {
  const world = await open(page, { signedIn: true });
  await page.goto('/support');
  await card(page, 'share_feedback').getByRole('button', { name: 'Share feedback' }).click();
  const form = page.locator('[data-support-form]');
  await expect(form).toBeVisible();
  await form.getByLabel('Your message').fill('The calendar is hard to read on my phone');
  expect(names(world)).not.toContain('feedback_submitted');
  await form.getByRole('button', { name: 'Send suggestion' }).click();
  await expect(form.locator('[data-suggestion-reference]')).toHaveText('FB-7K3Q');
  await expect.poll(() => names(world)).toContain('feedback_submitted');
  await card(page, 'suggest_feature').getByRole('button', { name: 'Suggest a feature' }).click();
  await expect(form.getByLabel('What is it about?')).toHaveValue('feature');
  await form.getByLabel('Your message').fill('A dark theme');
  await form.getByRole('button', { name: 'Send suggestion' }).click();
  await expect.poll(() => names(world)).toContain('feature_suggestion_submitted');
  expect(world.sent).toEqual([
    { p_body: 'The calendar is hard to read on my phone', p_category: 'general', p_route: '/support' },
    { p_body: 'A dark theme', p_category: 'feature', p_route: '/support' },
  ]);
  const all = JSON.stringify(world.counts);
  expect(all, 'no typed words in any count').not.toContain('calendar');
  expect(all, 'and no account id').not.toContain(ME);
  expect(world.counts.filter((c) => c.role === 'learner').every((c) => c.source_kind === null && c.campaign_tag === null)).toBe(true);
  expect(problems.pageErrors).toEqual([]);
});

// The sign-in library announces the sign-in again, as a new object, each time the tab is shown again. That must not move the person anywhere.
test('signed in: coming back to the tab leaves the cursor in the half-written message', async ({ page }) => {
  await open(page, { signedIn: true });
  await page.goto('/support');
  await card(page, 'share_feedback').getByRole('button', { name: 'Share feedback' }).click();
  const message = page.locator('[data-support-form] textarea');
  await message.fill('Half written');
  await expect(message).toBeFocused();
  await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange', { bubbles: true })));
  await page.waitForTimeout(700);
  await expect(message).toBeFocused();
  await expect(message).toHaveValue('Half written');
});

test('signed in: a refused message is not counted as sent', async ({ page }) => {
  const world = await open(page, { signedIn: true, send: 'refused' });
  await page.goto('/support');
  await card(page, 'share_feedback').getByRole('button', { name: 'Share feedback' }).click();
  const form = page.locator('[data-support-form]');
  await form.getByLabel('Your message').fill('One more idea');
  await form.getByRole('button', { name: 'Send suggestion' }).click();
  await expect(form.getByRole('alert')).toBeVisible();
  await page.waitForTimeout(500);
  expect(names(world)).not.toContain('feedback_submitted');
});

test('signed in: axe finds nothing on the page with the form open', async ({ page, browserName }) => {
  test.skip(browserName !== 'chromium', 'axe is run in chromium');
  await open(page, { signedIn: true });
  await page.goto('/support');
  await card(page, 'share_feedback').getByRole('button', { name: 'Share feedback' }).click();
  await expect(page.locator('[data-support-form]')).toBeVisible();
  const results = await new AxeBuilder({ page }).withTags(['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa']).analyze();
  expect(results.violations.map((v) => `${v.id}: ${v.nodes[0]?.target.join(' ')}`)).toEqual([]);
});

test('the startup section counts when it is on screen, and Our story when it is opened', async ({ page }) => {
  await page.setViewportSize({ width: 1280, height: 585 });
  const world = await open(page);
  await page.goto('/');
  await expect(page.locator('[data-startup-section]')).toBeAttached();
  await page.waitForTimeout(700);
  expect(names(world), 'not while it is below the screen').not.toContain('startup_section_viewed');
  await page.locator('[data-startup-section]').scrollIntoViewIfNeeded();
  await expect.poll(() => names(world)).toContain('startup_section_viewed');
  await page.locator('[data-startup-section]').getByRole('link', { name: 'Our story' }).click();
  await expect.poll(() => names(world)).toContain('startup_story_clicked');
  await page.locator('.about-today-section').scrollIntoViewIfNeeded();
  await expect.poll(() => world.counts.filter((c) => c.event_name === 'startup_section_viewed').map((c) => c.page)).toEqual(['home', 'about']);
});

test("What's New counts the page and an entry that is opened, once each", async ({ page }) => {
  const world = await open(page);
  await page.goto('/updates');
  await expect.poll(() => names(world)).toEqual(['changelog_viewed']);
  const withDetail = UPDATES.find((e) => e.status === 'published' && e.detail);
  test.skip(!withDetail, 'no published entry has a See more');
  const summary = page.locator(`[data-update="${withDetail!.id}"] summary`);
  await summary.click();
  await summary.click();
  await summary.click();
  await expect.poll(() => names(world)).toEqual(['changelog_viewed', 'changelog_entry_opened']);
});

test('?nocount=1 counts nothing', async ({ page }) => {
  const world = await open(page);
  await page.goto('/support?nocount=1');
  await card(page, 'spread_word').getByRole('button', { name: 'Share Tutorlage' }).click();
  await expect(page.locator('[data-link-copied]')).toBeVisible();
  await page.waitForTimeout(700);
  expect(world.counts).toEqual([]);
});

// The Privacy Policy's promise: opening that address once switches counting off. A signed-in person is not counted as a page visitor, so nothing
// else on that load would keep the choice.
test('?nocount=1 opened while signed in keeps counting off on later pages', async ({ page }) => {
  const world = await open(page, { signedIn: true });
  await page.goto('/?nocount=1');
  await expect(page.locator('[data-platform-suggestion-box]')).toBeAttached({ timeout: 15_000 });
  await expect.poll(() => page.evaluate(() => localStorage.getItem('tutorlage.founding.skip'))).toBe('1');
  await page.goto('/updates');
  await expect(page.getByRole('heading', { level: 1 })).toBeVisible();
  await page.waitForTimeout(700);
  expect(world.counts).toEqual([]);
});

test('the box on the Learn screen counts when it is on screen', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  const world = await open(page, { signedIn: true });
  await page.goto('/');
  const box = page.locator('[data-platform-suggestion-box]');
  await expect(box).toBeAttached({ timeout: 15_000 });
  await box.scrollIntoViewIfNeeded();
  await expect.poll(() => world.counts.filter((c) => c.event_name === 'suggestion_box_viewed').map((c) => `${c.page} ${c.role}`)).toEqual(['learn learner']);
});
