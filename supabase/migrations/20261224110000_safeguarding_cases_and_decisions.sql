-- SAFEGUARDING PHASE 1 (PM lines 177 to 181), migration 2 of 5: safeguarding cases and verification decisions.
--
-- * `safeguarding_cases`: one case per tutor (change order s43). The reference is TL-SG-000001, TL-SG-000002, ... from a sequence, never
--   from an ID number. Cases are written only by SECURITY DEFINER code (the cohort migration now; the form and the admin case screens in
--   phases 2 to 4). No signed-in user may insert, change or delete one.
-- * `safeguarding_verification_decisions` (change order s47; CEO spec s11): append-only. A correction is a NEW row that names the row it
--   supersedes; nothing is ever updated or deleted (trigger below). NOT_APPLICABLE cannot be stored as a decision at all: it comes only from
--   a policy version (PM line 177 (c)). A VERIFIED row needs a reviewer who is an active verification officer or super admin, a method,
--   an issuer, a reason, a time and an accepted kind of evidence; a VERIFIED NRSO or NCPR row needs a pathway the current policy APPROVES.
--   Nothing in this phase writes a decision: the recording function comes with the admin case screens (phases 3 and 4).
--
-- RLS: the tutor reads their own case and decisions; verification officers and super admins read all. No API role writes.
-- Additive only. Nothing existing is changed by this file.

-- 1. Cases ----------------------------------------------------------------------------------------------------------------------------
create sequence if not exists public.safeguarding_case_ref_seq as bigint start with 1 increment by 1;
revoke all on sequence public.safeguarding_case_ref_seq from public, anon, authenticated, service_role;

create table if not exists public.safeguarding_cases (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null unique references public.tutor_profiles(id) on delete restrict,
  internal_case_reference text not null unique
    default ('TL-SG-' || lpad(nextval('public.safeguarding_case_ref_seq')::text, 6, '0')),
  current_status text not null default 'NOT_STARTED' check (current_status in (
    'NOT_STARTED', 'AWAITING_TUTOR_INFORMATION', 'AWAITING_FINGERPRINT_REPORT', 'INFORMATION_RECEIVED', 'PREPARING_APPLICATIONS',
    'SUBMITTED', 'AWAITING_AUTHORITY', 'ADDITIONAL_INFORMATION_REQUIRED', 'COMPLETED', 'CONFIDENTIAL_REVIEW', 'CLOSED')),
  applicable_policy_version integer not null references public.safeguarding_policy_versions(version) on delete restrict,
  assigned_reviewer_id uuid references public.admin_profiles(id) on delete set null,
  -- how the case came to be: 'cohort_migration' (PM line 181 (k)) or, later, 'tutor_started'
  created_by_process text not null default 'tutor_started' check (created_by_process in ('cohort_migration', 'tutor_started', 'admin_opened')),
  submitted_at timestamptz,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint safeguarding_case_reference_shape check (internal_case_reference ~ '^TL-SG-[0-9]{6,}$')
);
comment on table public.safeguarding_cases is 'One safeguarding case per tutor (change order s43). Reference from a sequence, never from an ID number. Written only by SECURITY DEFINER code.';
create index if not exists safeguarding_cases_reviewer_idx on public.safeguarding_cases (assigned_reviewer_id);
create index if not exists safeguarding_cases_policy_idx on public.safeguarding_cases (applicable_policy_version);

