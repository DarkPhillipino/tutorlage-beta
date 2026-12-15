-- SAFEGUARDING PHASE 3: ORGANISATION APPLICATIONS (14 Dec 2026, PM line 200 (d); plan section 5.3 row 3; change order sections 10, 16, 39-61;
-- CEO consent amendment section 6). Staff prepare and send the applications BY HAND; this file keeps the facts and checks every step.
-- NOTHING IS SENT by the database or the app: there is no email, no job and no call to any outside service here.
-- Holds: the official forms registry (Form 29 is NOT OBTAINED, so no NCPR application can be PREPARED); the organisation's details in two
--   parts (business profile; restricted representative record); one application per register and tutor with a server-checked lifecycle; an
--   event trail; follow-up tasks when consent is withdrawn after something was sent; files staff add to a case.
-- Who: prepare = verification officer, screening representative, super admin. decide = verification officer, safeguarding reviewer, super
--   admin. organisation record = screening representative, compliance administrator, super admin. Support and finance: the business profile only.
-- Changes to other objects: safeguarding_decision_guard also accepts a safeguarding reviewer; the two restrictive storage policies on
--   safeguarding files let the screening roles read and add official files (and remove one whose record failed); safeguarding_clear_closed_tutor stops unsent applications;
--   safeguarding_delete_records_if_due keeps a case while a sent application rests on it; the duplicate-file alert leaves official case files out.
-- UNDO: drop the trigger safeguarding_withdrawal_applications, the functions and tables below and the bucket 'safeguarding-organisation';
--   drop the three "official files" policies; restore the three restrictive policies (read, add, remove; 20261225110000), safeguarding_decision_guard (20261224110000), safeguarding_clear_closed_tutor (20261225150000)
--   and safeguarding_delete_records_if_due (20261225170000), and the trigger trg_tutor_document_duplicate_alert (20261130130000).

-- 1. Who may do what --------------------------------------------------------------------------------------------------------------------------
create or replace function public.safeguarding_staff_role()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select a.admin_role::text from public.admin_profiles a where a.id = auth.uid() and a.is_active;
$$;
revoke all on function public.safeguarding_staff_role() from public, anon, authenticated, service_role;

