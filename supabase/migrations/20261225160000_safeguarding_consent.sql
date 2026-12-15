-- SAFEGUARDING: CONSENT WITHDRAWAL (14 Dec 2026, PM line 199 (b), (c), (f)). Additive.
--
-- Three things are kept apart (Tutorlage_Consent_Withdrawal_Implementation.pdf section 7):
--   consent status    GRANTED / WITHDRAWN / NOT_PROVIDED   from the authorisation rows (withdrawn_at)
--   screening status  the decisions and the case           NOT touched by anything in this file
--   lawful basis      CONSENT while granted; after a withdrawal REVIEW_REQUIRED until an officer records one with a reason
-- THE CEO'S AMENDMENT of 14 Dec (PM line 200 (a)) wins where it differs: no lawful basis other than consent is approved, so a withdrawn
-- consent is BLOCKED whatever an officer records. The table of approved bases is built and left empty. Blocked means:
--   * no application is prepared or submitted (case status trigger; phase 3 also asks safeguarding_consent_blocks);
--   * with safeguarding_enforcement_on ON only: no new booking (refused before money is held, and at claim/accept); a booked lesson loses
--     room access, the person who booked is told in neutral words and may cancel for a full refund (no same-day forfeit), and a lesson
--     still blocked at its start time is cancelled and refunded in full. A lesson already under way at the withdrawal is left alone.
--     No rating, level or strike changes. Accepting again restores only the consent: eligibility is worked out again from the checks.
-- Withdrawal writes no decision, lifts no restriction, and changes nothing on the account, earnings, payouts, qualifications, level or reviews.
-- Accepting again restores consent; decisions already made stand.
--
-- UNDO: select cron.unschedule('safeguarding-blocked-lessons'); drop trigger safeguarding_cases_consent on public.safeguarding_cases;
--   drop functions safeguarding_lesson_blocked, safeguarding_flag_affected_lessons, safeguarding_dimensions, safeguarding_stop_blocked_lessons, safeguarding_stop_lesson, safeguarding_case_consent_guard, safeguarding_consent_guard,
--   safeguarding_consent_state, safeguarding_consent_blocks, safeguarding_withdraw_consent, withdraw_my_safeguarding_consent,
--   my_safeguarding_consent, admin_record_safeguarding_withdrawal, admin_record_safeguarding_basis, admin_safeguarding_withdrawals; drop the
--   three tables; restore safeguarding_capabilities_for (20261224120000), accept_my_safeguarding_authorisation (20261225130000),
--   safeguarding_delete_records_if_due (20261225150000) and the lines added to wallet_hold_for_request,
--   video_room_enter, cancel_session and my_cancel_terms.

-- 1. Tables --------------------------------------------------------------------------------------------------------------------------------
-- Lawful bases other than consent on which screening results may still be relied on. EMPTY on purpose (PM line 200 (a)): approving one is a
-- legal decision that is still open (amendment section 10) and is made by a migration, never by a setting.
create table if not exists public.safeguarding_processing_bases (
  code text primary key check (code ~ '^[A-Z_]{3,60}$' and code not in ('CONSENT', 'REVIEW_REQUIRED', 'NONE')),
  label text not null check (char_length(label) between 3 and 200),
  approved_at timestamptz,
  approved_by text,
  reference text,
  constraint spb_approval_complete check (approved_at is null or (approved_by is not null and reference is not null))
);
comment on table public.safeguarding_processing_bases is 'Approved lawful bases other than consent. Empty until the CEO approves one.';
alter table public.safeguarding_processing_bases enable row level security;
revoke all on public.safeguarding_processing_bases from anon, authenticated, service_role;

create table if not exists public.safeguarding_consent_withdrawals (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete restrict,
  case_id uuid not null references public.safeguarding_cases(id) on delete restrict,
  authorisation_id uuid not null references public.safeguarding_authorisations(id) on delete restrict,
  withdrawn_at timestamptz not null default now(),
  -- the tutor in Settings, or an officer recording a message the tutor sent (the wording allows both)
  method text not null check (method in ('ACCOUNT_SETTINGS', 'CONTACTED_TUTORLAGE')),
  recorded_by uuid not null,
  method_note text check (method_note is null or char_length(method_note) <= 1000),
  case_status_at_withdrawal text not null,
  already_submitted boolean not null,
  basis text not null default 'REVIEW_REQUIRED' check (basis ~ '^[A-Z_]{3,60}$'),
  basis_reason text check (basis_reason is null or char_length(basis_reason) between 10 and 1000),
  basis_recorded_by uuid references public.admin_profiles(id) on delete restrict,
  basis_recorded_at timestamptz,
  restored_at timestamptz,
  restored_authorisation_id uuid references public.safeguarding_authorisations(id) on delete restrict,
  constraint scw_basis_complete check (basis = 'REVIEW_REQUIRED' or (basis_reason is not null and basis_recorded_by is not null and basis_recorded_at is not null))
);
comment on table public.safeguarding_consent_withdrawals is 'One row per withdrawal of screening consent, with the lawful basis an officer recorded and when consent was given again. Read through functions only.';
create unique index if not exists safeguarding_consent_one_open on public.safeguarding_consent_withdrawals (tutor_id) where restored_at is null;

