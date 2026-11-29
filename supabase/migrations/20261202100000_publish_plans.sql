-- WHAT MONTHLY PLANS NEED BEFORE THEY ARE PUBLISHED (PM line 111, 29 Nov 2026). NOT APPLIED to production.
-- Apply after 20261128190000_monthly_plans and 20261201120000_plan_travel.
--   1. Where an in-person lesson is: the people of that lesson can ask, so the screens show the place instead of a video call.
--   2. Closing an account also clears what monthly plans hold about the person: the place and the contact number, waiting requests, the tutor's plan
--      settings and approval. The plan records (what was agreed, when, from which account) and the travel money records stay, as the Privacy Policy says.
--   3. The tutor's acceptance of the plan agreement is recorded: the version shown and the time, whenever the tutor switches plans on or saves them.
--   4. A request that carries travel is called that, and the tutor's notice says the amount.
-- Nothing else changes. Running this twice changes nothing. Undo: Drake/programmer/rollbacks/20261202100000_publish_plans_ROLLBACK.sql
-- Test: supabase/tests/publish_plans.sql

-- 1. ------------------------------------------------------------------------------------------------------------------------------------------------------
create or replace function public.my_in_person_lessons(p_sessions uuid[])
returns table (session_id uuid, place text)
language plpgsql stable security definer set search_path = public as $f$
#variable_conflict use_column
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if coalesce(array_length(p_sessions, 1), 0) > 200 then
    raise exception 'Too many sessions at once' using errcode = '22023';
  end if;
  return query
    select s.id, p.place
      from public.sessions s
      join public.lesson_plan_lessons l on l.session_id = s.id
      join public.lesson_plans p on p.id = l.plan_id and p.mode = 'in_person'
     where s.id = any (p_sessions) and s.status in ('pending_confirmation', 'scheduled', 'in_progress')
       and (auth.uid() in (s.tutor_id, s.student_id, s.booked_by_profile_id, p.payer_id) or public.can_act_for_learner(s.student_id));
end;
$f$;
revoke all on function public.my_in_person_lessons(uuid[]) from public, anon;
grant execute on function public.my_in_person_lessons(uuid[]) to authenticated;

-- 2. ------------------------------------------------------------------------------------------------------------------------------------------------------
-- The record of a closure's deletion is written once, only when the deletion really runs (never for a person on a safety hold).
create or replace function public.close_account_monthly_plans()
returns trigger language plpgsql security definer set search_path = public as $f$
declare
  p uuid := new.profile_id;
  n integer;
  v_gone jsonb := '{}'::jsonb;
begin
  delete from public.lesson_plan_requests where payer_id = p or student_id = p or tutor_id = p;
  get diagnostics n = row_count;
  if n > 0 then v_gone := v_gone || jsonb_build_object('lesson_plan_requests', n); end if;
  update public.lesson_plans set place = null, contact_detail = null where (payer_id = p or student_id = p) and (place is not null or contact_detail is not null);
  get diagnostics n = row_count;
  if n > 0 then v_gone := v_gone || jsonb_build_object('lesson_plan_places_and_numbers', n); end if;
  update public.lesson_travel set place_key = '' where payer_id = p and place_key <> '';
  get diagnostics n = row_count;
  if n > 0 then v_gone := v_gone || jsonb_build_object('lesson_travel_places', n); end if;
  delete from public.tutor_plan_settings where tutor_id = p;
  get diagnostics n = row_count;
  if n > 0 then v_gone := v_gone || jsonb_build_object('tutor_plan_settings', n); end if;
  delete from public.tutor_contact_approvals where tutor_id = p;
  get diagnostics n = row_count;
  if n > 0 then v_gone := v_gone || jsonb_build_object('tutor_contact_approvals', n); end if;
  if v_gone <> '{}'::jsonb then
    new.deleted := coalesce(new.deleted, '{}'::jsonb) || v_gone;
  end if;
  return new;
end
$f$;
revoke all on function public.close_account_monthly_plans() from public, anon, authenticated, service_role;
drop trigger if exists close_account_monthly_plans on public.account_deletion_records;
create trigger close_account_monthly_plans before insert on public.account_deletion_records
  for each row execute function public.close_account_monthly_plans();

