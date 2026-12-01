-- THE FACE CHECK (CEO, 28 Nov 2026): "ask people to scan their face on sign up to check whether the face that was scanned matches the face on the ID".
-- Needs 20261129110000_machine_checks.sql. SWITCHED OFF (setting face_check_enabled) until the CEO says yes: no photo can be taken while it is off.
--
--   * The tutor, with a separate consent that is never pre-ticked, takes one photo of their face. It is kept in their own folder of the private
--     tutor-documents store, read by a verification officer only through the logged viewer, and they can delete it until they are approved.
--   * The comparison with the photo on their ID is made on the officer's PC by a self-hosted model; only the score, whether a face was found on each
--     picture, and the model's name are stored. No face template is stored anywhere.
--   * The database decides pass or flag from the score and the setting face_match_threshold. A mismatch FLAGS for a person; nothing is ever rejected.
--     A new photo or a replaced ID file makes the answer "not checked" again.
-- Undo: Drake/programmer/rollbacks/20261129120000_face_check_ROLLBACK.sql

insert into public.system_settings (setting_key, setting_value, description) values
  ('face_check_enabled', 'false'::jsonb,
   'Tutors are asked for a photo of their face at sign-up, to compare with the ID photo. Off until the CEO says yes and the Privacy Policy says it.'),
  ('face_consent_version', '"2026-11-30"'::jsonb, 'The version of the consent a tutor ticks before taking the face photo. Change it only with the words in the app.'),
  ('face_match_threshold', '0.363'::jsonb,
   'Cosine score at or above which the face on the ID and the face photo count as matching (0.363 is the model maker''s example value; not yet tried on our own pictures).')
on conflict (setting_key) do nothing;

create table if not exists public.tutor_face_photos (
  tutor_id uuid primary key references public.tutor_profiles(id) on delete cascade,
  path text not null unique check (path like tutor_id::text || '/face-%' and length(path) <= 200),
  consent_version text not null,
  consented_at timestamptz not null default now()
);
create table if not exists public.tutor_face_checks (
  tutor_id uuid primary key references public.tutor_profiles(id) on delete cascade,
  face_path text not null,
  id_document_id uuid not null,
  id_document_etag text,
  score numeric(7, 4) check (score between -1 and 1),
  found_on_id boolean not null,
  found_on_photo boolean not null,
  result text not null check (result in ('pass', 'flag')),
  model text not null check (length(model) between 3 and 100),
  checked_by uuid not null,
  checked_at timestamptz not null default now()
);
alter table public.tutor_face_photos enable row level security;
alter table public.tutor_face_checks enable row level security;
revoke all on public.tutor_face_photos, public.tutor_face_checks from public, anon, authenticated, service_role;

