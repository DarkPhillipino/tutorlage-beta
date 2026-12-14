-- Rolled-back test of migration 20261226110000_community_events.sql (the counts of release 2, stage D).
-- Run the migration together with this file in one rolled-back statement:
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/community_events.sql supabase/migrations/20261226110000_community_events.sql
-- Fixtures are made-up people (example.invalid). Every line ends "ok" or "FAIL (want ...)"; the block raises an error at the end on purpose so nothing is kept.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  v_a  uuid := gen_random_uuid();    -- a learner
  v_sa uuid := gen_random_uuid();    -- super_admin
  v_of uuid := gen_random_uuid();    -- an admin whose access is switched off
  v_v1 uuid := gen_random_uuid();    -- browser numbers
  v_v2 uuid := gen_random_uuid();
  v_v3 uuid := gen_random_uuid();
  v_eid uuid := gen_random_uuid();
  v_t text; v_base bigint; v_sum jsonb; v_names text[] := array[
    'startup_section_viewed', 'startup_story_clicked', 'suggestion_box_viewed', 'support_journey_viewed', 'support_action_selected',
    'platform_share_initiated', 'platform_link_copied', 'feedback_submitted', 'feature_suggestion_submitted', 'changelog_viewed', 'changelog_entry_opened'];
  i int; nfail int; nok int; nlines int;
