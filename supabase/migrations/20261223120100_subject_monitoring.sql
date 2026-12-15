-- RECRUITMENT STANDARDS, STAGE 3, part 2 of 2 (PM line 172 (e) 1 and 4; spec sections 5, 8, 9, 23.2). Additive; MONITORING IS OFF. NOT applied until a PM publish line.
--
-- SUBJECT MONITORING (behind the setting `subject_monitoring_on`, default false; with it OFF nothing below runs and the level code is exactly what it was):
--   * Each valid rated lesson (stage 2: `review_is_valid_rated`) that carries a subject (the snapshot taken when the lesson was booked) is recorded ONCE in a
--     ledger, under the tutor and the subject KEY. A lesson with no subject counts for no subject. A rating without evidence stays neutral.
--   * The rolling window of a subject is the LATEST TEN valid ratings of that tutor in that subject, newest first by the time the LESSON was completed, then the
--     lesson id (never by when the review arrived). Nothing is routine before FIVE valid ratings in the subject.
--   * 2 or more low ratings (1, 2 or 3 stars) in the latest ten: a WARNING case and one bell notice (the §23.2 words). 3 or more: an ADMIN FLAG in the
--     queue, and the subject goes "under review" (bookings stay open). NOTHING is suspended or restricted automatically: only an admin decision does that.
--   * One state per warning and per flag: a partial unique index allows one OPEN warning and one OPEN flag per tutor and subject, so a recalculation, a repeat
--     call or two calls at once never add a second. A warning clears itself when the pattern is gone; a new one needs a new pattern. A flag stays until an
--     admin decides.
--   * After an admin decision on a subject, only lessons completed AFTER the decision count towards a new case (the same rule as a closed assessment
--     window: a late review of an older lesson is recorded and shown but never re-opens a decided matter). While a subject is suspended or removed,
--     new ratings are recorded and nothing new is opened.
--   * Separate counters per tutor and subject (completed lessons, valid rated lessons, the latest-ten figures, the internal sample-size class) are kept for the admin.
--   * Not in this stage (Stage 4): disputes, reinstatement with increased monitoring, the optional reason category on a low rating. An invalidated rating is
--     already left out of the window (validity is read live); an open case it caused stays for an admin to close.

insert into public.system_settings (setting_key, setting_value, description) values
  ('subject_monitoring_on', 'false'::jsonb,
   'Recruitment standards, stage 3: when true, valid rated lessons are tracked per tutor and subject, a tutor is warned at two low ratings in the latest ten (with at least five valid ratings), and an admin flag is raised at three. Nothing is suspended or restricted automatically. Default false.')
on conflict (setting_key) do nothing;

