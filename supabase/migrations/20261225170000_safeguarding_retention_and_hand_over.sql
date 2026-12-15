-- SAFEGUARDING: RETENTION RULES PER DOCUMENT CATEGORY, AND WHO MAY HAND SAFEGUARDING DOCUMENTS OVER (14 Dec 2026, PM line 200 (b) and (c)).
--
-- (b) CEO amendment section 5. One rule per category, with a review date, the basis it rests on and a hold. NO PERIOD IS INVENTED:
--     identity documents keep "active tutoring plus 3 years"; police reports follow the same, as the published notice already says for police
--     certificates; register answers, biometrics, application records and organisation papers are "period not yet approved". A safeguarding
--     document whose category has no approved period, or is on hold, is NOT deleted by the daily step: it waits, restricted, for a decision.
--     The line 198 closing rules stay: particulars go at closing; authorisation and outcome go 3 years after closing.
-- (c) Line 198 report: record_hand_over asked only for an active admin, so any admin could list safeguarding documents. Now a hand-over that
--     would include one is refused unless a verification officer or super admin prepares it.
--
-- retention_jobs_enabled is ON in production: this file only ever makes the daily step delete LESS than 20261225150000 does.
-- Additive: one table, new functions, safeguarding_dimensions and safeguarding_delete_records_if_due replaced, two functions patched on their
-- live text (each replacement checked to have matched exactly once).
-- UNDO: remove the added lines from retention_run_tutor_documents(uuid) and record_hand_over; restore safeguarding_dimensions and
-- safeguarding_delete_records_if_due (20261225160000); drop functions safeguarding_document_kept, safeguarding_document_category; drop the table.

-- 1. The rules --------------------------------------------------------------------------------------------------------------------------------
create table if not exists public.safeguarding_retention_rules (
  category text primary key check (category in ('IDENTITY_DOCUMENT', 'POLICE_REPORT', 'REGISTER_RESPONSE', 'BIOMETRIC', 'APPLICATION_RECORD', 'ORGANISATION')),
  label text not null,
  -- null = the period is not yet approved
  keep_years_after_closing integer check (keep_years_after_closing is null or keep_years_after_closing between 1 and 50),
  review_on date not null,
  basis_reference text not null check (char_length(basis_reference) >= 10),
  on_hold boolean not null default false,
  hold_reason text,
  restricted boolean not null default true,
  constraint srr_hold_has_a_reason check (not on_hold or hold_reason is not null)
);
comment on table public.safeguarding_retention_rules is 'How long each category of safeguarding document is kept. Changed by migration only. A null period means none is approved.';
alter table public.safeguarding_retention_rules enable row level security;
revoke all on public.safeguarding_retention_rules from anon, authenticated, service_role;

insert into public.safeguarding_retention_rules (category, label, keep_years_after_closing, review_on, basis_reference) values
  ('IDENTITY_DOCUMENT', 'Identity documents', 3, '2027-12-14', 'Privacy Policy retention table: tutor documents, tutoring plus 3 years'),
  ('POLICE_REPORT', 'Police reports (SAPS 69(i) and police certificates)', 3, '2027-12-14', 'Privacy Policy: as published for police certificates; PM line 200 (b), until the CEO decides otherwise'),
  ('REGISTER_RESPONSE', 'Answers from the national registers and register clearances', null, '2027-03-14', 'Period not yet approved (CEO amendment 14 Dec 2026, section 5)'),
  ('BIOMETRIC', 'Biometric information', null, '2027-03-14', 'Period not yet approved (CEO amendment 14 Dec 2026, section 5). None is collected today'),
  ('APPLICATION_RECORD', 'Register applications and proof of sending', null, '2027-03-14', 'Period not yet approved: no period has been decided for these'),
  ('ORGANISATION', 'Papers about the organisation and its representative', null, '2027-03-14', 'Period not yet approved: no period has been decided for these')
on conflict (category) do nothing;

create or replace function public.safeguarding_document_category(p_type text)
returns text
language sql
immutable
set search_path = public
as $$
  select case
    when p_type in ('identity_doc', 'certified_identity_document') then 'IDENTITY_DOCUMENT'
    when p_type in ('police_clearance', 'saps_69i_report', 'saps_365_certificate', 'huru_criminal_report') then 'POLICE_REPORT'
    when p_type in ('nrso_clearance', 'child_protection_register_clearance', 'authority_response') then 'REGISTER_RESPONSE'
    when p_type in ('government_application', 'signed_application', 'submission_evidence') then 'APPLICATION_RECORD'
    when p_type in ('organisation_letterhead', 'representative_certified_id') then 'ORGANISATION'
  end;
