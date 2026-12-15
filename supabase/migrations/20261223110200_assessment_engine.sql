-- RECRUITMENT STANDARDS, STAGE 2 (PM line 170 (g) 4 to 6; spec sections 3, 4, 13 (D1 to D4, D8)). Additive; THE ENGINE IS OFF.
-- Everything below sits behind the setting `assessment_engine_on` (default false). With it OFF the level code, the notices, `my_level_progress` and
-- `tutor_drift_scan` do exactly what they do today: the live level function is RENAMED, untouched, to `fn_recalculate_tutor_tier_legacy`, and the old name
-- becomes a small wrapper that calls it while the switch is off. Turning the switch on is the PM's job, after the history dry run.
--
-- THE RULES (CEO, 9 Dec 2026):
--   * Two counters per tutor, kept apart: completed lessons and VALID RATED lessons (20261223110100). Unrated lessons are neutral.
--   * A WINDOW is a tutor's first ten valid rated lessons. A low rating is 1, 2 or 3 stars. Two low ratings inside a window FAIL it at the second one:
--     the tutor is moved down ONE level at once (the level held when the window opened, minus one step, never below the bottom level). Later good
--     ratings cannot undo it. Ten valid rated lessons with fewer than two low = passed (does not promote anyone by itself).
--   * After a failure a NEW independent window starts and counts only lessons completed after the failure took effect; a rating used in a failed window
--     is never used again. Every step is written to tutor_assessment_windows, tutor_assessment_ratings and tutor_assessment_events (the audit chain).
--   * A failure at the bottom level cannot go lower: it raises an ADMIN ACCOUNT REVIEW CASE and tells the tutor. Nothing is suspended automatically.
--   * D1 one penalty per event: final level = the LOWER of the window target and what ordinary maintenance gives. D2 the stored CEILING (the level the tutor
--     may not exceed) is set when a window fails and lifted when the next window is passed; then the ordinary rules decide. D3 the ceiling beats the rating
--     freeze (which returns early today) and the credential floor; an admin-assigned level is not protected (an officer reassigns by hand afterwards).
--     D4 the tutor's own stored price is left as it is.

insert into public.system_settings (setting_key, setting_value, description) values
  ('assessment_engine_on', 'false'::jsonb,
   'Recruitment standards, stage 2: when true, the first-ten-lessons window, the one-level demotion, the ceiling and the account-review case are in force and a demotion notice reads "Your tutor level has changed". Default false: the level code behaves exactly as before. Only the PM switches it (CEO, 9 Dec 2026).')
on conflict (setting_key) do nothing;

