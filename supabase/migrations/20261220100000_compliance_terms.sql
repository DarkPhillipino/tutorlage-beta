-- COMPLIANCE RELEASE (7 Dec 2026): the Privacy Policy links the PAIA manual now published at /paia (PAIA s 51(3)(a)), and the Terms and Refund Policy state the ECTA s 44
-- seven-day cooling-off right (s 43(1)(r)). Version 2026-12-07.
-- NOT APPLIED until the site that shows version 2026-12-07 is live (the page first, then these rows, never the rows first): every account then gets the app's
-- notice that the Terms were updated. tutor_price_since_terms_version and tutor_codes_since_terms_version stay: a later version still counts for both.
-- Undo: set both back to '2026-12-04b', after the previous site is back.
update public.system_settings set setting_value = to_jsonb('2026-12-07'::text)
 where setting_key in ('current_terms_version', 'current_privacy_version');
