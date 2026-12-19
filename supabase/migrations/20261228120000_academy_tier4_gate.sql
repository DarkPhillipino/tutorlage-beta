-- Tutorlage Academy, D18: the Tier 4 gate (PM line 215 step 1). SWITCHED OFF. Not applied to any database by this commit.
--
-- WHAT IT IS. A tutor cannot be promoted INTO Tier 4 (levels 4A to 4D) unless an active, versioned Academy rule is satisfied. The rule is DATA
-- (academy_progression_policies), not code. The gate is a CAP inside the existing level recalculation, beside the stored ceiling. It is never a second
-- writer of current_sub_tier_id: the one UPDATE at the end of fn_recalculate_tutor_tier_engine is still the only place the level changes.
--
-- WHAT IS ADDED
--   * settings academy_tier4_gate_on (false) and academy_practical_scoring_live (false; the 1C scoring screen sets it true when it exists)
--   * academy_progression_policies (versioned rules) with ONE seeded rule, status 'proposed': Tier 4 needs course at08 passed plus teaching stage Established
--   * academy_tier_eligibility_snapshots (what the shadow check said, when, for whom; changes nothing)
--   * academy_tier_gate_calc / academy_tier_gate_outcome / academy_tier_eligibility (internal) and admin_academy_tier_eligibility,
--     admin_academy_tier_dry_run, admin_academy_progression_policies, admin_academy_save_policy, admin_academy_decide_policy, my_academy_tier4_note (callable)
--   * academy_tier4_gate_readiness() and a trigger that REFUSES academy_tier4_gate_on = true while no ACTIVE rule exists, a required course is not APPROVED,
--     the practical scoring path is not live, or the assessment engine is off (the cap lives in the engine only)
--   * the engine gets two small pieces (patched in place, each piece found exactly once or nothing changes): two variables and one block before the ceiling
--
-- RULES KEPT
--   * Switch OFF: the block is never entered; nothing changes for anyone (proved by the stage 4 equality run, before and after).
--   * Buying or enrolling never completes a course; completing a course never moves a level by itself (the ordinary criteria still apply).
--   * The cap applies ONLY when the ordinary result is Tier 4 AND the tutor's current level is below Tier 4: a tutor already in Tier 4 is never demoted by it,
--     whatever the rule says or whether any rule exists. Rating demotions work as before. A tutor held by the cap keeps the best level below Tier 4 they have earned.
--   * 'legacy' tutors keep what they hold; they are only held from a NEW grant into Tier 4, like everyone else (the seeded rule asks for Established).
--   * The credential floor (exam marker 4A, moderator 4B) is also capped while the switch is ON (PM to confirm: audit question 1).
--   * Not touched: prices, levels, ladder F, commission, the 9 Dec rating rule, the one-penalty rule, Module 7, the safeguarding tables, the legacy level function.
-- UNDO: drop the trigger, the functions and the three tables named above; set the engine back by re-running 20261223110200's engine body; delete the two settings.

-- 0. switches (both off) ---------------------------------------------------------------------------------------------------------------------------
insert into public.system_settings (setting_key, setting_value, description) values
  ('academy_tier4_gate_on', 'false'::jsonb, 'Tutorlage Academy: when true, a tutor cannot be newly promoted into Tier 4 unless the active Academy rule is satisfied. Cannot be set true while academy_tier4_gate_readiness() is not ready. Default false.'),
  ('academy_practical_scoring_live', 'false'::jsonb, 'Tutorlage Academy: the practical scoring screen exists and works (phase 1C). Set by the 1C release, never by hand. Default false.')
on conflict (setting_key) do nothing;

-- 1. the rules, versioned --------------------------------------------------------------------------------------------------------------------------
create table if not exists public.academy_progression_policies (
  id uuid primary key default gen_random_uuid(),
  target_tier integer not null check (target_tier = 4),
  version integer not null check (version > 0),
  required_course_codes text[] not null default '{}' check (required_course_codes <@ array['f01','f02','f03','f04','f05','f06','at01','at02','at03','at04','at05','at06','at07','at08']),
  required_teaching_stage text check (required_teaching_stage is null or required_teaching_stage in
    ('not_started', 'in_training', 'foundations_completed', 'competency_assessed', 'provisional', 'established')),
  effective_from timestamptz,
  status text not null default 'proposed' check (status in ('proposed', 'active', 'retired')),
  reason text,
  approved_by uuid references public.profiles(id) on delete set null,
  approved_at timestamptz,
  retired_by uuid references public.profiles(id) on delete set null,
  retired_at timestamptz,
  retire_reason text,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (target_tier, version),
  constraint academy_policy_active_is_approved check (status <> 'active' or (approved_by is not null and approved_at is not null and effective_from is not null
                                                                             and char_length(btrim(coalesce(reason, ''))) >= 10)),
  constraint academy_policy_not_empty check (cardinality(required_course_codes) > 0 or required_teaching_stage is not null)
);
create unique index if not exists academy_policy_one_active on public.academy_progression_policies (target_tier) where status = 'active';