create or replace function public.assessment_engine_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select (s.setting_value #>> '{}')::boolean from public.system_settings s where s.setting_key = 'assessment_engine_on'), false);
$$;
revoke all on function public.assessment_engine_on() from public, anon;
grant execute on function public.assessment_engine_on() to authenticated, service_role;

-- ---- the tables (no browser can read or write any of them) ----
create table if not exists public.tutor_assessment_windows (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  window_no integer not null check (window_no >= 1),
  opened_at timestamptz not null,
  level_when_opened text not null references public.sub_tier_definitions(id),
  after_demotion boolean not null default false,
  counted_from timestamptz,
  status text not null default 'open' check (status in ('open', 'passed', 'failed')),
  rated_count integer not null default 0,
  low_count integer not null default 0,
  closed_at timestamptz,
  trigger_review_id uuid references public.reviews(id) on delete set null,
  target_level text references public.sub_tier_definitions(id),
  created_at timestamptz not null default now(),
  unique (tutor_id, window_no)
);
create unique index if not exists tutor_assessment_windows_one_open on public.tutor_assessment_windows (tutor_id) where status = 'open';
create index if not exists tutor_assessment_windows_level on public.tutor_assessment_windows (level_when_opened);
create index if not exists tutor_assessment_windows_target on public.tutor_assessment_windows (target_level);
create index if not exists tutor_assessment_windows_trigger on public.tutor_assessment_windows (trigger_review_id);

create table if not exists public.tutor_assessment_ratings (
  review_id uuid primary key references public.reviews(id) on delete cascade,
  window_id uuid not null references public.tutor_assessment_windows(id) on delete cascade,
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  session_id uuid references public.sessions(id) on delete set null,
  position integer not null check (position >= 1),
  rating integer not null check (rating between 1 and 5),
  low boolean not null,
  counted_at timestamptz not null default now()
);
create index if not exists tutor_assessment_ratings_window on public.tutor_assessment_ratings (window_id, position);
create index if not exists tutor_assessment_ratings_tutor on public.tutor_assessment_ratings (tutor_id);
create index if not exists tutor_assessment_ratings_session on public.tutor_assessment_ratings (session_id);

create table if not exists public.tutor_level_ceilings (
  tutor_id uuid primary key references public.tutor_profiles(id) on delete cascade,
  ceiling_sub_tier_id text not null references public.sub_tier_definitions(id),
  window_id uuid references public.tutor_assessment_windows(id) on delete set null,
  set_at timestamptz not null default now()
);
create index if not exists tutor_level_ceilings_level on public.tutor_level_ceilings (ceiling_sub_tier_id);
create index if not exists tutor_level_ceilings_window on public.tutor_level_ceilings (window_id);

create table if not exists public.tutor_assessment_events (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  window_id uuid references public.tutor_assessment_windows(id) on delete set null,
  event text not null,
  detail jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists tutor_assessment_events_tutor on public.tutor_assessment_events (tutor_id, created_at);
create index if not exists tutor_assessment_events_window on public.tutor_assessment_events (window_id);

create table if not exists public.tutor_account_review_cases (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  window_id uuid references public.tutor_assessment_windows(id) on delete set null,
  reason text not null,
  status text not null default 'open' check (status in ('open', 'closed')),
  outcome text check (outcome is null or outcome in ('no_action', 'warning', 'temporary_restriction', 'corrective_action', 'subject_suspension', 'temporary_platform_suspension', 'removal')),
  outcome_note text,
  closed_by uuid references public.profiles(id) on delete set null,
  closed_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index if not exists tutor_account_review_cases_one_open on public.tutor_account_review_cases (tutor_id) where status = 'open';
create index if not exists tutor_account_review_cases_window on public.tutor_account_review_cases (window_id);
create index if not exists tutor_account_review_cases_closed_by on public.tutor_account_review_cases (closed_by);

create table if not exists public.tutor_lesson_counters (
  tutor_id uuid primary key references public.tutor_profiles(id) on delete cascade,
  completed_lessons integer not null default 0,
  valid_rated_lessons integer not null default 0,
  updated_at timestamptz not null default now()
);

alter table public.tutor_assessment_windows enable row level security;
alter table public.tutor_assessment_ratings enable row level security;
alter table public.tutor_level_ceilings enable row level security;
alter table public.tutor_assessment_events enable row level security;
alter table public.tutor_account_review_cases enable row level security;
alter table public.tutor_lesson_counters enable row level security;
revoke all on public.tutor_assessment_windows, public.tutor_assessment_ratings, public.tutor_level_ceilings, public.tutor_assessment_events,
              public.tutor_account_review_cases, public.tutor_lesson_counters from anon, authenticated;

-- ---- small helpers ----
create or replace function public.level_below(p_level text)
returns text
language sql
stable
set search_path = public
as $$
  select coalesce(
    (select d.id from public.sub_tier_definitions d
      where d.max_allowed_rate < (select x.max_allowed_rate from public.sub_tier_definitions x where x.id = p_level)
      order by d.max_allowed_rate desc limit 1),
    p_level);
$$;
revoke all on function public.level_below(text) from public, anon, authenticated;

-- the level a tutor held at a moment: the last recorded move before it; with no later move on record, the level held now
create or replace function public.level_held_at(p_tutor uuid, p_at timestamptz)
returns text
language sql
stable
set search_path = public
as $$
  select case
    when not exists (select 1 from public.tutor_progression_logs l where l.tutor_id = p_tutor and l.action_type in ('PROMOTION', 'DEMOTION') and l.created_at > p_at)
      then (select tp.current_sub_tier_id from public.tutor_profiles tp where tp.id = p_tutor)
    else coalesce(
      (select l.new_sub_tier from public.tutor_progression_logs l where l.tutor_id = p_tutor and l.action_type in ('PROMOTION', 'DEMOTION') and l.created_at <= p_at
        order by l.created_at desc, l.id desc limit 1),
      (select l.old_sub_tier from public.tutor_progression_logs l where l.tutor_id = p_tutor and l.action_type in ('PROMOTION', 'DEMOTION')
        order by l.created_at asc, l.id asc limit 1),
      (select tp.current_sub_tier_id from public.tutor_profiles tp where tp.id = p_tutor))
  end;
$$;
revoke all on function public.level_held_at(uuid, timestamptz) from public, anon, authenticated;

-- ---- the window step: takes each new valid rated lesson into the tutor's window, in order ----
-- returns true when a window failed during THIS call (so the caller can write one notice for the event, not two)
create or replace function public.fn_assessment_step(p_tutor uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
  w public.tutor_assessment_windows%rowtype;
  v_last public.tutor_assessment_windows%rowtype;
  v_bottom text;
  v_target text;
  v_low boolean;
  v_new_window uuid;
  v_case uuid;
  v_failed_now boolean := false;
begin
  perform pg_advisory_xact_lock(hashtextextended('assessment:' || p_tutor::text, 0));
  select d.id into v_bottom from public.sub_tier_definitions d order by d.max_allowed_rate asc limit 1;

  for r in
    select rv.id as review_id, rv.rating, rv.session_id, rv.created_at as review_at, coalesce(se.completed_at, rv.created_at) as done_at
      from public.reviews rv
      join public.sessions se on se.id = rv.session_id
     where rv.tutor_id = p_tutor
       and public.review_is_valid_rated(rv.id)
       and not exists (select 1 from public.tutor_assessment_ratings x where x.review_id = rv.id)
     order by coalesce(se.completed_at, rv.created_at), rv.created_at, rv.id
  loop
    select * into w from public.tutor_assessment_windows where tutor_id = p_tutor and status = 'open';
    if not found then
      select * into v_last from public.tutor_assessment_windows where tutor_id = p_tutor order by window_no desc limit 1;
      if found then
        exit; -- the last window was passed: later lessons only count for the ordinary level rules
      end if;
      insert into public.tutor_assessment_windows (tutor_id, window_no, opened_at, level_when_opened)
      values (p_tutor, 1, r.done_at, coalesce(public.level_held_at(p_tutor, r.done_at), v_bottom))
      returning * into w;
      insert into public.tutor_assessment_events (tutor_id, window_id, event, detail, created_at)
      values (p_tutor, w.id, 'window_opened', jsonb_build_object('window_no', 1, 'level', w.level_when_opened), r.done_at);
    end if;

    -- a lesson completed before this window began does not count for it, and is never reused
    if w.counted_from is not null and r.done_at <= w.counted_from then
      continue;
    end if;

    v_low := r.rating <= 3;
    insert into public.tutor_assessment_ratings (review_id, window_id, tutor_id, session_id, position, rating, low, counted_at)
    values (r.review_id, w.id, p_tutor, r.session_id, w.rated_count + 1, r.rating, v_low, r.review_at);
    update public.tutor_assessment_windows
       set rated_count = rated_count + 1, low_count = low_count + case when v_low then 1 else 0 end
     where id = w.id
    returning * into w;

    if w.low_count >= 2 then
      v_failed_now := true;
      v_target := public.level_below(w.level_when_opened);
      update public.tutor_assessment_windows
         set status = 'failed', closed_at = r.review_at, trigger_review_id = r.review_id, target_level = v_target
       where id = w.id;
      insert into public.tutor_level_ceilings (tutor_id, ceiling_sub_tier_id, window_id, set_at)
      values (p_tutor, v_target, w.id, r.review_at)
      on conflict (tutor_id) do update set ceiling_sub_tier_id = excluded.ceiling_sub_tier_id, window_id = excluded.window_id, set_at = excluded.set_at;
      insert into public.tutor_assessment_events (tutor_id, window_id, event, detail, created_at)
      values (p_tutor, w.id, 'window_failed', jsonb_build_object('window_no', w.window_no, 'rated', w.rated_count, 'low', w.low_count,
              'level_when_opened', w.level_when_opened, 'target_level', v_target, 'trigger_review', r.review_id), r.review_at);
      insert into public.tutor_assessment_windows (tutor_id, window_no, opened_at, level_when_opened, after_demotion, counted_from)
      values (p_tutor, w.window_no + 1, r.review_at, v_target, true, r.review_at)
      returning id into v_new_window;
      insert into public.tutor_assessment_events (tutor_id, window_id, event, detail, created_at)
      values (p_tutor, v_new_window, 'window_opened', jsonb_build_object('window_no', w.window_no + 1, 'level', v_target, 'after_demotion', true), r.review_at);
      if w.level_when_opened = v_bottom then
        v_case := null;
        insert into public.tutor_account_review_cases (tutor_id, window_id, reason, created_at)
        values (p_tutor, w.id, 'Two ratings of 3 stars or lower in a window of ten rated lessons, at the bottom level (no lower level to move to).', r.review_at)
        on conflict (tutor_id) where status = 'open' do nothing
        returning id into v_case;
        if v_case is not null then
          insert into public.tutor_assessment_events (tutor_id, window_id, event, detail, created_at)
          values (p_tutor, w.id, 'account_review_raised', jsonb_build_object('case', v_case), r.review_at);
          insert into public.notifications (profile_id, type, title, body)
          values (p_tutor, 'tier_account_review', 'Your account is being reviewed',
                  'Two of your recent rated lessons were rated 3 stars or lower and you are already at the first level, so there is no lower level to move to. An administrator will review your account. If the ratings do not improve, you may lose your place on Tutorlage.');
        end if;
      end if;
    elsif w.rated_count >= 10 then
      update public.tutor_assessment_windows set status = 'passed', closed_at = r.review_at where id = w.id;
      insert into public.tutor_assessment_events (tutor_id, window_id, event, detail, created_at)
      values (p_tutor, w.id, 'window_passed', jsonb_build_object('window_no', w.window_no, 'rated', w.rated_count, 'low', w.low_count), r.review_at);
      if w.after_demotion and exists (select 1 from public.tutor_level_ceilings c where c.tutor_id = p_tutor) then
        delete from public.tutor_level_ceilings where tutor_id = p_tutor;
        insert into public.tutor_assessment_events (tutor_id, window_id, event, detail, created_at)
        values (p_tutor, w.id, 'ceiling_lifted', jsonb_build_object('window_no', w.window_no), r.review_at);
      end if;
    end if;
  end loop;

  insert into public.tutor_lesson_counters (tutor_id, completed_lessons, valid_rated_lessons, updated_at)
  select p_tutor,
         (select count(*) from public.sessions s where s.tutor_id = p_tutor and s.status = 'completed' and not (coalesce(s.gross_amount, 0) = 0 and coalesce(s.tutor_discount_rand, 0) > 0)),
         (select count(*) from public.reviews rv where rv.tutor_id = p_tutor and public.review_is_valid_rated(rv.id)),
         now()
  on conflict (tutor_id) do update set completed_lessons = excluded.completed_lessons, valid_rated_lessons = excluded.valid_rated_lessons, updated_at = excluded.updated_at;
  return v_failed_now;
end;
$$;
revoke all on function public.fn_assessment_step(uuid) from public, anon, authenticated;

-- ---- the level code: today's function is kept untouched as the legacy copy, and the old name chooses ----
do $$
begin
  if to_regprocedure('public.fn_recalculate_tutor_tier_legacy(uuid)') is null then
    alter function public.fn_recalculate_tutor_tier(uuid) rename to fn_recalculate_tutor_tier_legacy;
  end if;
end
$$;

-- the engine's version: the same maths as the legacy function, plus the window step, the ceiling, and the freeze that no longer stops a demotion
create or replace function public.fn_recalculate_tutor_tier_engine(p_tutor_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  c_rating_freeze constant text := 'Average rating dropped below 4.70 threshold.';
  v_completed_hours numeric(10, 2);
  v_prior numeric(10, 2);
  v_tier_hours numeric(10, 2);
  v_sessions integer;
  v_avg_rating numeric(3, 2);
  v_reviews_count integer;
  v_repeat_rate numeric(5, 2);
  v_avg_uplift numeric(5, 2);
  v_uplift_count integer;
  v_profile record;
  v_earned record;
  v_floor record;
  v_target record;
  v_current record;
  v_ceiling record;
  v_hold boolean := false;
  v_capped boolean := false;
  v_ordinary_id text;
  v_demotion boolean;
  v_window_failed boolean;
begin
  select coalesce(sum(duration_hours), 0), count(*) into v_completed_hours, v_sessions
  from public.sessions where tutor_id = p_tutor_id and status = 'completed' and not (coalesce(gross_amount, 0) = 0 and tutor_discount_rand > 0);

  select coalesce(sum(hours), 0) into v_prior from public.tutor_prior_hours where tutor_id = p_tutor_id and removed_at is null;
  v_tier_hours := v_completed_hours + v_prior;

  -- the displayed average keeps today's calculation; only a review an admin has invalidated is left out
  select coalesce(avg(rating), 0), count(*) into v_avg_rating, v_reviews_count
  from public.reviews rv where rv.tutor_id = p_tutor_id
    and not exists (select 1 from public.sessions s0 where s0.id = rv.session_id and coalesce(s0.gross_amount, 0) = 0 and s0.tutor_discount_rand > 0)
    and not exists (select 1 from public.review_invalidations i where i.review_id = rv.id);

  with student_counts as (
    select student_id, count(*) as session_count
    from public.sessions where tutor_id = p_tutor_id and status = 'completed' and not (coalesce(gross_amount, 0) = 0 and tutor_discount_rand > 0)
    group by student_id
  )
  select case when count(*) = 0 then 0
              else (count(*) filter (where session_count > 1))::numeric / count(*)::numeric * 100 end
  into v_repeat_rate from student_counts;

  select coalesce(avg(uplift_delta_pct), 0), count(distinct student_id) into v_avg_uplift, v_uplift_count
  from public.student_academic_records where tutor_id = p_tutor_id and current_score_pct is not null;

  select current_sub_tier_id, credential_floor_sub_tier_id, tier_frozen, freeze_reason into v_profile
  from public.tutor_profiles where id = p_tutor_id;
  if not found then
    return;
  end if;

  -- the window step runs BEFORE the freeze check, so a freeze can never stop an assessment demotion
  v_window_failed := public.fn_assessment_step(p_tutor_id);

  update public.tutor_profiles set
    total_completed_hours = v_completed_hours,
    total_sessions_completed = v_sessions,
    avg_rating = v_avg_rating,
    total_reviews_count = v_reviews_count,
    repeat_student_rate_pct = v_repeat_rate,
    avg_grade_uplift_pct = v_avg_uplift,
    qualified_uplift_students_count = v_uplift_count,
    updated_at = now()
  where id = p_tutor_id;

  if v_avg_rating < 4.70 and v_reviews_count >= 3 then
    if not coalesce(v_profile.tier_frozen, false) then
      update public.tutor_profiles set tier_frozen = true, freeze_reason = c_rating_freeze where id = p_tutor_id;
      if v_window_failed then
        -- one notice per event: the window's own notice (the level change or the account review) tells the tutor; the freeze still applies and is recorded in the assessment history
        insert into public.tutor_assessment_events (tutor_id, event, detail)
        values (p_tutor_id, 'freeze_applied', jsonb_build_object('reason', c_rating_freeze, 'notice', 'not written: the window event has its own notice'));
      else
        insert into public.tutor_progression_logs (tutor_id, old_sub_tier, new_sub_tier, action_type, message)
        values (p_tutor_id, v_profile.current_sub_tier_id, v_profile.current_sub_tier_id, 'FREEZE',
                'Rates frozen due to low rating.');
      end if;
    end if;
    v_hold := true;
  elsif coalesce(v_profile.tier_frozen, false) then
    if v_profile.freeze_reason = c_rating_freeze then
      update public.tutor_profiles set tier_frozen = false, freeze_reason = null where id = p_tutor_id;
    else
      v_hold := true;
    end if;
  end if;

  if v_hold then
    -- frozen: no ordinary movement either way; only the ceiling can still pull the level down
    select id, tier_id, max_allowed_rate into v_target from public.sub_tier_definitions where id = v_profile.current_sub_tier_id;
  else
    select id, tier_id, max_allowed_rate into v_earned
    from public.sub_tier_definitions
    where min_hours <= v_tier_hours
      and min_rating <= v_avg_rating
      and min_repeat_rate_pct <= v_repeat_rate
      and min_written_reviews <= v_reviews_count
      and min_distinct_students_uplift <= v_uplift_count
      and required_grade_uplift_pct <= v_avg_uplift
    order by max_allowed_rate desc
    limit 1;
    if v_earned.id is null then
      select id, tier_id, max_allowed_rate into v_earned from public.sub_tier_definitions where id = '1A';
    end if;

    v_target := v_earned;
    if v_profile.credential_floor_sub_tier_id is not null then
      select id, tier_id, max_allowed_rate into v_floor
      from public.sub_tier_definitions where id = v_profile.credential_floor_sub_tier_id;
      if v_floor.max_allowed_rate > v_target.max_allowed_rate then
        v_target := v_floor;
      end if;
    end if;
  end if;

  -- the stored ceiling: the lower of the ordinary result and the ceiling (one penalty per event); it beats the freeze and the credential floor
  select c.ceiling_sub_tier_id as id, d.max_allowed_rate into v_ceiling
  from public.tutor_level_ceilings c join public.sub_tier_definitions d on d.id = c.ceiling_sub_tier_id where c.tutor_id = p_tutor_id;
  if v_ceiling.id is not null and v_target.max_allowed_rate > v_ceiling.max_allowed_rate then
    v_ordinary_id := v_target.id;
    select id, tier_id, max_allowed_rate into v_target from public.sub_tier_definitions where id = v_ceiling.id;
    v_capped := true;
  end if;

  if v_target.id is distinct from v_profile.current_sub_tier_id then
    select id, max_allowed_rate into v_current
    from public.sub_tier_definitions where id = v_profile.current_sub_tier_id;
    v_demotion := not (v_target.max_allowed_rate > coalesce(v_current.max_allowed_rate, 0));

    update public.tutor_profiles
    set current_tier_id = v_target.tier_id, current_sub_tier_id = v_target.id, updated_at = now()
    where id = p_tutor_id;

    insert into public.tutor_progression_logs (tutor_id, old_sub_tier, new_sub_tier, action_type, message)
    values (
      p_tutor_id, v_profile.current_sub_tier_id, v_target.id,
      case when v_demotion then 'DEMOTION' else 'PROMOTION' end,
      case when not v_demotion
           then concat('Unlocked level ', v_target.id, '! Your price level is now R', v_target.max_allowed_rate, '.')
           when v_capped
           then concat('Your tutor level has changed from ', v_profile.current_sub_tier_id, ' to ', v_target.id,
                       '. Two of the ten rated lessons we look at were rated 3 stars or lower, so your level steps down by one. A new set of ten rated lessons starts now. Your qualifications and the subjects you are approved for are not affected.')
           else concat('Your tutor level has changed from ', v_profile.current_sub_tier_id, ' to ', v_target.id,
                       ', because your recent ratings and lessons no longer meet the requirements for level ', v_profile.current_sub_tier_id,
                       '. Your qualifications and the subjects you are approved for are not affected.') end
    );
    insert into public.tutor_assessment_events (tutor_id, event, detail)
    values (p_tutor_id, 'level_changed', jsonb_build_object('from', v_profile.current_sub_tier_id, 'to', v_target.id,
            'ordinary_result', coalesce(v_ordinary_id, v_target.id), 'ceiling', v_ceiling.id, 'capped_by_ceiling', v_capped, 'frozen', v_hold));
  end if;
end;
$$;
revoke all on function public.fn_recalculate_tutor_tier_engine(uuid) from public, anon, authenticated;

-- the old name: the legacy function while the switch is OFF (the default), the engine when it is ON
create or replace function public.fn_recalculate_tutor_tier(p_tutor_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if public.assessment_engine_on() then
    perform public.fn_recalculate_tutor_tier_engine(p_tutor_id);
  else
    perform public.fn_recalculate_tutor_tier_legacy(p_tutor_id);
  end if;
end;
$$;
revoke all on function public.fn_recalculate_tutor_tier(uuid) from public, anon, authenticated;
grant execute on function public.fn_recalculate_tutor_tier(uuid) to service_role;

-- ---- the demotion notice: one bell notice, one title (a promotion keeps its title); only while the engine is on ----
create or replace function public.fn_notify_on_progression_log()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  insert into notifications (profile_id, type, title, body)
  values (
    new.tutor_id,
    'tier_' || lower(new.action_type),
    case when new.action_type = 'PROMOTION' then 'Tier upgraded!'
         when new.action_type = 'DEMOTION' and public.assessment_engine_on() then 'Your tutor level has changed'
         else 'Account update' end,
    new.message
  );
  return new;
end;
$$;

-- ---- the tutor's own level progress and the nightly drift check read the ceiling too (nothing changes while the switch is off) ----
create or replace function public.my_level_progress()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  t record; cur record; nxt record;
  v_hours numeric; v_prior numeric; v_floor_rate numeric; v_tier4_open boolean;
  v_ceiling text;
  v_extra jsonb := '{}'::jsonb;
begin
  perform public.dashboard_role('tutor');
  select * into t from public.tutor_profiles where id = auth.uid();
  select * into cur from public.sub_tier_definitions where id = t.current_sub_tier_id;
  select coalesce(sum(hours), 0) into v_prior from public.tutor_prior_hours where tutor_id = t.id and removed_at is null;
  v_hours := coalesce(t.total_completed_hours, 0) + v_prior;
  select exists (select 1 from public.tutor_profiles x where x.current_tier_id = 4 and x.is_verified) into v_tier4_open;
  select * into nxt from public.sub_tier_definitions s
   where s.max_allowed_rate > coalesce(cur.max_allowed_rate, 0) and (s.tier_id <> 4 or t.current_tier_id = 4 or v_tier4_open)
   order by s.max_allowed_rate limit 1;
  select max_allowed_rate into v_floor_rate from public.sub_tier_definitions where id = t.credential_floor_sub_tier_id;
  if public.assessment_engine_on() then
    select c.ceiling_sub_tier_id into v_ceiling from public.tutor_level_ceilings c where c.tutor_id = t.id;
    if v_ceiling is not null then
      v_extra := jsonb_build_object('held_by_assessment', true, 'ceiling', v_ceiling);
    end if;
  end if;
  return jsonb_build_object(
    'current', jsonb_build_object('id', t.current_sub_tier_id, 'rate', cur.max_allowed_rate),
    'frozen', coalesce(t.tier_frozen, false),
    'frozen_reason', case when coalesce(t.tier_frozen, false) then t.freeze_reason else null end,
    'from_credential', t.credential_floor_sub_tier_id is not null and t.current_sub_tier_id = t.credential_floor_sub_tier_id,
    'top', nxt.id is null,
    'next', case when nxt.id is null then null else jsonb_build_object('id', nxt.id, 'rate', nxt.max_allowed_rate, 'crosses_tier', nxt.tier_id <> t.current_tier_id) end,
    'hours', case when nxt.id is null then null else jsonb_build_object('have', round(v_hours, 2), 'need', nxt.min_hours, 'met', v_hours >= nxt.min_hours) end,
    'rating', case when nxt.id is null then null else jsonb_build_object('have', round(coalesce(t.avg_rating, 0), 2), 'need', nxt.min_rating, 'met', coalesce(t.avg_rating, 0) >= nxt.min_rating) end,
    'reviews', case when nxt.id is null then null else jsonb_build_object('have', coalesce(t.total_reviews_count, 0), 'need', nxt.min_written_reviews, 'met', coalesce(t.total_reviews_count, 0) >= nxt.min_written_reviews) end,
    'repeat_rate_met', case when nxt.id is null or nxt.min_repeat_rate_pct = 0 then null else coalesce(t.repeat_student_rate_pct, 0) >= nxt.min_repeat_rate_pct end,
    'uplift_met', case when nxt.id is null or (nxt.min_distinct_students_uplift = 0 and nxt.required_grade_uplift_pct = 0) then null
                       else coalesce(t.qualified_uplift_students_count, 0) >= nxt.min_distinct_students_uplift and coalesce(t.avg_grade_uplift_pct, 0) >= nxt.required_grade_uplift_pct end)
    || v_extra;
end;
$$;

create or replace function public.tutor_drift_scan()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_today date := (now() at time zone 'Africa/Johannesburg')::date;
  t record;
  v_ready jsonb;
  v_earned_rate numeric;
  v_floor_rate numeric;
  v_cur_rate numeric;
  v_ceiling_rate numeric;
  v_hours numeric;
  v_n integer;
  v_engine boolean := public.assessment_engine_on();
begin
  create temporary table if not exists pg_temp.drift_now (tutor_id uuid, kind text, detail jsonb) on commit drop;
  delete from pg_temp.drift_now;
  for t in select tp.* from public.tutor_profiles tp where tp.is_verified loop
    v_ready := public.tutor_readiness(t.id);
    if not (v_ready ->> 'ready')::boolean then
      insert into pg_temp.drift_now values (t.id, 'not_ready', jsonb_build_object('reasons', v_ready -> 'reasons'));
    end if;
    if t.credential_floor_sub_tier_id is not null and not exists (
      select 1 from public.tutor_credentials c
      join public.credential_definitions d on d.code = c.credential_code
      where c.tutor_id = t.id and c.status = 'verified'
        and coalesce(c.assigned_sub_tier_id, d.entry_sub_tier_id) = t.credential_floor_sub_tier_id
        and (d.recency_years is null or c.obtained_on is null or c.obtained_on >= (v_today - make_interval(years => d.recency_years))::date)
    ) then
      insert into pg_temp.drift_now values (t.id, 'floor_without_credential', jsonb_build_object('floor', t.credential_floor_sub_tier_id));
    end if;
    select coalesce(sum(hours), 0) into v_hours from public.tutor_prior_hours where tutor_id = t.id and removed_at is null;
    select max(s.max_allowed_rate) into v_earned_rate from public.sub_tier_definitions s
     where s.min_hours <= coalesce(t.total_completed_hours, 0) + v_hours and s.min_rating <= coalesce(t.avg_rating, 0)
       and s.min_repeat_rate_pct <= coalesce(t.repeat_student_rate_pct, 0) and s.min_written_reviews <= coalesce(t.total_reviews_count, 0)
       and s.min_distinct_students_uplift <= coalesce(t.qualified_uplift_students_count, 0) and s.required_grade_uplift_pct <= coalesce(t.avg_grade_uplift_pct, 0);
    select max_allowed_rate into v_floor_rate from public.sub_tier_definitions where id = t.credential_floor_sub_tier_id;
    select max_allowed_rate into v_cur_rate from public.sub_tier_definitions where id = t.current_sub_tier_id;
    v_ceiling_rate := null;
    if v_engine then
      select d.max_allowed_rate into v_ceiling_rate from public.tutor_level_ceilings c join public.sub_tier_definitions d on d.id = c.ceiling_sub_tier_id where c.tutor_id = t.id;
    end if;
    -- the level the rules give is the ordinary result, held down by the ceiling; the ceiling also beats a freeze
    if v_cur_rate is not null
       and v_cur_rate > least(greatest(coalesce(v_earned_rate, 0), coalesce(v_floor_rate, 0)), coalesce(v_ceiling_rate, 'Infinity'::numeric))
       and (not coalesce(t.tier_frozen, false) or (v_ceiling_rate is not null and v_cur_rate > v_ceiling_rate)) then
      insert into pg_temp.drift_now values (t.id, 'level_unexplained', jsonb_build_object('level', t.current_sub_tier_id));
    end if;
    if exists (select 1 from public.tutor_subject_competencies c where c.tutor_id = t.id and c.verification_status::text = 'verified')
       and public.subject_approval_blocker(t.id) is not null then
      insert into pg_temp.drift_now values (t.id, 'subject_rule_not_met', jsonb_build_object('subjects',
        (select count(*) from public.tutor_subject_competencies c where c.tutor_id = t.id and c.verification_status::text = 'verified')));
    end if;
  end loop;
  insert into public.tutor_drift_findings (tutor_id, kind, detail)
  select n.tutor_id, n.kind, n.detail from pg_temp.drift_now n
  on conflict (tutor_id, kind) where resolved_at is null do update set detail = excluded.detail, last_seen = now();
  update public.tutor_drift_findings f set resolved_at = now()
   where f.resolved_at is null and not exists (select 1 from pg_temp.drift_now n where n.tutor_id = f.tutor_id and n.kind = f.kind);
  select count(*) into v_n from public.tutor_drift_findings where resolved_at is null;
  return v_n;
end;
$$;

-- ---- officers: what the engine did for a tutor, and the account-review cases ----
create or replace function public.admin_tutor_assessment(p_tutor uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can see this' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'engine_on', public.assessment_engine_on(),
    'counters', (select to_jsonb(c) - 'tutor_id' from public.tutor_lesson_counters c where c.tutor_id = p_tutor),
    'ceiling', (select c.ceiling_sub_tier_id from public.tutor_level_ceilings c where c.tutor_id = p_tutor),
    'windows', coalesce((select jsonb_agg(to_jsonb(w) - 'tutor_id' order by w.window_no) from public.tutor_assessment_windows w where w.tutor_id = p_tutor), '[]'::jsonb),
    'ratings', coalesce((select jsonb_agg(jsonb_build_object('window_id', r.window_id, 'position', r.position, 'rating', r.rating, 'low', r.low, 'review_id', r.review_id) order by r.window_id, r.position)
                           from public.tutor_assessment_ratings r where r.tutor_id = p_tutor), '[]'::jsonb),
    'events', coalesce((select jsonb_agg(jsonb_build_object('event', e.event, 'at', e.created_at, 'detail', e.detail) order by e.created_at, e.id)
                           from public.tutor_assessment_events e where e.tutor_id = p_tutor), '[]'::jsonb));
end;
$$;
revoke all on function public.admin_tutor_assessment(uuid) from public, anon;
grant execute on function public.admin_tutor_assessment(uuid) to authenticated;

create or replace function public.admin_account_review_cases()
returns table (id uuid, tutor_id uuid, window_id uuid, reason text, status text, outcome text, outcome_note text, created_at timestamptz, closed_at timestamptz)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can see this' using errcode = '42501';
  end if;
  return query
    select c.id, c.tutor_id, c.window_id, c.reason, c.status, c.outcome, c.outcome_note, c.created_at, c.closed_at
      from public.tutor_account_review_cases c order by (c.status = 'open') desc, c.created_at desc limit 200;
end;
$$;
revoke all on function public.admin_account_review_cases() from public, anon;
grant execute on function public.admin_account_review_cases() to authenticated;

-- an officer records what was decided; nothing here suspends or removes anyone by itself (that is a separate, deliberate step)
create or replace function public.admin_close_account_review(p_case uuid, p_outcome text, p_note text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  c public.tutor_account_review_cases%rowtype;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can close a review' using errcode = '42501';
  end if;
  if p_outcome not in ('no_action', 'warning', 'temporary_restriction', 'corrective_action', 'subject_suspension', 'temporary_platform_suspension', 'removal') then
    raise exception 'Choose a listed outcome';
  end if;
  if length(btrim(coalesce(p_note, ''))) < 10 then
    raise exception 'Say what was decided and why (at least 10 characters)';
  end if;
  if p_outcome = 'removal' and not public.admin_role_in(array['super_admin']) then
    raise exception 'Only a super admin can record a removal' using errcode = '42501';
  end if;
  select * into c from public.tutor_account_review_cases where id = p_case for update;
  if not found then
    raise exception 'No such case';
  end if;
  if c.status = 'closed' then
    raise exception 'That case is already closed';
  end if;
  update public.tutor_account_review_cases
     set status = 'closed', outcome = p_outcome, outcome_note = btrim(p_note), closed_by = auth.uid(), closed_at = now()
   where id = p_case;
  insert into public.tutor_assessment_events (tutor_id, window_id, event, detail)
  values (c.tutor_id, c.window_id, 'account_review_closed', jsonb_build_object('case', p_case, 'outcome', p_outcome));
  perform public.log_admin_event('tutor_rejected', 'tutor_account_review_cases', p_case, jsonb_build_object('outcome', p_outcome));
end;
$$;
revoke all on function public.admin_close_account_review(uuid, text, text) from public, anon;
grant execute on function public.admin_close_account_review(uuid, text, text) to authenticated;
