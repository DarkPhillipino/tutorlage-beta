-- SAFEGUARDING PHASE 2 (PM line 187 (c)), migration 14: the functions behind the five-step form.
--
-- Tutor (signed in; every one refuses while `safeguarding_form_open` is OFF):
--   my_safeguarding_form()                          everything the form shows, in one read ({"open": false} and nothing else while OFF)
--   save_my_safeguarding_particulars(jsonb, int)    server-side autosave of step 2 (only the keys sent change; unknown keys are refused, so
--                                                   no identity number can ever be stored) and the step the tutor is on
--   reuse_my_document_for_safeguarding(uuid, text)  use a file already on the account again (s24): an ID copy the tutor says is certified,
--                                                   or an NRSO / NCPR clearance uploaded at sign-up
--   accept_my_safeguarding_authorisation(...)       two ticks and a typed full name, on an APPROVED wording only (append-only record)
--   submit_my_safeguarding_information()            checks what is missing, marks the information received; writes NO decision and never
--                                                   marks anyone screened
--   request_my_safeguarding_correction(text, text)  the tutor asks Tutorlage to correct verified information (s19)
--   respond_my_safeguarding_correction(uuid, text)  the tutor answers an officer's correction request
-- Server only (service_role; the upload route checks the file's content first):
--   safeguarding_upload_check, safeguarding_record_upload, safeguarding_remove_upload
-- Verification officer or super admin (a database function only in phase 2; screens in phase 4):
--   admin_request_safeguarding_correction, admin_close_safeguarding_correction
--
-- Nothing here changes a gate, a booking, an approval, a list or a public page. The four document types a tutor may add are named in ONE
-- place, safeguarding_document_role() (the rolled-back proof swaps it, because Postgres cannot use a new enum value in the transaction
-- that added it). Errors start with a code the form translates ("code: words").

-- 1. Helpers (internal) -------------------------------------------------------------------------------------------------------------------
create or replace function public.safeguarding_document_role(p_type text)
returns text
language sql
stable
set search_path = public
as $$
  select case p_type
           when 'certified_identity_document' then 'CERTIFIED_IDENTITY_DOCUMENT'
           when 'saps_69i_report' then 'SAPS_69I_REPORT'
           when 'nrso_clearance' then 'NRSO_CLEARANCE'
           when 'child_protection_register_clearance' then 'NCPR_CLEARANCE'
         end;
$$;

create or replace function public.safeguarding_type_for_role(p_role text)
returns text
language sql
stable
set search_path = public
as $$
  select case p_role
           when 'CERTIFIED_IDENTITY_DOCUMENT' then 'certified_identity_document'
           when 'SAPS_69I_REPORT' then 'saps_69i_report'
           when 'NRSO_CLEARANCE' then 'nrso_clearance'
           when 'NCPR_CLEARANCE' then 'child_protection_register_clearance'
         end;
$$;

-- The particulars the current policy's APPROVED pathways need (s107: irrelevant fields are not requested).
create or replace function public.safeguarding_requested_fields()
returns setof public.safeguarding_form_fields
language sql
stable
security definer
set search_path = public
as $$
  select f.* from public.safeguarding_form_fields f
   where exists (select 1 from unnest(f.required_for) p(x) where public.safeguarding_pathway_status(p.x) = 'APPROVED')
   order by f.sort_order;
$$;

-- The signed-in tutor, or an error: the form is closed, or this is not a tutor.
create or replace function public.safeguarding_form_caller()
returns uuid
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.safeguarding_form_open() then
    raise exception 'safeguarding_form_closed: the safeguarding form is not open' using errcode = '42501';
  end if;
  if auth.uid() is null or not exists (select 1 from public.tutor_profiles t where t.id = auth.uid()) then
    raise exception 'not_a_tutor: only a tutor can do this' using errcode = '42501';
  end if;
  return auth.uid();
end;
$$;

-- The tutor's case, made when they first save or upload (created_by_process 'tutor_started'). A case from the cohort migration that was
-- NOT_STARTED moves to AWAITING_TUTOR_INFORMATION.
create or replace function public.safeguarding_ensure_case(p_tutor uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_policy integer;
begin
  select c.id into v_id from public.safeguarding_cases c where c.tutor_id = p_tutor;
  if v_id is null then
    v_policy := (public.safeguarding_current_policy()).version;
    if v_policy is null then
      raise exception 'no_policy: there is no approved safeguarding policy' using errcode = '55000';
    end if;
    insert into public.safeguarding_cases (tutor_id, applicable_policy_version, created_by_process, current_status)
    values (p_tutor, v_policy, 'tutor_started', 'AWAITING_TUTOR_INFORMATION')
    on conflict (tutor_id) do nothing
    returning id into v_id;
    if v_id is null then
      select c.id into v_id from public.safeguarding_cases c where c.tutor_id = p_tutor;
    end if;
  else
    update public.safeguarding_cases set current_status = 'AWAITING_TUTOR_INFORMATION' where id = v_id and current_status = 'NOT_STARTED';
  end if;
  return v_id;
end;
$$;

-- An address as the form sends it, cleaned: only the seven s21 parts, trimmed, each a short line. Null when nothing is left.
create or replace function public.safeguarding_clean_address(p jsonb)
returns jsonb
language plpgsql
immutable
set search_path = public
as $$
declare
  k text;
  v text;
  r jsonb := '{}'::jsonb;
begin
  if p is null or jsonb_typeof(p) = 'null' then
    return null;
  end if;
  if jsonb_typeof(p) <> 'object' then
    raise exception 'invalid_field: an address' using errcode = '22023';
  end if;
  for k in select jsonb_object_keys(p) loop
    if k not in ('street', 'unit', 'suburb', 'city', 'province', 'postal_code', 'country') then
      raise exception 'unknown_field: address.%', k using errcode = '22023';
    end if;
    if jsonb_typeof(p -> k) not in ('string', 'null') then
      raise exception 'invalid_field: address.%', k using errcode = '22023';
    end if;
    v := nullif(btrim(regexp_replace(coalesce(p ->> k, ''), '[[:cntrl:]]', ' ', 'g')), '');
    if v is not null then
      if char_length(v) > 120 or (k = 'postal_code' and v !~ '^[A-Za-z0-9 -]{3,10}$') then
        raise exception 'invalid_field: address.%', k using errcode = '22023';
      end if;
      r := r || jsonb_build_object(k, v);
    end if;
  end loop;
  return nullif(r, '{}'::jsonb);
end;
$$;

create or replace function public.safeguarding_address_complete(p jsonb)
returns boolean
language sql
immutable
set search_path = public
as $$
  select p is not null and coalesce(p ->> 'street', '') <> '' and coalesce(p ->> 'suburb', '') <> '' and coalesce(p ->> 'city', '') <> ''
     and coalesce(p ->> 'province', '') <> '' and coalesce(p ->> 'postal_code', '') <> '' and coalesce(p ->> 'country', '') <> '';
$$;

-- A list of names as the form sends it: strings, trimmed, 1 to 100 characters, at most 10, no repeats.
create or replace function public.safeguarding_clean_names(p jsonb)
returns text[]
language plpgsql
immutable
set search_path = public
as $$
declare
  r text[] := '{}';
  v text;
  e jsonb;
begin
  if p is null or jsonb_typeof(p) = 'null' then
    return '{}';
  end if;
  if jsonb_typeof(p) <> 'array' then
    raise exception 'invalid_field: names' using errcode = '22023';
  end if;
  for e in select x from jsonb_array_elements(p) x loop
    if jsonb_typeof(e) <> 'string' then
      raise exception 'invalid_field: names' using errcode = '22023';
    end if;
    v := nullif(btrim(regexp_replace(e #>> '{}', '[[:cntrl:]]', ' ', 'g')), '');
    if v is not null then
      if char_length(v) > 100 then
        raise exception 'invalid_field: names' using errcode = '22023';
      end if;
      if not (v = any (r)) then
        r := r || v;
      end if;
    end if;
  end loop;
  if cardinality(r) > 10 then
    raise exception 'invalid_field: at most 10 names' using errcode = '22023';
  end if;
  return r;
end;
$$;

-- What still stops the tutor from submitting (codes the form shows as a list). Only fields the current policy asks for are checked.
create or replace function public.safeguarding_missing_for(p_tutor uuid)
returns text[]
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  p public.tutor_safeguarding_particulars%rowtype;
  v_fields text[];
  v_missing text[] := '{}';
  v_name text;
  v_dob date;
  v_text integer;
begin
  select coalesce(array_agg(f.field_key), '{}') into v_fields from public.safeguarding_requested_fields() f where not f.optional or f.field_key = 'drivers_licence_number';
  select * into p from public.tutor_safeguarding_particulars x where x.tutor_id = p_tutor;
  select pr.full_name, pr.date_of_birth into v_name, v_dob from public.profiles pr where pr.id = p_tutor;
  if 'full_name' = any (v_fields) and nullif(btrim(coalesce(v_name, '')), '') is null then v_missing := array_append(v_missing, 'full_name'); end if;
  if 'date_of_birth' = any (v_fields) and v_dob is null then v_missing := array_append(v_missing, 'date_of_birth'); end if;
  if 'title' = any (v_fields) and p.title is null then v_missing := array_append(v_missing, 'title'); end if;
  if 'cell_number' = any (v_fields) and p.cell_number is null then v_missing := array_append(v_missing, 'cell_number'); end if;
  if ('other_surnames' = any (v_fields) or 'aliases' = any (v_fields))
     and (p.has_other_names is null or (p.has_other_names and cardinality(p.other_surnames) + cardinality(p.aliases) = 0)) then
    v_missing := array_append(v_missing, 'other_names');
  end if;
  if 'occupation' = any (v_fields) and p.occupation is null then v_missing := array_append(v_missing, 'occupation'); end if;
  if 'drivers_licence_number' = any (v_fields) and not coalesce(p.no_drivers_licence, false) and p.drivers_licence_number is null then
    v_missing := array_append(v_missing, 'drivers_licence');
  end if;
  if 'residential_address' = any (v_fields) and not public.safeguarding_address_complete(p.residential_address) then
    v_missing := array_append(v_missing, 'residential_address');
  end if;
  if 'postal_address' = any (v_fields) and not coalesce(p.postal_same_as_residential, false) and not public.safeguarding_address_complete(p.postal_address) then
    v_missing := array_append(v_missing, 'postal_address');
  end if;
  if not exists (select 1 from public.tutor_verification_documents d
                  where d.tutor_id = p_tutor and d.case_id is not null and d.superseded_at is null and d.status::text <> 'rejected'
                    and public.safeguarding_document_role(d.document_type::text) = 'CERTIFIED_IDENTITY_DOCUMENT') then
    v_missing := array_append(v_missing, 'certified_identity_document');
  end if;
  select max(t.version) into v_text from public.safeguarding_authorisation_texts t where t.status = 'APPROVED';
  if v_text is null or not exists (select 1 from public.safeguarding_authorisations a
                                    where a.tutor_id = p_tutor and a.withdrawn_at is null and a.authorisation_version = v_text) then
    v_missing := array_append(v_missing, 'authorisation');
  end if;
  return v_missing;
end;
$$;

-- An officer's request to change something is open: the tutor may change that part after submitting.
create or replace function public.safeguarding_correction_open(p_tutor uuid, p_section text, p_type text default null)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.safeguarding_correction_requests r
                  where r.tutor_id = p_tutor and r.direction = 'officer_to_tutor' and r.status = 'OPEN' and r.section = p_section
                    and (p_type is null or r.document_type is null or r.document_type = p_type));
$$;

do $internal$
declare
  f text;
begin
  foreach f in array array['public.safeguarding_document_role(text)', 'public.safeguarding_type_for_role(text)', 'public.safeguarding_requested_fields()',
                           'public.safeguarding_form_caller()', 'public.safeguarding_ensure_case(uuid)', 'public.safeguarding_clean_address(jsonb)',
                           'public.safeguarding_address_complete(jsonb)', 'public.safeguarding_clean_names(jsonb)', 'public.safeguarding_missing_for(uuid)',
                           'public.safeguarding_correction_open(uuid, text, text)'] loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
  end loop;
end
$internal$;

-- 2. Everything the form shows ------------------------------------------------------------------------------------------------------------
create or replace function public.my_safeguarding_form()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tutor uuid;
  v_case public.safeguarding_cases%rowtype;
  p public.tutor_safeguarding_particulars%rowtype;
  v_text public.safeguarding_authorisation_texts%rowtype;
  v_auth public.safeguarding_authorisations%rowtype;
  v_profile record;
  v_today date := (now() at time zone 'Africa/Johannesburg')::date;
begin
  if not public.safeguarding_form_open() then
    return jsonb_build_object('open', false);
  end if;
  v_tutor := public.safeguarding_form_caller();
  select * into v_case from public.safeguarding_cases c where c.tutor_id = v_tutor;
  select * into p from public.tutor_safeguarding_particulars x where x.tutor_id = v_tutor;
  select pr.full_name, pr.email, pr.phone_number, pr.date_of_birth into v_profile from public.profiles pr where pr.id = v_tutor;
  -- the newest APPROVED wording, or (none approved yet) the newest one, so the form can say it is being reviewed
  select * into v_text from public.safeguarding_authorisation_texts t
   where t.status <> 'RETIRED' order by (t.status = 'APPROVED') desc, t.version desc limit 1;
  select * into v_auth from public.safeguarding_authorisations a
   where a.tutor_id = v_tutor and a.withdrawn_at is null order by a.accepted_at desc limit 1;

  return jsonb_build_object(
    'open', true,
    'case', case when v_case.id is null then null else jsonb_build_object(
      'reference', v_case.internal_case_reference, 'status', v_case.current_status, 'submitted_at', p.submitted_at) end,
    'account', jsonb_build_object(
      'full_name', v_profile.full_name,
      'email', v_profile.email,
      'phone_number', v_profile.phone_number,
      'date_of_birth', v_profile.date_of_birth,
      'age', case when v_profile.date_of_birth is null then null else extract(year from age(v_today, v_profile.date_of_birth))::integer end,
      -- the identity number is never stored as text (only a keyed hash), so it is never shown; this says whether the ID was checked
      'identity_verified', exists (select 1 from public.tutor_verification_documents d
                                    where d.tutor_id = v_tutor and d.case_id is null and d.document_type::text = 'identity_doc' and d.status::text = 'verified')),
    'particulars', case when p.tutor_id is null then null else jsonb_build_object(
      'title', p.title, 'occupation', p.occupation, 'has_other_names', p.has_other_names, 'other_surnames', to_jsonb(p.other_surnames),
      'aliases', to_jsonb(p.aliases), 'no_drivers_licence', p.no_drivers_licence, 'drivers_licence_number', p.drivers_licence_number,
      'cell_number', p.cell_number, 'telephone_number', p.telephone_number, 'residential_address', p.residential_address,
      'postal_same_as_residential', p.postal_same_as_residential, 'postal_address', p.postal_address,
      'last_step', p.last_step, 'saved_at', p.saved_at, 'submitted_at', p.submitted_at) end,
    'fields', coalesce((select jsonb_agg(jsonb_build_object('key', f.field_key, 'label', f.label, 'step', f.step, 'source', f.source, 'optional', f.optional)
                                         order by f.sort_order) from public.safeguarding_requested_fields() f), '[]'::jsonb),
    'pathways', coalesce((select jsonb_agg(jsonb_build_object('type', x.t, 'status', public.safeguarding_pathway_status(x.t)) order by x.n)
                            from unnest(array['NRSO_FORM_8_ORGANISATION', 'NCPR_FORM_29_ORGANISATION']) with ordinality x(t, n)), '[]'::jsonb),
    'documents', coalesce((select jsonb_agg(jsonb_build_object(
                             'id', d.id, 'role', public.safeguarding_document_role(d.document_type::text), 'status', d.status::text,
                             'file_name', coalesce(d.original_filename, 'File already on your account'), 'bytes', d.file_bytes,
                             'mime', d.detected_mime_type, 'uploaded_at', d.uploaded_at, 'reused', d.reused_from_document_id is not null,
                             'note', case when d.status::text = 'rejected' then d.admin_notes end) order by d.uploaded_at, d.id)
                             from public.tutor_verification_documents d
                            where d.tutor_id = v_tutor and d.case_id is not null and d.superseded_at is null), '[]'::jsonb),
    -- files from sign-up that the form can offer to use again (s24), and the police certificate shown for information only
    'on_file', coalesce((select jsonb_agg(jsonb_build_object(
                           'id', d.id, 'type', d.document_type::text, 'status', d.status::text, 'uploaded_at', d.uploaded_at, 'issued_on', d.issued_on,
                           'in_use', exists (select 1 from public.tutor_verification_documents r
                                              where r.tutor_id = v_tutor and r.case_id is not null and r.superseded_at is null and r.reused_from_document_id = d.id))
                           order by d.uploaded_at desc, d.id)
                           from public.tutor_verification_documents d
                          where d.tutor_id = v_tutor and d.case_id is null and d.status::text <> 'rejected' and d.document_url !~* '^https?://'
                            and d.document_type::text in ('identity_doc', 'police_clearance', 'nrso_clearance', 'child_protection_register_clearance')), '[]'::jsonb),
    'authorisation_text', case when v_text.version is null then null else jsonb_build_object(
      'version', v_text.version, 'title', v_text.title, 'body', v_text.body, 'purposes', to_jsonb(v_text.purposes),
      'authorities', to_jsonb(v_text.authorities), 'approved', v_text.status = 'APPROVED') end,
    'authorisation', case when v_auth.id is null then null else jsonb_build_object(
      'version', v_auth.authorisation_version, 'accepted_at', v_auth.accepted_at, 'typed_full_name', v_auth.typed_full_name) end,
    'corrections', coalesce((select jsonb_agg(jsonb_build_object(
                               'id', r.id, 'direction', r.direction, 'section', r.section, 'document_type', r.document_type,
                               'document_role', public.safeguarding_document_role(r.document_type), 'message', r.message, 'status', r.status,
                               'requested_at', r.requested_at, 'tutor_response', r.tutor_response, 'responded_at', r.responded_at) order by r.requested_at desc)
                               from (select * from public.safeguarding_correction_requests c2 where c2.tutor_id = v_tutor
                                      order by c2.requested_at desc limit 20) r), '[]'::jsonb),
    'missing', to_jsonb(public.safeguarding_missing_for(v_tutor)),
    'limits', jsonb_build_object('max_bytes', 10485760, 'max_files', 5));
end;
$$;

-- 3. Autosave of the particulars -------------------------------------------------------------------------------------------------------------
create or replace function public.save_my_safeguarding_particulars(p_particulars jsonb, p_step integer default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tutor uuid := public.safeguarding_form_caller();
  v_case uuid;
  k text;
  p public.tutor_safeguarding_particulars%rowtype;
  v_text text;
begin
  if p_step is not null and p_step not between 1 and 5 then
    raise exception 'invalid_field: step' using errcode = '22023';
  end if;
  if p_particulars is not null and jsonb_typeof(p_particulars) <> 'object' then
    raise exception 'invalid_field: particulars' using errcode = '22023';
  end if;
  -- only these keys may be sent; anything else (an identity number above all) is refused, never stored
  for k in select jsonb_object_keys(coalesce(p_particulars, '{}'::jsonb)) loop
    if k not in ('title', 'occupation', 'has_other_names', 'other_surnames', 'aliases', 'no_drivers_licence', 'drivers_licence_number',
                 'cell_number', 'telephone_number', 'residential_address', 'postal_same_as_residential', 'postal_address') then
      raise exception 'unknown_field: %', k using errcode = '22023';
    end if;
  end loop;

  perform pg_advisory_xact_lock(hashtextextended('safeguarding_form:' || v_tutor::text, 0));
  v_case := public.safeguarding_ensure_case(v_tutor);
  select * into p from public.tutor_safeguarding_particulars x where x.tutor_id = v_tutor;
  if p.tutor_id is null then
    -- the cell number starts from the account's (the tutor can change it); nothing else is guessed
    insert into public.tutor_safeguarding_particulars (tutor_id, case_id, cell_number)
    select v_tutor, v_case,
           case when pr.phone_number ~ '^\+?[0-9 ()-]{9,20}$' then pr.phone_number end
      from public.profiles pr where pr.id = v_tutor
    returning * into p;
  end if;
  if p_particulars is not null and p_particulars <> '{}'::jsonb and p.submitted_at is not null
     and not public.safeguarding_correction_open(v_tutor, 'particulars') then
    raise exception 'submitted_locked: your information was submitted; ask for a correction to change it' using errcode = '42501';
  end if;

  p_particulars := coalesce(p_particulars, '{}'::jsonb);
  if p_particulars ? 'title' then
    v_text := nullif(btrim(coalesce(p_particulars ->> 'title', '')), '');
    if v_text is not null and v_text not in ('Mr', 'Mrs', 'Ms', 'Miss', 'Mx', 'Dr', 'Prof', 'Rev', 'Adv') then
      raise exception 'invalid_field: title' using errcode = '22023';
    end if;
    p.title := v_text;
  end if;
  if p_particulars ? 'occupation' then
    v_text := nullif(btrim(regexp_replace(coalesce(p_particulars ->> 'occupation', ''), '[[:cntrl:]]', ' ', 'g')), '');
    if v_text is not null and char_length(v_text) > 120 then
      raise exception 'invalid_field: occupation' using errcode = '22023';
    end if;
    p.occupation := v_text;
  end if;
  if p_particulars ? 'has_other_names' then
    if jsonb_typeof(p_particulars -> 'has_other_names') not in ('boolean', 'null') then
      raise exception 'invalid_field: has_other_names' using errcode = '22023';
    end if;
    p.has_other_names := (p_particulars ->> 'has_other_names')::boolean;
  end if;
  if p_particulars ? 'other_surnames' then
    p.other_surnames := public.safeguarding_clean_names(p_particulars -> 'other_surnames');
  end if;
  if p_particulars ? 'aliases' then
    p.aliases := public.safeguarding_clean_names(p_particulars -> 'aliases');
  end if;
  if p.has_other_names is distinct from true then
    p.other_surnames := '{}';
    p.aliases := '{}';
  end if;
  if p_particulars ? 'no_drivers_licence' then
    if jsonb_typeof(p_particulars -> 'no_drivers_licence') not in ('boolean', 'null') then
      raise exception 'invalid_field: no_drivers_licence' using errcode = '22023';
    end if;
    p.no_drivers_licence := (p_particulars ->> 'no_drivers_licence')::boolean;
  end if;
  if p_particulars ? 'drivers_licence_number' then
    v_text := nullif(btrim(coalesce(p_particulars ->> 'drivers_licence_number', '')), '');
    if v_text is not null and v_text !~ '^[A-Za-z0-9 -]{4,30}$' then
      raise exception 'invalid_field: drivers_licence_number' using errcode = '22023';
    end if;
    p.drivers_licence_number := v_text;
  end if;
  if coalesce(p.no_drivers_licence, false) then
    p.drivers_licence_number := null;
  end if;
  if p_particulars ? 'cell_number' then
    v_text := nullif(btrim(coalesce(p_particulars ->> 'cell_number', '')), '');
    if v_text is not null and v_text !~ '^\+?[0-9 ()-]{9,20}$' then
      raise exception 'invalid_field: cell_number' using errcode = '22023';
    end if;
    p.cell_number := v_text;
  end if;
  if p_particulars ? 'telephone_number' then
    v_text := nullif(btrim(coalesce(p_particulars ->> 'telephone_number', '')), '');
    if v_text is not null and v_text !~ '^\+?[0-9 ()-]{9,20}$' then
      raise exception 'invalid_field: telephone_number' using errcode = '22023';
    end if;
    p.telephone_number := v_text;
  end if;
  if p_particulars ? 'residential_address' then
    p.residential_address := public.safeguarding_clean_address(p_particulars -> 'residential_address');
  end if;
  if p_particulars ? 'postal_same_as_residential' then
    if jsonb_typeof(p_particulars -> 'postal_same_as_residential') <> 'boolean' then
      raise exception 'invalid_field: postal_same_as_residential' using errcode = '22023';
    end if;
    p.postal_same_as_residential := (p_particulars ->> 'postal_same_as_residential')::boolean;
  end if;
  if p_particulars ? 'postal_address' then
    p.postal_address := public.safeguarding_clean_address(p_particulars -> 'postal_address');
  end if;
  if p.postal_same_as_residential then
    p.postal_address := null;   -- derived from the residential address; never typed twice (s21)
  end if;

  update public.tutor_safeguarding_particulars x set
    title = p.title, occupation = p.occupation, has_other_names = p.has_other_names, other_surnames = p.other_surnames, aliases = p.aliases,
    no_drivers_licence = p.no_drivers_licence, drivers_licence_number = p.drivers_licence_number, cell_number = p.cell_number,
    telephone_number = p.telephone_number, residential_address = p.residential_address, postal_same_as_residential = p.postal_same_as_residential,
    postal_address = p.postal_address, last_step = coalesce(p_step, x.last_step), saved_at = now()
  where x.tutor_id = v_tutor
  returning * into p;
  return jsonb_build_object('saved_at', p.saved_at, 'last_step', p.last_step);
end;
$$;

-- 4. Documents ------------------------------------------------------------------------------------------------------------------------------
-- May this tutor add a file of this type now? (The server asks before it stores anything, and again under a lock when it records the file.)
create or replace function public.safeguarding_upload_check(p_tutor uuid, p_type text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text := public.safeguarding_document_role(p_type);
  v_submitted timestamptz;
  v_active integer;
begin
  if not public.safeguarding_form_open() then
    raise exception 'safeguarding_form_closed: the safeguarding form is not open' using errcode = '42501';
  end if;
  if p_tutor is null or not exists (select 1 from public.tutor_profiles t where t.id = p_tutor) then
    raise exception 'not_a_tutor: only a tutor can do this' using errcode = '42501';
  end if;
  if v_role is null then
    raise exception 'type_not_allowed: this document cannot be added here' using errcode = '22023';
  end if;
  if public.profile_is_on_safety_hold(p_tutor) then
    raise exception 'documents_kept: your documents cannot be changed right now' using errcode = '42501';
  end if;
  select count(*) into v_active from public.tutor_verification_documents d
   where d.tutor_id = p_tutor and d.case_id is not null and d.superseded_at is null and d.status::text <> 'rejected' and d.document_type::text = p_type;
  if exists (select 1 from public.tutor_verification_documents d
              where d.tutor_id = p_tutor and d.case_id is not null and d.superseded_at is null and d.status::text = 'verified' and d.document_type::text = p_type)
     and not public.safeguarding_correction_open(p_tutor, 'documents', p_type) then
    raise exception 'already_accepted: this document was already accepted' using errcode = '42501';
  end if;
  select x.submitted_at into v_submitted from public.tutor_safeguarding_particulars x where x.tutor_id = p_tutor;
  if v_submitted is not null and v_active > 0 and not public.safeguarding_correction_open(p_tutor, 'documents', p_type) then
    raise exception 'submitted_locked: your information was submitted; ask for a correction to change it' using errcode = '42501';
  end if;
  if v_active >= 5 then
    raise exception 'too_many_files: at most 5 files for one document' using errcode = '22023';
  end if;
  return jsonb_build_object('ok', true, 'role', v_role, 'files', v_active);
end;
$$;

-- Records a file the server has checked (content, size, type) and stored at <tutor>/safeguarding/<uuid>.<ext>.
create or replace function public.safeguarding_record_upload(p_tutor uuid, p_type text, p_path text, p_original_filename text,
                                                             p_detected_mime text, p_bytes bigint, p_sha256 text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_case uuid;
  v_row public.tutor_verification_documents%rowtype;
  v_ext text := case p_detected_mime when 'application/pdf' then 'pdf' when 'image/jpeg' then 'jpg' when 'image/png' then 'png' end;
  v_dupe text;
  v_submitted timestamptz;
begin
  perform pg_advisory_xact_lock(hashtextextended('safeguarding_form:' || coalesce(p_tutor::text, ''), 0));
  perform public.safeguarding_upload_check(p_tutor, p_type);
  if v_ext is null then
    raise exception 'type_not_allowed: only PDF, JPG or PNG files' using errcode = '22023';
  end if;
  if p_path is null or p_path !~ ('^' || p_tutor::text || '/safeguarding/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.' || v_ext || '$') then
    raise exception 'invalid_field: path' using errcode = '22023';
  end if;
  if p_bytes is null or p_bytes not between 1 and 10485760 then
    raise exception 'too_large: at most 10 MB a file' using errcode = '22023';
  end if;
  if p_sha256 is null or p_sha256 !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_field: sha256' using errcode = '22023';
  end if;
  select d.document_type::text into v_dupe from public.tutor_verification_documents d
   where d.tutor_id = p_tutor and d.case_id is not null and d.superseded_at is null and d.status::text <> 'rejected' and d.sha256_checksum = p_sha256
   limit 1;
  if v_dupe is not null then
    raise exception 'duplicate_file: this file is already uploaded (%)', coalesce(public.safeguarding_document_role(v_dupe), v_dupe) using errcode = '23505';
  end if;
  v_case := public.safeguarding_ensure_case(p_tutor);
  insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status, case_id, original_filename, detected_mime_type,
                                                   sha256_checksum, security_scan_status, uploaded_by)
  values (p_tutor, p_type::public.doc_type, p_path, 'pending', v_case,
          left(btrim(regexp_replace(coalesce(nullif(p_original_filename, ''), 'document.' || v_ext), '[/\\[:cntrl:]]', '_', 'g')), 255),
          p_detected_mime, p_sha256, 'not_scanned', p_tutor)
  returning * into v_row;
  -- the fingerprint report arriving after submission completes the information
  select x.submitted_at into v_submitted from public.tutor_safeguarding_particulars x where x.tutor_id = p_tutor;
  if v_submitted is not null and public.safeguarding_document_role(p_type) = 'SAPS_69I_REPORT' then
    update public.safeguarding_cases set current_status = 'INFORMATION_RECEIVED' where id = v_case and current_status = 'AWAITING_FINGERPRINT_REPORT';
  end if;
  return jsonb_build_object('id', v_row.id, 'role', public.safeguarding_document_role(p_type), 'status', v_row.status::text,
                            'file_name', v_row.original_filename, 'bytes', p_bytes, 'mime', v_row.detected_mime_type, 'uploaded_at', v_row.uploaded_at,
                            'reused', false);
end;
$$;

-- Removes a file. Before submission the row goes and the server deletes the file (the path is returned; null for a reused file, which
-- stays with the document it came from). After submission only under an officer's open correction, and then the row is only marked
-- superseded (kept). An accepted file is never removed.
create or replace function public.safeguarding_remove_upload(p_tutor uuid, p_document uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  d public.tutor_verification_documents%rowtype;
  v_submitted timestamptz;
begin
  perform pg_advisory_xact_lock(hashtextextended('safeguarding_form:' || coalesce(p_tutor::text, ''), 0));
  if not public.safeguarding_form_open() then
    raise exception 'safeguarding_form_closed: the safeguarding form is not open' using errcode = '42501';
  end if;
  select * into d from public.tutor_verification_documents x
   where x.id = p_document and x.tutor_id = p_tutor and x.case_id is not null and x.superseded_at is null
   for update;
  if d.id is null then
    raise exception 'not_found: no such document' using errcode = 'P0002';
  end if;
  if public.profile_is_on_safety_hold(p_tutor) then
    raise exception 'documents_kept: your documents cannot be changed right now' using errcode = '42501';
  end if;
  if d.status::text = 'verified' then
    raise exception 'already_accepted: an accepted document cannot be removed' using errcode = '42501';
  end if;
  select x.submitted_at into v_submitted from public.tutor_safeguarding_particulars x where x.tutor_id = p_tutor;
  if v_submitted is null then
    delete from public.tutor_verification_documents where id = d.id;
    return jsonb_build_object('removed', true, 'delete_path', case when d.reused_from_document_id is null then d.document_url end);
  end if;
  if not public.safeguarding_correction_open(p_tutor, 'documents', d.document_type::text) then
    raise exception 'submitted_locked: your information was submitted; ask for a correction to change it' using errcode = '42501';
  end if;
  update public.tutor_verification_documents set superseded_at = now() where id = d.id;
  return jsonb_build_object('removed', true, 'delete_path', null);
end;
$$;

-- Uses a file already on the account again (s24): an ID copy the tutor confirms is certified, or a clearance from sign-up.
create or replace function public.reuse_my_document_for_safeguarding(p_document uuid, p_as text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tutor uuid := public.safeguarding_form_caller();
  s public.tutor_verification_documents%rowtype;
  v_type text := public.safeguarding_type_for_role(p_as);
  v_case uuid;
  v_row public.tutor_verification_documents%rowtype;
begin
  perform pg_advisory_xact_lock(hashtextextended('safeguarding_form:' || v_tutor::text, 0));
  select * into s from public.tutor_verification_documents x
   where x.id = p_document and x.tutor_id = v_tutor and x.case_id is null and x.status::text <> 'rejected' and x.document_url !~* '^https?://';
  if s.id is null then
    raise exception 'not_found: no such document' using errcode = 'P0002';
  end if;
  if v_type is null or not ((p_as = 'CERTIFIED_IDENTITY_DOCUMENT' and s.document_type::text = 'identity_doc')
                            or (p_as = 'NRSO_CLEARANCE' and s.document_type::text = 'nrso_clearance')
                            or (p_as = 'NCPR_CLEARANCE' and s.document_type::text = 'child_protection_register_clearance')) then
    raise exception 'type_not_allowed: this document cannot be used for that' using errcode = '22023';
  end if;
  if exists (select 1 from public.tutor_verification_documents r
              where r.tutor_id = v_tutor and r.case_id is not null and r.superseded_at is null and r.reused_from_document_id = s.id) then
    raise exception 'duplicate_file: this file is already in use here' using errcode = '23505';
  end if;
  perform public.safeguarding_upload_check(v_tutor, v_type);
  v_case := public.safeguarding_ensure_case(v_tutor);
  insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status, case_id, reused_from_document_id, uploaded_by,
                                                   detected_mime_type, original_filename, sha256_checksum, security_scan_status)
  values (v_tutor, v_type::public.doc_type, s.document_url, 'pending', v_case, s.id, v_tutor, s.detected_mime_type, s.original_filename,
          s.sha256_checksum, s.security_scan_status)
  returning * into v_row;
  return jsonb_build_object('id', v_row.id, 'role', p_as, 'status', v_row.status::text, 'file_name', 'File already on your account',
                            'bytes', v_row.file_bytes, 'uploaded_at', v_row.uploaded_at, 'reused', true);
end;
$$;

-- 5. Authorisation (s30): two ticks and the typed full name, on an APPROVED wording ---------------------------------------------------------
create or replace function public.accept_my_safeguarding_authorisation(p_version integer, p_typed_full_name text, p_confirm_accurate boolean,
                                                                       p_accept_authorisation boolean)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tutor uuid := public.safeguarding_form_caller();
  t public.safeguarding_authorisation_texts%rowtype;
  v_case uuid;
  v_name text := btrim(regexp_replace(coalesce(p_typed_full_name, ''), '\s+', ' ', 'g'));
  v_account text;
  v_policy integer := (public.safeguarding_current_policy()).version;
  v_row public.safeguarding_authorisations%rowtype;
begin
  if not coalesce(p_confirm_accurate, false) or not coalesce(p_accept_authorisation, false) then
    raise exception 'ticks_missing: tick both boxes to accept' using errcode = '22023';
  end if;
  if char_length(v_name) not between 2 and 200 then
    raise exception 'name_missing: type your full name' using errcode = '22023';
  end if;
  select * into t from public.safeguarding_authorisation_texts x where x.version = p_version;
  if t.version is null or t.status <> 'APPROVED'
     or t.version <> (select max(x.version) from public.safeguarding_authorisation_texts x where x.status = 'APPROVED') then
    raise exception 'wording_not_approved: this authorisation wording cannot be accepted' using errcode = '42501';
  end if;
  if v_policy is null then
    raise exception 'no_policy: there is no approved safeguarding policy' using errcode = '55000';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('safeguarding_form:' || v_tutor::text, 0));
  if exists (select 1 from public.safeguarding_authorisations a where a.tutor_id = v_tutor and a.withdrawn_at is null and a.authorisation_version = t.version) then
    raise exception 'already_accepted: you already accepted this authorisation' using errcode = '23505';
  end if;
  v_case := public.safeguarding_ensure_case(v_tutor);
  select pr.full_name into v_account from public.profiles pr where pr.id = v_tutor;
  insert into public.safeguarding_authorisations (tutor_id, case_id, authorisation_version, applicable_purposes, applicable_pathways, accepted_by,
                                                  typed_full_name, typed_name_matches_account, signature_evidence_reference, confirmed_read,
                                                  confirmed_authorise, policy_version)
  values (v_tutor, v_case, t.version, t.purposes, t.pathways, auth.uid(), v_name,
          lower(v_name) = lower(btrim(regexp_replace(coalesce(v_account, ''), '\s+', ' ', 'g'))),
          -- no image and no signature: the evidence is this record (the ticks, the typed name, the version, the time and the account)
          'TICKBOX_AND_TYPED_NAME:v' || t.version || ':' || to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
          true, true, v_policy)
  returning * into v_row;
  return jsonb_build_object('version', v_row.authorisation_version, 'accepted_at', v_row.accepted_at, 'typed_full_name', v_row.typed_full_name,
                            'matches_account', v_row.typed_name_matches_account);
end;
$$;

-- 6. Submission (s31) ----------------------------------------------------------------------------------------------------------------------
create or replace function public.submit_my_safeguarding_information()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tutor uuid := public.safeguarding_form_caller();
  v_missing text[];
  v_case public.safeguarding_cases%rowtype;
  v_status text;
begin
  perform pg_advisory_xact_lock(hashtextextended('safeguarding_form:' || v_tutor::text, 0));
  v_missing := public.safeguarding_missing_for(v_tutor);
  if cardinality(v_missing) > 0 then
    return jsonb_build_object('submitted', false, 'missing', to_jsonb(v_missing));
  end if;
  perform public.safeguarding_ensure_case(v_tutor);
  select * into v_case from public.safeguarding_cases c where c.tutor_id = v_tutor for update;
  v_status := case when exists (select 1 from public.tutor_verification_documents d
                                 where d.tutor_id = v_tutor and d.case_id is not null and d.superseded_at is null and d.status::text <> 'rejected'
                                   and public.safeguarding_document_role(d.document_type::text) = 'SAPS_69I_REPORT')
                   then 'INFORMATION_RECEIVED' else 'AWAITING_FINGERPRINT_REPORT' end;
  -- only the early states move; a case already being prepared or submitted to an authority keeps its state (phases 3 and 4)
  if v_case.current_status in ('NOT_STARTED', 'AWAITING_TUTOR_INFORMATION', 'AWAITING_FINGERPRINT_REPORT', 'INFORMATION_RECEIVED') then
    update public.safeguarding_cases set current_status = v_status where id = v_case.id;
  else
    v_status := v_case.current_status;
  end if;
  update public.tutor_safeguarding_particulars set submitted_at = now(), last_step = 5 where tutor_id = v_tutor;
  -- what an officer asked for is answered by submitting again
  update public.safeguarding_correction_requests
     set status = 'ANSWERED', responded_at = now(), tutor_response = coalesce(tutor_response, 'Changed and submitted again.')
   where tutor_id = v_tutor and direction = 'officer_to_tutor' and status = 'OPEN';
  -- no verification decision is written, and nobody is marked screened (s31)
  return jsonb_build_object('submitted', true, 'status', v_status, 'reference', v_case.internal_case_reference, 'missing', '[]'::jsonb);
end;
$$;

-- 7. Corrections ----------------------------------------------------------------------------------------------------------------------------
create or replace function public.request_my_safeguarding_correction(p_section text, p_message text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tutor uuid := public.safeguarding_form_caller();
  v_case uuid;
  v_id uuid;
begin
  if p_section not in ('personal_information', 'particulars') then
    raise exception 'invalid_field: section' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_message, ''))) not between 3 and 1000 then
    raise exception 'invalid_field: message' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('safeguarding_form:' || v_tutor::text, 0));
  if (select count(*) from public.safeguarding_correction_requests r where r.tutor_id = v_tutor and r.direction = 'tutor_to_officer' and r.status = 'OPEN') >= 3 then
    raise exception 'too_many_requests: you already have 3 open requests' using errcode = '22023';
  end if;
  v_case := public.safeguarding_ensure_case(v_tutor);
  insert into public.safeguarding_correction_requests (tutor_id, case_id, direction, section, message, requested_by)
  values (v_tutor, v_case, 'tutor_to_officer', p_section, btrim(p_message), v_tutor)
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.respond_my_safeguarding_correction(p_request uuid, p_response text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tutor uuid := public.safeguarding_form_caller();
begin
  if char_length(btrim(coalesce(p_response, ''))) not between 1 and 1000 then
    raise exception 'invalid_field: response' using errcode = '22023';
  end if;
  update public.safeguarding_correction_requests
     set status = 'ANSWERED', tutor_response = btrim(p_response), responded_at = now()
   where id = p_request and tutor_id = v_tutor and direction = 'officer_to_tutor' and status = 'OPEN';
  if not found then
    raise exception 'not_found: no open request' using errcode = 'P0002';
  end if;
end;
$$;

-- An officer asks the tutor to correct something (the officer screens come in phase 4). Bell notice only.
create or replace function public.admin_request_safeguarding_correction(p_tutor uuid, p_section text, p_message text, p_document_type text default null)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_case uuid;
  v_id uuid;
begin
  perform public.require_verification_officer();
  if not public.safeguarding_form_open() then
    raise exception 'safeguarding_form_closed: the tutor cannot open the form while it is closed' using errcode = '42501';
  end if;
  if p_section not in ('personal_information', 'particulars', 'documents', 'authorisation') then
    raise exception 'invalid_field: section' using errcode = '22023';
  end if;
  if p_document_type is not null and (p_section <> 'documents' or public.safeguarding_document_role(p_document_type) is null) then
    raise exception 'invalid_field: document_type' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_message, ''))) not between 3 and 1000 then
    raise exception 'invalid_field: message' using errcode = '22023';
  end if;
  select c.id into v_case from public.safeguarding_cases c where c.tutor_id = p_tutor;
  if v_case is null then
    raise exception 'no_case: this tutor has no safeguarding case' using errcode = 'P0002';
  end if;
  insert into public.safeguarding_correction_requests (tutor_id, case_id, direction, section, document_type, message, requested_by)
  values (p_tutor, v_case, 'officer_to_tutor', p_section, p_document_type, btrim(p_message), auth.uid())
  returning id into v_id;
  update public.safeguarding_cases set current_status = 'AWAITING_TUTOR_INFORMATION'
   where id = v_case and current_status in ('INFORMATION_RECEIVED', 'AWAITING_FINGERPRINT_REPORT');
  perform public.tutor_notice(p_tutor, 'safeguarding_correction', 'Please check your safeguarding information',
    'Tutorlage asked you to check part of your safeguarding information. Open Safeguarding verification on your dashboard to see what to change.');
  return v_id;
end;
$$;

create or replace function public.admin_close_safeguarding_correction(p_request uuid, p_note text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.require_verification_officer();
  if p_note is not null and char_length(p_note) > 1000 then
    raise exception 'invalid_field: note' using errcode = '22023';
  end if;
  update public.safeguarding_correction_requests
     set status = 'CLOSED', closed_by = auth.uid(), closed_at = now(), close_note = nullif(btrim(coalesce(p_note, '')), '')
   where id = p_request and status in ('OPEN', 'ANSWERED');
  if not found then
    raise exception 'not_found: no open request' using errcode = 'P0002';
  end if;
end;
$$;

-- 8. Who may call what -----------------------------------------------------------------------------------------------------------------------
do $grants$
declare
  f text;
begin
  foreach f in array array['public.my_safeguarding_form()', 'public.save_my_safeguarding_particulars(jsonb, integer)',
                           'public.reuse_my_document_for_safeguarding(uuid, text)', 'public.accept_my_safeguarding_authorisation(integer, text, boolean, boolean)',
                           'public.submit_my_safeguarding_information()', 'public.request_my_safeguarding_correction(text, text)',
                           'public.respond_my_safeguarding_correction(uuid, text)', 'public.admin_request_safeguarding_correction(uuid, text, text, text)',
                           'public.admin_close_safeguarding_correction(uuid, text)'] loop
    execute format('revoke all on function %s from public, anon, service_role', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['public.safeguarding_upload_check(uuid, text)',
                           'public.safeguarding_record_upload(uuid, text, text, text, text, bigint, text)',
                           'public.safeguarding_remove_upload(uuid, uuid)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end
$grants$;
