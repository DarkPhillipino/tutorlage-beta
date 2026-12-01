-- THE TERMS AND PRIVACY POLICY THAT DESCRIBE VERIFICATION BY SCAN OR BY PERSON AND THE AUTOMATIC CHECKS (PM line 117, 29 Nov 2026). NOT APPLIED to production.
-- Apply only after the site that shows version 2026-12-02 is live: every account then gets the app's notice that the Terms were updated.
-- If the site is published with another version string, use that same string here and in src/pages/LegalPage.tsx (it must sort after 2026-11-30, release 1's, and after whatever is live then).
-- Undo: set the two settings back to the version live before, after the previous site is back.
update public.system_settings set setting_value = to_jsonb('2026-12-02'::text)
 where setting_key in ('current_terms_version', 'current_privacy_version');
