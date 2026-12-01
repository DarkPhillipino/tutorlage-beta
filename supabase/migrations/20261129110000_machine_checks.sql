-- MACHINE CHECKS ON A TUTOR'S DOCUMENTS, AND APPROVAL "BY SCAN" BEHIND A SWITCH THAT IS OFF (CEO, 28 Nov 2026): "whatever an automation can prove let it
-- prove it". Needs 20261129100000_verification_kinds.sql.
--
-- WHAT A MACHINE CAN PROVE HERE
--   * the ID number: 13 digits, the check digit, a real date; its birth date equals the account's; the same number on no other tutor account
--     (a keyed one-way fingerprint, kept only while the setting id_number_fingerprint_enabled is on; the number itself is never stored);
--   * names: the name on the ID, and on each other document, against the account's name (only 'match' or 'ask' is stored);
--   * the police certificate's issue date: not in the future, not older than 10 months; and, when read from the page, the same as the typed date;
--   * files: stored type and size, picture size and sharpness (worked out on the officer's PC), and the same file on another account or in two places
--     (the storage service's own content mark, and a SHA-256 taken when an officer opens the file);
--   * the face: see 20261129120000_face_check.sql. Until then it reads "not checked".
-- It cannot prove that a document is genuine or what the police result says: a person reads that.
--
-- APPROVAL BY SCAN (setting scan_approval_enabled, false): run every 15 minutes, it approves a tutor only when every required check passes, the police
-- certificate has been read and accepted by a person (so a person has read the police result before anyone teaches), the documents are all there, and
-- nothing else waits. The tutor then reads "verified by scan": online lessons only. It never rejects anyone.
-- Undo: Drake/programmer/rollbacks/20261129110000_machine_checks_ROLLBACK.sql

insert into public.system_settings (setting_key, setting_value, description) values
  ('scan_approval_enabled', 'false'::jsonb,
   'Approve tutors by the automatic checks (verified by scan: online only). Off until the CEO says yes.'),
  ('id_number_fingerprint_enabled', 'false'::jsonb,
   'Keep a keyed one-way fingerprint of each tutor ID number, to find one number on two accounts. Off until the CEO says yes and the Privacy Policy says it.')
on conflict (setting_key) do nothing;

-- the key for the fingerprint, kept in the vault and read only by the function below
do $key$
begin
  if not exists (select 1 from vault.secrets where name = 'tutor_id_fingerprint_key') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'tutor_id_fingerprint_key', 'Key of the tutor ID number fingerprint (machine checks)');
  end if;
end
$key$;

create or replace function public.setting_is_on(p_key text)
returns boolean language sql stable security definer set search_path = public as $f$
  select coalesce((select lower(coalesce(setting_value #>> '{}', '')) = 'true' from public.system_settings where setting_key = p_key), false);
$f$;
revoke all on function public.setting_is_on(text) from public, anon, authenticated, service_role;

-- ---- what was read ---------------------------------------------------------------------------------------------------------------------------------
-- The ID number check of one tutor: answers only. No number, no printed name.
create table if not exists public.tutor_identity_checks (
  tutor_id uuid primary key references public.tutor_profiles(id) on delete cascade,
  number_ok boolean,                                     -- null: only the name has been compared so far
  number_problem text check (number_problem in ('not_13_digits', 'bad_check_digit', 'bad_date', 'not_plausible')),
  dob_matches boolean,
  name_result text check (name_result in ('match', 'ask')),
  number_fingerprint bytea,
  source text not null check (source in ('typed', 'barcode', 'mrz')),
  checked_by uuid,
  checked_at timestamptz not null default now()
);
create index if not exists tutor_identity_checks_fingerprint_idx on public.tutor_identity_checks (number_fingerprint) where number_fingerprint is not null;

-- Facts about one stored file.
create table if not exists public.tutor_document_facts (
  document_id uuid primary key references public.tutor_verification_documents(id) on delete cascade,
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  sha256 text check (sha256 ~ '^[0-9a-f]{64}$'),
  width_px integer check (width_px between 1 and 30000),
  height_px integer check (height_px between 1 and 30000),
  sharpness numeric(10, 2) check (sharpness >= 0),
  name_result text check (name_result in ('match', 'ask')),
  police_date_read date,
  storage_etag text,                                    -- the stored file these facts are about: another file under the same row makes them stale
  source text not null check (source in ('admin_app', 'officer', 'reader')),
  checked_by uuid,
  checked_at timestamptz not null default now()
);
create index if not exists tutor_document_facts_sha_idx on public.tutor_document_facts (sha256) where sha256 is not null;
create index if not exists tutor_document_facts_tutor_idx on public.tutor_document_facts (tutor_id);

alter table public.tutor_identity_checks enable row level security;
alter table public.tutor_document_facts enable row level security;
revoke all on public.tutor_identity_checks, public.tutor_document_facts from public, anon, authenticated, service_role;

create or replace function public.require_verification_officer()
returns void language plpgsql stable security definer set search_path = public as $f$
begin
  if auth.uid() is null or not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can do this' using errcode = '42501';
  end if;
end
$f$;
revoke all on function public.require_verification_officer() from public, anon, authenticated, service_role;

-- The ID number, typed from the document (or read from its barcode), and the name printed on it. Either may come alone. Nothing of the number is kept
-- but, where switched on, its keyed fingerprint; nothing of the name but match or ask.
create or replace function public.admin_record_identity_check(p_tutor uuid, p_id_number text, p_printed_name text, p_source text default 'typed')
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  c jsonb;
  v_digits text := regexp_replace(coalesce(p_id_number, ''), '[ -]', '', 'g');
  v_dob date;
  v_ok boolean;
  v_given boolean := nullif(btrim(coalesce(p_id_number, '')), '') is not null;
  v_name text;
  v_a text[]; v_b text[];
  v_fp bytea;
  v_key text;
begin
  perform public.require_verification_officer();
  if not exists (select 1 from public.tutor_profiles where id = p_tutor) then
    raise exception 'No such tutor';
  end if;
  if p_source is null or p_source not in ('typed', 'barcode', 'mrz') then
    raise exception 'Say how the number was read';
  end if;
  if v_given then
    c := public.admin_check_id_number(p_id_number);
    v_ok := (c ->> 'ok')::boolean;
  elsif nullif(btrim(coalesce(p_printed_name, '')), '') is null then
    raise exception 'Give the ID number, the name as printed, or both';
  end if;
  select date_of_birth into v_dob from public.profiles where id = p_tutor;
  if nullif(btrim(coalesce(p_printed_name, '')), '') is not null then
    select public.name_words(full_name) into v_a from public.profiles where id = p_tutor;
    v_b := public.name_words(p_printed_name);
    v_name := case when coalesce(array_length(v_a, 1), 0) > 0 and coalesce(array_length(v_b, 1), 0) > 0 and (v_a <@ v_b or v_b <@ v_a) then 'match' else 'ask' end;
  end if;
  if v_ok and public.setting_is_on('id_number_fingerprint_enabled') then
    select decrypted_secret into v_key from vault.decrypted_secrets where name = 'tutor_id_fingerprint_key';
    if v_key is not null then
      v_fp := extensions.hmac(v_digits, v_key, 'sha256');
    end if;
  end if;
  insert into public.tutor_identity_checks (tutor_id, number_ok, number_problem, dob_matches, name_result, number_fingerprint, source, checked_by)
  values (p_tutor, v_ok, case when v_ok then null else c ->> 'reason' end, case when v_ok and v_dob is not null then (c ->> 'dob')::date = v_dob end, v_name, v_fp, p_source, auth.uid())
  on conflict (tutor_id) do update set
    -- a new number replaces everything said about the number; a name alone leaves the number's answers as they are
    number_ok = case when v_given then excluded.number_ok else public.tutor_identity_checks.number_ok end,
    number_problem = case when v_given then excluded.number_problem else public.tutor_identity_checks.number_problem end,
    dob_matches = case when v_given then excluded.dob_matches else public.tutor_identity_checks.dob_matches end,
    number_fingerprint = case when v_given then excluded.number_fingerprint else public.tutor_identity_checks.number_fingerprint end,
    name_result = coalesce(excluded.name_result, public.tutor_identity_checks.name_result),
    source = excluded.source, checked_by = excluded.checked_by, checked_at = now();
  return jsonb_build_object('number_ok', v_ok, 'problem', case when v_given and not v_ok then c ->> 'reason' end,
    'dob_matches', case when v_ok and v_dob is not null then (c ->> 'dob')::date = v_dob end, 'name_result', v_name, 'duplicate_checked', v_fp is not null);
end
$f$;

-- Facts about a file: what the officer's PC worked out when the file was opened, a name or date the officer (or, later, a reader) read from it.
create or replace function public.admin_record_document_facts(p_document uuid, p_facts jsonb)
returns void language plpgsql security definer set search_path = public as $f$
declare
  d record;
  v_etag text;
  v_name text;
  v_a text[]; v_b text[];
  v_source text := coalesce(p_facts ->> 'source', 'officer');
begin
  perform public.require_verification_officer();
  select x.id, x.tutor_id, x.document_url into d from public.tutor_verification_documents x where x.id = p_document;
  if not found then
    raise exception 'No such document';
  end if;
  select o.metadata ->> 'eTag' into v_etag from storage.objects o where o.bucket_id = 'tutor-documents' and o.name = d.document_url;
  if nullif(btrim(coalesce(p_facts ->> 'printed_name', '')), '') is not null then
    select public.name_words(full_name) into v_a from public.profiles where id = d.tutor_id;
    v_b := public.name_words(p_facts ->> 'printed_name');
    v_name := case when coalesce(array_length(v_a, 1), 0) > 0 and coalesce(array_length(v_b, 1), 0) > 0 and (v_a <@ v_b or v_b <@ v_a) then 'match' else 'ask' end;
  end if;
  -- facts about an earlier file under this row are dropped first
  delete from public.tutor_document_facts where document_id = p_document and storage_etag is distinct from v_etag;
  insert into public.tutor_document_facts (document_id, tutor_id, sha256, width_px, height_px, sharpness, name_result, police_date_read, storage_etag, source, checked_by)
  values (p_document, d.tutor_id, lower(p_facts ->> 'sha256'), (p_facts ->> 'width_px')::integer, (p_facts ->> 'height_px')::integer, (p_facts ->> 'sharpness')::numeric,
          v_name, (p_facts ->> 'police_date_read')::date, v_etag, v_source, auth.uid())
  on conflict (document_id) do update set
    sha256 = coalesce(excluded.sha256, public.tutor_document_facts.sha256), width_px = coalesce(excluded.width_px, public.tutor_document_facts.width_px),
    height_px = coalesce(excluded.height_px, public.tutor_document_facts.height_px), sharpness = coalesce(excluded.sharpness, public.tutor_document_facts.sharpness),
    name_result = coalesce(excluded.name_result, public.tutor_document_facts.name_result), police_date_read = coalesce(excluded.police_date_read, public.tutor_document_facts.police_date_read),
    source = excluded.source, checked_by = excluded.checked_by, checked_at = now();
end
$f$;

-- ---- the answers ----------------------------------------------------------------------------------------------------------------------------------
-- The face check's answer; 20261129120000_face_check.sql replaces this.
create or replace function public.tutor_face_result(p_tutor uuid)
returns text language sql stable security definer set search_path = public as $f$ select 'unknown'::text; $f$;
revoke all on function public.tutor_face_result(uuid) from public, anon, authenticated, service_role;

-- Every check of one tutor: code, result (pass, flag, fail, unknown), the document it is about, and a short plain detail. Never a number or a name.
create or replace function public.tutor_machine_check_rows(p_tutor uuid)
returns table (code text, result text, document_id uuid, document_type text, detail text)
language plpgsql stable security definer set search_path = public as $f$
#variable_conflict use_column
declare
  v_today date := (now() at time zone 'Africa/Johannesburg')::date;
  v_oldest date := ((now() at time zone 'Africa/Johannesburg')::date - interval '10 months')::date;
  v_third text;
  i public.tutor_identity_checks;
  d record;
  v_other integer;
  v_same integer;
  v_slot text;
begin
  select case o.track when 'beginner' then 'subject_results' when 'experienced' then 'proof_of_experience' end into v_third
    from public.tutor_onboarding o where o.tutor_id = p_tutor;
  select * into i from public.tutor_identity_checks c where c.tutor_id = p_tutor;

  code := 'id_number'; document_id := null; document_type := 'identity_doc';
  result := case when i.number_ok is null then 'unknown' when i.number_ok then 'pass' else 'fail' end;
  detail := case when i.number_ok is null then 'The ID number has not been checked' when i.number_ok then 'Check digit and date are right (' || i.source || ')'
                 else replace(coalesce(i.number_problem, 'not valid'), '_', ' ') end;
  return next;
  code := 'id_birth_date';
  result := case when i.tutor_id is null or i.dob_matches is null then 'unknown' when i.dob_matches then 'pass' else 'flag' end;
  detail := case result when 'pass' then 'The number''s birth date is the account''s' when 'flag' then 'The number''s birth date differs from the account''s' else 'No birth date to compare' end;
  return next;
  code := 'id_number_unique';
  if i.number_fingerprint is null then
    result := 'unknown'; detail := 'Duplicate numbers are not checked (switched off, or no valid number)';
  else
    select count(*) into v_other from public.tutor_identity_checks c where c.number_fingerprint = i.number_fingerprint and c.tutor_id <> p_tutor;
    result := case when v_other = 0 then 'pass' else 'flag' end;
    detail := case when v_other = 0 then 'No other tutor account has this number' else 'The same ID number is on ' || v_other || ' other tutor account(s)' end;
  end if;
  return next;
  code := 'name_id';
  result := case when i.name_result = 'match' then 'pass' when i.name_result = 'ask' then 'flag' else 'unknown' end;
  detail := case result when 'pass' then 'The name on the ID matches the account' when 'flag' then 'The name on the ID differs from the account' else 'The name on the ID has not been compared' end;
  return next;

  -- the required documents are there
  foreach v_slot in array array_remove(array['identity_doc', 'police_clearance', v_third], null) loop
    code := 'present'; document_id := null; document_type := v_slot;
    result := case when exists (select 1 from public.tutor_verification_documents x where x.tutor_id = p_tutor and x.document_type::text = v_slot and x.status::text <> 'rejected') then 'pass' else 'fail' end;
    detail := case result when 'pass' then 'Uploaded' else 'Missing' end;
    return next;
  end loop;

  for d in
    select x.id, x.document_type::text as kind, x.document_url, x.issued_on, o.metadata ->> 'eTag' as etag, (o.metadata ->> 'size')::bigint as bytes,
           o.metadata ->> 'mimetype' as mime, f.sha256, f.width_px, f.height_px, f.sharpness, f.name_result, f.police_date_read, o.name is not null as stored,
           f.document_id is not null and f.storage_etag is not distinct from (o.metadata ->> 'eTag') as facts_current
      from public.tutor_verification_documents x
      left join storage.objects o on o.bucket_id = 'tutor-documents' and o.name = x.document_url
      left join public.tutor_document_facts f on f.document_id = x.id
     where x.tutor_id = p_tutor and x.status::text <> 'rejected'
     order by x.uploaded_at, x.id
  loop
    document_id := d.id; document_type := d.kind;
    if d.document_url ~* '^https?://' then
      continue;                                       -- a web link is not a file: a person looks
    end if;
    code := 'file_type';
    result := case when not d.stored then 'fail' when d.bytes between 1 and 5242880 and d.mime in ('application/pdf', 'image/jpeg', 'image/png') then 'pass' else 'fail' end;
    detail := case when not d.stored then 'The file is not in storage' when result = 'pass' then 'PDF, JPG or PNG of at most 5 MB' else 'Not a PDF, JPG or PNG of at most 5 MB' end;
    return next;
    if d.mime in ('image/jpeg', 'image/png') then
      code := 'file_quality';
      if not d.facts_current or d.width_px is null or d.height_px is null then
        result := 'unknown'; detail := 'Open the file once to measure the picture';
      elsif greatest(d.width_px, d.height_px) < 1000 then
        result := 'flag'; detail := 'Small picture: ' || d.width_px || ' x ' || d.height_px || ' (at least 1000 on the long side)';
      elsif d.sharpness is not null and d.sharpness < 15 then
        result := 'flag'; detail := 'The picture looks blurred or blank';
      else
        result := 'pass'; detail := 'Picture ' || d.width_px || ' x ' || d.height_px;
      end if;
      return next;
    end if;
    code := 'file_unique';
    select count(distinct x2.tutor_id) into v_other
      from public.tutor_verification_documents x2
      left join storage.objects o2 on o2.bucket_id = 'tutor-documents' and o2.name = x2.document_url
      left join public.tutor_document_facts f2 on f2.document_id = x2.id
     where x2.tutor_id <> p_tutor
       and ((d.etag is not null and o2.metadata ->> 'eTag' = d.etag and (o2.metadata ->> 'size')::bigint = d.bytes)
            or (d.facts_current and d.sha256 is not null and f2.sha256 = d.sha256));
    select count(*) into v_same
      from public.tutor_verification_documents x2
      join storage.objects o2 on o2.bucket_id = 'tutor-documents' and o2.name = x2.document_url
     where x2.tutor_id = p_tutor and x2.id <> d.id and x2.status::text <> 'rejected' and x2.document_type::text <> d.kind
       and d.etag is not null and o2.metadata ->> 'eTag' = d.etag and (o2.metadata ->> 'size')::bigint = d.bytes;
    result := case when v_other > 0 or v_same > 0 then 'flag' when d.etag is not null or (d.facts_current and d.sha256 is not null) then 'pass' else 'unknown' end;
    detail := case when v_other > 0 then 'The same file is on ' || v_other || ' other tutor account(s)' when v_same > 0 then 'The same file is given as two different documents'
                   when result = 'pass' then 'Not seen anywhere else' else 'Cannot be compared' end;
    return next;
    if d.kind <> 'identity_doc' and d.kind in ('police_clearance', 'subject_results', 'proof_of_experience', 'teaching_qualification') then
      code := 'name_document';
      result := case when d.facts_current and d.name_result = 'match' then 'pass' when d.facts_current and d.name_result = 'ask' then 'flag' else 'unknown' end;
      detail := case result when 'pass' then 'The name on the document matches the account' when 'flag' then 'The name on the document differs from the account' else 'The name on the document has not been compared' end;
      return next;
    end if;
    if d.kind = 'police_clearance' then
      code := 'police_date';
      result := case when d.issued_on is null then 'fail' when d.issued_on > v_today or d.issued_on < v_oldest then 'fail' else 'pass' end;
      detail := case when d.issued_on is null then 'No issue date given' when d.issued_on > v_today then 'The issue date is in the future' when d.issued_on < v_oldest then 'Issued more than 10 months ago' else 'Issued ' || to_char(d.issued_on, 'FMDD Mon YYYY') end;
      return next;
      code := 'police_date_read';
      result := case when not d.facts_current or d.police_date_read is null then 'unknown' when d.police_date_read = d.issued_on then 'pass' else 'flag' end;
      detail := case result when 'pass' then 'The date on the page is the date typed' when 'flag' then 'The date on the page differs from the date typed' else 'The date on the page has not been entered' end;
      return next;
    end if;
  end loop;

  code := 'face'; document_id := null; document_type := null;
  result := public.tutor_face_result(p_tutor);
  detail := case result when 'pass' then 'The face taken at sign-up matches the ID photo' when 'flag' then 'The face does not clearly match the ID photo: a person must look' else 'The face has not been compared' end;
  return next;
end
$f$;
revoke all on function public.tutor_machine_check_rows(uuid) from public, anon, authenticated, service_role;

-- What still stops an approval by scan (empty = nothing). Codes only.
create or replace function public.scan_approval_problems(p_tutor uuid)
returns text[] language plpgsql stable security definer set search_path = public as $f$
declare
  v_problems text[] := '{}';
  t record;
  v_track text;
  v_consented timestamptz;
  v_dob date;
  c record;
  v_third text;
  v_slot text;
begin
  select is_verified, onboarding_status::text as status into t from public.tutor_profiles where id = p_tutor;
  if not found then
    return array['no_such_tutor'];
  end if;
  if not public.setting_is_on('scan_approval_enabled') then v_problems := array_append(v_problems, 'switched_off'); end if;
  if coalesce(t.is_verified, false) then v_problems := array_append(v_problems, 'already_verified'); end if;
  if t.status = 'rejected' then v_problems := array_append(v_problems, 'rejected_by_a_person'); end if;
  if public.profile_is_on_safety_hold(p_tutor) then v_problems := array_append(v_problems, 'safety_hold'); end if;
  select o.track, o.consented_at into v_track, v_consented from public.tutor_onboarding o where o.tutor_id = p_tutor;
  if v_track is null then v_problems := array_append(v_problems, 'no_track'); end if;
  if v_consented is null then v_problems := array_append(v_problems, 'no_consent'); end if;
  select date_of_birth into v_dob from public.profiles where id = p_tutor;
  if v_dob is null or v_dob > ((now() at time zone 'Africa/Johannesburg')::date - interval '18 years')::date then v_problems := array_append(v_problems, 'not_proved_adult'); end if;
  -- a person has read and accepted the police certificate
  if not exists (select 1 from public.tutor_verification_documents x
                  join public.tutor_verification_audits a on a.document_id = x.id and a.decision::text = 'verified' and a.reviewer_id is not null
                 where x.tutor_id = p_tutor and x.document_type::text = 'police_clearance' and x.status::text = 'verified') then
    v_problems := array_append(v_problems, 'police_result_not_read_by_a_person');
  end if;
  -- anything a person turned down stays turned down; nothing optional may be left undecided
  v_third := case v_track when 'beginner' then 'subject_results' when 'experienced' then 'proof_of_experience' end;
  if exists (select 1 from public.tutor_verification_documents x where x.tutor_id = p_tutor and x.status::text in ('pending', 'under_review')
               and x.document_type::text not in ('identity_doc', 'police_clearance', coalesce(v_third, ''))) then
    v_problems := array_append(v_problems, 'another_document_waits');
  end if;
  if exists (select 1 from public.tutor_verification_documents x where x.tutor_id = p_tutor and x.status::text = 'under_review') then
    v_problems := array_append(v_problems, 'a_person_is_looking');
  end if;
  -- the required slots must be files, not links
  foreach v_slot in array array_remove(array['identity_doc', 'police_clearance', v_third], null) loop
    if not exists (select 1 from public.tutor_verification_documents x where x.tutor_id = p_tutor and x.document_type::text = v_slot and x.status::text <> 'rejected' and x.document_url !~* '^https?://') then
      v_problems := v_problems || ('missing:' || v_slot);
    end if;
  end loop;
  -- every machine check about the person and the required files passes
  for c in
    select r.code, r.result, r.document_type from public.tutor_machine_check_rows(p_tutor) r
     where r.result <> 'pass' and (r.document_type is null or r.document_type in ('identity_doc', 'police_clearance', coalesce(v_third, '')))
  loop
    v_problems := v_problems || ('check:' || c.code || ':' || c.result);
  end loop;
  return (select coalesce(array_agg(distinct x order by x), '{}') from unnest(v_problems) x);
end
$f$;
revoke all on function public.scan_approval_problems(uuid) from public, anon, authenticated, service_role;

create or replace function public.admin_machine_checks(p_tutor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
begin
  perform public.require_verification_officer();
  return jsonb_build_object(
    'checks', coalesce((select jsonb_agg(to_jsonb(r)) from public.tutor_machine_check_rows(p_tutor) r), '[]'::jsonb),
    'scan_problems', to_jsonb(public.scan_approval_problems(p_tutor)),
    'scan_enabled', public.setting_is_on('scan_approval_enabled'),
    'fingerprint_enabled', public.setting_is_on('id_number_fingerprint_enabled'));
end
$f$;

-- ---- approval by scan -------------------------------------------------------------------------------------------------------------------------------
-- One tutor. Everything or nothing: if the approval itself is refused by any existing guard, the documents are left as they were.
create or replace function public.scan_approve_tutor(p_tutor uuid)
returns boolean language plpgsql security definer set search_path = public as $f$
declare
  v_track text;
  v_third text;
  d record;
  v_ready jsonb;
begin
  perform 1 from public.tutor_profiles where id = p_tutor for update;
  if coalesce(array_length(public.scan_approval_problems(p_tutor), 1), 0) > 0 then
    return false;
  end if;
  select o.track into v_track from public.tutor_onboarding o where o.tutor_id = p_tutor;
  v_third := case v_track when 'beginner' then 'subject_results' when 'experienced' then 'proof_of_experience' end;
  for d in
    select x.id from public.tutor_verification_documents x
     where x.tutor_id = p_tutor and x.status::text = 'pending' and x.document_type::text in ('identity_doc', coalesce(v_third, '')) for update
  loop
    update public.tutor_verification_documents set status = 'verified', reviewed_at = now(), admin_notes = 'Passed the automatic checks' where id = d.id;
    insert into public.tutor_verification_audits (tutor_id, document_id, reviewer_id, decision, reviewed_at) values (p_tutor, d.id, null, 'verified', now());
  end loop;
  v_ready := public.tutor_readiness(p_tutor);
  if not (v_ready ->> 'ready')::boolean then
    raise exception 'scan_not_ready:%', (select string_agg(x, ',') from jsonb_array_elements_text(v_ready -> 'reasons') x);
  end if;
  perform set_config('tutorlage.scan_approval', p_tutor::text, true);
  update public.tutor_profiles set onboarding_status = 'verified', is_verified = true where id = p_tutor;
  perform set_config('tutorlage.scan_approval', '', true);
  perform public.notify_active_admins('tutor_verified_by_scan', 'A tutor was verified by scan',
    'The automatic checks approved a tutor for online lessons. Open the tutor to see the checks.', null);
  return true;
end
$f$;
revoke all on function public.scan_approve_tutor(uuid) from public, anon, authenticated, service_role;

create or replace function public.run_scan_approvals()
returns integer language plpgsql security definer set search_path = public as $f$
declare
  t record;
  n integer := 0;
begin
  if not public.setting_is_on('scan_approval_enabled') then
    return 0;
  end if;
  for t in
    select tp.id from public.tutor_profiles tp join public.tutor_onboarding o on o.tutor_id = tp.id
     where not coalesce(tp.is_verified, false) and tp.onboarding_status::text <> 'rejected' and o.completed_at is not null
     order by o.completed_at limit 50
  loop
    begin
      if public.scan_approve_tutor(t.id) then n := n + 1; end if;
    exception when others then
      raise warning 'scan approval of % failed: %', t.id, sqlerrm;   -- the officer still sees the tutor in the queue
    end;
  end loop;
  return n;
end
$f$;
revoke all on function public.run_scan_approvals() from public, anon, authenticated, service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('scan-approvals') where exists (select 1 from cron.job where jobname = 'scan-approvals');
    perform cron.schedule('scan-approvals', '*/15 * * * *', 'select public.run_scan_approvals();');
  end if;
end $$;

revoke all on function public.admin_record_identity_check(uuid, text, text, text) from public, anon, service_role;
revoke all on function public.admin_record_document_facts(uuid, jsonb) from public, anon, service_role;
revoke all on function public.admin_machine_checks(uuid) from public, anon, service_role;
grant execute on function public.admin_record_identity_check(uuid, text, text, text) to authenticated;
grant execute on function public.admin_record_document_facts(uuid, jsonb) to authenticated;
grant execute on function public.admin_machine_checks(uuid) to authenticated;

-- The nightly deletion of old tutor records refuses to run while a link to a document exists that it does not expect: it learns the new one here.
-- (The rows themselves go with their document.)
do $retention$
declare
  v_def text := replace(pg_get_functiondef('public.retention_run_tutor_documents(uuid)'::regprocedure), E'\r\n', E'\n');
  v_old constant text := '''tutor_verification_audits.document_id:c''';
  v_new constant text := '''tutor_verification_audits.document_id:c'', ''tutor_document_facts.document_id:c''';
begin
  if position('tutor_document_facts.document_id' in v_def) > 0 then
    return;  -- already patched
  end if;
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'machine_checks: retention_run_tutor_documents: expected the old link list once';
  end if;
  execute replace(v_def, v_old, v_new);
end
$retention$;