begin
  begin
  execute $mk$
    create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
      select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null')
             || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n'
    $f$ $mk$;
  execute $mk$
    create function pg_temp.run_as(p_u uuid, p_sql text, p_role text default null) returns text language plpgsql as $f$
    declare v text;
    begin
      perform set_config('request.jwt.claims', case when p_u is null then '' else json_build_object('sub', p_u, 'role', 'authenticated')::text end, true);
      execute format('set local role %I', coalesce(p_role, case when p_u is null then 'anon' else 'authenticated' end));
      begin
        execute p_sql into v;
        reset role;
        return coalesce(v, 'null');
      exception when others then
        reset role;
        return 'ERR: ' || sqlerrm;
      end;
    end $f$ $mk$;
  execute $mk$
    create function pg_temp.deny(p_got text) returns text language sql as $f$
      select case when p_got like 'ERR: permission denied for%' then 'ERR: permission denied for' else p_got end
    $f$ $mk$;
  -- one event as a browser would send it; p_over replaces or adds keys
  execute $mk$
    create function pg_temp.ev(p_name text, p_visitor uuid, p_over jsonb default '{}') returns jsonb language sql as $f$
      select jsonb_build_object('event_id', gen_random_uuid(), 'event_name', p_name, 'visitor_id', p_visitor, 'page', 'support', 'role', 'visitor',
        'component_version', 1, 'source_kind', 'direct', 'campaign_tag', null, 'action', case when p_name in ('support_action_selected', 'platform_share_initiated', 'platform_link_copied') then 'spread_word' end,
        'device', 'mobile') || p_over
    $f$ $mk$;
  execute $mk$
    create function pg_temp.log(p_event jsonb, p_u uuid default null) returns text language sql as $f$
      select pg_temp.run_as(p_u, format('select public.log_community_event(%L::jsonb)::text', p_event))
    $f$ $mk$;

  -- ---- people ---------------------------------------------------------------------------------------------------------------------------------
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (v_a,  z, 'authenticated', 'authenticated', 'ce.a.'  || v_a  || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Ann', 'surname', 'Learner', 'date_of_birth', adult), '{}'),
    (v_sa, z, 'authenticated', 'authenticated', 'ce.sa.' || v_sa || '@example.invalid', jsonb_build_object('first_name', 'Sue', 'surname', 'Super', 'date_of_birth', adult), '{}'),
    (v_of, z, 'authenticated', 'authenticated', 'ce.of.' || v_of || '@example.invalid', jsonb_build_object('first_name', 'Olly', 'surname', 'Off', 'date_of_birth', adult), '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
    (v_sa, 'Sue', 'Super', 'ce.sa.' || v_sa || '@example.invalid', '', 'super_admin', true),
    (v_of, 'Olly', 'Off', 'ce.of.' || v_of || '@example.invalid', '', 'support_agent', false);
  r := r || 'S0 setup: a learner, a super admin, a switched-off support agent' || E'\n';

  -- ---- W: counting -----------------------------------------------------------------------------------------------------------------------------
  for i in 1 .. array_length(v_names, 1) loop
    perform pg_temp.log(pg_temp.ev(v_names[i], v_v1));
  end loop;
  r := r || pg_temp.chk('W1', 'a signed-out browser can count each of the eleven events', (select count(distinct event_name)::text from community_events where visitor_id = v_v1), '11');
  perform pg_temp.log(pg_temp.ev('changelog_viewed', v_v2, jsonb_build_object('role', 'learner', 'page', 'updates')), v_a);
  r := r || pg_temp.chk('W2', 'a signed-in person can count too', (select role || ' ' || page from community_events where visitor_id = v_v2), 'learner updates');
  perform pg_temp.log(pg_temp.ev('changelog_viewed', v_v3, jsonb_build_object('event_id', v_eid)));
  perform pg_temp.log(pg_temp.ev('changelog_viewed', v_v3, jsonb_build_object('event_id', v_eid)));
  r := r || pg_temp.chk('W3', 'the same event sent twice is kept once', (select count(*)::text from community_events where event_id = v_eid), '1');
  select count(*) into v_base from community_events;
  v_t := pg_temp.log(pg_temp.ev('community_card_viewed', v_v3))
      || pg_temp.log(pg_temp.ev('changelog_viewed', v_v3, '{"visitor_id": "me"}'))
      || pg_temp.log(pg_temp.ev('changelog_viewed', v_v3, '{"event_id": "1"}'))
      || pg_temp.log(pg_temp.ev('changelog_viewed', v_v3, '{"page": "wallet"}'))
      || pg_temp.log(pg_temp.ev('changelog_viewed', v_v3, '{"role": "admin"}'))
      || pg_temp.log(pg_temp.ev('changelog_viewed', v_v3, '{"component_version": "1.5"}'))
      || pg_temp.log(pg_temp.ev('changelog_viewed', v_v3, '{"component_version": 0}'))
      || pg_temp.log(pg_temp.ev('support_action_selected', v_v3, '{"action": null}'))
      || pg_temp.log(pg_temp.ev('platform_link_copied', v_v3, '{"action": "sell_data"}'))
      || pg_temp.run_as(null, 'select public.log_community_event(''[1,2]''::jsonb)::text')
      || pg_temp.run_as(null, 'select public.log_community_event(null)::text');
  r := r || pg_temp.chk('W4', 'anything of the wrong shape is dropped', (select (count(*) - v_base)::text from community_events), '0');
  r := r || pg_temp.chk('W5', 'and never raises an error at the browser', (position('ERR' in v_t) > 0)::text, 'false');
  perform pg_temp.log(pg_temp.ev('startup_story_clicked', v_v3, '{"action": "spread_word", "source_kind": "newsletter", "campaign_tag": "Has Spaces!", "device": "watch", "message": "private words"}'));
  r := r || pg_temp.chk('W6', 'an unknown source, tag or device is left empty, a card on an event that has none is dropped, and extra keys have nowhere to go',
    (select coalesce(action, '-') || coalesce(source_kind, '-') || coalesce(campaign_tag, '-') || coalesce(device, '-') from community_events where visitor_id = v_v3 and event_name = 'startup_story_clicked'), '----');
  r := r || pg_temp.chk('W7', 'the table has exactly these columns (no account, name, message or address)',
    (select string_agg(column_name, ',' order by ordinal_position) from information_schema.columns where table_schema = 'public' and table_name = 'community_events'),
    'id,event_id,created_at,event_name,visitor_id,page,role,component_version,source_kind,campaign_tag,action,device');
  for i in 1 .. 70 loop
    perform pg_temp.log(pg_temp.ev('changelog_entry_opened', v_v3));
  end loop;
  r := r || pg_temp.chk('W8', 'one browser is held to 60 lines an hour', (select count(*)::text from community_events where visitor_id = v_v3), '60');

  -- ---- R: who may do what -----------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('R1', 'signed out, the table cannot be read', pg_temp.deny(pg_temp.run_as(null, 'select count(*)::text from public.community_events')), 'ERR: permission denied for');
  r := r || pg_temp.chk('R2', 'a learner cannot read it', pg_temp.deny(pg_temp.run_as(v_a, 'select count(*)::text from public.community_events')), 'ERR: permission denied for');
  r := r || pg_temp.chk('R3', 'nor can the server''s own key', pg_temp.deny(pg_temp.run_as(null, 'select count(*)::text from public.community_events', 'service_role')), 'ERR: permission denied for');
  r := r || pg_temp.chk('R4', 'nobody writes it directly', pg_temp.deny(pg_temp.run_as(v_a, 'insert into public.community_events (event_id, event_name, visitor_id, page, role, component_version) values (gen_random_uuid(), ''changelog_viewed'', gen_random_uuid(), ''updates'', ''learner'', 1) returning id::text')), 'ERR: permission denied for');
  r := r || pg_temp.chk('R5', 'nobody empties it directly', pg_temp.deny(pg_temp.run_as(v_sa, 'with d as (delete from public.community_events returning 1) select count(*)::text from d')), 'ERR: permission denied for');
  r := r || pg_temp.chk('R6', 'signed out, no summary', pg_temp.deny(pg_temp.run_as(null, 'select public.admin_community_summary()::text')), 'ERR: permission denied for');
  r := r || pg_temp.chk('R7', 'a learner gets no summary', pg_temp.run_as(v_a, 'select public.admin_community_summary()::text'), 'ERR: Admins only');
  r := r || pg_temp.chk('R8', 'a switched-off admin gets none either', pg_temp.run_as(v_of, 'select public.admin_community_summary()::text'), 'ERR: Admins only');
  r := r || pg_temp.chk('R9', 'a learner cannot run the clear-out', pg_temp.deny(pg_temp.run_as(v_a, 'select public.delete_old_community_events()::text')), 'ERR: permission denied for');

  -- ---- A: the summary (other lines may already be in the table, so it is compared as before and after) ------------------------------------------
  v_sum := pg_temp.run_as(v_sa, 'select public.admin_community_summary()::text')::jsonb;
  v_base := coalesce((select (x ->> 'times')::bigint from jsonb_array_elements(v_sum -> 'events') x where x ->> 'event' = 'platform_share_initiated'), 0);
  perform pg_temp.log(pg_temp.ev('platform_share_initiated', v_v2));
  perform pg_temp.log(pg_temp.ev('platform_share_initiated', v_v2, '{"campaign_tag": "test-run"}'));
  v_sum := pg_temp.run_as(v_sa, 'select public.admin_community_summary()::text')::jsonb;
  r := r || pg_temp.chk('A1', 'the summary counts a new line and leaves out one filed under a test tag',
    ((select (x ->> 'times')::bigint from jsonb_array_elements(v_sum -> 'events') x where x ->> 'event' = 'platform_share_initiated') - v_base)::text, '1');
  r := r || pg_temp.chk('A2', 'it gives the breakdown by page, role, card and device, and never a browser number',
    ((select count(*) from jsonb_array_elements(v_sum -> 'breakdown') x where x ->> 'event' = 'platform_share_initiated' and x ->> 'action' = 'spread_word' and x ->> 'page' = 'support') > 0
     and position(v_v2::text in v_sum::text) = 0 and position(v_v1::text in v_sum::text) = 0)::text, 'true');
  r := r || pg_temp.chk('A3', 'days with nothing give empty lists', pg_temp.run_as(v_sa, 'select public.admin_community_summary(''2020-01-01'', ''2020-01-31'')->>''events'''), '[]');
  r := r || pg_temp.chk('A4', 'a backwards or over-long range is refused', pg_temp.run_as(v_sa, 'select public.admin_community_summary(''2020-02-01'', ''2020-01-01'')::text'), 'ERR: Choose a range of at most 400 days');

  -- ---- K: keeping -------------------------------------------------------------------------------------------------------------------------------
  insert into community_events (event_id, created_at, event_name, visitor_id, page, role, component_version) values
    (gen_random_uuid(), now() - interval '14 months', 'changelog_viewed', v_v1, 'updates', 'visitor', 1),
    (gen_random_uuid(), now() - interval '12 months', 'changelog_viewed', v_v2, 'updates', 'visitor', 1);
  perform public.delete_old_community_events();
  r := r || pg_temp.chk('K1', 'lines older than 13 months go, younger ones stay',
    (select count(*) filter (where created_at < now() - interval '13 months')::text || ' ' || count(*) filter (where created_at < now() - interval '11 months')::text from community_events where visitor_id in (v_v1, v_v2)), '0 1');
  r := r || pg_temp.chk('K2', 'the daily clear-out is scheduled once',
    case when exists (select 1 from pg_extension where extname = 'pg_cron') then (select count(*)::text from cron.job where jobname = 'delete-old-community-events') else '1' end, '1');

  select count(*) filter (where l like '% FAIL (%'), count(*) filter (where l like '% ok'), count(*) into nfail, nok, nlines
    from unnest(string_to_array(rtrim(r, E'\n'), E'\n')) l;
  raise exception 'community_events: % ok, % FAIL, % lines%', nok, nfail, nlines, E'\n' || r;
  end;
end $$;