create or replace function public.safeguarding_staff_can(p_what text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(public.safeguarding_staff_role() = any (case p_what
    when 'read' then array['super_admin', 'verification_officer', 'safeguarding_reviewer', 'screening_representative']
    when 'prepare' then array['super_admin', 'verification_officer', 'screening_representative']
    when 'decide' then array['super_admin', 'verification_officer', 'safeguarding_reviewer']
    when 'organisation' then array['super_admin', 'screening_representative', 'compliance_administrator']
    when 'profile' then array['super_admin', 'verification_officer', 'safeguarding_reviewer', 'screening_representative',
                              'compliance_administrator', 'support_agent', 'finance_manager']
  end), false);
$$;
revoke all on function public.safeguarding_staff_can(text) from public;
grant execute on function public.safeguarding_staff_can(text) to anon, authenticated, service_role;

create or replace function public.safeguarding_require(p_what text)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.safeguarding_staff_can(p_what) then
    raise exception 'not_allowed: your staff role does not do this' using errcode = '42501';
  end if;
end;
$$;
revoke all on function public.safeguarding_require(text) from public, anon, authenticated, service_role;

-- 2. The official forms and instructions (change order s10). Changed by migration only: no screen can turn a form into "obtained". -------------
create table if not exists public.safeguarding_resources (
  code text primary key check (code ~ '^[A-Z0-9_]{3,60}$'),
  department text not null,
  form_type text not null,
  form_number text,
  official_url text,
  instructions_url text,
  reviewed_on date,
  version_identifier text,
  submission_instructions text,
  status text not null check (status in ('OBTAINED', 'NOT_OBTAINED', 'GUIDANCE', 'UNCONFIRMED')),
  notes text
);
alter table public.safeguarding_resources enable row level security;
revoke all on public.safeguarding_resources from anon, authenticated, service_role;

insert into public.safeguarding_resources (code, department, form_type, form_number, official_url, instructions_url, reviewed_on, version_identifier, submission_instructions, status, notes) values
  ('NRSO_FORM_8_J739', 'Department of Justice and Constitutional Development', 'Application for a certificate about another person (National Register for Sex Offenders)', 'Form 8 (J739), Regulation 17(2)',
   'https://www.justice.gov.za/forms/other/NRSO-J739_form08-Reg17-2.pdf', 'https://www.justice.gov.za/forms/form_nrso.html', '2026-12-11', 'J739',
   'Send the originals by hand or by courier, as the DoJ forms page states. A fingerprint report of the person must be attached. Do not email it until a channel is confirmed. Enquiries: nrso@justice.gov.za', 'OBTAINED', null),
  ('NCPR_FORM_29', 'Department of Social Development', 'Enquiry by an organisation about another person (National Child Protection Register, Part B)', 'Form 29, Regulation 44',
   null, 'https://www.justice.gov.za/vg/children.html', '2026-12-11', null,
   'The Department of Justice page says the employer completes Form 29, obtains it from the Department of Social Development and sends it to CPRenquiries@dsd.gov.za. Registrar: 012 312 7554.', 'NOT_OBTAINED',
   'No authentic copy is held. It is never recreated from memory.'),
  ('NRSO_FORM_7_J738', 'Department of Justice and Constitutional Development', 'Application by a person about their own particulars', 'Form 7 (J738)',
   null, 'https://www.justice.gov.za/forms/form_nrso.html', null, null, null, 'NOT_OBTAINED', 'Its pathway is not approved.'),
  ('NCPR_FORM_30', 'Department of Social Development', 'Enquiry by a person about their own name', 'Form 30', null, null, null, null, null, 'NOT_OBTAINED', 'Its pathway is not approved.'),
  ('NRSO_FORM_8A_J958', 'Department of Justice and Constitutional Development', 'Application in exceptional circumstances', 'Form 8A (J958)',
   'https://www.justice.gov.za/forms/other/NRSO-J958-form08A-Reg18A-1.pdf', 'https://www.justice.gov.za/forms/form_nrso.html', '2026-12-11', 'J958', null, 'OBTAINED', 'Recorded only. There is no screen for this pathway.'),
  ('NRSO_PORTAL', 'Department of Justice and Constitutional Development', 'Online application portal', null,
   'https://dojonline.justice.gov.za/NRSOApplication', null, '2026-12-11', null, null, 'UNCONFIRMED', 'Only a loading screen could be seen. Do not rely on it.')
on conflict (code) do nothing;

-- 3. The organisation (change order s39-41), in two parts. No identity number is stored anywhere. --------------------------------------------
create table if not exists public.safeguarding_organisation (
  id boolean primary key default true check (id),
  legal_name text, trading_name text, registration_number text, physical_address text, postal_address text, telephone text,
  correspondence_email text, screening_mailbox text,
  updated_by uuid, updated_at timestamptz
);
create table if not exists public.safeguarding_organisation_compliance (
  id boolean primary key default true check (id),
  representative_title text, representative_name text, representative_designation text, representative_cell text,
  representative_identity_type text check (representative_identity_type in ('SA_ID', 'PASSPORT')),
  certified_id_path text, certified_id_filename text, certified_id_added_at timestamptz,
  letterhead_path text, letterhead_filename text, letterhead_added_at timestamptz,
  updated_by uuid, updated_at timestamptz
);
alter table public.safeguarding_organisation enable row level security;
alter table public.safeguarding_organisation_compliance enable row level security;
revoke all on public.safeguarding_organisation, public.safeguarding_organisation_compliance from anon, authenticated, service_role;
insert into public.safeguarding_organisation (id) values (true) on conflict (id) do nothing;
insert into public.safeguarding_organisation_compliance (id) values (true) on conflict (id) do nothing;

-- 4. Applications, their trail and the follow-ups -----------------------------------------------------------------------------------------
create table if not exists public.safeguarding_applications (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.safeguarding_cases(id) on delete restrict,
  tutor_id uuid not null references public.tutor_profiles(id) on delete restrict,
  register text not null check (register in ('NRSO', 'NCPR')),
  pathway_type text not null,
  form_code text not null references public.safeguarding_resources(code),
  applicant_type text not null default 'ORGANISATION' check (applicant_type in ('ORGANISATION', 'INDIVIDUAL')),
  -- the states before preparation are worked out when read (safeguarding_application_status), so NOT_STARTED is the stored one
  status text not null default 'NOT_STARTED' check (status in ('NOT_STARTED', 'PREPARED', 'AWAITING_SIGNATURE', 'READY_FOR_SUBMISSION', 'SUBMITTED',
    'AWAITING_AUTHORITY', 'ADDITIONAL_INFORMATION_REQUIRED', 'RESPONSE_RECEIVED', 'UNDER_VERIFICATION', 'VERIFIED', 'CONFIDENTIAL_REVIEW', 'REJECTED', 'WITHDRAWN')),
  stopped_reason text,
  representative_name text, representative_designation text,
  prepared_at timestamptz, prepared_by uuid,
  signed_on date, signed_by_name text,
  submitted_on date, submitted_by uuid, submission_channel text, submission_destination text, submission_evidence text, authority_reference text,
  response_received_on date, response_authority text, response_channel text,
  -- document ids carry no key on purpose (the daily deletion job accepts no new key onto tutor_verification_documents)
  response_document_id uuid,
  authenticity_check text, decided_by uuid, decided_at timestamptz,
  after_withdrawal boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
-- one application in hand per register and tutor
create unique index if not exists safeguarding_applications_one_live on public.safeguarding_applications (tutor_id, register)
  where status not in ('VERIFIED', 'REJECTED', 'WITHDRAWN');
create index if not exists safeguarding_applications_case_idx on public.safeguarding_applications (case_id);

create table if not exists public.safeguarding_application_events (
  id bigint generated always as identity primary key,
  application_id uuid references public.safeguarding_applications(id) on delete cascade,
  at timestamptz not null default now(),
  actor uuid,
  actor_role text,
  action text not null,
  from_status text,
  to_status text,
  note text
);
create index if not exists safeguarding_application_events_app_idx on public.safeguarding_application_events (application_id);

create table if not exists public.safeguarding_followups (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.safeguarding_applications(id) on delete cascade,
  reason text not null check (reason in ('CONSENT_WITHDRAWN', 'ACCOUNT_CLOSED')),
  opened_at timestamptz not null default now(),
  closed_at timestamptz,
  closed_by uuid,
  close_note text
);
create unique index if not exists safeguarding_followups_one_open on public.safeguarding_followups (application_id) where closed_at is null;

alter table public.safeguarding_applications enable row level security;
alter table public.safeguarding_application_events enable row level security;
alter table public.safeguarding_followups enable row level security;
revoke all on public.safeguarding_applications, public.safeguarding_application_events, public.safeguarding_followups from anon, authenticated, service_role;

do $keys$
begin
  if not exists (select 1 from pg_constraint where conname = 'safeguarding_decision_application_fk') then
    alter table public.safeguarding_verification_decisions add constraint safeguarding_decision_application_fk
      foreign key (application_id) references public.safeguarding_applications(id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'tvd_application_fk') then
    alter table public.tutor_verification_documents add constraint tvd_application_fk
      foreign key (application_id) references public.safeguarding_applications(id) on delete restrict;
  end if;
end
$keys$;

-- 5. Where an application stands -------------------------------------------------------------------------------------------------------------
create or replace function public.safeguarding_application_status(p_application uuid)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  a public.safeguarding_applications%rowtype;
  v_missing text[];
  v_sent timestamptz;
begin
  select * into a from public.safeguarding_applications x where x.id = p_application;
  if a.id is null or a.status <> 'NOT_STARTED' then
    return a.status;
  end if;
  if public.safeguarding_pathway_status(a.pathway_type) <> 'APPROVED' then
    return 'AWAITING_PATHWAY_APPROVAL';
  end if;
  v_missing := public.safeguarding_missing_for(a.tutor_id);
  select c.submitted_at into v_sent from public.safeguarding_cases c where c.id = a.case_id;
  if v_sent is null or exists (select 1 from unnest(v_missing) m where m <> 'certified_identity_document') then
    return 'AWAITING_TUTOR_INFORMATION';
  end if;
  if 'certified_identity_document' = any (v_missing)
     or (a.register = 'NRSO' and not exists (select 1 from public.tutor_verification_documents d
           where d.tutor_id = a.tutor_id and d.case_id is not null and d.superseded_at is null and d.status::text <> 'rejected'
             and d.document_type::text = 'saps_69i_report')) then
    return 'AWAITING_DOCUMENTS';
  end if;
  return 'READY_FOR_PREPARATION';
end;
$$;
revoke all on function public.safeguarding_application_status(uuid) from public, anon, authenticated, service_role;

-- What the organisation still has to fill in before an application for this register can be prepared
create or replace function public.safeguarding_organisation_missing(p_register text)
returns text[]
language sql
stable
security definer
set search_path = public
as $$
  select array_remove(array[
    case when nullif(btrim(coalesce(o.legal_name, '')), '') is null then 'legal_name' end,
    case when nullif(btrim(coalesce(o.physical_address, '')), '') is null then 'physical_address' end,
    case when nullif(btrim(coalesce(o.postal_address, '')), '') is null then 'postal_address' end,
    case when nullif(btrim(coalesce(o.telephone, '')), '') is null then 'telephone' end,
    case when nullif(btrim(coalesce(o.correspondence_email, '')), '') is null then 'correspondence_email' end,
    case when nullif(btrim(coalesce(c.representative_name, '')), '') is null then 'representative_name' end,
    case when nullif(btrim(coalesce(c.representative_designation, '')), '') is null then 'representative_designation' end,
    case when p_register = 'NCPR' and nullif(btrim(coalesce(o.screening_mailbox, '')), '') is null then 'screening_mailbox' end,
    case when p_register = 'NCPR' and c.letterhead_path is null then 'letterhead' end,
    case when p_register = 'NCPR' and c.certified_id_path is null then 'certified_id' end], null)
  from public.safeguarding_organisation o cross join public.safeguarding_organisation_compliance c;
$$;
revoke all on function public.safeguarding_organisation_missing(text) from public, anon, authenticated, service_role;

create or replace function public.safeguarding_app_event(p_application uuid, p_action text, p_from text, p_to text, p_note text)
returns void
language sql
volatile
security definer
set search_path = public
as $$
  insert into public.safeguarding_application_events (application_id, actor, actor_role, action, from_status, to_status, note)
  values (p_application, auth.uid(), public.safeguarding_staff_role(), p_action, p_from, p_to, nullif(btrim(coalesce(p_note, '')), ''));
$$;
revoke all on function public.safeguarding_app_event(uuid, text, text, text, text) from public, anon, authenticated, service_role;

-- The case status follows its applications. While consent is withdrawn without a basis it is left alone where it would claim progress.
create or replace function public.safeguarding_case_refresh(p_case uuid)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_case public.safeguarding_cases%rowtype;
  v_statuses text[];
  v_new text;
begin
  select * into v_case from public.safeguarding_cases c where c.id = p_case for update;
  if v_case.id is null or v_case.current_status = 'CLOSED' then
    return;
  end if;
  -- the newest application of each register
  select coalesce(array_agg(x.status), '{}') into v_statuses from (
    select distinct on (a.register) a.register, a.status from public.safeguarding_applications a where a.case_id = p_case
     order by a.register, a.created_at desc, a.id) x;
  v_new := case
    when 'CONFIDENTIAL_REVIEW' = any (v_statuses)
      -- a finding against the person keeps the case in confidential review until a later decision replaces it
      or exists (select 1 from (select distinct on (d.check_type) d.decision from public.safeguarding_verification_decisions d
                                 where d.case_id = p_case and d.check_type in ('NRSO', 'NCPR') order by d.check_type, d.seq desc) l
                  where l.decision in ('RESTRICTED', 'INELIGIBLE')) then 'CONFIDENTIAL_REVIEW'
    when cardinality(v_statuses) = 2 and v_statuses <@ array['VERIFIED'] then 'COMPLETED'
    when 'ADDITIONAL_INFORMATION_REQUIRED' = any (v_statuses) then 'ADDITIONAL_INFORMATION_REQUIRED'
    when v_statuses && array['AWAITING_AUTHORITY', 'RESPONSE_RECEIVED', 'UNDER_VERIFICATION'] then 'AWAITING_AUTHORITY'
    when 'SUBMITTED' = any (v_statuses) then 'SUBMITTED'
    when v_statuses && array['PREPARED', 'AWAITING_SIGNATURE', 'READY_FOR_SUBMISSION'] then 'PREPARING_APPLICATIONS'
    when v_case.current_status in ('PREPARING_APPLICATIONS', 'SUBMITTED', 'AWAITING_AUTHORITY', 'ADDITIONAL_INFORMATION_REQUIRED', 'CONFIDENTIAL_REVIEW', 'COMPLETED')
      then case when v_case.submitted_at is null then 'AWAITING_TUTOR_INFORMATION' else 'INFORMATION_RECEIVED' end
    else v_case.current_status end;
  if v_new is distinct from v_case.current_status
     and not (v_new in ('PREPARING_APPLICATIONS', 'SUBMITTED', 'AWAITING_AUTHORITY') and public.safeguarding_consent_blocks(v_case.tutor_id)) then
    update public.safeguarding_cases set current_status = v_new, completed_at = case when v_new = 'COMPLETED' then now() else null end
     where id = p_case;
  end if;
end;
$$;
revoke all on function public.safeguarding_case_refresh(uuid) from public, anon, authenticated, service_role;

-- Stop what was not sent; open a follow-up for what was. Used when consent is withdrawn and when an account closes.
create or replace function public.safeguarding_stop_applications(p_tutor uuid, p_reason text)
returns integer
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  a record;
  n integer := 0;
begin
  for a in select x.* from public.safeguarding_applications x where x.tutor_id = p_tutor for update loop
    if a.status in ('NOT_STARTED', 'PREPARED', 'AWAITING_SIGNATURE', 'READY_FOR_SUBMISSION') then
      update public.safeguarding_applications set status = 'WITHDRAWN', stopped_reason = p_reason, updated_at = now() where id = a.id;
      perform public.safeguarding_app_event(a.id, 'STOPPED', a.status, 'WITHDRAWN', p_reason);
      n := n + 1;
    elsif a.status in ('SUBMITTED', 'AWAITING_AUTHORITY', 'ADDITIONAL_INFORMATION_REQUIRED', 'RESPONSE_RECEIVED', 'UNDER_VERIFICATION') then
      -- already with the authority: its status is NOT changed, and nothing claims it was cancelled
      insert into public.safeguarding_followups (application_id, reason) values (a.id, p_reason) on conflict do nothing;
      update public.safeguarding_applications set after_withdrawal = true, updated_at = now() where id = a.id;
      perform public.safeguarding_app_event(a.id, 'FOLLOW_UP_OPENED', a.status, a.status, p_reason);
    end if;
  end loop;
  return n;
end;
$$;
revoke all on function public.safeguarding_stop_applications(uuid, text) from public, anon, authenticated, service_role;

create or replace function public.safeguarding_withdrawal_stops_applications()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.safeguarding_stop_applications(new.tutor_id, 'CONSENT_WITHDRAWN');
  return null;
end;
$$;
revoke all on function public.safeguarding_withdrawal_stops_applications() from public, anon, authenticated, service_role;
drop trigger if exists safeguarding_withdrawal_applications on public.safeguarding_consent_withdrawals;
create trigger safeguarding_withdrawal_applications after insert on public.safeguarding_consent_withdrawals
  for each row execute function public.safeguarding_withdrawal_stops_applications();

-- 6. What staff read --------------------------------------------------------------------------------------------------------------------------
create or replace function public.admin_safeguarding_applications()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.safeguarding_require('read');
  return jsonb_build_object(
    'can', jsonb_build_object('prepare', public.safeguarding_staff_can('prepare'), 'decide', public.safeguarding_staff_can('decide'),
                              'organisation', public.safeguarding_staff_can('organisation')),
    'pathways', (select coalesce(jsonb_agg(jsonb_build_object('pathway', p.pathway_type, 'register', p.register, 'status', p.status,
                          'form_code', r.code, 'form_number', r.form_number, 'form_status', r.status) order by p.register), '[]'::jsonb)
                   from public.safeguarding_pathways p join public.safeguarding_resources r on r.code = p.form_registry_code
                  where p.policy_version_id = (public.safeguarding_current_policy()).id
                    and p.pathway_type in ('NRSO_FORM_8_ORGANISATION', 'NCPR_FORM_29_ORGANISATION')),
    'cases', (select coalesce(jsonb_agg(x.j order by x.ref), '[]'::jsonb) from (
        select c.internal_case_reference as ref, jsonb_build_object(
          'tutor_id', c.tutor_id, 'name', (select pr.full_name from public.profiles pr where pr.id = c.tutor_id), 'reference', c.internal_case_reference,
          'case_status', c.current_status, 'submitted_at', c.submitted_at, 'consent_blocks', public.safeguarding_consent_blocks(c.tutor_id),
          'missing', to_jsonb(public.safeguarding_missing_for(c.tutor_id)),
          'applications', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'register', a.register, 'pathway', a.pathway_type,
                              'status', public.safeguarding_application_status(a.id), 'updated_at', a.updated_at,
                              'follow_up', exists (select 1 from public.safeguarding_followups f where f.application_id = a.id and f.closed_at is null))
                              order by a.created_at), '[]'::jsonb) from public.safeguarding_applications a where a.case_id = c.id)) as j
          from public.safeguarding_cases c
         where c.submitted_at is not null or exists (select 1 from public.safeguarding_applications a where a.case_id = c.id)) x));
