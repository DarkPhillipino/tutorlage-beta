-- TUTORLAGE ACADEMY, PHASE 1D FOUNDATIONS (PM build plan 15 Dec 2026, CEO review of 15 Dec: 14 amendments). ADDITIVE. EVERY SWITCH IS OFF. NOT APPLIED.
-- What this adds (nothing existing is changed, no function is replaced, no booking path is touched):
--   * academy_standard_versions / academy_standard_values   the pilot numbers, versioned; a decision names the version it was made under
--   * tutor_teaching_stage (+ history)                      the competence stage, SEPARATE from the price level; includes LEGACY (amendment 3)
--   * tutor_teaching_scopes                                 a permission is a scope: subject, curriculum, grade range, delivery environment (amendment 10)
--   * academy_reviewer_authorisations                       who may review what: subject, curriculum, grade range, competency (amendment 4)
--   * academy_evidence                                      evidence with a TYPE: simulation / real_world_observed / supplementary / learning_data (amendment 8)
--   * academy_provisional_reviews                           the manual provisional review (amendment 13)
--   * academy_status_processes                              one named process per status; the gate cannot be switched on while one is missing
--   * academy_events                                        the pilot measurement log (amendment 12), fixed words only
--   * settings academy_enabled, academy_gate_on, academy_consent_text_approved, academy_retention_schedule_approved (all FALSE)
--   * academy_gate_readiness() and a guard that refuses to set academy_gate_on = true while it is not ready
--   * admin_academy_legacy_dry_run() (reads only) and admin_academy_apply_legacy() (NOT run by this file): classify existing authorised tutors as LEGACY
-- Rules kept: Established needs real_world_observed evidence (a trigger refuses it otherwise); a legacy tutor is never shown as assessed; merely having an
-- account gives no scope; the 9 Dec rating rule and level tables are not read or written here; no safeguarding rule is read or weakened.
-- UNDO (nothing else depends on it): drop the functions and the tables named above (children first) and delete the four settings.

-- 0. switches (all off) -------------------------------------------------------------------------------------------------------------------
insert into public.system_settings (setting_key, setting_value, description) values
  ('academy_enabled', 'false'::jsonb, 'Tutorlage Academy: when true, tutors see the Academy page and card. Default false.'),
  ('academy_gate_on', 'false'::jsonb, 'Tutorlage Academy: when true, the booking rule also asks for a teaching stage and scope. Cannot be set true while academy_gate_readiness() is not ready. Default false.'),
  ('academy_consent_text_approved', 'false'::jsonb, 'Academy: the CEO has approved the consent text for recorded demonstrations and observed lessons. Default false.'),
  ('academy_retention_schedule_approved', 'false'::jsonb, 'Academy: the CEO has approved the retention schedule for assessment records and recordings. Default false.')
on conflict (setting_key) do nothing;