create or replace function public.subject_monitoring_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select (s.setting_value #>> '{}')::boolean from public.system_settings s where s.setting_key = 'subject_monitoring_on'), false);
$$;
revoke all on function public.subject_monitoring_on() from public, anon;
grant execute on function public.subject_monitoring_on() to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------------------
-- 1. Tables (no browser can read or write any of them)
create table if not exists public.tutor_subject_ratings (
  review_id uuid primary key references public.reviews(id) on delete cascade,
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  session_id uuid references public.sessions(id) on delete set null,
  subject_key text not null,
  subject_name text not null,
  grade_level text,
  offering_key text not null,
  rating integer not null check (rating between 1 and 5),
  low boolean not null,
  done_at timestamptz not null,
  counted_at timestamptz not null default now()
);
create index if not exists tutor_subject_ratings_window on public.tutor_subject_ratings (tutor_id, subject_key, done_at desc, session_id desc);
create index if not exists tutor_subject_ratings_session on public.tutor_subject_ratings (session_id);

create table if not exists public.tutor_subject_cases (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  subject_key text not null,
  offering_key text not null,
  subject_name text not null,
  kind text not null check (kind in ('warning', 'flag')),
  status text not null default 'open' check (status in ('open', 'resolved')),
  window_size integer not null,
  window_low integer not null,
  rated_total integer not null,
  trigger_review_id uuid references public.reviews(id) on delete set null,
  opened_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid references public.profiles(id) on delete set null,
  outcome text,
  outcome_note text
);
create unique index if not exists tutor_subject_cases_one_open on public.tutor_subject_cases (tutor_id, subject_key, kind) where status = 'open';
create index if not exists tutor_subject_cases_trigger on public.tutor_subject_cases (trigger_review_id);
create index if not exists tutor_subject_cases_resolved_by on public.tutor_subject_cases (resolved_by);
create index if not exists tutor_subject_cases_kind on public.tutor_subject_cases (kind, status, opened_at);

create table if not exists public.tutor_subject_counters (
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  subject_key text not null,
  subject_name text not null,
  completed_lessons integer not null default 0,
  valid_rated_lessons integer not null default 0,
  window_size integer not null default 0,
  window_low integer not null default 0,
  sample_class text not null default 'none',
  updated_at timestamptz not null default now(),
  primary key (tutor_id, subject_key)
);

create table if not exists public.tutor_demotion_reviews (
  window_id uuid primary key references public.tutor_assessment_windows(id) on delete cascade,
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  outcome text not null check (outcome in ('confirmed', 'referred')),
  note text not null,
  reviewed_by uuid references public.profiles(id) on delete set null,
  reviewed_at timestamptz not null default now()
);
create index if not exists tutor_demotion_reviews_tutor on public.tutor_demotion_reviews (tutor_id);
create index if not exists tutor_demotion_reviews_by on public.tutor_demotion_reviews (reviewed_by);

alter table public.tutor_subject_ratings enable row level security;
alter table public.tutor_subject_cases enable row level security;
alter table public.tutor_subject_counters enable row level security;
alter table public.tutor_demotion_reviews enable row level security;
revoke all on public.tutor_subject_ratings, public.tutor_subject_cases, public.tutor_subject_counters, public.tutor_demotion_reviews from anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 2. Small helpers
create or replace function public.sample_size_class(p_n integer)
returns text
language sql
immutable
set search_path = public
as $$
  select case when coalesce(p_n, 0) <= 0 then 'none' when p_n < 5 then 'limited' when p_n < 10 then 'developing'
              when p_n < 25 then 'established' when p_n < 100 then 'substantial' else 'extensive' end;
$$;
revoke all on function public.sample_size_class(integer) from public, anon, authenticated;

-- the offering a lesson's subject belongs to: the tutor's own subject of the same key (live or stopped), else one that covers it, else the lesson's own key
create or replace function public.resolve_offering_key(p_tutor uuid, p_subject text, p_grade text)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (select c.subject_key from public.tutor_subject_competencies c where c.tutor_id = p_tutor and c.subject_key = public.subject_key(p_subject) limit 1),
    (select h.subject_key from public.tutor_subject_offering_history h where h.tutor_id = p_tutor and h.subject_key = public.subject_key(p_subject) limit 1),
    (select c.subject_key from public.tutor_subject_competencies c where c.tutor_id = p_tutor and public.subject_covers(p_subject, c.subject_name, p_grade) order by c.subject_key limit 1),
    public.subject_key(p_subject));
$$;
revoke all on function public.resolve_offering_key(uuid, text, text) from public, anon, authenticated;

-- the figures of one subject: valid ratings counted (after p_since, when given), how many are in the latest ten, how many of those are low
create or replace function public.subject_window_stats(p_tutor uuid, p_key text, p_since timestamptz)
returns table (total integer, n integer, low integer)
language sql
stable
security definer
set search_path = public
as $$
  with e as (
    select r.review_id, r.low, r.done_at, r.session_id
      from public.tutor_subject_ratings r
     where r.tutor_id = p_tutor and r.subject_key = p_key
       and (p_since is null or r.done_at > p_since)
       and public.review_is_valid_rated(r.review_id)),
  latest as (select * from e order by done_at desc, session_id desc nulls last, review_id desc limit 10)
  select (select count(*) from e)::integer, (select count(*) from latest)::integer, (select count(*) from latest where latest.low)::integer;