end;
$$;

create or replace function public.admin_safeguarding_application(p_application uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  a public.safeguarding_applications%rowtype;
  v_today date := (now() at time zone 'Africa/Johannesburg')::date;
begin
  perform public.safeguarding_require('read');
  select * into a from public.safeguarding_applications x where x.id = p_application;
  if a.id is null then
    raise exception 'not_found: no such application' using errcode = 'P0002';
  end if;
  return jsonb_build_object(
    'can', jsonb_build_object('prepare', public.safeguarding_staff_can('prepare'), 'decide', public.safeguarding_staff_can('decide')),
    'application', to_jsonb(a) || jsonb_build_object('status', public.safeguarding_application_status(a.id)),
    'reference', (select c.internal_case_reference from public.safeguarding_cases c where c.id = a.case_id),
    'consent_blocks', public.safeguarding_consent_blocks(a.tutor_id),
    'pathway_status', public.safeguarding_pathway_status(a.pathway_type),
    'form', (select to_jsonb(r) from public.safeguarding_resources r where r.code = a.form_code),
    'organisation_missing', to_jsonb(public.safeguarding_organisation_missing(a.register)),
    'organisation', (select jsonb_build_object('legal_name', o.legal_name, 'trading_name', o.trading_name, 'registration_number', o.registration_number,
                        'physical_address', o.physical_address, 'postal_address', o.postal_address, 'telephone', o.telephone,
                        'correspondence_email', o.correspondence_email, 'screening_mailbox', o.screening_mailbox,
                        'representative_title', c.representative_title, 'representative_name', c.representative_name,
                        'representative_designation', c.representative_designation, 'representative_cell', c.representative_cell,
                        'representative_identity_type', c.representative_identity_type)
                       from public.safeguarding_organisation o cross join public.safeguarding_organisation_compliance c),
    'person', (select jsonb_build_object('full_name', pr.full_name, 'date_of_birth', pr.date_of_birth,
                  'age', case when pr.date_of_birth is null then null else extract(year from age(v_today, pr.date_of_birth))::int end,
                  'title', p.title, 'other_surnames', coalesce(to_jsonb(p.other_surnames), '[]'::jsonb), 'aliases', coalesce(to_jsonb(p.aliases), '[]'::jsonb),
                  'occupation', p.occupation, 'drivers_licence_number', p.drivers_licence_number, 'no_drivers_licence', p.no_drivers_licence,
                  'cell_number', p.cell_number, 'telephone_number', p.telephone_number, 'residential_address', p.residential_address,
                  'postal_address', p.postal_address, 'postal_same_as_residential', p.postal_same_as_residential)
                 from public.profiles pr left join public.tutor_safeguarding_particulars p on p.tutor_id = pr.id where pr.id = a.tutor_id),
    'documents', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'type', d.document_type, 'filename', d.original_filename, 'path', d.document_url,
                      'added_at', d.uploaded_at, 'application_id', d.application_id) order by d.uploaded_at, d.id), '[]'::jsonb)
                    from public.tutor_verification_documents d
                   where d.tutor_id = a.tutor_id and d.case_id = a.case_id and d.superseded_at is null),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('at', e.at, 'action', e.action, 'from', e.from_status, 'to', e.to_status, 'note', e.note,
                    'by', (select btrim(format('%s %s', ad.first_name, ad.surname)) from public.admin_profiles ad where ad.id = e.actor)) order by e.id), '[]'::jsonb)
                 from public.safeguarding_application_events e where e.application_id = a.id),
    'follow_up', (select to_jsonb(f) from public.safeguarding_followups f where f.application_id = a.id order by f.opened_at desc limit 1));