create or replace function public.academy_switch(p_key text)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select (s.setting_value #>> '{}')::boolean from public.system_settings s where s.setting_key = p_key), false);
$$;
revoke all on function public.academy_switch(text) from public, anon;
grant execute on function public.academy_switch(text) to authenticated, service_role;

-- 1. the pilot standard, versioned ------------------------------------------------------------------------------------------------------------
create table if not exists public.academy_standard_versions (
  version integer primary key check (version > 0),
  status text not null default 'ACTIVE' check (status in ('ACTIVE', 'RETIRED')),
  note text,
  created_at timestamptz not null default now()
);
create unique index if not exists academy_standard_one_active on public.academy_standard_versions ((status)) where status = 'ACTIVE';
create table if not exists public.academy_standard_values (
  version integer not null references public.academy_standard_versions(version) on delete restrict,
  key text not null,
  value jsonb not null,
  note text,
  primary key (version, key)
);
insert into public.academy_standard_versions (version, status, note) values (1, 'ACTIVE', 'Pilot values, 15 Dec 2026. Every number is a setting to be tested, not policy.') on conflict do nothing;
insert into public.academy_standard_values (version, key, value, note) values
  (1, 'knowledge_check_pass_pct', '80', 'Foundations knowledge checks, fresh items'),
  (1, 'subject_exam_pass_pct', '80', 'plus every essential item right'),
  (1, 'practical_min_rating', '3', 'of 4, in each of the 11 competencies, never averaged'),
  (1, 'safeguarding_critical_pct', '100', 'Course 06 critical scenarios'),
  (1, 'provisional_window_lessons', '10', 'lessons completed after becoming provisional, rated or not'),
  (1, 'real_world_observed_min', '1', 'observed real-world evidence items needed for Established'),
  (1, 'reassess_max_booked_per_week', '3', 'operational limit only; the educational gate is remediation + readiness'),
  (1, 'required_routes', '["tier1"]', 'routes the gate covers at launch (pilot population); the long-term standard is universal'),
  (1, 'recording_retention_days', '180', 'PROPOSAL pending the CEO and the retention schedule; no recording is accepted until approved')
on conflict do nothing;
alter table public.academy_standard_versions enable row level security;
alter table public.academy_standard_values enable row level security;
revoke all on public.academy_standard_versions, public.academy_standard_values from public, anon, authenticated, service_role;

create or replace function public.academy_standard_version()
returns integer language sql stable security definer set search_path = public as $$
  select v.version from public.academy_standard_versions v where v.status = 'ACTIVE';
$$;
revoke all on function public.academy_standard_version() from public, anon, authenticated;
grant execute on function public.academy_standard_version() to service_role;

create or replace function public.academy_standard_value(p_key text)
returns jsonb language sql stable security definer set search_path = public as $$
  select x.value from public.academy_standard_values x where x.version = public.academy_standard_version() and x.key = p_key;
$$;
revoke all on function public.academy_standard_value(text) from public, anon, authenticated;
grant execute on function public.academy_standard_value(text) to service_role;

-- 2. grade order helper (a grade range is compared by the existing grade table) --------------------------------------------------------------
create or replace function public.academy_grade_order(p_grade text)
returns integer language sql stable security definer set search_path = public as $$
  select g.sort_order from public.grade_levels g where lower(g.name) = lower(btrim(p_grade)) limit 1;
$$;
revoke all on function public.academy_grade_order(text) from public, anon, authenticated;
grant execute on function public.academy_grade_order(text) to service_role;

-- 3. the teaching stage, apart from the price level ---------------------------------------------------------------------------------------------
create table if not exists public.tutor_teaching_stage (
  tutor_id uuid primary key references public.tutor_profiles(id) on delete cascade,
  stage text not null default 'not_started' check (stage in
    ('not_started', 'in_training', 'foundations_completed', 'competency_assessed', 'provisional', 'established', 'restricted', 'suspended', 'legacy')),
  basis jsonb not null default '{}'::jsonb,       -- why: for legacy, the permission path that granted it
  standard_version integer references public.academy_standard_versions(version),
  changed_at timestamptz not null default now(),
  changed_by uuid references public.profiles(id) on delete set null
);
create table if not exists public.tutor_teaching_stage_history (
  id bigint generated always as identity primary key,
  tutor_id uuid not null,
  from_stage text,
  to_stage text not null,
  reason text,
  standard_version integer,
  changed_by uuid,
  changed_at timestamptz not null default now()
);
create index if not exists tutor_teaching_stage_history_tutor on public.tutor_teaching_stage_history (tutor_id, changed_at desc);

create table if not exists public.tutor_teaching_scopes (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  subject_key text not null,
  subject_name text not null,
  curriculum text not null,
  min_grade text not null,
  max_grade text not null,
  delivery_environment text not null default 'one_to_one_online' check (delivery_environment in ('one_to_one_online')),
  basis text not null check (basis in ('legacy', 'academy')),
  subject_competency text not null default 'not_assessed' check (subject_competency in ('not_assessed', 'legacy', 'passed')),
  teaching_competency text not null default 'not_assessed' check (teaching_competency in ('not_assessed', 'passed')),
  stage text,                                   -- the stage this scope was granted under
  evidence_note text,
  standard_version integer references public.academy_standard_versions(version),
  assessed_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  revoked_at timestamptz,
  revoke_reason text
);
create unique index if not exists tutor_teaching_scopes_live on public.tutor_teaching_scopes
  (tutor_id, subject_key, curriculum, min_grade, max_grade, delivery_environment) where revoked_at is null;
create index if not exists tutor_teaching_scopes_tutor on public.tutor_teaching_scopes (tutor_id) where revoked_at is null;

-- history is written by a trigger and cannot be changed
create or replace function public.academy_stage_log()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.stage = 'established' and not exists (
       select 1 from public.academy_evidence e where e.tutor_id = new.tutor_id and e.evidence_type = 'real_world_observed' and e.rating >= 3) then
    raise exception 'established_needs_observed_real_world_evidence: plans, items, debriefs and simulations cannot award Established' using errcode = '55000';
  end if;
  insert into public.tutor_teaching_stage_history (tutor_id, from_stage, to_stage, reason, standard_version, changed_by)
  values (new.tutor_id, case when tg_op = 'UPDATE' then old.stage end, new.stage, new.basis ->> 'reason', new.standard_version, new.changed_by);
  return new;
end;
$$;
revoke all on function public.academy_stage_log() from public, anon, authenticated;

create or replace function public.academy_append_only()
returns trigger language plpgsql as $$
begin
  raise exception 'append_only: this record cannot be changed or deleted' using errcode = '42501';
end;
$$;
revoke all on function public.academy_append_only() from public, anon, authenticated;
drop trigger if exists academy_history_append_only on public.tutor_teaching_stage_history;
create trigger academy_history_append_only before update or delete on public.tutor_teaching_stage_history
  for each row execute function public.academy_append_only();

-- 4. evidence with a type ---------------------------------------------------------------------------------------------------------------------
create table if not exists public.academy_evidence (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  scope_id uuid references public.tutor_teaching_scopes(id) on delete set null,
  evidence_type text not null check (evidence_type in ('simulation', 'real_world_observed', 'supplementary', 'learning_data')),
  competency text not null check (competency in ('subject_accuracy', 'explanation', 'diagnostic_judgement', 'questioning', 'lesson_design', 'scaffolding',
    'feedback', 'adaptive_teaching', 'assessment_literacy', 'inclusive_communication', 'ethics_safeguarding')),
  rating smallint check (rating between 0 and 4),
  note text not null check (char_length(btrim(note)) >= 10),   -- the reviewer's evidence note
  reviewer_id uuid references public.admin_profiles(id) on delete set null,
  consent_reference text,                                       -- for real-world evidence: how the consent was recorded
  standard_version integer references public.academy_standard_versions(version),
  recorded_at timestamptz not null default now(),
  constraint academy_real_world_has_consent check (evidence_type <> 'real_world_observed' or consent_reference is not null)
);
create index if not exists academy_evidence_tutor on public.academy_evidence (tutor_id, recorded_at desc);
create index if not exists academy_evidence_reviewer on public.academy_evidence (reviewer_id);

drop trigger if exists academy_stage_log on public.tutor_teaching_stage;
create trigger academy_stage_log after insert or update of stage on public.tutor_teaching_stage
  for each row execute function public.academy_stage_log();
-- Established is checked BEFORE the row changes as well, so a refused change leaves nothing behind
create or replace function public.academy_stage_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.stage = 'established' and not exists (
       select 1 from public.academy_evidence e where e.tutor_id = new.tutor_id and e.evidence_type = 'real_world_observed' and e.rating >= 3) then
    raise exception 'established_needs_observed_real_world_evidence: plans, items, debriefs and simulations cannot award Established' using errcode = '55000';
  end if;
  return new;
end;
$$;
revoke all on function public.academy_stage_guard() from public, anon, authenticated;
drop trigger if exists academy_stage_guard on public.tutor_teaching_stage;
create trigger academy_stage_guard before insert or update of stage on public.tutor_teaching_stage
  for each row execute function public.academy_stage_guard();

-- 5. reviewer authorisation: authority is not competence --------------------------------------------------------------------------------------
create table if not exists public.academy_reviewer_authorisations (
  id uuid primary key default gen_random_uuid(),
  admin_id uuid not null references public.admin_profiles(id) on delete cascade,
  reviewer_type text not null check (reviewer_type in ('academic', 'pedagogical', 'safeguarding')),
  subject_key text,                    -- null = not subject-bound (pedagogical or safeguarding reviewers may be general for pedagogy)
  curriculum text,
  min_grade text,
  max_grade text,
  competencies text[] not null default '{}',   -- empty = every competency of the reviewer type
  evidence_note text not null check (char_length(btrim(evidence_note)) >= 10),
  granted_by uuid references public.admin_profiles(id) on delete set null,
  valid_from timestamptz not null default now(),
  valid_to timestamptz,
  benchmark_passed_at timestamptz,     -- scored the benchmark set within one point on every competency, same pass or fail
  revoked_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists academy_reviewer_auth_admin on public.academy_reviewer_authorisations (admin_id) where revoked_at is null;
create index if not exists academy_reviewer_auth_granted_by on public.academy_reviewer_authorisations (granted_by);

-- may THIS admin review THIS item? role alone is never enough, the super administrator's included
create or replace function public.academy_reviewer_covers(p_admin uuid, p_type text, p_subject_key text, p_curriculum text, p_grade text, p_competency text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.academy_reviewer_authorisations a
     where a.admin_id = p_admin and a.reviewer_type = p_type and a.revoked_at is null
       and a.valid_from <= now() and (a.valid_to is null or a.valid_to > now())
       and a.benchmark_passed_at is not null
       and (a.subject_key is null or a.subject_key = p_subject_key)
       and (a.curriculum is null or lower(a.curriculum) = lower(coalesce(p_curriculum, '')))
       and (a.min_grade is null or p_grade is null or public.academy_grade_order(p_grade) between public.academy_grade_order(a.min_grade) and public.academy_grade_order(a.max_grade))
       and (cardinality(a.competencies) = 0 or p_competency is null or p_competency = any (a.competencies)));
$$;
revoke all on function public.academy_reviewer_covers(uuid, text, text, text, text, text) from public, anon, authenticated;
grant execute on function public.academy_reviewer_covers(uuid, text, text, text, text, text) to service_role;

-- 6. the manual provisional review -----------------------------------------------------------------------------------------------------------
create table if not exists public.academy_provisional_reviews (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  checkpoint integer not null check (checkpoint in (3, 6, 10)),       -- lessons completed since becoming provisional
  lessons_counted integer not null check (lessons_counted >= 0),
  decision text not null check (decision in ('confirm', 'extend', 'targeted_training', 'restrict_scope', 'suspend')),
  note text not null check (char_length(btrim(note)) >= 10),
  decided_by uuid references public.admin_profiles(id) on delete set null,
  standard_version integer references public.academy_standard_versions(version),
  decided_at timestamptz not null default now()
);
create index if not exists academy_provisional_reviews_tutor on public.academy_provisional_reviews (tutor_id, decided_at desc);
create index if not exists academy_provisional_reviews_by on public.academy_provisional_reviews (decided_by);

-- 7. a named process for every status (amendment 13) ----------------------------------------------------------------------------------------
create table if not exists public.academy_status_processes (
  stage text primary key check (stage in
    ('not_started', 'in_training', 'foundations_completed', 'competency_assessed', 'provisional', 'established', 'restricted', 'suspended', 'legacy')),
  process text not null,
  owner text not null,
  queue text not null,
  in_place boolean not null default false,       -- set true only when the manual process really works end to end
  in_place_at timestamptz,
  in_place_note text
);
insert into public.academy_status_processes (stage, process, owner, queue) values
  ('not_started', 'Reminder to start Foundations; no teaching permission is given by an account alone', 'super_admin', 'none'),
  ('in_training', 'Progress is visible to the tutor; stalled for 14 days gets one bell reminder', 'super_admin', 'academy overview'),
  ('foundations_completed', 'Tutor books the practical assessment; reviewer queue shows who is waiting', 'pedagogical reviewer', 'assessment bookings'),
  ('competency_assessed', 'An authorised reviewer records the decision against the scope; safeguarding rule is read first and cannot be overridden', 'pedagogical reviewer', 'activation decisions'),
  ('provisional', 'Lesson facts read at 3, 6 and 10 lessons; complaints at once; observed real-world evidence requested; decision: confirm, extend, targeted training, restrict scope or suspend', 'pedagogical reviewer', 'provisional reviews'),
  ('established', 'Only with observed real-world evidence; spot check by a second reviewer', 'super_admin', 'spot checks'),
  ('restricted', 'Scope narrowed or conditions set; reinstatement on new evidence, decided by a reviewer authorised for the scope', 'pedagogical reviewer', 'restrictions'),
  ('suspended', 'Admin decision with reason; the tutor can appeal to a reviewer who took no part', 'super_admin', 'appeals'),
  ('legacy', 'Keeps existing permissions; route to Established is verified historical observed evidence or the Academy assessment', 'pedagogical reviewer', 'legacy evidence')
on conflict (stage) do nothing;

-- 8. the pilot measurement log: fixed words only, no free text --------------------------------------------------------------------------------
create table if not exists public.academy_events (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  tutor_id uuid references public.tutor_profiles(id) on delete set null,
  event text not null check (event in ('academy_opened', 'foundations_started', 'foundations_completed', 'assessment_booked', 'assessment_started',
    'assessment_passed', 'assessment_failed', 'remediation_started', 'readiness_shown', 'tutor_activated', 'first_booking', 'first_paid_lesson', 'abandoned')),
  stage text check (stage is null or stage in ('not_started', 'in_training', 'foundations_completed', 'competency_assessed', 'provisional', 'established', 'restricted', 'suspended', 'legacy')),
  course_code text check (course_code is null or course_code ~ '^[a-z0-9_]{2,30}$'),
  attempt integer check (attempt is null or attempt between 1 and 50),
  standard_version integer
);
create index if not exists academy_events_event_at on public.academy_events (event, at);
create index if not exists academy_events_tutor on public.academy_events (tutor_id);

-- every table: no direct access, functions only
alter table public.tutor_teaching_stage enable row level security;
alter table public.tutor_teaching_stage_history enable row level security;
alter table public.tutor_teaching_scopes enable row level security;
alter table public.academy_evidence enable row level security;
alter table public.academy_reviewer_authorisations enable row level security;
alter table public.academy_provisional_reviews enable row level security;
alter table public.academy_status_processes enable row level security;
alter table public.academy_events enable row level security;
revoke all on public.tutor_teaching_stage, public.tutor_teaching_stage_history, public.tutor_teaching_scopes, public.academy_evidence,
  public.academy_reviewer_authorisations, public.academy_provisional_reviews, public.academy_status_processes, public.academy_events
  from public, anon, authenticated, service_role;

-- 9. the gate is not allowed to go live before everything has a process -------------------------------------------------------------------------
create or replace function public.academy_gate_readiness()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_missing text[] := '{}';
  v_n integer;
begin
  select count(*) into v_n from public.academy_status_processes p where not p.in_place;
  if v_n > 0 then v_missing := v_missing || (v_n || ' status(es) have no working process')::text; end if;
  if not exists (select 1 from public.academy_reviewer_authorisations a where a.reviewer_type = 'pedagogical' and a.revoked_at is null and a.benchmark_passed_at is not null
                   and (a.valid_to is null or a.valid_to > now())) then
    v_missing := v_missing || 'no pedagogical reviewer who passed the benchmark set'::text;
  end if;
  if not exists (select 1 from public.academy_reviewer_authorisations a where a.reviewer_type = 'academic' and a.revoked_at is null and a.benchmark_passed_at is not null
                   and (a.valid_to is null or a.valid_to > now())) then
    v_missing := v_missing || 'no academic reviewer who passed the benchmark set'::text;
  end if;
  if not public.academy_switch('academy_consent_text_approved') then v_missing := v_missing || 'consent text not approved'::text; end if;
  if not public.academy_switch('academy_retention_schedule_approved') then v_missing := v_missing || 'retention schedule not approved'::text; end if;
  if exists (select 1 from public.tutor_subject_competencies c where c.verification_status::text = 'verified'
              and not exists (select 1 from public.tutor_teaching_stage s where s.tutor_id = c.tutor_id)) then
    v_missing := v_missing || 'existing authorised tutors are not yet classified (legacy)'::text;
  end if;
  if public.academy_standard_version() is null then v_missing := v_missing || 'no active standard version'::text; end if;
  return jsonb_build_object('ready', cardinality(v_missing) = 0, 'missing', to_jsonb(v_missing));
end;
$$;
revoke all on function public.academy_gate_readiness() from public, anon;
grant execute on function public.academy_gate_readiness() to authenticated, service_role;

create or replace function public.academy_gate_switch_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.setting_key = 'academy_gate_on' and coalesce((new.setting_value #>> '{}')::boolean, false)
     and not coalesce((public.academy_gate_readiness() ->> 'ready')::boolean, false) then
    raise exception 'academy_gate_not_ready: %', public.academy_gate_readiness() ->> 'missing' using errcode = '55000';
  end if;
  return new;
end;
$$;
revoke all on function public.academy_gate_switch_guard() from public, anon, authenticated;
drop trigger if exists academy_gate_switch_guard on public.system_settings;
create trigger academy_gate_switch_guard before insert or update on public.system_settings
  for each row execute function public.academy_gate_switch_guard();

-- 10. calls ------------------------------------------------------------------------------------------------------------------------------------
create or replace function public.academy_caller_tutor()
returns uuid language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := auth.uid();
begin
  if v_me is null or not exists (select 1 from public.tutor_profiles t where t.id = v_me) then
    raise exception 'not_a_tutor' using errcode = '42501';
  end if;
  return v_me;
end;
$$;
revoke all on function public.academy_caller_tutor() from public, anon, authenticated, service_role;

-- what the tutor sees: nothing exists for them until the Academy is switched on
create or replace function public.my_academy_status()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  v_stage record;
begin
  if not public.academy_switch('academy_enabled') then
    return jsonb_build_object('available', false);
  end if;
  select * into v_stage from public.tutor_teaching_stage s where s.tutor_id = v_me;
  return jsonb_build_object(
    'available', true,
    'stage', coalesce(v_stage.stage, 'not_started'),
    'legacy', coalesce(v_stage.stage = 'legacy', false),
    'scopes', coalesce((select jsonb_agg(jsonb_build_object('subject', c.subject_name, 'curriculum', c.curriculum, 'min_grade', c.min_grade, 'max_grade', c.max_grade,
                 'delivery', c.delivery_environment, 'subject_competency', c.subject_competency, 'teaching_competency', c.teaching_competency) order by c.subject_name)
               from public.tutor_teaching_scopes c where c.tutor_id = v_me and c.revoked_at is null), '[]'::jsonb));
end;
$$;
revoke all on function public.my_academy_status() from public, anon;
grant execute on function public.my_academy_status() to authenticated;

-- one pilot event, from the tutor, fixed words only
create or replace function public.log_my_academy_event(p_event text, p_course text default null, p_attempt integer default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_me uuid := public.academy_caller_tutor();
begin
  if not public.academy_switch('academy_enabled') then return; end if;
  if p_event not in ('academy_opened', 'foundations_started', 'abandoned') then
    raise exception 'event_not_allowed' using errcode = '22023';
  end if;
  insert into public.academy_events (tutor_id, event, stage, course_code, attempt, standard_version)
  values (v_me, p_event, (select s.stage from public.tutor_teaching_stage s where s.tutor_id = v_me), p_course, p_attempt, public.academy_standard_version());
end;
$$;
revoke all on function public.log_my_academy_event(text, text, integer) from public, anon;
grant execute on function public.log_my_academy_event(text, text, integer) to authenticated;

-- administrators --------------------------------------------------------------------------------------------------------------------------
create or replace function public.admin_academy_overview()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'switches', jsonb_build_object('enabled', public.academy_switch('academy_enabled'), 'gate_on', public.academy_switch('academy_gate_on'),
                                   'consent_approved', public.academy_switch('academy_consent_text_approved'),
                                   'retention_approved', public.academy_switch('academy_retention_schedule_approved')),
    'standard_version', public.academy_standard_version(),
    'readiness', public.academy_gate_readiness(),
    'by_stage', coalesce((select jsonb_object_agg(x.stage, x.n) from (select s.stage, count(*) n from public.tutor_teaching_stage s group by s.stage) x), '{}'::jsonb),
    'processes', coalesce((select jsonb_agg(jsonb_build_object('stage', p.stage, 'process', p.process, 'owner', p.owner, 'queue', p.queue, 'in_place', p.in_place) order by p.stage)
                 from public.academy_status_processes p), '[]'::jsonb),
    'events', coalesce((select jsonb_object_agg(e.event, e.n) from (select event, count(*) n from public.academy_events group by event) e), '{}'::jsonb));
end;
$$;
revoke all on function public.admin_academy_overview() from public, anon;
grant execute on function public.admin_academy_overview() to authenticated;

-- READS ONLY: who would become legacy, and by which permission path. Totals, never names.
create or replace function public.admin_academy_legacy_dry_run()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'tutors_total', (select count(*) from public.tutor_profiles),
    'would_be_legacy', (select count(distinct c.tutor_id) from public.tutor_subject_competencies c where c.verification_status::text = 'verified'
                          and not exists (select 1 from public.tutor_teaching_stage s where s.tutor_id = c.tutor_id)),
    'would_be_not_started', (select count(*) from public.tutor_profiles t where not exists (select 1 from public.tutor_subject_competencies c where c.tutor_id = t.id and c.verification_status::text = 'verified')
                              and not exists (select 1 from public.tutor_teaching_stage s where s.tutor_id = t.id)),
    'already_classified', (select count(*) from public.tutor_teaching_stage),
    'scopes_that_would_be_created', (select count(*) from public.tutor_subject_competencies c where c.verification_status::text = 'verified'
                          and not exists (select 1 from public.tutor_teaching_stage s where s.tutor_id = c.tutor_id)),
    'by_permission_path', coalesce((select jsonb_object_agg(coalesce(x.route, 'unrecorded'), x.n) from (
        select to_jsonb(c) ->> 'approval_route' as route, count(*) n from public.tutor_subject_competencies c
         where c.verification_status::text = 'verified' and not exists (select 1 from public.tutor_teaching_stage s where s.tutor_id = c.tutor_id) group by 1) x), '{}'::jsonb),
    'note', 'Nothing was written. admin_academy_apply_legacy() writes: legacy keeps exactly today''s subjects and grades, claims no Academy competence, and is never shown as Established.');
end;
$$;
revoke all on function public.admin_academy_legacy_dry_run() from public, anon;
grant execute on function public.admin_academy_legacy_dry_run() to authenticated;

-- WRITES (super administrator, on the CEO's yes, after the dry run). Idempotent. Gives no one anything new.
create or replace function public.admin_academy_apply_legacy()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_ver integer := public.academy_standard_version();
  v_legacy integer := 0;
  v_none integer := 0;
  v_scopes integer := 0;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  insert into public.tutor_teaching_stage (tutor_id, stage, basis, standard_version, changed_by)
  select c.tutor_id, 'legacy',
         jsonb_build_object('reason', 'Authorised under the former recruitment system; Academy competence not assessed',
                            'paths', coalesce(jsonb_agg(distinct coalesce(to_jsonb(c) ->> 'approval_route', 'unrecorded')), '[]'::jsonb)),
         v_ver, auth.uid()
    from public.tutor_subject_competencies c
   where c.verification_status::text = 'verified' and not exists (select 1 from public.tutor_teaching_stage s where s.tutor_id = c.tutor_id)
   group by c.tutor_id;
  get diagnostics v_legacy = row_count;
  insert into public.tutor_teaching_stage (tutor_id, stage, basis, standard_version, changed_by)
  select t.id, 'not_started', jsonb_build_object('reason', 'No authorised subject before the Academy; an account alone gives no teaching permission'), v_ver, auth.uid()
    from public.tutor_profiles t where not exists (select 1 from public.tutor_teaching_stage s where s.tutor_id = t.id);
  get diagnostics v_none = row_count;
  insert into public.tutor_teaching_scopes (tutor_id, subject_key, subject_name, curriculum, min_grade, max_grade, basis, subject_competency, teaching_competency, stage,
                                            evidence_note, standard_version)
  select c.tutor_id, lower(regexp_replace(btrim(c.subject_name), '\s+', ' ', 'g')), c.subject_name, c.curriculum::text, c.min_grade_level, c.max_grade_level,
         'legacy', 'legacy', 'not_assessed', 'legacy', 'Verified before the Academy', v_ver
    from public.tutor_subject_competencies c join public.tutor_teaching_stage s on s.tutor_id = c.tutor_id and s.stage = 'legacy'
   where c.verification_status::text = 'verified'
  on conflict do nothing;
  get diagnostics v_scopes = row_count;
  return jsonb_build_object('legacy', v_legacy, 'not_started', v_none, 'scopes', v_scopes);
end;
$$;
revoke all on function public.admin_academy_apply_legacy() from public, anon;
grant execute on function public.admin_academy_apply_legacy() to authenticated;

create or replace function public.admin_academy_authorise_reviewer(p_admin uuid, p_type text, p_subject_key text, p_curriculum text, p_min_grade text, p_max_grade text,
                                                                   p_competencies text[], p_evidence text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  insert into public.academy_reviewer_authorisations (admin_id, reviewer_type, subject_key, curriculum, min_grade, max_grade, competencies, evidence_note, granted_by)
  values (p_admin, p_type, nullif(btrim(p_subject_key), ''), nullif(btrim(p_curriculum), ''), nullif(btrim(p_min_grade), ''), nullif(btrim(p_max_grade), ''),
          coalesce(p_competencies, '{}'), p_evidence, auth.uid())
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.admin_academy_authorise_reviewer(uuid, text, text, text, text, text, text[], text) from public, anon;
grant execute on function public.admin_academy_authorise_reviewer(uuid, text, text, text, text, text, text[], text) to authenticated;

-- a reviewer cannot record their own benchmark pass; another super administrator does, after checking the scores
create or replace function public.admin_academy_record_benchmark_pass(p_authorisation uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_admin uuid;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  select admin_id into v_admin from public.academy_reviewer_authorisations where id = p_authorisation and revoked_at is null;
  if v_admin is null then raise exception 'authorisation_not_found' using errcode = '22023'; end if;
  if v_admin = auth.uid() then raise exception 'not_your_own_benchmark' using errcode = '42501'; end if;
  update public.academy_reviewer_authorisations set benchmark_passed_at = now() where id = p_authorisation;
end;
$$;
revoke all on function public.admin_academy_record_benchmark_pass(uuid) from public, anon;
grant execute on function public.admin_academy_record_benchmark_pass(uuid) to authenticated;

create or replace function public.admin_academy_mark_process_in_place(p_stage text, p_note text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_note, ''))) < 10 then raise exception 'invalid_field: say how the process was checked' using errcode = '22023'; end if;
  update public.academy_status_processes set in_place = true, in_place_at = now(), in_place_note = btrim(p_note) where stage = p_stage;
  if not found then raise exception 'stage_not_found' using errcode = '22023'; end if;
end;
$$;
revoke all on function public.admin_academy_mark_process_in_place(text, text) from public, anon;
grant execute on function public.admin_academy_mark_process_in_place(text, text) to authenticated;
