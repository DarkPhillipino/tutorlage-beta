-- SAFEGUARDING PHASE 1 (PM lines 177 to 181), migration 1 of 5: the enforcement switch, policy version 1 and its application pathways.
--
-- * system setting `safeguarding_enforcement_on`, seeded FALSE. OFF = today's behaviour, exactly. It is set ON only as the LAST step of the
--   phase 6 apply plan (PM line 178), by a super admin (the existing `system_settings_role_guard` already allows nobody else).
-- * `safeguarding_policy_versions` and `safeguarding_pathways`: policy and pathway status change ONLY by migration (plan D2, section 5.1).
--   No grant lets any signed-in user write them, there is no admin screen, and every insert or change is written to
--   `safeguarding_policy_events` (append-only), which is the audit history the change order's s16 asks for.
-- * Policy v1 is seeded with the CEO's recorded approvals (PM line 180): NRSO_FORM_8_ORGANISATION and NCPR_FORM_29_ORGANISATION APPROVED;
--   Form 7, Form 30 and independent-certificate acceptance AWAITING_CONFIRMATION; Form 8A NOT_CONFIGURED; restricted-recipient DISABLED.
--   An approval marks no check done (line 180 rule 2): the capability service still needs a VERIFIED decision for each check.
--
-- Additive only. Nothing existing is changed by this file.

-- 1. The switch --------------------------------------------------------------------------------------------------------------------------
insert into public.system_settings (setting_key, setting_value, description)
values ('safeguarding_enforcement_on', 'false'::jsonb,
        'Safeguarding (PM lines 177-181). OFF: sign-up, approval and request rules exactly as before. ON: police clearance leaves the sign-up and approval lists, and accepting a request needs the safeguarding capability (policy v1: criminal background, NRSO and NCPR verified). Set ON only as the last step of the safeguarding apply plan; rollback = false.')
on conflict (setting_key) do nothing;

create or replace function public.safeguarding_enforcement_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.setting_is_on('safeguarding_enforcement_on');
$$;
revoke all on function public.safeguarding_enforcement_on() from public;
-- The sign-up pages (signed out too) and the server read it to choose their wording; it is a yes/no with nothing private in it.
grant execute on function public.safeguarding_enforcement_on() to anon, authenticated, service_role;

-- 2. Policy versions (CEO 120-section spec s77; change order s48) ----------------------------------------------------------------------
create table if not exists public.safeguarding_policy_versions (
  id uuid primary key default gen_random_uuid(),
  version integer not null unique check (version > 0),
  status text not null check (status in ('DRAFT', 'APPROVED', 'RETIRED')),
  effective_at timestamptz,
  approved_by text,
  approved_at timestamptz,
  source_or_approval_reference text not null,
  -- who may be taught by whom (s28, s29): unknown or unverified age counts as under 18; Grade 12 never proves adulthood
  applicable_recipient_rules jsonb not null,
  -- which checks are needed for which recipients, and what evidence satisfies each (plan D2, amended)
  applicable_screening_requirements jsonb not null,
  restricted_adult_pathway_enabled boolean not null default false,
  training_requirements jsonb not null,
  renewal_requirements jsonb not null,
  -- s29: a field only. Nothing is collected, nothing is inferred (plan D2).
  other_protected_categories jsonb not null default '{"collected": false}'::jsonb,
  publication_permissions jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  constraint safeguarding_policy_approved_has_approval check (status <> 'APPROVED' or (approved_by is not null and approved_at is not null and effective_at is not null))
);
comment on table public.safeguarding_policy_versions is 'Safeguarding policy versions (PM line 177 D2). Changed only by migration; no admin toggle. The current policy is the APPROVED version with the highest number whose effective_at has passed.';