end;
$$;

-- 7. What staff do ----------------------------------------------------------------------------------------------------------------------------
create or replace function public.admin_start_safeguarding_application(p_tutor uuid, p_pathway text)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_case uuid;
  v_path record;
  v_id uuid;
begin
  perform public.safeguarding_require('prepare');
  if p_pathway not in ('NRSO_FORM_8_ORGANISATION', 'NCPR_FORM_29_ORGANISATION') then
    raise exception 'no_screen: there is no screen for this pathway' using errcode = '22023';
  end if;
  select p.pathway_type, p.register, p.status, p.form_registry_code into v_path from public.safeguarding_pathways p
   where p.policy_version_id = (public.safeguarding_current_policy()).id and p.pathway_type = p_pathway;
  if v_path.status is distinct from 'APPROVED' then
    raise exception 'pathway_not_approved: this pathway is not approved, so it cannot be used' using errcode = '42501';
  end if;
  if public.safeguarding_consent_blocks(p_tutor) then
    raise exception 'consent_withdrawn: this tutor withdrew consent, so no application can be prepared' using errcode = '42501';
  end if;
  select c.id into v_case from public.safeguarding_cases c where c.tutor_id = p_tutor for update;
  if v_case is null then
    raise exception 'no_case: this tutor has no safeguarding case' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.safeguarding_applications a where a.tutor_id = p_tutor and a.register = v_path.register
              and a.status not in ('VERIFIED', 'REJECTED', 'WITHDRAWN')) then
    raise exception 'already_open: there is already an application for this register' using errcode = '23505';
  end if;
  insert into public.safeguarding_applications (case_id, tutor_id, register, pathway_type, form_code)
  values (v_case, p_tutor, v_path.register, v_path.pathway_type, v_path.form_registry_code) returning id into v_id;
  perform public.safeguarding_app_event(v_id, 'STARTED', null, 'NOT_STARTED', null);
  return v_id;
end;
$$;

-- a text field from the screen: trimmed, and between 1 and p_max characters when required
create or replace function public.safeguarding_field(p_data jsonb, p_key text, p_required boolean default true, p_max integer default 500)
returns text
language plpgsql
immutable
set search_path = public
as $$
declare
  v text := nullif(btrim(coalesce(p_data ->> p_key, '')), '');
begin
  if v is null and p_required then
    raise exception 'invalid_field: %', p_key using errcode = '22023';
  end if;
  if char_length(v) > p_max then
    raise exception 'invalid_field: %', p_key using errcode = '22023';
  end if;
  return v;
end;
$$;
revoke all on function public.safeguarding_field(jsonb, text, boolean, integer) from public, anon, authenticated, service_role;

-- a date from the screen: a real date, not after today
create or replace function public.safeguarding_date_field(p_data jsonb, p_key text)
returns date
language plpgsql
stable
set search_path = public
as $$
declare
  v date;
begin
  if coalesce(p_data ->> p_key, '') !~ '^\d{4}-\d{2}-\d{2}$' then
    raise exception 'invalid_field: %', p_key using errcode = '22023';
  end if;
  begin
    v := (p_data ->> p_key)::date;
  exception when others then
    raise exception 'invalid_field: %', p_key using errcode = '22023';
  end;
  if v > (now() at time zone 'Africa/Johannesburg')::date then
    raise exception 'invalid_field: % is in the future', p_key using errcode = '22023';
  end if;
  return v;
end;
$$;
revoke all on function public.safeguarding_date_field(jsonb, text) from public, anon, authenticated, service_role;

-- a file named by the screen: added to THIS application, of the expected type
create or replace function public.safeguarding_document_field(p_data jsonb, p_key text, p_application uuid, p_type text, p_required boolean)
returns uuid
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v uuid;
begin
  if nullif(p_data ->> p_key, '') is null then
    if p_required then
      raise exception 'invalid_field: % (add the file)', p_key using errcode = '22023';
    end if;
    return null;
  end if;
  select d.id into v from public.tutor_verification_documents d
   where d.id::text = p_data ->> p_key and d.application_id = p_application and d.document_type::text = p_type;
  if v is null then
    raise exception 'invalid_field: % is not a file of this application', p_key using errcode = '22023';
  end if;
  return v;
end;
$$;
revoke all on function public.safeguarding_document_field(jsonb, text, uuid, text, boolean) from public, anon, authenticated, service_role;

-- One door for every step, so the order is checked in one place (change order s49). Never an email, never a claim the authority did not make.
create or replace function public.admin_safeguarding_application_step(p_application uuid, p_step text, p_data jsonb default '{}'::jsonb)
returns text
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  a public.safeguarding_applications%rowtype;
  d jsonb := coalesce(p_data, '{}'::jsonb);
  v_from text;
  v_to text;
  v_allowed text[];
  v_note text;
  v_outcome text;
  v_reason text;
  v_evidence text;
  v_doc uuid;
  v_date date;
  v_missing text[];
  v_version integer := (public.safeguarding_current_policy()).version;
