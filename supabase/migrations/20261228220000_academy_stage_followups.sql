-- TUTORLAGE ACADEMY PHASE 1D, THE REMAINDER (PM line 218 item 3(b)). NOTHING IS APPLIED BY WRITING THIS FILE. EVERYTHING IS OFF: every tutor call needs academy_enabled, no bell is sent while it is off,
-- and every new admin call is refused to anyone who is not a live reviewer (or, for the board, a super administrator or officer) exactly as the 1D rest already does.
--   1. TUTOR NOTIFICATIONS BY BELL ONLY. A change of teaching stage that matters to the tutor (approved to teach, Established, scope narrowed, paused, back again) puts one plain row in
--      the existing bell (public.notifications) for THAT tutor. Nothing is written to any booking or payment screen, and no text names bookings, payments or prices. The reviewer's
--      note is never put in the bell. The first classification of everyone (the legacy dry run and apply) sends nothing: nothing changed for the tutor.
--   2. APPEAL OF A SUSPENSION OR A RESTRICTION to a reviewer who took no part (process text of the suspended stage). The tutor asks once per decision, within stage_appeal_days
--      (setting, 30). A pedagogical reviewer authorised for every scope involved, who never decided, reviewed, evidenced or checked anything for this tutor, claims it and decides:
--      upheld (the decision is undone: a suspension goes back to the stage before it, a restriction goes back to provisional with the scope it took away) or dismissed. A person decides
--      with a note; the safeguarding rule is read first and is never overridden. If an administrator changes the decision first, the appeal is closed as moot (by a trigger).
--   3. THE ESTABLISHED SPOT CHECK (amendment A8). Established needs observed REAL-WORLD evidence (a reviewed real lesson, with the consent reference) AND a spot check of that evidence by a
--      SECOND authorised pedagogical reviewer, never the one who recorded it. The database refuses Established otherwise (established_needs_observed_real_world_evidence, established_needs_spot_check).
--      A provisional tutor with no such evidence stays provisional, stays bookable and is never promoted: the spot check queue lists them as waiting.
--   4. THE LEGACY-EVIDENCE ACTION. A legacy tutor reaches Established only through verified HISTORICAL observed evidence (date, source and consent reference recorded, then the same spot check) or the
--      Academy route; decision action establish_legacy. Nothing is granted by the account alone and no legacy tutor is changed by this file.
--   5. LESSON ENTRY ONLY SHUTS THE ROOM: nothing here cancels a lesson or moves money (no auto-cancel, no refund, no hold release); proved in the test.
-- NOT built (reported): the consent request to the learner or guardian after a lesson (the only place real-world consent is asked), recording or lesson playback for the reviewer, a tutor-facing
-- page for the appeal (the two calls exist; the page belongs to the tutor-side work), a bell to the reviewers.
-- UNDO: drop the new functions, triggers and tables below; restore academy_stage_log, academy_stage_guard, admin_academy_stage_board and admin_academy_decide_stage from 20261228100000 and 20261228190000.

-- 0. a temporary helper that patches the text of a live function, stopping if the old text is not found exactly as often as expected --------------------------------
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

-- 1. settings and tables -----------------------------------------------------------------------------------------------------------------------------------------
insert into public.academy_standard_values (version, key, value, note) values
  (1, 'stage_appeal_days', '30', 'PROPOSAL: days after a restriction or suspension in which the tutor may ask a reviewer who took no part to look at it again')
on conflict do nothing;

alter table public.academy_evidence add column if not exists session_id uuid references public.sessions(id) on delete set null;
alter table public.academy_evidence add column if not exists historical boolean not null default false;
alter table public.academy_evidence add column if not exists observed_on date;
alter table public.academy_evidence add column if not exists source_note text;
create index if not exists academy_evidence_session on public.academy_evidence (session_id) where session_id is not null;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'academy_historical_has_source' and conrelid = 'public.academy_evidence'::regclass) then
    alter table public.academy_evidence add constraint academy_historical_has_source
      check (not historical or (observed_on is not null and char_length(btrim(coalesce(source_note, ''))) >= 10));
  end if;
end $$;

-- the spot check: one per piece of evidence, by someone other than the person who recorded it
create table if not exists public.academy_evidence_checks (
  evidence_id uuid primary key references public.academy_evidence(id) on delete cascade,
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  checker_id uuid not null references public.admin_profiles(id) on delete restrict,
  outcome text not null check (outcome in ('confirmed', 'doubted')),
  note text not null check (char_length(btrim(note)) >= 10),
  checked_at timestamptz not null default now()
);
create index if not exists academy_evidence_checks_tutor on public.academy_evidence_checks (tutor_id);
create index if not exists academy_evidence_checks_checker on public.academy_evidence_checks (checker_id);