-- the pilot recommendation (decision D18): status 'proposed'. The CEO changes it by saving a new version and activating it.
insert into public.academy_progression_policies (target_tier, version, required_course_codes, required_teaching_stage, status, reason)
select 4, 1, array['at08'], 'established', 'proposed',
       'Pilot proposal (PM, 18 Dec 2026): Tier 4 needs the Advanced course AT-08 passed and teaching stage Established. Not active until the CEO approves it.'
 where not exists (select 1 from public.academy_progression_policies p where p.target_tier = 4);

create table if not exists public.academy_tier_eligibility_snapshots (
  id bigint generated always as identity primary key,
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  target_tier integer not null,
  policy_id uuid references public.academy_progression_policies(id) on delete set null,
  outcome text not null check (outcome in ('ELIGIBLE', 'INELIGIBLE_REQUIRED_COURSE', 'PENDING_POLICY', 'PENDING_EVIDENCE')),
  reasons jsonb not null default '[]'::jsonb,
  taken_at timestamptz not null default now(),
  taken_by uuid references public.profiles(id) on delete set null
);
create index if not exists academy_tier_snapshots_tutor on public.academy_tier_eligibility_snapshots (tutor_id, taken_at desc);

alter table public.academy_progression_policies enable row level security;
alter table public.academy_tier_eligibility_snapshots enable row level security;
revoke all on public.academy_progression_policies, public.academy_tier_eligibility_snapshots from public, anon, authenticated, service_role;

-- 2. the check itself: reads only ------------------------------------------------------------------------------------------------------------------
-- 'passed' for a course means a completion with the practical task scored (practical_passed_at), on any version: completion evidence is never erased.
create or replace function public.academy_tier_gate_calc(p_tutor uuid, p_target integer default 4)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_pol public.academy_progression_policies;
  v_code text;
  v_comp record;
  v_title text;
  v_stage text;
  v_missing text[] := '{}';
  v_pending text[] := '{}';
  v_outcome text;
begin
  select * into v_pol from public.academy_progression_policies p
   where p.target_tier = p_target and p.status = 'active' and p.effective_from <= now() order by p.version desc limit 1;
  if v_pol.id is null then
    return jsonb_build_object('outcome', 'PENDING_POLICY', 'policy_id', null,
      'reasons', jsonb_build_array(case when exists (select 1 from public.academy_progression_policies p where p.target_tier = p_target and p.status = 'proposed')
                                        then 'The rule for this level is proposed and has not been approved yet.'
                                        else 'There is no rule for this level yet.' end));
  end if;
  foreach v_code in array v_pol.required_course_codes loop
    select c.* into v_comp from public.academy_course_completions c where c.tutor_id = p_tutor and c.course_code = v_code
     order by (c.practical_passed_at is not null) desc, c.knowledge_passed_at desc limit 1;
    select coalesce((select v.title from public.academy_course_versions v where v.course_code = v_code order by (v.status = 'APPROVED') desc, v.version desc limit 1), upper(v_code)) into v_title;
    if v_comp.id is null then
      v_missing := v_missing || ('Level 4 needs the Advanced course "' || v_title || '"; it has not been completed yet.')::text;
    elsif v_comp.practical_passed_at is null then
      v_pending := v_pending || ('The course "' || v_title || '" is complete; its practical task has not been scored yet.')::text;
    end if;
  end loop;
  if v_pol.required_teaching_stage is not null then
    select s.stage into v_stage from public.tutor_teaching_stage s where s.tutor_id = p_tutor;
    if v_stage is distinct from v_pol.required_teaching_stage then
      v_pending := v_pending || ('Level 4 needs the teaching stage "' || replace(v_pol.required_teaching_stage, '_', ' ') || '"; the tutor is at "' || replace(coalesce(v_stage, 'not started'), '_', ' ') || '".')::text;
    end if;
  end if;
  v_outcome := case when cardinality(v_missing) > 0 then 'INELIGIBLE_REQUIRED_COURSE' when cardinality(v_pending) > 0 then 'PENDING_EVIDENCE' else 'ELIGIBLE' end;
  return jsonb_build_object('outcome', v_outcome, 'policy_id', v_pol.id, 'reasons', to_jsonb(v_missing || v_pending));