-- 3. Pathways (change order s11-s16) --------------------------------------------------------------------------------------------------
create table if not exists public.safeguarding_pathways (
  id uuid primary key default gen_random_uuid(),
  policy_version_id uuid not null references public.safeguarding_policy_versions(id) on delete restrict,
  pathway_type text not null check (pathway_type in (
    'NRSO_FORM_8_ORGANISATION', 'NCPR_FORM_29_ORGANISATION', 'NRSO_FORM_7_INDIVIDUAL', 'NCPR_FORM_30_INDIVIDUAL',
    'INDEPENDENT_CERTIFICATE_ACCEPTANCE', 'NRSO_FORM_8A_EXCEPTION', 'RESTRICTED_RECIPIENT_TUTORING')),
  register text not null check (register in ('NRSO', 'NCPR', 'NRSO_AND_NCPR', 'NONE')),
  status text not null check (status in ('NOT_CONFIGURED', 'AWAITING_CONFIRMATION', 'APPROVED', 'SUSPENDED', 'RETIRED', 'DISABLED')),
  legally_permitted boolean,
  approved_by text,
  approved_at timestamptz,
  approval_reference text,
  -- the form's entry in the official resource registry (phase 3). Rule 1 of line 180: no application under this pathway may reach PREPARED
  -- while that entry is "not obtained".
  form_registry_code text,
  permitted_service_scope text,
  required_documents text[] not null default '{}',
  required_signatures text[] not null default '{}',
  submission_channel text,
  response_acceptance_method text,
  instructions_version text,
  notes text,
  updated_at timestamptz not null default now(),
  unique (policy_version_id, pathway_type),
  constraint safeguarding_pathway_approved_has_approval check (status <> 'APPROVED' or (approved_by is not null and approved_at is not null and approval_reference is not null))
);
comment on table public.safeguarding_pathways is 'Application pathways per policy version (change order s16). Status changes ONLY by migration carrying the CEO''s recorded approval (PM line 179 (a)); no admin screen approves a pathway.';

-- 4. Audit history of every policy and pathway change (append-only) -------------------------------------------------------------------
create table if not exists public.safeguarding_policy_events (
  id bigint generated always as identity primary key,
  table_name text not null,
  row_id uuid not null,
  action text not null,
  old_row jsonb,
  new_row jsonb,
  db_role text not null default current_user,
  happened_at timestamptz not null default now()
);

create or replace function public.safeguarding_policy_log()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  -- No API role may change a policy or pathway, even with a grant added by mistake: only a migration (no API role) can.
  -- SECURITY INVOKER on purpose: current_user is then whoever runs the write.
  if current_user in ('authenticated', 'anon', 'service_role') then
    raise exception 'safeguarding policies change only by migration' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    raise exception 'safeguarding policies and pathways are never deleted; retire them in a new migration' using errcode = '42501';
  end if;
  insert into public.safeguarding_policy_events (table_name, row_id, action, old_row, new_row)
  values (tg_table_name, new.id, tg_op, case when tg_op = 'UPDATE' then to_jsonb(old) end, to_jsonb(new));
  return new;
end;
$$;
revoke all on function public.safeguarding_policy_log() from public, anon, authenticated;

create or replace function public.safeguarding_policy_events_append_only()
returns trigger
language plpgsql
as $$
begin
  raise exception '% is append-only', tg_table_name using errcode = '42501';
end;
$$;
revoke all on function public.safeguarding_policy_events_append_only() from public, anon, authenticated;

drop trigger if exists safeguarding_policy_versions_log on public.safeguarding_policy_versions;
create trigger safeguarding_policy_versions_log before insert or update or delete on public.safeguarding_policy_versions
  for each row execute function public.safeguarding_policy_log();
drop trigger if exists safeguarding_pathways_log on public.safeguarding_pathways;
create trigger safeguarding_pathways_log before insert or update or delete on public.safeguarding_pathways
  for each row execute function public.safeguarding_policy_log();
drop trigger if exists safeguarding_policy_events_append_only on public.safeguarding_policy_events;
create trigger safeguarding_policy_events_append_only before update or delete on public.safeguarding_policy_events
  for each row execute function public.safeguarding_policy_events_append_only();