-- 3. ------------------------------------------------------------------------------------------------------------------------------------------------------
alter table public.tutor_plan_settings add column if not exists agreed_version text;
alter table public.tutor_plan_settings add column if not exists agreed_at timestamptz;

create or replace function public.plan_agreement_for(p_tutor uuid)
returns text language sql stable security definer set search_path = public as $f$
  select s.setting_value #>> '{}' from public.system_settings s
   where s.setting_key = case when public.tutor_contact_allowed(p_tutor) then 'current_plan_agreement_version_visit' else 'current_plan_agreement_version' end;
$f$;

-- Fires when the plan switch or the weekly maximums are written (the tutor's own screen does that, showing the agreement), not for the travel distance.
create or replace function public.record_plan_acceptance()
returns trigger language plpgsql security definer set search_path = public as $f$
begin
  if new.is_on then
    new.agreed_version := public.plan_agreement_for(new.tutor_id);
    new.agreed_at := now();
  end if;
  return new;
end
$f$;
revoke all on function public.plan_agreement_for(uuid) from public, anon, authenticated, service_role;
revoke all on function public.record_plan_acceptance() from public, anon, authenticated, service_role;
drop trigger if exists record_plan_acceptance on public.tutor_plan_settings;
create trigger record_plan_acceptance before insert or update of is_on, week_limits on public.tutor_plan_settings
  for each row execute function public.record_plan_acceptance();

-- 3b and 4. the existing functions (each old text must occur exactly once) ----------------------------------------------------------------------------------
do $patch$
declare
  e record;
  v_def text;
  v_old text;
  v_new text;
  v_hits integer;
begin
  for e in
    select * from (values
      ('public.my_plan_settings()',
       $o$'on', coalesce(s.is_on, false),$o$,
       $n$'on', coalesce(s.is_on, false), 'agreement_version', public.plan_agreement_for(v_uid), 'agreed_version', s.agreed_version,
    'price_rand', (select round(d.max_allowed_rate)::integer from public.tutor_profiles x join public.sub_tier_definitions d on d.id = x.current_sub_tier_id where x.id = v_uid),$n$),
      ('public.request_custom_plan(uuid, uuid, uuid, text, date, timestamptz[], integer, text, text, text)',
       $o$values (p_tutor, 'plan_request', 'A custom package request',$o$,
       $n$values (p_tutor, 'plan_request', case when exists (select 1 from public.lesson_plan_requests q where q.id = v_id and q.travel_rand > 0) then 'A package request with travel' else 'A custom package request' end,$n$),
      ('public.request_custom_plan(uuid, uuid, uuid, text, date, timestamptz[], integer, text, text, text)',
       $o$case when p_mode = 'in_person' then ' In person: the place is under Teach.' else '' end));$o$,
       $n$case when p_mode = 'in_person' then ' In person: the place is under Teach.' else '' end
                 || coalesce((select ' Travel asked: R' || q.travel_rand || ' (' || trim_scale(q.distance_km) || ' km each way). Accepting agrees it.' from public.lesson_plan_requests q where q.id = v_id and q.travel_rand > 0), '')));$n$),
      ('public.finish_lesson_plan(uuid, uuid[])',
       $o$case when p.custom then 'This is the custom package you accepted.'$o$,
       $n$case when p.custom and p.travel_per_visit > 0 then 'This is the package you accepted, with its travel.' when p.custom then 'This is the custom package you accepted.'$n$),
      ('public.answer_plan_request(uuid, boolean)',
       $o$v_tutor || ' accepted your custom package',$o$,
       $n$v_tutor || case when r.travel_rand > 0 then ' accepted your package' else ' accepted your custom package' end,$n$)
    ) as t(fn, old_text, new_text)
  loop
    v_def := replace(pg_get_functiondef(e.fn::regprocedure), E'\r\n', E'\n');
    v_old := replace(e.old_text, E'\r\n', E'\n');
    v_new := replace(e.new_text, E'\r\n', E'\n');
    if position(v_new in v_def) > 0 then
      continue;  -- already patched
    end if;
    v_hits := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    if v_hits <> 1 then
      raise exception 'publish_plans: % expected the old text once, found %', e.fn, v_hits;
    end if;
    execute replace(v_def, v_old, v_new);
  end loop;
end
$patch$;
