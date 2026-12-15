-- SAFEGUARDING PHASE 5b (plan D8, D9, D11; CEO spec s20 to s22, s30 to s35, s40 to s42): one eligibility rule, asked wherever a lesson is booked,
-- changed or entered. EVERYTHING HERE DOES NOTHING WHILE safeguarding_enforcement_on IS OFF.
--   * a family cannot send a request that names a tutor who may not teach the learner (refused before any money is held);
--   * the learner of a request or a lesson cannot be swapped for one the tutor may not teach;
--   * a lesson of a tutor who is no longer eligible has no room, can be cancelled by the family without forfeit, and if still held at its start
--     time is cancelled and refunded in full by the same step as a consent withdrawal (no new money rule);
--   * the tutor's public page says the checks are under way and offers no booking; direct contact and monthly plans stop with it.
-- NOT built, because each only matters when the restricted adult pathway is open (policy v1 keeps it closed): the recipient declaration, the
-- age-verification record and screen, the invitation of another adult, and the pre-lesson confirmation.
-- UNDO: select cron.unschedule('safeguarding-held-lessons'); drop the triggers zz_safeguarding_eligibility, safeguarding_recipient_change (both
--   tables) and safeguarding_booking_evidence; then restore the patched functions from the schema backup taken before this file.

create or replace function public.patch_function_text(p_sig regprocedure, p_marker text, p_old text[], p_new text[])
returns void
language plpgsql
set search_path = public
as $$
declare
  v_def text := replace(pg_get_functiondef(p_sig), E'\r\n', E'\n');
  i integer;
  v_found integer;
begin
  if position(p_marker in v_def) > 0 then
    return;   -- already changed
  end if;
  for i in 1 .. array_length(p_old, 1) loop
    v_found := (length(v_def) - length(replace(v_def, p_old[i], ''))) / length(p_old[i]);
    if v_found <> 1 then
      raise exception 'patch of % piece %: expected 1 place, found %', p_sig::text, i, v_found;
    end if;
    v_def := replace(v_def, p_old[i], p_new[i]);
  end loop;
  execute v_def;
end;
$$;

-- 1. The record of each decision: reason codes and ids only, no documents -----------------------------------------------------------------
create table if not exists public.booking_eligibility_decisions (
  id bigint generated always as identity primary key,
  decided_at timestamptz not null default now(),
  stage text not null check (stage in ('request', 'confirmation', 'recipient_change', 'lesson_held')),
  purchaser_id uuid,
  recipient_id uuid,
  tutor_id uuid,
  request_id uuid,
  session_id uuid,
  eligible boolean not null,
  reason_codes text[] not null default '{}',
  policy_version integer,
  snapshot jsonb not null default '{}'::jsonb
);
create index if not exists booking_eligibility_decisions_session on public.booking_eligibility_decisions (session_id, stage);
create index if not exists booking_eligibility_decisions_tutor on public.booking_eligibility_decisions (tutor_id, decided_at desc);
alter table public.booking_eligibility_decisions enable row level security;
revoke all on public.booking_eligibility_decisions from public, anon, authenticated, service_role;

