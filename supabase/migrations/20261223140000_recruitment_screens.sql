-- RECRUITMENT STANDARDS, STAGE 5 (PM line 174 (h)): what the tutor sees and what the public sees. Additive; THE SCREENS ARE OFF. NOT applied until a PM publish line.
--
-- ONE new switch, `recruitment_screens_on` (default false). Every function below that a screen calls answers "nothing" while it is off (null or an empty list), so no tutor and
-- no parent sees any change. The rules behind the screens keep their own switches (assessment_engine_on, subject_monitoring_on, rating_disputes_on, reinstatement_on): this
-- switch only lets the SCREENS read what those rules have recorded. Nothing here writes, so there is nothing to undo except dropping the four functions and the setting.
--   tutor_my_standing()        the level progress (completed lessons and rated lessons as two separate numbers, the window, the ceiling) and every subject with its status
--   tutor_my_requests()        the tutor's own reinstatement requests and rating disputes, each with the officer's answer in the officer's words
--   tutor_my_warning(p_case)   the detail of one subject warning (what the notice said, the latest ratings of that subject, whether it is still open)
--   public_tutor_ratings(code) the ratings shown on a tutor's public page: valid ratings only, always with their count; a separate function so public_tutor_page is untouched

insert into public.system_settings (setting_key, setting_value, description) values
  ('recruitment_screens_on', 'false'::jsonb,
   'Recruitment standards, stage 5: when true, the tutor''s Teaching page shows the level progress, the status of each subject, the warning detail, rating disputes and reinstatement requests, and a tutor''s public page shows valid subject ratings with their counts. Default false: nobody sees any of it.')
on conflict (setting_key) do nothing;

create or replace function public.recruitment_screens_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select (s.setting_value #>> '{}')::boolean from public.system_settings s where s.setting_key = 'recruitment_screens_on'), false);
$$;
revoke all on function public.recruitment_screens_on() from public, anon;
grant execute on function public.recruitment_screens_on() to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------------------
-- 1. The tutor's standing: progress and subjects
create or replace function public.tutor_my_standing()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tutor uuid := auth.uid();
  v_engine boolean;
  v_progress jsonb := null;
  v_subjects jsonb;
  w record;
  c record;
  v_level text;
  v_last record;
begin
  perform public.dashboard_role('tutor');
  if not public.recruitment_screens_on() then
    return null;
  end if;
  v_engine := public.assessment_engine_on();

  if v_engine then
    select * into c from public.tutor_lesson_counters where tutor_id = v_tutor;
    -- the window now in force (a superseded one is archived under a negative number and never shown)
    select * into w from public.tutor_assessment_windows x where x.tutor_id = v_tutor and x.window_no > 0 order by x.window_no desc limit 1;
    select t.current_sub_tier_id into v_level from public.tutor_profiles t where t.id = v_tutor;
    select l.old_sub_tier as old_level, l.new_sub_tier as new_level, l.created_at as at into v_last
      from public.tutor_progression_logs l where l.tutor_id = v_tutor and l.action_type = 'DEMOTION' order by l.created_at desc limit 1;
    v_progress := jsonb_build_object(
      'level', v_level,
      'completed_lessons', coalesce(c.completed_lessons, 0),
      'rated_lessons', coalesce(c.valid_rated_lessons, 0),
      'window', case when w.id is null then null else jsonb_build_object(
          'number', w.window_no, 'status', w.status, 'rated', w.rated_count, 'low', w.low_count, 'after_demotion', w.after_demotion,
          'level_when_opened', w.level_when_opened, 'opened_at', w.opened_at, 'counted_from', w.counted_from) end,
      'ceiling', (select jsonb_build_object('level', k.ceiling_sub_tier_id, 'set_at', k.set_at) from public.tutor_level_ceilings k where k.tutor_id = v_tutor),
      'last_drop', case when v_last.at is null or w.id is null or not w.after_demotion then null
                        else jsonb_build_object('from', v_last.old_level, 'to', v_last.new_level, 'at', v_last.at) end,
      'review_case_open', exists (select 1 from public.tutor_account_review_cases a where a.tutor_id = v_tutor and a.status = 'open'));
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'key', s.k, 'name', s.n,
           'status', coalesce(os.status, 'active'),
           'reason', case when coalesce(os.status, 'active') in ('under_review', 'restricted', 'suspended', 'removed') then os.reason else null end,
           'min_grade', os.allowed_min_grade, 'max_grade', os.allowed_max_grade, 'decided_at', os.decided_at,
           'completed', coalesce(sc.completed_lessons, 0), 'rated', coalesce(sc.valid_rated_lessons, 0),
           'warning_case', (select cs.id from public.tutor_subject_cases cs where cs.tutor_id = v_tutor and cs.subject_key = s.k and cs.kind = 'warning' and cs.status = 'open' limit 1))
         order by s.n), '[]'::jsonb)
    into v_subjects
    from (select distinct c2.subject_key as k, c2.subject_name as n from public.tutor_subject_competencies c2
           where c2.tutor_id = v_tutor and c2.verification_status = 'verified' and c2.subject_key is not null) s
    left join public.tutor_offering_status os on os.tutor_id = v_tutor and os.subject_key = s.k
    left join public.tutor_subject_counters sc on sc.tutor_id = v_tutor and sc.subject_key = s.k;

  return jsonb_build_object(
    'progress', v_progress,
    'subjects', v_subjects,
    'disputes_open', public.rating_disputes_on(),
    'reinstatement_open', public.reinstatement_on());
