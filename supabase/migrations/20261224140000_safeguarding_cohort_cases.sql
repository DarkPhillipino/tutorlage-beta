-- SAFEGUARDING PHASE 1 (PM lines 177 to 181), migration 5 of 5: cases for the initial cohort (plan D21, PM line 181 (k)).
--
-- One case per tutor, keyed by tutor, `on conflict do nothing`, so a re-run never duplicates (change order s86). Who gets one:
--   * the approved tutors, and
--   * sign-ups who have agreed to the document consent (tutor_onboarding.consented_at),
-- except test accounts: source_test_account() (review accounts, staff, excluded customers) and the two test tutors the PM's cohort file
-- names that no flag marks (listed below by account id only). A closed account gets none.
-- Ammaar (no onboarding row, no consent, not approved) gets none until sign-up is finished; Jordan and Zz (no onboarding row) get none
-- until the CEO answers. Both follow from the rule; nobody is listed by name.
--
-- A case is only a container: it records no check, no decision and no document (change order s87: nothing is converted automatically).
-- Accounts, passwords, profiles, qualifications, subjects, levels and documents are not touched (s86).

insert into public.safeguarding_cases (tutor_id, applicable_policy_version, created_by_process)
select tp.id, 1, 'cohort_migration'
  from public.tutor_profiles tp
  left join public.tutor_onboarding o on o.tutor_id = tp.id
 where (coalesce(tp.is_verified, false) or o.consented_at is not null)
   and not public.source_test_account(tp.id)
   and not public.account_is_closed(tp.id)
   and tp.id not in (
     'ee09e8be-adb6-4fd6-8122-f53f98e5b6d5'::uuid,   -- test tutor (PM cohort file, 11 Dec 2026)
     '7e002573-da0e-4fd4-bd62-1c54f930e5d3'::uuid)   -- test tutor (PM cohort file, 11 Dec 2026)
 order by tp.created_at, tp.id
on conflict (tutor_id) do nothing;
