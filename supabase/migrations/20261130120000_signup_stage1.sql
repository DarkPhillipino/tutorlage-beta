-- SIGN-UP AUTOMATION, STAGE 1 (CEO, 28 Nov 2026; plan 00, with the Educator's standard of 28 Nov). NOT APPLIED to production.
--   1. A new applicant cannot be approved until the ID is matched to the account: ID number well formed, its birth date and the name the same,
--      checked after the ID file on record was uploaded. A passport, or a name that differs for a good reason: a super admin confirms, with the reason.
--   2. An officer no longer types a tutor's date of birth: it comes from the ID number (a super admin still may, for a passport).
--   3. A credential that sets a level is recorded only on the right document (SACE on the SACE certificate; years of experience on the degree, with
--      the experience letter checked).
--   4. Subjects approved by rule once the safeguarding module and a subject-proving credential are in (SWITCHED OFF).
--   5. The officer's queue order: ready to approve, then complete and clean, then the rest.
-- Apply after 20261130110000. Undo: Drake/programmer/rollbacks/20261130120000_signup_stage1_ROLLBACK.sql. Test: supabase/tests/signup_stage1.sql.

-- ---- 1. identity matched -----------------------------------------------------------------------------------------------------------------
alter table public.tutor_identity_checks add column if not exists confirmed_by uuid;
alter table public.tutor_identity_checks add column if not exists confirmed_reason text check (char_length(confirmed_reason) between 10 and 500);
alter table public.tutor_identity_checks add column if not exists confirmed_at timestamptz;

-- True when the newest accepted ID file has been matched to the account (by the number and name, or confirmed by a super admin), after that file arrived.
create or replace function public.tutor_identity_matched(p_tutor uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  with id_file as (
    select max(d.uploaded_at) as arrived from public.tutor_verification_documents d
     where d.tutor_id = p_tutor and d.document_type::text = 'identity_doc' and d.status::text = 'verified'
  )
  select exists (
    select 1 from public.tutor_identity_checks c, id_file f
     where c.tutor_id = p_tutor and f.arrived is not null
       and ((c.number_ok and c.dob_matches and c.name_result = 'match' and c.checked_at >= f.arrived)
            or (c.confirmed_by is not null and c.confirmed_at >= f.arrived)));
$$;
revoke all on function public.tutor_identity_matched(uuid) from public, anon, authenticated;

create or replace function public.admin_confirm_identity(p_tutor uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_reason text := btrim(coalesce(p_reason, ''));
begin
  if not public.is_active_admin() or not public.admin_role_in(array['super_admin']) then
    raise exception 'Only a super admin can confirm an identity by hand' using errcode = '42501';
  end if;
  if char_length(v_reason) not between 10 and 500 then
    raise exception 'Say why (10 to 500 characters), for example a passport you checked, or a marriage certificate for the new name';
  end if;
  if not exists (select 1 from public.tutor_verification_documents d where d.tutor_id = p_tutor and d.document_type::text = 'identity_doc' and d.status::text = 'verified') then
    raise exception 'Accept the ID or passport file first';
  end if;
  insert into public.tutor_identity_checks (tutor_id, source, checked_by, confirmed_by, confirmed_reason, confirmed_at)
  values (p_tutor, 'typed', auth.uid(), auth.uid(), v_reason, clock_timestamp())
  on conflict (tutor_id) do update set confirmed_by = excluded.confirmed_by, confirmed_reason = excluded.confirmed_reason, confirmed_at = excluded.confirmed_at;
  perform public.log_admin_event('tutor_approved', 'tutor_profiles', p_tutor, jsonb_build_object('kind', 'identity_confirmed_by_hand', 'reason', v_reason));
end;
$$;
revoke all on function public.admin_confirm_identity(uuid, text) from public, anon, service_role;
grant execute on function public.admin_confirm_identity(uuid, text) to authenticated;

create or replace function public.tutor_signup_reasons(p_tutor uuid, p_verified boolean, p_grandfathered boolean)
returns text[]
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_reasons text[] := '{}';
begin
  if coalesce(p_verified, false) or coalesce(p_grandfathered, false) then
    return v_reasons;
  end if;
  if not public.tutor_study_proof_on_file(p_tutor) then
    v_reasons := array_append(v_reasons, 'study_proof_missing');
  elsif not public.tutor_study_proof_on_file(p_tutor, true) then
    v_reasons := array_append(v_reasons, 'study_proof_not_verified');
  end if;
  -- only once the ID file is accepted; before that the list already says the ID is missing or unchecked
  if exists (select 1 from public.tutor_verification_documents d where d.tutor_id = p_tutor and d.document_type::text = 'identity_doc' and d.status::text = 'verified')
     and not public.tutor_identity_matched(p_tutor) then
    v_reasons := array_append(v_reasons, 'identity_not_matched');
  end if;
  return v_reasons;
end;
$$;
revoke all on function public.tutor_signup_reasons(uuid, boolean, boolean) from public, anon, authenticated;

-- ---- 2. no typed date of birth for a tutor ----------------------------------------------------------------------------------------------
do $mig$
declare
  v_def text := pg_get_functiondef('public.admin_set_date_of_birth(uuid, date)'::regprocedure);
  v_old constant text := 'if not public.is_plausible_date_of_birth(p_dob) then';
  v_new constant text := 'if exists (select 1 from public.tutor_profiles t where t.id = p_profile) and not public.admin_role_in(array[''super_admin'']) then
    raise exception ''A tutor''''s date of birth is recorded from the ID number. For a passport, ask a super admin.'' using errcode = ''42501'';
  end if;
  if not public.is_plausible_date_of_birth(p_dob) then';
begin
  if position('recorded from the ID number' in v_def) = 0 then
    if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
      raise exception 'admin_set_date_of_birth is not the expected version: nothing changed';
    end if;
    execute replace(v_def, v_old, v_new);
  end if;
end
$mig$;

-- ---- 3. levels only on the right document -----------------------------------------------------------------------------------------------
create or replace function public.tutor_credential_document_rule()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_type text;
begin
  if new.status::text <> 'verified' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status::text = 'verified' and new.document_id is not distinct from old.document_id and new.credential_code = old.credential_code then
    return new;   -- what was recorded before stays as it is
  end if;
  if new.credential_code not in ('sace_registered_teacher', 'sace_fet_subject_teacher', 'teaching_degree_2y', 'teaching_degree_3y', 'teaching_degree_4y') then
    return new;
  end if;
  select d.document_type::text into v_type from public.tutor_verification_documents d where d.id = new.document_id;
  if new.credential_code like 'sace%' and v_type is distinct from 'sace_certificate' then
    raise exception 'credential_wrong_document: a SACE level is recorded on the SACE certificate itself';
  end if;
  if new.credential_code like 'teaching_degree_%' and coalesce(v_type, '') not in ('teaching_qualification', 'university_transcript') then
    raise exception 'credential_wrong_document: a level for years of experience is recorded on the degree';
  end if;
  if new.credential_code <> 'sace_registered_teacher'
     and not exists (select 1 from public.tutor_verification_documents d where d.tutor_id = new.tutor_id and d.document_type::text = 'proof_of_experience' and d.status::text = 'verified') then
    raise exception 'credential_needs_experience: check and accept the employer''s letter (proof of experience) first';
  end if;
  return new;
end;
$$;
revoke all on function public.tutor_credential_document_rule() from public, anon, authenticated;

drop trigger if exists trg_tutor_credential_document_rule on public.tutor_credentials;
create trigger trg_tutor_credential_document_rule before insert or update on public.tutor_credentials
  for each row execute function public.tutor_credential_document_rule();

-- ---- 4. subjects approved by rule (off) ---------------------------------------------------------------------------------------------------
insert into public.system_settings (setting_key, setting_value, description) values
  ('subjects_by_rule_enabled', 'false'::jsonb,
   'Approve a tutor''s claimed subjects automatically once the safeguarding module and code are done and a verified credential that proves subject competence is on file. OFF until the CEO says. A student''s claimed grades are NOT checked against their phase.')
on conflict (setting_key) do nothing;

create or replace function public.approve_subjects_by_rule(p_tutor uuid)
returns integer
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_cred record;
  v_note text;
  c record;
  n integer := 0;
begin
  if not public.setting_is_on('subjects_by_rule_enabled') or public.profile_is_on_safety_hold(p_tutor)
     or exists (select 1 from public.tutor_profiles t where t.id = p_tutor and t.onboarding_status::text = 'rejected')
     or public.subject_approval_blocker(p_tutor) is not null then
    return 0;
  end if;
  -- the same credential the officer's one-button approval accepts
  select tc.id, tc.credential_code, d.label, doc.document_type::text as doc_type into v_cred
    from public.tutor_credentials tc
    join public.credential_definitions d on d.code = tc.credential_code
    join public.tutor_verification_documents doc on doc.id = tc.document_id and doc.tutor_id = tc.tutor_id
   where tc.tutor_id = p_tutor and tc.status = 'verified' and d.proves_subject_competence and doc.status = 'verified'
     and doc.document_type::text in ('teaching_qualification', 'sace_certificate', 'practicum_letter', 'university_transcript', 'proof_of_experience')
     and (d.recency_years is null or tc.obtained_on is null or tc.obtained_on >= (current_date - make_interval(years => d.recency_years))::date)
   order by tc.verified_at desc nulls last
   limit 1;
  if not found then
    return 0;
  end if;
  v_note := 'Approved by rule on a verified credential: ' || v_cred.label || ' (' || replace(v_cred.doc_type, '_', ' ') || ')';
  for c in
    select s.id from public.tutor_subject_competencies s
     where s.tutor_id = p_tutor and (s.verification_status is null or s.verification_status::text in ('pending', 'under_review'))
     order by s.created_at for update
  loop
    insert into public.tutor_subject_reviews (competency_id, reviewed_by, reviewed_at, review_note, criteria_met)
    values (c.id, null, now(), v_note, '{}')
    on conflict (competency_id) do update set reviewed_by = null, reviewed_at = excluded.reviewed_at, review_note = excluded.review_note, criteria_met = excluded.criteria_met;
    n := n + 1;
  end loop;
  if n > 0 then
    update public.tutor_subject_competencies s set verification_status = 'verified', updated_at = now()
     where s.tutor_id = p_tutor and (s.verification_status is null or s.verification_status::text in ('pending', 'under_review'));
  end if;
  return n;
end;
$$;
revoke all on function public.approve_subjects_by_rule(uuid) from public, anon, authenticated, service_role;

create or replace function public.tutor_subjects_rule_trigger()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.approve_subjects_by_rule(new.tutor_id);
  return null;
exception when others then
  raise warning 'subjects by rule for % failed: %', new.tutor_id, sqlerrm;   -- never stops what the person did; the officer's button still works
  return null;
end;
$$;
revoke all on function public.tutor_subjects_rule_trigger() from public, anon, authenticated;

drop trigger if exists trg_subjects_rule_training on public.tier1_training;
create trigger trg_subjects_rule_training after insert or update on public.tier1_training
  for each row execute function public.tutor_subjects_rule_trigger();
drop trigger if exists trg_subjects_rule_credential on public.tutor_credentials;
create trigger trg_subjects_rule_credential after insert or update on public.tutor_credentials
  for each row when (new.status = 'verified') execute function public.tutor_subjects_rule_trigger();
drop trigger if exists trg_subjects_rule_claim on public.tutor_subject_competencies;
create trigger trg_subjects_rule_claim after insert on public.tutor_subject_competencies
  for each row execute function public.tutor_subjects_rule_trigger();

-- ---- 5. the officer's queue order ---------------------------------------------------------------------------------------------------------
-- Applicants not yet approved or turned down who have sent something. bucket 1: ready, only the Approve button is left. 2: everything
-- required is in and no automatic check failed or flagged: review these next. 3: the rest.
create or replace function public.admin_verification_queue()
returns table (tutor_id uuid, bucket integer, reasons text[], faults integer, completed_at timestamptz, first_upload timestamptz)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  t record;
  v_ready jsonb;
begin
  perform public.require_verification_officer();
  for t in
    select tp.id, o.completed_at, (select min(d.uploaded_at) from public.tutor_verification_documents d where d.tutor_id = tp.id) as first_upload
      from public.tutor_profiles tp join public.tutor_onboarding o on o.tutor_id = tp.id
     where not coalesce(tp.is_verified, false) and tp.onboarding_status::text <> 'rejected'
       and exists (select 1 from public.tutor_verification_documents d where d.tutor_id = tp.id)
     order by o.completed_at nulls last
     limit 500
  loop
    v_ready := public.tutor_readiness(t.id);
    tutor_id := t.id;
    completed_at := t.completed_at;
    first_upload := t.first_upload;
    select coalesce(array_agg(x), '{}') into reasons from jsonb_array_elements_text(v_ready -> 'reasons') x;
    select count(*)::integer into faults from public.tutor_machine_check_rows(t.id) r where r.result in ('fail', 'flag');
    bucket := case when (v_ready ->> 'ready')::boolean then 1 when t.completed_at is not null and faults = 0 then 2 else 3 end;
    return next;
  end loop;
end;
$$;
revoke all on function public.admin_verification_queue() from public, anon, service_role;
grant execute on function public.admin_verification_queue() to authenticated;
