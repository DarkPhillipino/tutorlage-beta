-- TUTORLAGE ACADEMY PHASE 1D (rest) (PM line 217 (c), line 208 item 4; decision D2 "one eligibility rule"). NOTHING IS APPLIED BY WRITING THIS FILE. EVERYTHING IS OFF.
--   * academy_booking_check(tutor, subject, curriculum, grade): the Academy's input to the ONE booking rule. While academy_gate_on is false it answers "allowed" and
--     nothing changes anywhere. When it is true: the tutor's teaching stage must be one that may teach (provisional, established, restricted, legacy) AND a live scope
--     (subject, curriculum, grade range, one-to-one online) must cover the booking. A pass in one grade gives no other grade (amendment A10).
--   * It is called from safeguarding_booking_eligibility AFTER the safeguarding rule has been read (safeguarding reasons come first, and when both apply the
--     tutor and the family are told the safeguarding sentence, never the Academy one), through patch_function_text (exact text, stops if the text is not found once).
--     The booking's subject, curriculum and grade are handed over by the callers that know them: the request check (create), the learner-change check (change) and the
--     confirmed-lesson check (a request taken by a tutor), through a transaction-local note that evaluate_booking_eligibility clears after every use.
--   * Lesson entry: safeguarding_lesson_held also asks whether a lesson that has not started is outside the tutor's scope (a lesson under way is never ended by an
--     Academy decision, and nothing is cancelled or refunded by it: the room stays shut and the family may cancel without forfeit, exactly as for a held lesson).
--   * The manual provisional-review process for EVERY stage in academy_status_processes: admin_academy_stage_board() (each stage's named process, owner, queue,
--     whether it is marked in place, the tutors in it, the facts the process reads) and admin_academy_decide_stage() (activate, add a scope, the 3 / 6 / 10 lesson
--     decisions confirm | extend | targeted_training | restrict_scope | suspend, lift a restriction or suspension). Every decision is a person's, with a note; the
--     safeguarding rule is read first and cannot be overridden; a reviewer acts only inside a scope they are authorised for (the super administrator's role alone does not
--     open it); Established still needs real-world observed evidence (the database refuses it otherwise).
-- NOT changed: any safeguarding table, any price, level, commission, the sign-up pages. The safeguarding rule's own switch is untouched: all three callers return at once
-- while safeguarding enforcement is off, so the Academy input takes effect only while the safeguarding rule is also on (reported to the PM).
-- UNDO: drop the new functions; restore safeguarding_booking_eligibility, evaluate_booking_eligibility, safeguarding_request_check, safeguarding_session_recipient_check and
-- safeguarding_lesson_held from 20261227120000.

-- 1. the Academy's input to the booking rule ---------------------------------------------------------------------------------------------------
create or replace function public.academy_teaching_stages()
returns text[] language sql immutable as $$ select array['provisional', 'established', 'restricted', 'legacy']::text[] $$;
revoke all on function public.academy_teaching_stages() from public, anon, authenticated;