-- 2. The rule ----------------------------------------------------------------------------------------------------------------------------
-- A tutor the public may book: always while enforcement is off; with it on, only one who may teach a minor (an unknown age counts as under 18).
create or replace function public.safeguarding_public_bookable(p_tutor uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select not public.safeguarding_enforcement_on()
      or coalesce((public.safeguarding_capabilities_for(p_tutor) #>> '{capabilities,can_teach_minor}')::boolean, false);
$$;
revoke all on function public.safeguarding_public_bookable(uuid) from public, anon, authenticated;

create or replace function public.safeguarding_booking_eligibility(p_purchaser uuid, p_recipient uuid, p_tutor uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_caps jsonb;
  v_reasons text[] := '{}';
begin
  if not public.safeguarding_enforcement_on() then
    return jsonb_build_object('eligible', true, 'enforcement_on', false, 'reason_codes', '[]'::jsonb);
  end if;
  v_caps := public.safeguarding_capabilities_for(p_tutor);
  if p_recipient is null then
    v_reasons := v_reasons || 'RECIPIENT_NOT_SELECTED'::text;
  elsif p_purchaser is not null and p_purchaser <> p_recipient
        and not exists (select 1 from public.parent_student_links l where l.parent_id = p_purchaser and l.student_id = p_recipient and l.can_book_sessions is not false) then
    v_reasons := v_reasons || 'RECIPIENT_AUTHORISATION_REQUIRED'::text;
  end if;
  if p_purchaser is not null and public.profile_is_on_safety_hold(p_purchaser) then
    v_reasons := v_reasons || 'PURCHASER_SUSPENDED'::text;
  end if;
  if p_recipient is not null and p_recipient is distinct from p_purchaser and public.profile_is_on_safety_hold(p_recipient) then
    v_reasons := v_reasons || 'RECIPIENT_SUSPENDED'::text;
  end if;
  if v_caps is null then
    v_reasons := v_reasons || 'TUTOR_SCREENING_INCOMPLETE'::text;
  elsif v_caps ->> 'state' = 'F' then
    v_reasons := v_reasons || 'TUTOR_SUSPENDED'::text;
  elsif not coalesce((v_caps #>> '{capabilities,can_teach_minor}')::boolean, false) then
    v_reasons := v_reasons || 'TUTOR_SCREENING_INCOMPLETE'::text;
    if coalesce((v_caps ->> 'training_gate_live')::boolean, false) and not public.safeguarding_course_done(p_tutor) then
      v_reasons := v_reasons || 'TUTOR_TRAINING_INCOMPLETE'::text;
    end if;
  end if;
  return jsonb_build_object(
    'eligible', cardinality(v_reasons) = 0,
    'enforcement_on', true,
    'reason_codes', to_jsonb(v_reasons),
    'policy_version', v_caps -> 'policy_version',
    -- CEO spec s33, word for word; nothing about any finding is ever said
    'message', case
      when cardinality(v_reasons) = 0 then null
      when v_reasons && array['RECIPIENT_NOT_SELECTED', 'RECIPIENT_AUTHORISATION_REQUIRED', 'PURCHASER_SUSPENDED', 'RECIPIENT_SUSPENDED']
        then 'We need to verify the intended recipient''s eligibility before this booking can continue.'
      else 'This tutor has not completed the safeguarding checks required to teach the selected recipient. Please select an eligible tutor.' end,
    'next_action', case
      when cardinality(v_reasons) = 0 then null
      when v_reasons && array['RECIPIENT_NOT_SELECTED', 'RECIPIENT_AUTHORISATION_REQUIRED', 'PURCHASER_SUSPENDED', 'RECIPIENT_SUSPENDED'] then 'contact_support'
      else 'choose_another_tutor' end);
end;
$$;
revoke all on function public.safeguarding_booking_eligibility(uuid, uuid, uuid) from public, anon, authenticated;

-- The same rule, written down. A refusal that aborts its own transaction cannot keep its row; the callers that answer do.
create or replace function public.evaluate_booking_eligibility(p_purchaser uuid, p_recipient uuid, p_tutor uuid, p_stage text,
                                                               p_request uuid default null, p_session uuid default null)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v jsonb := public.safeguarding_booking_eligibility(p_purchaser, p_recipient, p_tutor);
begin
  if (v ->> 'enforcement_on')::boolean then
    insert into public.booking_eligibility_decisions (stage, purchaser_id, recipient_id, tutor_id, request_id, session_id, eligible, reason_codes, policy_version, snapshot)
    values (p_stage, p_purchaser, p_recipient, p_tutor, p_request, p_session, (v ->> 'eligible')::boolean,
            array(select jsonb_array_elements_text(v -> 'reason_codes')), (v ->> 'policy_version')::integer,
            jsonb_build_object('tutor_state', public.safeguarding_capabilities_for(p_tutor) ->> 'state'));
  end if;
  return v;
end;
$$;
revoke all on function public.evaluate_booking_eligibility(uuid, uuid, uuid, text, uuid, uuid) from public, anon, authenticated;

-- 3. A request that names a tutor, and any swap of the learner or the tutor -----------------------------------------------------------------
create or replace function public.safeguarding_request_check()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v jsonb;
begin
  if not public.safeguarding_enforcement_on() or new.requested_tutor_id is null then
    return new;
  end if;
  if tg_op = 'UPDATE' and new.requested_tutor_id is not distinct from old.requested_tutor_id and new.student_id is not distinct from old.student_id then
    return new;
  end if;
  v := public.evaluate_booking_eligibility(new.requested_by_profile_id, new.student_id, new.requested_tutor_id,
                                           case when tg_op = 'INSERT' then 'request' else 'recipient_change' end, new.id);
  -- a tutor who withdrew consent is refused by the consent rule when the money is held, in its own words, which do not say why (PM line 199)
  if not (v ->> 'eligible')::boolean and not coalesce((public.safeguarding_consent_state(new.requested_tutor_id) ->> 'blocks')::boolean, false) then
    raise exception '%', v ->> 'message' using errcode = '55000';
  end if;
  return new;
end;
$$;
revoke all on function public.safeguarding_request_check() from public, anon, authenticated;
-- "zz": after the other insert guards, which fill in who is asking
drop trigger if exists zz_safeguarding_eligibility on public.session_requests;
create trigger zz_safeguarding_eligibility before insert on public.session_requests
  for each row execute function public.safeguarding_request_check();
drop trigger if exists safeguarding_recipient_change on public.session_requests;
create trigger safeguarding_recipient_change before update of student_id, requested_tutor_id on public.session_requests
  for each row execute function public.safeguarding_request_check();

create or replace function public.safeguarding_session_recipient_check()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v jsonb;
begin
  if not public.safeguarding_enforcement_on() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    -- the claim already refused an ineligible tutor: this is the evidence of the confirmed booking
    perform public.evaluate_booking_eligibility(new.booked_by_profile_id, new.student_id, new.tutor_id, 'confirmation', null, new.id);
    return new;
  end if;
  if new.student_id is distinct from old.student_id then
    v := public.evaluate_booking_eligibility(new.booked_by_profile_id, new.student_id, new.tutor_id, 'recipient_change', null, new.id);
    if not (v ->> 'eligible')::boolean then
      raise exception '%', v ->> 'message' using errcode = '55000';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.safeguarding_session_recipient_check() from public, anon, authenticated;
drop trigger if exists safeguarding_recipient_change on public.sessions;
create trigger safeguarding_recipient_change before update of student_id on public.sessions
  for each row execute function public.safeguarding_session_recipient_check();
drop trigger if exists safeguarding_booking_evidence on public.sessions;
create trigger safeguarding_booking_evidence after insert on public.sessions
  for each row execute function public.safeguarding_session_recipient_check();

-- 4. A booked lesson of a tutor who is no longer eligible -----------------------------------------------------------------------------------
create or replace function public.safeguarding_lesson_ineligible(p_session uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.safeguarding_enforcement_on() and exists (
    select 1 from public.sessions s
     where s.id = p_session
       and s.status in ('scheduled', 'pending_confirmation', 'in_progress')
       -- the state letter, not the consent flag: a withdrawal has its own rule below, which leaves a lesson under way alone
       and coalesce(public.safeguarding_capabilities_for(s.tutor_id) ->> 'state', 'A') not in ('C', 'D'));
$$;
revoke all on function public.safeguarding_lesson_ineligible(uuid) from public, anon, authenticated, service_role;

create or replace function public.safeguarding_lesson_held(p_session uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.safeguarding_lesson_blocked(p_session) or public.safeguarding_lesson_ineligible(p_session);
$$;
revoke all on function public.safeguarding_lesson_held(uuid) from public, anon, authenticated, service_role;

-- entering, cancelling without forfeit, and what the cancel button says
select public.patch_function_text('public.video_room_enter(uuid, uuid, uuid)'::regprocedure, 'safeguarding_lesson_held',
  array['if public.safeguarding_lesson_blocked(r.session_id) then'], array['if public.safeguarding_lesson_held(r.session_id) then']);
select public.patch_function_text('public.cancel_session(uuid, text, boolean)'::regprocedure, 'safeguarding_lesson_held',
  array['public.late_cancel_rule_applies(v_request.id) and not public.safeguarding_lesson_blocked(p_session_id) then',
        'if not v_by_tutor and not public.safeguarding_lesson_blocked(p_session_id) then'],
  array['public.late_cancel_rule_applies(v_request.id) and not public.safeguarding_lesson_held(p_session_id) then',
        'if not v_by_tutor and not public.safeguarding_lesson_held(p_session_id) then']);
select public.patch_function_text('public.my_cancel_terms(uuid[])'::regprocedure, 'safeguarding_lesson_held',
  array['and not public.safeguarding_lesson_blocked(s.id)'], array['and not public.safeguarding_lesson_held(s.id)']);

select public.patch_function_text('public.open_video_session_room(uuid, uuid, text, boolean)'::regprocedure, 'safeguarding_lesson_held',
  array[$p$  if s.status in ('cancelled_by_tutor', 'cancelled_by_student') then
    raise exception 'room_closed';
  end if;$p$],
  array[$p$  if s.status in ('cancelled_by_tutor', 'cancelled_by_student') or public.safeguarding_lesson_held(p_session) then
    raise exception 'room_closed';
  end if;$p$]);

-- a restriction applied during a lesson ends it at the next heartbeat (CEO spec s42)
select public.patch_function_text('public.heartbeat_video_room(uuid, uuid, uuid)'::regprocedure, 'safeguarding_lesson_ineligible',
  array[$p$if not found or r.ended_at is not null or r.expires_at <= now() then
    raise exception 'room_closed';
  end if;$p$],
  array[$p$if not found or r.ended_at is not null or r.expires_at <= now() then
    raise exception 'room_closed';
  end if;
  if r.session_id is not null and public.safeguarding_lesson_ineligible(r.session_id) then
    raise exception 'room_closed';
  end if;$p$]);

-- the consent step's cancel-and-refund also serves a lesson with no withdrawal behind it: other words, no consent event
select public.patch_function_text('public.safeguarding_stop_lesson(uuid, uuid)'::regprocedure, 'p_withdrawal is null',
  array[$p$'This lesson was cancelled and the family refunded in full, because your screening consent was withdrawn and your eligibility has not been re-established.'$p$,
        $p$values (s.tutor_id, p_withdrawal, 'LESSON_STOPPED', null, jsonb_build_object('session', p_session, 'start', s.scheduled_start, 'refunded', v_refunded));$p$,
        $p$' was cancelled after a consent withdrawal but no paid request was found for it. Please check it.'$p$],
  array[$p$case when p_withdrawal is null
            then 'This lesson was cancelled and the family refunded in full, because your safeguarding requirements are not complete.'
            else 'This lesson was cancelled and the family refunded in full, because your screening consent was withdrawn and your eligibility has not been re-established.' end$p$,
        $p$select s.tutor_id, p_withdrawal, 'LESSON_STOPPED', null, jsonb_build_object('session', p_session, 'start', s.scheduled_start, 'refunded', v_refunded)
   where p_withdrawal is not null;$p$,
        $p$' was cancelled by safeguarding but no paid request was found for it. Please check it.'$p$]);
create or replace function public.safeguarding_hold_ineligible_lessons()
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  s record;
  v_free boolean;
  v_name text;
  v_told integer := 0;
  v_stopped integer := 0;
  v_errors integer := 0;
begin
  if not public.safeguarding_enforcement_on() then
    return jsonb_build_object('told', 0, 'stopped', 0, 'errors', 0);
  end if;
  for s in
    select x.id, x.tutor_id, x.student_id, x.booked_by_profile_id, x.scheduled_start from public.sessions x
     where x.status in ('scheduled', 'pending_confirmation')
       and x.scheduled_start > now() - interval '30 minutes' and x.scheduled_start <= now() + interval '7 days'
       and public.safeguarding_lesson_ineligible(x.id)
       and not public.safeguarding_lesson_blocked(x.id)     -- a withdrawal tells and stops its own
     order by x.scheduled_start
     limit 200
  loop
    begin
      if not exists (select 1 from public.booking_eligibility_decisions d where d.session_id = s.id and d.stage = 'lesson_held') then
        select coalesce(nullif(btrim(pr.full_name), ''), 'your tutor') into v_name from public.profiles pr where pr.id = s.tutor_id;
        v_free := exists (select 1 from public.session_requests r where r.resulting_session_id = s.id and r.payment_status = 'free');
        -- neutral on purpose: nothing about screening or checks reaches the family
        insert into public.notifications (profile_id, type, title, body, related_session_id)
        select distinct p, 'safeguarding_lesson', 'A lesson cannot go ahead as booked',
               'Your lesson with ' || v_name || ' on ' || to_char(s.scheduled_start at time zone 'Africa/Johannesburg', 'FMDy FMDD Mon "at" HH24:MI') || ' SAST'
               || ' cannot go ahead as booked. You can cancel it' || case when v_free then '' else ' for a full refund' end
               || ' and book another tutor. If nothing changes, it is cancelled' || case when v_free then '' else ' and refunded in full' end || ' at its start time.', s.id
          from unnest(array[s.student_id, s.booked_by_profile_id]) as p where p is not null;
        perform public.tutor_notice(s.tutor_id, 'safeguarding', 'A booked lesson is held',
          'A lesson of yours cannot go ahead because your safeguarding requirements are not complete. Open your verification checklist.');
        insert into public.booking_eligibility_decisions (stage, purchaser_id, recipient_id, tutor_id, session_id, eligible, reason_codes)
        values ('lesson_held', s.booked_by_profile_id, s.student_id, s.tutor_id, s.id, false, array['TUTOR_SCREENING_INCOMPLETE']);
        perform public.notify_active_admins('safeguarding_lesson_held', 'A booked lesson is held by safeguarding',
          'Session ' || s.id || ': the tutor is not eligible to teach it. The family was told.', s.id);
        v_told := v_told + 1;
      end if;
      if s.scheduled_start <= now() + interval '1 minute' and public.safeguarding_stop_lesson(s.id, null) <> 'skipped' then
        v_stopped := v_stopped + 1;
      end if;
    exception when others then
      raise warning 'safeguarding_hold_ineligible_lessons %: %', s.id, sqlerrm;
      v_errors := v_errors + 1;
    end;
  end loop;
  return jsonb_build_object('told', v_told, 'stopped', v_stopped, 'errors', v_errors);
end;
$$;
revoke all on function public.safeguarding_hold_ineligible_lessons() from public, anon, authenticated;

do $cron$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('safeguarding-held-lessons', '* * * * *', 'select public.safeguarding_hold_ineligible_lessons();');
  end if;
end
$cron$;

-- 5. The public page and direct contact (plan D9). With enforcement off the answer is exactly as before. -----------------------------------------
create or replace function public.safeguarding_public_mark(p_tutor uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when not public.safeguarding_enforcement_on() then '{}'::jsonb
              else jsonb_build_object('safeguarding', case when public.safeguarding_public_bookable(p_tutor) then 'complete' else 'pending' end) end;
$$;
revoke all on function public.safeguarding_public_mark(uuid) from public, anon, authenticated;

select public.patch_function_text('public.public_tutor_page(text)'::regprocedure, 'safeguarding_public_mark',
  array[$p$'taking_requests', v_hours is not null,$p$, $p$ph.status = 'approved'));$p$],
  array[$p$'taking_requests', v_hours is not null and public.safeguarding_public_bookable(v_tutor),$p$,
        $p$ph.status = 'approved')) || public.safeguarding_public_mark(v_tutor);$p$]);

select public.patch_function_text('public.tutor_contact_allowed(uuid)'::regprocedure, 'safeguarding_public_bookable',
  array[$p$select exists (select 1 from public.tutor_contact_approvals a where a.tutor_id = p_tutor and a.approved)$p$],
  array[$p$select public.safeguarding_public_bookable(p_tutor)
     and exists (select 1 from public.tutor_contact_approvals a where a.tutor_id = p_tutor and a.approved)$p$]);

-- 6. The two consent notices already in the database named a lesson time without "SAST" (CEO, 1 Nov 2026: every lesson time says SAST). -------------
select public.patch_function_text('public.safeguarding_flag_affected_lessons(uuid)'::regprocedure, $m$HH24:MI') || ' SAST'$m$,
  array[$p$'FMDy FMDD Mon "at" HH24:MI')$p$], array[$p$'FMDy FMDD Mon "at" HH24:MI') || ' SAST'$p$]);
select public.patch_function_text('public.accept_my_safeguarding_authorisation(integer, text, boolean, boolean)'::regprocedure, $m$HH24:MI') || ' SAST'$m$,
  array[$p$'FMDy FMDD Mon "at" HH24:MI')$p$], array[$p$'FMDy FMDD Mon "at" HH24:MI') || ' SAST'$p$]);

drop function public.patch_function_text(regprocedure, text, text[], text[]);
