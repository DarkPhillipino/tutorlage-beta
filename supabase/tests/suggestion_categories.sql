-- Rolled-back test of migration 20261226100000_suggestion_categories.sql (categories, page, reference code, two more statuses, related issue, 24 months).
-- Run the migration together with this file in one rolled-back statement (on a database that lacks earlier files, list them first, in order):
--   node scripts/run-rolled-back-test.mjs <out.sql> supabase/tests/suggestion_categories.sql supabase/migrations/20261226100000_suggestion_categories.sql
-- Fixtures are made-up people (example.invalid). Every line ends "ok" or "FAIL (want ...)"; the block raises an error at the end on purpose so nothing is kept.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  v_a  uuid := gen_random_uuid();    -- a learner
  v_b  uuid := gen_random_uuid();    -- a second person (a tutor)
  v_h  uuid := gen_random_uuid();    -- a learner under a safety hold
  v_sa uuid := gen_random_uuid();    -- super_admin
  v_su uuid := gen_random_uuid();    -- support_agent
  v_of uuid := gen_random_uuid();    -- an admin whose access is switched off
  v_ref text; v_ref2 text; v_id uuid; v_old uuid; v_new uuid; v_held uuid; v_first timestamptz;
  t text; nfail int; nok int; nlines int;
begin
  begin
  execute $mk$
    create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
      select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null')
             || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n'
    $f$ $mk$;
  execute $mk$
    create function pg_temp.pfx(p_got text, p_prefix text) returns text language sql as $f$
      select case when p_got like p_prefix || '%' then p_prefix else p_got end
    $f$ $mk$;
  -- run one query as a person (null = signed out; 'service' = the server's key) and return its one answer, or ERR: and the database's own words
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
    create function pg_temp.deny(p_got text) returns text language sql as $f$ select pg_temp.pfx(p_got, 'ERR: permission denied for') $f$ $mk$;
  execute $mk$
    create function pg_temp.send(p_u uuid, p_body text, p_category text, p_route text) returns text language sql as $f$
      select pg_temp.run_as(p_u, format('select public.send_platform_suggestion(%L, %L, %L)', p_body, p_category, p_route))
    $f$ $mk$;
  execute $mk$
    create function pg_temp.handle(p_u uuid, p_id uuid, p_status text, p_note text) returns text language sql as $f$
      select pg_temp.run_as(p_u, format('select public.admin_handle_suggestion(%L, %L, %L)->>''status''', p_id, p_status, p_note))
    $f$ $mk$;
  execute $mk$
    create function pg_temp.issue(p_u uuid, p_id uuid, p_issue text) returns text language sql as $f$
      select pg_temp.run_as(p_u, format('select coalesce(public.admin_set_suggestion_issue(%L, %L)->>''related_issue'', ''(none)'')', p_id, p_issue))
    $f$ $mk$;

  -- ---- people ---------------------------------------------------------------------------------------------------------------------------------
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (v_a,  z, 'authenticated', 'authenticated', 'sc.a.'  || v_a  || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Ann', 'surname', 'Learner', 'date_of_birth', adult), '{}'),
    (v_b,  z, 'authenticated', 'authenticated', 'sc.b.'  || v_b  || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Ben', 'surname', 'Tutor', 'date_of_birth', adult), '{}'),
    (v_h,  z, 'authenticated', 'authenticated', 'sc.h.'  || v_h  || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Hal', 'surname', 'Held', 'date_of_birth', adult), '{}'),
    (v_sa, z, 'authenticated', 'authenticated', 'sc.sa.' || v_sa || '@example.invalid', jsonb_build_object('first_name', 'Sue', 'surname', 'Super', 'date_of_birth', adult), '{}'),
    (v_su, z, 'authenticated', 'authenticated', 'sc.su.' || v_su || '@example.invalid', jsonb_build_object('first_name', 'Sam', 'surname', 'Support', 'date_of_birth', adult), '{}'),
    (v_of, z, 'authenticated', 'authenticated', 'sc.of.' || v_of || '@example.invalid', jsonb_build_object('first_name', 'Olly', 'surname', 'Off', 'date_of_birth', adult), '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
    (v_sa, 'Sue', 'Super', 'sc.sa.' || v_sa || '@example.invalid', '', 'super_admin', true),
    (v_su, 'Sam', 'Support', 'sc.su.' || v_su || '@example.invalid', '', 'support_agent', true),
    (v_of, 'Olly', 'Off', 'sc.of.' || v_of || '@example.invalid', '', 'support_agent', false);
  r := r || 'S0 setup: a learner, a tutor, a learner under a safety hold, a super admin, a support agent, a switched-off support agent' || E'\n';

  -- ---- W: sending ------------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('W1', 'the app that is live today (a plain insert of two columns) still works',
    pg_temp.run_as(v_a, format('with x as (insert into public.platform_suggestions (user_id, body) values (%L, ''old app'') returning 1) select ''done''', v_a)), 'done');
  select (coalesce(category, '-') || '|' || coalesce(route, '-') || '|' || (reference ~ '^FB-[2-9A-HJKMNP-Z]{4}$')::text || '|' || status) into t from platform_suggestions where user_id = v_a and body = 'old app';
  r := r || pg_temp.chk('W2', 'it has no category or page, has a reference, is new', t, '-|-|true|new');
  v_ref := pg_temp.send(v_a, E' A search box, please \n', 'feature', '/support?src=wa&x=1#top');
  r := r || pg_temp.chk('W3', 'the function answers with the reference', (v_ref ~ '^FB-[2-9A-HJKMNP-Z]{4}$')::text, 'true');
  select (category || '|' || route || '|' || body || '|' || role) into t from platform_suggestions where reference = v_ref;
  r := r || pg_temp.chk('W4', 'the category is kept, the page is the path only, the text is trimmed, the role comes from the profile', t, 'feature|/support|A search box, please|student');
  v_ref2 := pg_temp.send(v_b, 'the tutor''s', null, 'https://example.invalid/a');
  select (category || '|' || coalesce(route, '-') || '|' || role) into t from platform_suggestions where reference = v_ref2;
  r := r || pg_temp.chk('W5', 'no category means general; a page that is not a plain path is left out and the message is still taken', t, 'general|-|tutor');
  v_ref2 := pg_temp.send(v_a, 'broken', 'website_problem', '/a%20b/old~page');
  select route into t from platform_suggestions where reference = v_ref2;
  r := r || pg_temp.chk('W5b', 'the address of a broken link keeps its percent signs', t, '/a%20b/old~page');
  r := r || pg_temp.chk('W6', 'two sends, two references', (v_ref is distinct from v_ref2)::text, 'true');
  r := r || pg_temp.chk('W7', 'a category that is not on the list is refused',
    pg_temp.pfx(pg_temp.send(v_a, 'x', 'payments', '/'), 'ERR: Please choose a category'), 'ERR: Please choose a category');
  r := r || pg_temp.chk('W8', 'all seven categories are accepted',
    (select string_agg(case when pg_temp.send(v_b, 'c ' || c, c, '/') like 'FB-%' then 'y' else 'n' end, '' order by c)
       from unnest(array['general', 'feature', 'website_problem', 'tutor_experience']) c), 'yyyy');
  r := r || pg_temp.chk('W9', 'the limit of 5 a day holds through the function (the tutor has 5)',
    pg_temp.pfx(pg_temp.send(v_b, 'sixth', 'other', '/'), 'ERR: You can send up to 5'), 'ERR: You can send up to 5');
  update platform_suggestions set created_at = now() - interval '2 days' where user_id = v_b;
  r := r || pg_temp.chk('W10', 'the other three categories are accepted too',
    (select string_agg(case when pg_temp.send(v_b, 'c ' || c, c, '/') like 'FB-%' then 'y' else 'n' end, '' order by c)
       from unnest(array['student_experience', 'accessibility', 'other']) c), 'yyy');
  r := r || pg_temp.chk('W11', 'an empty message and one over 1,000 characters are refused',
    pg_temp.pfx(pg_temp.send(v_a, E'  \n ', 'general', '/'), 'ERR: Please write') || ' / ' || pg_temp.pfx(pg_temp.send(v_a, repeat('a', 1001), 'general', '/'), 'ERR: Please keep'),
    'ERR: Please write / ERR: Please keep');
  r := r || pg_temp.chk('W12', 'a signed-out visitor cannot send', pg_temp.deny(pg_temp.send(null, 'spam', 'general', '/')), 'ERR: permission denied for');
  r := r || pg_temp.chk('W13', 'the server''s key cannot either', pg_temp.deny(pg_temp.run_as(null, 'select public.send_platform_suggestion(''x'')', 'service_role')), 'ERR: permission denied for');
  r := r || pg_temp.chk('W14', 'a person cannot set the category, page, reference, related issue or resolved time by a plain insert',
    pg_temp.deny(pg_temp.run_as(v_a, format('insert into public.platform_suggestions (user_id, body, category) values (%L, ''x'', ''feature'') returning ''done''', v_a))) || ' / ' ||
    pg_temp.deny(pg_temp.run_as(v_a, format('insert into public.platform_suggestions (user_id, body, route) values (%L, ''x'', ''/a'') returning ''done''', v_a))) || ' / ' ||
    pg_temp.deny(pg_temp.run_as(v_a, format('insert into public.platform_suggestions (user_id, body, reference) values (%L, ''x'', ''FB-AAAA'') returning ''done''', v_a))) || ' / ' ||
    pg_temp.deny(pg_temp.run_as(v_a, format('insert into public.platform_suggestions (user_id, body, related_issue) values (%L, ''x'', ''i'') returning ''done''', v_a))) || ' / ' ||
    pg_temp.deny(pg_temp.run_as(v_a, format('insert into public.platform_suggestions (user_id, body, resolved_at) values (%L, ''x'', now()) returning ''done''', v_a))),
    'ERR: permission denied for / ERR: permission denied for / ERR: permission denied for / ERR: permission denied for / ERR: permission denied for');

  -- ---- R: who can read and change (two people) ---------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('R1', 'neither person reads any row, their own included',
    pg_temp.run_as(v_a, 'select count(*)::text from public.platform_suggestions') || ' / ' || pg_temp.run_as(v_b, 'select count(*)::text from public.platform_suggestions'), '0 / 0');
  r := r || pg_temp.chk('R2', 'a signed-out visitor is refused', pg_temp.deny(pg_temp.run_as(null, 'select count(*)::text from public.platform_suggestions')), 'ERR: permission denied for');
  select id into v_id from platform_suggestions where reference = v_ref;
  r := r || pg_temp.chk('R3', 'a person cannot change or remove a row, their own or another''s',
    pg_temp.deny(pg_temp.run_as(v_a, format('update public.platform_suggestions set category = ''other'' where id = %L returning ''done''', v_id))) || ' / ' ||
    pg_temp.deny(pg_temp.run_as(v_b, format('delete from public.platform_suggestions where id = %L returning ''done''', v_id))),
    'ERR: permission denied for / ERR: permission denied for');
  r := r || pg_temp.chk('R4', 'a person, and a switched-off admin, cannot use either admin function',
    pg_temp.pfx(pg_temp.handle(v_b, v_id, 'done', null), 'ERR: Only an active admin') || ' / ' || pg_temp.pfx(pg_temp.issue(v_a, v_id, 'mine'), 'ERR: Only an active admin') || ' / ' ||
    pg_temp.pfx(pg_temp.handle(v_of, v_id, 'done', null), 'ERR: Only an active admin') || ' / ' || pg_temp.pfx(pg_temp.issue(v_of, v_id, 'x'), 'ERR: Only an active admin'),
    'ERR: Only an active admin / ERR: Only an active admin / ERR: Only an active admin / ERR: Only an active admin');
  r := r || pg_temp.chk('R5', 'a signed-out visitor cannot call them at all',
    pg_temp.deny(pg_temp.handle(null, v_id, 'done', null)) || ' / ' || pg_temp.deny(pg_temp.issue(null, v_id, 'x')), 'ERR: permission denied for / ERR: permission denied for');
  r := r || pg_temp.chk('R6', 'an admin reads the category, page and reference',
    pg_temp.run_as(v_su, format('select category || ''|'' || route || ''|'' || (reference = %L)::text from public.platform_suggestions where id = %L', v_ref, v_id)), 'feature|/support|true');

  -- ---- A: the admin's writes ---------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('A1', 'investigating and deferred are accepted', pg_temp.handle(v_su, v_id, 'investigating', null) || ' / ' || pg_temp.handle(v_su, v_id, 'deferred', 'later'), 'investigating / deferred');
  select coalesce(resolved_at::text, '-') into t from platform_suggestions where id = v_id;
  r := r || pg_temp.chk('A2', 'neither is "resolved"', t, '-');
  r := r || pg_temp.chk('A3', 'a word that is not a status is refused', pg_temp.pfx(pg_temp.handle(v_su, v_id, 'rejected', null), 'ERR: Choose a status'), 'ERR: Choose a status');
  r := r || pg_temp.chk('A4', 'done', pg_temp.handle(v_su, v_id, 'done', 'shipped'), 'done');
  select resolved_at into v_first from platform_suggestions where id = v_id;
  update platform_suggestions set resolved_at = v_first - interval '1 day' where id = v_id;
  r := r || pg_temp.chk('A5', 'done sets the resolved time', (v_first is not null)::text, 'true');
  r := r || pg_temp.chk('A6', 'saving the note again keeps it', pg_temp.handle(v_sa, v_id, 'done', 'shipped in December'), 'done');
  select (resolved_at = v_first - interval '1 day')::text into t from platform_suggestions where id = v_id;
  r := r || pg_temp.chk('A6b', 'the time did not move', t, 'true');
  r := r || pg_temp.chk('A7', 'back to read', pg_temp.handle(v_su, v_id, 'read', null), 'read');
  select coalesce(resolved_at::text, '-') into t from platform_suggestions where id = v_id;
  r := r || pg_temp.chk('A7b', 'the resolved time is cleared', t, '-');
  r := r || pg_temp.chk('A8', 'dismissed sets it too', pg_temp.handle(v_su, v_id, 'dismissed', null), 'dismissed');
  select (resolved_at is not null)::text into t from platform_suggestions where id = v_id;
  r := r || pg_temp.chk('A8b', 'it is set', t, 'true');
  r := r || pg_temp.chk('A9', 'the related issue is trimmed and stored', pg_temp.issue(v_su, v_id, E'  Release 2: search box \n'), 'Release 2: search box');
  r := r || pg_temp.chk('A10', 'it can be cleared', pg_temp.issue(v_su, v_id, '   '), '(none)');
  r := r || pg_temp.chk('A11', '201 characters are refused', pg_temp.pfx(pg_temp.issue(v_su, v_id, repeat('a', 201)), 'ERR: The related issue can be'), 'ERR: The related issue can be');
  r := r || pg_temp.chk('A12', 'an unknown suggestion is a plain answer', pg_temp.issue(v_su, gen_random_uuid(), 'x') , 'ERR: No such suggestion');

  -- ---- K: kept 24 months ---------------------------------------------------------------------------------------------------------------------------
  r := r || pg_temp.chk('K0', 'the learner under hold and another learner send one each',
    (pg_temp.send(v_h, 'held', 'general', '/') like 'FB-%')::text || ' / ' || (pg_temp.send(v_a, 'recent', 'general', '/') like 'FB-%')::text, 'true / true');
  select id into v_held from platform_suggestions where user_id = v_h;
  select id into v_new from platform_suggestions where user_id = v_a and body = 'recent';
  select id into v_old from platform_suggestions where user_id = v_a and body = 'old app';
  update platform_suggestions set created_at = now() - interval '25 months' where id in (v_old, v_held);
  update platform_suggestions set created_at = now() - interval '23 months' where id = v_new;
  r := r || pg_temp.chk('K1', 'a support agent places the hold', (pg_temp.run_as(v_su, format('select public.place_safety_hold(%L, ''test hold'')::text', v_h)) ~ '^[0-9]+$')::text, 'true');
  perform public.delete_old_platform_suggestions();
  r := r || pg_temp.chk('K2', '25 months old is removed, 23 months old stays, the held person''s stays',
    (not exists (select 1 from platform_suggestions where id = v_old))::text || ' / ' || (exists (select 1 from platform_suggestions where id = v_new))::text || ' / ' ||
    (exists (select 1 from platform_suggestions where id = v_held))::text, 'true / true / true');
  r := r || pg_temp.chk('K3', 'no person and no key can run the removal',
    pg_temp.deny(pg_temp.run_as(v_su, 'select public.delete_old_platform_suggestions()::text')) || ' / ' || pg_temp.deny(pg_temp.run_as(null, 'select public.delete_old_platform_suggestions()::text')) || ' / ' ||
    pg_temp.deny(pg_temp.run_as(null, 'select public.delete_old_platform_suggestions()::text', 'service_role')),
    'ERR: permission denied for / ERR: permission denied for / ERR: permission denied for');
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    execute 'select count(*)::text from cron.job where jobname = ''delete-old-suggestions''' into t;
    r := r || pg_temp.chk('K4', 'where the database has a scheduler, the daily job is there once', t, '1');
  end if;

  select count(*) filter (where l like '%FAIL%'), count(*) filter (where l like '% ok'), count(*) into nfail, nok, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'SUGGESTION CATEGORIES TEST (rolled back): % OK, % FAIL, % lines in all\n%', nok, nfail, nlines, r;
  end;
end $$;