$$;
revoke all on function public.safeguarding_document_category(text) from public, anon, authenticated, service_role;

-- True when the daily step must leave this document: a safeguarding document (it has a case) whose category is on hold or has no approved period.
-- Documents without a case are the older tutor documents and keep the published rule.
create or replace function public.safeguarding_document_kept(p_document uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.tutor_verification_documents d
                  join public.safeguarding_retention_rules r on r.category = public.safeguarding_document_category(d.document_type::text)
                 where d.id = p_document and d.case_id is not null and (r.on_hold or r.keep_years_after_closing is null));
$$;
revoke all on function public.safeguarding_document_kept(uuid) from public, anon, authenticated, service_role;

-- 2. The daily step leaves a kept document, its file and its history ---------------------------------------------------------------------------
do $retention$
declare
  v_def text := replace(pg_get_functiondef('public.retention_run_tutor_documents(uuid)'::regprocedure), E'\r\n', E'\n');
  v_old text;
  v_new text;
  i integer;
  v_pairs text[] := array[
    'select d.tutor_id as id from public.tutor_verification_documents d',
    'select d.tutor_id as id from public.tutor_verification_documents d where not public.safeguarding_document_kept(d.id)',
    E'from storage.objects o where o.bucket_id = ''tutor-documents''\n    ) x where x.id is not null',
    E'from storage.objects o where o.bucket_id = ''tutor-documents''\n        and not exists (select 1 from public.tutor_verification_documents k where k.document_url = o.name and public.safeguarding_document_kept(k.id))\n    ) x where x.id is not null',
    'and split_part(o.name, ''/'', 1) = t.id::text',
    E'and split_part(o.name, ''/'', 1) = t.id::text\n        and not exists (select 1 from public.tutor_verification_documents k where k.document_url = o.name and public.safeguarding_document_kept(k.id))',
    'where d.tutor_id = t.id and d.document_url !~* ''^https?://''',
    'where d.tutor_id = t.id and d.document_url !~* ''^https?://'' and not public.safeguarding_document_kept(d.id)',
    'delete from public.tutor_verification_audits where tutor_id = t.id;',
    'delete from public.tutor_verification_audits a where a.tutor_id = t.id and (a.document_id is null or not public.safeguarding_document_kept(a.document_id));',
    'delete from public.tutor_verification_documents where tutor_id = t.id;',
    'delete from public.tutor_verification_documents d where d.tutor_id = t.id and not public.safeguarding_document_kept(d.id);'
  ];
begin
  if position('safeguarding_document_kept' in v_def) > 0 then
    return;  -- already patched
  end if;
  for i in 1 .. array_length(v_pairs, 1) / 2 loop
    v_old := v_pairs[2 * i - 1];
    v_new := v_pairs[2 * i];
    if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
      raise exception 'safeguarding retention: retention_run_tutor_documents: expected % once, nothing changed', v_old;
    end if;
    v_def := replace(v_def, v_old, v_new);
  end loop;
  execute v_def;
end
$retention$;

-- 3. Authorisation and outcome still go 3 years after closing. A case row stays only while a kept document belongs to it.
create or replace function public.safeguarding_delete_records_if_due(p_tutor uuid)
returns integer
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  n integer;
  n_all integer := 0;
begin
  if not public.safeguarding_records_due(p_tutor) then
    return 0;
  end if;
  if exists (select 1 from public.tutor_verification_documents d where d.tutor_id = p_tutor and d.case_id is not null and not public.safeguarding_document_kept(d.id)) then
    return 0;  -- the files of a case go before the case
  end if;
  delete from public.safeguarding_correction_requests where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  delete from public.tutor_safeguarding_particulars where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  delete from public.safeguarding_consent_events where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  delete from public.safeguarding_consent_withdrawals where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  delete from public.safeguarding_authorisations where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  delete from public.safeguarding_verification_decisions where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  if not exists (select 1 from public.tutor_verification_documents d where d.tutor_id = p_tutor and d.case_id is not null) then
    delete from public.safeguarding_cases where tutor_id = p_tutor;
    get diagnostics n = row_count; n_all := n_all + n;
  end if;
  return n_all;
end;
$$;
revoke all on function public.safeguarding_delete_records_if_due(uuid) from public, anon, authenticated, service_role;