-- 5. Who reads them: verification officers and super admins (the case screens of phase 4). Nobody writes through the API.
alter table public.safeguarding_policy_versions enable row level security;
alter table public.safeguarding_pathways enable row level security;
alter table public.safeguarding_policy_events enable row level security;
revoke all on public.safeguarding_policy_versions, public.safeguarding_pathways, public.safeguarding_policy_events from anon, authenticated, service_role;
grant select on public.safeguarding_policy_versions, public.safeguarding_pathways, public.safeguarding_policy_events to authenticated;
drop policy if exists "Safeguarding staff read policy versions" on public.safeguarding_policy_versions;
create policy "Safeguarding staff read policy versions" on public.safeguarding_policy_versions for select to authenticated
  using (public.admin_role_in(array['super_admin', 'verification_officer']));
drop policy if exists "Safeguarding staff read pathways" on public.safeguarding_pathways;
create policy "Safeguarding staff read pathways" on public.safeguarding_pathways for select to authenticated
  using (public.admin_role_in(array['super_admin', 'verification_officer']));
drop policy if exists "Safeguarding staff read policy events" on public.safeguarding_policy_events;
create policy "Safeguarding staff read policy events" on public.safeguarding_policy_events for select to authenticated
  using (public.admin_role_in(array['super_admin', 'verification_officer']));

-- 6. The current policy ---------------------------------------------------------------------------------------------------------------
create or replace function public.safeguarding_current_policy()
returns public.safeguarding_policy_versions
language sql
stable
security definer
set search_path = public
as $$
  select v.* from public.safeguarding_policy_versions v
   where v.status = 'APPROVED' and v.effective_at <= now()
   order by v.version desc
   limit 1;
$$;
revoke all on function public.safeguarding_current_policy() from public, anon, authenticated;

create or replace function public.safeguarding_pathway_status(p_pathway text)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select p.status from public.safeguarding_pathways p
                    where p.policy_version_id = (public.safeguarding_current_policy()).id and p.pathway_type = p_pathway), 'NOT_CONFIGURED');
$$;
revoke all on function public.safeguarding_pathway_status(text) from public, anon, authenticated;

-- 7. Policy version 1 and its pathways (plan D2 amended, PM line 180) -----------------------------------------------------------------
insert into public.safeguarding_policy_versions (
  version, status, effective_at, approved_by, approved_at, source_or_approval_reference,
  applicable_recipient_rules, applicable_screening_requirements, restricted_adult_pathway_enabled, training_requirements, renewal_requirements,
  other_protected_categories, publication_permissions)
values (
  1, 'APPROVED', '2026-12-11 00:00:00+02', 'CEO', '2026-12-11 00:00:00+02',
  'CEO spec 11 Dec 2026, s3 conservative default; change order 11 Dec 2026 as decided in the PM plan section 5.2 (D2 amended); pathway approvals PM line 180',
  jsonb_build_object(
    'minor_or_unverified_age', 'full_screening',
    'unknown_age_counts_as_minor', true,
    'grade_12_proves_adulthood', false,
    'adult_independently_verified', 'full_screening_while_restricted_pathway_disabled'),
  jsonb_build_object(
    'teaching_requires', jsonb_build_array('CRIMINAL_BACKGROUND', 'NRSO', 'NCPR'),
    'CRIMINAL_BACKGROUND', jsonb_build_object(
      'accepted_evidence', jsonb_build_array('SAPS_365_CERTIFICATE', 'SAPS_69I_REPORT'),
      'saps_365_max_age_months_at_first_review', 10,
      'huru_accepted', false,
      'note', 'A Huru report may satisfy this one check only, and only when a later policy version accepts it; never NRSO, NCPR or the SAPS 69(i) requirement.'),
    'NRSO', jsonb_build_object(
      'satisfied_by', 'a VERIFIED decision under an APPROVED pathway (a VERIFIED application once applications exist, phase 3)',
      'pathways', jsonb_build_array('NRSO_FORM_8_ORGANISATION', 'NRSO_FORM_7_INDIVIDUAL', 'INDEPENDENT_CERTIFICATE_ACCEPTANCE')),
    'NCPR', jsonb_build_object(
      'satisfied_by', 'a VERIFIED decision under an APPROVED pathway (a VERIFIED application once applications exist, phase 3)',
      'pathways', jsonb_build_array('NCPR_FORM_29_ORGANISATION', 'NCPR_FORM_30_INDIVIDUAL', 'INDEPENDENT_CERTIFICATE_ACCEPTANCE')),
    'not_applicable_only_from_policy', true),
  false,
  jsonb_build_object(
    'course', 'Tutorlage safeguarding course (phase 5a)',
    'course_required', true,
    'course_gate_live', false,
    'note', 'Plan D10: the course gate goes live only after a competent person, named by the CEO (Q2, open), has reviewed the content. A later policy version sets course_gate_live to true.'),
  jsonb_build_object(
    'renewal_due_at_stored', true,
    'intervals', null,
    'note', 'Policy v1 stores renewal_due_at but sets no interval (plan D2). Renewal intervals are a later policy version.'),
  jsonb_build_object('collected', false, 'note', 'Plan D2: a field only; nothing is collected or inferred, and COMPLIANCE_REVIEW_REQUIRED never triggers by itself.'),
  jsonb_build_object('pages_published_by_default', true, 'note', 'CEO 24 Nov 2026: a page is on by default. Public wording follows the change order''s status lines (phase 5b).'))