create or replace function public.academy_booking_check(p_tutor uuid, p_subject text, p_curriculum text, p_grade text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_stage text;
  v_key text;
  v_ok boolean;
begin
  if not public.academy_switch('academy_gate_on') then
    return jsonb_build_object('allowed', true, 'gate_on', false, 'reason_codes', '[]'::jsonb);
  end if;
  select s.stage into v_stage from public.tutor_teaching_stage s where s.tutor_id = p_tutor;
  if v_stage is null or not (v_stage = any (public.academy_teaching_stages())) then
    return jsonb_build_object('allowed', false, 'gate_on', true, 'reason_codes', jsonb_build_array('ACADEMY_STAGE'), 'stage', coalesce(v_stage, 'not_started'));
  end if;
  v_key := nullif(lower(regexp_replace(btrim(coalesce(p_subject, '')), '\s+', ' ', 'g')), '');
  select exists (
    select 1 from public.tutor_teaching_scopes sc
     where sc.tutor_id = p_tutor and sc.revoked_at is null and sc.delivery_environment = 'one_to_one_online'
       and (v_key is null or sc.subject_key = v_key)
       and (nullif(btrim(coalesce(p_curriculum, '')), '') is null or lower(sc.curriculum) = lower(btrim(p_curriculum)))
       and (nullif(btrim(coalesce(p_grade, '')), '') is null
            or public.academy_grade_order(p_grade) between public.academy_grade_order(sc.min_grade) and public.academy_grade_order(sc.max_grade)))
    into v_ok;
  if not v_ok then
    return jsonb_build_object('allowed', false, 'gate_on', true, 'reason_codes', jsonb_build_array('ACADEMY_OUTSIDE_SCOPE'), 'stage', v_stage);
  end if;
  return jsonb_build_object('allowed', true, 'gate_on', true, 'reason_codes', '[]'::jsonb, 'stage', v_stage);
end;
$$;
revoke all on function public.academy_booking_check(uuid, text, text, text) from public, anon, authenticated;

-- the callers that know the booking's subject, curriculum and grade say so before the rule is asked (transaction-local, cleared after use)
create or replace function public.academy_note_booking_scope(p_enrollment uuid, p_curriculum_id uuid, p_subject text, p_grade text)
returns void language plpgsql volatile security definer set search_path = public as $$
declare
  v_subject text := p_subject;
  v_grade text := p_grade;
  v_curriculum text;
begin
  if not public.academy_switch('academy_gate_on') then
    return;
  end if;
  if p_enrollment is not null then
    select e.subject_name, e.grade_level into v_subject, v_grade from public.student_subject_enrollments e where e.id = p_enrollment;
  end if;
  if p_curriculum_id is not null then
    select c.code into v_curriculum from public.curricula c where c.id = p_curriculum_id;
  end if;
  perform set_config('academy.booking_scope', jsonb_build_object('subject', v_subject, 'curriculum', v_curriculum, 'grade', v_grade)::text, true);
end;
$$;
revoke all on function public.academy_note_booking_scope(uuid, uuid, text, text) from public, anon, authenticated;

create or replace function public.academy_booking_reasons(p_tutor uuid)
returns text[] language plpgsql stable security definer set search_path = public as $$
declare
  v_scope jsonb := nullif(current_setting('academy.booking_scope', true), '')::jsonb;
  v jsonb;
begin
  if not public.academy_switch('academy_gate_on') then
    return '{}'::text[];
  end if;
  v := public.academy_booking_check(p_tutor, v_scope ->> 'subject', v_scope ->> 'curriculum', v_scope ->> 'grade');
  return array(select jsonb_array_elements_text(v -> 'reason_codes'));
end;
$$;
revoke all on function public.academy_booking_reasons(uuid) from public, anon, authenticated;

create or replace function public.academy_lesson_outside_scope(p_session uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.academy_switch('academy_gate_on') and exists (
    select 1 from public.sessions s
     where s.id = p_session and s.status in ('scheduled', 'pending_confirmation')
       and not coalesce((public.academy_booking_check(s.tutor_id, s.subject_name, null, s.grade_level) ->> 'allowed')::boolean, true))
$$;
revoke all on function public.academy_lesson_outside_scope(uuid) from public, anon, authenticated, service_role;

-- 2. the Academy input goes into the safeguarding rule, after it (exact text, once each; the migration stops if the text is not found) ---------------------
-- (a temporary helper, as in the safeguarding migrations: it replaces each piece only where it occurs exactly once, else the migration fails; it is dropped below)
create or replace function public.academy_patch_function_text(p_sig regprocedure, p_marker text, p_old text[], p_new text[], p_count integer[])
returns void
language plpgsql
set search_path = public
as $$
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


select public.academy_patch_function_text('public.safeguarding_booking_eligibility(uuid, uuid, uuid)'::regprocedure, 'academy_booking_reasons',
  array[$p$  return jsonb_build_object(
    'eligible', cardinality(v_reasons) = 0,$p$,
        $p$      else 'This tutor has not completed the safeguarding checks required to teach the selected recipient. Please select an eligible tutor.' end,$p$],
  array[$p$  -- ACADEMY (D2: one rule): read after the safeguarding reasons; the safeguarding words win when both apply
  v_reasons := v_reasons || public.academy_booking_reasons(p_tutor);
  return jsonb_build_object(
    'eligible', cardinality(v_reasons) = 0,$p$,
        $p$      when v_reasons <@ array['ACADEMY_STAGE', 'ACADEMY_OUTSIDE_SCOPE'] then 'This tutor is not yet approved to teach this subject and grade. Please select another tutor.'
      else 'This tutor has not completed the safeguarding checks required to teach the selected recipient. Please select an eligible tutor.' end,$p$],
  array[1, 1]);

select public.academy_patch_function_text('public.evaluate_booking_eligibility(uuid, uuid, uuid, text, uuid, uuid)'::regprocedure, 'academy.booking_scope',
  array[$p$  return v;$p$],
  array[$p$  perform set_config('academy.booking_scope', '', true);   -- the Academy note is used once
  return v;$p$],
  array[1]);

-- create: the request check; change: the learner change on a request or a lesson; the confirmed lesson of a request taken by a tutor
select public.academy_patch_function_text('public.safeguarding_request_check()'::regprocedure, 'academy_note_booking_scope',
  array[$p$  v := public.evaluate_booking_eligibility(new.requested_by_profile_id, new.student_id, new.requested_tutor_id,$p$],
  array[$p$  perform public.academy_note_booking_scope(new.enrollment_id, new.curriculum_id, null, null);
  v := public.evaluate_booking_eligibility(new.requested_by_profile_id, new.student_id, new.requested_tutor_id,$p$],
  array[1]);

select public.academy_patch_function_text('public.safeguarding_session_recipient_check()'::regprocedure, 'academy_note_booking_scope',
  array[$p$    perform public.evaluate_booking_eligibility(new.booked_by_profile_id, new.student_id, new.tutor_id, 'confirmation', null, new.id);
    return new;$p$,
        $p$    v := public.evaluate_booking_eligibility(new.booked_by_profile_id, new.student_id, new.tutor_id, 'recipient_change', null, new.id);$p$],
  array[$p$    perform public.academy_note_booking_scope(null, null, new.subject_name, new.grade_level);
    v := public.evaluate_booking_eligibility(new.booked_by_profile_id, new.student_id, new.tutor_id, 'confirmation', null, new.id);
    -- a tutor who takes a request outside their scope: the claim is refused here (the whole claim is undone with it); safeguarding refusals were made earlier
    if not (v ->> 'eligible')::boolean and v -> 'reason_codes' ?| array['ACADEMY_STAGE', 'ACADEMY_OUTSIDE_SCOPE'] then
      raise exception '%', v ->> 'message' using errcode = '55000';
    end if;
    return new;$p$,
        $p$    perform public.academy_note_booking_scope(null, null, new.subject_name, new.grade_level);
    v := public.evaluate_booking_eligibility(new.booked_by_profile_id, new.student_id, new.tutor_id, 'recipient_change', null, new.id);$p$],
  array[1, 1]);

-- lesson entry: a lesson that has not started and is outside the tutor's scope has no room (nothing is cancelled or refunded by this)
select public.academy_patch_function_text('public.safeguarding_lesson_held(uuid)'::regprocedure, 'academy_lesson_outside_scope',
  array[$p$select public.safeguarding_lesson_blocked(p_session) or public.safeguarding_lesson_ineligible(p_session);$p$],
  array[$p$select public.safeguarding_lesson_blocked(p_session) or public.safeguarding_lesson_ineligible(p_session) or public.academy_lesson_outside_scope(p_session);$p$],
  array[1]);

drop function public.academy_patch_function_text(regprocedure, text, text[], text[], integer[]);

-- 3. the manual process for every stage ----------------------------------------------------------------------------------------------------------------
-- who is acting: an active administrator who is a super administrator, a verification officer, or holds a live reviewer authorisation
create or replace function public.academy_stage_actor()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := public.academy_practical_admin();
  v_super boolean := public.admin_role_in(array['super_admin']);
  v_viewer boolean := public.admin_role_in(array['super_admin', 'verification_officer']);
  v_reviewer boolean := exists (select 1 from public.academy_reviewer_authorisations a where a.admin_id = v_me and a.revoked_at is null
                                  and a.valid_from <= now() and (a.valid_to is null or a.valid_to > now()));
begin
  if not (v_viewer or v_reviewer) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return jsonb_build_object('admin', v_me, 'super', v_super, 'reviewer', v_reviewer);
end;
$$;
revoke all on function public.academy_stage_actor() from public, anon, authenticated, service_role;

-- does this reviewer cover every live scope of the tutor, at both ends of its grades?
create or replace function public.academy_reviewer_covers_tutor_scopes(p_admin uuid, p_tutor uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.tutor_teaching_scopes sc where sc.tutor_id = p_tutor and sc.revoked_at is null)
     and not exists (select 1 from public.tutor_teaching_scopes sc where sc.tutor_id = p_tutor and sc.revoked_at is null
                      and not (public.academy_reviewer_covers_all(p_admin, sc.subject_key, sc.curriculum, sc.min_grade)
                           and public.academy_reviewer_covers_all(p_admin, sc.subject_key, sc.curriculum, sc.max_grade)))
$$;
revoke all on function public.academy_reviewer_covers_tutor_scopes(uuid, uuid) from public, anon, authenticated, service_role;

create or replace function public.admin_academy_stage_board()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_actor jsonb := public.academy_stage_actor();
  v_me uuid := (v_actor ->> 'admin')::uuid;
  v_super boolean := (v_actor ->> 'super')::boolean;
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'stage', p.stage, 'process', p.process, 'owner', p.owner, 'queue', p.queue, 'in_place', p.in_place, 'in_place_note', p.in_place_note,
      'count', (select count(*) from public.tutor_teaching_stage s where s.stage = p.stage),
      'tutors', coalesce((
        select jsonb_agg(t.j order by t.since)
          from (select s.changed_at as since,
                       jsonb_build_object(
                         'tutor_id', s.tutor_id, 'name', coalesce(pr.full_name, 'Tutor'), 'since', s.changed_at,
                         'lessons_counted', case when p.stage = 'provisional' then (select count(*) from public.sessions x where x.tutor_id = s.tutor_id and x.status = 'completed' and x.completed_at >= s.changed_at) end,
                         'ratings_since', case when p.stage = 'provisional' then (select count(*) from public.reviews rv where rv.tutor_id = s.tutor_id and rv.created_at >= s.changed_at) end,
                         'low_ratings_since', case when p.stage = 'provisional' then (select count(*) from public.reviews rv where rv.tutor_id = s.tutor_id and rv.created_at >= s.changed_at and rv.rating <= 2) end,
                         'decided_checkpoints', case when p.stage = 'provisional' then coalesce((select jsonb_agg(distinct r.checkpoint) from public.academy_provisional_reviews r where r.tutor_id = s.tutor_id and r.decision <> 'extend' and r.decided_at >= s.changed_at), '[]'::jsonb) end,
                         'scopes', coalesce((select jsonb_agg(jsonb_build_object('id', sc.id, 'subject', sc.subject_name, 'curriculum', sc.curriculum, 'min_grade', sc.min_grade, 'max_grade', sc.max_grade, 'basis', sc.basis))
                                               from public.tutor_teaching_scopes sc where sc.tutor_id = s.tutor_id and sc.revoked_at is null), '[]'::jsonb),
                         'passed_practicals', case when p.stage in ('competency_assessed', 'provisional', 'restricted') then coalesce((
                              select jsonb_agg(distinct jsonb_build_object('subject_key', u.subject_key, 'curriculum', u.curriculum, 'grade', u.grade))
                                from public.academy_practical_submissions u where u.tutor_id = s.tutor_id and u.outcome = 'passed'), '[]'::jsonb) end,
                         'can_act', case
                            when p.stage in ('provisional', 'restricted', 'competency_assessed') then public.academy_reviewer_covers_tutor_scopes(v_me, s.tutor_id) or (p.stage = 'competency_assessed' and (v_actor ->> 'reviewer')::boolean)
                            when p.stage = 'suspended' then v_super
                            else false end) as j
                  from public.tutor_teaching_stage s join public.profiles pr on pr.id = s.tutor_id
                 where s.stage = p.stage order by s.changed_at limit 100) t), '[]'::jsonb)
    ) order by array_position(array['not_started', 'in_training', 'foundations_completed', 'competency_assessed', 'provisional', 'established', 'restricted', 'suspended', 'legacy'], p.stage))
      from public.academy_status_processes p), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_academy_stage_board() from public, anon;
grant execute on function public.admin_academy_stage_board() to authenticated;

create or replace function public.admin_academy_decide_stage(p_tutor uuid, p_action text, p_note text, p_checkpoint integer default null, p_scope jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_actor jsonb := public.academy_stage_actor();
  v_me uuid := (v_actor ->> 'admin')::uuid;
  v_super boolean := (v_actor ->> 'super')::boolean;
  v_stage text;
  v_to text;
  v_lessons integer;
  v_ver integer := public.academy_standard_version();
  v_sub text; v_cur text; v_min text; v_max text; v_name text;
  v_scope uuid;
begin
  if p_note is null or char_length(btrim(p_note)) < 10 then raise exception 'note_needed' using errcode = '22023'; end if;
  if p_action not in ('activate', 'add_scope', 'confirm', 'extend', 'targeted_training', 'restrict_scope', 'suspend', 'reinstate') then
    raise exception 'bad_action' using errcode = '22023';
  end if;
  select s.stage into v_stage from public.tutor_teaching_stage s where s.tutor_id = p_tutor for update;
  if v_stage is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if p_tutor = v_me then raise exception 'conflict_of_interest' using errcode = '42501'; end if;

  -- the safeguarding rule is read first and cannot be overridden by anything here
  if p_action in ('activate', 'add_scope', 'reinstate') and public.safeguarding_enforcement_on()
     and public.safeguarding_booking_problem(p_tutor) is not null then
    raise exception 'safeguarding_first' using errcode = '55000';
  end if;

  if p_action in ('activate', 'add_scope') then
    if p_action = 'activate' and v_stage <> 'competency_assessed' then raise exception 'wrong_stage' using errcode = '55000'; end if;
    if p_action = 'add_scope' and not (v_stage = any (public.academy_teaching_stages())) then raise exception 'wrong_stage' using errcode = '55000'; end if;
    v_sub := lower(regexp_replace(btrim(coalesce(p_scope ->> 'subject_key', '')), '\s+', ' ', 'g'));
    v_name := btrim(coalesce(p_scope ->> 'subject_name', ''));
    v_cur := lower(btrim(coalesce(p_scope ->> 'curriculum', '')));
    v_min := btrim(coalesce(p_scope ->> 'min_grade', ''));
    v_max := btrim(coalesce(p_scope ->> 'max_grade', ''));
    if v_sub = '' or v_name = '' or v_cur = '' or v_min = '' or v_max = '' or public.academy_grade_order(v_min) is null or public.academy_grade_order(v_max) is null
       or public.academy_grade_order(v_min) > public.academy_grade_order(v_max) then
      raise exception 'bad_scope' using errcode = '22023';
    end if;
    if not (public.academy_reviewer_covers_all(v_me, v_sub, v_cur, v_min) and public.academy_reviewer_covers_all(v_me, v_sub, v_cur, v_max)) then
      raise exception 'outside_authorisation' using errcode = '42501';
    end if;
    -- a pass in one grade gives no other grade: both ends of the scope need a passed practical in this subject and curriculum
    if not (exists (select 1 from public.academy_practical_submissions u where u.tutor_id = p_tutor and u.outcome = 'passed' and u.subject_key = v_sub and lower(u.curriculum) = v_cur and u.grade = v_min)
        and exists (select 1 from public.academy_practical_submissions u where u.tutor_id = p_tutor and u.outcome = 'passed' and u.subject_key = v_sub and lower(u.curriculum) = v_cur and u.grade = v_max)) then
      raise exception 'no_passed_practical_for_scope' using errcode = '55000';
    end if;
    if exists (select 1 from public.tutor_teaching_scopes sc where sc.tutor_id = p_tutor and sc.revoked_at is null and sc.subject_key = v_sub and lower(sc.curriculum) = v_cur
                  and sc.min_grade = v_min and sc.max_grade = v_max) then
      raise exception 'scope_exists' using errcode = '55000';
    end if;
    insert into public.tutor_teaching_scopes (tutor_id, subject_key, subject_name, curriculum, min_grade, max_grade, basis, subject_competency, teaching_competency, stage, evidence_note, standard_version, assessed_by)
    values (p_tutor, v_sub, v_name, upper(v_cur), v_min, v_max, 'academy', 'passed', 'passed', case when p_action = 'activate' then 'provisional' else v_stage end, btrim(p_note), v_ver, v_me)
    returning id into v_scope;
    if p_action = 'activate' then
      update public.tutor_teaching_stage set stage = 'provisional', basis = jsonb_build_object('reason', btrim(p_note), 'decided_by', v_me), standard_version = v_ver, changed_at = now(), changed_by = v_me where tutor_id = p_tutor;
      insert into public.academy_events (tutor_id, event, stage, standard_version) values (p_tutor, 'tutor_activated', 'provisional', v_ver);
    end if;
    return jsonb_build_object('stage', case when p_action = 'activate' then 'provisional' else v_stage end, 'scope_id', v_scope);
  end if;

  if p_action in ('confirm', 'extend', 'targeted_training', 'restrict_scope') then
    if v_stage <> 'provisional' then raise exception 'wrong_stage' using errcode = '55000'; end if;
    if p_checkpoint is null or p_checkpoint not in (3, 6, 10) then raise exception 'bad_checkpoint' using errcode = '22023'; end if;
    if not public.academy_reviewer_covers_tutor_scopes(v_me, p_tutor) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
    select count(*) into v_lessons from public.sessions x
      join public.tutor_teaching_stage s on s.tutor_id = x.tutor_id where x.tutor_id = p_tutor and x.status = 'completed' and x.completed_at >= s.changed_at;
    if v_lessons < p_checkpoint then raise exception 'checkpoint_not_reached' using errcode = '55000'; end if;
    if exists (select 1 from public.academy_provisional_reviews r where r.tutor_id = p_tutor and r.checkpoint = p_checkpoint and r.decision <> 'extend'
                  and r.decided_at >= (select s2.changed_at from public.tutor_teaching_stage s2 where s2.tutor_id = p_tutor)) then
      raise exception 'checkpoint_already_decided' using errcode = '55000';
    end if;
    v_to := v_stage;
    if p_action = 'restrict_scope' then
      v_scope := nullif(p_scope ->> 'scope_id', '')::uuid;
      if v_scope is null or not exists (select 1 from public.tutor_teaching_scopes sc where sc.id = v_scope and sc.tutor_id = p_tutor and sc.revoked_at is null) then
        raise exception 'bad_scope' using errcode = '22023';
      end if;
      update public.tutor_teaching_scopes set revoked_at = now(), revoke_reason = btrim(p_note) where id = v_scope;
      v_to := 'restricted';
    elsif p_action = 'confirm' and p_checkpoint = 10 then
      v_to := 'established';   -- the database refuses it without real-world observed evidence
    end if;
    insert into public.academy_provisional_reviews (tutor_id, checkpoint, lessons_counted, decision, note, decided_by, standard_version)
    values (p_tutor, p_checkpoint, v_lessons, p_action, btrim(p_note), v_me, v_ver);
    if v_to <> v_stage then
      update public.tutor_teaching_stage set stage = v_to, basis = jsonb_build_object('reason', btrim(p_note), 'decided_by', v_me, 'checkpoint', p_checkpoint), standard_version = v_ver, changed_at = now(), changed_by = v_me where tutor_id = p_tutor;
    end if;
    return jsonb_build_object('stage', v_to);
  end if;

  if p_action = 'suspend' then
    if not v_super then raise exception 'not allowed' using errcode = '42501'; end if;
    if not (v_stage = any (public.academy_teaching_stages()) or v_stage = 'competency_assessed') then raise exception 'wrong_stage' using errcode = '55000'; end if;
    update public.tutor_teaching_stage set stage = 'suspended', basis = jsonb_build_object('reason', btrim(p_note), 'decided_by', v_me, 'from', v_stage), standard_version = v_ver, changed_at = now(), changed_by = v_me where tutor_id = p_tutor;
    return jsonb_build_object('stage', 'suspended');
  end if;

  -- reinstate: a restriction by a reviewer authorised for the scope, a suspension by a super administrator (the appeal of a suspension is not built here)
  if v_stage = 'restricted' then
    if not public.academy_reviewer_covers_tutor_scopes(v_me, p_tutor) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
  elsif v_stage = 'suspended' then
    if not v_super then raise exception 'not allowed' using errcode = '42501'; end if;
  else
    raise exception 'wrong_stage' using errcode = '55000';
  end if;
  update public.tutor_teaching_stage set stage = 'provisional', basis = jsonb_build_object('reason', btrim(p_note), 'decided_by', v_me, 'from', v_stage), standard_version = v_ver, changed_at = now(), changed_by = v_me where tutor_id = p_tutor;
  return jsonb_build_object('stage', 'provisional');
end;
$$;
revoke all on function public.admin_academy_decide_stage(uuid, text, text, integer, jsonb) from public, anon;
grant execute on function public.admin_academy_decide_stage(uuid, text, text, integer, jsonb) to authenticated;
