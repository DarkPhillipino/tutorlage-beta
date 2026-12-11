-- RUN THROUGH THE ROLLED-BACK RUNNER WITH THE MIGRATION (never bare on production):
--   node scripts/run-rolled-back-test.mjs out.sql supabase/tests/public_page_levels_4c_4d.sql supabase/migrations/20261222160000_public_page_levels_4c_4d.sql
-- Rolled-back test (11 Dec 2026): tutors at 4C and 4D get a public page like everyone else. The last line raises so everything is undone. Made-up people only.
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  tc uuid := gen_random_uuid(); td uuid := gen_random_uuid(); tb uuid := gen_random_uuid();
  cc text; cd text; nfail int; nlines int;
begin
  begin
    execute $mk$
      create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
        select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null') || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n' $f$ $mk$;
    execute $mk$
      create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
      declare v text;
      begin
        perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true); set local role authenticated;
        begin execute p_sql into v; reset role; return coalesce(v, 'null');
        exception when others then reset role; return 'ERR: ' || sqlerrm; end;
      end $f$ $mk$;
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select x, z, 'authenticated', 'authenticated', 'pl.' || x || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Zola', 'date_of_birth', adult), '{}' from unnest(array[tc, td, tb]) x;
    update tutor_profiles set current_tier_id = 4, current_sub_tier_id = '4C' where id = tc;
    update tutor_profiles set current_tier_id = 4, current_sub_tier_id = '4D' where id = td;
    update tutor_profiles set current_tier_id = 4, current_sub_tier_id = '4B' where id = tb;

    -- A. approval switches the page on at 4C, 4D and (as before) 4B
    update tutor_profiles set is_verified = true where id = any (array[tc, td, tb]);
    select address into cc from tutor_page_addresses where tutor_id = tc;
    select address into cd from tutor_page_addresses where tutor_id = td;
    r := r || pg_temp.chk('A1', 'a 4C tutor gets an address and her page on', (cc is not null)::text || '/' || (select is_public::text from tutor_public_profile where tutor_id = tc), 'true/true');
    r := r || pg_temp.chk('A2', 'a 4D tutor too', (cd is not null)::text || '/' || (select is_public::text from tutor_public_profile where tutor_id = td), 'true/true');
    r := r || pg_temp.chk('A3', 'a 4B tutor as before', (select is_public::text from tutor_public_profile where tutor_id = tb), 'true');
    r := r || pg_temp.chk('A4', 'each is told her page is live', (select count(*)::text from notifications where profile_id = any (array[tc, td, tb]) and type = 'public_page_live'), '3');

    -- B. the page itself
    r := r || pg_temp.chk('B1', 'the 4C page answers with its level and price', (public.public_tutor_page(cc) ->> 'level_id') || '/' || (public.public_tutor_page(cc) ->> 'price')::numeric::int, '4C/800');
    r := r || pg_temp.chk('B2', 'the 4D page answers with its level and price', (public.public_tutor_page(cd) ->> 'level_id') || '/' || (public.public_tutor_page(cd) ->> 'price')::numeric::int, '4D/1200');
    r := r || pg_temp.chk('B3', 'the booking page opens for 4D (signed in)', pg_temp.run_as(tb, format('select (public.tutor_booking_page(%L) is not null)::text', cd)), 'true');
    r := r || pg_temp.chk('B4', 'she sees the switch and her page on', pg_temp.run_as(td, 'select (public.my_public_profile() ->> ''can_be_public'') || ''/'' || (public.my_public_profile() ->> ''is_public'')'), 'true/true');
    r := r || pg_temp.chk('B5', 'she can switch it off', pg_temp.run_as(td, 'select public.set_my_public_profile(false)::text'), '');
    r := r || pg_temp.chk('B6', 'then it answers nothing', coalesce(public.public_tutor_page(cd)::text, 'null'), 'null');
    perform pg_temp.run_as(td, 'select public.set_my_public_profile(true)::text');
    r := r || pg_temp.chk('B7', 'and back on', (public.public_tutor_page(cd) is not null)::text, 'true');
    r := r || pg_temp.chk('B8', 'an unverified tutor still has no page', (select count(*)::text from tutor_profiles tp where not tp.is_verified and public.public_tutor_page((select address from tutor_page_addresses a where a.tutor_id = tp.id)) is not null), '0');
    r := r || pg_temp.chk('C1', 'the family price list still leaves 4C and 4D out', (pg_get_functiondef('public.available_price_levels'::regproc) ~ 'not in \(''4C'', ''4D''\)')::text, 'true');
  exception when others then
    r := r || E'ABORT before the end: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%' or l like 'ABORT%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'% lines, % FAIL/ABORT\n%', nlines, nfail, r;
end $$;
