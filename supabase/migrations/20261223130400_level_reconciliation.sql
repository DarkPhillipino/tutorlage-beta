-- RECRUITMENT STANDARDS, STAGE 4, part 4 (PM line 173 (C) 4 and 5; spec section 6, "If an invalidated rating caused a demotion"). Additive; behind the setting
-- `rating_disputes_on` of 20261223130200 (OFF by default). NOT applied until a PM publish line.
--
-- RECONCILIATION OF A WRONGFUL LEVEL DROP. Stage 2 moves a tutor down one level when two ratings of 3 stars or lower fall inside a window of ten rated lessons.
-- When an officer later invalidates one of those two ratings (20261223130200), the window has LOST ITS BASIS and a case is opened here. Nothing is undone
-- automatically: an officer looks at the case and either
--   * RESTORES the level (and removes the ceiling that drop set): the failed window is opened again with the ratings it still has (the voided one stays on the
--     record, marked), the lessons rated since the drop are taken into it in order, and the window after the drop is marked superseded. The level goes back to
--     the level the tutor held when the window opened, or to a lower level the officer names (when later valid decisions justify one). One bell notice (the
--     level change), one line in the level history, the audit log, the assessment events. The ordinary level step then runs once, as after any other change; or
--   * KEEPS the lower level, with a reason (later valid decisions justify it).
--   Refused with an explanation, nothing changed: a LATER level drop exists, the window after the drop already closed, a ceiling from a later window applies,
--   the tutor already holds the level or a higher one, or the merged ratings carry two low ratings again (then the lower level has a valid basis after all).
-- Past bookings keep their agreed prices; the restored level affects only what the tutor may charge from now on (the tutor's own stored price is not touched).
-- UNDO: drop the two functions below and restore the older body of admin_subject_level_queue (20261223120100).

create or replace function public.admin_decide_level_reconciliation(p_case uuid, p_outcome text, p_note text, p_level text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  c public.level_reconciliations%rowtype;
  w public.tutor_assessment_windows%rowtype;
  w2 public.tutor_assessment_windows%rowtype;
  v_target text;
  v_target_rate numeric;
  v_open_rate numeric;
  v_cur record;
  v_ceil record;
  v_tier integer;
  v_next integer;
  v_rated integer;
  v_low integer;
  v_passed boolean;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can decide this' using errcode = '42501';
  end if;
  if not public.rating_disputes_on() then
    raise exception 'Disputes are not switched on';
  end if;
  if p_outcome not in ('restore', 'keep') then
    raise exception 'Choose restore or keep';
  end if;
  if length(btrim(coalesce(p_note, ''))) < 10 then
    raise exception 'Say what was decided and why (at least 10 characters)';
  end if;
  select * into c from public.level_reconciliations where id = p_case for update;
  if not found then
    raise exception 'No such case';
  end if;
  if c.status <> 'open' then
    raise exception 'That case is already decided';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('assessment:' || c.tutor_id::text, 0));
  select * into w from public.tutor_assessment_windows where id = c.window_id for update;

  if p_outcome = 'keep' then
    update public.level_reconciliations set status = 'kept', decided_by = auth.uid(), decided_at = now(), decision_note = btrim(p_note) where id = p_case;
    insert into public.tutor_assessment_events (tutor_id, window_id, event, detail)
    values (c.tutor_id, w.id, 'level_kept_after_review', jsonb_build_object('case', p_case, 'level', w.target_level));
    perform public.log_admin_event('tutor_rejected', 'level_reconciliations', p_case, jsonb_build_object('outcome', 'keep'));
    return;
  end if;

  -- restore
  if w.status <> 'failed' then
    raise exception 'That level drop has already been changed';
  end if;
  if exists (select 1 from public.tutor_assessment_windows x where x.tutor_id = c.tutor_id and x.status = 'failed' and x.window_no > w.window_no) then
    raise exception 'A later level drop exists for this tutor. Decide this one by hand: choose keep and say why.';
  end if;
  select * into w2 from public.tutor_assessment_windows x where x.tutor_id = c.tutor_id and x.window_no = w.window_no + 1 for update;
  if found and w2.status not in ('open', 'superseded') then
    raise exception 'The ratings since the drop have already closed a window. Decide this one by hand: choose keep and say why.';
  end if;
  v_target := coalesce(nullif(btrim(p_level), ''), w.level_when_opened);
  select d.max_allowed_rate, d.tier_id into v_target_rate, v_tier from public.sub_tier_definitions d where d.id = v_target;
  if v_target_rate is null then
    raise exception 'That level does not exist';
  end if;
  select d.max_allowed_rate into v_open_rate from public.sub_tier_definitions d where d.id = w.level_when_opened;
  if v_target_rate > v_open_rate then
    raise exception 'The level cannot be higher than the one the tutor held before the drop (%).', w.level_when_opened;
  end if;
  select tp.current_sub_tier_id as id, d.max_allowed_rate as rate into v_cur
    from public.tutor_profiles tp join public.sub_tier_definitions d on d.id = tp.current_sub_tier_id where tp.id = c.tutor_id;
  if v_cur.rate >= v_target_rate then
    raise exception 'The tutor already holds that level (%) or a higher one. There is nothing to restore.', v_cur.id;
  end if;
  select * into v_ceil from public.tutor_level_ceilings where tutor_id = c.tutor_id;
  if found and v_ceil.window_id is distinct from w.id then
    raise exception 'A ceiling from a later window applies. Decide this one by hand: choose keep and say why.';
  end if;

  -- the window after the drop gives its ratings back to the reopened window, in order
  if w2.id is not null then
    -- archived under the next free negative number, so the next real window can take its own number again
    update public.tutor_assessment_windows
       set status = 'superseded', closed_at = coalesce(closed_at, now()),
           window_no = -(select count(*) + 1 from public.tutor_assessment_windows z where z.tutor_id = c.tutor_id and z.window_no < 0)
     where id = w2.id;
  end if;
  select coalesce(max(r.position), 0) into v_next from public.tutor_assessment_ratings r where r.window_id = w.id and r.voided_at is null;
  if w2.id is not null then
    update public.tutor_assessment_ratings t set window_id = w.id, position = v_next + q.n
      from (select r.review_id, row_number() over (order by r.position, r.review_id) as n
              from public.tutor_assessment_ratings r where r.window_id = w2.id and r.voided_at is null) q
     where t.review_id = q.review_id;
    update public.tutor_assessment_windows set rated_count = 0, low_count = 0 where id = w2.id;
  end if;
  select count(*), count(*) filter (where r.low) into v_rated, v_low from public.tutor_assessment_ratings r where r.window_id = w.id and r.voided_at is null;
  if v_low >= 2 then
    raise exception 'The ratings since the drop also carry two low ratings, so the lower level has a valid basis after all. Choose keep.';
  end if;
  v_passed := v_rated >= 10;
  update public.tutor_assessment_windows
     set status = case when v_passed then 'passed' else 'open' end, closed_at = case when v_passed then now() else null end,
         trigger_review_id = null, target_level = null, rated_count = v_rated, low_count = v_low
   where id = w.id;
  delete from public.tutor_level_ceilings where tutor_id = c.tutor_id and window_id = w.id;
  insert into public.tutor_assessment_events (tutor_id, window_id, event, detail)
  values (c.tutor_id, w.id, 'level_restored', jsonb_build_object('case', p_case, 'from', v_cur.id, 'to', v_target, 'window_no', w.window_no, 'rated', v_rated, 'low', v_low, 'window_passed', v_passed));

  update public.tutor_profiles set current_tier_id = v_tier, current_sub_tier_id = v_target, updated_at = now() where id = c.tutor_id;
  -- the level history line; its trigger writes the ONE bell notice
  insert into public.tutor_progression_logs (tutor_id, old_sub_tier, new_sub_tier, action_type, message)
  values (c.tutor_id, v_cur.id, v_target, 'PROMOTION',
          'Your tutor level is back to ' || v_target || '. A rating that counted in your level review was looked at again and no longer counts. Your ratings so far carry on as one set of ten.');

  update public.level_reconciliations set status = 'restored', decided_by = auth.uid(), decided_at = now(), decision_note = btrim(p_note), restored_level = v_target where id = p_case;
  perform public.log_admin_event('tutor_approved', 'level_reconciliations', p_case, jsonb_build_object('outcome', 'restore', 'level', v_target));
  -- the ordinary level step runs once, as after any other change
  perform public.fn_recalculate_tutor_tier(c.tutor_id);
end;
$$;
revoke all on function public.admin_decide_level_reconciliation(uuid, text, text, text) from public, anon;
grant execute on function public.admin_decide_level_reconciliation(uuid, text, text, text) to authenticated;

create or replace function public.admin_level_reconciliation_detail(p_case uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  c public.level_reconciliations%rowtype;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can see this' using errcode = '42501';
  end if;
  select * into c from public.level_reconciliations where id = p_case;
  if not found then
    raise exception 'No such case';
  end if;
  return jsonb_build_object(
    'case', to_jsonb(c),
    'tutor_name', (select pr.full_name from public.profiles pr where pr.id = c.tutor_id),
    'current_level', (select tp.current_sub_tier_id from public.tutor_profiles tp where tp.id = c.tutor_id),
    'ceiling', (select to_jsonb(k) - 'tutor_id' from public.tutor_level_ceilings k where k.tutor_id = c.tutor_id),
    'window', (select to_jsonb(w) from public.tutor_assessment_windows w where w.id = c.window_id),
    'ratings', coalesce((select jsonb_agg(jsonb_build_object('position', r.position, 'stars', r.rating, 'low', r.low, 'voided', r.voided_at is not null, 'counted_at', r.counted_at) order by r.position, r.review_id)
                           from public.tutor_assessment_ratings r where r.window_id = c.window_id), '[]'::jsonb),
    'later_windows', coalesce((select jsonb_agg(jsonb_build_object('window_no', x.window_no, 'status', x.status, 'rated', x.rated_count, 'low', x.low_count, 'level', x.level_when_opened) order by x.window_no)
                                 from public.tutor_assessment_windows x where x.tutor_id = c.tutor_id and x.window_no > (select w.window_no from public.tutor_assessment_windows w where w.id = c.window_id)), '[]'::jsonb));
end;
$$;
revoke all on function public.admin_level_reconciliation_detail(uuid) from public, anon;
grant execute on function public.admin_level_reconciliation_detail(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- The officer's queue: the stage 3 kinds, and now rating disputes, reinstatement requests and wrongful-drop cases. Same columns as before.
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
           case when c.source = 'reinstatement'
                then 'A low rating among the first five lessons after the subject was reopened (' || c.window_low || ' of ' || c.window_size || ')'
                else c.window_low || ' of the latest ' || c.window_size || ' ratings are 3 stars or below (' || c.rated_total || ' valid ratings in this subject)' end as summary,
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
    union all
    select 'rating_dispute'::text, d.id, d.tutor_id, coalesce(pr.full_name, 'Tutor'), rv.subject_name,
           'Disputes a ' || rv.rating || '-star rating (' || replace(d.ground, '_', ' ') || ')' || case when d.late then ', raised after the 7 days' else '' end,
           d.created_at, case when d.status = 'pending' then 'open' else 'done' end, d.status, d.decision_note, dp.full_name, d.decided_at
      from public.rating_disputes d
      join public.reviews rv on rv.id = d.review_id
      left join public.profiles pr on pr.id = d.tutor_id
      left join public.profiles dp on dp.id = d.decided_by
     where p_include_done or d.status = 'pending'
    union all
    select 'reinstatement'::text, q.id, q.tutor_id, coalesce(pr.full_name, 'Tutor'), q.subject_name,
           'Asks for the subject to be reopened (it is ' || q.status_when_asked || '), evidence: ' || q.evidence_kind,
           q.created_at, case when q.status = 'open' then 'open' else 'done' end, q.status, q.decision_note, dp.full_name, q.decided_at
      from public.offering_reinstatement_requests q
      left join public.profiles pr on pr.id = q.tutor_id
      left join public.profiles dp on dp.id = q.decided_by
     where p_include_done or q.status = 'open'
    union all
    select 'level_reconciliation'::text, r.id, r.tutor_id, coalesce(pr.full_name, 'Tutor'), null::text,
           'The drop from level ' || coalesce(r.level_before, '?') || ' to ' || coalesce(r.level_after, '?') || ' lost its basis: one of the two low ratings was invalidated',
           r.created_at, case when r.status = 'open' then 'open' else 'done' end, r.status, r.decision_note, dp.full_name, r.decided_at
      from public.level_reconciliations r
      left join public.profiles pr on pr.id = r.tutor_id
      left join public.profiles dp on dp.id = r.decided_by
     where p_include_done or r.status = 'open'
  ) q
  order by (q.item_status = 'open') desc, 7 desc
  limit 400;
end;
$$;
revoke all on function public.admin_subject_level_queue(boolean) from public, anon;
grant execute on function public.admin_subject_level_queue(boolean) to authenticated;