begin
  if p_step in ('prepare', 'send_for_signature', 'record_signature', 'record_submission', 'record_acknowledgement', 'record_information_request', 'withdraw', 'record_authority_cancelled') then
    perform public.safeguarding_require('prepare');
  elsif p_step in ('start_verification', 'decide') then
    perform public.safeguarding_require('decide');
  elsif p_step = 'record_response' then
    if not (public.safeguarding_staff_can('prepare') or public.safeguarding_staff_can('decide')) then
      perform public.safeguarding_require('prepare');
    end if;
  else
    raise exception 'unknown_step' using errcode = '22023';
  end if;

  select * into a from public.safeguarding_applications x where x.id = p_application for update;
  if a.id is null then
    raise exception 'not_found: no such application' using errcode = 'P0002';
  end if;
  v_from := public.safeguarding_application_status(a.id);

  v_allowed := case p_step
    when 'prepare' then array['READY_FOR_PREPARATION']
    when 'send_for_signature' then array['PREPARED']
    when 'record_signature' then array['PREPARED', 'AWAITING_SIGNATURE']
    when 'record_submission' then array['READY_FOR_SUBMISSION', 'ADDITIONAL_INFORMATION_REQUIRED']
    when 'record_acknowledgement' then array['SUBMITTED']
    when 'record_information_request' then array['SUBMITTED', 'AWAITING_AUTHORITY', 'UNDER_VERIFICATION']
    when 'record_response' then array['SUBMITTED', 'AWAITING_AUTHORITY', 'ADDITIONAL_INFORMATION_REQUIRED']
    when 'start_verification' then array['RESPONSE_RECEIVED']
    when 'decide' then array['UNDER_VERIFICATION', 'CONFIDENTIAL_REVIEW']
    when 'withdraw' then array['NOT_STARTED', 'AWAITING_TUTOR_INFORMATION', 'AWAITING_DOCUMENTS', 'AWAITING_PATHWAY_APPROVAL', 'READY_FOR_PREPARATION', 'PREPARED', 'AWAITING_SIGNATURE', 'READY_FOR_SUBMISSION']
    else array['SUBMITTED', 'AWAITING_AUTHORITY', 'ADDITIONAL_INFORMATION_REQUIRED', 'RESPONSE_RECEIVED', 'UNDER_VERIFICATION']
  end;
  if not v_from = any (v_allowed) then
    raise exception 'wrong_order: this step cannot be done while the application is %', lower(replace(v_from, '_', ' ')) using errcode = '55000';
  end if;

  -- nothing moves towards the authority on an unapproved pathway or after consent was withdrawn
  if p_step in ('prepare', 'send_for_signature', 'record_signature', 'record_submission') then
    if public.safeguarding_pathway_status(a.pathway_type) <> 'APPROVED' then
      raise exception 'pathway_not_approved: this pathway is not approved, so it cannot be used' using errcode = '42501';
    end if;
    if public.safeguarding_consent_blocks(a.tutor_id) or not exists (select 1 from public.safeguarding_authorisations z
          where z.tutor_id = a.tutor_id and z.withdrawn_at is null and a.pathway_type = any (z.applicable_pathways)) then
      raise exception 'consent_withdrawn: there is no authorisation from this tutor for this application' using errcode = '42501';
    end if;
    if not exists (select 1 from public.safeguarding_resources r where r.code = a.form_code and r.status = 'OBTAINED') then
      raise exception 'form_not_obtained: there is no authentic copy of this form yet' using errcode = '55000';
    end if;
  end if;

  if p_step = 'prepare' then
    v_missing := public.safeguarding_organisation_missing(a.register);
    if cardinality(v_missing) > 0 then
      raise exception 'organisation_incomplete: %', array_to_string(v_missing, ', ') using errcode = '55000';
    end if;
    v_doc := public.safeguarding_document_field(d, 'document_id', a.id, 'government_application', false);
    update public.safeguarding_applications x set status = 'PREPARED', prepared_at = now(), prepared_by = auth.uid(),
           representative_name = c.representative_name, representative_designation = c.representative_designation
      from public.safeguarding_organisation_compliance c where x.id = a.id;
    v_to := 'PREPARED';

  elsif p_step = 'send_for_signature' then
    v_to := 'AWAITING_SIGNATURE';

  elsif p_step = 'record_signature' then
    v_note := public.safeguarding_field(d, 'signed_by_name', true, 120);
    v_date := public.safeguarding_date_field(d, 'signed_on');
    v_doc := public.safeguarding_document_field(d, 'document_id', a.id, 'signed_application', false);
    update public.safeguarding_applications set signed_by_name = v_note, signed_on = v_date where id = a.id;
    v_note := 'Signed by ' || v_note || ' on ' || v_date::text;
    v_to := 'READY_FOR_SUBMISSION';

  elsif p_step = 'record_submission' then
    v_date := public.safeguarding_date_field(d, 'submitted_on');
    v_evidence := public.safeguarding_field(d, 'evidence', false, 500);
    v_doc := public.safeguarding_document_field(d, 'document_id', a.id, 'submission_evidence', false);
    if v_doc is null and coalesce(char_length(v_evidence), 0) < 5 then
      raise exception 'invalid_field: evidence (describe the receipt or add the file)' using errcode = '22023';
    end if;
    update public.safeguarding_applications set submitted_on = v_date, submitted_by = auth.uid(),
           submission_channel = public.safeguarding_field(d, 'channel', true, 120),
           submission_destination = public.safeguarding_field(d, 'destination', true, 200),
           submission_evidence = coalesce(v_evidence, 'File added to the case'),
           authority_reference = coalesce(public.safeguarding_field(d, 'authority_reference', false, 120), authority_reference)
     where id = a.id;
    -- the trail keeps every sending, so a second one does not hide the first
    select 'Sent ' || v_date::text || ' by ' || x.submission_channel || ' to ' || x.submission_destination
           || coalesce(', their reference ' || x.authority_reference, '') || '. Proof: ' || x.submission_evidence
      into v_note from public.safeguarding_applications x where x.id = a.id;
    v_to := 'SUBMITTED';

  elsif p_step = 'record_acknowledgement' then
    update public.safeguarding_applications set authority_reference = coalesce(public.safeguarding_field(d, 'authority_reference', false, 120), authority_reference) where id = a.id;
    v_note := public.safeguarding_field(d, 'note', false, 1000);
    v_to := 'AWAITING_AUTHORITY';

  elsif p_step = 'record_information_request' then
    v_note := public.safeguarding_field(d, 'note', true, 1000);
    v_to := 'ADDITIONAL_INFORMATION_REQUIRED';

  elsif p_step = 'record_response' then
    v_date := public.safeguarding_date_field(d, 'received_on');
    v_doc := public.safeguarding_document_field(d, 'document_id', a.id, 'authority_response', true);
    update public.safeguarding_applications set response_received_on = v_date, response_document_id = v_doc,
           response_authority = public.safeguarding_field(d, 'authority', true, 200),
           response_channel = public.safeguarding_field(d, 'channel', true, 120),
           after_withdrawal = after_withdrawal or public.safeguarding_consent_blocks(a.tutor_id)
     where id = a.id;
    v_note := 'Received ' || v_date::text;
    v_to := 'RESPONSE_RECEIVED';

  elsif p_step = 'start_verification' then
    v_note := public.safeguarding_field(d, 'note', false, 1000);
    v_to := 'UNDER_VERIFICATION';

  elsif p_step = 'decide' then
    v_outcome := public.safeguarding_field(d, 'outcome', true, 40);
    v_note := public.safeguarding_field(d, 'authenticity_check', true, 500);
    v_reason := public.safeguarding_field(d, 'reason_code', true, 120);
    if char_length(v_note) < 10 then
      raise exception 'invalid_field: authenticity_check (say how you checked the reply is genuine)' using errcode = '22023';
    end if;
    if (v_from = 'UNDER_VERIFICATION' and v_outcome not in ('VERIFIED', 'CONFIDENTIAL_REVIEW', 'REJECTED'))
       or (v_from = 'CONFIDENTIAL_REVIEW' and v_outcome not in ('VERIFIED', 'INELIGIBLE')) then
      raise exception 'invalid_field: outcome' using errcode = '22023';
    end if;
    -- after a withdrawal a clear result may not be used; a finding or a restriction still may (amendment s3 and s6)
    if v_outcome = 'VERIFIED' and public.safeguarding_consent_blocks(a.tutor_id) then
      raise exception 'consent_withdrawn: this result cannot be used to approve anyone while consent is withdrawn' using errcode = '42501';
    end if;
    if v_outcome <> 'REJECTED' then
      insert into public.safeguarding_verification_decisions (tutor_id, case_id, check_type, application_id, decision, pathway_type, evidence_kind,
          verification_method, issuer, supporting_evidence_reference, reviewed_by, reviewed_at, reason_code, applicable_policy_version, supersedes_id)
      values (a.tutor_id, a.case_id, a.register, a.id,
          case v_outcome when 'VERIFIED' then 'VERIFIED' when 'CONFIDENTIAL_REVIEW' then 'RESTRICTED' else 'INELIGIBLE' end,
          a.pathway_type, case a.register when 'NRSO' then 'NRSO_CLEARANCE' else 'NCPR_CLEARANCE' end,
          v_note, a.response_authority, a.response_document_id::text, auth.uid(), now(), v_reason, v_version,
          (select x.id from public.safeguarding_verification_decisions x where x.tutor_id = a.tutor_id and x.check_type = a.register order by x.seq desc limit 1));
    end if;
    update public.safeguarding_applications set authenticity_check = v_note, decided_by = auth.uid(), decided_at = now() where id = a.id;
    v_to := case v_outcome when 'INELIGIBLE' then 'REJECTED' else v_outcome end;
    v_note := v_outcome || ': ' || v_reason;

  elsif p_step = 'withdraw' then
    v_note := public.safeguarding_field(d, 'reason', true, 500);
    update public.safeguarding_applications set stopped_reason = v_note where id = a.id;
    v_to := 'WITHDRAWN';

  else  -- record_authority_cancelled: only on the authority's own written confirmation
    v_note := public.safeguarding_field(d, 'confirmation', true, 1000);
    if char_length(v_note) < 10 then
      raise exception 'invalid_field: confirmation (quote what the authority wrote, and its reference)' using errcode = '22023';
    end if;
    update public.safeguarding_applications set stopped_reason = 'CANCELLATION_CONFIRMED_BY_AUTHORITY' where id = a.id;
    v_to := 'WITHDRAWN';
  end if;

  update public.safeguarding_applications set status = v_to, updated_at = now() where id = a.id;
  perform public.safeguarding_app_event(a.id, upper(p_step), v_from, v_to, v_note);
  perform public.safeguarding_case_refresh(a.case_id);
  return v_to;
