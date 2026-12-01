-- Rolled-back test of 20261129120000_face_check.sql. Run with the runner after the machine checks migration and every earlier one the database lacks.
-- Made-up people and files. Every line ends "ok" or "FAIL (want ...)".
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '25 years')::date::text;
  t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid(); p uuid := gen_random_uuid(); vo uuid := gen_random_uuid(); spt uuid := gen_random_uuid();
  d1 uuid; v text; nfail int; nlines int; ph1 text; ph2 text; idp text;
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
        perform set_config('request.jwt.claims', '', true);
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
  execute $mk$ create function pg_temp.obj(p_path text, p_etag text, p_mime text default 'image/jpeg') returns void language sql as $f$
      insert into storage.objects (bucket_id, name, metadata) values ('tutor-documents', p_path, jsonb_build_object('eTag', p_etag, 'size', 80000, 'mimetype', p_mime)) $f$ $mk$;
  execute $mk$ create function pg_temp.give(p_u uuid, p_path text, p_ver text default '2026-11-30') returns text language sql as $f$
      select pg_temp.run_as(p_u, format('select public.record_my_face_photo(%L, %L)::text', p_path, p_ver)) $f$ $mk$;
  execute $mk$ create function pg_temp.rec(p_by uuid, p_t uuid, p_doc uuid, p_score numeric, p_a boolean default true, p_b boolean default true) returns text language sql as $f$
      select pg_temp.run_as(p_by, format('select public.admin_record_face_check(%L, %L, %L, %L, %L, %L)', p_t, p_doc, p_score, p_a, p_b, 'sface-2021dec')) $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'fc.' || u || '@example.invalid', jsonb_build_object('role', rl, 'first_name', 'Fay', 'date_of_birth', adult), '{}'
      from (values (t1, 'tutor'), (t2, 'tutor'), (p, 'parent')) x(u, rl);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 'fc.' || u || '@example.invalid', '{}', '{}' from unnest(array[vo, spt]) u;
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values
    (vo, 'Val', 'Officer', 'fc.' || vo || '@example.invalid', '', 'verification_officer', true), (spt, 'Sid', 'Support', 'fc.' || spt || '@example.invalid', '', 'support_agent', true);
  idp := t1 || '/id.jpg'; ph1 := t1 || '/face-one.jpg'; ph2 := t1 || '/face-two.jpg';
  perform pg_temp.obj(idp, '"id1"'); perform pg_temp.obj(ph1, '"f1"'); perform pg_temp.obj(ph2, '"f2"'); perform pg_temp.obj(t2 || '/face-x.jpg', '"f3"');
  insert into tutor_verification_documents (tutor_id, document_type, document_url, status) values (t1, 'identity_doc', idp, 'pending') returning id into d1;

  insert into tutor_onboarding (tutor_id, track, consented_at, consent_version) values (t1, 'beginner', now(), '2026-11-30'), (t2, 'beginner', now(), '2026-11-30')
    on conflict (tutor_id) do update set consented_at = now(), consent_version = '2026-11-30';  -- the checks run only after the new consent
  r := r || pg_temp.chk('O1', 'switched off: not open, and no photo can be recorded', (pg_temp.run_as(t1, 'select public.my_face_photo() ->> ''open''')) || ' ' || pg_temp.give(t1, ph1), 'false ERR: The face photo is not asked for at the moment.');
  update system_settings set setting_value = 'true'::jsonb where setting_key = 'face_check_enabled';
  r := r || pg_temp.chk('O2', 'switched on: open to an unverified tutor, not to a parent or signed out', pg_temp.run_as(t1, 'select public.my_face_photo() ->> ''open''') || ' ' || pg_temp.run_as(p, 'select public.my_face_photo() ->> ''open''') || ' ' || (pg_temp.run_as(null, 'select public.my_face_photo()::text') like 'ERR: permission denied%')::text, 'true false true');
  r := r || pg_temp.chk('P1', 'an old consent version is refused', pg_temp.give(t1, ph1, '2026-01-01'), 'ERR: The consent wording has changed. Reload this page and read it again.');
  r := r || pg_temp.chk('P2', 'another person''s file, or one that did not arrive, is refused', pg_temp.give(t1, t2 || '/face-x.jpg') || ' | ' || pg_temp.give(t1, t1 || '/face-none.jpg'), 'ERR: The photo did not arrive. Please take it again. | ERR: The photo did not arrive. Please take it again.');
  v := pg_temp.give(t1, ph1);
  r := r || pg_temp.chk('P3', 'the photo is recorded with the consent and time', v || ' ' || (select consent_version || ' ' || (consented_at is not null)::text from tutor_face_photos where tutor_id = t1), '{"previous_path": null} 2026-11-30 true');
  r := r || pg_temp.chk('C1', 'not compared yet', public.tutor_face_result(t1), 'unknown');
  r := r || pg_temp.chk('C2', 'only an officer records a comparison', pg_temp.rec(spt, t1, d1, 0.8) || ' | ' || (pg_temp.rec(t1, t1, d1, 0.8) like 'ERR: Only a verification officer%')::text, 'ERR: Only a verification officer or a super admin can do this | true');
  v := pg_temp.rec(vo, t1, d1, 0.3629);
  v := v || ' ' || pg_temp.rec(vo, t1, d1, 0.363);
  r := r || pg_temp.chk('C3', 'a score under the line flags, at or over it passes: decided by the database', v || ' ' || public.tutor_face_result(t1), 'flag pass pass');
  v := pg_temp.rec(vo, t1, d1, 0.9, false, true);
  r := r || pg_temp.chk('C4', 'no face found on one picture flags, whatever the number', v || ' ' || (select coalesce(score::text, 'none') from tutor_face_checks where tutor_id = t1), 'flag none');
  r := r || pg_temp.chk('C5', 'an impossible score or no model name is refused', (pg_temp.rec(vo, t1, d1, 1.5) like 'ERR: The comparison result is incomplete')::text, 'true');
  perform pg_temp.rec(vo, t1, d1, 0.8);
  r := r || pg_temp.chk('C6', 'a flag or a pass changes no document and no tutor', (select status::text from tutor_verification_documents where id = d1) || ' ' || (select is_verified::text from tutor_profiles where id = t1), 'pending false');
  r := r || pg_temp.chk('C7', 'it shows in the machine checks', (select result from public.tutor_machine_check_rows(t1) where code = 'face'), 'pass');
  update storage.objects set metadata = jsonb_set(metadata, '{eTag}', '"id2"') where bucket_id = 'tutor-documents' and name = idp;
  r := r || pg_temp.chk('C8', 'the ID file replaced: not checked again', public.tutor_face_result(t1), 'unknown');
  perform pg_temp.rec(vo, t1, d1, 0.8);
  v := pg_temp.give(t1, ph2);
  r := r || pg_temp.chk('C9', 'a new photo: the old path is handed back for deletion, and not checked again', (v like '%face-one.jpg%')::text || ' ' || public.tutor_face_result(t1), 'true unknown');
  r := r || pg_temp.chk('I1', 'the officer sees the paths and the line; a support agent does not',
    pg_temp.run_as(vo, format('select concat_ws(%L, x->%L->>%L like %L, x->>%L) from (select public.admin_face_check_info(%L) as x) s', ' ', 'photo', 'path', '%/face-two.jpg', 'threshold', t1)) || ' | ' || pg_temp.run_as(spt, format('select public.admin_face_check_info(%L)::text', t1)),
    't 0.363 | ERR: Only a verification officer or a super admin can do this');
  r := r || pg_temp.chk('W1', 'the tutor withdraws: record and answer gone, the path handed back', (pg_temp.run_as(t1, 'select public.withdraw_my_face_photo()::text') like '%face-two.jpg%')::text, 'true');
  r := r || pg_temp.chk('W2', 'nothing left', (select count(*)::text from tutor_face_photos where tutor_id = t1) || ' ' || (select count(*)::text from tutor_face_checks where tutor_id = t1), '0 0');
  r := r || pg_temp.chk('Z1', 'the tables are closed to the app', (pg_temp.run_as(vo, 'select count(*)::text from public.tutor_face_photos') like 'ERR: permission denied%')::text || ' ' || (pg_temp.run_as(vo, 'select count(*)::text from public.tutor_face_checks') like 'ERR: permission denied%')::text, 'true true');
  r := r || pg_temp.chk('Z2', 'no face template or picture data is stored: only paths, a score and words', (select string_agg(column_name, ',' order by column_name) from information_schema.columns where table_schema = 'public' and table_name = 'tutor_face_checks'),
    'checked_at,checked_by,face_path,found_on_id,found_on_photo,id_document_etag,id_document_id,model,result,score,tutor_id');

  r := r || pg_temp.chk('Z3', 'the nightly deletion of old tutor records removes the face rows too', (position('delete from public.tutor_face_photos where tutor_id = t.id' in pg_get_functiondef('public.retention_run_tutor_documents(uuid)'::regprocedure)) > 0 and position('delete from public.tutor_face_checks where tutor_id = t.id' in pg_get_functiondef('public.retention_run_tutor_documents(uuid)'::regprocedure)) > 0)::text, 'true');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'FACE CHECK TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