create table if not exists public.safeguarding_consent_events (
  id uuid primary key default gen_random_uuid(),
  seq bigint generated always as identity unique,
  tutor_id uuid not null references public.tutor_profiles(id) on delete restrict,
  withdrawal_id uuid not null references public.safeguarding_consent_withdrawals(id) on delete restrict,
  event text not null check (event in ('WITHDRAWN', 'BASIS_RECORDED', 'RESTORED', 'LESSON_AFFECTED', 'LESSON_STOPPED', 'LESSON_STOP_FAILED')),
  actor uuid,
  detail jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
comment on table public.safeguarding_consent_events is 'The audit history of consent withdrawal. Append-only.';
create index if not exists safeguarding_consent_events_tutor_idx on public.safeguarding_consent_events (tutor_id, seq);

create or replace function public.safeguarding_consent_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  -- SECURITY INVOKER on purpose: current_user is then whoever runs the write. The safeguarding functions run as the owner and pass.
  if current_user in ('authenticated', 'anon', 'service_role') then
    raise exception '% is changed only through the safeguarding functions', tg_table_name using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    if not public.safeguarding_records_due(old.tutor_id) then
      raise exception '% rows are never deleted', tg_table_name using errcode = '42501';
    end if;
    return old;
  end if;
  if tg_op = 'UPDATE' then
    if tg_table_name = 'safeguarding_consent_events' then
      raise exception 'the consent history is never changed' using errcode = '42501';
    end if;
    if old.restored_at is not null
       or (to_jsonb(new) - array['basis', 'basis_reason', 'basis_recorded_by', 'basis_recorded_at', 'restored_at', 'restored_authorisation_id'])
          <> (to_jsonb(old) - array['basis', 'basis_reason', 'basis_recorded_by', 'basis_recorded_at', 'restored_at', 'restored_authorisation_id']) then
      raise exception 'a withdrawal keeps what happened; only the basis and the date consent came back are added' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.safeguarding_consent_guard() from public, anon, authenticated;

do $guards$
declare
  t text;
begin
  foreach t in array array['safeguarding_consent_withdrawals', 'safeguarding_consent_events'] loop
    execute format('drop trigger if exists %I on public.%I', t || '_guard', t);
    execute format('create trigger %I before insert or update or delete on public.%I for each row execute function public.safeguarding_consent_guard()', t || '_guard', t);
    execute format('drop trigger if exists %I on public.%I', t || '_no_truncate', t);
    execute format('create trigger %I before truncate on public.%I for each statement execute function public.safeguarding_policy_events_append_only()', t || '_no_truncate', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated, service_role', t);
  end loop;
end
$guards$;

-- 2. Where a tutor stands -------------------------------------------------------------------------------------------------------------------
create or replace function public.safeguarding_consent_state(p_tutor uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_w public.safeguarding_consent_withdrawals;
begin
  if exists (select 1 from public.safeguarding_authorisations a where a.tutor_id = p_tutor and a.withdrawn_at is null) then
    return jsonb_build_object('status', 'GRANTED', 'basis', 'CONSENT', 'blocks', false);
  end if;
  if not exists (select 1 from public.safeguarding_authorisations a where a.tutor_id = p_tutor) then
    return jsonb_build_object('status', 'NOT_PROVIDED', 'basis', null, 'blocks', false);
  end if;
  select * into v_w from public.safeguarding_consent_withdrawals w where w.tutor_id = p_tutor and w.restored_at is null;
  return jsonb_build_object('status', 'WITHDRAWN', 'basis', coalesce(v_w.basis, 'REVIEW_REQUIRED'),
                            'blocks', not exists (select 1 from public.safeguarding_processing_bases b where b.code = v_w.basis and b.approved_at is not null),
                            'withdrawn_at', v_w.withdrawn_at);
end;
$$;
revoke all on function public.safeguarding_consent_state(uuid) from public, anon, authenticated, service_role;

create or replace function public.safeguarding_consent_blocks(p_tutor uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((public.safeguarding_consent_state(p_tutor) ->> 'blocks')::boolean, false);
$$;
revoke all on function public.safeguarding_consent_blocks(uuid) from public, anon, authenticated, service_role;

-- 3. Nothing is prepared or submitted for a blocked tutor ----------------------------------------------------------------------------------
create or replace function public.safeguarding_case_consent_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.current_status is distinct from old.current_status
     and new.current_status in ('PREPARING_APPLICATIONS', 'SUBMITTED', 'AWAITING_AUTHORITY')
     and public.safeguarding_consent_blocks(new.tutor_id) then
    raise exception 'consent_withdrawn: this tutor withdrew consent. Record a lawful basis before an application is prepared or submitted.' using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke all on function public.safeguarding_case_consent_guard() from public, anon, authenticated, service_role;
drop trigger if exists safeguarding_cases_consent on public.safeguarding_cases;
create trigger safeguarding_cases_consent before update of current_status on public.safeguarding_cases
  for each row execute function public.safeguarding_case_consent_guard();

-- 4. Capabilities: as 20261224120000, plus the consent state; a blocked tutor may not accept or teach. State letter and checks are unchanged.
create or replace function public.safeguarding_capabilities_for(p_tutor uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_policy public.safeguarding_policy_versions;
  v_verified boolean;
  v_hold boolean;
  v_required text[];
  v_checks jsonb := '{}'::jsonb;
  v_counts jsonb := '{}'::jsonb;
  v_restricted boolean := false;
  v_all_required boolean := true;
  v_training_live boolean;
  v_restricted_pathway boolean;
  v_state text;
  v_check text;
  v_latest public.safeguarding_verification_decisions;
  v_count boolean;
  v_on boolean := public.safeguarding_enforcement_on();
  v_consent jsonb;
  v_blocked boolean;
begin
  if p_tutor is null or not exists (select 1 from public.tutor_profiles t where t.id = p_tutor) then
    return null;
  end if;
  v_consent := public.safeguarding_consent_state(p_tutor);
  v_blocked := coalesce((v_consent ->> 'blocks')::boolean, false);
  v_policy := public.safeguarding_current_policy();
  select coalesce(t.is_verified, false) into v_verified from public.tutor_profiles t where t.id = p_tutor;
  v_hold := public.profile_is_on_safety_hold(p_tutor) or public.account_is_closed(p_tutor);
  v_required := coalesce(array(select jsonb_array_elements_text(v_policy.applicable_screening_requirements -> 'teaching_requires')), '{}');
  v_training_live := coalesce((v_policy.training_requirements ->> 'course_gate_live')::boolean, false);
  v_restricted_pathway := coalesce(v_policy.restricted_adult_pathway_enabled, false)
                          and public.safeguarding_pathway_status('RESTRICTED_RECIPIENT_TUTORING') = 'APPROVED';

  foreach v_check in array array['CRIMINAL_BACKGROUND', 'NRSO', 'NCPR', 'CERTIFIED_IDENTITY'] loop
    select d.* into v_latest from public.safeguarding_verification_decisions d
     where d.tutor_id = p_tutor and d.check_type = v_check
     order by d.seq desc limit 1;
    v_count := v_latest.id is not null
      and v_latest.decision = 'VERIFIED'
      and (v_latest.renewal_due_at is null or v_latest.renewal_due_at > now())
      and v_policy.id is not null
      and case
            when v_check = 'CRIMINAL_BACKGROUND' then
              (v_policy.applicable_screening_requirements #> '{CRIMINAL_BACKGROUND,accepted_evidence}') ? coalesce(v_latest.evidence_kind, '')
            when v_check in ('NRSO', 'NCPR') then
              exists (select 1 from public.safeguarding_pathways p
                       where p.policy_version_id = v_policy.id and p.pathway_type = v_latest.pathway_type and p.status = 'APPROVED'
                         and p.register in (v_check, 'NRSO_AND_NCPR'))
            else true
          end;
    if v_latest.id is not null and (v_latest.decision in ('RESTRICTED', 'INELIGIBLE', 'RENEWAL_REQUIRED')
        or (v_latest.decision = 'VERIFIED' and v_latest.renewal_due_at is not null and v_latest.renewal_due_at <= now())) then
      v_restricted := true;
    end if;
    v_checks := v_checks || jsonb_build_object(v_check, coalesce(v_latest.decision, 'NOT_STARTED'));
    v_counts := v_counts || jsonb_build_object(v_check, v_count);
    if v_check = any (v_required) and not v_count then
      v_all_required := false;
    end if;
  end loop;

  v_state := case
    when v_hold then 'F'
    when not v_verified then 'A'
    when v_restricted then 'E'
    when v_policy.id is not null and v_all_required and not v_training_live then 'D'
    when v_restricted_pathway and (v_counts ->> 'CRIMINAL_BACKGROUND')::boolean then 'C'
    else 'B'
  end;

  return jsonb_build_object(
    'tutor_id', p_tutor,
    'enforcement_on', v_on,
    'policy_version', v_policy.version,
    'state', v_state,
    'consent', v_consent,
    'checks', v_checks,
    'checks_counting', v_counts,
    'required_checks', to_jsonb(v_required),
    'training_gate_live', v_training_live,
    -- CEO spec s8 matrix. Only can_accept_eligible_booking / can_teach_minor are ENFORCED (request gates, switch ON); the rest are
    -- computed now and enforced by later phases. A blocked consent withdraws the booking and teaching rows only (PM line 199 (c)).
    'capabilities', jsonb_build_object(
      'can_access_tutor_dashboard', v_state <> 'F',
      'can_edit_profile', v_state <> 'F',
      'can_complete_training', v_state <> 'F',
      'can_request_screening', v_state <> 'F',
      'can_set_availability', v_state <> 'F',
      'can_publish_profile', v_state in ('B', 'C', 'D'),
      'can_share_profile', v_state in ('B', 'C', 'D'),
      'can_accept_eligible_booking', v_state in ('C', 'D') and not v_blocked,
      'can_teach_eligible_adult', v_state in ('C', 'D') and not v_blocked,
      'can_teach_minor', v_state = 'D' and not v_blocked,
      'can_teach_other_protected_recipient', v_state = 'D' and not v_blocked,
      'can_join_booked_lesson', v_state in ('C', 'D') and not v_blocked,   -- a lesson under way is decided per lesson
      'can_contact_unapproved_recipient', false));
end;
$$;
revoke all on function public.safeguarding_capabilities_for(uuid) from public, anon, authenticated;

-- 4a. Is this booked lesson held back by a withdrawal? True only with enforcement ON, for a lesson that was still to start when consent was
--     withdrawn and was booked before it came back. While consent is withdrawn: yes. After it came back: yes until the tutor is eligible
--     again on the checks on record (accepting again restores nothing by itself).
create or replace function public.safeguarding_lesson_blocked(p_session uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.safeguarding_enforcement_on() and exists (
    select 1
      from public.sessions s
      join public.safeguarding_consent_withdrawals w on w.tutor_id = s.tutor_id
     where s.id = p_session
       and s.status in ('scheduled', 'pending_confirmation')
       and s.scheduled_start > w.withdrawn_at                       -- a lesson already under way at the withdrawal is not cut off for it
       and s.created_at <= coalesce(w.restored_at, 'infinity'::timestamptz)      -- booked before consent came back
       and (public.safeguarding_consent_blocks(s.tutor_id)
            or (w.restored_at is not null
                and not coalesce((public.safeguarding_capabilities_for(s.tutor_id) -> 'capabilities' ->> 'can_accept_eligible_booking')::boolean, false))));
$$;
revoke all on function public.safeguarding_lesson_blocked(uuid) from public, anon, authenticated, service_role;

create or replace function public.safeguarding_flag_affected_lessons(p_withdrawal uuid)
returns integer
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  w public.safeguarding_consent_withdrawals;
  s record;
  v_name text;
  v_free boolean;
  n integer := 0;
begin
  select * into w from public.safeguarding_consent_withdrawals x where x.id = p_withdrawal;
  if w.id is null or not public.safeguarding_enforcement_on() then
    return 0;
  end if;
  select coalesce(nullif(btrim(pr.full_name), ''), 'your tutor') into v_name from public.profiles pr where pr.id = w.tutor_id;
  for s in
    select x.id, x.student_id, x.booked_by_profile_id, x.scheduled_start from public.sessions x
     where x.tutor_id = w.tutor_id and x.scheduled_start > now() and public.safeguarding_lesson_blocked(x.id)
       and not exists (select 1 from public.safeguarding_consent_events e
                        where e.withdrawal_id = w.id and e.event = 'LESSON_AFFECTED' and e.detail ->> 'session' = x.id::text)
     order by x.scheduled_start
  loop
    v_free := exists (select 1 from public.session_requests r where r.resulting_session_id = s.id and r.payment_status = 'free');
    -- neutral on purpose: nothing about screening, consent or checks reaches the family
    insert into public.notifications (profile_id, type, title, body, related_session_id)
    select distinct p, 'safeguarding_lesson', 'A lesson cannot go ahead as booked',
           'Your lesson with ' || v_name || ' on ' || to_char(s.scheduled_start at time zone 'Africa/Johannesburg', 'FMDy FMDD Mon "at" HH24:MI') || ' SAST'
           || ' cannot go ahead as booked. You can cancel it' || case when v_free then '' else ' for a full refund' end
           || ' and book another tutor. If nothing changes, it is cancelled' || case when v_free then '' else ' and refunded in full' end || ' at its start time.', s.id
      from unnest(array[s.student_id, s.booked_by_profile_id]) as p where p is not null;
    insert into public.safeguarding_consent_events (tutor_id, withdrawal_id, event, actor, detail)
    values (w.tutor_id, w.id, 'LESSON_AFFECTED', null, jsonb_build_object('session', s.id, 'start', s.scheduled_start));
    n := n + 1;
  end loop;
  return n;
end;
$$;
revoke all on function public.safeguarding_flag_affected_lessons(uuid) from public, anon, authenticated, service_role;

-- 4b. The values that are kept apart (amendment section 7). No single flag stands for all of them.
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
    'application_status', coalesce(v_case.current_status, 'NONE'));
end;
$$;
revoke all on function public.safeguarding_dimensions(uuid) from public, anon, authenticated, service_role;

-- 5. Withdrawing ----------------------------------------------------------------------------------------------------------------------------
create or replace function public.safeguarding_withdraw_consent(p_tutor uuid, p_actor uuid, p_method text, p_note text)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_auth uuid;
  v_case public.safeguarding_cases%rowtype;
  v_id uuid;
  v_upcoming integer;
  v_name text;
  v_on boolean := public.safeguarding_enforcement_on();
begin
  perform pg_advisory_xact_lock(hashtextextended('safeguarding_form:' || p_tutor::text, 0));
  select a.id into v_auth from public.safeguarding_authorisations a where a.tutor_id = p_tutor and a.withdrawn_at is null order by a.accepted_at desc limit 1;
  if v_auth is null then
    raise exception 'not_accepted: there is no authorisation to withdraw' using errcode = '55000';
  end if;
  select * into v_case from public.safeguarding_cases c where c.tutor_id = p_tutor for update;
  update public.safeguarding_authorisations set withdrawn_at = now() where tutor_id = p_tutor and withdrawn_at is null;
  insert into public.safeguarding_consent_withdrawals (tutor_id, case_id, authorisation_id, method, recorded_by, method_note, case_status_at_withdrawal, already_submitted)
  values (p_tutor, v_case.id, v_auth, p_method, p_actor, p_note, v_case.current_status,
          v_case.current_status in ('SUBMITTED', 'AWAITING_AUTHORITY', 'ADDITIONAL_INFORMATION_REQUIRED', 'CONFIDENTIAL_REVIEW', 'COMPLETED')
            or v_case.submitted_at is not null)
  returning id into v_id;
  select count(*) into v_upcoming from public.sessions s
   where s.tutor_id = p_tutor and s.status in ('scheduled', 'pending_confirmation') and s.scheduled_start > now();
  insert into public.safeguarding_consent_events (tutor_id, withdrawal_id, event, actor, detail)
  values (p_tutor, v_id, 'WITHDRAWN', p_actor, jsonb_build_object('method', p_method, 'case_status', v_case.current_status, 'upcoming_lessons', v_upcoming));

  select coalesce(nullif(btrim(pr.full_name), ''), 'A tutor') into v_name from public.profiles pr where pr.id = p_tutor;
  insert into public.notifications (profile_id, type, title, body)
  select a.id, 'safeguarding_consent_withdrawn', 'A tutor withdrew screening consent',
         v_name || ' (' || v_case.internal_case_reference || ') withdrew consent. Upcoming lessons: ' || v_upcoming
         || '. See Consent withdrawals in the admin app.'
    from public.admin_profiles a where a.is_active and a.admin_role::text in ('verification_officer', 'super_admin');
  insert into public.notifications (profile_id, type, title, body)
  values (p_tutor, 'safeguarding_consent', 'Screening consent withdrawn',
          case when v_on then
            -- the CEO's words, amendment section 8
            E'Your screening consent has been withdrawn. Tutorlage cannot currently complete or rely upon all verification requirements necessary for your tutoring services. Your ability to accept new bookings has therefore been restricted.\n\nYour account, qualifications, pricing level and legitimately earned payments are unaffected.\n\nYou may provide renewed authorisation if you wish to resume the applicable verification process.'
          else 'Your screening consent is withdrawn and we have stopped screening steps that rely on it. You can give consent again under Settings.' end);
  perform public.safeguarding_flag_affected_lessons(v_id);
  return v_id;
end;
$$;
revoke all on function public.safeguarding_withdraw_consent(uuid, uuid, text, text) from public, anon, authenticated, service_role;

-- 6. What the tutor sees in Settings. Open to a tutor who has ever accepted, whether or not the form is open (PM line 199 (b), (d)).
create or replace function public.my_safeguarding_consent()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tutor uuid := auth.uid();
  v_auth public.safeguarding_authorisations%rowtype;
  v_text public.safeguarding_authorisation_texts%rowtype;
  v_now public.safeguarding_authorisation_texts%rowtype;
  v_case public.safeguarding_cases%rowtype;
  v_state jsonb;
  v_caps jsonb;
  v_done boolean;
  v_on boolean := public.safeguarding_enforcement_on();
begin
  if v_tutor is null then
    return jsonb_build_object('show', false);
  end if;
  select * into v_auth from public.safeguarding_authorisations a where a.tutor_id = v_tutor order by (a.withdrawn_at is null) desc, a.accepted_at desc limit 1;
  if v_auth.id is null then
    return jsonb_build_object('show', false);
  end if;
  -- the exact stored wording of the version that was accepted
  select * into v_text from public.safeguarding_authorisation_texts t where t.version = v_auth.authorisation_version;
  select * into v_now from public.safeguarding_authorisation_texts t where t.status = 'APPROVED' order by t.version desc limit 1;
  select * into v_case from public.safeguarding_cases c where c.tutor_id = v_tutor;
  v_state := public.safeguarding_consent_state(v_tutor);
  v_caps := public.safeguarding_capabilities_for(v_tutor);
  v_done := coalesce((select bool_and((v_caps -> 'checks_counting' ->> k.check_type)::boolean) from jsonb_array_elements_text(v_caps -> 'required_checks') as k(check_type)), false);
  return jsonb_build_object(
    'show', true,
    'status', v_state ->> 'status',
    'version', v_auth.authorisation_version,
    'accepted_at', v_auth.accepted_at,
    'typed_full_name', v_auth.typed_full_name,
    'withdrawn_at', v_auth.withdrawn_at,
    'title', v_text.title,
    'body', v_text.body,
    -- plain words only: never a finding, a decision or an officer's note
    'screening', case
      when v_done then 'Completed'
      when v_case.current_status = 'AWAITING_FINGERPRINT_REPORT' then 'Waiting for your fingerprint report'
      when v_case.current_status = 'INFORMATION_RECEIVED' then 'Information received, not yet checked'
      when v_case.current_status in ('PREPARING_APPLICATIONS', 'SUBMITTED', 'AWAITING_AUTHORITY', 'ADDITIONAL_INFORMATION_REQUIRED') then 'In progress'
      when v_case.current_status = 'CONFIDENTIAL_REVIEW' then 'Under review'
      when v_case.current_status in ('COMPLETED', 'CLOSED') then initcap(v_case.current_status)
      else 'Not completed'
    end,
    'review', case when v_state ->> 'status' <> 'WITHDRAWN' then null
                   when v_state ->> 'basis' = 'REVIEW_REQUIRED' then 'WAITING'
                   when v_state ->> 'basis' = 'NONE' then 'NO_BASIS'
                   else 'CAN_RELY' end,
    'restricted', v_on and coalesce((v_state ->> 'blocks')::boolean, false),
    'current', case when v_now.version is null then null else jsonb_build_object('version', v_now.version, 'title', v_now.title, 'body', v_now.body) end);
end;
$$;
revoke all on function public.my_safeguarding_consent() from public, anon;
grant execute on function public.my_safeguarding_consent() to authenticated;

create or replace function public.withdraw_my_safeguarding_consent()
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not exists (select 1 from public.tutor_profiles t where t.id = auth.uid()) then
    raise exception 'not_a_tutor: only a tutor can do this' using errcode = '42501';
  end if;
  perform public.safeguarding_withdraw_consent(auth.uid(), auth.uid(), 'ACCOUNT_SETTINGS', null);
  return public.my_safeguarding_consent();
end;
$$;
revoke all on function public.withdraw_my_safeguarding_consent() from public, anon;
grant execute on function public.withdraw_my_safeguarding_consent() to authenticated;

-- 7. Accepting again restores consent. As 20261225130000, except: a tutor who has accepted before may do so while the form is closed, and an
--    open withdrawal is closed. No decision is written or removed, so checks already made are not repeated.
create or replace function public.accept_my_safeguarding_authorisation(p_version integer, p_typed_full_name text, p_confirm_accurate boolean,
                                                                       p_accept_authorisation boolean)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tutor uuid := auth.uid();
  t public.safeguarding_authorisation_texts%rowtype;
  v_case uuid;
  v_name text := btrim(regexp_replace(coalesce(p_typed_full_name, ''), '\s+', ' ', 'g'));
  v_account text;
  v_policy integer := (public.safeguarding_current_policy()).version;
  v_row public.safeguarding_authorisations%rowtype;
  v_withdrawal uuid;
begin
  if v_tutor is null or not exists (select 1 from public.tutor_profiles x where x.id = v_tutor)
     or not exists (select 1 from public.safeguarding_authorisations a where a.tutor_id = v_tutor) then
    v_tutor := public.safeguarding_form_caller();   -- a first acceptance needs the form open, as before
  end if;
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

  update public.safeguarding_consent_withdrawals set restored_at = now(), restored_authorisation_id = v_row.id
   where tutor_id = v_tutor and restored_at is null
  returning id into v_withdrawal;
  if v_withdrawal is not null then
    insert into public.safeguarding_consent_events (tutor_id, withdrawal_id, event, actor, detail)
    values (v_tutor, v_withdrawal, 'RESTORED', auth.uid(), jsonb_build_object('version', t.version));
    insert into public.notifications (profile_id, type, title, body)
    select a.id, 'safeguarding_consent_restored', 'A tutor gave screening consent again', coalesce(v_account, 'A tutor') || ' accepted the authorisation again.'
      from public.admin_profiles a where a.is_active and a.admin_role::text in ('verification_officer', 'super_admin');
    insert into public.notifications (profile_id, type, title, body)
    values (v_tutor, 'safeguarding_consent', 'Screening consent given again',
            'Your screening authorisation is in place again. What you may do is worked out again from the checks on record; checks that are still valid are not repeated.');
    -- a lesson the family was told about goes ahead only if the tutor is eligible again
    insert into public.notifications (profile_id, type, title, body, related_session_id)
    select distinct p, 'safeguarding_lesson', 'Your lesson can go ahead as booked',
           'Your lesson on ' || to_char(s.scheduled_start at time zone 'Africa/Johannesburg', 'FMDy FMDD Mon "at" HH24:MI') || ' SAST' || ' can go ahead as booked.', s.id
      from public.safeguarding_consent_events e
      join public.sessions s on s.id = (e.detail ->> 'session')::uuid
      cross join lateral unnest(array[s.student_id, s.booked_by_profile_id]) as p
     where e.withdrawal_id = v_withdrawal and e.event = 'LESSON_AFFECTED' and p is not null
       and s.status in ('scheduled', 'pending_confirmation') and s.scheduled_start > now() and not public.safeguarding_lesson_blocked(s.id);
  end if;
  return jsonb_build_object('version', v_row.authorisation_version, 'accepted_at', v_row.accepted_at, 'typed_full_name', v_row.typed_full_name,
                            'matches_account', v_row.typed_name_matches_account);
end;
$$;
revoke all on function public.accept_my_safeguarding_authorisation(integer, text, boolean, boolean) from public, anon;
grant execute on function public.accept_my_safeguarding_authorisation(integer, text, boolean, boolean) to authenticated;

-- 8. The officers ----------------------------------------------------------------------------------------------------------------------------
create or replace function public.admin_record_safeguarding_withdrawal(p_tutor uuid, p_note text)
returns uuid
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_note, ''))) < 10 then
    raise exception 'Say how and when the tutor told us' using errcode = '22023';
  end if;
  return public.safeguarding_withdraw_consent(p_tutor, auth.uid(), 'CONTACTED_TUTORLAGE', btrim(p_note));
end;
$$;
revoke all on function public.admin_record_safeguarding_withdrawal(uuid, text) from public, anon;
grant execute on function public.admin_record_safeguarding_withdrawal(uuid, text) to authenticated;

create or replace function public.admin_record_safeguarding_basis(p_withdrawal uuid, p_basis text, p_reason text)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  w public.safeguarding_consent_withdrawals;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_on boolean := public.safeguarding_enforcement_on();
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if p_basis is null or (p_basis <> 'NONE' and not exists (select 1 from public.safeguarding_processing_bases b where b.code = p_basis and b.approved_at is not null)) then
    raise exception 'Choose the basis. Only an approved basis can be recorded.' using errcode = '22023';
  end if;
  if char_length(v_reason) not between 10 and 1000 then
    raise exception 'Write the reason (10 to 1000 characters)' using errcode = '22023';
  end if;
  select * into w from public.safeguarding_consent_withdrawals x where x.id = p_withdrawal for update;
  if w.id is null or w.restored_at is not null then
    raise exception 'This withdrawal is no longer open' using errcode = '55000';
  end if;
  update public.safeguarding_consent_withdrawals
     set basis = p_basis, basis_reason = v_reason, basis_recorded_by = auth.uid(), basis_recorded_at = now()
   where id = w.id;
  insert into public.safeguarding_consent_events (tutor_id, withdrawal_id, event, actor, detail)
  values (w.tutor_id, w.id, 'BASIS_RECORDED', auth.uid(), jsonb_build_object('basis', p_basis, 'reason', v_reason, 'before', w.basis));
  insert into public.notifications (profile_id, type, title, body)
  values (w.tutor_id, 'safeguarding_consent', 'We reviewed your consent withdrawal',
          case when p_basis <> 'NONE' then 'We may still lawfully rely on your screening, so your teaching permissions stay as they were.'
               when v_on then 'You cannot take new bookings. You may give your authorisation again under Settings.'
               else 'Screening cannot go further until you give your consent again under Settings.' end);
  return jsonb_build_object('id', w.id, 'basis', p_basis);
end;
$$;
revoke all on function public.admin_record_safeguarding_basis(uuid, text, text) from public, anon;
grant execute on function public.admin_record_safeguarding_basis(uuid, text, text) to authenticated;

create or replace function public.admin_safeguarding_withdrawals()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', w.id, 'tutor_id', w.tutor_id, 'tutor_name', pr.full_name, 'reference', c.internal_case_reference,
             'withdrawn_at', w.withdrawn_at, 'method', w.method, 'method_note', w.method_note,
             'already_submitted', w.already_submitted, 'case_status', c.current_status,
             'basis', w.basis, 'basis_reason', w.basis_reason,
             'basis_recorded_at', w.basis_recorded_at, 'basis_recorded_by', nullif(btrim(concat_ws(' ', a.first_name, a.surname)), ''),
             'restored_at', w.restored_at,
             'dimensions', public.safeguarding_dimensions(w.tutor_id),
             'approved_bases', coalesce((select jsonb_agg(jsonb_build_object('code', b.code, 'label', b.label) order by b.code)
                                           from public.safeguarding_processing_bases b where b.approved_at is not null), '[]'::jsonb),
             'affected_lessons', (select count(*) from public.sessions s where s.tutor_id = w.tutor_id and public.safeguarding_lesson_blocked(s.id)),
             'upcoming', coalesce((select jsonb_agg(s.scheduled_start order by s.scheduled_start) from public.sessions s
                                    where s.tutor_id = w.tutor_id and s.status in ('scheduled', 'pending_confirmation') and s.scheduled_start > now()), '[]'::jsonb),
             'stopped_lessons', (select count(*) from public.safeguarding_consent_events e where e.withdrawal_id = w.id and e.event = 'LESSON_STOPPED'))
           order by (w.restored_at is not null), (w.basis <> 'REVIEW_REQUIRED'), w.withdrawn_at desc)
      from public.safeguarding_consent_withdrawals w
      join public.safeguarding_cases c on c.id = w.case_id
      join public.profiles pr on pr.id = w.tutor_id
      left join public.admin_profiles a on a.id = w.basis_recorded_by), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_safeguarding_withdrawals() from public, anon;