end;
$$;

-- The follow-up on something already sent (amendment s6): what we wrote, what the authority answered, and closing it with a note.
create or replace function public.admin_safeguarding_followup(p_application uuid, p_step text, p_data jsonb default '{}'::jsonb)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  f public.safeguarding_followups%rowtype;
  d jsonb := coalesce(p_data, '{}'::jsonb);
  v_note text;
  v_status text;
begin
  perform public.safeguarding_require('prepare');
  select * into f from public.safeguarding_followups x where x.application_id = p_application and x.closed_at is null for update;
  if f.id is null then
    raise exception 'no_follow_up: there is no open follow-up for this application' using errcode = 'P0002';
  end if;
  select a.status into v_status from public.safeguarding_applications a where a.id = p_application;
  if p_step in ('we_wrote', 'authority_wrote') then
    v_note := public.safeguarding_date_field(d, 'on')::text || ', ' || public.safeguarding_field(d, 'channel', true, 120) || ': '
              || public.safeguarding_field(d, 'what', true, 1000);
  elsif p_step = 'close' then
    v_note := public.safeguarding_field(d, 'note', true, 1000);
    if char_length(v_note) < 10 then
      raise exception 'invalid_field: note (say how it ended)' using errcode = '22023';
    end if;
    update public.safeguarding_followups set closed_at = now(), closed_by = auth.uid(), close_note = v_note where id = f.id;
  else
    raise exception 'unknown_step' using errcode = '22023';
  end if;
  perform public.safeguarding_app_event(p_application, 'FOLLOW_UP_' || upper(p_step), v_status, v_status, v_note);
end;
$$;

-- 8. Files staff add to a case ----------------------------------------------------------------------------------------------------------------
-- The admin app checks the file's first bytes before it uploads; the database takes the size and type from what storage recorded.
create or replace function public.admin_record_safeguarding_file(p_application uuid, p_type text, p_path text, p_filename text, p_sha256 text)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  a public.safeguarding_applications%rowtype;
  o record;
  v_name text := btrim(coalesce(p_filename, ''));
  v_id uuid;
begin
  if not (public.safeguarding_staff_can('prepare') or public.safeguarding_staff_can('decide')) then
    perform public.safeguarding_require('prepare');
  end if;
  if p_type not in ('government_application', 'signed_application', 'submission_evidence', 'authority_response', 'organisation_letterhead') then
    raise exception 'invalid_field: type' using errcode = '22023';
  end if;
  select * into a from public.safeguarding_applications x where x.id = p_application;
  if a.id is null then
    raise exception 'not_found: no such application' using errcode = 'P0002';
  end if;
  if p_type in ('government_application', 'signed_application') and public.safeguarding_consent_blocks(a.tutor_id) then
    raise exception 'consent_withdrawn: this tutor withdrew consent, so no application can be prepared' using errcode = '42501';
  end if;
  if coalesce(p_path, '') !~ ('^' || a.tutor_id::text || '/safeguarding/official/[0-9a-f-]{36}\.(pdf|jpg|png)$') then
    raise exception 'invalid_field: path' using errcode = '22023';
  end if;
  if char_length(v_name) not between 1 and 255 or v_name ~ '[/\\[:cntrl:]]' then
    raise exception 'invalid_field: filename' using errcode = '22023';
  end if;
  if coalesce(p_sha256, '') !~ '^[0-9a-f]{64}$' then
    raise exception 'invalid_field: sha256' using errcode = '22023';
  end if;
  select s.metadata into o from storage.objects s where s.bucket_id = 'tutor-documents' and s.name = p_path;
  if not found then
    raise exception 'invalid_field: the file was not uploaded' using errcode = '22023';
  end if;
  if coalesce(o.metadata ->> 'mimetype', '') not in ('application/pdf', 'image/jpeg', 'image/png')
     or coalesce((o.metadata ->> 'size')::bigint, 0) not between 1 and 10485760 then
    raise exception 'invalid_field: a PDF, JPG or PNG of at most 10 MB' using errcode = '22023';
  end if;
  if exists (select 1 from public.tutor_verification_documents d where d.document_url = p_path) then
    raise exception 'already_added: this file is already on the case' using errcode = '23505';
  end if;
  insert into public.tutor_verification_documents (tutor_id, document_type, document_url, status, case_id, application_id, original_filename,
      detected_mime_type, sha256_checksum, security_scan_status, uploaded_by)
  values (a.tutor_id, p_type::public.doc_type, p_path, 'pending', a.case_id, a.id, v_name, o.metadata ->> 'mimetype', p_sha256, 'not_scanned',
      (select pr.id from public.profiles pr where pr.id = auth.uid()))
  returning id into v_id;
  perform public.safeguarding_app_event(a.id, 'FILE_ADDED', a.status, a.status, p_type);
  return v_id;
end;
$$;

