-- Rolled-back test of 20261208110000_checks_need_new_consent.sql: software checks run only for a tutor who accepted the consent that describes them.
-- Run after every earlier file. Made-up people, files and numbers only. Every line ends "ok" or "FAIL (want ...)".
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  dob date := (current_date - interval '24 years')::date;
  old_t uuid := gen_random_uuid(); new_t uuid := gen_random_uuid(); none_t uuid := gen_random_uuid(); sa uuid := gen_random_uuid(); vo uuid := gen_random_uuid();
  d_old uuid; d_new uuid; num text; v text; nfail int; nlines int;
begin
  begin
  execute $mk$ create function pg_temp.chk(p_id text, p_label text, p_got text, p_want text) returns text language sql as $f$
      select p_id || ' ' || p_label || ': ' || coalesce(p_got, 'null') || case when p_got is not distinct from p_want then ' ok' else ' FAIL (want ' || coalesce(p_want, 'null') || ')' end || E'\n' $f$ $mk$;
  execute $mk$ create function pg_temp.run_as(p_u uuid, p_sql text) returns text language plpgsql as $f$
    declare v text;
    begin
      if p_u is null then perform set_config('request.jwt.claims', '', true); set local role anon;
      else perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true); set local role authenticated; end if;
      begin execute p_sql into v; reset role; perform set_config('request.jwt.claims', '', true); return coalesce(v, 'null');
      exception when others then reset role; perform set_config('request.jwt.claims', '', true); return 'ERR: ' || sqlerrm; end;
    end $f$ $mk$;
  execute $mk$ create function pg_temp.said(p_dob date, p_seq text default '5001') returns text language plpgsql as $f$
    declare s text := to_char(p_dob, 'YYMMDD') || p_seq || '08'; c int; i int; d int; tot int;
    begin
      for c in 0..9 loop
        tot := 0;
        for i in 1..13 loop
          d := substr(s || c::text, 14 - i, 1)::int;
          if i % 2 = 0 then d := d * 2; if d > 9 then d := d - 9; end if; end if;
          tot := tot + d;
        end loop;
        if tot % 10 = 0 then return s || c::text; end if;
      end loop;
      return null;
    end $f$ $mk$;
  execute $mk$ create function pg_temp.mkdoc(p_tutor uuid, p_type text, p_etag text, p_status text) returns uuid language plpgsql as $f$
    declare v uuid; v_path text := p_tutor || '/' || gen_random_uuid() || '.jpg';
    begin
      insert into storage.objects (bucket_id, name, metadata) values ('tutor-documents', v_path, jsonb_build_object('eTag', p_etag, 'size', 90000, 'mimetype', 'image/jpeg'));
      insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status) values (p_tutor, p_type::public.doc_type, v_path, p_status::public.verification_status) returning id into v;
      return v;
    end $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'nc.' || u || '@example.invalid', jsonb_build_object('role', 'tutor', 'first_name', nm, 'surname', 'Madeupson', 'full_name', nm || ' Madeupson', 'date_of_birth', dob::text), '{}'
      from (values (old_t, 'Olda'), (new_t, 'Newa'), (none_t, 'Nonea')) x(u, nm);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'nc.' || u || '@example.invalid', '{}', '{}' from unnest(array[sa, vo]) u;
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
    (sa, 'Sue', 'Admin', 'nc.' || sa || '@example.invalid', '', 'super_admin', true), (vo, 'Val', 'Officer', 'nc.' || vo || '@example.invalid', '', 'verification_officer', true);
  update profiles p set date_of_birth = dob where id in (old_t, new_t, none_t);
  insert into tutor_onboarding (tutor_id, track, grandfathered, consent_version, consented_at, completed_at)
    values (old_t, 'beginner', false, '2026-10-17', now(), now()), (new_t, 'beginner', false, '2026-11-30', now(), now()), (none_t, 'beginner', false, null, null, null)
    on conflict (tutor_id) do update set track = excluded.track, grandfathered = false, consent_version = excluded.consent_version, consented_at = excluded.consented_at, completed_at = excluded.completed_at;
  num := pg_temp.said(dob);
  d_old := pg_temp.mkdoc(old_t, 'identity_doc', '"nc1"', 'verified');
  d_new := pg_temp.mkdoc(new_t, 'identity_doc', '"nc2"', 'verified');

  r := r || pg_temp.chk('C1', 'who may be checked: the new consent yes; the earlier one, or none, no', concat_ws(' ', public.software_checks_allowed(new_t), public.software_checks_allowed(old_t), public.software_checks_allowed(none_t)), 't f f');
  v := pg_temp.run_as(vo, format('select public.admin_record_identity_check(%L, %L, %L)::text', old_t, num, 'Olda Madeupson'));
  r := r || pg_temp.chk('C2', 'earlier consent: no ID check is run or kept', (v like 'ERR: This tutor has not agreed to the software checks%')::text || ' ' || (select count(*)::text from tutor_identity_checks where tutor_id = old_t), 'true 0');
  v := pg_temp.run_as(vo, format('select public.admin_record_identity_check(%L, %L, %L)::text', new_t, num, 'Newa Madeupson'));
  r := r || pg_temp.chk('C3', 'new consent: it runs', (v not like 'ERR%')::text || ' ' || (select count(*)::text from tutor_identity_checks where tutor_id = new_t), 'true 1');
  v := pg_temp.run_as(vo, format('select (select 1 from (select public.admin_record_document_facts(%L, %L::jsonb)) x)::text', d_old, '{"width_px": 1600, "height_px": 1000, "sharpness": 99, "printed_name": "Olda Madeupson"}'));
  r := r || pg_temp.chk('C4', 'earlier consent: nothing about a file is kept, and no error', (v not like 'ERR%')::text || ' ' || (select count(*)::text from tutor_document_facts where tutor_id = old_t), 'true 0');
  v := pg_temp.run_as(vo, format('select (select 1 from (select public.admin_record_document_facts(%L, %L::jsonb)) x)::text', d_new, '{"width_px": 1600, "height_px": 1000, "sharpness": 99}'));
  r := r || pg_temp.chk('C5', 'new consent: kept', (select count(*)::text from tutor_document_facts where tutor_id = new_t), '1');
  r := r || pg_temp.chk('C6', 'the check list says one thing for the earlier consent', (select string_agg(code || '/' || result, ',') from public.tutor_machine_check_rows(old_t)) || ' ' || (select (count(*) > 5)::text from public.tutor_machine_check_rows(new_t)), 'software_checks/unknown true');
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'scan_approval_enabled';
  r := r || pg_temp.chk('C7', 'approval by scan never takes the earlier consent', (cardinality(public.scan_approval_problems(old_t)) > 0 and array_to_string(public.scan_approval_problems(old_t), ' ') like '%software_checks%')::text, 'true');
  delete from tutor_identity_checks where tutor_id = new_t;
  r := r || pg_temp.chk('C8', '"identity not matched" holds back only a tutor whose checks run', concat_ws(' ', 'identity_not_matched' = any (public.tutor_signup_reasons(old_t, false, false)), 'identity_not_matched' = any (public.tutor_signup_reasons(new_t, false, false))), 'f t');
  v := pg_temp.run_as(vo, format('select (select 1 from (select public.admin_set_date_of_birth(%L, %L)) x)::text', old_t, dob - 1));
  r := r || pg_temp.chk('C9', 'an officer records the birth date for the earlier consent, as before', (v not like 'ERR%')::text, 'true');
  v := pg_temp.run_as(vo, format('select (select 1 from (select public.admin_set_date_of_birth(%L, %L)) x)::text', new_t, dob - 1));
  r := r || pg_temp.chk('C10', 'but not for a tutor whose number is checked', (v like 'ERR: A tutor''s date of birth is recorded from the ID number%')::text, 'true');
  v := pg_temp.run_as(old_t, 'select (select 1 from (select public.record_my_documents_consent(''2026-11-30'')) x)::text');
  r := r || pg_temp.chk('C11', 'the tutor accepts the new consent: checks may run from then on', (v not like 'ERR%')::text || ' ' || public.software_checks_allowed(old_t)::text
    || ' ' || (pg_temp.run_as(vo, format('select public.admin_record_identity_check(%L, %L, %L)::text', old_t, pg_temp.said(dob - 1, '5003'), 'Olda Madeupson')) not like 'ERR%')::text, 'true true true');
  r := r || pg_temp.chk('C12', 'the helper is closed to the app; the patch helper is gone', concat_ws(' ', has_function_privilege('authenticated', 'public.software_checks_allowed(uuid)', 'execute'), has_function_privilege('anon', 'public.software_checks_allowed(uuid)', 'execute'), to_regprocedure('public.checks_consent_patch(regprocedure,text,text)') is null), 'f f t');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'CHECKS NEED NEW CONSENT TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