end;
$$;
revoke all on function public.tutor_my_standing() from public, anon;
grant execute on function public.tutor_my_standing() to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 2. The tutor's own requests and the answers
create or replace function public.tutor_my_requests()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tutor uuid := auth.uid();
begin
  perform public.dashboard_role('tutor');
  if not public.recruitment_screens_on() then
    return null;
  end if;
  return jsonb_build_object(
    'reinstatements', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', q.id, 'subject', q.subject_name, 'kind', q.evidence_kind, 'status', q.status, 'asked_at', q.created_at,
               'decided_at', q.decided_at, 'answer', q.decision_note,
               'monitoring', (select m.status from public.subject_reinstatement_monitoring m where m.request_id = q.id))
             order by q.created_at desc)
        from public.offering_reinstatement_requests q where q.tutor_id = v_tutor), '[]'::jsonb),
    'disputes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', d.id, 'review_id', d.review_id, 'rating', rv.rating, 'subject', rv.subject_name, 'ground', d.ground, 'status', d.status,
               'asked_at', d.created_at, 'decided_at', d.decided_at, 'answer', d.decision_note)
             order by d.created_at desc)
        from public.rating_disputes d join public.reviews rv on rv.id = d.review_id where d.tutor_id = v_tutor), '[]'::jsonb));
end;
$$;
revoke all on function public.tutor_my_requests() from public, anon;
grant execute on function public.tutor_my_requests() to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 3. One subject warning, in detail (the tutor's own only)
create or replace function public.tutor_my_warning(p_case uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  cs public.tutor_subject_cases%rowtype;
begin
  perform public.dashboard_role('tutor');
  if not public.recruitment_screens_on() then
    return null;
  end if;
  select * into cs from public.tutor_subject_cases x where x.id = p_case and x.tutor_id = auth.uid() and x.kind = 'warning';
  if not found then
    return null;
  end if;
  return jsonb_build_object(
    'subject', cs.subject_name, 'status', cs.status, 'opened_at', cs.opened_at, 'resolved_at', cs.resolved_at,
    'low', cs.window_low, 'of', cs.window_size, 'rated_total', cs.rated_total,
    'answer', case when cs.status = 'resolved' then cs.outcome_note else null end,
    'latest', coalesce((
      select jsonb_agg(jsonb_build_object('rating', r.rating, 'low', r.low, 'at', r.done_at, 'grade', r.grade_level) order by r.done_at desc)
        from (select * from public.tutor_subject_ratings x where x.tutor_id = cs.tutor_id and x.subject_key = cs.subject_key
               order by x.done_at desc, x.session_id desc limit 10) r), '[]'::jsonb));
end;
$$;
revoke all on function public.tutor_my_warning(uuid) from public, anon;
grant execute on function public.tutor_my_warning(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 4. The public ratings. Valid ratings only (review_is_valid_rated: a real held lesson, the right people, not voided). The overall figure is the average of ALL the valid
-- ratings, never an average of the subject averages. Only the subject name, the average and the count leave the database: no learner, no comment, no date.
-- Answers null while the switch is off and for a page that does not exist or is not public.
create or replace function public.public_tutor_ratings(p_code text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_tutor uuid;
  v_overall jsonb;
  v_subjects jsonb;
begin
  if not public.recruitment_screens_on() then
    return null;
  end if;
  -- the same lookup as public_tutor_page: the owner of an active tutor code, whose page is switched on
  select pc.owner_tutor_id into v_tutor
    from public.promo_codes pc
   where pc.code = public.promo_normalise(p_code) and pc.owner_tutor_id is not null and pc.active
   limit 1;
  if v_tutor is null then
    return null;
  end if;
  if not exists (select 1 from public.tutor_public_profile x where x.tutor_id = v_tutor and x.is_public) then
    return null;
  end if;
  with valid as (
    select rv.rating, rv.subject_name from public.reviews rv where rv.tutor_id = v_tutor and public.review_is_valid_rated(rv.id)
  )
  select (select case when count(*) = 0 then null else jsonb_build_object('average', round(avg(rating)::numeric, 1), 'count', count(*)) end from valid),
         coalesce((select jsonb_agg(jsonb_build_object('subject', subject_name, 'average', round(a::numeric, 1), 'count', n) order by subject_name)
                     from (select subject_name, avg(rating) as a, count(*) as n from valid where subject_name is not null group by subject_name) g), '[]'::jsonb)
    into v_overall, v_subjects;
  return jsonb_build_object('overall', v_overall, 'subjects', v_subjects);
end;
$$;
revoke all on function public.public_tutor_ratings(text) from public;
grant execute on function public.public_tutor_ratings(text) to anon, authenticated;