on conflict (version) do nothing;

insert into public.safeguarding_pathways (policy_version_id, pathway_type, register, status, approved_by, approved_at, approval_reference, form_registry_code, notes)
select v.id, x.pathway_type, x.register, x.status, x.approved_by, x.approved_at, x.approval_reference, x.form_registry_code, x.notes
  from public.safeguarding_policy_versions v
  cross join (values
    ('NRSO_FORM_8_ORGANISATION', 'NRSO', 'APPROVED', 'CEO', '2026-12-11 00:00:00+02'::timestamptz, 'CEO, PM chat 11 Dec 2026: ''Yes, I approve''', 'NRSO_FORM_8_J739',
     'Tutorlage prepares Form 8 (J739) by hand from the authentic form; the CEO signs as authorised representative. Submitted by the channel the DoJ forms page states.'),
    ('NCPR_FORM_29_ORGANISATION', 'NCPR', 'APPROVED', 'CEO', '2026-12-11 00:00:00+02'::timestamptz, 'CEO, PM chat 11 Dec 2026: ''Yes, I approve''', 'NCPR_FORM_29',
     'Form 29 is not online; its registry entry stays "not obtained" until DSD supplies an authentic copy, so no application can reach PREPARED until then (PM line 180 rule 1).'),
    ('NRSO_FORM_7_INDIVIDUAL', 'NRSO', 'AWAITING_CONFIRMATION', null, null, null, 'NRSO_FORM_7_J738', 'Personal assistance with Form 7: awaiting confirmation (plan D2 amended).'),
    ('NCPR_FORM_30_INDIVIDUAL', 'NCPR', 'AWAITING_CONFIRMATION', null, null, null, 'NCPR_FORM_30', 'Personal assistance with Form 30: awaiting confirmation (plan D2 amended). Form 30 is not online.'),
    ('INDEPENDENT_CERTIFICATE_ACCEPTANCE', 'NRSO_AND_NCPR', 'AWAITING_CONFIRMATION', null, null, null, null, 'Acceptance of independently obtained NRSO or NCPR certificates: awaiting confirmation (plan D2 amended).'),
    ('NRSO_FORM_8A_EXCEPTION', 'NRSO', 'NOT_CONFIGURED', null, null, null, 'NRSO_FORM_8A_J958', 'Documented only; no wizard (plan D2 amended).'),
    ('RESTRICTED_RECIPIENT_TUTORING', 'NONE', 'DISABLED', null, null, null, null, 'Restricted-recipient tutoring is disabled; policy v1 restricted_adult_pathway_enabled = false.')
  ) as x(pathway_type, register, status, approved_by, approved_at, approval_reference, form_registry_code, notes)
 where v.version = 1
on conflict (policy_version_id, pathway_type) do nothing;
