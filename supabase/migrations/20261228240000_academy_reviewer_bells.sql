-- ACADEMY D29 (PM line 219 (b)): bells for the reviewers. BELL ONLY (a row in notifications), never on a booking or payment page, SILENT while academy_enabled is OFF.
-- Three kinds, each sent only to the reviewers who may actually act on it (the same rules as the queue they open), never to the tutor concerned and never to anyone who took part:
--   academy_review_waiting       a practical is ready for its first review, or waits for a tie-break, or needs its second review (and only while academy_practical_scoring_live is ON,
--                                because with it off the practical queue is empty)
--   academy_appeal_waiting       a tutor asked for a stage decision, or a practical, to be looked at again
--   academy_spot_check_waiting   real-world observed evidence waits for a second reviewer's spot check
-- Bell texts carry no name, no subject, no grade, no score and no note: they say something is waiting in the Academy queue. One unread bell of a kind at a time (a reviewer who has not
-- yet opened the last one is not sent another; the queue itself lists everything). Nothing here changes any tutor bell, any queue, any decision or any rule. Not changed: the stage
-- and practical logic, the tutor bells of D27.
-- NOT covered (by design, flagged in the report): a live scenario whose booked time arrives (time passing raises no row, so no bell), and a practical that has all its reviews and waits for a
-- decision.
-- UNDO: drop the three triggers and four functions below (nothing else depends on them).

-- 1. who is a live reviewer: an active admin with a live authorisation (the same test as academy_practical_reviewer(), for any admin)
create or replace function public.academy_live_reviewers()
returns setof uuid language sql stable security definer set search_path = public as $$
  select a.id from public.admin_profiles a
   where a.is_active
     and exists (select 1 from public.academy_reviewer_authorisations u where u.admin_id = a.id and u.revoked_at is null and u.valid_from <= now() and (u.valid_to is null or u.valid_to > now()))
$$;
revoke all on function public.academy_live_reviewers() from public, anon, authenticated, service_role;