create or replace function public.academy_evidence_check_guard()
returns trigger language plpgsql as $$
declare e public.academy_evidence;
begin
  if tg_op = 'UPDATE' then
    raise exception 'append_only: a spot check cannot be changed' using errcode = '42501';
  end if;
  select * into e from public.academy_evidence x where x.id = new.evidence_id;
  if e.evidence_type <> 'real_world_observed' then
    raise exception 'spot_check_needs_real_world_evidence' using errcode = '55000';
  end if;
  if e.reviewer_id is not distinct from new.checker_id then
    raise exception 'checker_took_part: the spot check is by a second reviewer' using errcode = '42501';
  end if;
  new.tutor_id := e.tutor_id;
  return new;
end;
$$;
revoke all on function public.academy_evidence_check_guard() from public, anon, authenticated;
drop trigger if exists academy_evidence_check_guard on public.academy_evidence_checks;
create trigger academy_evidence_check_guard before insert or update on public.academy_evidence_checks
  for each row execute function public.academy_evidence_check_guard();

create table if not exists public.academy_stage_appeals (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  stage text not null check (stage in ('restricted', 'suspended')),
  decision_at timestamptz not null,                 -- when the decision being appealed was made (tutor_teaching_stage.changed_at)
  statement text not null check (char_length(btrim(statement)) between 20 and 2000),
  status text not null default 'open' check (status in ('open', 'claimed', 'decided')),
  reviewer_id uuid references public.admin_profiles(id) on delete restrict,
  outcome text check (outcome in ('upheld', 'dismissed', 'moot')),
  note text,
  restored_stage text,
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  unique (tutor_id, decision_at)
);
create index if not exists academy_stage_appeals_reviewer on public.academy_stage_appeals (reviewer_id);
alter table public.academy_evidence_checks enable row level security;
alter table public.academy_stage_appeals enable row level security;
revoke all on public.academy_evidence_checks, public.academy_stage_appeals from public, anon, authenticated, service_role;

