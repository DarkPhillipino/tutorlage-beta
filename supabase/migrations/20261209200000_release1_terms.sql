-- THE PRIVACY POLICY THAT DESCRIBES WHERE VISITORS COME FROM (PM line 118, 29 Nov 2026). NOT APPLIED to production.
-- Apply only after the site that shows version 2026-12-01 is live: every account then gets the app's notice that the Terms were updated.
-- If the site is published with another version string, use that same string here and in src/pages/LegalPage.tsx (it must sort after the version live then).
-- Undo: set the two settings back to the version live before, after the previous site is back.
update public.system_settings set setting_value = to_jsonb('2026-12-01'::text)
 where setting_key in ('current_terms_version', 'current_privacy_version');
