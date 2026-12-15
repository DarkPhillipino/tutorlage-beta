-- SAFEGUARDING PHASE 1 (PM lines 177 to 181), migration 3 of 5: the central capability service (CEO spec s6 to s8; change order s71).
--
-- `safeguarding_capabilities_for(tutor)` derives, from server data only, the tutor's operating state and what they may do:
--   F  suspended      a safety hold or a closed account (CEO spec s7 State F)
--   A  registered     not yet approved (tutor_profiles.is_verified is false)
--   E  restricted     the latest decision on any check is RESTRICTED, INELIGIBLE or RENEWAL_REQUIRED, or a VERIFIED one is past renewal_due_at
--   D  completed      every check the current policy requires (v1: criminal background, NRSO, NCPR) has a counting VERIFIED decision
--                     (and the course, once the policy says its gate is live; v1 says not yet, plan D10 and Q2)
--   C  restricted teaching   only when the policy enables the restricted adult pathway AND its pathway is APPROVED AND criminal background
--                     counts; policy v1 disables it, so no tutor is in C (CEO spec s7: "keep this state unavailable ... until approved")
--   B  profile eligible      everyone else who is approved
-- A decision COUNTS only if it is the latest for that check, VERIFIED, not past renewal, and (NRSO, NCPR) rests on a pathway the current
-- policy APPROVES, or (criminal background) on evidence the current policy accepts. A pathway approval marks no check done (PM line 180).
--
-- `safeguarding_booking_problem(tutor)` is what the request gates call instead of `police_clearance_problem` (next migration):
--   switch OFF: exactly police_clearance_problem(tutor), so behaviour is today's;
--   switch ON : null when the tutor may teach a minor (state D), else 'safeguarding_suspended' (F) or 'safeguarding_not_eligible'.
--   Until recipients exist (phase 5b) every request is treated as one for a minor: an unknown or unverified age counts as under 18 (s28).
--
-- Nobody can change their own capabilities: everything is computed; nothing is stored. Additive only.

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
begin
  if p_tutor is null or not exists (select 1 from public.tutor_profiles t where t.id = p_tutor) then
    return null;
  end if;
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
    'checks', v_checks,
    'checks_counting', v_counts,
    'required_checks', to_jsonb(v_required),
    'training_gate_live', v_training_live,
    -- CEO spec s8 matrix. Only can_accept_eligible_booking / can_teach_minor are ENFORCED in phase 1 (request gates, switch ON);
    -- the rest are computed now and enforced by later phases (rooms 5b, profile 5b, payouts unchanged).
    'capabilities', jsonb_build_object(
      'can_access_tutor_dashboard', v_state <> 'F',
      'can_edit_profile', v_state <> 'F',
      'can_complete_training', v_state <> 'F',
      'can_request_screening', v_state <> 'F',
      'can_set_availability', v_state <> 'F',
      'can_publish_profile', v_state in ('B', 'C', 'D'),
      'can_share_profile', v_state in ('B', 'C', 'D'),
      'can_accept_eligible_booking', v_state in ('C', 'D'),
      'can_teach_eligible_adult', v_state in ('C', 'D'),
      'can_teach_minor', v_state = 'D',
      'can_teach_other_protected_recipient', v_state = 'D',
      'can_join_booked_lesson', v_state in ('C', 'D'),
      'can_contact_unapproved_recipient', false));
end;
$$;
revoke all on function public.safeguarding_capabilities_for(uuid) from public, anon, authenticated;

-- The signed-in tutor's own capabilities (null for anyone who is not a tutor).
create or replace function public.my_safeguarding_capabilities()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select public.safeguarding_capabilities_for(auth.uid());
$$;
revoke all on function public.my_safeguarding_capabilities() from public, anon;
grant execute on function public.my_safeguarding_capabilities() to authenticated;

-- A tutor's capabilities for the safeguarding staff (the case screens of phase 4).
create or replace function public.admin_safeguarding_capabilities(p_tutor uuid)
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
  return public.safeguarding_capabilities_for(p_tutor);
end;
$$;
revoke all on function public.admin_safeguarding_capabilities(uuid) from public, anon;
grant execute on function public.admin_safeguarding_capabilities(uuid) to authenticated;

-- What the request gates ask (claim, accept, first-offer promo). OFF: today's police check, unchanged.
create or replace function public.safeguarding_booking_problem(p_tutor uuid)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_caps jsonb;
begin
  if not public.safeguarding_enforcement_on() then
    return public.police_clearance_problem(p_tutor);
  end if;
  v_caps := public.safeguarding_capabilities_for(p_tutor);
  if v_caps is null then
    return 'safeguarding_not_eligible';
  end if;
  if v_caps ->> 'state' = 'F' then
    return 'safeguarding_suspended';
  end if;
  if coalesce((v_caps #>> '{capabilities,can_teach_minor}')::boolean, false) then
    return null;
  end if;
  return 'safeguarding_not_eligible';
end;
$$;
revoke all on function public.safeguarding_booking_problem(uuid) from public, anon, authenticated;
