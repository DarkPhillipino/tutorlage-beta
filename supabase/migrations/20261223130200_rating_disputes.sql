-- RECRUITMENT STANDARDS, STAGE 4, part 2 (PM line 173 (C) 2 and 4; spec section 6). Additive; THE DISPUTE FEATURE IS OFF. NOT applied until a PM publish line.
--
-- RATING DISPUTES (behind the setting `rating_disputes_on`, default false; with it OFF no function below does anything for a tutor or an officer, and nothing
-- the level code or the monitor does has changed):
--   * A tutor may dispute a LOW rating (1, 2 or 3 stars) of their own within 7 days of the rating (the rating's own date: the platform sends no separate notice
--     of a rating today), with a ground from the spec's list and a written reason. After 7 days only a serious ground is accepted (fraud, extortion, abusive
--     or discriminatory content, another serious matter). One dispute per rating. Disagreement alone is not a ground.
--   * A PENDING DISPUTE DOES NOT EXCLUDE THE RATING: it keeps counting in the window and in the subject figures exactly as before. Nobody can stall a level
--     drop by disputing.
--   * An officer decides: KEEP the rating, or INVALIDATE it, always with a reason. An officer may also invalidate a rating with no dispute (fraud found, a
--     lesson that never happened): the same recount follows. Every decision is in the audit log.
--   * INVALIDATION re-runs the tutor's counters ONCE: the rating is voided in the window it was counted in (the line stays for the audit, marked), the
--     window's figures are recomputed, and the ordinary level step and the subject monitor run again. Doing it a second time changes nothing (the invalidation
--     is stored once and the recount only follows a NEW invalidation).
--   * If the voided rating was one of the two low ratings that failed a window, the window has LOST ITS BASIS. The level is NOT changed here: a reconciliation
--     case is opened for an officer (20261223130400), who decides whether to restore the level. Nothing is undone automatically.
--   * Not built (reason below): the optional reason category on a low rating. It would be a new step in the learner's review form (a pick list under the stars),
--     plus a column on the review and a change to the review function. PM line 173 says to build it only if it needs no new step for the learner, so it is
--     reported, not built.
-- UNDO: drop the functions and tables named below and the two columns added to tutor_assessment_ratings and review_invalidations.

insert into public.system_settings (setting_key, setting_value, description) values
  ('rating_disputes_on', 'false'::jsonb,
   'Recruitment standards, stage 4: when true, a tutor can dispute a low rating within 7 days, an officer can keep or invalidate a rating (the counters are re-run once and a level drop that lost its basis is offered to an officer for restoring), and a restored level is possible. A pending dispute never removes the rating. Default false.')
on conflict (setting_key) do nothing;

