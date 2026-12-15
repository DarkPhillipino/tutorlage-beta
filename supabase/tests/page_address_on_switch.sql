-- Rolled-back test of migration 20261212100000_page_address_on_switch.sql (PM line 138 a, 1 Dec 2026). Run it TOGETHER with the migration (one statement; the last line
-- raises so everything is undone) or alone after the apply. Made-up tutors only, with first names that no real address can be.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); tc uuid := gen_random_uuid(); td uuid := gen_random_uuid(); te uuid := gen_random_uuid(); lrn uuid := gen_random_uuid();
  nm text := 'Zzaddr' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6);
  w text;
  t text; a1 text; a2 text;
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
    w := upper(nm);
    update public.system_settings set setting_value = 'false'::jsonb where setting_key = 'tutor_personal_codes_auto';  -- as production: no code is made for a new tutor

    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x, z, 'authenticated', 'authenticated', 'pa.' || x || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Tessa', 'date_of_birth', adult), '{}' from unnest(array[ta, tb, tc, td, te]) x;
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
      (lrn, z, 'authenticated', 'authenticated', 'pa.l.' || lrn || '@example.invalid', jsonb_build_object('role', 'student', 'first_name', 'Lee', 'date_of_birth', adult), '{}');
    update profiles set full_name = nm || ' Surnamesson' where id in (ta, tb, tc, td);
    -- te's first name is another tutor's company code
    update profiles set full_name = nm || 'x Other' where id = te;
    update tutor_profiles set is_verified = true, current_tier_id = 1, current_sub_tier_id = '1A' where id = any (array[ta, tb, te]);
    update tutor_profiles set is_verified = true, current_tier_id = 4, current_sub_tier_id = '4C' where id = td;
    update tutor_profiles set is_verified = false where id = tc;
    -- the three production tutors' state: verified with a level, no address, no page row, no code
    delete from tutor_public_profile where tutor_id = any (array[ta, tb, tc, td, te]);
    delete from tutor_page_addresses where tutor_id = any (array[ta, tb, tc, td, te]);
    delete from promo_codes where owner_tutor_id = any (array[ta, tb, tc, td, te]);
    insert into promo_codes (code, label, percent_off, uses_per_account, active) values (upper(nm || 'x'), 'zz test', 10, 3, true);
    perform pg_temp.seed_verified_mark(ta, 'Mathematics');
    insert into tutor_subject_competencies (tutor_id, subject_name, curriculum, min_grade_level, max_grade_level, verification_status) values (ta, 'Mathematics', 'caps', 'Grade 8', 'Grade 12', 'verified');
    insert into tutor_availability (tutor_id, day_of_week, start_time, end_time) select ta, d, '17:00', '20:00' from unnest(array[1, 3]) d;

    -- A. before the switch
    r := r || pg_temp.chk('A1', 'verified, a level, no address: can be public, is not, no code yet', pg_temp.run_as(ta, 'select concat_ws(''/'', public.my_public_profile() ->> ''can_be_public'', public.my_public_profile() ->> ''is_public'', coalesce(public.my_public_profile() ->> ''code'', ''none''))'), 'true/false/none');
    r := r || pg_temp.chk('A2', 'looking makes no address and no page row', (select count(*) from tutor_page_addresses where tutor_id = ta)::text || '/' || (select count(*) from tutor_public_profile where tutor_id = ta)::text, '0/0');
    t := pg_temp.run_as(ta, 'select public.set_my_public_profile(false)::text');
    r := r || pg_temp.chk('A3', 'switching off with no address: allowed, makes no address', (t not like 'ERR%')::text || '/' || (select count(*) from tutor_page_addresses where tutor_id = ta)::text, 'true/0');

    -- B. the switch gives the address
    t := pg_temp.run_as(ta, 'select public.set_my_public_profile(true)::text');
    r := r || pg_temp.chk('B1', 'switching on is allowed', (t not like 'ERR%')::text, 'true');
    select address into a1 from tutor_page_addresses where tutor_id = ta;
    r := r || pg_temp.chk('B2', 'the address is made from the first name', a1, w);
    r := r || pg_temp.chk('B3', 'the tutor reads it back as the code of a live page', pg_temp.run_as(ta, 'select concat_ws(''/'', public.my_public_profile() ->> ''can_be_public'', public.my_public_profile() ->> ''is_public'', public.my_public_profile() ->> ''code'')'), 'true/true/' || w);
    r := r || pg_temp.chk('B4', 'a visitor opens the page by it, first name only', coalesce(pg_temp.run_as(null, format('select public.public_tutor_page(%L) ->> ''first_name''', lower(w))), 'null'), nm);
    r := r || pg_temp.chk('B5', 'the booking page answers a signed-in family for it', pg_temp.run_as(lrn, format('select (public.tutor_booking_page(%L) is not null)::text', w)), 'true');
    r := r || pg_temp.chk('B6', 'the consent and its basis are recorded as the tutor''s own act', (select (consent_at is not null)::text || '/' || basis from tutor_public_profile where tutor_id = ta), 'true/switched on by the tutor, after the tick');
    t := pg_temp.run_as(ta, 'select public.set_my_public_profile(false)::text');
    r := r || pg_temp.chk('B7', 'off again: the page is gone, the address is kept', coalesce(public.public_tutor_page(w)::text, 'null') || '/' || (select address from tutor_page_addresses where tutor_id = ta), 'null/' || w);
    t := pg_temp.run_as(ta, 'select public.set_my_public_profile(true)::text');
    r := r || pg_temp.chk('B8', 'on again: the same address, still one', (select string_agg(address, ',') from tutor_page_addresses where tutor_id = ta), w);

    -- C. names that clash
    t := pg_temp.run_as(tb, 'select public.set_my_public_profile(true)::text');
    select address into a2 from tutor_page_addresses where tutor_id = tb;
    r := r || pg_temp.chk('C1', 'a second tutor of the same first name gets another address', (t not like 'ERR%')::text || '/' || a2, 'true/' || w || '1');
    t := pg_temp.run_as(te, 'select public.set_my_public_profile(true)::text');
    r := r || pg_temp.chk('C2', 'a first name that is already a company code gets another word', (t not like 'ERR%')::text || '/' || (select address from tutor_page_addresses where tutor_id = te), 'true/' || w || 'X1');

    -- D. who still cannot, and gets no address
    r := r || pg_temp.chk('D1', 'not approved: refused in plain words', left(pg_temp.run_as(tc, 'select public.set_my_public_profile(true)::text'), 51), 'ERR: Your page can be switched on once you are appr');
    r := r || pg_temp.chk('D2', 'a hidden Tier 4 level: refused', pg_temp.run_as(td, 'select public.set_my_public_profile(true)::text'), 'ERR: Your page can be switched on once you are approved');
    r := r || pg_temp.chk('D3', 'neither was given an address or a page row', (select count(*) from tutor_page_addresses where tutor_id in (tc, td))::text || '/' || (select count(*) from tutor_public_profile where tutor_id in (tc, td))::text, '0/0');
    r := r || pg_temp.chk('D4', 'a learner is refused', left(pg_temp.run_as(lrn, 'select public.set_my_public_profile(true)::text'), 36), 'ERR: Only a tutor has a public page');
    r := r || pg_temp.chk('D5', 'the app still cannot make an address itself', has_function_privilege('authenticated', 'public.ensure_tutor_page_address(uuid)', 'execute')::text || '/' || has_function_privilege('anon', 'public.set_my_public_profile(boolean)', 'execute')::text || '/' || has_function_privilege('authenticated', 'public.set_my_public_profile(boolean)', 'execute')::text, 'false/false/true');
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'% lines, % FAIL/ABORT\n%', nlines, nfail, r;
end $$;
