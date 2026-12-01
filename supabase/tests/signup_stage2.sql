-- Rolled-back test of 20261130130000_signup_stage2.sql (file fingerprint, same file on two accounts, no swapping; CEO, 28 Nov 2026).
-- Run with the runner after every earlier migration the database lacks. Made-up people; the storage rows are made up too and undone with the rest.
-- Every line ends "ok" or "FAIL (want ...)".
do $$
declare
  r text := '';
  z uuid := '00000000-0000-0000-0000-000000000000';
  adult text := (current_date - interval '30 years')::date::text;
  t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid(); vo uuid := gen_random_uuid();
  a text; b text; c text; f text; r1 text;
  d1 uuid; d2 uuid; n0 bigint;
  v text; nfail int; nlines int;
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
      perform set_config('request.jwt.claims', json_build_object('sub', p_u, 'role', 'authenticated')::text, true);
      set local role authenticated;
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
  execute $mk$ create function pg_temp.file(p_name text, p_etag text, p_size int) returns void language sql as $f$
      insert into storage.objects (bucket_id, name, metadata) values ('tutor-documents', p_name, jsonb_build_object('eTag', p_etag, 'size', p_size, 'mimetype', 'image/jpeg')) $f$ $mk$;
  execute $mk$ create function pg_temp.exists_file(p_name text) returns text language sql as $f$
      select count(*)::text from storage.objects where bucket_id = 'tutor-documents' and name = p_name $f$ $mk$;
  -- as the tutor: delete a stored file the way the storage service does for them (the row policy decides)
  execute $mk$ create function pg_temp.del(p_u uuid, p_name text) returns text language sql as $f$
      select set_config('storage.allow_delete_query', 'true', true);   -- what the storage service sets before it deletes for a signed-in person
      select pg_temp.run_as(p_u, format('with x as (delete from storage.objects where bucket_id = %L and name = %L returning 1) select count(*)::text from x', 'tutor-documents', p_name)) $f$ $mk$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data)
    select u, z, 'authenticated', 'authenticated', 's2.' || u || '@example.invalid', jsonb_build_object('role', rl, 'first_name', 'Test', 'date_of_birth', adult), '{}'
      from (values (t1, 'tutor'), (t2, 'tutor')) x(u, rl);
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data, raw_app_meta_data) values (vo, z, 'authenticated', 'authenticated', 's2.' || vo || '@example.invalid', '{}', '{}');
  insert into admin_profiles (id, first_name, surname, email, phone_number, admin_role, is_active) values (vo, 'Val', 'Officer', 's2.' || vo || '@example.invalid', '', 'verification_officer', true);

  r := r || pg_temp.chk('B1', 'files already on record have their fingerprint',
    (select count(*)::text from tutor_verification_documents d join storage.objects o on o.bucket_id = 'tutor-documents' and o.name = d.document_url where d.file_etag is distinct from (o.metadata ->> 'eTag')), '0');

  a := t1::text || '/a.jpg'; b := t2::text || '/b.jpg'; c := t1::text || '/c.jpg'; f := t1::text || '/face-1.jpg'; r1 := t1::text || '/tier1-r.pdf';
  perform pg_temp.file(a, '"same"', 500), pg_temp.file(b, '"same"', 500), pg_temp.file(c, '"other"', 700), pg_temp.file(f, '"face"', 90), pg_temp.file(r1, '"res"', 80);
  select count(*) into n0 from notifications where type = 'tutor_duplicate_file';
  v := pg_temp.run_as(t1, format('with x as (insert into public.tutor_verification_documents (tutor_id, document_type, document_url, file_etag, file_bytes) values (%L, %L, %L, %L, 1) returning id) select id::text from x', t1, 'identity_doc', a, 'forged'));
  d1 := v::uuid;
  r := r || pg_temp.chk('F1', 'the fingerprint is the storage service''s, whatever the caller sends', (select file_etag || ' ' || file_bytes from tutor_verification_documents where id = d1), '"same" 500');
  r := r || pg_temp.chk('F2', 'no alert for a file seen once', ((select count(*) from notifications where type = 'tutor_duplicate_file') - n0)::text, '0');
  d2 := (pg_temp.run_as(t2, format('with x as (insert into public.tutor_verification_documents (tutor_id, document_type, document_url) values (%L, %L, %L) returning id) select id::text from x', t2, 'identity_doc', b)))::uuid;
  r := r || pg_temp.chk('F3', 'the same file on a second account: the officers are told at once',
    ((select count(*) from notifications where type = 'tutor_duplicate_file' and profile_id = vo))::text, '1');
  r := r || pg_temp.chk('F4', 'a link has no fingerprint',
    pg_temp.run_as(t1, format('with x as (insert into public.tutor_verification_documents (tutor_id, document_type, document_url) values (%L, %L, %L) returning coalesce(file_etag, %L)) select * from x', t1, 'proof_of_experience', 'https://example.org/me', 'none')), 'none');
  r := r || pg_temp.chk('F5', 'a tutor cannot change the fingerprint afterwards',
    pg_temp.run_as(t1, format('with x as (update public.tutor_verification_documents set file_etag = %L, file_bytes = 9 where id = %L returning file_etag) select * from x', 'forged', d1)), '"same"');

  r := r || pg_temp.chk('L1', 'a tutor cannot point a document at another file', pg_temp.run_as(t1, format('with x as (update public.tutor_verification_documents set document_url = %L where id = %L returning 1) select count(*)::text from x', c, d1)),
    'ERR: Add a new document instead of replacing the file of this one.');
  r := r || pg_temp.chk('L2', 'nor delete a file a document uses', pg_temp.del(t1, a) || ' ' || pg_temp.exists_file(a), '0 1');
  r := r || pg_temp.chk('L3', 'nor overwrite it', pg_temp.run_as(t1, format('with x as (update storage.objects set metadata = %L::jsonb where bucket_id = %L and name = %L returning 1) select count(*)::text from x', '{"eTag":"x"}', 'tutor-documents', a)), '0');
  insert into tutor_face_photos (tutor_id, path, consent_version) values (t1, f, 'x');
  insert into tier1_academic_records (tutor_id, subject_name, mark_pct, source, document_path, status) values (t1, (select subject_name from tier1_subjects order by 1 limit 1), 80, 'matric', r1, 'pending');
  r := r || pg_temp.chk('L4', 'the face photo and a results file in use are held the same way', pg_temp.del(t1, f) || ' ' || pg_temp.del(t1, r1), '0 0');
  r := r || pg_temp.chk('L5', 'a file nothing uses can be removed, by its owner only', pg_temp.del(t2, c) || ' ' || pg_temp.del(t1, c) || ' ' || pg_temp.exists_file(c), '0 1 0');
  v := pg_temp.run_as(t1, format('with x as (delete from public.tutor_verification_documents where id = %L returning 1) select count(*)::text from x', d1));
  r := r || pg_temp.chk('L6', 'the app''s way still works: the record first, then the file', v || ' ' || pg_temp.del(t1, a), '1 1');
  r := r || pg_temp.chk('L7', 'asking about someone else''s file says nothing', pg_temp.run_as(t1, format('select public.my_file_is_in_use(%L)::text', b)), 'false');
  -- a file swapped behind the record's back
  update storage.objects set metadata = metadata || '{"eTag":"\"swapped\""}'::jsonb where bucket_id = 'tutor-documents' and name = b;
  r := r || pg_temp.chk('S1', 'a file that changed after it was added cannot be accepted',
    pg_temp.run_as(vo, format('select public.admin_review_document(%L, %L)::text', d2, 'verified')),
    'ERR: file_changed: this file is not the one that was added. Reject it and ask the tutor to add the document again.');
  perform pg_temp.run_as(vo, format('select public.admin_review_document(%L, %L, %L)::text', d2, 'rejected', 'Add it again please'));
  r := r || pg_temp.chk('S2', 'it can be rejected', (select status::text from tutor_verification_documents where id = d2), 'rejected');
  update storage.objects set metadata = metadata || '{"eTag":"\"same\""}'::jsonb where bucket_id = 'tutor-documents' and name = b;
  perform pg_temp.run_as(vo, format('select public.admin_review_document(%L, %L)::text', d2, 'verified'));
  r := r || pg_temp.chk('S3', 'an unchanged file is accepted as before', (select status::text from tutor_verification_documents where id = d2), 'verified');

  exception when others then
    r := r || 'UNEXPECTED ERROR FAIL: ' || sqlerrm || E'\n';
  end;
  select count(*) filter (where l like '%FAIL%'), count(*) into nfail, nlines from unnest(string_to_array(r, E'\n')) l where l <> '';
  raise exception E'SIGNUP STAGE 2 TEST (rolled back): % lines, % FAIL\n%', nlines, nfail, r;
end $$;