-- 4. The values kept apart now include the two retention ones (amendment section 7) -----------------------------------------------------------
create or replace function public.safeguarding_dimensions(p_tutor uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_state jsonb := public.safeguarding_consent_state(p_tutor);
  v_caps jsonb := public.safeguarding_capabilities_for(p_tutor);
  v_case public.safeguarding_cases%rowtype;
  v_done boolean;
  v_blocked boolean;
begin
  select * into v_case from public.safeguarding_cases c where c.tutor_id = p_tutor;
  v_blocked := coalesce((v_state ->> 'blocks')::boolean, false);
  v_done := coalesce((select bool_and((v_caps -> 'checks_counting' ->> k.check_type)::boolean) from jsonb_array_elements_text(v_caps -> 'required_checks') as k(check_type)), false);
  return jsonb_build_object(
    'consent_status', v_state ->> 'status',
    'screening_status', case when v_done then 'COMPLETED' when v_case.current_status = 'CONFIDENTIAL_REVIEW' then 'UNDER_REVIEW'
                             when v_case.current_status in ('INFORMATION_RECEIVED', 'PREPARING_APPLICATIONS', 'SUBMITTED', 'AWAITING_AUTHORITY',
                                                            'ADDITIONAL_INFORMATION_REQUIRED') then 'IN_PROGRESS' else 'NOT_COMPLETED' end,
    'processing_basis', v_state ->> 'basis',
    'processing_permission', case when v_state ->> 'status' = 'GRANTED' or (v_state ->> 'status' = 'WITHDRAWN' and not v_blocked)
                                  then 'PERMITTED' else 'NOT_PERMITTED' end,
    'teaching_eligibility', case when coalesce((v_caps -> 'capabilities' ->> 'can_teach_minor')::boolean, false) then 'ELIGIBLE'
                                 when v_blocked or v_caps ->> 'state' in ('E', 'F') then 'RESTRICTED' else 'NOT_ELIGIBLE' end,
    'application_status', coalesce(v_case.current_status, 'NONE'),
    'retention_permission', case when public.retention_person_blocked(p_tutor) then 'ON_HOLD'
                                 when exists (select 1 from public.tutor_verification_documents d where d.tutor_id = p_tutor and public.safeguarding_document_kept(d.id))
                                      then 'PERIOD_NOT_APPROVED'
                                 else 'KEEP_UNDER_RULE' end,
    'retention_review', case when exists (select 1 from public.tutor_verification_documents d
                                           join public.safeguarding_retention_rules r on r.category = public.safeguarding_document_category(d.document_type::text)
                                          where d.tutor_id = p_tutor and d.case_id is not null and r.review_on <= current_date) then 'DUE' else 'NOT_DUE' end);
end;
$$;
revoke all on function public.safeguarding_dimensions(uuid) from public, anon, authenticated, service_role;

-- 5. A hand-over that would include a safeguarding document is for the two document roles only (PM line 200 (c)) -----------------------------
do $handover$
declare
  v_sig regprocedure := 'public.record_hand_over(uuid, text, text, text, text, text, text, text, text, text, text, text, text[])'::regprocedure;
  v_def text := replace(pg_get_functiondef(v_sig), E'\r\n', E'\n');
  v_old text := E'  select format(''%s %s <%s>'', a.first_name, a.surname, a.email) into v_label from public.admin_profiles a where a.id = v_admin;\n';
  v_new text := E'  -- SAFEGUARDING (PM line 200 (c)): a safeguarding document (it has a case) is for the two document roles only. Refused whole, so no\n'
    || E'  -- bundle goes out looking complete while something was left out.\n'
    || E'  if not public.admin_role_in(array[''super_admin'', ''verification_officer'']) and exists (select 1 from public.tutor_verification_documents d\n'
    || E'       where d.tutor_id = p_subject and d.case_id is not null\n'
    || E'         and ((d.document_type = ''identity_doc'' and ''identity'' = any (p_scope)) or (d.document_type <> ''identity_doc'' and ''other_documents'' = any (p_scope)))) then\n'
    || E'    raise exception ''These include safeguarding documents. A verification officer or super admin must prepare this hand-over.'' using errcode = ''42501'';\n'
    || E'  end if;\n\n';
begin
  if position('safeguarding document' in v_def) > 0 then
    return;  -- already patched
  end if;
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'safeguarding hand-over: the expected line was not found once';
  end if;
  execute replace(v_def, v_old, v_new || v_old);
end
$handover$;