-- 2. the bell ------------------------------------------------------------------------------------------------------------------------------------------------------
create or replace function public.academy_bell(p_tutor uuid, p_type text, p_title text, p_body text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.academy_switch('academy_enabled') then return; end if;
  insert into public.notifications (profile_id, type, title, body) values (p_tutor, p_type, p_title, p_body);
end;
$$;
revoke all on function public.academy_bell(uuid, text, text, text) from public, anon, authenticated, service_role;

create or replace function public.academy_stage_change_bell()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_days text := coalesce(public.academy_standard_value('stage_appeal_days') #>> '{}', '30');
begin
  if new.from_stage is null or new.from_stage = new.to_stage then return new; end if;   -- the first classification changes nothing for the tutor
  if coalesce(current_setting('academy.appeal_decision', true), '') = '1' then return new; end if;   -- an appeal outcome sends its own bell
  if new.to_stage = 'provisional' and new.from_stage in ('restricted', 'suspended') then
    perform public.academy_bell(new.tutor_id, 'academy_stage_changed', 'Your teaching permission is back',
      'A reviewer has lifted the earlier decision. Your teaching stage is Provisional again, in the subjects and grades on your Academy page.');
  elsif new.to_stage = 'provisional' then
    perform public.academy_bell(new.tutor_id, 'academy_stage_changed', 'You are approved to teach',
      'A reviewer has approved you to teach in the subjects and grades on your Academy page. Your first lessons are reviewed at 3, 6 and 10 completed lessons.');
  elsif new.to_stage = 'established' then
    perform public.academy_bell(new.tutor_id, 'academy_stage_changed', 'Your teaching stage is now Established',
      'A reviewer has confirmed your teaching on observed lessons. Your subjects and grades stay as they are.');
  elsif new.to_stage = 'restricted' then
    perform public.academy_bell(new.tutor_id, 'academy_stage_changed', 'Your teaching scope has been narrowed',
      'A reviewer has narrowed where you can teach. Your Academy page shows your current subjects and grades. If you think the decision is wrong you can ask a different reviewer, who took no part, to look at it again within ' || v_days || ' days.');
  elsif new.to_stage = 'suspended' then
    perform public.academy_bell(new.tutor_id, 'academy_stage_changed', 'Your teaching permission is paused',
      'Your teaching permission has been paused by an administrator. If you think the decision is wrong you can ask a reviewer who took no part to look at it again within ' || v_days || ' days.');
  end if;
  return new;
end;
$$;
revoke all on function public.academy_stage_change_bell() from public, anon, authenticated;
drop trigger if exists academy_stage_change_bell on public.tutor_teaching_stage_history;
create trigger academy_stage_change_bell after insert on public.tutor_teaching_stage_history
  for each row execute function public.academy_stage_change_bell();

-- 3. Established: real-world observed evidence AND a spot check by a second reviewer ------------------------------------------------------------------
create or replace function public.academy_established_check(p_tutor uuid)
returns void language plpgsql stable security definer set search_path = public as $$
declare v_min integer := greatest(coalesce((public.academy_standard_value('real_world_observed_min') #>> '{}')::integer, 1), 1);
begin
  if not exists (select 1 from public.academy_evidence e where e.tutor_id = p_tutor and e.evidence_type = 'real_world_observed' and e.rating >= 3) then
    raise exception 'established_needs_observed_real_world_evidence: plans, items, debriefs and simulations cannot award Established' using errcode = '55000';
  end if;
  if (select count(*) from public.academy_evidence e join public.academy_evidence_checks c on c.evidence_id = e.id
       where e.tutor_id = p_tutor and e.evidence_type = 'real_world_observed' and e.rating >= 3 and c.outcome = 'confirmed') < v_min then
    raise exception 'established_needs_spot_check: the observed evidence has not yet been confirmed by a second reviewer' using errcode = '55000';
  end if;
end;
$$;
revoke all on function public.academy_established_check(uuid) from public, anon, authenticated, service_role;

create or replace function public.academy_stage_log()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.stage = 'established' then perform public.academy_established_check(new.tutor_id); end if;
  insert into public.tutor_teaching_stage_history (tutor_id, from_stage, to_stage, reason, standard_version, changed_by)
  values (new.tutor_id, case when tg_op = 'UPDATE' then old.stage end, new.stage, new.basis ->> 'reason', new.standard_version, new.changed_by);
  return new;
end;
$$;
revoke all on function public.academy_stage_log() from public, anon, authenticated;

create or replace function public.academy_stage_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.stage = 'established' then perform public.academy_established_check(new.tutor_id); end if;
  return new;
end;
$$;
revoke all on function public.academy_stage_guard() from public, anon, authenticated;

-- 4. helpers for the reviewer side -----------------------------------------------------------------------------------------------------------------------------
-- is this admin a pedagogical reviewer, benchmark passed, covering EVERY scope of the tutor at both ends of its grades? (p_revoked_at also counts the scope a restriction took away)
create or replace function public.academy_pedagogical_covers(p_admin uuid, p_tutor uuid, p_revoked_at timestamptz default null)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.tutor_teaching_scopes sc where sc.tutor_id = p_tutor and (sc.revoked_at is null or sc.revoked_at = p_revoked_at))
     and not exists (select 1 from public.tutor_teaching_scopes sc where sc.tutor_id = p_tutor and (sc.revoked_at is null or sc.revoked_at = p_revoked_at)
                      and not (public.academy_reviewer_covers(p_admin, 'pedagogical', sc.subject_key, sc.curriculum, sc.min_grade, null)
                           and public.academy_reviewer_covers(p_admin, 'pedagogical', sc.subject_key, sc.curriculum, sc.max_grade, null)))
$$;
revoke all on function public.academy_pedagogical_covers(uuid, uuid, timestamptz) from public, anon, authenticated, service_role;

-- did this admin take any part in the tutor's stage decisions, reviews, evidence or checks?
create or replace function public.academy_took_part_in_stage(p_admin uuid, p_tutor uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.tutor_teaching_stage_history h where h.tutor_id = p_tutor and h.changed_by = p_admin and h.from_stage is not null)
      or exists (select 1 from public.academy_provisional_reviews r where r.tutor_id = p_tutor and r.decided_by = p_admin)
      or exists (select 1 from public.academy_evidence e where e.tutor_id = p_tutor and e.reviewer_id = p_admin)
      or exists (select 1 from public.academy_evidence_checks c where c.tutor_id = p_tutor and c.checker_id = p_admin)
      or exists (select 1 from public.tutor_teaching_scopes sc where sc.tutor_id = p_tutor and sc.assessed_by = p_admin)
$$;
revoke all on function public.academy_took_part_in_stage(uuid, uuid) from public, anon, authenticated, service_role;

-- an administrator who changes a decision closes any appeal of the old one
create or replace function public.academy_close_moot_appeals()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.academy_stage_appeals a
     set status = 'decided', outcome = 'moot', decided_at = now(), note = 'The decision was changed by an administrator before the appeal was decided'
   where a.tutor_id = new.tutor_id and a.status in ('open', 'claimed') and (a.stage is distinct from new.stage or a.decision_at is distinct from new.changed_at);
  return new;
end;
$$;
revoke all on function public.academy_close_moot_appeals() from public, anon, authenticated;
drop trigger if exists academy_close_moot_appeals on public.tutor_teaching_stage;
create trigger academy_close_moot_appeals after update of stage, changed_at on public.tutor_teaching_stage
  for each row execute function public.academy_close_moot_appeals();

-- 5. observed evidence: a reviewed real lesson, or (legacy only) verified historical evidence --------------------------------------------------------------------
create or replace function public.admin_academy_record_observed_evidence(p_tutor uuid, p_session uuid, p_competency text, p_rating integer, p_note text, p_consent_reference text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_practical_reviewer();
  v_stage text;
  v_id uuid;
begin
  select s.stage into v_stage from public.tutor_teaching_stage s where s.tutor_id = p_tutor;
  if v_stage is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if p_tutor = v_me then raise exception 'conflict_of_interest' using errcode = '42501'; end if;
  if v_stage not in ('provisional', 'legacy') then raise exception 'wrong_stage' using errcode = '55000'; end if;
  if not public.academy_pedagogical_covers(v_me, p_tutor) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
  if p_competency is null or not (p_competency = any (public.academy_rubric_competencies())) then raise exception 'bad_competency' using errcode = '22023'; end if;
  if p_rating is null or p_rating not between 0 and 4 then raise exception 'bad_rating' using errcode = '22023'; end if;
  if p_note is null or char_length(btrim(p_note)) < 10 then raise exception 'note_needed' using errcode = '22023'; end if;
  if p_consent_reference is null or char_length(btrim(p_consent_reference)) < 5 then raise exception 'consent_reference_needed' using errcode = '22023'; end if;
  if not exists (select 1 from public.sessions x where x.id = p_session and x.tutor_id = p_tutor and x.status = 'completed') then
    raise exception 'not_a_completed_lesson_of_this_tutor' using errcode = '55000';
  end if;
  insert into public.academy_evidence (tutor_id, evidence_type, competency, rating, note, reviewer_id, consent_reference, standard_version, session_id)
  values (p_tutor, 'real_world_observed', p_competency, p_rating, btrim(p_note), v_me, btrim(p_consent_reference), public.academy_standard_version(), p_session)
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.admin_academy_record_observed_evidence(uuid, uuid, text, integer, text, text) from public, anon;
grant execute on function public.admin_academy_record_observed_evidence(uuid, uuid, text, integer, text, text) to authenticated;

create or replace function public.admin_academy_record_legacy_evidence(p_tutor uuid, p_competency text, p_rating integer, p_observed_on date, p_source_note text, p_note text, p_consent_reference text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_practical_reviewer();
  v_stage text;
  v_id uuid;
begin
  select s.stage into v_stage from public.tutor_teaching_stage s where s.tutor_id = p_tutor;
  if v_stage is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if p_tutor = v_me then raise exception 'conflict_of_interest' using errcode = '42501'; end if;
  if v_stage <> 'legacy' then raise exception 'wrong_stage' using errcode = '55000'; end if;
  if not public.academy_pedagogical_covers(v_me, p_tutor) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
  if p_competency is null or not (p_competency = any (public.academy_rubric_competencies())) then raise exception 'bad_competency' using errcode = '22023'; end if;
  if p_rating is null or p_rating not between 0 and 4 then raise exception 'bad_rating' using errcode = '22023'; end if;
  if p_observed_on is null or p_observed_on > (now() at time zone 'Africa/Johannesburg')::date then raise exception 'bad_date' using errcode = '22023'; end if;
  if p_source_note is null or char_length(btrim(p_source_note)) < 10 then raise exception 'source_needed' using errcode = '22023'; end if;
  if p_note is null or char_length(btrim(p_note)) < 10 then raise exception 'note_needed' using errcode = '22023'; end if;
  if p_consent_reference is null or char_length(btrim(p_consent_reference)) < 5 then raise exception 'consent_reference_needed' using errcode = '22023'; end if;
  insert into public.academy_evidence (tutor_id, evidence_type, competency, rating, note, reviewer_id, consent_reference, standard_version, historical, observed_on, source_note)
  values (p_tutor, 'real_world_observed', p_competency, p_rating, btrim(p_note), v_me, btrim(p_consent_reference), public.academy_standard_version(), true, p_observed_on, btrim(p_source_note))
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.admin_academy_record_legacy_evidence(uuid, text, integer, date, text, text, text) from public, anon;
grant execute on function public.admin_academy_record_legacy_evidence(uuid, text, integer, date, text, text, text) to authenticated;

-- the spot check itself
create or replace function public.admin_academy_check_evidence(p_evidence uuid, p_outcome text, p_note text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_practical_reviewer();
  e public.academy_evidence;
  v_stage text;
begin
  if p_outcome not in ('confirmed', 'doubted') then raise exception 'bad_outcome' using errcode = '22023'; end if;
  if p_note is null or char_length(btrim(p_note)) < 10 then raise exception 'note_needed' using errcode = '22023'; end if;
  select * into e from public.academy_evidence x where x.id = p_evidence;
  if e.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if e.evidence_type <> 'real_world_observed' then raise exception 'spot_check_needs_real_world_evidence' using errcode = '55000'; end if;
  select s.stage into v_stage from public.tutor_teaching_stage s where s.tutor_id = e.tutor_id;
  if v_stage is null or v_stage not in ('provisional', 'legacy') then raise exception 'wrong_stage' using errcode = '55000'; end if;
  if e.tutor_id = v_me then raise exception 'conflict_of_interest' using errcode = '42501'; end if;
  if e.reviewer_id is not distinct from v_me then raise exception 'checker_took_part' using errcode = '42501'; end if;
  if not public.academy_pedagogical_covers(v_me, e.tutor_id) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
  if exists (select 1 from public.academy_evidence_checks c where c.evidence_id = e.id) then raise exception 'already_checked' using errcode = '55000'; end if;
  insert into public.academy_evidence_checks (evidence_id, tutor_id, checker_id, outcome, note) values (e.id, e.tutor_id, v_me, p_outcome, btrim(p_note));
  return jsonb_build_object('evidence_id', e.id, 'outcome', p_outcome);
end;
$$;
revoke all on function public.admin_academy_check_evidence(uuid, text, text) from public, anon;
grant execute on function public.admin_academy_check_evidence(uuid, text, text) to authenticated;

-- the completed lessons of a tutor a reviewer may record observed evidence against: the date only, no learner details
create or replace function public.admin_academy_tutor_lessons(p_tutor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.academy_practical_reviewer();
begin
  if not public.academy_pedagogical_covers(v_me, p_tutor) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('session_id', l.id, 'on', (l.scheduled_start at time zone 'Africa/Johannesburg')::date) order by l.scheduled_start desc)
      from (select x.id, x.scheduled_start from public.sessions x where x.tutor_id = p_tutor and x.status = 'completed' order by x.scheduled_start desc limit 20) l), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_academy_tutor_lessons(uuid) from public, anon;
grant execute on function public.admin_academy_tutor_lessons(uuid) to authenticated;

-- the spot check queue: evidence waiting for a second reviewer, and the tutors who have none yet (they stay provisional, bookable, never promoted)
create or replace function public.admin_academy_spot_check_queue()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.academy_practical_reviewer();
begin
  return jsonb_build_object(
    'to_check', coalesce((
      select jsonb_agg(jsonb_build_object('evidence_id', e.id, 'tutor_id', e.tutor_id, 'name', coalesce(pr.full_name, 'Tutor'), 'stage', s.stage, 'competency', e.competency, 'rating', e.rating,
               'note', e.note, 'historical', e.historical, 'observed_on', coalesce(e.observed_on, (se.scheduled_start at time zone 'Africa/Johannesburg')::date), 'source_note', e.source_note,
               'consent_reference', e.consent_reference, 'recorded_at', e.recorded_at) order by e.recorded_at)
        from public.academy_evidence e
        join public.tutor_teaching_stage s on s.tutor_id = e.tutor_id and s.stage in ('provisional', 'legacy')
        join public.profiles pr on pr.id = e.tutor_id
        left join public.sessions se on se.id = e.session_id
       where e.evidence_type = 'real_world_observed' and e.tutor_id <> v_me and e.reviewer_id is distinct from v_me
         and not exists (select 1 from public.academy_evidence_checks c where c.evidence_id = e.id)
         and public.academy_pedagogical_covers(v_me, e.tutor_id)), '[]'::jsonb),
    'waiting', coalesce((
      select jsonb_agg(jsonb_build_object('tutor_id', s.tutor_id, 'name', coalesce(pr.full_name, 'Tutor'), 'stage', s.stage,
               'lessons_counted', (select count(*) from public.sessions x where x.tutor_id = s.tutor_id and x.status = 'completed' and x.completed_at >= s.changed_at)) order by s.changed_at)
        from public.tutor_teaching_stage s join public.profiles pr on pr.id = s.tutor_id
       where s.stage in ('provisional', 'legacy') and s.tutor_id <> v_me
         and not exists (select 1 from public.academy_evidence e where e.tutor_id = s.tutor_id and e.evidence_type = 'real_world_observed' and e.rating >= 3)
         and public.academy_pedagogical_covers(v_me, s.tutor_id)), '[]'::jsonb));
end;
$$;
revoke all on function public.admin_academy_spot_check_queue() from public, anon;
grant execute on function public.admin_academy_spot_check_queue() to authenticated;

-- 6. the appeal of a restriction or suspension -----------------------------------------------------------------------------------------------------------------
create or replace function public.my_academy_stage_appeal()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  s public.tutor_teaching_stage;
  v_days integer := coalesce((public.academy_standard_value('stage_appeal_days') #>> '{}')::integer, 30);
  a public.academy_stage_appeals;
begin
  if not public.academy_switch('academy_enabled') then return jsonb_build_object('available', false); end if;
  select * into s from public.tutor_teaching_stage x where x.tutor_id = v_me;
  select * into a from public.academy_stage_appeals x where x.tutor_id = v_me order by x.created_at desc limit 1;
  return jsonb_build_object('available', true, 'stage', coalesce(s.stage, 'not_started'),
    'can_appeal', coalesce(s.stage in ('restricted', 'suspended') and s.changed_at >= now() - make_interval(days => v_days)
                  and not exists (select 1 from public.academy_stage_appeals x where x.tutor_id = v_me and x.decision_at = s.changed_at), false),
    'window_ends', case when s.stage in ('restricted', 'suspended') then s.changed_at + make_interval(days => v_days) end,
    'appeal', case when a.id is null then null else jsonb_build_object('status', a.status, 'outcome', a.outcome, 'asked_at', a.created_at, 'decided_at', a.decided_at) end);
end;
$$;
revoke all on function public.my_academy_stage_appeal() from public, anon;
grant execute on function public.my_academy_stage_appeal() to authenticated;

create or replace function public.appeal_my_academy_stage(p_statement text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  s public.tutor_teaching_stage;
  v_days integer := coalesce((public.academy_standard_value('stage_appeal_days') #>> '{}')::integer, 30);
  v_id uuid;
begin
  if not public.academy_switch('academy_enabled') then raise exception 'academy_not_available' using errcode = '55000'; end if;
  select * into s from public.tutor_teaching_stage x where x.tutor_id = v_me for update;
  if s.tutor_id is null or s.stage not in ('restricted', 'suspended') then raise exception 'nothing_to_appeal' using errcode = '55000'; end if;
  if s.changed_at < now() - make_interval(days => v_days) then raise exception 'appeal_window_closed' using errcode = '55000'; end if;
  if exists (select 1 from public.academy_stage_appeals a where a.tutor_id = v_me and a.decision_at = s.changed_at) then raise exception 'already_appealed' using errcode = '55000'; end if;
  if p_statement is null or char_length(btrim(p_statement)) not between 20 and 2000 then raise exception 'statement_needed' using errcode = '22023'; end if;
  insert into public.academy_stage_appeals (tutor_id, stage, decision_at, statement) values (v_me, s.stage, s.changed_at, btrim(p_statement)) returning id into v_id;
  perform public.academy_bell(v_me, 'academy_appeal_received', 'We have your request',
    'A reviewer who took no part in the decision will look at it again. You will get a message here when it is decided.');
  return v_id;
end;
$$;
revoke all on function public.appeal_my_academy_stage(text) from public, anon;
grant execute on function public.appeal_my_academy_stage(text) to authenticated;

create or replace function public.admin_academy_stage_appeal_queue()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.academy_practical_reviewer();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object('appeal_id', a.id, 'tutor_id', a.tutor_id, 'name', coalesce(pr.full_name, 'Tutor'), 'stage', a.stage, 'decision_at', a.decision_at,
             'statement', a.statement, 'status', a.status, 'original_reason', s.basis ->> 'reason',
             'scopes', coalesce((select jsonb_agg(jsonb_build_object('subject', sc.subject_name, 'curriculum', sc.curriculum, 'min_grade', sc.min_grade, 'max_grade', sc.max_grade, 'taken_away', sc.revoked_at is not null))
                                   from public.tutor_teaching_scopes sc where sc.tutor_id = a.tutor_id and (sc.revoked_at is null or sc.revoked_at = a.decision_at)), '[]'::jsonb)) order by a.created_at)
      from public.academy_stage_appeals a
      join public.tutor_teaching_stage s on s.tutor_id = a.tutor_id and s.stage = a.stage and s.changed_at = a.decision_at
      join public.profiles pr on pr.id = a.tutor_id
     where a.tutor_id <> v_me
       and ((a.status = 'claimed' and a.reviewer_id = v_me)
            or (a.status = 'open' and not public.academy_took_part_in_stage(v_me, a.tutor_id) and public.academy_pedagogical_covers(v_me, a.tutor_id, a.decision_at)))), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_academy_stage_appeal_queue() from public, anon;
grant execute on function public.admin_academy_stage_appeal_queue() to authenticated;

create or replace function public.admin_academy_claim_stage_appeal(p_appeal uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_practical_reviewer();
  a public.academy_stage_appeals;
  s public.tutor_teaching_stage;
begin
  select * into a from public.academy_stage_appeals x where x.id = p_appeal for update;
  if a.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if a.status <> 'open' then raise exception 'appeal_not_open' using errcode = '55000'; end if;
  if a.tutor_id = v_me then raise exception 'conflict_of_interest' using errcode = '42501'; end if;
  select * into s from public.tutor_teaching_stage x where x.tutor_id = a.tutor_id;
  if s.stage is distinct from a.stage or s.changed_at is distinct from a.decision_at then raise exception 'decision_already_changed' using errcode = '55000'; end if;
  if public.academy_took_part_in_stage(v_me, a.tutor_id) then raise exception 'took_part' using errcode = '55000'; end if;
  if not public.academy_pedagogical_covers(v_me, a.tutor_id, a.decision_at) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
  update public.academy_stage_appeals set status = 'claimed', reviewer_id = v_me where id = a.id;
end;
$$;
revoke all on function public.admin_academy_claim_stage_appeal(uuid) from public, anon;
grant execute on function public.admin_academy_claim_stage_appeal(uuid) to authenticated;

create or replace function public.admin_academy_decide_stage_appeal(p_appeal uuid, p_outcome text, p_note text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_practical_reviewer();
  a public.academy_stage_appeals;
  s public.tutor_teaching_stage;
  v_to text;
  v_ver integer := public.academy_standard_version();
begin
  if p_outcome not in ('upheld', 'dismissed') then raise exception 'bad_outcome' using errcode = '22023'; end if;
  if p_note is null or char_length(btrim(p_note)) < 10 then raise exception 'note_needed' using errcode = '22023'; end if;
  select * into a from public.academy_stage_appeals x where x.id = p_appeal for update;
  if a.id is null then raise exception 'not_found' using errcode = 'P0002'; end if;
  if a.status <> 'claimed' or a.reviewer_id is distinct from v_me then raise exception 'not_your_appeal' using errcode = '42501'; end if;
  select * into s from public.tutor_teaching_stage x where x.tutor_id = a.tutor_id for update;
  if s.stage is distinct from a.stage or s.changed_at is distinct from a.decision_at then raise exception 'decision_already_changed' using errcode = '55000'; end if;
  if public.academy_took_part_in_stage(v_me, a.tutor_id) then raise exception 'took_part' using errcode = '55000'; end if;
  if not public.academy_pedagogical_covers(v_me, a.tutor_id, a.decision_at) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
  if p_outcome = 'dismissed' then
    update public.academy_stage_appeals set status = 'decided', outcome = 'dismissed', note = btrim(p_note), decided_at = now() where id = a.id;
    perform public.academy_bell(a.tutor_id, 'academy_appeal_decided', 'Your request has been decided',
      'A reviewer who took no part has looked at the decision again and it stands. Your Academy page shows where things stand.');
    return jsonb_build_object('outcome', 'dismissed', 'stage', s.stage);
  end if;
  -- upheld: the decision is undone. The safeguarding rule is read first and is never overridden.
  if public.safeguarding_enforcement_on() and public.safeguarding_booking_problem(a.tutor_id) is not null then raise exception 'safeguarding_first' using errcode = '55000'; end if;
  v_to := case when a.stage = 'suspended' then coalesce(nullif(s.basis ->> 'from', ''), 'provisional') else 'provisional' end;
  if v_to not in ('competency_assessed', 'provisional', 'established', 'legacy') then v_to := 'provisional'; end if;
  if a.stage = 'restricted' then
    update public.tutor_teaching_scopes sc set revoked_at = null, revoke_reason = null
     where sc.tutor_id = a.tutor_id and sc.revoked_at = a.decision_at
       and not exists (select 1 from public.tutor_teaching_scopes o where o.tutor_id = sc.tutor_id and o.revoked_at is null and o.subject_key = sc.subject_key and o.curriculum = sc.curriculum
                          and o.min_grade = sc.min_grade and o.max_grade = sc.max_grade and o.delivery_environment = sc.delivery_environment);
  end if;
  update public.academy_stage_appeals set status = 'decided', outcome = 'upheld', note = btrim(p_note), decided_at = now(), restored_stage = v_to where id = a.id;
  perform set_config('academy.appeal_decision', '1', true);
  update public.tutor_teaching_stage set stage = v_to, basis = jsonb_build_object('reason', btrim(p_note), 'decided_by', v_me, 'appeal', a.id, 'from', a.stage), standard_version = v_ver,
         changed_at = now(), changed_by = v_me where tutor_id = a.tutor_id;
  perform set_config('academy.appeal_decision', '', true);
  perform public.academy_bell(a.tutor_id, 'academy_appeal_decided', 'Your request has been decided',
    'A reviewer who took no part has looked at the decision again and it has been undone. Your Academy page shows your teaching stage and your subjects and grades.');
  return jsonb_build_object('outcome', 'upheld', 'stage', v_to);
end;
$$;
revoke all on function public.admin_academy_decide_stage_appeal(uuid, text, text) from public, anon;
grant execute on function public.admin_academy_decide_stage_appeal(uuid, text, text) to authenticated;

-- 7. the stage board and the stage decisions learn about all of it --------------------------------------------------------------------------------------------
select public.academy_patch_function_text('public.admin_academy_stage_board()'::regprocedure, 'open_appeal',
  array[
    $p$'scopes', coalesce((select jsonb_agg(jsonb_build_object('id', sc.id,$p$,
    $p$when p.stage in ('provisional', 'restricted', 'competency_assessed') then public.academy_reviewer_covers_tutor_scopes$p$],
  array[
    $p$'evidence', case when p.stage in ('provisional', 'legacy') then jsonb_build_object(
                              'observed', (select count(*) from public.academy_evidence e where e.tutor_id = s.tutor_id and e.evidence_type = 'real_world_observed'),
                              'confirmed', (select count(*) from public.academy_evidence_checks c where c.tutor_id = s.tutor_id and c.outcome = 'confirmed'),
                              'doubted', (select count(*) from public.academy_evidence_checks c where c.tutor_id = s.tutor_id and c.outcome = 'doubted')) end,
                         'open_appeal', case when p.stage in ('restricted', 'suspended') then (select jsonb_build_object('id', ap.id, 'status', ap.status) from public.academy_stage_appeals ap
                              where ap.tutor_id = s.tutor_id and ap.decision_at = s.changed_at and ap.status in ('open', 'claimed')) end,
                         'scopes', coalesce((select jsonb_agg(jsonb_build_object('id', sc.id,$p$,
    $p$when p.stage in ('provisional', 'restricted', 'competency_assessed', 'legacy') then public.academy_reviewer_covers_tutor_scopes$p$],
  array[1, 1]);

select public.academy_patch_function_text('public.admin_academy_decide_stage(uuid, text, text, integer, jsonb)'::regprocedure, 'establish_legacy',
  array[
    $p$if p_action not in ('activate', 'add_scope', 'confirm', 'extend', 'targeted_training', 'restrict_scope', 'suspend', 'reinstate') then$p$,
    $p$  if p_action in ('confirm', 'extend', 'targeted_training', 'restrict_scope') then$p$],
  array[
    $p$if p_action not in ('activate', 'add_scope', 'confirm', 'extend', 'targeted_training', 'restrict_scope', 'suspend', 'reinstate', 'establish_legacy') then$p$,
    $p$  -- a legacy tutor reaches Established through verified historical observed evidence (or the Academy route), checked by a second reviewer; the database refuses it otherwise
  if p_action = 'establish_legacy' then
    if v_stage <> 'legacy' then raise exception 'wrong_stage' using errcode = '55000'; end if;
    if not public.academy_pedagogical_covers(v_me, p_tutor) then raise exception 'outside_authorisation' using errcode = '42501'; end if;
    update public.tutor_teaching_stage set stage = 'established', basis = jsonb_build_object('reason', btrim(p_note), 'decided_by', v_me, 'from', v_stage), standard_version = v_ver, changed_at = now(), changed_by = v_me where tutor_id = p_tutor;
    return jsonb_build_object('stage', 'established');
  end if;

  if p_action in ('confirm', 'extend', 'targeted_training', 'restrict_scope') then$p$],
  array[1, 1]);

drop function public.academy_patch_function_text(regprocedure, text, text[], text[], integer[]);