end;
$$;
revoke all on function public.academy_tier_gate_calc(uuid, integer) from public, anon, authenticated, service_role;

create or replace function public.academy_tier_gate_outcome(p_tutor uuid, p_target integer default 4)
returns text language sql stable security definer set search_path = public as $$
  select public.academy_tier_gate_calc(p_tutor, p_target) ->> 'outcome'
$$;
revoke all on function public.academy_tier_gate_outcome(uuid, integer) from public, anon, authenticated, service_role;

-- the shadow check with a stored snapshot. It changes nothing about any level.
create or replace function public.academy_tier_eligibility(p_tutor uuid, p_target integer default 4)
returns jsonb language plpgsql security definer set search_path = public as $$
declare j jsonb := public.academy_tier_gate_calc(p_tutor, p_target);
begin
  insert into public.academy_tier_eligibility_snapshots (tutor_id, target_tier, policy_id, outcome, reasons, taken_by)
  values (p_tutor, p_target, (j ->> 'policy_id')::uuid, j ->> 'outcome', j -> 'reasons', auth.uid());
  return j;
end;
$$;
revoke all on function public.academy_tier_eligibility(uuid, integer) from public, anon, authenticated, service_role;

-- 3. the switch: refused while anything is missing ---------------------------------------------------------------------------------------------------
create or replace function public.academy_tier4_gate_readiness()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_missing text[] := '{}';
  v_pol public.academy_progression_policies;
  v_code text;
begin
  if not public.assessment_engine_on() then
    v_missing := v_missing || 'the level engine (assessment_engine_on) is off, so the cap would do nothing'::text;
  end if;
  select * into v_pol from public.academy_progression_policies p where p.target_tier = 4 and p.status = 'active' and p.effective_from <= now() order by p.version desc limit 1;
  if v_pol.id is null then
    v_missing := v_missing || 'no active rule for Tier 4'::text;
  else
    foreach v_code in array v_pol.required_course_codes loop
      if not exists (select 1 from public.academy_course_versions v where v.course_code = v_code and v.status = 'APPROVED') then
        v_missing := v_missing || ('required course ' || v_code || ' is not approved')::text;
      end if;
    end loop;
  end if;
  if not public.academy_switch('academy_practical_scoring_live') then
    v_missing := v_missing || 'the practical scoring path is not live'::text;
  end if;
  return jsonb_build_object('ready', cardinality(v_missing) = 0, 'missing', to_jsonb(v_missing));
end;
$$;
revoke all on function public.academy_tier4_gate_readiness() from public, anon, authenticated, service_role;
grant execute on function public.academy_tier4_gate_readiness() to service_role;

