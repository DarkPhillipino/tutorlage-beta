-- RECRUITMENT STANDARDS, STAGE 4, part 3 (PM line 173 (C) 3; spec section 5, "Reinstatement"). Additive; REINSTATEMENT IS OFF. NOT applied until a PM publish line.
--
-- REINSTATEMENT of a subject that an officer suspended or restricted (behind the setting `reinstatement_on`, default false):
--   * The tutor is told what the concern was (the note the officer wrote when the subject was suspended or restricted, shown back to them) and may ask for the
--     subject to be reopened, with EVIDENCE of their own choosing: training, study, results, better preparation, a demonstration, or something else. No single
--     method is mandatory. One open request per subject.
--   * An officer approves or rejects, with a reason. No automatic return by time. An approval reopens the subject (or reopens it for the grades the officer names)
--     through the same status function as every other change, so the status history keeps every step: the old suspension, the request, the reopening.
--   * INCREASED MONITORING for the NEXT FIVE valid rated lessons in that subject after the approval: if any of those five is a low rating (1, 2 or 3 stars) the
--     concern reaches an officer as a flag at once (the subject goes "under review", bookings stay open). NO new automatic suspension number and nothing is
--     restricted automatically. After five lessons without a low rating the monitoring is complete and ordinary monitoring (two warn, three flag in the latest ten)
--     carries on. No fixed cap on reinstatements. History is never erased.
--   * With the switch OFF the tutor sees nothing, the request function refuses, and the monitor does exactly what it did (the new check finds no monitoring row).
-- UNDO: restore the older body of fn_subject_monitor_evaluate (20261223120100), drop the functions and tables named below and the column added to tutor_subject_cases.

insert into public.system_settings (setting_key, setting_value, description) values
  ('reinstatement_on', 'false'::jsonb,
   'Recruitment standards, stage 4: when true, a tutor whose subject was suspended or restricted can ask for it to be reopened with evidence, an officer approves or rejects, and the next five valid rated lessons in a reopened subject are monitored more closely (any low rating reaches an officer). Default false.')
on conflict (setting_key) do nothing;