grant execute on function public.admin_safeguarding_withdrawals() to authenticated;

-- 9. No money is taken for a booking with a blocked tutor (switch ON only). wallet_hold_for_request is where every credit hold is made.
do $patch$
declare
  v_def text := pg_get_functiondef('public.wallet_hold_for_request(uuid, uuid, integer)'::regprocedure);
  v_old text := E'begin\n  begin\n    v_id := public.wallet_post(';
  v_new text := E'begin\n  -- SAFEGUARDING CONSENT (PM line 199 (c)): refused before any money is held. The words say nothing about why.\n'
    || E'  if public.safeguarding_enforcement_on() and exists (select 1 from public.session_requests r\n'
    || E'       where r.id = p_request and r.requested_tutor_id is not null and public.safeguarding_consent_blocks(r.requested_tutor_id)) then\n'
    || E'    raise exception ''This tutor cannot be booked right now. Choose another tutor, or try again later.'' using errcode = ''55000'';\n'
    || E'  end if;\n  begin\n    v_id := public.wallet_post(';
begin
  v_def := replace(v_def, E'\r\n', E'\n');
  if position('safeguarding_consent_blocks' in v_def) > 0 then
    return;
  end if;
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'patch of wallet_hold_for_request: the expected lines were not found once';
  end if;
  execute replace(v_def, v_old, v_new);