-- 2. Decisions ------------------------------------------------------------------------------------------------------------------------
create table if not exists public.safeguarding_verification_decisions (
  id uuid primary key default gen_random_uuid(),
  -- the order decisions were made in (ties on a timestamp are impossible)
  seq bigint generated always as identity unique,
  tutor_id uuid not null references public.tutor_profiles(id) on delete restrict,
  case_id uuid references public.safeguarding_cases(id) on delete restrict,
  check_type text not null check (check_type in ('CRIMINAL_BACKGROUND', 'NRSO', 'NCPR', 'CERTIFIED_IDENTITY')),
  -- the government application this decision rests on (phase 3 adds the table and the foreign key)
  application_id uuid,
  -- CEO spec s11, without NOT_APPLICABLE (that comes only from a policy version)
  decision text not null check (decision in (
    'NOT_STARTED', 'ACTION_REQUIRED', 'DOCUMENT_SUBMITTED', 'UNDER_REVIEW', 'AWAITING_EXTERNAL_AUTHORITY', 'VERIFIED',
    'ADDITIONAL_INFORMATION_REQUIRED', 'RENEWAL_REQUIRED', 'RESTRICTED', 'INELIGIBLE')),
  pathway_type text,
  evidence_kind text check (evidence_kind in (
    'SAPS_365_CERTIFICATE', 'SAPS_69I_REPORT', 'HURU_CRIMINAL_REPORT', 'NRSO_CLEARANCE', 'NCPR_CLEARANCE', 'CERTIFIED_IDENTITY_DOCUMENT')),
  verification_method text,
  issuer text,
  supporting_evidence_reference text,
  reviewed_by uuid references public.admin_profiles(id) on delete restrict,
  reviewed_at timestamptz,
  reason_code text,
  confidential_notes_reference text,
  applicable_policy_version integer not null references public.safeguarding_policy_versions(version) on delete restrict,
  renewal_due_at timestamptz,
  supersedes_id uuid references public.safeguarding_verification_decisions(id) on delete restrict,
  created_at timestamptz not null default now(),
  constraint safeguarding_decision_verified_complete check (decision <> 'VERIFIED' or (
    reviewed_by is not null and reviewed_at is not null and verification_method is not null and issuer is not null
    and reason_code is not null and evidence_kind is not null)),
  constraint safeguarding_decision_register_pathway check (decision <> 'VERIFIED' or check_type not in ('NRSO', 'NCPR') or pathway_type is not null),
  constraint safeguarding_decision_evidence_fits_check check (evidence_kind is null or (
    (check_type = 'CRIMINAL_BACKGROUND' and evidence_kind in ('SAPS_365_CERTIFICATE', 'SAPS_69I_REPORT', 'HURU_CRIMINAL_REPORT'))
    or (check_type = 'NRSO' and evidence_kind = 'NRSO_CLEARANCE')
    or (check_type = 'NCPR' and evidence_kind = 'NCPR_CLEARANCE')
    or (check_type = 'CERTIFIED_IDENTITY' and evidence_kind = 'CERTIFIED_IDENTITY_DOCUMENT')))
);
comment on table public.safeguarding_verification_decisions is 'Append-only safeguarding decisions (change order s47). A correction is a new row with supersedes_id. NOT_APPLICABLE is never stored here.';
create index if not exists safeguarding_decisions_tutor_check_idx on public.safeguarding_verification_decisions (tutor_id, check_type, seq desc);
create index if not exists safeguarding_decisions_case_idx on public.safeguarding_verification_decisions (case_id);
create index if not exists safeguarding_decisions_reviewer_idx on public.safeguarding_verification_decisions (reviewed_by);
create index if not exists safeguarding_decisions_policy_idx on public.safeguarding_verification_decisions (applicable_policy_version);
create index if not exists safeguarding_decisions_supersedes_idx on public.safeguarding_verification_decisions (supersedes_id);