-- 9. The organisation screen -----------------------------------------------------------------------------------------------------------------
create or replace function public.admin_safeguarding_organisation()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.safeguarding_require('profile');
  return jsonb_build_object(
    'can_edit', public.safeguarding_staff_can('organisation'),
    'profile', (select to_jsonb(o) - 'id' - 'updated_by' from public.safeguarding_organisation o),
    -- the restricted record: not even its file names for anyone else
    'representative', case when public.safeguarding_staff_can('organisation')
                        then (select to_jsonb(c) - 'id' - 'updated_by' from public.safeguarding_organisation_compliance c) end,
    'forms', (select coalesce(jsonb_agg(to_jsonb(r) order by r.code), '[]'::jsonb) from public.safeguarding_resources r),
    'missing', jsonb_build_object('NRSO', to_jsonb(public.safeguarding_organisation_missing('NRSO')), 'NCPR', to_jsonb(public.safeguarding_organisation_missing('NCPR'))));
end;
$$;

create or replace function public.admin_save_safeguarding_organisation(p_profile jsonb, p_representative jsonb)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  p jsonb := coalesce(p_profile, '{}'::jsonb);
  r jsonb := coalesce(p_representative, '{}'::jsonb);
begin
  perform public.safeguarding_require('organisation');
  update public.safeguarding_organisation set
    legal_name = public.safeguarding_field(p, 'legal_name', false, 200), trading_name = public.safeguarding_field(p, 'trading_name', false, 200),
    registration_number = public.safeguarding_field(p, 'registration_number', false, 40),
    physical_address = public.safeguarding_field(p, 'physical_address', false, 500), postal_address = public.safeguarding_field(p, 'postal_address', false, 500),
    telephone = public.safeguarding_field(p, 'telephone', false, 40), correspondence_email = public.safeguarding_field(p, 'correspondence_email', false, 200),
    screening_mailbox = public.safeguarding_field(p, 'screening_mailbox', false, 200), updated_by = auth.uid(), updated_at = now();
  update public.safeguarding_organisation_compliance set
    representative_title = public.safeguarding_field(r, 'representative_title', false, 20),
    representative_name = public.safeguarding_field(r, 'representative_name', false, 200),
    representative_designation = public.safeguarding_field(r, 'representative_designation', false, 120),
    representative_cell = public.safeguarding_field(r, 'representative_cell', false, 40),
    representative_identity_type = public.safeguarding_field(r, 'representative_identity_type', false, 20), updated_by = auth.uid(), updated_at = now();
  perform public.safeguarding_app_event(null, 'ORGANISATION_SAVED', null, null, null);
end;
$$;

create or replace function public.admin_set_safeguarding_organisation_file(p_which text, p_path text, p_filename text)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_name text := btrim(coalesce(p_filename, ''));
begin
  perform public.safeguarding_require('organisation');
  if p_which not in ('certified_id', 'letterhead') or coalesce(p_path, '') !~ '^[0-9a-f-]{36}\.(pdf|jpg|png)$'
     or char_length(v_name) not between 1 and 255 or v_name ~ '[/\\[:cntrl:]]' then
    raise exception 'invalid_field: file' using errcode = '22023';
  end if;
  if not exists (select 1 from storage.objects s where s.bucket_id = 'safeguarding-organisation' and s.name = p_path) then
    raise exception 'invalid_field: the file was not uploaded' using errcode = '22023';
  end if;
  if p_which = 'certified_id' then
    update public.safeguarding_organisation_compliance set certified_id_path = p_path, certified_id_filename = v_name, certified_id_added_at = now(), updated_by = auth.uid(), updated_at = now();
  else
    update public.safeguarding_organisation_compliance set letterhead_path = p_path, letterhead_filename = v_name, letterhead_added_at = now(), updated_by = auth.uid(), updated_at = now();
  end if;
  perform public.safeguarding_app_event(null, 'ORGANISATION_FILE', null, null, p_which);
end;
$$;

do $grants$
declare
  f text;
