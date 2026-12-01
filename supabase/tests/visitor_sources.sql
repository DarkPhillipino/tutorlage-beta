-- Rolled-back test of 20261204100000_visitor_sources.sql (where people come from; PM line 118).
-- Run with the runner after every earlier migration the database lacks. Made-up people and visitors, undone with everything else.
-- Every line ends "ok" or "FAIL (want ...)".
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  p1 uuid := gen_random_uuid(); p2 uuid := gen_random_uuid(); t1 uuid := gen_random_uuid(); old uuid := gen_random_uuid(); ad uuid := gen_random_uuid(); demo uuid := gen_random_uuid();
  v1 uuid := gen_random_uuid(); v2 uuid := gen_random_uuid(); v3 uuid := gen_random_uuid(); v4 uuid := gen_random_uuid();
  la uuid := gen_random_uuid(); lm uuid := gen_random_uuid(); ln uuid := gen_random_uuid();
  j jsonb; j0 jsonb; v text; nfail int; nlines int; n int;
begin
  begin
  execute $mk$
    create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
      select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null')
             || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n'
    $f$ $mk$;
  execute $mk$
    create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      if p_u is null then
        perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
        set local role anon;
      else
        perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true);
        set local role authenticated;
      end if;
      begin
        execute p_sql into v;
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return coalesce(v, 'null');
      exception when others then
        reset role;
        perform set_config('request.jwt.claims', '', true);
        return 'ERR: ' || sqlerrm;
      end;
    end $f$ $mk$;
  -- one count as a signed-out visitor
  execute $mk$ create function pg_temp.visit(p_v uuid, p_event text, p_source text, p_tag text, p_page text) returns text language sql as $f$
      select pg_temp.run_as(null, format('select public.log_visit(%L, %L, %L, %L, %L)::text', p_v, p_event, p_source, p_tag, p_page)) $f$ $mk$;
  -- the totals of one source and tag in the admin answer, over all weeks
  execute $mk$ create function pg_temp.tot(p_j jsonb, p_source text, p_tag text) returns text language sql as $f$
      select concat_ws(' ', sum((x ->> 'visitors')::int), sum((x ->> 'signup_opens')::int), sum((x ->> 'accounts')::int), sum((x ->> 'verified_tutors')::int), sum((x ->> 'booking')::int))
        from jsonb_array_elements(p_j -> 'rows') x where x ->> 'source' = p_source and (x ->> 'tag') is not distinct from p_tag $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values (ad, z, 'authenticated', 'authenticated', 'src.' || ad || '@example.invalid', '{}', '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values (ad, 'Ada', 'Admin', 'src.' || ad || '@example.invalid', '', 'super_admin', true);
  j0 := (pg_temp.run_as(ad, 'select public.admin_where_from(4)::text'))::jsonb;

  v := pg_temp.visit(v1, 'visit', 'tag', 'F1', 'teach');
  perform pg_temp.visit(v1, 'visit', 'tag', 'f1', 'teach'), pg_temp.visit(v1, 'signup_open', 'google', null, 'signup'), pg_temp.visit(v1, 'visit', 'whatsapp', null, 'home');
  r := r || pg_temp.chk('V1', 'a signed-out visitor is counted', v, '');
  r := r || pg_temp.chk('V2', 'the FIRST source stays, the tag in lower case', (select source || ' ' || tag || ' ' || first_page from visit_sources where visitor_id = v1), 'tag f1 teach');
  r := r || pg_temp.chk('V3', 'one visit and one sign-up open per browser per day, however often it is sent', (select string_agg(event || ' ' || c, ', ' order by event) from (select event, count(*)::text c from visit_days where visitor_id = v1 group by event) x), 'signup_open 1, visit 1');
  perform pg_temp.visit(v2, 'visit', 'google', 'ignored', 'home'), pg_temp.visit(v3, 'visit', 'tag', 'test-run', 'home');
  r := r || pg_temp.chk('V4', 'a kind without a tag keeps none', (select source || ' ' || coalesce(tag, 'none') from visit_sources where visitor_id = v2), 'google none');
  perform pg_temp.visit(v4, 'visit', 'tag', 'https://x.example/?q=secret', 'home'), pg_temp.visit(v4, 'visit', 'referrer', null, 'home'), pg_temp.visit(v4, 'click', 'google', null, 'home'),
          pg_temp.visit(v4, 'visit', 'tutor', null, 'home'), pg_temp.visit(v4, 'visit', 'direct', null, '/secret/path');
  r := r || pg_temp.chk('V5', 'anything of another shape is ignored: an address, an unknown kind, event or page, a tutor without a code', (select count(*)::text from visit_sources where visitor_id = v4), '0');
  r := r || pg_temp.chk('V6', 'the tables are closed to visitors and to the signed-in',
    (pg_temp.run_as(null, 'select count(*)::text from public.visit_sources') like 'ERR: permission denied%')::text || ' ' || (pg_temp.run_as(ad, 'select count(*)::text from public.account_sources') like 'ERR: permission denied%')::text, 'true true');
  r := r || pg_temp.chk('V7', 'no column could hold an IP address, an address or search words',
    (select string_agg(table_name || ':' || column_name, ',' order by table_name, column_name) from information_schema.columns where table_schema = 'public' and table_name in ('visit_sources', 'visit_days', 'account_sources')),
    'account_sources:first_page,account_sources:first_seen,account_sources:profile_id,account_sources:recorded_at,account_sources:source,account_sources:tag,visit_days:day,visit_days:event,visit_days:visitor_id,visit_sources:created_at,visit_sources:first_page,visit_sources:source,visit_sources:tag,visit_sources:visitor_id');

  -- accounts: p1 signed up with the browser number kept at sign-up and confirms on another browser; p2 by Google (no number kept); old is an old account; demo is a test account
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data, created_at)
    select u, z, 'authenticated', 'authenticated', 'src.' || u || '@example.invalid', jsonb_build_object('role', rl, 'first_name', 'Test', 'date_of_birth', adult) || extra, '{}', made
      from (values (p1, 'parent', jsonb_build_object('visitor_id', v1), now()), (p2, 'parent', '{}'::jsonb, now()), (t1, 'tutor', jsonb_build_object('visitor_id', 'not-a-number'), now()),
                   (old, 'parent', '{}'::jsonb, now() - interval '20 days'), (demo, 'parent', '{}'::jsonb, now())) x(u, rl, extra, made);
  insert into paying_customer_exclusions (profile_id, reason) values (demo, 'a made-up test account');
  perform pg_temp.run_as(p1, format('select public.record_my_source(%L)::text', v2));
  r := r || pg_temp.chk('A1', 'the number kept at sign-up comes before the confirming browser''s', (select source || ' ' || tag from account_sources where profile_id = p1), 'tag f1');
  perform pg_temp.run_as(p1, format('select public.record_my_source(%L)::text', v2));
  perform pg_temp.run_as(p2, format('select public.record_my_source(%L)::text', v2));
  perform pg_temp.run_as(t1, format('select public.record_my_source(%L)::text', v1));
  perform pg_temp.run_as(demo, format('select public.record_my_source(%L)::text', v2));
  perform pg_temp.run_as(old, format('select public.record_my_source(%L)::text', v2));
  r := r || pg_temp.chk('A2', 'once only, and a new account by Google takes the calling browser''s', (select source from account_sources where profile_id = p2) || ' ' || (select count(*)::text from account_sources where profile_id = p1), 'google 1');
  r := r || pg_temp.chk('A3', 'an unreadable kept number falls back to the browser''s', (select source || ' ' || tag from account_sources where profile_id = t1), 'tag f1');
  r := r || pg_temp.chk('A4', 'an account older than 14 days gets none', (select count(*)::text from account_sources where profile_id = old), '0');
  r := r || pg_temp.chk('A5', 'a signed-out visitor cannot record one', (pg_temp.run_as(null, format('select public.record_my_source(%L)::text', v2)) like 'ERR: permission denied%')::text, 'true');

  -- learners: an adult learner keeps a source; a learner under 18, and a learner with no date of birth yet, keep none
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data, created_at)
    values (la, z, 'authenticated', 'authenticated', 'src.' || la || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Ada', 'date_of_birth', adult), '{}', now()),
           (ln, z, 'authenticated', 'authenticated', 'src.' || ln || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Nol', 'date_of_birth', adult), '{}', now());
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data, created_at)
    values (lm, z, 'authenticated', 'authenticated', 'src.' || lm || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Min', 'date_of_birth', (current_date - interval '12 years')::date::text),
            jsonb_build_object('created_by_guardian', p1, 'relationship', 'mother'), now());
  update profiles set date_of_birth = adult::date where id = la;
  update profiles set date_of_birth = null where id = ln;
  perform pg_temp.run_as(u, format('select public.record_my_source(%L)::text', v2)) from unnest(array[la, lm, ln]) u;
  r := r || pg_temp.chk('A6', 'an adult learner keeps a source; a learner under 18 and one with no date of birth keep none',
    concat_ws(' ', (select count(*) from account_sources where profile_id = la), (select count(*) from account_sources where profile_id = lm), (select count(*) from account_sources where profile_id = ln)), '1 0 0');
  delete from account_sources where profile_id = la;

  update tutor_profiles set is_verified = true where id = t1;
  -- one booked lesson for p1, written directly (the booking rules are tested elsewhere)
  set local session_replication_role = replica;
  insert into session_requests (student_id, requested_by_profile_id, requested_start, status) values (p1, p1, now() + interval '3 days', 'accepted');
  set local session_replication_role = origin;
  j := (pg_temp.run_as(ad, 'select public.admin_where_from(4)::text'))::jsonb;
  r := r || pg_temp.chk('R1', 'the faculty tag: one visitor, one sign-up open, two accounts, one verified tutor', pg_temp.tot(j, 'tag', 'f1'), '1 1 2 1 1');
  r := r || pg_temp.chk('R2', 'Google: the visit counted, the account counted, the test account left out',
    concat_ws(' ', split_part(pg_temp.tot(j, 'google', null), ' ', 1)::int - coalesce(nullif(split_part(pg_temp.tot(j0, 'google', null), ' ', 1), '')::int, 0), split_part(pg_temp.tot(j, 'google', null), ' ', 3)), '1 1');
  r := r || pg_temp.chk('R3', 'a tag beginning "test" is left out', coalesce(nullif(pg_temp.tot(j, 'tag', 'test-run'), ''), 'none'), 'none');
  r := r || pg_temp.chk('R4', 'the old account counts only if it is inside the weeks asked for, as "none"', (select (sum((x ->> 'accounts')::int) >= 1)::text from jsonb_array_elements(j -> 'rows') x where x ->> 'source' = 'none'), 'true');
  r := r || pg_temp.chk('R5', 'the faculty message block is there since 28 November', j -> 'faculty' ->> 'since', '2026-11-28');
  insert into founding_page_events (visitor_id, event, src, created_at) values (v1, 'open', 'f1', '2026-11-29 09:00+02'), (v1, 'open', 'f1', '2026-11-29 10:00+02'), (v2, 'open', null, '2026-11-29 09:00+02'), (v3, 'open', 'f1', '2026-11-27 09:00+02');
  j := (pg_temp.run_as(ad, 'select public.admin_where_from(4)::text'))::jsonb;
  r := r || pg_temp.chk('R6', 'and counts unique f1 visitors from that day only', ((j -> 'faculty' ->> 'visitors')::int - coalesce((j0 -> 'faculty' ->> 'visitors')::int, 0))::text, '1');
  r := r || pg_temp.chk('R7', 'only admins read the screen and the person''s source',
    (pg_temp.run_as(p1, 'select public.admin_where_from(4)::text') = 'ERR: Admins only')::text || ' ' || (pg_temp.run_as(p1, format('select count(*)::text from public.admin_account_sources(array[%L]::uuid[])', p1)) = 'ERR: Admins only')::text, 'true true');
  r := r || pg_temp.chk('R8', 'the admin reads a person''s source', pg_temp.run_as(ad, format('select source || %L || tag from public.admin_account_sources(array[%L]::uuid[])', ' ', p1)), 'tag f1');

  insert into account_deletion_records (closure_id, profile_id, role, started_by, started_how, closed_at, deleted, kept, outside)
    values (gen_random_uuid(), p2, 'parent', p2, 'self', now(), '{}', '{}', '{}');
  r := r || pg_temp.chk('C1', 'closing an account removes its source and says so', (select count(*)::text from account_sources where profile_id = p2) || ' ' || (select deleted ->> 'account_source' from account_deletion_records where profile_id = p2), '0 1');
  update visit_sources set created_at = now() - interval '26 months' where visitor_id = v2;
  update visit_days set day = (now() - interval '26 months')::date where visitor_id = v2;
  perform delete_old_visit_counts();
  r := r || pg_temp.chk('C2', 'counts older than 25 months go; newer ones stay', (select count(*)::text from visit_sources where visitor_id in (v1, v2)), '1');
  r := r || pg_temp.chk('C3', 'the daily clean-up is scheduled once', (select count(*)::text from cron.job where jobname = 'delete-old-visit-counts'), '1');
  select count(*) into n from visit_sources;
  insert into visit_sources (visitor_id, source, first_page) select gen_random_uuid(), 'direct', 'home' from generate_series(1, 3000);
  perform pg_temp.visit(v4, 'visit', 'direct', null, 'home');
  perform pg_temp.visit(v1, 'signup_open', 'direct', null, 'signup');
  r := r || pg_temp.chk('C4', 'over 3000 new numbers in an hour, no further new one is kept; a known one still counts', (select count(*)::text from visit_sources where visitor_id = v4) || ' ' || (select count(*)::text from visit_days where visitor_id = v1), '0 2');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'WHERE PEOPLE COME FROM TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