-- 3. Rules no constraint can express ----------------------------------------------------------------------------------------------------
create or replace function public.safeguarding_decision_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_policy public.safeguarding_policy_versions;
begin
  if tg_op <> 'INSERT' then
    raise exception 'safeguarding decisions are append-only: record a new decision that supersedes this one' using errcode = '42501';
  end if;
  -- Only SECURITY DEFINER code (running as the owner) or a migration may record a decision; never an API role directly.
  -- SECURITY INVOKER on purpose: current_user is then whoever runs the write.
  if current_user in ('authenticated', 'anon', 'service_role') then
    raise exception 'safeguarding decisions are recorded only through the case screens' using errcode = '42501';
  end if;
  if new.supersedes_id is not null and not exists (
       select 1 from public.safeguarding_verification_decisions d
        where d.id = new.supersedes_id and d.tutor_id = new.tutor_id and d.check_type = new.check_type) then
    raise exception 'a correction must supersede a decision for the same tutor and check' using errcode = '23514';
  end if;
  if new.case_id is not null and not exists (select 1 from public.safeguarding_cases c where c.id = new.case_id and c.tutor_id = new.tutor_id) then
    raise exception 'the case belongs to another tutor' using errcode = '23514';
  end if;
  if new.decision = 'VERIFIED' then
    if not exists (select 1 from public.admin_profiles a
                    where a.id = new.reviewed_by and a.is_active and a.admin_role::text in ('verification_officer', 'super_admin')) then
      raise exception 'a VERIFIED decision needs an active verification officer or super admin as reviewer' using errcode = '42501';
    end if;
    select * into v_policy from public.safeguarding_policy_versions where version = new.applicable_policy_version;
    if v_policy.status is distinct from 'APPROVED' then
      raise exception 'a VERIFIED decision must rest on an approved policy version' using errcode = '23514';
    end if;
    if new.check_type = 'CRIMINAL_BACKGROUND'
       and not (v_policy.applicable_screening_requirements #> '{CRIMINAL_BACKGROUND,accepted_evidence}') ? new.evidence_kind then
      raise exception 'policy version % does not accept % for the criminal background check', v_policy.version, new.evidence_kind using errcode = '23514';
    end if;
    if new.check_type in ('NRSO', 'NCPR') then
      if not exists (select 1 from public.safeguarding_pathways p
                      where p.policy_version_id = v_policy.id and p.pathway_type = new.pathway_type and p.status = 'APPROVED'
                        and p.register in (new.check_type, 'NRSO_AND_NCPR')) then
        raise exception 'pathway % is not approved for % under policy version %', new.pathway_type, new.check_type, v_policy.version using errcode = '23514';
      end if;
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.safeguarding_decision_guard() from public, anon, authenticated;

drop trigger if exists safeguarding_decisions_guard on public.safeguarding_verification_decisions;
create trigger safeguarding_decisions_guard before insert or update or delete on public.safeguarding_verification_decisions
  for each row execute function public.safeguarding_decision_guard();
-- TRUNCATE skips row triggers: refuse it too, so history cannot vanish.
drop trigger if exists safeguarding_decisions_no_truncate on public.safeguarding_verification_decisions;
create trigger safeguarding_decisions_no_truncate before truncate on public.safeguarding_verification_decisions
  for each statement execute function public.safeguarding_policy_events_append_only();

create or replace function public.safeguarding_case_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if current_user in ('authenticated', 'anon', 'service_role') then
    raise exception 'safeguarding cases are changed only through the case screens' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    raise exception 'safeguarding cases are never deleted; close them' using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' then
    if new.tutor_id <> old.tutor_id or new.internal_case_reference <> old.internal_case_reference or new.created_at <> old.created_at then
      raise exception 'a case keeps its tutor, reference and creation time' using errcode = '42501';
    end if;
    new.updated_at := now();
  end if;
  return new;
end;
$$;
revoke all on function public.safeguarding_case_guard() from public, anon, authenticated;

drop trigger if exists safeguarding_cases_guard on public.safeguarding_cases;
create trigger safeguarding_cases_guard before insert or update or delete on public.safeguarding_cases
  for each row execute function public.safeguarding_case_guard();

-- 4. Who reads them ------------------------------------------------------------------------------------------------------------------
alter table public.safeguarding_cases enable row level security;
alter table public.safeguarding_verification_decisions enable row level security;
revoke all on public.safeguarding_cases, public.safeguarding_verification_decisions from anon, authenticated, service_role;
grant select on public.safeguarding_cases, public.safeguarding_verification_decisions to authenticated;

drop policy if exists "Tutor or safeguarding staff read cases" on public.safeguarding_cases;
create policy "Tutor or safeguarding staff read cases" on public.safeguarding_cases for select to authenticated
  using (tutor_id = (select auth.uid()) or public.admin_role_in(array['super_admin', 'verification_officer']));

-- The tutor sees their own decisions, but never the confidential notes reference (column grants below).
drop policy if exists "Tutor or safeguarding staff read decisions" on public.safeguarding_verification_decisions;
create policy "Tutor or safeguarding staff read decisions" on public.safeguarding_verification_decisions for select to authenticated
  using (tutor_id = (select auth.uid()) or public.admin_role_in(array['super_admin', 'verification_officer']));
revoke select on public.safeguarding_verification_decisions from authenticated;
grant select (id, seq, tutor_id, case_id, check_type, application_id, decision, pathway_type, evidence_kind, verification_method, issuer,
              reviewed_at, reason_code, applicable_policy_version, renewal_due_at, supersedes_id, created_at)
  on public.safeguarding_verification_decisions to authenticated;
