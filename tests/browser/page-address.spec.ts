import type { Route } from '@playwright/test';
import { gotoTeaching } from './teaching';
import { test, expect, signInFake } from './fixtures';
import { audit, blocking, PHONE } from './mobile';

// A VERIFIED TUTOR WITH NO PAGE ADDRESS (PM line 138 a, 1 Dec 2026) can switch the public page on and then sees the link; one who is not approved sees one line.
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
const json = (body: unknown) => ({ status: 200, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
const ME = '00000000-0000-4000-8000-000000000001';

for (const approved of [true, false]) {
  test(approved ? 'a tutor with no address ticks, switches the page on and gets the link' : 'a tutor who is not approved sees one line and no switch', async ({ page, problems }) => {
    const state = { on: false, sent: [] as unknown[] };
    await signInFake(page);
    await page.route(/\.supabase\.co\//, async (route: Route) => {
      const req = route.request(); const url = req.url();
      if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
      const rpc = /\/rest\/v1\/rpc\/([a-z_0-9]+)/.exec(url)?.[1];
      if (/\/rest\/v1\/profiles\?/.test(url)) return route.fulfill(json([{ id: ME, full_name: 'Nomsa Browser', role: 'tutor', avatar_url: null }]));
      if (/policy_acceptances/.test(url)) return route.fulfill(json([{ document: 'terms' }, { document: 'privacy' }]));
      if (rpc === 'my_date_of_birth') return route.fulfill(json('1990-05-05'));
      if (rpc === 'my_needs_surname') return route.fulfill(json(false));
      if (rpc === 'my_pending_acceptances') return route.fulfill(json([]));
      if (rpc === 'my_page_books_on_confirm') return route.fulfill(json(true));
      if (rpc === 'my_public_profile') return route.fulfill(json({ is_tutor: true, code: state.on ? 'NOMSA' : null, can_be_public: approved, is_public: state.on }));
      if (rpc === 'set_my_public_profile') { state.sent.push(req.postDataJSON()); state.on = req.postDataJSON().p_public === true; return route.fulfill(json(null)); }
      if (/\/rest\/v1\/tutor_profiles/.test(url)) return route.fulfill(json({ id: ME, headline: 'Maths', hourly_rate: 50, currency_code: 'ZAR', is_verified: approved, onboarding_status: approved ? 'verified' : 'pending', avg_rating: 0, total_reviews_count: 0, total_completed_hours: 0, total_sessions_completed: 0, teaching_mode: 'online', is_dispatch_active: false, current_sub_tier_id: '1A', repeat_student_rate_pct: 0, avg_grade_uplift_pct: 0, qualified_uplift_students_count: 0, institution_id: null, profiles: { full_name: 'Nomsa Browser', avatar_url: null }, tutor_subject_competencies: [], tier_definitions: null, schools_institutions: null }));
      if (/\/rest\/v1\/tutor_onboarding/.test(url)) return route.fulfill(json({ track: 'qualified', grandfathered: true, consented_at: null, consent_version: null }));
      return route.fulfill(json(rpc ? null : []));
    });
    await gotoTeaching(page, { tab: 'profile-verification' });
    const card = page.getByTestId('public-page-card');
    await expect(card).toBeVisible({ timeout: 20_000 });
    if (!approved) {
      await expect(card).toContainText('Your page can be switched on once you are approved.');
      await expect(card.getByRole('button', { name: 'Switch on my page' })).toHaveCount(0);
    } else {
      await expect(card).toContainText('Switched off. Nobody can open your page.');
      await expect(card).not.toContainText('/t/');
      const on = card.getByRole('button', { name: 'Switch on my page' });
      await expect(on).toBeDisabled();
      await card.getByLabel('I understand and I want my page to be public').check();
      await on.click();
      await expect(card).toContainText('/t/NOMSA');
      await expect(card).toContainText('Your profile is live.');
      expect(state.sent).toEqual([{ p_public: true }]);
      expect(blocking(await audit(page, 'page-address-on'))).toEqual([]);
    }
    expect(problems.pageErrors.filter((e) => !/due to access control checks/.test(e))).toEqual([]);
  });
}

test.use({ viewport: PHONE });