end
$patch$;

-- 9a. A held lesson has no room (the message is the ordinary one for a closed room), and the family cancels it without forfeit ----------------
do $patch$
declare
  v record;
  v_def text;
begin
  for v in
    select * from (values
      ('public.video_room_enter(uuid, uuid, uuid)',
       E'      raise exception ''room_closed'';\n    end if;\n  end if;\n',
       E'      raise exception ''room_closed'';\n    end if;\n    -- SAFEGUARDING CONSENT (PM line 200 (a)): a lesson held back by a withdrawal has no room. One under way is not touched.\n    if public.safeguarding_lesson_blocked(r.session_id) then\n      raise exception ''room_closed'';\n    end if;\n  end if;\n'),
      ('public.cancel_session(uuid, text, boolean)',
       E'public.late_cancel_rule_applies(v_request.id) then',
       E'public.late_cancel_rule_applies(v_request.id) and not public.safeguarding_lesson_blocked(p_session_id) then'),
      ('public.cancel_session(uuid, text, boolean)',
       E'  if not v_by_tutor then\n    select coalesce((select (setting_value',
       E'  if not v_by_tutor and not public.safeguarding_lesson_blocked(p_session_id) then\n    select coalesce((select (setting_value'),
      ('public.my_cancel_terms(uuid[])',
       E'select public.late_cancel_rule_applies(r.id) as applies',
       E'select public.late_cancel_rule_applies(r.id) and not public.safeguarding_lesson_blocked(s.id) as applies')
    ) as t(sig, old, new)
  loop
    v_def := replace(pg_get_functiondef(v.sig::regprocedure), E'\r\n', E'\n');
    if position(v.new in v_def) > 0 then
      continue;
    end if;
    if (length(v_def) - length(replace(v_def, v.old, ''))) / length(v.old) <> 1 then
      raise exception 'patch of %: the expected lines were not found once', v.sig;
    end if;
    execute replace(v_def, v.old, v.new);
  end loop;