create or replace function public.academy_tier4_gate_switch_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.setting_key = 'academy_tier4_gate_on' and coalesce((new.setting_value #>> '{}')::boolean, false)
     and not coalesce((public.academy_tier4_gate_readiness() ->> 'ready')::boolean, false) then
    raise exception 'academy_tier4_gate_not_ready: %', public.academy_tier4_gate_readiness() ->> 'missing' using errcode = '55000';
  end if;
  return new;
end;
$$;
revoke all on function public.academy_tier4_gate_switch_guard() from public, anon, authenticated;
drop trigger if exists academy_tier4_gate_switch_guard on public.system_settings;
create trigger academy_tier4_gate_switch_guard before insert or update on public.system_settings
  for each row execute function public.academy_tier4_gate_switch_guard();

-- 4. the cap, patched into the engine in place -------------------------------------------------------------------------------------------------------
create or replace function public.academy_patch_function_text(p_sig regprocedure, p_marker text, p_old text[], p_new text[], p_count integer[])
returns void language plpgsql set search_path = public as $$
declare
  v_def text := pg_get_functiondef(p_sig);
  i integer;
  v_found integer;
begin
  if position(p_marker in v_def) > 0 then
    return;   -- already changed
  end if;
  for i in 1 .. array_length(p_old, 1) loop
    v_found := (length(v_def) - length(replace(v_def, p_old[i], ''))) / length(p_old[i]);
    if v_found <> p_count[i] then
      raise exception 'patch of % piece %: expected % place(s), found %', p_sig::text, i, p_count[i], v_found;
    end if;
    v_def := replace(v_def, p_old[i], p_new[i]);
  end loop;
  execute v_def;
end;
$$;

select public.academy_patch_function_text('public.fn_recalculate_tutor_tier_engine(uuid)'::regprocedure, 'academy_tier4_gate_on',
  array[
    $p$  v_window_failed boolean;
$p$,
    $p$  -- the stored ceiling: the lower of the ordinary result and the ceiling (one penalty per event); it beats the freeze and the credential floor
$p$],
  array[
    $p$  v_window_failed boolean;
  v_gate_cap record;
$p$,
    $p$  -- academy tier 4 gate (switch academy_tier4_gate_on): a NEW grant into Tier 4 needs the active Academy rule. A tutor already in Tier 4 is never touched here.
  -- A held tutor keeps the best level below Tier 4 they have earned (or the level they hold). Switch off: this block is never entered.
  if public.academy_switch('academy_tier4_gate_on') and v_target.tier_id >= 4
     and coalesce((select d0.tier_id from public.sub_tier_definitions d0 where d0.id = v_profile.current_sub_tier_id), 0) < 4
     and public.academy_tier_gate_outcome(p_tutor_id, 4) <> 'ELIGIBLE' then
    select d.id, d.tier_id, d.max_allowed_rate into v_gate_cap
    from public.sub_tier_definitions d
    where d.tier_id < 4
      and (d.id = v_profile.current_sub_tier_id
           or d.id = v_profile.credential_floor_sub_tier_id
           or (d.min_hours <= v_tier_hours
               and d.min_rating <= v_avg_rating
               and d.min_repeat_rate_pct <= v_repeat_rate
               and d.min_written_reviews <= v_reviews_count
               and d.min_distinct_students_uplift <= v_uplift_count
               and d.required_grade_uplift_pct <= v_avg_uplift))
    order by d.max_allowed_rate desc
    limit 1;
    if v_gate_cap.id is not null then
      v_target := v_gate_cap;
    end if;
  end if;

  -- the stored ceiling: the lower of the ordinary result and the ceiling (one penalty per event); it beats the freeze and the credential floor
$p$],
  array[1, 1]);

drop function public.academy_patch_function_text(regprocedure, text, text[], text[], integer[]);

-- 5. what the admin app and the tutor can call --------------------------------------------------------------------------------------------------------
create or replace function public.admin_academy_tier_eligibility(p_tutor uuid, p_target integer default 4)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if not exists (select 1 from public.tutor_profiles t where t.id = p_tutor) then
    raise exception 'unknown tutor' using errcode = '22023';
  end if;
  return public.academy_tier_eligibility(p_tutor, p_target);
end;
$$;
revoke all on function public.admin_academy_tier_eligibility(uuid, integer) from public, anon;
grant execute on function public.admin_academy_tier_eligibility(uuid, integer) to authenticated;

-- totals only, never names: what the gate would say about every tutor today (changes nothing, stores nothing)
create or replace function public.admin_academy_tier_dry_run(p_target integer default 4)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'target_tier', p_target,
    'gate_on', public.academy_switch('academy_tier4_gate_on'),
    'readiness', public.academy_tier4_gate_readiness(),
    'tutors', (select count(*) from public.tutor_profiles),
    'already_in_tier', (select count(*) from public.tutor_profiles t join public.sub_tier_definitions d on d.id = t.current_sub_tier_id where d.tier_id >= p_target),
    'legacy_stage', (select count(*) from public.tutor_teaching_stage s where s.stage = 'legacy'),
    'outcomes', coalesce((select jsonb_object_agg(o.outcome, o.n) from (
        select public.academy_tier_gate_outcome(t.id, p_target) as outcome, count(*) as n
          from public.tutor_profiles t join public.sub_tier_definitions d on d.id = t.current_sub_tier_id
         where d.tier_id < p_target group by 1) o), '{}'::jsonb),
    'note', 'Outcomes are for tutors below the target tier. Nothing was written. A tutor already in the tier is never changed by the gate.');
end;
$$;
revoke all on function public.admin_academy_tier_dry_run(integer) from public, anon;
grant execute on function public.admin_academy_tier_dry_run(integer) to authenticated;

create or replace function public.admin_academy_progression_policies()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'target_tier', p.target_tier, 'version', p.version, 'required_course_codes', to_jsonb(p.required_course_codes),
           'required_teaching_stage', p.required_teaching_stage, 'effective_from', p.effective_from, 'status', p.status, 'reason', p.reason,
           'approved_at', p.approved_at, 'retired_at', p.retired_at, 'retire_reason', p.retire_reason) order by p.target_tier, p.version desc)
         from public.academy_progression_policies p), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_academy_progression_policies() from public, anon;