-- 2. the one way a reviewer bell is made: silent while the Academy is off, one unread bell of a kind at a time
create or replace function public.academy_reviewer_bell(p_admin uuid, p_type text, p_title text, p_body text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.academy_switch('academy_enabled') then return; end if;
  if exists (select 1 from public.notifications n where n.profile_id = p_admin and n.type = p_type and n.read_at is null) then return; end if;
  insert into public.notifications (profile_id, type, title, body) values (p_admin, p_type, p_title, p_body);
end;
$$;
revoke all on function public.academy_reviewer_bell(uuid, text, text, text) from public, anon, authenticated, service_role;

-- 3. a practical waiting for a review
create or replace function public.academy_practical_waiting_bell(p_submission uuid)
returns void language plpgsql security definer set search_path = public as $$
declare s public.academy_practical_submissions; r uuid; n integer;
begin
  if not public.academy_switch('academy_enabled') or not public.academy_switch('academy_practical_scoring_live') then return; end if;
  select * into s from public.academy_practical_submissions x where x.id = p_submission;
  if s.id is null or s.status not in ('ready', 'in_review', 'disagreement') then return; end if;
  select count(*) into n from public.academy_practical_reviews x where x.submission_id = s.id and x.role <> 'appeal';
  -- the same need as the queue: a first review, a second (double scored, or the first did not meet everything), a tie-break after a disagreement
  if not (n = 0
          or (n = 1 and (s.double_scored or exists (select 1 from public.academy_practical_reviews x where x.submission_id = s.id and x.role = 'first' and not x.all_met)))
          or (n = 2 and s.status = 'disagreement')) then return; end if;
  for r in select m from public.academy_live_reviewers() m
            where m <> s.tutor_id
              and not exists (select 1 from public.academy_practical_reviews x where x.submission_id = s.id and x.reviewer_id = m)
              and not exists (select 1 from public.academy_practical_audit a where a.submission_id = s.id and a.actor = m and a.action = 'viewed_scores')
              and public.academy_reviewer_covers_all(m, s.subject_key, s.curriculum, s.grade) loop
    perform public.academy_reviewer_bell(r, 'academy_review_waiting', 'A practical is waiting for your review', 'Open the practical queue in the admin app.');
  end loop;
end;
$$;
revoke all on function public.academy_practical_waiting_bell(uuid) from public, anon, authenticated, service_role;

create or replace function public.academy_practical_submission_bell()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status in ('ready', 'disagreement') and (tg_op = 'INSERT' or old.status is distinct from new.status) then
    perform public.academy_practical_waiting_bell(new.id);
  end if;
  return new;
end;
$$;
revoke all on function public.academy_practical_submission_bell() from public, anon, authenticated;
drop trigger if exists academy_practical_submission_bell on public.academy_practical_submissions;
create trigger academy_practical_submission_bell after insert or update of status on public.academy_practical_submissions
  for each row execute function public.academy_practical_submission_bell();

create or replace function public.academy_practical_review_bell()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.role <> 'appeal' then perform public.academy_practical_waiting_bell(new.submission_id); end if;
  return new;
end;
$$;
revoke all on function public.academy_practical_review_bell() from public, anon, authenticated;
drop trigger if exists academy_practical_review_bell on public.academy_practical_reviews;
create trigger academy_practical_review_bell after insert on public.academy_practical_reviews
  for each row execute function public.academy_practical_review_bell();

-- 4. an appeal waiting: a stage decision (pedagogical reviewers covering every scope, who took no part) or a practical (reviewers covering all eleven, who took no part)
create or replace function public.academy_stage_appeal_bell()
returns trigger language plpgsql security definer set search_path = public as $$
declare r uuid;
begin
  for r in select m from public.academy_live_reviewers() m
            where m <> new.tutor_id and not public.academy_took_part_in_stage(m, new.tutor_id) and public.academy_pedagogical_covers(m, new.tutor_id, new.decision_at) loop
    perform public.academy_reviewer_bell(r, 'academy_appeal_waiting', 'A request to look at a decision again is waiting', 'Open the stage appeals in the admin app.');
  end loop;
  return new;
end;
$$;
revoke all on function public.academy_stage_appeal_bell() from public, anon, authenticated;
drop trigger if exists academy_stage_appeal_bell on public.academy_stage_appeals;
create trigger academy_stage_appeal_bell after insert on public.academy_stage_appeals
  for each row execute function public.academy_stage_appeal_bell();

create or replace function public.academy_practical_appeal_bell()
returns trigger language plpgsql security definer set search_path = public as $$
declare s public.academy_practical_submissions; r uuid;
begin
  if not public.academy_switch('academy_practical_scoring_live') then return new; end if;
  select * into s from public.academy_practical_submissions x where x.id = new.submission_id;
  for r in select m from public.academy_live_reviewers() m
            where m <> new.tutor_id
              and not exists (select 1 from public.academy_practical_reviews x where x.submission_id = s.id and x.reviewer_id = m)
              and not exists (select 1 from public.academy_practical_decisions d where d.submission_id = s.id and d.decided_by = m)
              and not exists (select 1 from public.academy_practical_audit u where u.submission_id = s.id and u.actor = m and u.action = 'viewed_scores')
              and public.academy_reviewer_covers_all(m, s.subject_key, s.curriculum, s.grade) loop
    perform public.academy_reviewer_bell(r, 'academy_appeal_waiting', 'A request to look at a decision again is waiting', 'Open the appeals in the admin app.');
  end loop;
  return new;
end;
$$;
revoke all on function public.academy_practical_appeal_bell() from public, anon, authenticated;
drop trigger if exists academy_practical_appeal_bell on public.academy_practical_appeals;
create trigger academy_practical_appeal_bell after insert on public.academy_practical_appeals
  for each row execute function public.academy_practical_appeal_bell();

-- 5. a spot check waiting: real-world observed evidence, for a tutor still provisional (or legacy), to pedagogical reviewers covering every scope other than the one who recorded it
create or replace function public.academy_spot_check_bell()
returns trigger language plpgsql security definer set search_path = public as $$
declare r uuid;
begin
  if new.evidence_type <> 'real_world_observed' then return new; end if;
  if not exists (select 1 from public.tutor_teaching_stage s where s.tutor_id = new.tutor_id and s.stage in ('provisional', 'legacy')) then return new; end if;
  for r in select m from public.academy_live_reviewers() m
            where m <> new.tutor_id and m is distinct from new.reviewer_id and public.academy_pedagogical_covers(m, new.tutor_id) loop
    perform public.academy_reviewer_bell(r, 'academy_spot_check_waiting', 'A spot check is waiting', 'Open the spot checks in the admin app.');
  end loop;
  return new;
end;
$$;
revoke all on function public.academy_spot_check_bell() from public, anon, authenticated;
drop trigger if exists academy_spot_check_bell on public.academy_evidence;
create trigger academy_spot_check_bell after insert on public.academy_evidence
  for each row execute function public.academy_spot_check_bell();