end
$patch$;

-- 10. A lesson still blocked at its start time does not start, and is refunded in full ------------------------------------------------------
create or replace function public.safeguarding_stop_lesson(p_session uuid, p_withdrawal uuid)
returns text
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  s record;
  r record;
  v_money text := '';
  v_refunded boolean := false;
begin
  select id, student_id, tutor_id, status, scheduled_start, booked_by_profile_id into s from public.sessions where id = p_session for update;
  if s.id is null or s.status not in ('scheduled', 'pending_confirmation') then
    return 'skipped';
  end if;
  select * into r from public.session_requests where resulting_session_id = p_session for update;
  -- the same three refunds as a closing account makes (closure_cancel_session), for the whole price whatever the notice
  if r.id is not null and r.payment_status = 'free' then
    update public.session_requests set status = 'cancelled' where id = r.id and status <> 'cancelled';
    v_money := ' It was a free lesson, so there is nothing to refund.';
  elsif r.id is not null and r.payment_status = 'wallet_paid' then
    if r.wallet_hold_rand > 0 then
      perform public.wallet_post(r.requested_by_profile_id, 'refund', r.wallet_hold_rand, 0, 'refund:' || p_session, null,
                                 'Lesson cancelled by Tutorlage', r.id, p_session);
      v_refunded := true;
    end if;
    update public.session_requests set status = 'cancelled', payment_status = 'wallet_refunded' where id = r.id;
    v_money := ' The full price is back in your credit.';
  elsif r.id is not null and r.payment_status = 'paid' then
    perform public.closure_refund(r.id, 'cancelled');
    v_refunded := true;
    v_money := ' Your payment is being refunded in full. Once Paystack has processed it, it can take up to 10 business days to reach your account.';
  else
    if r.id is not null then
      update public.session_requests set status = 'cancelled' where id = r.id and status <> 'cancelled';
    end if;
    perform public.notify_active_admins('safeguarding_lesson_unpaid', 'A cancelled lesson had nothing to refund',
      'Session ' || p_session || ' was cancelled after a consent withdrawal but no paid request was found for it. Please check it.', p_session);
  end if;
  update public.sessions set status = 'cancelled_by_tutor'::public.session_status where id = p_session;
  update public.video_rooms set ended_at = now() where session_id = p_session and ended_at is null;
  -- the family is told what happens to their money, never why the tutor cannot teach
  insert into public.notifications (profile_id, type, title, body, related_session_id)
  select distinct p, 'session_cancelled', 'A lesson was cancelled', 'Tutorlage cancelled this lesson: the tutor cannot give it at the moment.' || v_money, p_session
    from unnest(array[s.student_id, s.booked_by_profile_id]) as p where p is not null;
  insert into public.notifications (profile_id, type, title, body, related_session_id)
  values (s.tutor_id, 'safeguarding_consent', 'A lesson did not go ahead',
          'This lesson was cancelled and the family refunded in full, because your screening consent was withdrawn and your eligibility has not been re-established.', p_session);
  insert into public.safeguarding_consent_events (tutor_id, withdrawal_id, event, actor, detail)
  values (s.tutor_id, p_withdrawal, 'LESSON_STOPPED', null, jsonb_build_object('session', p_session, 'start', s.scheduled_start, 'refunded', v_refunded));
  return case when v_refunded then 'refunded' else 'cancelled' end;