begin
  foreach f in array array[
    'admin_safeguarding_applications()', 'admin_safeguarding_application(uuid)', 'admin_start_safeguarding_application(uuid, text)',
    'admin_safeguarding_application_step(uuid, text, jsonb)', 'admin_safeguarding_followup(uuid, text, jsonb)',
    'admin_record_safeguarding_file(uuid, text, text, text, text)', 'admin_safeguarding_organisation()',
    'admin_save_safeguarding_organisation(jsonb, jsonb)', 'admin_set_safeguarding_organisation_file(text, text, text)'] loop
    execute format('revoke all on function public.%s from public, anon, service_role', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end
$grants$;

-- 10. Files ------------------------------------------------------------------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('safeguarding-organisation', 'safeguarding-organisation', false, 10485760, array['application/pdf', 'image/jpeg', 'image/png'])
on conflict (id) do nothing;

drop policy if exists "Organisation papers: restricted roles read" on storage.objects;
create policy "Organisation papers: restricted roles read" on storage.objects for select to authenticated
  using (bucket_id = 'safeguarding-organisation' and public.safeguarding_staff_can('organisation'));
drop policy if exists "Organisation papers: restricted roles add" on storage.objects;
create policy "Organisation papers: restricted roles add" on storage.objects for insert to authenticated
  with check (bucket_id = 'safeguarding-organisation' and public.safeguarding_staff_can('organisation'));

-- a tutor's safeguarding files: the screening roles may read (after logging, as for every document) and add official files only
drop policy if exists "Safeguarding files: owner or safeguarding staff read" on storage.objects;
create policy "Safeguarding files: owner or safeguarding staff read" on storage.objects
  as restrictive for select to anon, authenticated
  using (bucket_id <> 'tutor-documents' or coalesce((storage.foldername(name))[2], '') <> 'safeguarding'
         or (storage.foldername(name))[1] = (select auth.uid())::text
         or public.safeguarding_staff_can('read'));
drop policy if exists "Safeguarding files: only the server adds" on storage.objects;
create policy "Safeguarding files: only the server adds" on storage.objects
  as restrictive for insert to anon, authenticated
  with check (bucket_id <> 'tutor-documents' or coalesce((storage.foldername(name))[2], '') <> 'safeguarding'
              or (coalesce((storage.foldername(name))[3], '') = 'official' and (public.safeguarding_staff_can('prepare') or public.safeguarding_staff_can('decide'))));
drop policy if exists "Safeguarding official files: staff add" on storage.objects;
create policy "Safeguarding official files: staff add" on storage.objects for insert to authenticated
  with check (bucket_id = 'tutor-documents' and coalesce((storage.foldername(name))[2], '') = 'safeguarding'
              and coalesce((storage.foldername(name))[3], '') = 'official' and (public.safeguarding_staff_can('prepare') or public.safeguarding_staff_can('decide')));

-- An upload whose record then fails would be a file nothing points to: whoever may add one may also see and remove it, while unrecorded.
create or replace function public.safeguarding_file_unrecorded(p_path text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  -- a storage rule asks this for every caller, so the visitor role may run it; anyone but staff is told "no" and learns nothing
  select (public.safeguarding_staff_can('prepare') or public.safeguarding_staff_can('decide'))
         and not exists (select 1 from public.tutor_verification_documents d where d.document_url = p_path);
$$;
revoke all on function public.safeguarding_file_unrecorded(text) from public;
grant execute on function public.safeguarding_file_unrecorded(text) to anon, authenticated, service_role;
drop policy if exists "Safeguarding official files: staff see an unrecorded upload" on storage.objects;
create policy "Safeguarding official files: staff see an unrecorded upload" on storage.objects for select to authenticated
  using (bucket_id = 'tutor-documents' and coalesce((storage.foldername(name))[2], '') = 'safeguarding'
         and coalesce((storage.foldername(name))[3], '') = 'official' and (public.safeguarding_staff_can('prepare') or public.safeguarding_staff_can('decide'))
         and public.safeguarding_file_unrecorded(name));
drop policy if exists "Safeguarding official files: staff remove an unrecorded upload" on storage.objects;
create policy "Safeguarding official files: staff remove an unrecorded upload" on storage.objects for delete to authenticated
  using (bucket_id = 'tutor-documents' and coalesce((storage.foldername(name))[2], '') = 'safeguarding'
         and coalesce((storage.foldername(name))[3], '') = 'official' and (public.safeguarding_staff_can('prepare') or public.safeguarding_staff_can('decide'))
         and public.safeguarding_file_unrecorded(name));
drop policy if exists "Safeguarding files: only the server removes" on storage.objects;
create policy "Safeguarding files: only the server removes" on storage.objects
  as restrictive for delete to anon, authenticated
  using (bucket_id <> 'tutor-documents' or coalesce((storage.foldername(name))[2], '') <> 'safeguarding'
         or (coalesce((storage.foldername(name))[3], '') = 'official' and (public.safeguarding_staff_can('prepare') or public.safeguarding_staff_can('decide'))
             and public.safeguarding_file_unrecorded(name)));

-- 11. A safeguarding reviewer may sign a VERIFIED decision ------------------------------------------------------------------------------------
do $guard$
declare
  v_def text := replace(pg_get_functiondef('public.safeguarding_decision_guard()'::regprocedure), E'\r\n', E'\n');
  v_old text := 'a.admin_role::text in (''verification_officer'', ''super_admin'')';
  v_new text := 'a.admin_role::text in (''verification_officer'', ''super_admin'', ''safeguarding_reviewer'')';
begin
  if position('safeguarding_reviewer' in v_def) > 0 then
    return;
  end if;
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'safeguarding applications: the reviewer line was not found once';
  end if;
  execute replace(v_def, v_old, v_new);
end
$guard$;

-- 12. The same official paper on two cases is not two people sharing a file --------------------------------------------------------------
drop trigger if exists trg_tutor_document_duplicate_alert on public.tutor_verification_documents;
create trigger trg_tutor_document_duplicate_alert after insert on public.tutor_verification_documents
  for each row when (new.application_id is null) execute function public.tutor_document_duplicate_alert();

-- 13. Closing an account and the three-year deletion ------------------------------------------------------------------------------------------
create or replace function public.safeguarding_clear_closed_tutor(p_tutor uuid)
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
  if not public.safeguarding_account_closed(p_tutor) then
    return 0;
  end if;
  -- nothing new goes to an authority for a closed account, whether or not anything is held
  perform public.safeguarding_stop_applications(p_tutor, 'ACCOUNT_CLOSED');
  -- also takes the safety-hold lock, so a hold being placed at this moment is seen
  if public.retention_person_protected(p_tutor) then
    return 0;
  end if;
  delete from public.safeguarding_correction_requests where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  delete from public.tutor_safeguarding_particulars where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  return n_all;
end;
$$;
revoke all on function public.safeguarding_clear_closed_tutor(uuid) from public, anon, authenticated, service_role;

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
  -- an application that was never sent and holds no file is no record of anything sent; a sent one has no approved period and stays
  delete from public.safeguarding_applications a
   where a.tutor_id = p_tutor and a.submitted_on is null
     and not exists (select 1 from public.tutor_verification_documents d where d.application_id = a.id);
  get diagnostics n = row_count; n_all := n_all + n;
  if not exists (select 1 from public.tutor_verification_documents d where d.tutor_id = p_tutor and d.case_id is not null)
     and not exists (select 1 from public.safeguarding_applications a where a.tutor_id = p_tutor) then
    delete from public.safeguarding_cases where tutor_id = p_tutor;
    get diagnostics n = row_count; n_all := n_all + n;
  end if;
  return n_all;
end;
$$;
revoke all on function public.safeguarding_delete_records_if_due(uuid) from public, anon, authenticated, service_role;

-- 14. The three screening roles are not general administrators ---------------------------------------------------------
-- Change order s81: "Do not grant access to sensitive criminal and identity documents to every administrator." is_active_admin() is what
-- the older admin functions and row rules ask, so it now means the four older staff roles only. The new roles get the screening screens,
-- the files on screening cases and our own organisation's papers, each by its own check. Nothing changes for the four older roles.
create or replace function public.is_active_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.admin_profiles where id = auth.uid() and is_active = true)
     and coalesce(public.safeguarding_staff_role(), '') not in ('safeguarding_reviewer', 'screening_representative', 'compliance_administrator');
$$;

-- the admin app reads the signed-in person's own row to let them in
drop policy if exists "Screening staff see their own admin row" on public.admin_profiles;
create policy "Screening staff see their own admin row" on public.admin_profiles
  for select to authenticated using (id = auth.uid() and is_active);

-- a file on a screening case (never any other tutor file) for the two roles that work on cases
create or replace function public.safeguarding_case_file(p_bucket text, p_path text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(p_bucket = 'tutor-documents'
         and (public.safeguarding_staff_can('prepare') or public.safeguarding_staff_can('decide'))
         and (split_part(p_path, '/', 2) = 'safeguarding'
              or exists (select 1 from public.tutor_verification_documents d where d.document_url = p_path and d.case_id is not null)), false);
$$;
revoke all on function public.safeguarding_case_file(text, text) from public, anon, authenticated, service_role;

do $files$
declare
  r record;
  v_def text;
begin
  for r in select * from (values
      ('public.log_document_access(text,text,text,uuid)', 'if v_admin is null or not public.is_active_admin() then',
       'if v_admin is null or not (public.is_active_admin() or public.safeguarding_case_file(p_bucket, p_path)) then'),
      ('public.admin_may_read_document(text,text)', 'select public.is_active_admin()',
       'select (public.is_active_admin() or public.safeguarding_case_file(p_bucket, p_path))')) x(fn, old, new)
  loop
    v_def := replace(pg_get_functiondef(r.fn::regprocedure), E'\r\n', E'\n');
    if position('safeguarding_case_file' in v_def) > 0 then
      continue;
    end if;
    if (length(v_def) - length(replace(v_def, r.old, ''))) / length(r.old) <> 1 then
      raise exception 'safeguarding applications: the admin check in % was not found once', r.fn;
    end if;
    execute replace(v_def, r.old, r.new);
  end loop;

  -- general staff notices (queues, disputes and so on) do not go to the screening roles
  v_def := replace(pg_get_functiondef('public.notify_active_admins(text,text,text,uuid)'::regprocedure), E'\r\n', E'\n');
  if position('compliance_administrator' in v_def) = 0 then
    if position('where a.is_active;' in v_def) = 0 then
      raise exception 'safeguarding applications: the notice filter was not found';
    end if;
    execute replace(v_def, 'where a.is_active;', 'where a.is_active and a.admin_role::text not in (''safeguarding_reviewer'', ''screening_representative'', ''compliance_administrator'');');
  end if;

  -- a screening role may still put an official file on a case before any founding place has opened
  if exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'Founding gate: tutor files once a place has opened') then
    alter policy "Founding gate: tutor files once a place has opened" on storage.objects
      with check (bucket_id <> 'tutor-documents' or public.founding_gate_allows_documents() or public.is_active_admin()
                  or (coalesce((storage.foldername(name))[2], '') = 'safeguarding' and coalesce((storage.foldername(name))[3], '') = 'official'
                      and (public.safeguarding_staff_can('prepare') or public.safeguarding_staff_can('decide'))));
  end if;
end
$files$;

-- the admin app still updates itself for every staff role (the bucket keeps its one rule)
do $updates$
begin
  if exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = 'Active admins read admin updates') then
    alter policy "Active admins read admin updates" on storage.objects
      using (bucket_id = 'admin-updates' and (public.is_active_admin() or public.safeguarding_staff_can('profile')));
  end if;
end
$updates$;