create or replace function public.rating_disputes_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select (s.setting_value #>> '{}')::boolean from public.system_settings s where s.setting_key = 'rating_disputes_on'), false);
$$;
revoke all on function public.rating_disputes_on() from public, anon;
grant execute on function public.rating_disputes_on() to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------------------
-- 1. Tables and columns (no browser can read or write them; tutors and officers go through the functions below)
alter table public.tutor_assessment_ratings add column if not exists voided_at timestamptz;
alter table public.tutor_assessment_ratings add column if not exists voided_reason text;
alter table public.review_invalidations add column if not exists dispute_id uuid;
alter table public.review_invalidations add column if not exists recounted_at timestamptz;
alter table public.tutor_assessment_windows add column if not exists basis_lost_at timestamptz;

-- a window can now also be "superseded" (its place was taken when a wrongful level drop was reconciled)
do $$
declare
  v_name text;
begin
  select c.conname into v_name from pg_constraint c
   where c.conrelid = 'public.tutor_assessment_windows'::regclass and c.contype = 'c' and pg_get_constraintdef(c.oid) like '%status%' and pg_get_constraintdef(c.oid) like '%failed%';
  if v_name is not null then
    execute format('alter table public.tutor_assessment_windows drop constraint %I', v_name);
  end if;
  if not exists (select 1 from pg_constraint c where c.conrelid = 'public.tutor_assessment_windows'::regclass and c.conname = 'tutor_assessment_windows_status_v2') then
    alter table public.tutor_assessment_windows add constraint tutor_assessment_windows_status_v2 check (status in ('open', 'passed', 'failed', 'superseded'));
  end if;
end
$$;

-- a superseded window is archived under a negative number (-1, -2 ...) so that the next real window can take its own number again
do $$
declare
  v_name text;
begin
  for v_name in select c.conname from pg_constraint c
                 where c.conrelid = 'public.tutor_assessment_windows'::regclass and c.contype = 'c' and pg_get_constraintdef(c.oid) like '%window_no%' and pg_get_constraintdef(c.oid) like '%>= 1%' loop
    execute format('alter table public.tutor_assessment_windows drop constraint %I', v_name);
  end loop;
  if not exists (select 1 from pg_constraint c where c.conrelid = 'public.tutor_assessment_windows'::regclass and c.conname = 'tutor_assessment_windows_no_v2') then
    alter table public.tutor_assessment_windows add constraint tutor_assessment_windows_no_v2 check (window_no <> 0);
  end if;
end
$$;

create table if not exists public.rating_disputes (
  id uuid primary key default gen_random_uuid(),
  review_id uuid not null unique references public.reviews(id) on delete cascade,
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  ground text not null check (ground in ('false_allegation', 'fraud', 'lesson_not_held', 'extortion', 'abusive_content', 'platform_failure', 'review_policy', 'other_serious')),
  reason text not null check (length(btrim(reason)) >= 20),
  late boolean not null default false,
  status text not null default 'pending' check (status in ('pending', 'kept', 'invalidated')),
  created_at timestamptz not null default now(),
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz,
  decision_note text
);
create index if not exists rating_disputes_tutor on public.rating_disputes (tutor_id, status);
create index if not exists rating_disputes_decided_by on public.rating_disputes (decided_by);
alter table public.rating_disputes enable row level security;
revoke all on public.rating_disputes from anon, authenticated;

create table if not exists public.level_reconciliations (
  id uuid primary key default gen_random_uuid(),
  window_id uuid not null unique references public.tutor_assessment_windows(id) on delete cascade,
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  trigger_review_id uuid references public.reviews(id) on delete set null,
  level_before text,
  level_after text,
  status text not null default 'open' check (status in ('open', 'restored', 'kept')),
  created_at timestamptz not null default now(),
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz,
  restored_level text,
  decision_note text
);
create index if not exists level_reconciliations_tutor on public.level_reconciliations (tutor_id, status);
create index if not exists level_reconciliations_trigger on public.level_reconciliations (trigger_review_id);
create index if not exists level_reconciliations_decided_by on public.level_reconciliations (decided_by);
alter table public.level_reconciliations enable row level security;
revoke all on public.level_reconciliations from anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 2. The recount (idempotent: it only runs after a NEW invalidation, and the window line is voided once)
create or replace function public.fn_window_recount(p_tutor uuid, p_review uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  x public.tutor_assessment_ratings%rowtype;
  w public.tutor_assessment_windows%rowtype;
  v_rated integer;
  v_low integer;
begin
  perform pg_advisory_xact_lock(hashtextextended('assessment:' || p_tutor::text, 0));
  select * into x from public.tutor_assessment_ratings where review_id = p_review for update;
  if not found then
    return 'not_in_window';
  end if;
  if x.voided_at is not null then
    return 'already_voided';
  end if;
  update public.tutor_assessment_ratings set voided_at = now(), voided_reason = 'The rating was invalidated by an officer.' where review_id = p_review;
  select * into w from public.tutor_assessment_windows where id = x.window_id for update;
  -- the lines that still count are numbered again, in their old order
  update public.tutor_assessment_ratings t set position = q.n
    from (select r.review_id, row_number() over (order by r.position, r.review_id) as n
            from public.tutor_assessment_ratings r where r.window_id = w.id and r.voided_at is null) q
   where t.review_id = q.review_id and t.position is distinct from q.n;
  select count(*), count(*) filter (where r.low) into v_rated, v_low from public.tutor_assessment_ratings r where r.window_id = w.id and r.voided_at is null;
  update public.tutor_assessment_windows set rated_count = v_rated, low_count = v_low where id = w.id;
  insert into public.tutor_assessment_events (tutor_id, window_id, event, detail)
  values (p_tutor, w.id, 'rating_voided', jsonb_build_object('review', p_review, 'window_no', w.window_no, 'status', w.status, 'rated', v_rated, 'low', v_low));
  if w.status = 'failed' and v_low < 2 then
    update public.tutor_assessment_windows set basis_lost_at = now() where id = w.id;
    insert into public.level_reconciliations (window_id, tutor_id, trigger_review_id, level_before, level_after)
    values (w.id, p_tutor, p_review, w.level_when_opened, w.target_level)
    on conflict (window_id) do nothing;
    insert into public.tutor_assessment_events (tutor_id, window_id, event, detail)
    values (p_tutor, w.id, 'window_basis_lost', jsonb_build_object('window_no', w.window_no, 'low_left', v_low, 'level_before', w.level_when_opened, 'level_after', w.target_level));
    return 'basis_lost';
  end if;
  return 'voided';
end;
$$;
revoke all on function public.fn_window_recount(uuid, uuid) from public, anon, authenticated;

-- invalidate one rating (once), then re-run the counters once. Returns true when this call made the invalidation.
create or replace function public.fn_invalidate_review(p_review uuid, p_reason text, p_by uuid, p_dispute uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tutor uuid;
  v_inserted uuid;
  v_result text;
begin
  select tutor_id into v_tutor from public.reviews where id = p_review;
  if v_tutor is null then
    raise exception 'No such rating';
  end if;
  insert into public.review_invalidations (review_id, invalidated_by, reason, dispute_id)
  values (p_review, p_by, btrim(p_reason), p_dispute)
  on conflict (review_id) do nothing
  returning review_id into v_inserted;
  if v_inserted is null then
    return false;   -- already invalidated: nothing is re-run
  end if;
  v_result := public.fn_window_recount(v_tutor, p_review);
  insert into public.tutor_assessment_events (tutor_id, event, detail)
  values (v_tutor, 'rating_invalidated', jsonb_build_object('review', p_review, 'dispute', p_dispute, 'window_result', v_result));
  -- the ordinary level step and the subject monitor run once more (the displayed average leaves the rating out from here on when the engine is on)
  perform public.fn_recalculate_tutor_tier(v_tutor);
  update public.review_invalidations set recounted_at = now() where review_id = p_review;
  return true;
end;
$$;
revoke all on function public.fn_invalidate_review(uuid, text, uuid, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 3. The tutor's side
drop function if exists public.tutor_my_disputable_ratings();
create function public.tutor_my_disputable_ratings()
returns table (review_id uuid, rating integer, comment text, rated_at timestamptz, subject_name text, grade_level text,
               can_dispute boolean, serious_only boolean, dispute_until timestamptz, dispute_status text, invalidated boolean)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.dashboard_role('tutor');
  if not public.rating_disputes_on() then
    return;
  end if;
  return query
    select rv.id, rv.rating, rv.comment, rv.created_at, rv.subject_name, rv.grade_level,
           (d.id is null and rv.rating <= 3 and i.review_id is null),
           (rv.created_at + interval '7 days' < now()),
           rv.created_at + interval '7 days', d.status, (i.review_id is not null)
      from public.reviews rv
      left join public.rating_disputes d on d.review_id = rv.id
      left join public.review_invalidations i on i.review_id = rv.id
     where rv.tutor_id = auth.uid() and rv.rating <= 3
     order by rv.created_at desc
     limit 50;
end;
$$;
revoke all on function public.tutor_my_disputable_ratings() from public, anon;
grant execute on function public.tutor_my_disputable_ratings() to authenticated;

create or replace function public.tutor_dispute_rating(p_review uuid, p_ground text, p_reason text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  rv public.reviews%rowtype;
  v_late boolean;
  v_id uuid;
begin
  perform public.dashboard_role('tutor');
  if not public.rating_disputes_on() then
    raise exception 'Disputes are not open yet';
  end if;
  select * into rv from public.reviews where id = p_review and tutor_id = auth.uid();
  if not found then
    raise exception 'No such rating';
  end if;
  if rv.rating > 3 then
    raise exception 'Only a rating of 3 stars or lower can be disputed';
  end if;
  if p_ground not in ('false_allegation', 'fraud', 'lesson_not_held', 'extortion', 'abusive_content', 'platform_failure', 'review_policy', 'other_serious') then
    raise exception 'Choose one of the listed grounds';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 20 then
    raise exception 'Tell us what is wrong with this rating (at least 20 characters)';
  end if;
  if exists (select 1 from public.review_invalidations i where i.review_id = p_review) then
    raise exception 'That rating no longer counts';
  end if;
  v_late := rv.created_at + interval '7 days' < now();
  if v_late and p_ground not in ('fraud', 'extortion', 'abusive_content', 'other_serious') then
    raise exception 'The 7 days for disputing this rating are over. After that only fraud, extortion, abusive content or another serious matter can be raised.';
  end if;
  insert into public.rating_disputes (review_id, tutor_id, ground, reason, late)
  values (p_review, rv.tutor_id, p_ground, btrim(p_reason), v_late)
  on conflict (review_id) do nothing
  returning id into v_id;
  if v_id is null then
    raise exception 'This rating has already been disputed';
  end if;
  insert into public.tutor_assessment_events (tutor_id, event, detail)
  values (rv.tutor_id, 'rating_disputed', jsonb_build_object('dispute', v_id, 'review', p_review, 'ground', p_ground, 'late', v_late, 'counts_while_pending', true));
  return v_id;
end;
$$;
revoke all on function public.tutor_dispute_rating(uuid, text, text) from public, anon;
grant execute on function public.tutor_dispute_rating(uuid, text, text) to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 4. The officer's side
create or replace function public.admin_decide_rating_dispute(p_dispute uuid, p_outcome text, p_note text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  d public.rating_disputes%rowtype;
  v_date text;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can decide a dispute' using errcode = '42501';
  end if;
  if not public.rating_disputes_on() then
    raise exception 'Disputes are not switched on';
  end if;
  if p_outcome not in ('keep', 'invalidate') then
    raise exception 'Choose keep or invalidate';
  end if;
  if length(btrim(coalesce(p_note, ''))) < 10 then
    raise exception 'Say what was decided and why (at least 10 characters)';
  end if;
  select * into d from public.rating_disputes where id = p_dispute for update;
  if not found then
    raise exception 'No such dispute';
  end if;
  if d.status <> 'pending' then
    raise exception 'That dispute is already decided';
  end if;
  select to_char(rv.created_at at time zone 'Africa/Johannesburg', 'DD Mon YYYY') into v_date from public.reviews rv where rv.id = d.review_id;
  update public.rating_disputes set status = case p_outcome when 'keep' then 'kept' else 'invalidated' end, decided_by = auth.uid(), decided_at = now(), decision_note = btrim(p_note)
   where id = p_dispute;
  if p_outcome = 'invalidate' then
    perform public.fn_invalidate_review(d.review_id, btrim(p_note), auth.uid(), p_dispute);
  end if;
  insert into public.notifications (profile_id, type, title, body)
  values (d.tutor_id, 'rating_dispute', 'Your dispute of a rating',
          case p_outcome
            when 'keep' then 'Tutorlage looked at your dispute of the rating from ' || v_date || '. The rating stays.'
            else 'Tutorlage looked at your dispute of the rating from ' || v_date || '. It no longer counts towards your level or your subjects.' end);
  insert into public.tutor_assessment_events (tutor_id, event, detail)
  values (d.tutor_id, 'rating_dispute_decided', jsonb_build_object('dispute', p_dispute, 'outcome', p_outcome));
  perform public.log_admin_event(case when p_outcome = 'keep' then 'tutor_rejected' else 'tutor_approved' end, 'rating_disputes', p_dispute, jsonb_build_object('outcome', p_outcome));
end;
$$;
revoke all on function public.admin_decide_rating_dispute(uuid, text, text) from public, anon;
grant execute on function public.admin_decide_rating_dispute(uuid, text, text) to authenticated;

-- an officer invalidates a rating with no dispute (fraud found, a lesson that never happened)
create or replace function public.admin_invalidate_review(p_review uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tutor uuid;
  v_date text;
  v_done boolean;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can invalidate a rating' using errcode = '42501';
  end if;
  if not public.rating_disputes_on() then
    raise exception 'Disputes are not switched on';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception 'Say why the rating no longer counts (at least 10 characters)';
  end if;
  select rv.tutor_id, to_char(rv.created_at at time zone 'Africa/Johannesburg', 'DD Mon YYYY') into v_tutor, v_date from public.reviews rv where rv.id = p_review;
  if v_tutor is null then
    raise exception 'No such rating';
  end if;
  v_done := public.fn_invalidate_review(p_review, p_reason, auth.uid(), null);
  if v_done then
    -- a pending dispute of the same rating is closed by the same decision
    update public.rating_disputes set status = 'invalidated', decided_by = auth.uid(), decided_at = now(), decision_note = btrim(p_reason)
     where review_id = p_review and status = 'pending';
    insert into public.notifications (profile_id, type, title, body)
    values (v_tutor, 'rating_dispute', 'A rating no longer counts',
            'Tutorlage looked at the rating from ' || v_date || '. It no longer counts towards your level or your subjects.');
    perform public.log_admin_event('tutor_approved', 'reviews', p_review, jsonb_build_object('invalidated', true));
  end if;
end;
$$;
revoke all on function public.admin_invalidate_review(uuid, text) from public, anon;
grant execute on function public.admin_invalidate_review(uuid, text) to authenticated;

-- one dispute in full, for the officer
create or replace function public.admin_rating_dispute_detail(p_dispute uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  d public.rating_disputes%rowtype;
  rv public.reviews%rowtype;
  v_win jsonb;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can see this' using errcode = '42501';
  end if;
  select * into d from public.rating_disputes where id = p_dispute;
  if not found then
    raise exception 'No such dispute';
  end if;
  select * into rv from public.reviews where id = d.review_id;
  select to_jsonb(q) into v_win from (
    select w.window_no, w.status, w.rated_count, w.low_count, x.position, x.voided_at
      from public.tutor_assessment_ratings x join public.tutor_assessment_windows w on w.id = x.window_id where x.review_id = d.review_id) q;
  return jsonb_build_object(
    'dispute', to_jsonb(d),
    'tutor_name', (select pr.full_name from public.profiles pr where pr.id = d.tutor_id),
    'rating', jsonb_build_object('stars', rv.rating, 'comment', rv.comment, 'rated_at', rv.created_at, 'subject', rv.subject_name, 'grade', rv.grade_level),
    'lesson', (select jsonb_build_object('completed_at', s.completed_at, 'scheduled_start', s.scheduled_start, 'room_evidence', public.session_has_room_evidence(s.id),
                                         'officer_confirmed', exists (select 1 from public.session_admin_confirmations c where c.session_id = s.id))
                 from public.sessions s where s.id = rv.session_id),
    'counts_now', public.review_is_valid_rated(rv.id),
    'window', v_win,
    'other_disputes_by_tutor', (select count(*) from public.rating_disputes o where o.tutor_id = d.tutor_id and o.id <> d.id),
    'invalidated', exists (select 1 from public.review_invalidations i where i.review_id = rv.id));
end;
$$;
revoke all on function public.admin_rating_dispute_detail(uuid) from public, anon;
grant execute on function public.admin_rating_dispute_detail(uuid) to authenticated;
