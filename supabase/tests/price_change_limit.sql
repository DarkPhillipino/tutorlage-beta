-- ROLLED BACK ONLY. Test of migration 20261214100000_price_change_limit.sql (PM line 128 F9). Run after every earlier file. The last line raises so everything is
-- undone. Never run bare on production. Made-up people only. Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000'; adult text := (current_date - interval '40 years')::date::text;
  ta uuid := gen_random_uuid(); t text; j jsonb; v_at timestamptz; v_today date := (now() at time zone 'Africa/Johannesburg')::date;
  nfail int; nlines int;
begin
  begin
  execute $mk$ create function pg_temp.chk(p_label text, p_got text, p_want text) returns text language sql as $f$
    select p_label || ': ' || case when p_got is not distinct from p_want then 'ok' else 'FAIL got ' || coalesce(p_got, 'null') || ' (want ' || coalesce(p_want, 'null') || ')' end || E'\n' $f$ $mk$;
  execute $mk$ create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      if p_u is null then perform set_config('request.jwt.claims', '', true); set local role anon;
      else perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true); set local role authenticated; end if;
      begin execute p_sql into v; reset role; perform set_config('request.jwt.claims', '', true); return coalesce(v, 'null');
      exception when others then reset role; perform set_config('request.jwt.claims', '', true); return 'ERR: ' || sqlerrm; end;
    end $f$ $mk$;
  execute $mk$ create function pg_temp.setp(p_u uuid, p_price text) returns text language sql as $f$ select pg_temp.run_as(p_u, 'select coalesce(public.set_my_price(' || p_price || ') ->> ''chosen'', ''level'')') $f$ $mk$;
  execute $mk$ create function pg_temp.row_of(p_u uuid) returns text language sql as $f$ select coalesce((select coalesce(c.price_rand::text, 'level') from public.tutor_chosen_prices c where c.tutor_id = p_u), 'no row') $f$ $mk$;
  -- the last change, moved this many South African days back
  execute $mk$ create function pg_temp.aged(p_u uuid, p_days int) returns void language sql as $f$
    update public.tutor_chosen_prices set changed_at = (((now() at time zone 'Africa/Johannesburg')::date - p_days) + time '12:00') at time zone 'Africa/Johannesburg' where tutor_id = p_u $f$ $mk$;
  execute $mk$ create function pg_temp.say(p_day date) returns text language sql as $f$ select to_char(p_day, 'FMDD FMMonth YYYY') $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
  values (ta, z, 'authenticated', 'authenticated', 'limit.' || ta || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', 'Odette', 'date_of_birth', adult, 'phone_number', '081 234 5678'), '{}');
  update profiles set date_of_birth = adult::date where id = ta;
  update tutor_profiles set is_verified = true, current_tier_id = 2, current_sub_tier_id = '2C', credential_floor_sub_tier_id = null, institution_id = null where id = ta;
  update system_settings set setting_value = 'true'::jsonb where setting_key in ('commission_in_cents_enabled', 'tutor_price_slider_enabled');
  insert into policy_acceptances (profile_id, accepted_by_profile_id, document, version, method) values (ta, ta, 'terms', '2026-12-04', 'signup_checkbox');   -- F3: the tutor accepted the Terms that carry own prices
  update system_settings set setting_value = '"2026-12-04"'::jsonb where setting_key = 'tutor_price_since_terms_version';

  r := r || pg_temp.chk('A1 the limit is 30 days', (select setting_value::text from system_settings where setting_key = 'tutor_price_change_days'), '30');
  j := pg_temp.run_as(ta, 'select public.my_price_options()::text')::jsonb;
  r := r || pg_temp.chk('A2 never changed: free to change', concat_ws(' ', j ->> 'change_days', j ->> 'change_from' is null), '30 t');
  r := r || pg_temp.chk('A3 asking for the level price or the top of the slider when that is the price writes nothing', concat_ws(' ', pg_temp.setp(ta, 'null'), pg_temp.setp(ta, '280'), pg_temp.row_of(ta)), 'level level no row');

  r := r || pg_temp.chk('B1 the first change', concat_ws(' ', pg_temp.setp(ta, '255'), pg_temp.row_of(ta)), '255 255');
  j := pg_temp.run_as(ta, 'select public.my_price_options()::text')::jsonb;
  r := r || pg_temp.chk('B2 the screen is told the day they may change again', j ->> 'change_from', (v_today + 30)::text);
  r := r || pg_temp.chk('B3 another price is refused, naming the date', pg_temp.setp(ta, '200'),
    'ERR: You can change your price once in 30 days. You can change it again from ' || pg_temp.say(v_today + 30) || '.');
  r := r || pg_temp.chk('B4 a return to the level price counts, either way of asking', concat_ws(' | ', pg_temp.setp(ta, 'null') like 'ERR: You can change your price once%', pg_temp.setp(ta, '280') like 'ERR: You can change your price once%', pg_temp.row_of(ta)), 't | t | 255');
  r := r || pg_temp.chk('B5 asking for the same price again is allowed and moves nothing', concat_ws(' ', pg_temp.setp(ta, '255'), pg_temp.row_of(ta), (select (changed_at <= now())::text from tutor_chosen_prices where tutor_id = ta)), '255 255 true');

  perform pg_temp.aged(ta, 29);
  r := r || pg_temp.chk('C1 on the 29th day still refused, naming tomorrow', pg_temp.setp(ta, '200'),
    'ERR: You can change your price once in 30 days. You can change it again from ' || pg_temp.say(v_today + 1) || '.');
  perform pg_temp.aged(ta, 30);
  select changed_at into v_at from tutor_chosen_prices where tutor_id = ta;
  r := r || pg_temp.chk('C2 on the 30th day the screen says nothing', (pg_temp.run_as(ta, 'select public.my_price_options()::text')::jsonb ->> 'change_from' is null)::text, 'true');
  t := pg_temp.setp(ta, 'null');   -- a statement of its own, so the next one reads what it wrote
  r := r || pg_temp.chk('C3 and the change goes through, with a new time', concat_ws(' ', t, pg_temp.row_of(ta), (select (changed_at > v_at)::text from tutor_chosen_prices where tutor_id = ta)), 'level level true');
  r := r || pg_temp.chk('C4 the return to the level price started a new 30 days', (pg_temp.setp(ta, '255') like 'ERR: You can change your price once%')::text, 'true');

  update system_settings set setting_value = '0'::jsonb where setting_key = 'tutor_price_change_days';
  r := r || pg_temp.chk('D1 the limit set to 0: no limit', concat_ws(' ', pg_temp.setp(ta, '255'), pg_temp.setp(ta, '200'), pg_temp.run_as(ta, 'select public.my_price_options()::text')::jsonb ->> 'change_from' is null), '255 200 t');
  update system_settings set setting_value = '7'::jsonb where setting_key = 'tutor_price_change_days';
  r := r || pg_temp.chk('D2 and any other number of days is used', pg_temp.setp(ta, '150'), 'ERR: You can change your price once in 7 days. You can change it again from ' || pg_temp.say(v_today + 7) || '.');
  update system_settings set setting_value = 'false'::jsonb where setting_key = 'tutor_price_slider_enabled';
  r := r || pg_temp.chk('D3 switched off: closed as before', concat_ws(' | ', pg_temp.run_as(ta, 'select public.my_price_options()::text'), pg_temp.setp(ta, '150')), '{"open": false} | ERR: Setting your own price is not open');
  r := r || pg_temp.chk('E1 closed doors', concat_ws(' ', has_function_privilege('authenticated', 'public.tutor_price_change_from(uuid)', 'execute'), has_function_privilege('anon', 'public.set_my_price(integer)', 'execute'),
        has_function_privilege('anon', 'public.my_price_options()', 'execute'), has_function_privilege('authenticated', 'public.set_my_price(integer)', 'execute'), has_function_privilege('authenticated', 'public.my_price_options()', 'execute')), 'f f f t t');

  exception when others then
    r := r || 'UNEXPECTED: FAIL ' || sqlstate || ' ' || sqlerrm || E'\n';
  end;
  select count(*) into nfail from regexp_matches(r, ': FAIL|FAIL ', 'g');
  select count(*) into nlines from regexp_matches(r, E': (ok|FAIL)', 'g');
  raise exception E'PRICE CHANGE LIMIT TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