$$;
revoke all on function public.subject_window_stats(uuid, text, timestamptz) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 3. The monitor: look at one subject of one tutor, open or clear what the figures say (idempotent)
create or replace function public.fn_subject_monitor_evaluate(p_tutor uuid, p_key text, p_trigger_review uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text;
  v_offer text;
  v_status text;
  v_since timestamptz;
  v_total integer;
  v_n integer;
  v_low integer;
  v_case uuid;
  v_cleared integer;
begin
  select r.subject_name, r.offering_key into v_name, v_offer
    from public.tutor_subject_ratings r where r.tutor_id = p_tutor and r.subject_key = p_key order by r.done_at desc, r.session_id desc nulls last limit 1;
  if v_name is null then
    return;
  end if;
  -- only lessons completed after the last admin decision on this subject count for a new case
  select max(x.t) into v_since from (
    select c.resolved_at as t from public.tutor_subject_cases c where c.tutor_id = p_tutor and c.subject_key = p_key and c.kind = 'flag' and c.status = 'resolved'
    union all
    select d.decided_at from public.tutor_offering_decisions d where d.tutor_id = p_tutor and d.subject_key = v_offer and d.source = 'admin'
  ) x;
  select s.total, s.n, s.low into v_total, v_n, v_low from public.subject_window_stats(p_tutor, p_key, v_since) s;
  select coalesce((select o.status from public.tutor_offering_status o where o.tutor_id = p_tutor and o.subject_key = v_offer), 'active') into v_status;

  -- a warning clears when the pattern is gone (a new one needs a new pattern)
  if v_total < 5 or v_low < 2 then
    update public.tutor_subject_cases set status = 'resolved', resolved_at = now(), outcome = 'pattern_cleared'
     where tutor_id = p_tutor and subject_key = p_key and kind = 'warning' and status = 'open';
    get diagnostics v_cleared = row_count;
    if v_cleared > 0 then
      insert into public.tutor_assessment_events (tutor_id, event, detail)
      values (p_tutor, 'subject_warning_cleared', jsonb_build_object('subject', v_name, 'low', v_low, 'rated', v_total));
    end if;
  end if;

  if v_status in ('suspended', 'removed') then
    return;   -- an admin has decided: ratings are recorded, nothing new is opened
  end if;

  if v_total >= 5 and v_low >= 2 then
    v_case := null;
    insert into public.tutor_subject_cases (tutor_id, subject_key, offering_key, subject_name, kind, window_size, window_low, rated_total, trigger_review_id)
    values (p_tutor, p_key, v_offer, v_name, 'warning', v_n, v_low, v_total, p_trigger_review)
    on conflict (tutor_id, subject_key, kind) where status = 'open' do nothing
    returning id into v_case;
    if v_case is not null then
      insert into public.tutor_assessment_events (tutor_id, event, detail)
      values (p_tutor, 'subject_warning', jsonb_build_object('case', v_case, 'subject', v_name, 'low', v_low, 'window', v_n, 'rated', v_total));
      insert into public.notifications (profile_id, type, title, body)
      values (p_tutor, 'subject_warning', v_name || ' performance warning',
              'Your recent ' || v_name || ' lessons have received two ratings of three stars or below. Please review your lesson preparation, subject knowledge and student feedback. Continued poor performance may result in administrative review and restrictions on your ability to offer this subject.');
    end if;
  end if;

  if v_total >= 5 and v_low >= 3 then
    v_case := null;
    insert into public.tutor_subject_cases (tutor_id, subject_key, offering_key, subject_name, kind, window_size, window_low, rated_total, trigger_review_id)
    values (p_tutor, p_key, v_offer, v_name, 'flag', v_n, v_low, v_total, p_trigger_review)
    on conflict (tutor_id, subject_key, kind) where status = 'open' do nothing
    returning id into v_case;
    if v_case is not null then
      insert into public.tutor_assessment_events (tutor_id, event, detail)
      values (p_tutor, 'subject_flag', jsonb_build_object('case', v_case, 'subject', v_name, 'low', v_low, 'window', v_n, 'rated', v_total));
      if v_status = 'active' then
        -- "under review": bookings stay open; this writes the one notice for the event
        perform public.apply_offering_status(p_tutor, v_offer, 'under_review', null, null,
          'Automatic review flag: ' || v_low || ' of the latest ' || v_n || ' ratings are 3 stars or below.', v_case, 'monitor', 'flag_opened');
      end if;
    end if;
  end if;
end;
$$;
revoke all on function public.fn_subject_monitor_evaluate(uuid, text, uuid) from public, anon, authenticated;

create or replace function public.fn_subject_monitor_step(p_tutor uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
  k record;
  v_added integer;
begin
  perform pg_advisory_xact_lock(hashtextextended('subjectmon:' || p_tutor::text, 0));

  for r in
    select rv.id as review_id, rv.rating, rv.subject_name, rv.grade_level, se.id as session_id, coalesce(se.completed_at, rv.created_at) as done_at
      from public.reviews rv
      join public.sessions se on se.id = rv.session_id
     where rv.tutor_id = p_tutor
       and nullif(btrim(coalesce(rv.subject_name, '')), '') is not null
       and public.review_is_valid_rated(rv.id)
       and not exists (select 1 from public.tutor_subject_ratings x where x.review_id = rv.id)
     order by coalesce(se.completed_at, rv.created_at), se.id, rv.id
  loop
    insert into public.tutor_subject_ratings (review_id, tutor_id, session_id, subject_key, subject_name, grade_level, offering_key, rating, low, done_at)
    values (r.review_id, p_tutor, r.session_id, public.subject_key(r.subject_name), r.subject_name, r.grade_level,
            public.resolve_offering_key(p_tutor, r.subject_name, r.grade_level), r.rating, r.rating <= 3, r.done_at)
    on conflict (review_id) do nothing;
    get diagnostics v_added = row_count;
    if v_added > 0 then
      perform public.fn_subject_monitor_evaluate(p_tutor, public.subject_key(r.subject_name), r.review_id);
    end if;
  end loop;

  -- every subject with a record is looked at once more: an invalidated rating can clear a warning
  for k in select distinct x.subject_key from public.tutor_subject_ratings x where x.tutor_id = p_tutor loop
    perform public.fn_subject_monitor_evaluate(p_tutor, k.subject_key, null);
  end loop;

  -- the separate counters
  insert into public.tutor_subject_counters (tutor_id, subject_key, subject_name, completed_lessons, valid_rated_lessons, window_size, window_low, sample_class, updated_at)
  select p_tutor, ks.subject_key, ks.subject_name,
         (select count(*) from public.sessions s where s.tutor_id = p_tutor and s.status = 'completed' and public.subject_key(s.subject_name) = ks.subject_key
             and not (coalesce(s.gross_amount, 0) = 0 and coalesce(s.tutor_discount_rand, 0) > 0)),
         st.total, st.n, st.low, public.sample_size_class(st.total), now()
    from (
      select x.subject_key, min(x.subject_name) as subject_name from (
        select r2.subject_key, r2.subject_name from public.tutor_subject_ratings r2 where r2.tutor_id = p_tutor
        union all
        select public.subject_key(s2.subject_name), s2.subject_name from public.sessions s2
         where s2.tutor_id = p_tutor and s2.status = 'completed' and nullif(btrim(coalesce(s2.subject_name, '')), '') is not null
      ) x group by x.subject_key
    ) ks
    cross join lateral public.subject_window_stats(p_tutor, ks.subject_key, null) st
  on conflict (tutor_id, subject_key) do update
     set subject_name = excluded.subject_name, completed_lessons = excluded.completed_lessons, valid_rated_lessons = excluded.valid_rated_lessons,
         window_size = excluded.window_size, window_low = excluded.window_low, sample_class = excluded.sample_class, updated_at = excluded.updated_at;
end;
$$;
revoke all on function public.fn_subject_monitor_step(uuid) from public, anon, authenticated;

-- the one place the level code is called from: with the monitoring switch OFF this is exactly the stage 2 wrapper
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
  if public.subject_monitoring_on() then
    perform public.fn_subject_monitor_step(p_tutor_id);
  end if;
end;
$$;
revoke all on function public.fn_recalculate_tutor_tier(uuid) from public, anon, authenticated;
grant execute on function public.fn_recalculate_tutor_tier(uuid) to service_role;

-- ---------------------------------------------------------------------------------------------------------
-- 4. Admin decisions
-- a flag is closed with one of the outcomes the spec lists; the reason is required; the status, the notice, the decision log and the audit log follow from it
create or replace function public.admin_decide_subject_case(p_case uuid, p_outcome text, p_note text, p_min text default null, p_max text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  c public.tutor_subject_cases%rowtype;
  v_status text;
  v_new text;
  v_notice text;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can decide a flag' using errcode = '42501';
  end if;
  if p_outcome not in ('no_action', 'warn', 'request_explanation', 'corrective_action', 'restrict_grades', 'suspend_subject', 'refer_account_review') then
    raise exception 'Choose a listed outcome';
  end if;
  if length(btrim(coalesce(p_note, ''))) < 10 then
    raise exception 'Say what was decided and why (at least 10 characters)';
  end if;
  select * into c from public.tutor_subject_cases where id = p_case for update;
  if not found or c.kind <> 'flag' then
    raise exception 'No such flag';
  end if;
  if c.status <> 'open' then
    raise exception 'That flag is already decided';
  end if;
  select coalesce((select o.status from public.tutor_offering_status o where o.tutor_id = c.tutor_id and o.subject_key = c.offering_key), 'active') into v_status;
  v_new := case p_outcome when 'restrict_grades' then 'restricted' when 'suspend_subject' then 'suspended'
                          else case when v_status = 'under_review' then 'active' else v_status end end;
  v_notice := case p_outcome
    when 'no_action' then 'Tutorlage looked at your recent ' || c.subject_name || ' lessons and made no change.'
    when 'warn' then 'Tutorlage looked at your recent ' || c.subject_name || ' lessons and has a reminder for you. You can keep taking bookings.'
    when 'request_explanation' then 'Tutorlage looked at your recent ' || c.subject_name || ' lessons and will ask you for some information about them. You can keep taking bookings.'
    when 'corrective_action' then 'Tutorlage looked at your recent ' || c.subject_name || ' lessons and would like you to work on a few things. You can keep taking bookings. We will be in touch.'
    when 'refer_account_review' then 'Tutorlage will look at your account as a whole. We will be in touch.'
    else null end;
  update public.tutor_subject_cases set status = 'resolved', resolved_at = now(), resolved_by = auth.uid(), outcome = p_outcome, outcome_note = btrim(p_note)
   where id = p_case;
  -- a warning on the same subject is superseded by the decision
  update public.tutor_subject_cases set status = 'resolved', resolved_at = now(), resolved_by = auth.uid(), outcome = 'superseded', outcome_note = 'The flag was decided.'
   where tutor_id = c.tutor_id and subject_key = c.subject_key and kind = 'warning' and status = 'open';
  perform public.apply_offering_status(c.tutor_id, c.offering_key, v_new, p_min, p_max, btrim(p_note), p_case, 'admin', p_outcome, v_notice);
  if p_outcome = 'refer_account_review' then
    insert into public.tutor_account_review_cases (tutor_id, reason)
    values (c.tutor_id, 'Referred from a subject review of ' || c.subject_name || ': ' || btrim(p_note))
    on conflict (tutor_id) where status = 'open' do nothing;
  end if;
  insert into public.tutor_assessment_events (tutor_id, event, detail)
  values (c.tutor_id, 'subject_flag_decided', jsonb_build_object('case', p_case, 'outcome', p_outcome, 'subject', c.subject_name));
  perform public.log_admin_event(case when p_outcome = 'no_action' then 'tutor_approved' else 'tutor_rejected' end, 'tutor_subject_cases', p_case,
                                 jsonb_build_object('outcome', p_outcome, 'subject', c.subject_name));
end;
$$;
revoke all on function public.admin_decide_subject_case(uuid, text, text, text, text) from public, anon;
grant execute on function public.admin_decide_subject_case(uuid, text, text, text, text) to authenticated;

-- a level drop is looked at by a person: confirmed, or referred for an account review (the drop itself is not undone here: that is the dispute stage)
create or replace function public.admin_review_demotion(p_window uuid, p_outcome text, p_note text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  w public.tutor_assessment_windows%rowtype;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can review a level drop' using errcode = '42501';
  end if;
  if p_outcome not in ('confirmed', 'referred') then
    raise exception 'Choose a listed outcome';
  end if;
  if length(btrim(coalesce(p_note, ''))) < 10 then
    raise exception 'Say what was decided and why (at least 10 characters)';
  end if;
  select * into w from public.tutor_assessment_windows where id = p_window for update;
  if not found or w.status <> 'failed' then
    raise exception 'No such level drop';
  end if;
  if exists (select 1 from public.tutor_demotion_reviews r where r.window_id = p_window) then
    raise exception 'That level drop is already reviewed';
  end if;
  insert into public.tutor_demotion_reviews (window_id, tutor_id, outcome, note, reviewed_by) values (p_window, w.tutor_id, p_outcome, btrim(p_note), auth.uid());
  if p_outcome = 'referred' then
    insert into public.tutor_account_review_cases (tutor_id, window_id, reason)
    values (w.tutor_id, p_window, 'Referred after a level drop was reviewed: ' || btrim(p_note))
    on conflict (tutor_id) where status = 'open' do nothing;
  end if;
  insert into public.tutor_assessment_events (tutor_id, window_id, event, detail)
  values (w.tutor_id, p_window, 'demotion_reviewed', jsonb_build_object('outcome', p_outcome));
  perform public.log_admin_event(case when p_outcome = 'confirmed' then 'tutor_approved' else 'tutor_rejected' end, 'tutor_demotion_reviews', p_window, jsonb_build_object('outcome', p_outcome));
end;
$$;
revoke all on function public.admin_review_demotion(uuid, text, text) from public, anon;
grant execute on function public.admin_review_demotion(uuid, text, text) to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 5. The queue: subject flags, level drops, Level 1 account reviews, rated lessons without evidence; open ones, and (on request) the decided ones too
create or replace function public.admin_subject_level_queue(p_include_done boolean default false)
returns table (item_kind text, item_id uuid, tutor_id uuid, tutor_name text, subject text, summary text, opened_at timestamptz,
               item_status text, decision text, reason text, decided_by_name text, decided_at timestamptz)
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
  select * from (
    select 'subject_flag'::text as item_kind, c.id as item_id, c.tutor_id as tutor_id, coalesce(pr.full_name, 'Tutor') as tutor_name, c.subject_name as subject,
           c.window_low || ' of the latest ' || c.window_size || ' ratings are 3 stars or below (' || c.rated_total || ' valid ratings in this subject)' as summary,
           c.opened_at as opened_at, case when c.status = 'open' then 'open' else 'done' end as item_status, c.outcome as decision, c.outcome_note as reason,
           dp.full_name as decided_by_name, c.resolved_at as decided_at
      from public.tutor_subject_cases c
      left join public.profiles pr on pr.id = c.tutor_id
      left join public.profiles dp on dp.id = c.resolved_by
     where c.kind = 'flag' and (p_include_done or c.status = 'open')
    union all
    select 'demotion_review'::text, w.id, w.tutor_id, coalesce(pr.full_name, 'Tutor'), null::text,
           'Moved from level ' || w.level_when_opened || ' to ' || coalesce(w.target_level, '?') || ' after ' || w.low_count || ' low ratings in ' || w.rated_count || ' rated lessons',
           coalesce(w.closed_at, w.created_at), case when dr.window_id is null then 'open' else 'done' end, dr.outcome, dr.note, dp.full_name, dr.reviewed_at
      from public.tutor_assessment_windows w
      left join public.tutor_demotion_reviews dr on dr.window_id = w.id
      left join public.profiles pr on pr.id = w.tutor_id
      left join public.profiles dp on dp.id = dr.reviewed_by
     where w.status = 'failed' and (p_include_done or dr.window_id is null)
    union all
    select 'account_review'::text, a.id, a.tutor_id, coalesce(pr.full_name, 'Tutor'), null::text, a.reason,
           a.created_at, case when a.status = 'open' then 'open' else 'done' end, a.outcome, a.outcome_note, dp.full_name, a.closed_at
      from public.tutor_account_review_cases a
      left join public.profiles pr on pr.id = a.tutor_id
      left join public.profiles dp on dp.id = a.closed_by
     where p_include_done or a.status = 'open'
    union all
    select 'lesson_without_evidence'::text, l.session_id, l.tutor_id, coalesce(pr.full_name, 'Tutor'), (select s.subject_name from public.sessions s where s.id = l.session_id),
           'A ' || l.rating || '-star rated lesson with no proof that both people were in the room',
           coalesce(l.completed_at, l.scheduled_start), 'open', null::text, null::text, null::text, null::timestamptz
      from public.admin_rated_lessons_without_evidence() l
      left join public.profiles pr on pr.id = l.tutor_id
    union all
    select 'lesson_without_evidence'::text, k.session_id, se.tutor_id, coalesce(pr.full_name, 'Tutor'), se.subject_name,
           'Confirmed as a lesson that was held', coalesce(se.completed_at, se.scheduled_start), 'done', 'confirmed', k.note, dp.full_name, k.created_at
      from public.session_admin_confirmations k
      join public.sessions se on se.id = k.session_id
      left join public.profiles pr on pr.id = se.tutor_id
      left join public.profiles dp on dp.id = k.confirmed_by
     where p_include_done
  ) q
  order by (q.item_status = 'open') desc, 7 desc
  limit 400;
end;
$$;
revoke all on function public.admin_subject_level_queue(boolean) from public, anon;
grant execute on function public.admin_subject_level_queue(boolean) to authenticated;

-- one flag in full: the figures, the latest ratings, the tutor's statuses and past decisions
create or replace function public.admin_subject_case_detail(p_case uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  c public.tutor_subject_cases%rowtype;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can see this' using errcode = '42501';
  end if;
  select * into c from public.tutor_subject_cases where id = p_case;
  if not found then
    raise exception 'No such flag';
  end if;
  return jsonb_build_object(
    'case', to_jsonb(c),
    'tutor_name', (select pr.full_name from public.profiles pr where pr.id = c.tutor_id),
    'counter', (select to_jsonb(k) from public.tutor_subject_counters k where k.tutor_id = c.tutor_id and k.subject_key = c.subject_key),
    'recent_ratings', coalesce((select jsonb_agg(jsonb_build_object('stars', x.rating, 'low', x.low, 'grade', x.grade_level, 'lesson_done', x.done_at, 'valid', public.review_is_valid_rated(x.review_id)) order by x.done_at desc)
                                  from (select * from public.tutor_subject_ratings r where r.tutor_id = c.tutor_id and r.subject_key = c.subject_key order by r.done_at desc, r.session_id desc nulls last limit 10) x), '[]'::jsonb),
    'subjects', coalesce((select jsonb_agg(jsonb_build_object('subject', s.subject_name, 'curriculum', s.curriculum, 'from', s.min_grade_level, 'to', s.max_grade_level, 'route', s.approval_route, 'status', s.verification_status) order by s.subject_name)
                            from public.tutor_subject_competencies s where s.tutor_id = c.tutor_id and s.subject_key = c.offering_key), '[]'::jsonb),
    'offering', public.admin_tutor_offering_status(c.tutor_id));
end;
$$;
revoke all on function public.admin_subject_case_detail(uuid) from public, anon;
grant execute on function public.admin_subject_case_detail(uuid) to authenticated;
