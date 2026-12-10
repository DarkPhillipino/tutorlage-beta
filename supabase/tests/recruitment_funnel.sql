-- Rolled-back test of migration 20261222100000_recruitment_funnel.sql (CEO's recruitment conversion specification, 10 Dec 2026; NOT applied).
-- Run it TOGETHER with the migration in one statement:
--   node scripts/run-rolled-back-test.mjs out.sql supabase/tests/recruitment_funnel.sql supabase/migrations/20261222100000_recruitment_funnel.sql
-- A function that returns nothing answers '' (empty) through run_as. Made-up people and browser numbers only; the campaign tag 'zzr1' is used by no real link. Every line ends with ok or FAIL; nothing is kept.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  uid text := replace(gen_random_uuid()::text, '-', '');
  v_adm uuid := gen_random_uuid(); v_tut uuid := gen_random_uuid(); v_tut2 uuid := gen_random_uuid(); v_par uuid := gen_random_uuid();
  b1 uuid := gen_random_uuid();   -- browser that saw the TREATMENT and made the tutor account v_tut (e-mail sign-up: number in the sign-up details)
  b2 uuid := gen_random_uuid();   -- browser that saw the CONTROL and left
  b3 uuid := gen_random_uuid();   -- browser for the Google tutor v_tut2 (number given later through record_my_recruitment)
  b4 uuid := gen_random_uuid();   -- browser used for the per-hour limit
  e1 uuid := gen_random_uuid();
  n int; t text; j jsonb; s jsonb;
  nfail int; nlines int;
begin
  begin
    execute $mk$
      create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
        select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null') || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n' $f$ $mk$;
    execute $mk$
      create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
      declare v text;
      begin
        if p_u is null then perform set_config('request.jwt.claims', '', true); set local role anon;
        else perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true); set local role authenticated; end if;
        begin execute p_sql into v; reset role; return coalesce(v, 'null');
        exception when others then reset role; return 'ERR: ' || sqlerrm; end;
      end $f$ $mk$;
    execute $mk$
      create function pg_temp.ev(p_id uuid, p_name text, p_visitor uuid, p_extra jsonb default '{}') returns jsonb language sql as $f$
        select jsonb_build_object('event_id', p_id, 'event_name', p_name, 'visitor_id', p_visitor, 'session_id', gen_random_uuid(), 'source_kind', 'tag',
                                  'campaign_tag', 'zzr1', 'page', 'teach', 'device', 'mobile', 'schema_version', 1) || p_extra $f$ $mk$;
    execute $mk$
      create function pg_temp.log_anon(p_event jsonb) returns text language sql as $f$
        select pg_temp.run_as(null, format('select public.log_recruitment_event(%L::jsonb)::text', p_event::text)) $f$ $mk$;

    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data, email_confirmed_at, created_at) values
      (v_adm, z, 'authenticated', 'authenticated', 'rf.adm.' || uid || '@example.invalid', jsonb_build_object('first_name', 'Ada', 'surname', 'Admin', 'date_of_birth', adult), '{}', now(), now()),
      (v_tut, z, 'authenticated', 'authenticated', 'rf.tut.' || uid || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tia', 'surname', 'Tutor', 'date_of_birth', adult, 'visitor_id', b1), '{}', now(), now()),
      (v_tut2, z, 'authenticated', 'authenticated', 'rf.tut2.' || uid || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Gus', 'surname', 'Google', 'date_of_birth', adult), '{}', null, now()),
      (v_par, z, 'authenticated', 'authenticated', 'rf.par.' || uid || '@example.invalid', jsonb_build_object('role', 'parent', 'first_name', 'Pat', 'surname', 'Parent', 'date_of_birth', adult), '{}', now(), now());
    insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
      (v_adm, 'Ada', 'Admin', 'rf.adm.' || uid || '@example.invalid', '', 'support_agent', true);

    -- L. Logging from a signed-out browser
    t := pg_temp.log_anon(pg_temp.ev(e1, 'teach_landing_view', b1));
    select count(*) into n from public.recruitment_events where event_id = e1;
    r := r || pg_temp.chk('L1', 'a signed-out browser logs a landing view (answer, lines)', t || ',' || n, ',1');
    perform pg_temp.log_anon(pg_temp.ev(e1, 'teach_landing_view', b1));
    select count(*) into n from public.recruitment_events where event_id = e1;
    r := r || pg_temp.chk('L2', 'the same event id sent twice is kept once', n::text, '1');
    t := pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'tutor_registration_complete', b1));
    select count(*) into n from public.recruitment_events where visitor_id = b1 and event_name not in ('teach_landing_view');
    r := r || pg_temp.chk('L3', 'a browser cannot claim "registration complete" (dropped quietly)', t || ',' || n, ',0');
    t := pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'teach_signup_click', b1,
           jsonb_build_object('campaign_tag', 'someone@example.com', 'step_id', '0821234567', 'email', 'someone@example.com', 'full_name', 'A Person', 'device', 'iphone')));
    select coalesce(campaign_tag, '-') || ',' || coalesce(step_id, '-') || ',' || coalesce(device, '-') into t
      from public.recruitment_events where visitor_id = b1 and event_name = 'teach_signup_click';
    r := r || pg_temp.chk('L4', 'personal-looking values are not stored (tag, step, device blanked; unknown keys ignored)', t, '-,-,-');
    t := pg_temp.log_anon('"not an object"'::jsonb) || pg_temp.log_anon('{}'::jsonb) || pg_temp.log_anon(jsonb_build_object('event_id', 'x', 'visitor_id', b1, 'event_name', 'teach_signup_click', 'page', 'teach'));
    r := r || pg_temp.chk('L5', 'wrong shapes never raise', t, '');
    perform pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'teach_variant_exposed', b2));
    select count(*) into n from public.recruitment_events where visitor_id = b2;
    r := r || pg_temp.chk('L6', 'an exposure without an experiment is dropped', n::text, '0');
    perform pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'teach_landing_view', b2, jsonb_build_object('experiment_id', 'teach_copy_v1', 'variant_id', 'banana')));
    select coalesce(experiment_id, '-') || ',' || coalesce(variant_id, '-') into t from public.recruitment_events where visitor_id = b2;
    r := r || pg_temp.chk('L7', 'an unknown side clears the experiment on a landing view', t, '-,-');
    for i in 1..65 loop perform pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'teach_details_open', b4, '{"campaign_tag": "zzr2"}')); end loop;
    select count(*) into n from public.recruitment_events where visitor_id = b4;
    r := r || pg_temp.chk('L8', 'one browser keeps at most 60 lines an hour (65 sent)', n::text, '60');
    t := pg_temp.run_as(v_par, format('select public.log_recruitment_event(%L::jsonb)::text', pg_temp.ev(gen_random_uuid(), 'teach_landing_view', gen_random_uuid(), '{"campaign_tag": "zzr2"}')::text));
    r := r || pg_temp.chk('L9', 'a signed-in browser may log too', t, '');

    -- P. The tables are closed to the app
    r := r || pg_temp.chk('P1', 'signed-out read of the table', left(pg_temp.run_as(null, 'select count(*)::text from public.recruitment_events'), 22), 'ERR: permission denied');
    r := r || pg_temp.chk('P2', 'signed-in write to the table', left(pg_temp.run_as(v_par, format('insert into public.recruitment_events (event_id, event_name, visitor_id, page) values (%L, %L, %L, %L) returning 1', gen_random_uuid(), 'teach_landing_view', b3, 'teach')), 22), 'ERR: permission denied');
    r := r || pg_temp.chk('P3', 'signed-in read of the account links', left(pg_temp.run_as(v_tut, 'select count(*)::text from public.recruitment_accounts'), 22), 'ERR: permission denied');
    r := r || pg_temp.chk('P4', 'signed-out may not record an account link', left(pg_temp.run_as(null, format('select public.record_my_recruitment(%L)::text', b3)), 22), 'ERR: permission denied');
    r := r || pg_temp.chk('P5', 'signed-out may not read the report', left(pg_temp.run_as(null, 'select public.admin_recruitment_funnel()::text'), 22), 'ERR: permission denied');
    r := r || pg_temp.chk('P6', 'a tutor may not read the report', pg_temp.run_as(v_tut, 'select public.admin_recruitment_funnel()::text'), 'ERR: Admins only');
    r := r || pg_temp.chk('P7', 'no app role may run the clean-up', left(pg_temp.run_as(v_adm, 'select public.delete_old_recruitment_events()::text'), 22), 'ERR: permission denied');

    -- A. The Google tutor's browser number
    t := pg_temp.run_as(v_tut2, format('select public.record_my_recruitment(%L)::text', b3));
    select count(*) into n from public.recruitment_accounts where profile_id = v_tut2 and visitor_id = b3;
    r := r || pg_temp.chk('A1', 'a new tutor records the browser number once', t || ',' || n, ',1');
    perform pg_temp.run_as(v_tut2, format('select public.record_my_recruitment(%L)::text', gen_random_uuid()));
    select count(*) into n from public.recruitment_accounts where profile_id = v_tut2 and visitor_id = b3;
    r := r || pg_temp.chk('A2', 'a second call changes nothing', n::text, '1');
    perform pg_temp.run_as(v_par, format('select public.record_my_recruitment(%L)::text', b3));
    select count(*) into n from public.recruitment_accounts where profile_id = v_par;
    r := r || pg_temp.chk('A3', 'a parent account is not recorded', n::text, '0');
    perform pg_temp.run_as(v_tut, format('select public.record_my_recruitment(%L)::text', gen_random_uuid()));
    select count(*) into n from public.recruitment_accounts where profile_id = v_tut and visitor_id = b1;
    r := r || pg_temp.chk('A4', 'the number given at sign-up wins over the calling browser', n::text, '1');

    -- F. The report. b1 saw the treatment and made v_tut (e-mail confirmed, picked a kind); b2 saw the control and left; b3 saw the treatment and made v_tut2 with Google.
    perform pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'teach_variant_exposed', b1, jsonb_build_object('experiment_id', 'teach_copy_v1', 'variant_id', 'treatment')));
    perform pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'teach_landing_view', b3, jsonb_build_object('experiment_id', 'teach_copy_v1', 'variant_id', 'treatment', 'device', 'desktop')));
    perform pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'teach_variant_exposed', b3, jsonb_build_object('experiment_id', 'teach_copy_v1', 'variant_id', 'treatment')));
    perform pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'teach_variant_exposed', b2, jsonb_build_object('experiment_id', 'teach_copy_v1', 'variant_id', 'control')));
    perform pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'tutor_registration_view', b1, jsonb_build_object('page', 'signup', 'experiment_id', 'teach_copy_v1', 'variant_id', 'treatment')));
    perform pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'tutor_registration_start', b1, jsonb_build_object('page', 'signup')));
    perform pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'tutor_registration_validation_error', b1, jsonb_build_object('page', 'signup', 'field_category', 'password', 'error_code', 'password_mismatch')));
    perform pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'tutor_registration_validation_error', b1, jsonb_build_object('page', 'signup', 'field_category', 'password', 'error_code', 'password_mismatch')));
    perform pg_temp.log_anon(pg_temp.ev(gen_random_uuid(), 'tutor_registration_submit', b1, jsonb_build_object('page', 'signup')));
    insert into public.tutor_onboarding (tutor_id, track) values (v_tut, 'beginner') on conflict (tutor_id) do update set track = 'beginner';

    t := pg_temp.run_as(v_adm, $q$select public.admin_recruitment_funnel(null, null, 'zzr1', 'teach_copy_v1')::text$q$);
    if t like 'ERR%' then r := r || pg_temp.chk('F0', 'the report answers', t, 'json'); j := '{}'; else j := t::jsonb; end if;
    select x into s from jsonb_array_elements(j -> 'sides') x where x ->> 'side' = 'treatment';
    r := r || pg_temp.chk('F1', 'treatment: landing, exposed, clicks', concat_ws(',', s ->> 'landing_visitors', s ->> 'exposed_visitors', s ->> 'signup_clickers'), '2,2,1');
    r := r || pg_temp.chk('F2', 'treatment: viewed, started, submitted, with errors', concat_ws(',', s ->> 'registration_viewers', s ->> 'registration_starters', s ->> 'registration_submitters', s ->> 'visitors_with_errors'), '1,1,1,1');
    r := r || pg_temp.chk('F3', 'treatment: errors by kind (counted each time)', (s -> 'validation_errors')::text, '{"password:password_mismatch": 2}');
    r := r || pg_temp.chk('F4', 'treatment: accounts (e-mail + Google), confirmed, kind chosen, verified', concat_ws(',', s ->> 'accounts_created', s ->> 'email_confirmed', s ->> 'tutor_type_chosen', s ->> 'verified'), '2,1,1,0');
    select x into s from jsonb_array_elements(j -> 'sides') x where x ->> 'side' = 'control';
    r := r || pg_temp.chk('F5', 'control: landing, exposed, accounts', concat_ws(',', s ->> 'landing_visitors', s ->> 'exposed_visitors', s ->> 'accounts_created'), '1,1,0');
    r := r || pg_temp.chk('F6', 'the sides present (tag zzr1 only)', (select string_agg(x ->> 'side', ',' order by x ->> 'side') from jsonb_array_elements(j -> 'sides') x), 'control,treatment');
    r := r || pg_temp.chk('F7', 'ad clicks, spend and activation are marked unavailable', (select string_agg(k, ',' order by k) from jsonb_object_keys(j -> 'unavailable') k), 'activated,ad_clicks,ad_spend,approved');
    t := pg_temp.run_as(v_adm, $q$select public.admin_recruitment_funnel(null, null, 'zzr1', 'teach_copy_v1', 'desktop')::text$q$);
    if t like 'ERR%' then r := r || pg_temp.chk('F0', 'the report answers', t, 'json'); j := '{}'; else j := t::jsonb; end if;
    r := r || pg_temp.chk('F8', 'device filter: desktop landing visitors by side', (select string_agg((x ->> 'side') || '=' || (x ->> 'landing_visitors'), ',' order by x ->> 'side') from jsonb_array_elements(j -> 'sides') x where (x ->> 'landing_visitors') is not null), 'treatment=1');
    t := pg_temp.run_as(v_adm, $q$select public.admin_recruitment_funnel(null, null, 'zzr1', null)::text$q$);
    if t like 'ERR%' then r := r || pg_temp.chk('F0', 'the report answers', t, 'json'); j := '{}'; else j := t::jsonb; end if;
    r := r || pg_temp.chk('F9', 'no experiment: one side "all" with every landing visitor and both accounts',
           (select string_agg((x ->> 'side') || '=' || (x ->> 'landing_visitors') || '/' || (x ->> 'accounts_created'), ',') from jsonb_array_elements(j -> 'sides') x), 'all=3/2');
    t := pg_temp.run_as(v_adm, $q$select public.admin_recruitment_funnel(current_date, current_date - 1)::text$q$);
    r := r || pg_temp.chk('F10', 'a backwards range is refused', t, 'ERR: Choose a range of at most 400 days');
    r := r || pg_temp.chk('F11', 'the answer names nobody', (position(uid in j::text) = 0 and position(v_tut::text in j::text) = 0 and position(b1::text in j::text) = 0)::text, 'true');

    -- D. Clean-up and account closure
    update public.recruitment_events set created_at = now() - interval '14 months' where visitor_id = b4;
    perform public.delete_old_recruitment_events();
    select count(*) into n from public.recruitment_events where visitor_id = b4;
    r := r || pg_temp.chk('D1', 'lines older than 13 months are removed', n::text, '0');
    select count(*) into n from public.recruitment_events where visitor_id = b1;
    r := r || pg_temp.chk('D2', 'newer lines stay', (n > 0)::text, 'true');
    select count(*) into n from cron.job where jobname = 'delete-old-recruitment-events';
    r := r || pg_temp.chk('D3', 'the daily clean-up is scheduled', n::text, '1');
    begin
      insert into public.account_deletion_records (closure_id, profile_id, role, started_by, started_how, closed_at, deleted, kept, outside)
      values (gen_random_uuid(), v_tut2, 'tutor', v_tut2, 'self', now(), '{}', '{}', '{}');
      select count(*) into n from public.recruitment_accounts where profile_id = v_tut2;
      select (deleted ->> 'recruitment_account') into t from public.account_deletion_records where profile_id = v_tut2;
      r := r || pg_temp.chk('D4', 'closing an account removes its link and records it', n || ',' || coalesce(t, 'null'), '0,1');
    exception when others then
      r := r || pg_temp.chk('D4', 'closing an account removes its link and records it', 'ERR: ' || sqlerrm, '0,1');
    end;
  end;

  nlines := array_length(regexp_split_to_array(btrim(r, E'\n'), E'\n'), 1);
  nfail := (length(r) - length(replace(r, ' FAIL', ''))) / 5;
  r := format(E'RECRUITMENT FUNNEL TEST (rolled back): %s FAIL line(s) in %s lines\n%s', nfail, nlines, r);
  if coalesce(current_setting('test.runner', true), '') = 'on' then
    perform set_config('test.report', r, true);
  else
    raise exception '%', r;
  end if;
end $$;