create or replace function public.reinstatement_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select (s.setting_value #>> '{}')::boolean from public.system_settings s where s.setting_key = 'reinstatement_on'), false);
$$;
revoke all on function public.reinstatement_on() from public, anon;
grant execute on function public.reinstatement_on() to authenticated, service_role;

alter table public.tutor_subject_cases add column if not exists source text not null default 'pattern';

create table if not exists public.offering_reinstatement_requests (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  subject_key text not null,
  subject_name text not null,
  status_when_asked text not null,
  evidence_kind text not null check (evidence_kind in ('training', 'study', 'results', 'preparation', 'demonstration', 'other')),
  evidence_note text not null check (length(btrim(evidence_note)) >= 20),
  status text not null default 'open' check (status in ('open', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz,
  decision_note text
);
create unique index if not exists offering_reinstatement_one_open on public.offering_reinstatement_requests (tutor_id, subject_key) where status = 'open';
create index if not exists offering_reinstatement_decided_by on public.offering_reinstatement_requests (decided_by);

create table if not exists public.subject_reinstatement_monitoring (
  request_id uuid primary key references public.offering_reinstatement_requests(id) on delete cascade,
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  subject_key text not null,
  approved_at timestamptz not null default now(),
  lessons_needed integer not null default 5,
  status text not null default 'monitoring' check (status in ('monitoring', 'completed', 'flagged')),
  closed_at timestamptz
);
create index if not exists subject_reinstatement_monitoring_tutor on public.subject_reinstatement_monitoring (tutor_id, subject_key, status);

alter table public.offering_reinstatement_requests enable row level security;
alter table public.subject_reinstatement_monitoring enable row level security;
revoke all on public.offering_reinstatement_requests, public.subject_reinstatement_monitoring from anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 1. The tutor's side
create or replace function public.tutor_my_reinstatement_options()
returns table (subject_key text, subject_name text, status text, allowed_min_grade text, allowed_max_grade text, concern text, decided_at timestamptz,
               request_status text, request_note text, request_at timestamptz, monitoring_status text)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.dashboard_role('tutor');
  if not public.reinstatement_on() then
    return;
  end if;
  return query
    select s.subject_key, s.subject_name, s.status, s.allowed_min_grade, s.allowed_max_grade, s.reason, s.decided_at,
           (select q.status from public.offering_reinstatement_requests q where q.tutor_id = s.tutor_id and q.subject_key = s.subject_key order by q.created_at desc limit 1),
           (select q.decision_note from public.offering_reinstatement_requests q where q.tutor_id = s.tutor_id and q.subject_key = s.subject_key order by q.created_at desc limit 1),
           (select q.created_at from public.offering_reinstatement_requests q where q.tutor_id = s.tutor_id and q.subject_key = s.subject_key order by q.created_at desc limit 1),
           (select m.status from public.subject_reinstatement_monitoring m where m.tutor_id = s.tutor_id and m.subject_key = s.subject_key order by m.approved_at desc limit 1)
      from public.tutor_offering_status s
     where s.tutor_id = auth.uid() and s.status in ('restricted', 'suspended')
     order by s.subject_name;
end;
$$;
revoke all on function public.tutor_my_reinstatement_options() from public, anon;
grant execute on function public.tutor_my_reinstatement_options() to authenticated;

create or replace function public.tutor_request_reinstatement(p_subject_key text, p_kind text, p_note text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_key text := public.subject_key(p_subject_key);
  s public.tutor_offering_status%rowtype;
  v_id uuid;
begin
  perform public.dashboard_role('tutor');
  if not public.reinstatement_on() then
    raise exception 'Reinstatement requests are not open yet';
  end if;
  select * into s from public.tutor_offering_status x where x.tutor_id = auth.uid() and x.subject_key = v_key;
  if not found or s.status not in ('restricted', 'suspended') then
    raise exception 'That subject is not suspended or restricted';
  end if;
  if p_kind not in ('training', 'study', 'results', 'preparation', 'demonstration', 'other') then
    raise exception 'Choose one of the listed kinds of evidence';
  end if;
  if length(btrim(coalesce(p_note, ''))) < 20 then
    raise exception 'Tell us what you have done about the concern (at least 20 characters)';
  end if;
  insert into public.offering_reinstatement_requests (tutor_id, subject_key, subject_name, status_when_asked, evidence_kind, evidence_note)
  values (auth.uid(), v_key, s.subject_name, s.status, p_kind, btrim(p_note))
  on conflict (tutor_id, subject_key) where status = 'open' do nothing
  returning id into v_id;
  if v_id is null then
    raise exception 'You already have an open request for this subject';
  end if;
  insert into public.tutor_assessment_events (tutor_id, event, detail)
  values (auth.uid(), 'reinstatement_requested', jsonb_build_object('request', v_id, 'subject', s.subject_name, 'kind', p_kind));
  return v_id;
end;
$$;
revoke all on function public.tutor_request_reinstatement(text, text, text) from public, anon;
grant execute on function public.tutor_request_reinstatement(text, text, text) to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 2. The officer's side
create or replace function public.admin_decide_reinstatement(p_request uuid, p_outcome text, p_note text, p_min text default null, p_max text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  q public.offering_reinstatement_requests%rowtype;
  v_status text;
  v_new text;
  v_notice text;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can decide a reinstatement' using errcode = '42501';
  end if;
  if not public.reinstatement_on() then
    raise exception 'Reinstatement is not switched on';
  end if;
  if p_outcome not in ('approve', 'reject') then
    raise exception 'Choose approve or reject';
  end if;
  if length(btrim(coalesce(p_note, ''))) < 10 then
    raise exception 'Say what was decided and why (at least 10 characters)';
  end if;
  select * into q from public.offering_reinstatement_requests where id = p_request for update;
  if not found then
    raise exception 'No such request';
  end if;
  if q.status <> 'open' then
    raise exception 'That request is already decided';
  end if;
  select coalesce((select o.status from public.tutor_offering_status o where o.tutor_id = q.tutor_id and o.subject_key = q.subject_key), 'active') into v_status;
  if p_outcome = 'approve' then
    if v_status not in ('restricted', 'suspended') then
      raise exception 'That subject is already open';
    end if;
    -- with the grades named, the subject reopens for those grades only; otherwise it reopens in full
    v_new := case when p_min is not null and p_max is not null then 'restricted' else 'active' end;
    v_notice := case when v_new = 'active'
      then 'Tutorlage looked at your request about ' || q.subject_name || '. It is open for new bookings again. We will watch your next five rated ' || q.subject_name || ' lessons a little more closely.'
      else 'Tutorlage looked at your request about ' || q.subject_name || '. You can take new bookings for ' || p_min || ' to ' || p_max || ' again. We will watch your next five rated ' || q.subject_name || ' lessons a little more closely.' end;
    update public.offering_reinstatement_requests set status = 'approved', decided_by = auth.uid(), decided_at = now(), decision_note = btrim(p_note) where id = p_request;
    perform public.apply_offering_status(q.tutor_id, q.subject_key, v_new, p_min, p_max, btrim(p_note), null, 'admin', 'reinstated', v_notice);
    insert into public.subject_reinstatement_monitoring (request_id, tutor_id, subject_key, approved_at) values (p_request, q.tutor_id, q.subject_key, now());
  else
    update public.offering_reinstatement_requests set status = 'rejected', decided_by = auth.uid(), decided_at = now(), decision_note = btrim(p_note) where id = p_request;
    insert into public.tutor_offering_decisions (tutor_id, subject_key, subject_name, decision, from_status, to_status, allowed_min_grade, allowed_max_grade, reason, source, decided_by)
    select q.tutor_id, q.subject_key, q.subject_name, 'reinstatement_rejected', v_status, v_status, o.allowed_min_grade, o.allowed_max_grade, btrim(p_note), 'admin', auth.uid()
      from (select 1) x left join public.tutor_offering_status o on o.tutor_id = q.tutor_id and o.subject_key = q.subject_key;
    insert into public.notifications (profile_id, type, title, body)
    values (q.tutor_id, 'subject_status', 'Update on ' || q.subject_name,
            'Tutorlage looked at your request about ' || q.subject_name || ' and cannot reopen it yet. What we would like to see: ' || btrim(p_note));
  end if;
  insert into public.tutor_assessment_events (tutor_id, event, detail)
  values (q.tutor_id, 'reinstatement_decided', jsonb_build_object('request', p_request, 'outcome', p_outcome, 'subject', q.subject_name));
  perform public.log_admin_event(case when p_outcome = 'approve' then 'tutor_approved' else 'tutor_rejected' end, 'offering_reinstatement_requests', p_request,
                                 jsonb_build_object('outcome', p_outcome, 'subject', q.subject_name));
end;
$$;
revoke all on function public.admin_decide_reinstatement(uuid, text, text, text, text) from public, anon;
grant execute on function public.admin_decide_reinstatement(uuid, text, text, text, text) to authenticated;

create or replace function public.admin_reinstatement_detail(p_request uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  q public.offering_reinstatement_requests%rowtype;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can see this' using errcode = '42501';
  end if;
  select * into q from public.offering_reinstatement_requests where id = p_request;
  if not found then
    raise exception 'No such request';
  end if;
  return jsonb_build_object(
    'request', to_jsonb(q),
    'tutor_name', (select pr.full_name from public.profiles pr where pr.id = q.tutor_id),
    'earlier_requests', (select count(*) from public.offering_reinstatement_requests o where o.tutor_id = q.tutor_id and o.subject_key = q.subject_key and o.id <> q.id),
    'monitoring', coalesce((select jsonb_agg(to_jsonb(m) order by m.approved_at desc) from public.subject_reinstatement_monitoring m where m.tutor_id = q.tutor_id and m.subject_key = q.subject_key), '[]'::jsonb),
    'offering', public.admin_tutor_offering_status(q.tutor_id));
end;
$$;
revoke all on function public.admin_reinstatement_detail(uuid) from public, anon;
grant execute on function public.admin_reinstatement_detail(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- 3. The monitor learns the five-lesson rule. The live text of fn_subject_monitor_evaluate is changed IN PLACE (one block inserted at one place that must be
--    found exactly once, otherwise nothing changes). With no monitoring row the block does nothing, so the monitor is exactly what it was.
do $patch$
declare
  v_def text := replace(pg_get_functiondef('public.fn_subject_monitor_evaluate(uuid, text, uuid)'::regprocedure), E'\r\n', E'\n');
  v_old constant text := E'  if v_total >= 5 and v_low >= 2 then\n    v_case := null;';
  v_new constant text := $blk$  -- increased monitoring after a reinstatement: any low rating among the first five valid ratings after the approval reaches an officer
  declare
    m public.subject_reinstatement_monitoring%rowtype;
    v_mn integer;
    v_ml integer;
    v_mcase uuid;
  begin
    select * into m from public.subject_reinstatement_monitoring x where x.tutor_id = p_tutor and x.subject_key = v_offer and x.status = 'monitoring' order by x.approved_at desc limit 1;
    if found then
      select count(*), count(*) filter (where f.low) into v_mn, v_ml from (
        select r.low from public.tutor_subject_ratings r
         where r.tutor_id = p_tutor and r.subject_key = p_key and r.done_at > m.approved_at and public.review_is_valid_rated(r.review_id)
         order by r.done_at, r.session_id nulls last, r.review_id limit m.lessons_needed) f;
      if v_ml >= 1 then
        v_mcase := null;
        insert into public.tutor_subject_cases (tutor_id, subject_key, offering_key, subject_name, kind, window_size, window_low, rated_total, trigger_review_id, source)
        values (p_tutor, p_key, v_offer, v_name, 'flag', v_mn, v_ml, v_mn, p_trigger_review, 'reinstatement')
        on conflict (tutor_id, subject_key, kind) where status = 'open' do nothing
        returning id into v_mcase;
        update public.subject_reinstatement_monitoring set status = 'flagged', closed_at = now() where request_id = m.request_id;
        if v_mcase is not null then
          insert into public.tutor_assessment_events (tutor_id, event, detail)
          values (p_tutor, 'subject_flag', jsonb_build_object('case', v_mcase, 'subject', v_name, 'low', v_ml, 'window', v_mn, 'source', 'reinstatement'));
          if v_status = 'active' then
            perform public.apply_offering_status(p_tutor, v_offer, 'under_review', null, null,
              'A low rating in the first five lessons after the subject was reopened.', v_mcase, 'monitor', 'flag_opened');
          end if;
        end if;
      elsif v_mn >= m.lessons_needed then
        update public.subject_reinstatement_monitoring set status = 'completed', closed_at = now() where request_id = m.request_id;
        insert into public.tutor_assessment_events (tutor_id, event, detail)
        values (p_tutor, 'reinstatement_monitoring_complete', jsonb_build_object('subject', v_name, 'lessons', v_mn));
      end if;
    end if;
  end;

$blk$ || v_old;
begin
  if position('subject_reinstatement_monitoring' in v_def) > 0 then
    return;  -- already changed
  end if;
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'fn_subject_monitor_evaluate: expected the place to change once, nothing changed';
  end if;
  execute replace(v_def, v_old, v_new);
end
$patch$;