create or replace function public.my_face_photo()
returns jsonb language sql stable security definer set search_path = public as $f$
  select case when auth.uid() is null then null else jsonb_build_object(
    'open', public.setting_is_on('face_check_enabled')
            and exists (select 1 from public.tutor_profiles tp where tp.id = auth.uid() and not coalesce(tp.is_verified, false)),
    'consent_version', (select setting_value #>> '{}' from public.system_settings where setting_key = 'face_consent_version'),
    'path', (select p.path from public.tutor_face_photos p where p.tutor_id = auth.uid()),
    'consented_at', (select p.consented_at from public.tutor_face_photos p where p.tutor_id = auth.uid())) end;
$f$;

-- The tutor's photo, after the file has been uploaded to their own folder. Returns the earlier photo's path, so the app can delete that file.
create or replace function public.record_my_face_photo(p_path text, p_consent_version text)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v_uid uuid := auth.uid();
  v_old text;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if not public.setting_is_on('face_check_enabled') then
    raise exception 'The face photo is not asked for at the moment.' using errcode = '55000';
  end if;
  if not exists (select 1 from public.tutor_profiles tp where tp.id = v_uid and not coalesce(tp.is_verified, false)) then
    raise exception 'A face photo is only asked for while a tutor application is open.' using errcode = '55000';
  end if;
  if p_consent_version is distinct from (select setting_value #>> '{}' from public.system_settings where setting_key = 'face_consent_version') then
    raise exception 'The consent wording has changed. Reload this page and read it again.' using errcode = '22023';
  end if;
  if p_path is null or p_path not like v_uid::text || '/face-%'
     or not exists (select 1 from storage.objects o where o.bucket_id = 'tutor-documents' and o.name = p_path and (o.metadata ->> 'mimetype') in ('image/jpeg', 'image/png')) then
    raise exception 'The photo did not arrive. Please take it again.' using errcode = '22023';
  end if;
  select path into v_old from public.tutor_face_photos where tutor_id = v_uid for update;
  insert into public.tutor_face_photos (tutor_id, path, consent_version) values (v_uid, p_path, p_consent_version)
  on conflict (tutor_id) do update set path = excluded.path, consent_version = excluded.consent_version, consented_at = now();
  delete from public.tutor_face_checks where tutor_id = v_uid;
  return jsonb_build_object('previous_path', case when v_old is distinct from p_path then v_old end);
end
$f$;

-- Consent withdrawn: the record and the answer go; the app then deletes the file. Open to the tutor whether or not the switch is on.
create or replace function public.withdraw_my_face_photo()
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v_uid uuid := auth.uid();
  v_old text;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  delete from public.tutor_face_checks where tutor_id = v_uid;
  delete from public.tutor_face_photos where tutor_id = v_uid returning path into v_old;
  return jsonb_build_object('path', v_old);
end
$f$;

create or replace function public.admin_face_check_info(p_tutor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
begin
  perform public.require_verification_officer();
  return jsonb_build_object(
    'enabled', public.setting_is_on('face_check_enabled'),
    'threshold', (select (setting_value #>> '{}')::numeric from public.system_settings where setting_key = 'face_match_threshold'),
    'photo', (select jsonb_build_object('path', p.path, 'consented_at', p.consented_at, 'consent_version', p.consent_version) from public.tutor_face_photos p where p.tutor_id = p_tutor),
    'id_document', (select jsonb_build_object('id', d.id, 'path', d.document_url) from public.tutor_verification_documents d
                     where d.tutor_id = p_tutor and d.document_type::text = 'identity_doc' and d.status::text <> 'rejected' and d.document_url !~* '^https?://'
                     order by d.uploaded_at desc limit 1),
    'result', public.tutor_face_result(p_tutor),
    'check', (select jsonb_build_object('score', c.score, 'found_on_id', c.found_on_id, 'found_on_photo', c.found_on_photo, 'model', c.model, 'checked_at', c.checked_at)
                from public.tutor_face_checks c where c.tutor_id = p_tutor));
end
$f$;

-- What the comparison on the officer's PC found. The database, not the program, says pass or flag. It changes no document and no tutor.
create or replace function public.admin_record_face_check(p_tutor uuid, p_id_document uuid, p_score numeric, p_found_on_id boolean, p_found_on_photo boolean, p_model text)
returns text language plpgsql security definer set search_path = public as $f$
declare
  v_path text;
  v_etag text;
  v_threshold numeric;
  v_result text;
begin
  perform public.require_verification_officer();
  select path into v_path from public.tutor_face_photos where tutor_id = p_tutor;
  if v_path is null then
    raise exception 'This tutor has not given a face photo' using errcode = '22023';
  end if;
  select o.metadata ->> 'eTag' into v_etag
    from public.tutor_verification_documents d join storage.objects o on o.bucket_id = 'tutor-documents' and o.name = d.document_url
   where d.id = p_id_document and d.tutor_id = p_tutor and d.document_type::text = 'identity_doc' and d.status::text <> 'rejected';
  if not found then
    raise exception 'Choose this tutor''s ID document' using errcode = '22023';
  end if;
  if p_found_on_id is null or p_found_on_photo is null or (p_found_on_id and p_found_on_photo and p_score is null) or p_score < -1 or p_score > 1
     or length(btrim(coalesce(p_model, ''))) not between 3 and 100 then
    raise exception 'The comparison result is incomplete' using errcode = '22023';
  end if;
  select (setting_value #>> '{}')::numeric into v_threshold from public.system_settings where setting_key = 'face_match_threshold';
  v_result := case when p_found_on_id and p_found_on_photo and p_score >= coalesce(v_threshold, 1) then 'pass' else 'flag' end;
  insert into public.tutor_face_checks (tutor_id, face_path, id_document_id, id_document_etag, score, found_on_id, found_on_photo, result, model, checked_by)
  values (p_tutor, v_path, p_id_document, v_etag, case when p_found_on_id and p_found_on_photo then round(p_score, 4) end, p_found_on_id, p_found_on_photo, v_result, btrim(p_model), auth.uid())
  on conflict (tutor_id) do update set face_path = excluded.face_path, id_document_id = excluded.id_document_id, id_document_etag = excluded.id_document_etag,
    score = excluded.score, found_on_id = excluded.found_on_id, found_on_photo = excluded.found_on_photo, result = excluded.result, model = excluded.model,
    checked_by = excluded.checked_by, checked_at = now();
  return v_result;
end
$f$;

-- The machine checks' face answer: the recorded one only while it is about the current photo and the current ID file.
create or replace function public.tutor_face_result(p_tutor uuid)
returns text language sql stable security definer set search_path = public as $f$
  select coalesce((
    select c.result from public.tutor_face_checks c
      join public.tutor_face_photos p on p.tutor_id = c.tutor_id and p.path = c.face_path
      join public.tutor_verification_documents d on d.id = c.id_document_id and d.status::text <> 'rejected'
      join storage.objects o on o.bucket_id = 'tutor-documents' and o.name = d.document_url and o.metadata ->> 'eTag' is not distinct from c.id_document_etag
     where c.tutor_id = p_tutor), 'unknown');
$f$;
revoke all on function public.tutor_face_result(uuid) from public, anon, authenticated, service_role;

revoke all on function public.my_face_photo() from public, anon;
revoke all on function public.record_my_face_photo(text, text) from public, anon, service_role;
revoke all on function public.withdraw_my_face_photo() from public, anon, service_role;
revoke all on function public.admin_face_check_info(uuid) from public, anon, service_role;
revoke all on function public.admin_record_face_check(uuid, uuid, numeric, boolean, boolean, text) from public, anon, service_role;
grant execute on function public.my_face_photo() to authenticated;
grant execute on function public.record_my_face_photo(text, text) to authenticated;
grant execute on function public.withdraw_my_face_photo() to authenticated;
grant execute on function public.admin_face_check_info(uuid) to authenticated;
grant execute on function public.admin_record_face_check(uuid, uuid, numeric, boolean, boolean, text) to authenticated;

-- The nightly deletion of old tutor records already removes every file in the tutor's folder, the face photo with them; it removes the face rows here too.
do $face_retention$
declare
  v_def text := replace(pg_get_functiondef('public.retention_run_tutor_documents(uuid)'::regprocedure), E'\r\n', E'\n');
  v_old constant text := 'delete from public.tier1_academic_records where tutor_id = t.id;';
  v_new constant text := 'delete from public.tutor_face_checks where tutor_id = t.id;' || E'\n    ' || 'delete from public.tutor_face_photos where tutor_id = t.id;' || E'\n    ' || 'delete from public.tier1_academic_records where tutor_id = t.id;';
begin
  if position('tutor_face_photos' in v_def) > 0 then
    return;  -- already patched
  end if;
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'face_check: retention_run_tutor_documents: expected the old delete once';
  end if;
  execute replace(v_def, v_old, v_new);
end
$face_retention$;