end;
$$;
revoke all on function public.safeguarding_stop_lesson(uuid, uuid) from public, anon, authenticated, service_role;

create or replace function public.safeguarding_stop_blocked_lessons()
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  x record;
  v_done integer := 0;
  v_errors integer := 0;
begin
  if not public.safeguarding_enforcement_on() then
    return jsonb_build_object('stopped', 0, 'errors', 0);
  end if;
  -- lessons not yet told about (made after the withdrawal, or enforcement switched on since)
  for x in select w.id as withdrawal_id from public.safeguarding_consent_withdrawals w where w.restored_at is null loop
    begin
      perform public.safeguarding_flag_affected_lessons(x.withdrawal_id);
    exception when others then
      raise warning 'safeguarding_flag_affected_lessons %: %', x.withdrawal_id, sqlerrm;
    end;
  end loop;
  for x in
    select s.id as session_id,
           (select w.id from public.safeguarding_consent_withdrawals w where w.tutor_id = s.tutor_id order by (w.restored_at is null) desc, w.withdrawn_at desc limit 1) as withdrawal_id
      from public.sessions s
     where s.status in ('scheduled', 'pending_confirmation')
       and s.scheduled_start <= now() + interval '1 minute'
       and s.scheduled_start > now() - interval '30 minutes'     -- never a lesson of days ago
       and public.safeguarding_lesson_blocked(s.id)              -- held by a withdrawal, never one already under way at it
     order by s.scheduled_start
     limit 100
  loop
    begin
      if public.safeguarding_stop_lesson(x.session_id, x.withdrawal_id) <> 'skipped' then
        v_done := v_done + 1;
      end if;
    exception when others then
      raise warning 'safeguarding_stop_lesson %: %', x.session_id, sqlerrm;
      -- the job runs every minute: the admins are told once per lesson, not thirty times
      if not exists (select 1 from public.safeguarding_consent_events e where e.withdrawal_id = x.withdrawal_id
                        and e.event = 'LESSON_STOP_FAILED' and e.detail ->> 'session' = x.session_id::text) then
        v_errors := v_errors + 1;
        insert into public.safeguarding_consent_events (tutor_id, withdrawal_id, event, actor, detail)
        select w.tutor_id, w.id, 'LESSON_STOP_FAILED', null, jsonb_build_object('session', x.session_id, 'error', left(sqlerrm, 300))
          from public.safeguarding_consent_withdrawals w where w.id = x.withdrawal_id;
      end if;
    end;
  end loop;
  if v_errors > 0 then
    perform public.notify_active_admins('safeguarding_lesson_error', 'A lesson could not be cancelled',
      v_errors || ' lesson(s) of a tutor who withdrew consent could not be cancelled and refunded. Please check Screening withdrawals now.');
  end if;
  return jsonb_build_object('stopped', v_done, 'errors', v_errors);
end;
$$;
revoke all on function public.safeguarding_stop_blocked_lessons() from public, anon, authenticated, service_role;

do $cron$
begin
  perform cron.schedule('safeguarding-blocked-lessons', '* * * * *', 'select public.safeguarding_stop_blocked_lessons();');
end
$cron$;

-- 11. Three years after closing, the consent history goes with the rest (as 20261225150000, plus these two tables, first) --------------------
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
  if exists (select 1 from public.tutor_verification_documents d where d.tutor_id = p_tutor and d.case_id is not null) then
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
  delete from public.safeguarding_cases where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  return n_all;
end;
$$;
revoke all on function public.safeguarding_delete_records_if_due(uuid) from public, anon, authenticated, service_role;
