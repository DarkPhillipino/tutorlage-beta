-- Rolled-back test of migration 20261219100000_one_terms_notice.sql (PM line 151, fault 6, 2 Dec 2026): a new Terms or Privacy version REPLACES an account's earlier Terms
-- notice in the bell instead of adding to it, and the clean-up keeps only the newest per account. Run it TOGETHER with the migration in one statement
-- (scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/one_terms_notice.sql supabase/migrations/20261219100000_one_terms_notice.sql), after the
-- migration 20261017090000 that made the trigger. Every line starts with ok or FAIL; the statement raises an error at the end on purpose, so nothing is kept.
do $$
declare
  r text := E'\n';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  u1 uuid := gen_random_uuid();   -- an account with four old notices (one read)
  u2 uuid := gen_random_uuid();   -- an account with two old notices
  u3 uuid := gen_random_uuid();   -- an account with one old notice
  n int; n2 int; gone int; t timestamptz; keep uuid; old_ids uuid[];
  nok int; nfail int;
begin
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (u1, z,'authenticated','authenticated','otn.1.'||u1||'@example.invalid', jsonb_build_object('role','student','first_name','One','date_of_birth',adult), '{}'),
    (u2, z,'authenticated','authenticated','otn.2.'||u2||'@example.invalid', jsonb_build_object('role','tutor','first_name','Two','date_of_birth',adult), '{}'),
    (u3, z,'authenticated','authenticated','otn.3.'||u3||'@example.invalid', jsonb_build_object('role','parent','first_name','Three','date_of_birth',adult), '{}');

  -- the state the CEO saw: the same notice again for every version of the week, the oldest already read
  insert into notifications (profile_id, type, title, body, created_at, read_at) values
    (u1, 'terms_updated', 'We updated our Terms and Privacy Policy', 'old 1', now() - interval '4 days', now() - interval '4 days'),
    (u1, 'terms_updated', 'We updated our Terms and Privacy Policy', 'old 2', now() - interval '3 days', null),
    (u1, 'terms_updated', 'We updated our Terms and Privacy Policy', 'old 3', now() - interval '2 days', null),
    (u1, 'terms_updated', 'We updated our Terms and Privacy Policy', 'old 4', now() - interval '1 day', null),
    (u2, 'terms_updated', 'We updated our Terms and Privacy Policy', 'old 1', now() - interval '3 days', null),
    (u2, 'terms_updated', 'We updated our Terms and Privacy Policy', 'old 2', now() - interval '1 day', now() - interval '1 day'),
    (u3, 'terms_updated', 'We updated our Terms and Privacy Policy', 'only', now() - interval '1 day', null),
    (u1, 'session_cancelled', 'A session was cancelled', 'not a Terms notice', now() - interval '2 days', null);
  select count(*) into n from notifications where profile_id = u1 and type = 'terms_updated';
  r := r || format('%s T0 setup: the learner has %s Terms notices (want 4)', case when n = 4 then 'ok  ' else 'FAIL' end, n) || E'\n';

  -- T1. The clean-up keeps the newest notice of each account and nothing else of that kind.
  select id into keep from notifications where profile_id = u1 and type = 'terms_updated' and body = 'old 4';
  gone := public.tidy_terms_notices();
  select count(*) into n from notifications where profile_id = u1 and type = 'terms_updated';
  select count(*) into n2 from notifications where profile_id = u1 and type = 'terms_updated' and id = keep;
  r := r || format('%s T1 clean-up: learner has %s Terms notice, the newest one kept=%s (want 1, 1)', case when n = 1 and n2 = 1 then 'ok  ' else 'FAIL' end, n, n2 = 1) || E'\n';
  select count(*) into n from notifications where profile_id = u2 and type = 'terms_updated' and body = 'old 2';
  select count(*) into n2 from notifications where profile_id = u2 and type = 'terms_updated';
  r := r || format('%s T1b the tutor keeps the newest (which was already read): newest kept=%s, total %s (want 1, 1)', case when n = 1 and n2 = 1 then 'ok  ' else 'FAIL' end, n = 1, n2) || E'\n';
  select count(*) into n from notifications where profile_id = u3 and type = 'terms_updated' and body = 'only';
  r := r || format('%s T1c an account with a single notice is left alone: %s (want 1)', case when n = 1 then 'ok  ' else 'FAIL' end, n) || E'\n';
  select count(*) into n from notifications where profile_id = u1 and type = 'session_cancelled';
  r := r || format('%s T1d another kind of notice is not touched: %s (want 1)', case when n = 1 then 'ok  ' else 'FAIL' end, n) || E'\n';

  -- T2. The clean-up run again deletes nothing (a second run is harmless).
  gone := public.tidy_terms_notices();
  r := r || format('%s T2 the clean-up run again removes %s (want 0)', case when gone = 0 then 'ok  ' else 'FAIL' end, gone) || E'\n';

  -- T3. A new version replaces the notice: still ONE per account, and it is the new one (made now), not the old row.
  select array_agg(id) into old_ids from notifications where profile_id in (u1, u2, u3) and type = 'terms_updated';
  update system_settings set setting_value = '"test-v1"'::jsonb where setting_key in ('current_terms_version', 'current_privacy_version');
  select count(*) into n from notifications where profile_id = u1 and type = 'terms_updated';
  select created_at into t from notifications where profile_id = u1 and type = 'terms_updated';
  select count(*) into n2 from notifications where profile_id in (u1, u2, u3) and type = 'terms_updated' and id = any(old_ids);
  r := r || format('%s T3 both versions changed in one statement: learner has %s notice, made now=%s, old rows still there=%s (want 1, true, 0)',
    case when n = 1 and t = now() and n2 = 0 then 'ok  ' else 'FAIL' end, n, t = now(), n2) || E'\n';
  select count(*) into n from notifications where profile_id in (u1, u2, u3) and type = 'terms_updated';
  r := r || format('%s T3b the three accounts have %s notices in all (want 3)', case when n = 3 then 'ok  ' else 'FAIL' end, n) || E'\n';

  -- T4. A later change (the notices made an hour older, as a later day would) replaces it again: one notice, unread.
  update notifications set created_at = created_at - interval '1 hour' where type = 'terms_updated';
  update system_settings set setting_value = '"test-v2"'::jsonb where setting_key = 'current_terms_version';
  select count(*) into n from notifications where profile_id = u2 and type = 'terms_updated';
  select count(*) into n2 from notifications where profile_id = u2 and type = 'terms_updated' and read_at is null and created_at = now();
  r := r || format('%s T4 a later change: the tutor has %s notice, new and unread=%s (want 1, 1)', case when n = 1 and n2 = 1 then 'ok  ' else 'FAIL' end, n, n2) || E'\n';

  -- T5. A person who had READ the old notice gets the new one unread (so the badge shows it), and still only one.
  update notifications set read_at = now() where profile_id = u3 and type = 'terms_updated';
  update notifications set created_at = created_at - interval '1 hour' where type = 'terms_updated';
  update system_settings set setting_value = '"test-v3"'::jsonb where setting_key = 'current_privacy_version';
  select count(*) into n from notifications where profile_id = u3 and type = 'terms_updated';
  select count(*) into n2 from notifications where profile_id = u3 and type = 'terms_updated' and read_at is null;
  r := r || format('%s T5 a read notice is replaced by a new unread one: %s notice, unread=%s (want 1, 1)', case when n = 1 and n2 = 1 then 'ok  ' else 'FAIL' end, n, n2) || E'\n';

  -- T6. The same value again, or another setting, changes nothing.
  select array_agg(id) into old_ids from notifications where profile_id in (u1, u2, u3) and type = 'terms_updated';
  update system_settings set setting_value = '"test-v3"'::jsonb where setting_key in ('current_terms_version', 'current_privacy_version');
  update system_settings set setting_value = '"subaccount"'::jsonb where setting_key = 'paystack_fee_bearer';
  select count(*) into n from notifications where id = any(old_ids);
  r := r || format('%s T6 the same value again and another setting: the %s notices are the same rows (want 3)', case when n = 3 then 'ok  ' else 'FAIL' end, n) || E'\n';

  -- T7. Other kinds of notice are never deleted by a new version.
  select count(*) into n from notifications where profile_id = u1 and type = 'session_cancelled';
  r := r || format('%s T7 the learner''s other notice is still there after three new versions: %s (want 1)', case when n = 1 then 'ok  ' else 'FAIL' end, n) || E'\n';

  -- T8. A browser cannot run the clean-up or the trigger function.
  set local role authenticated;
  begin
    perform public.tidy_terms_notices();
    r := r || 'FAIL T8 a signed-in browser ran the clean-up' || E'\n';
  exception when others then
    r := r || format('%s T8 a signed-in browser cannot run the clean-up: %s', case when sqlerrm like 'permission denied%' then 'ok  ' else 'FAIL' end, left(sqlerrm, 70)) || E'\n';
  end;
  begin
    perform public.notify_policy_version_changed();
    r := r || 'FAIL T8b a signed-in browser called the notice function' || E'\n';
  exception when others then
    r := r || format('%s T8b a signed-in browser cannot call the notice function: %s', case when sqlerrm like 'permission denied%' then 'ok  ' else 'FAIL' end, left(sqlerrm, 70)) || E'\n';
  end;
  reset role;
  set local role anon;
  begin
    perform public.tidy_terms_notices();
    r := r || 'FAIL T8c a signed-out visitor ran the clean-up' || E'\n';
  exception when others then
    r := r || format('%s T8c a signed-out visitor cannot run the clean-up: %s', case when sqlerrm like 'permission denied%' then 'ok  ' else 'FAIL' end, left(sqlerrm, 70)) || E'\n';
  end;
  reset role;

  select (length(r) - length(replace(r, E'\nok  ', ''))) / length(E'\nok  '),
         (length(r) - length(replace(r, E'\nFAIL', ''))) / length(E'\nFAIL')
    into nok, nfail;
  raise exception 'ONE TERMS NOTICE TEST (rolled back): % ok, % FAIL%', nok, nfail, r;
end $$;