grant execute on function public.admin_academy_progression_policies() to authenticated;

-- a new PROPOSED version (the rule is data: one line changes it). Super admin only. Nothing changes until a version is made active.
create or replace function public.admin_academy_save_policy(p_target integer, p_codes text[], p_stage text, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception 'invalid_field: say why in a sentence' using errcode = '22023';
  end if;
  insert into public.academy_progression_policies (target_tier, version, required_course_codes, required_teaching_stage, status, reason, created_by)
  values (p_target, coalesce((select max(p.version) from public.academy_progression_policies p where p.target_tier = p_target), 0) + 1,
          coalesce(p_codes, '{}'), nullif(p_stage, ''), 'proposed', btrim(p_reason), auth.uid())
  returning id into v_id;
  return v_id;
exception when check_violation then
  raise exception 'invalid_field: a rule needs at least one course or a teaching stage, with valid course codes and stage' using errcode = '22023';
end;
$$;
revoke all on function public.admin_academy_save_policy(integer, text[], text, text) from public, anon;
grant execute on function public.admin_academy_save_policy(integer, text[], text, text) to authenticated;

-- approve (proposed -> active, retiring the one before it) or retire. Super admin only; the reason is recorded.
create or replace function public.admin_academy_decide_policy(p_id uuid, p_status text, p_reason text, p_effective_from timestamptz default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_pol public.academy_progression_policies;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception 'invalid_field: say why in a sentence' using errcode = '22023';
  end if;
  select * into v_pol from public.academy_progression_policies p where p.id = p_id for update;
  if v_pol.id is null then
    raise exception 'unknown rule' using errcode = '22023';
  end if;
  if p_status = 'active' then
    if v_pol.status <> 'proposed' then
      raise exception 'only a proposed rule can be made active' using errcode = '55000';
    end if;
    update public.academy_progression_policies set status = 'retired', retired_by = auth.uid(), retired_at = now(), retire_reason = 'replaced by version ' || v_pol.version
     where target_tier = v_pol.target_tier and status = 'active';
    update public.academy_progression_policies
       set status = 'active', approved_by = auth.uid(), approved_at = now(), reason = btrim(p_reason), effective_from = coalesce(p_effective_from, now())
     where id = p_id;
  elsif p_status = 'retired' then
    if v_pol.status = 'retired' then
      raise exception 'already retired' using errcode = '55000';
    end if;
    update public.academy_progression_policies set status = 'retired', retired_by = auth.uid(), retired_at = now(), retire_reason = btrim(p_reason) where id = p_id;
  else
    raise exception 'invalid_field: status must be active or retired' using errcode = '22023';
  end if;
end;
$$;
revoke all on function public.admin_academy_decide_policy(uuid, text, text, timestamptz) from public, anon;
grant execute on function public.admin_academy_decide_policy(uuid, text, text, timestamptz) to authenticated;

-- the tutor's own plain reason (their own data only; no answer keys). Nothing exists for them unless the Academy and the gate are both on.
create or replace function public.my_academy_tier4_note()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  j jsonb;
begin
  if not public.academy_switch('academy_enabled') or not public.academy_switch('academy_tier4_gate_on')
     or coalesce((select d.tier_id from public.tutor_profiles t join public.sub_tier_definitions d on d.id = t.current_sub_tier_id where t.id = v_me), 0) >= 4 then
    return jsonb_build_object('applies', false);
  end if;
  j := public.academy_tier_gate_calc(v_me, 4);
  return jsonb_build_object('applies', j ->> 'outcome' <> 'ELIGIBLE', 'reasons', j -> 'reasons');
end;
$$;
revoke all on function public.my_academy_tier4_note() from public, anon;
grant execute on function public.my_academy_tier4_note() to authenticated;
