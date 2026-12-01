-- RELEASE 1's TERMS AND PRIVACY POLICY (PM line 126, 30 Nov 2026): the Teaching page, who is responsible for a lesson, the code of conduct, commission changes,
-- where visitors come from. NOT APPLIED to production. Apply only after the site that shows version 2026-11-30 is live, and after every other file of the
-- release: every account then gets the app's notice that the Terms were updated.
-- If the site is published with another version string, use that same string here and in src/pages/LegalPage.tsx (it must sort after the version live then).
-- Undo: set the two settings back to 2026-11-29b, after the previous site is back.
update public.system_settings set setting_value = to_jsonb('2026-11-30'::text)
 where setting_key in ('current_terms_version', 'current_privacy_version');
