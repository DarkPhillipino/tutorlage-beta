import type { Page, Route } from '@playwright/test';
import { test, expect, signInFake } from './fixtures';
import { audit, blocking, PHONE } from './mobile';

// A TUTOR'S EXACT AMOUNTS on the earnings screen (PM line 128 F2, lines 140 and 142), on a finished build with a database answered here (made-up people; the
// money is proved by supabase/tests/commission_in_cents.sql, rolled back): no card while nothing was ever worked to the cent; afterwards the carried cents,
// every lesson's exact share and what moved in the balance, also taken back and rounded up.
test.use({ viewport: PHONE });

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': 'content-range' };
const json = (body: unknown, status = 200) => ({ status, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';
const line = (o: Record<string, unknown>) => ({ at: '2026-12-10T10:00:00Z', kind: 'session_credit', amount: 226.8, wallet_rand: 227, carry_after: 60, lesson_start: '2026-12-10T08:00:00Z', note: null, ...o });
const CENTS = {
  carry_cents: 20,
  lines: [
    line({ kind: 'closing_round_up', amount: 0.8, wallet_rand: 1, carry_after: 0, lesson_start: null }),
    line({ kind: 'refund_reversal', amount: -113.4, wallet_rand: -114, carry_after: 20 }),
    line({ kind: 'refund', amount: 25.2, wallet_rand: 25, carry_after: 80, lesson_start: '2026-12-09T08:00:00Z' }),
    line({ amount: 0.4, wallet_rand: 0, carry_after: 60, lesson_start: '2026-12-08T08:00:00Z' }),
    line({}),
    line({ amount: 123456.78, wallet_rand: 123457, carry_after: 80, lesson_start: '2026-12-07T08:00:00Z' }),
  ],
};

async function tutorWorld(page: Page, cents: unknown) {
  await signInFake(page);
  await page.route(/\.supabase\.co\//, async (route: Route) => {
    const req = route.request(); const url = req.url();
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
    const rows = (list: unknown[]) => route.fulfill(json((req.headers()['accept'] ?? '').includes('vnd.pgrst.object') ? list[0] ?? null : list));
    if (rpc === 'my_tutor_cents') return route.fulfill(json(cents));
    if (rpc === 'wallet_open') return route.fulfill(json(true));
    if (/\/rest\/v1\/wallets/.test(url)) return rows([{ available_rand: 453, held_rand: 0 }]);
    if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Nomsa Browser Tutor', role: 'tutor', avatar_url: null }]));
    if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
    if (rpc === 'my_date_of_birth') return route.fulfill(json('1990-05-05'));
    if (rpc === 'my_needs_surname') return route.fulfill(json(false));
    if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
    if (/\/rest\/v1\/tutor_profiles/.test(url)) return route.fulfill(json({ id: ME, headline: 'Maths', hourly_rate: 280, currency_code: 'ZAR', is_verified: true, onboarding_status: 'verified', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: '2C', repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Nomsa Browser Tutor', avatar_url: null }, tutor_subject_competencies: [], tier_definitions: null, schools_institutions: null }));
    if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
    return route.fulfill(json(rpc ? null : []));
  });
}

test('nothing ever worked to the cent: the earnings screen is as before', async ({ page, problems }) => {
  await tutorWorld(page, null);
  const asked = page.waitForResponse(/rpc\/my_tutor_cents/);
  await page.goto('/?view=wallet');
  await asked;
  await expect(page.locator('[data-wallet-balance]')).toContainText('R453', { timeout: 15_000 });
  await expect(page.locator('[data-tutor-cents]')).toHaveCount(0);
  expect(problems.pageErrors).toEqual([]);
});

test('the carried cents and every line to the cent, on a phone', async ({ page, problems }) => {
  await tutorWorld(page, CENTS);
  await page.goto('/?view=wallet');
  const card = page.locator('[data-tutor-cents]');
  await expect(card.locator('[data-tutor-cents-carry]')).toHaveText('Cents carried: 20c', { timeout: 15_000 });
  await expect(card).toContainText('Your balance is in whole rand.');
  const lines = card.locator('[data-tutor-cents-line]');
  await expect(lines).toHaveCount(6);
  await expect(lines.nth(0)).toContainText('Rounded up when the account closed');
  await expect(lines.nth(0)).toContainText('+R0.80');
  await expect(lines.nth(1)).toContainText('-R113.40');
  await expect(lines.nth(1)).toContainText('R114 taken from your balance; 20c carried.');
  await expect(lines.nth(3)).toContainText('Nothing moved in your balance; 60c carried.');
  await expect(lines.nth(4)).toContainText('+R226.80');
  await expect(lines.nth(4)).toContainText('R227 added to your balance; 60c carried.');
  await card.scrollIntoViewIfNeeded();
  expect(blocking(await audit(page, 'tutor-cents')), 'no overflow, no small target, no axe violation').toEqual([]);
  await card.screenshot({ path: 'test-results/line-128/earnings-cents-card.png' });
  await page.screenshot({ path: 'test-results/line-128/earnings-screen.png', fullPage: true });
  expect(problems.pageErrors).toEqual([]);
});
