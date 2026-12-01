-- ROLLED BACK ONLY. Test of 20261210110000_family_link_by_address.sql and 20261210120000_close_our_codes.sql (PM line 127). Run after every earlier file.
-- Made-up people only. Every line ends "ok" or "FAIL".
do $$
declare
  r text := ''; z uuid := '00000000-0000-0000-0000-000000000000'; adult text := (current_date - interval '40 years')::date::text;
  ta uuid := gen_random_uuid(); tn uuid := gen_random_uuid(); j uuid := gen_random_uuid(); late uuid := gen_random_uuid(); goo uuid := gen_random_uuid(); typed uuid := gen_random_uuid(); tt uuid := gen_random_uuid(); other uuid := gen_random_uuid(); z4 uuid := gen_random_uuid(); fin uuid := gen_random_uuid();
  acode text; nfail int; nlines int; v text;
begin
  begin
  execute $mk$ create function pg_temp.chk(p_label text, p_got text, p_want text) returns text language sql as $f$
    select p_label || ': ' || case when p_got is not distinct from p_want then 'ok' else 'FAIL got ' || coalesce(p_got, 'null') || ' (want ' || coalesce(p_want, 'null') || ')' end || E'\n' $f$ $mk$;
  execute $mk$ create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      if p_u is null then perform set_config('request.jwt.claims', '', true); set local role anon;
      else perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true); set local role authenticated; end if;
      begin execute p_sql into v; reset role; return coalesce(v, 'null');
      exception when others then reset role; return 'ERR: ' || sqlerrm; end;
    end $f$ $mk$;
  execute $mk$ create function pg_temp.person(p_id uuid, p_role text, p_first text, p_meta jsonb default '{}') returns void language sql as $f$
    insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data, created_at)
    values (p_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'rel.' || p_id || '@example.invalid',
            jsonb_build_object('role', p_role, 'first_name', p_first, 'date_of_birth', (current_date - interval '40 years')::date::text, 'phone_number', '081 234 5678') || p_meta, '{}', now()) $f$ $mk$;

  r := r || pg_temp.chk('C1 every tutor code that existed is closed to new families from Friday night, none paused by this file',
    (select count(*)::text from promo_codes where owner_tutor_id is not null and (valid_until is null or valid_until > timestamptz '2026-12-05 00:00:00+02')), '0');
  r := r || pg_temp.chk('C2 automatic codes are off', (select setting_value::text from system_settings where setting_key = 'tutor_personal_codes_auto'), 'false');

  perform pg_temp.person(ta, 'tutor', 'Odette'); perform pg_temp.person(tn, 'tutor', 'Zzrelease');
  update profiles set date_of_birth = adult::date where id in (ta, tn);
  update tutor_profiles set is_verified = false where id in (ta, tn);
  update tutor_profiles set current_tier_id = 2, current_sub_tier_id = '2C' where id in (ta, tn);
  insert into promo_codes (code, label, percent_off, uses_per_account, active, owner_tutor_id)
    values ('ZZRELA' || upper(substr(replace(ta::text, '-', ''), 1, 6)), 'zz', 15, 3, true, ta);
  select code into acode from promo_codes where owner_tutor_id = ta;
  insert into tutor_public_profile (tutor_id, is_public) values (ta, true) on conflict (tutor_id) do update set is_public = true, withdrawn_at = null;
  update tutor_profiles set is_verified = true where id = ta;
  update tutor_profiles set is_verified = true where id = tn;
  r := r || pg_temp.chk('C3 a newly approved tutor gets no code, and gets a page address', concat_ws(' ', (select count(*) from promo_codes where owner_tutor_id = tn), (select address like 'ZZRELEASE%' from tutor_page_addresses where tutor_id = tn)), '0 t');

  -- a family that joins while the code is open: discount and link, as before
  perform pg_temp.person(j, 'parent', 'Joan', jsonb_build_object('signup_code', acode));
  r := r || pg_temp.chk('L1 while open: the code is attached and the link made', (select concat_ws(' ', promo_code_id is not null, linked_tutor_id = ta) from profiles where id = j), 't t');
  update promo_codes set valid_from = now() - interval '2 days', valid_until = now() - interval '1 minute' where owner_tutor_id = ta;
  r := r || pg_temp.chk('L2 closed: the joined family keeps the discount and "your tutor"', concat_ws(' ', pg_temp.run_as(j, 'select public.my_promo_quote(280) ->> ''applies'''), pg_temp.run_as(j, 'select public.my_linked_tutor() ->> ''code''') = acode), 'true t');
  perform pg_temp.person(late, 'student', 'Lena', jsonb_build_object('signup_code', lower(acode)));
  r := r || pg_temp.chk('L3 closed: a family arriving by the address gets no discount but is linked', (select concat_ws(' ', promo_code_id is null, linked_tutor_id = ta) from profiles where id = late), 't t');
  r := r || pg_temp.chk('L4 and sees "your tutor" with the page word', pg_temp.run_as(late, 'select concat_ws('' '', public.my_linked_tutor() ->> ''first_name'', public.my_linked_tutor() ->> ''code'')'), 'Odette ' || acode);
  r := r || pg_temp.chk('L5 and is counted in the tutor''s family numbers', (select sum(n)::text from public.tutor_family_counts(ta, current_date - 3, current_date + 1) where kind = 'signup'), '2');
  perform pg_temp.person(goo, 'parent', 'Gail');
  perform pg_temp.run_as(goo, format('select public.attach_my_promo_code(%L)::text', acode));
  r := r || pg_temp.chk('L6 after a Google sign-up too', (select concat_ws(' ', promo_code_id is null, linked_tutor_id = ta) from profiles where id = goo), 't t');
  perform pg_temp.person(tt, 'tutor', 'Tess', jsonb_build_object('signup_code', acode));
  perform pg_temp.person(other, 'parent', 'Otto');
  r := r || pg_temp.chk('L7 a tutor account is not linked; a family with no word is not', concat_ws(' ', (select linked_tutor_id is null from profiles where id = tt), (select linked_tutor_id is null from profiles where id = other)), 't t');
  -- the admin activation list: a tutor approved with no code shows the families linked to their page address
  perform pg_temp.person(z4, 'parent', 'Nina', jsonb_build_object('signup_code', (select address from tutor_page_addresses where tutor_id = tn)));
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values
    (fin, z, 'authenticated', 'authenticated', 'rel.fin.' || fin || '@example.invalid', jsonb_build_object('first_name', 'Fin', 'surname', 'Manager', 'date_of_birth', adult), '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values (fin, 'Fin', 'Manager', 'rel.fin.' || fin || '@example.invalid', '', 'finance_manager', true);
  r := r || pg_temp.chk('L9 the admin activation list counts them for a tutor without a code', pg_temp.run_as(fin, format('select (t ->> ''signups'') || ''/'' || coalesce(t ->> ''code'', ''no code'') from jsonb_array_elements(public.admin_tutor_activation(7) -> ''tutors'') t where t ->> ''tutor_id'' = %L', tn)), '1/no code');
  v := pg_temp.run_as(other, format('update public.profiles set linked_tutor_id = %L where id = %L returning ''x''', ta, other));
  r := r || pg_temp.chk('L8 a browser cannot set the link itself', (select (linked_tutor_id is null)::text from profiles where id = other), 'true');
  r := r || pg_temp.chk('W1 the sign-up box answers a closed tutor word plainly', concat_ws(' ', pg_temp.run_as(null, format('select public.check_promo_code(%L) ->> ''valid''', acode)), pg_temp.run_as(null, format('select public.check_promo_code(%L) ->> ''tutor_page''', acode))), 'false true');
  r := r || pg_temp.chk('W2 the tutor''s code card is told it has closed', concat_ws(' ', pg_temp.run_as(ta, 'select public.my_tutor_code() ->> ''open'''), pg_temp.run_as(ta, 'select (public.my_tutor_code() ->> ''closes_at'') is not null')), 'false true');
  r := r || pg_temp.chk('W3 the page stays up with no discount shown', concat_ws(' ', public.public_tutor_page(acode) is not null, public.public_tutor_page(acode) ->> 'discount' is null), 't t');
  r := r || pg_temp.chk('K1 the new helpers are closed to browsers', (select count(*)::text from unnest(array['link_family_by_address(uuid,text)', 'guard_family_link()']) f where has_function_privilege('authenticated', 'public.' || f, 'execute') or has_function_privilege('anon', 'public.' || f, 'execute')), '0');
  r := r || pg_temp.chk('K2 the patch helpers are gone', concat_ws(' ', to_regprocedure('public.family_link_patch(regprocedure,text,text)') is null, to_regprocedure('public.close_codes_patch()') is null), 't t');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'TUTOR CODES RELEASE TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
