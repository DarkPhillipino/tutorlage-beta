-- TUTORLAGE ACADEMY phase 1B: the Foundations course engine (PM decision D11 to D14 as amended 15 Dec 2026; CEO: "begin development of the entire course structure").
-- Switched OFF: everything here answers "not available" until academy_enabled is true, and a course is never shown until a super administrator approves a version.
-- Six Foundations courses (f01 to f06), each a VERSION (DRAFT, APPROVED, RETIRED). A version has units, TWO equivalent item forms (A and B), a third
-- form D (delayed review, 3 items) and form R (readiness check after a fail), a remediation card for every objective, and a flag for whether a tutor may
-- test out of it. Answers never leave the server; wrong answers come back with their reason. Help used is recorded for every answer ("independent" for
-- a quiz: there are no hints in it). A failed attempt names the weak objectives; the tutor sees only the cards for those objectives, shows readiness on
-- fresh items, and then gets the OTHER equivalent form: no waiting period, no repeating the whole course (amendment 9). Operational limit: attempts a day.
-- A course is DONE only when the knowledge check is passed AND the practical task has been scored 3 or more by a reviewer (phase 1C writes that part:
-- practical_passed_at); for f06 also the existing safeguarding course (safeguarding_course_done) which is read, never copied.
-- A quiz score is LEARNING DATA. It is never written to academy_evidence, so it can never be read as evidence of teaching mastery (amendment 11).
-- The CONTENT is loaded by admin_academy_load_course(payload) from the PM's files; the answers are NOT in this public repository.
-- Additive. UNDO: drop the functions and the eight tables below and delete the three academy_standard_values rows added at the end.

-- 1. versions, units, items, remediation ---------------------------------------------------------------------------------------------------
create table if not exists public.academy_course_versions (
  course_code text not null check (course_code ~ '^[a-z0-9_]{2,30}$'),
  version integer not null check (version > 0),
  title text not null,
  status text not null default 'DRAFT' check (status in ('DRAFT', 'APPROVED', 'RETIRED')),
  minutes integer not null check (minutes between 5 and 600),
  pass_pct integer not null default 80 check (pass_pct between 50 and 100),
  can_test_out boolean not null default true,              -- false for the compulsory safeguarding course (f06)
  requires_safeguarding boolean not null default false,    -- f06: also needs safeguarding_course_done
  approved_by_name text,
  approved_by uuid references public.admin_profiles(id) on delete set null,
  approval_reference text,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  primary key (course_code, version),
  constraint academy_course_approved_complete check (status <> 'APPROVED' or (approved_by_name is not null and approval_reference is not null and published_at is not null)),
  constraint academy_course_f06_compulsory check (course_code <> 'f06' or (can_test_out = false and requires_safeguarding = true))
);
create unique index if not exists academy_course_one_approved on public.academy_course_versions (course_code) where status = 'APPROVED';

create table if not exists public.academy_course_units (
  id uuid primary key default gen_random_uuid(),
  course_code text not null,
  version integer not null,
  sequence integer not null check (sequence > 0),
  title text not null,
  content text not null,
  minutes integer not null check (minutes between 1 and 120),
  required boolean not null default true,
  foreign key (course_code, version) references public.academy_course_versions(course_code, version) on delete restrict,
  unique (course_code, version, sequence)
);

create table if not exists public.academy_course_items (
  id uuid primary key default gen_random_uuid(),
  course_code text not null,
  version integer not null,
  code text not null,
  form text not null check (form in ('A', 'B', 'D', 'R')),   -- A and B equivalent knowledge forms; D delayed review; R readiness after a fail
  objective text not null check (objective ~ '^o[0-9]{1,2}$'),
  competency text not null check (competency in ('subject_accuracy', 'explanation', 'diagnostic_judgement', 'questioning', 'lesson_design', 'scaffolding',
    'feedback', 'adaptive_teaching', 'assessment_literacy', 'inclusive_communication', 'ethics_safeguarding')),
  critical boolean not null default false,
  question text not null,
  options text[] not null check (cardinality(options) between 2 and 6),    -- the FIRST option is the correct one; shuffled per attempt
  explanation text not null,
  active boolean not null default true,
  foreign key (course_code, version) references public.academy_course_versions(course_code, version) on delete restrict,
  unique (course_code, version, code)
);
create index if not exists academy_course_items_form on public.academy_course_items (course_code, version, form) where active;

create table if not exists public.academy_course_remediation (
  id uuid primary key default gen_random_uuid(),
  course_code text not null,
  version integer not null,
  objective text not null check (objective ~ '^o[0-9]{1,2}$'),
  title text not null,
  content text not null,
  foreign key (course_code, version) references public.academy_course_versions(course_code, version) on delete restrict,
  unique (course_code, version, objective)
);

-- what was approved cannot be edited afterwards: a change is a new version
create or replace function public.academy_course_content_guard()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_code text := case when tg_op = 'DELETE' then old.course_code else new.course_code end;
  v_version integer := case when tg_op = 'DELETE' then old.version else new.version end;
begin
  if exists (select 1 from public.academy_course_versions v where v.course_code = v_code and v.version = v_version and v.status <> 'DRAFT') then
    raise exception 'course_locked: an approved course version cannot be changed; make a new version' using errcode = '42501';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;
revoke all on function public.academy_course_content_guard() from public, anon, authenticated;
drop trigger if exists academy_course_units_guard on public.academy_course_units;
create trigger academy_course_units_guard before insert or update or delete on public.academy_course_units
  for each row execute function public.academy_course_content_guard();
drop trigger if exists academy_course_items_guard on public.academy_course_items;
create trigger academy_course_items_guard before insert or update or delete on public.academy_course_items
  for each row execute function public.academy_course_content_guard();
drop trigger if exists academy_course_remediation_guard on public.academy_course_remediation;
create trigger academy_course_remediation_guard before insert or update or delete on public.academy_course_remediation
  for each row execute function public.academy_course_content_guard();

-- 2. the tutor's side: progress, attempts, completions, delayed reviews ------------------------------------------------------------------------
create table if not exists public.academy_course_progress (
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  unit_id uuid not null references public.academy_course_units(id) on delete cascade,
  completed_at timestamptz not null default now(),
  primary key (tutor_id, unit_id)
);

create table if not exists public.academy_course_attempts (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  course_code text not null,
  version integer not null,
  route text not null check (route in ('course', 'test_out', 'readiness', 'review')),
  form text not null check (form in ('A', 'B', 'D', 'R')),
  items jsonb not null,                              -- [{"q": item id, "order": [which option (1-based) sits at each shown position]}]
  created_at timestamptz not null default now(),
  submitted_at timestamptz,
  score integer,
  total integer,
  critical_passed boolean,
  passed boolean,
  failed_objectives text[] not null default '{}',
  answers jsonb,                                     -- [{"q", "right", "help": independent|hinted|prompted|modelled|unavailable}]
  readiness_passed_at timestamptz,                   -- set on a FAILED attempt when the tutor has shown readiness on fresh items
  foreign key (course_code, version) references public.academy_course_versions(course_code, version) on delete restrict
);
create unique index if not exists academy_attempt_one_open on public.academy_course_attempts (tutor_id, course_code) where submitted_at is null;
create index if not exists academy_attempts_tutor on public.academy_course_attempts (tutor_id, course_code, created_at desc);

create table if not exists public.academy_course_completions (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  course_code text not null,
  version integer not null,
  attempt_id uuid not null unique references public.academy_course_attempts(id) on delete cascade,
  route text not null check (route in ('course', 'test_out')),
  knowledge_passed_at timestamptz not null default now(),
  practical_passed_at timestamptz,                   -- written by the reviewer's scoring (phase 1C): the task was scored 3 or more
  practical_note text,
  foreign key (course_code, version) references public.academy_course_versions(course_code, version) on delete restrict,
  unique (tutor_id, course_code, version)
);

create table if not exists public.academy_delayed_reviews (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  course_code text not null,
  version integer not null,
  completion_id uuid not null references public.academy_course_completions(id) on delete cascade,
  due_day integer not null check (due_day between 1 and 365),
  due_at timestamptz not null,
  attempt_id uuid references public.academy_course_attempts(id) on delete set null,
  done_at timestamptz,
  score integer,
  total integer,
  unique (completion_id, due_day)
);
create index if not exists academy_reviews_due on public.academy_delayed_reviews (tutor_id, due_at) where done_at is null;

alter table public.academy_course_versions enable row level security;
alter table public.academy_course_units enable row level security;
alter table public.academy_course_items enable row level security;
alter table public.academy_course_remediation enable row level security;
alter table public.academy_course_progress enable row level security;
alter table public.academy_course_attempts enable row level security;
alter table public.academy_course_completions enable row level security;
alter table public.academy_delayed_reviews enable row level security;
revoke all on public.academy_course_versions, public.academy_course_units, public.academy_course_items, public.academy_course_remediation,
  public.academy_course_progress, public.academy_course_attempts, public.academy_course_completions, public.academy_delayed_reviews
  from public, anon, authenticated, service_role;

-- 3. settings in the versioned standard ----------------------------------------------------------------------------------------------------
insert into public.academy_standard_values (version, key, value, note) values
  (1, 'foundations_courses', '["f01","f02","f03","f04","f05","f06"]', 'courses a tutor must complete for the stage foundations_completed'),
  (1, 'knowledge_attempts_per_day', '6', 'operational limit only: knowledge attempts per course per tutor per day; the educational gate is remediation then readiness'),
  (1, 'delayed_review_days', '[2,7,30]', 'days after a pass when parallel items arrive; a miss adds a reminder card, never removes a pass')
on conflict do nothing;

-- 4. internal helpers (no browser can call these) ------------------------------------------------------------------------------------------
create or replace function public.academy_log(p_tutor uuid, p_event text, p_course text, p_attempt integer default null)
returns void language sql security definer set search_path = public as $$
  insert into public.academy_events (tutor_id, event, stage, course_code, attempt, standard_version)
  values (p_tutor, p_event, (select s.stage from public.tutor_teaching_stage s where s.tutor_id = p_tutor), p_course, p_attempt, public.academy_standard_version());
$$;
revoke all on function public.academy_log(uuid, text, text, integer) from public, anon, authenticated, service_role;

-- the first thing a tutor does in the Academy moves them from not_started to in_training (a legacy tutor stays legacy)
create or replace function public.academy_touch_started(p_tutor uuid, p_course text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.academy_events e where e.tutor_id = p_tutor and e.event = 'foundations_started') then
    perform public.academy_log(p_tutor, 'foundations_started', p_course);
  end if;
  insert into public.tutor_teaching_stage (tutor_id, stage, basis, standard_version, changed_by)
  values (p_tutor, 'in_training', jsonb_build_object('reason', 'started Foundations'), public.academy_standard_version(), p_tutor)
  on conflict (tutor_id) do update
    set stage = 'in_training', basis = excluded.basis, standard_version = excluded.standard_version, changed_at = now(), changed_by = p_tutor
    where public.tutor_teaching_stage.stage = 'not_started';
end;
$$;
revoke all on function public.academy_touch_started(uuid, text) from public, anon, authenticated, service_role;

create or replace function public.academy_pick_items(p_code text, p_version integer, p_forms text[], p_limit integer, p_objectives text[] default null)
returns jsonb language sql security definer set search_path = public as $$
  select jsonb_agg(jsonb_build_object('q', p.id,
           'order', (select jsonb_agg(g order by random()) from generate_series(1, cardinality(p.options)) g)) order by random())
    from (select q.id, q.options from public.academy_course_items q
           where q.course_code = p_code and q.version = p_version and q.active and q.form = any(p_forms)
             and (p_objectives is null or q.objective = any(p_objectives))
           order by q.critical desc, random() limit p_limit) p;
$$;
revoke all on function public.academy_pick_items(text, integer, text[], integer, text[]) from public, anon, authenticated, service_role;

-- the questions of an attempt as the browser may see them: no correct answer, no critical flag, no objective
create or replace function public.academy_attempt_questions(p_attempt uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_agg(jsonb_build_object('n', i.ord, 'question', q.question,
           'options', (select jsonb_agg(q.options[(o.value)::int] order by o.ord) from jsonb_array_elements_text(i.value -> 'order') with ordinality o(value, ord)))
         order by i.ord)
    from public.academy_course_attempts a
    cross join lateral jsonb_array_elements(a.items) with ordinality i(value, ord)
    join public.academy_course_items q on q.id = (i.value ->> 'q')::uuid
   where a.id = p_attempt;
$$;
revoke all on function public.academy_attempt_questions(uuid) from public, anon, authenticated, service_role;

-- the done test for one course: knowledge passed AND practical scored 3 or more (and, for f06, the safeguarding course): read, never copied
create or replace function public.academy_course_done(p_tutor uuid, p_code text)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare
  v_ver public.academy_course_versions;
  v_ok boolean := false;
begin
  select * into v_ver from public.academy_course_versions v where v.course_code = p_code and v.status = 'APPROVED';
  if v_ver.course_code is null then return false; end if;
  select exists (select 1 from public.academy_course_completions c
                  where c.tutor_id = p_tutor and c.course_code = p_code and c.version = v_ver.version and c.practical_passed_at is not null) into v_ok;
  if v_ok and v_ver.requires_safeguarding then
    if to_regprocedure('public.safeguarding_course_done(uuid)') is null then return false; end if;
    execute 'select public.safeguarding_course_done($1)' into v_ok using p_tutor;
  end if;
  return coalesce(v_ok, false);
end;
$$;
revoke all on function public.academy_course_done(uuid, text) from public, anon, authenticated, service_role;

create or replace function public.academy_foundations_done(p_tutor uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select not exists (select 1 from jsonb_array_elements_text(public.academy_standard_value('foundations_courses')) c(code)
                      where not public.academy_course_done(p_tutor, c.code));
$$;
revoke all on function public.academy_foundations_done(uuid) from public, anon, authenticated, service_role;

-- called by the practical scoring (phase 1C) and by the tests: moves in_training to foundations_completed once everything is done
create or replace function public.academy_refresh_foundations(p_tutor uuid)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if not public.academy_foundations_done(p_tutor) then return false; end if;
  update public.tutor_teaching_stage set stage = 'foundations_completed', basis = jsonb_build_object('reason', 'Foundations completed'),
         standard_version = public.academy_standard_version(), changed_at = now()
   where tutor_id = p_tutor and stage in ('not_started', 'in_training');
  if found then
    perform public.academy_log(p_tutor, 'foundations_completed', null);
  end if;
  return true;
end;
$$;
revoke all on function public.academy_refresh_foundations(uuid) from public, anon, authenticated, service_role;

-- score a set of answers; returns the whole result. p_answers: for each question in the shown order, the 0-based position of the chosen option.
create or replace function public.academy_score_items(p_items jsonb, p_answers integer[])
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_item record;
  v_total integer := jsonb_array_length(p_items);
  v_score integer := 0;
  v_critical boolean := true;
  v_right boolean;
  v_wrong jsonb := '[]'::jsonb;
  v_ans jsonb := '[]'::jsonb;
  v_failed text[] := '{}';
begin
  if p_answers is null or cardinality(p_answers) <> v_total or array_position(p_answers, null) is not null then
    raise exception 'answer_every_question' using errcode = '22023';
  end if;
  for v_item in
    select i.ord, i.value, q.question, q.explanation, q.critical, q.objective
      from jsonb_array_elements(p_items) with ordinality i(value, ord)
      join public.academy_course_items q on q.id = (i.value ->> 'q')::uuid
     order by i.ord
  loop
    v_right := coalesce((v_item.value -> 'order' ->> p_answers[v_item.ord]) = '1', false);   -- option 1 is the correct one
    v_ans := v_ans || jsonb_build_object('q', v_item.value ->> 'q', 'right', v_right, 'help', 'independent');
    if v_right then
      v_score := v_score + 1;
    else
      if v_item.critical then v_critical := false; end if;
      if not (v_item.objective = any(v_failed)) then v_failed := v_failed || v_item.objective; end if;
      v_wrong := v_wrong || jsonb_build_object('n', v_item.ord, 'question', v_item.question, 'explanation', v_item.explanation,
                                               'critical', v_item.critical, 'objective', v_item.objective);
    end if;
  end loop;
  return jsonb_build_object('score', v_score, 'total', v_total, 'critical_passed', v_critical, 'wrong', v_wrong, 'failed', to_jsonb(v_failed), 'answers', v_ans);
end;
$$;
revoke all on function public.academy_score_items(jsonb, integer[]) from public, anon, authenticated, service_role;

-- 5. the tutor's calls ----------------------------------------------------------------------------------------------------------------------
create or replace function public.my_academy_courses()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
begin
  if not public.academy_switch('academy_enabled') then
    return jsonb_build_object('available', false);
  end if;
  return jsonb_build_object(
    'available', true,
    'foundations_done', public.academy_foundations_done(v_me),
    'courses', coalesce((select jsonb_agg(jsonb_build_object(
        'code', v.course_code, 'version', v.version, 'title', v.title, 'minutes', v.minutes, 'can_test_out', v.can_test_out,
        'units_total', (select count(*) from public.academy_course_units u where u.course_code = v.course_code and u.version = v.version and u.required),
        'units_done', (select count(*) from public.academy_course_units u join public.academy_course_progress p on p.unit_id = u.id and p.tutor_id = v_me
                        where u.course_code = v.course_code and u.version = v.version and u.required),
        'knowledge_passed', exists (select 1 from public.academy_course_completions c where c.tutor_id = v_me and c.course_code = v.course_code and c.version = v.version),
        'practical_passed', exists (select 1 from public.academy_course_completions c where c.tutor_id = v_me and c.course_code = v.course_code and c.version = v.version
                                      and c.practical_passed_at is not null),
        'done', public.academy_course_done(v_me, v.course_code),
        'reviews_due', (select count(*) from public.academy_delayed_reviews r where r.tutor_id = v_me and r.course_code = v.course_code
                          and r.done_at is null and r.due_at <= now()))
        order by v.course_code)
      from public.academy_course_versions v where v.status = 'APPROVED'), '[]'::jsonb));
end;
$$;
revoke all on function public.my_academy_courses() from public, anon;
grant execute on function public.my_academy_courses() to authenticated;

create or replace function public.my_academy_course(p_code text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  v_ver public.academy_course_versions;
  v_last public.academy_course_attempts;
  v_done public.academy_course_completions;
  v_needs_ready boolean;
begin
  if not public.academy_switch('academy_enabled') then
    return jsonb_build_object('available', false);
  end if;
  select * into v_ver from public.academy_course_versions v where v.course_code = p_code and v.status = 'APPROVED';
  if v_ver.course_code is null then
    return jsonb_build_object('available', false);
  end if;
  select * into v_done from public.academy_course_completions c where c.tutor_id = v_me and c.course_code = p_code and c.version = v_ver.version;
  select * into v_last from public.academy_course_attempts a
   where a.tutor_id = v_me and a.course_code = p_code and a.version = v_ver.version and a.route in ('course', 'test_out') and a.submitted_at is not null
   order by a.submitted_at desc limit 1;
  v_needs_ready := v_last.id is not null and not v_last.passed and v_last.readiness_passed_at is null;
  return jsonb_build_object(
    'available', true, 'code', v_ver.course_code, 'version', v_ver.version, 'title', v_ver.title, 'minutes', v_ver.minutes, 'can_test_out', v_ver.can_test_out,
    'pass_pct', v_ver.pass_pct, 'requires_safeguarding', v_ver.requires_safeguarding,
    'units', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'sequence', u.sequence, 'title', u.title, 'minutes', u.minutes, 'required', u.required,
                 'content', u.content, 'completed', exists (select 1 from public.academy_course_progress p where p.tutor_id = v_me and p.unit_id = u.id)) order by u.sequence)
               from public.academy_course_units u where u.course_code = v_ver.course_code and u.version = v_ver.version), '[]'::jsonb),
    'knowledge_passed', v_done.id is not null,
    'practical_passed', coalesce(v_done.practical_passed_at is not null, false),
    'done', public.academy_course_done(v_me, p_code),
    'last_attempt', case when v_last.id is null then null else jsonb_build_object('passed', v_last.passed, 'score', v_last.score, 'total', v_last.total,
                 'critical_passed', v_last.critical_passed, 'route', v_last.route, 'submitted_at', v_last.submitted_at, 'failed_objectives', to_jsonb(v_last.failed_objectives)) end,
    'needs_readiness', coalesce(v_needs_ready, false),
    'remediation', case when v_last.id is not null and not v_last.passed then
        coalesce((select jsonb_agg(jsonb_build_object('objective', r.objective, 'title', r.title, 'content', r.content) order by r.objective)
                    from public.academy_course_remediation r where r.course_code = v_ver.course_code and r.version = v_ver.version
                     and r.objective = any(v_last.failed_objectives)), '[]'::jsonb)
        else '[]'::jsonb end,
    'reviews_due', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'day', r.due_day, 'due_at', r.due_at) order by r.due_at)
                    from public.academy_delayed_reviews r where r.tutor_id = v_me and r.course_code = p_code and r.done_at is null and r.due_at <= now()), '[]'::jsonb));
end;
$$;
revoke all on function public.my_academy_course(text) from public, anon;
grant execute on function public.my_academy_course(text) to authenticated;

create or replace function public.complete_my_academy_unit(p_unit uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  v_code text;
begin
  if not public.academy_switch('academy_enabled') then
    raise exception 'academy_not_available' using errcode = '55000';
  end if;
  select u.course_code into v_code from public.academy_course_units u
    join public.academy_course_versions v on v.course_code = u.course_code and v.version = u.version and v.status = 'APPROVED'
   where u.id = p_unit;
  if v_code is null then
    raise exception 'unit_not_found' using errcode = '22023';
  end if;
  perform public.academy_touch_started(v_me, v_code);
  insert into public.academy_course_progress (tutor_id, unit_id) values (v_me, p_unit) on conflict do nothing;
end;
$$;
revoke all on function public.complete_my_academy_unit(uuid) from public, anon;
grant execute on function public.complete_my_academy_unit(uuid) to authenticated;

-- p_route 'course' (units finished first) or 'test_out' (Courses f01 to f05 only: anyone with the competence may skip the units)
create or replace function public.start_my_academy_assessment(p_code text, p_route text default 'course')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  v_ver public.academy_course_versions;
  v_last public.academy_course_attempts;
  v_attempt uuid;
  v_form text;
  v_items jsonb;
begin
  if not public.academy_switch('academy_enabled') then
    raise exception 'academy_not_available' using errcode = '55000';
  end if;
  if p_route not in ('course', 'test_out') then
    raise exception 'invalid_field: route' using errcode = '22023';
  end if;
  select * into v_ver from public.academy_course_versions v where v.course_code = p_code and v.status = 'APPROVED';
  if v_ver.course_code is null then
    raise exception 'course_not_available' using errcode = '55000';
  end if;
  if p_route = 'test_out' and not v_ver.can_test_out then
    raise exception 'test_out_not_allowed: this course is compulsory' using errcode = '55000';
  end if;
  perform pg_advisory_xact_lock(hashtext('academy-attempt:' || v_me::text || p_code));
  if exists (select 1 from public.academy_course_completions c where c.tutor_id = v_me and c.course_code = p_code and c.version = v_ver.version) then
    raise exception 'already_passed' using errcode = '55000';
  end if;
  if p_route = 'course' and exists (select 1 from public.academy_course_units u where u.course_code = p_code and u.version = v_ver.version and u.required
       and not exists (select 1 from public.academy_course_progress p where p.tutor_id = v_me and p.unit_id = u.id)) then
    raise exception 'units_not_finished' using errcode = '55000';
  end if;
  select a.id into v_attempt from public.academy_course_attempts a where a.tutor_id = v_me and a.course_code = p_code and a.submitted_at is null;
  if v_attempt is not null and not exists (select 1 from public.academy_course_attempts a where a.id = v_attempt and a.route in ('course', 'test_out')) then
    raise exception 'finish_open_attempt: finish the readiness check or review that is open' using errcode = '55000';
  end if;
  if v_attempt is null then
    select * into v_last from public.academy_course_attempts a
     where a.tutor_id = v_me and a.course_code = p_code and a.version = v_ver.version and a.route in ('course', 'test_out') and a.submitted_at is not null
     order by a.submitted_at desc limit 1;
    -- a fail is followed by remediation and readiness, not by a wait
    if v_last.id is not null and not v_last.passed and v_last.readiness_passed_at is null then
      raise exception 'readiness_first: do the cards for the weak objectives, then the readiness check' using errcode = '55000';
    end if;
    if (select count(*) from public.academy_course_attempts a where a.tutor_id = v_me and a.course_code = p_code and a.route in ('course', 'test_out')
          and a.created_at > now() - interval '24 hours') >= (public.academy_standard_value('knowledge_attempts_per_day') #>> '{}')::int then
      raise exception 'daily_limit' using errcode = '55000';
    end if;
    perform public.academy_touch_started(v_me, p_code);
    -- always the equivalent form the tutor did not just see
    v_form := case when v_last.form = 'A' then 'B' else 'A' end;
    v_items := public.academy_pick_items(p_code, v_ver.version, array[v_form], 100);
    if v_items is null or jsonb_array_length(v_items) < 10 then
      raise exception 'course_not_available' using errcode = '55000';
    end if;
    insert into public.academy_course_attempts (tutor_id, course_code, version, route, form, items) values (v_me, p_code, v_ver.version, p_route, v_form, v_items)
    returning id into v_attempt;
  end if;
  return jsonb_build_object('attempt_id', v_attempt, 'questions', public.academy_attempt_questions(v_attempt));
end;
$$;
revoke all on function public.start_my_academy_assessment(text, text) from public, anon;
grant execute on function public.start_my_academy_assessment(text, text) to authenticated;

-- readiness: 3 fresh items on the weak objectives only
create or replace function public.start_my_academy_readiness(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  v_ver public.academy_course_versions;
  v_last public.academy_course_attempts;
  v_attempt uuid;
  v_items jsonb;
begin
  if not public.academy_switch('academy_enabled') then
    raise exception 'academy_not_available' using errcode = '55000';
  end if;
  select * into v_ver from public.academy_course_versions v where v.course_code = p_code and v.status = 'APPROVED';
  if v_ver.course_code is null then
    raise exception 'course_not_available' using errcode = '55000';
  end if;
  perform pg_advisory_xact_lock(hashtext('academy-attempt:' || v_me::text || p_code));
  select * into v_last from public.academy_course_attempts a
   where a.tutor_id = v_me and a.course_code = p_code and a.version = v_ver.version and a.route in ('course', 'test_out') and a.submitted_at is not null
   order by a.submitted_at desc limit 1;
  if v_last.id is null or v_last.passed or v_last.readiness_passed_at is not null then
    raise exception 'no_readiness_needed' using errcode = '55000';
  end if;
  select a.id into v_attempt from public.academy_course_attempts a where a.tutor_id = v_me and a.course_code = p_code and a.submitted_at is null;
  if v_attempt is not null then
    raise exception 'finish_open_attempt: an attempt is already open' using errcode = '55000';
  end if;
  if v_attempt is null then
    v_items := public.academy_pick_items(p_code, v_ver.version, array['R'], 3, v_last.failed_objectives);
    if v_items is null or jsonb_array_length(v_items) < 2 then
      raise exception 'readiness_not_available' using errcode = '55000';
    end if;
    insert into public.academy_course_attempts (tutor_id, course_code, version, route, form, items) values (v_me, p_code, v_ver.version, 'readiness', 'R', v_items)
    returning id into v_attempt;
  end if;
  return jsonb_build_object('attempt_id', v_attempt, 'questions', public.academy_attempt_questions(v_attempt));
end;
$$;
revoke all on function public.start_my_academy_readiness(text) from public, anon;
grant execute on function public.start_my_academy_readiness(text) to authenticated;

-- a delayed review: three parallel items, learning data only; a miss never removes a pass
create or replace function public.start_my_academy_review(p_review uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  r public.academy_delayed_reviews;
  v_attempt uuid;
  v_items jsonb;
begin
  if not public.academy_switch('academy_enabled') then
    raise exception 'academy_not_available' using errcode = '55000';
  end if;
  select * into r from public.academy_delayed_reviews x where x.id = p_review and x.tutor_id = v_me and x.done_at is null and x.due_at <= now();
  if r.id is null then
    raise exception 'review_not_due' using errcode = '55000';
  end if;
  perform pg_advisory_xact_lock(hashtext('academy-attempt:' || v_me::text || r.course_code));
  select a.id into v_attempt from public.academy_course_attempts a where a.tutor_id = v_me and a.course_code = r.course_code and a.submitted_at is null;
  if v_attempt is not null and v_attempt is distinct from r.attempt_id then
    raise exception 'finish_open_attempt: an attempt is already open' using errcode = '55000';
  end if;
  if v_attempt is null then
    v_items := public.academy_pick_items(r.course_code, r.version, array['D'], 3);
    if v_items is null then
      raise exception 'review_not_available' using errcode = '55000';
    end if;
    insert into public.academy_course_attempts (tutor_id, course_code, version, route, form, items) values (v_me, r.course_code, r.version, 'review', 'D', v_items)
    returning id into v_attempt;
    update public.academy_delayed_reviews set attempt_id = v_attempt where id = r.id;
  end if;
  return jsonb_build_object('attempt_id', v_attempt, 'questions', public.academy_attempt_questions(v_attempt));
end;
$$;
revoke all on function public.start_my_academy_review(uuid) from public, anon;
grant execute on function public.start_my_academy_review(uuid) to authenticated;

-- one submit for all four routes
create or replace function public.submit_my_academy_assessment(p_attempt uuid, p_answers integer[])
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  a public.academy_course_attempts;
  v_ver public.academy_course_versions;
  v_res jsonb;
  v_score integer;
  v_total integer;
  v_critical boolean;
  v_passed boolean;
  v_failed text[];
  v_completion uuid;
  v_day integer;
  v_n integer;
begin
  select * into a from public.academy_course_attempts x where x.id = p_attempt and x.tutor_id = v_me for update;
  if a.id is null then
    raise exception 'attempt_not_found' using errcode = '22023';
  end if;
  if a.submitted_at is not null then
    raise exception 'attempt_already_submitted' using errcode = '55000';
  end if;
  select * into v_ver from public.academy_course_versions v where v.course_code = a.course_code and v.version = a.version;
  if v_ver.status <> 'APPROVED' then
    raise exception 'course_not_available' using errcode = '55000';
  end if;
  v_res := public.academy_score_items(a.items, p_answers);
  v_score := (v_res ->> 'score')::int;
  v_total := (v_res ->> 'total')::int;
  v_critical := (v_res ->> 'critical_passed')::boolean;
  select coalesce(array_agg(x), '{}') into v_failed from jsonb_array_elements_text(v_res -> 'failed') x;

  if a.route in ('course', 'test_out') then
    v_passed := v_score * 100 >= v_ver.pass_pct * v_total and v_critical;
  elsif a.route = 'readiness' then
    v_passed := v_score * 3 >= v_total * 2;            -- two of three on the weak objectives
    v_critical := true;
  else
    v_passed := true;                                  -- a delayed review never fails anyone: it is learning data
  end if;

  update public.academy_course_attempts set submitted_at = now(), score = v_score, total = v_total, critical_passed = v_critical, passed = v_passed,
         failed_objectives = v_failed, answers = v_res -> 'answers' where id = a.id;

  if a.route in ('course', 'test_out') then
    select count(*) + 1 into v_n from public.academy_course_attempts x where x.tutor_id = v_me and x.course_code = a.course_code and x.route in ('course', 'test_out')
       and x.submitted_at is not null and x.id <> a.id;
    if v_passed then
      insert into public.academy_course_completions (tutor_id, course_code, version, attempt_id, route) values (v_me, a.course_code, a.version, a.id, a.route)
      returning id into v_completion;
      for v_day in select (d)::int from jsonb_array_elements_text(public.academy_standard_value('delayed_review_days')) d loop
        insert into public.academy_delayed_reviews (tutor_id, course_code, version, completion_id, due_day, due_at)
        values (v_me, a.course_code, a.version, v_completion, v_day, now() + make_interval(days => v_day)) on conflict do nothing;
      end loop;
    else
      perform public.academy_log(v_me, 'remediation_started', a.course_code, v_n);
    end if;
  elsif a.route = 'readiness' then
    if v_passed then
      update public.academy_course_attempts set readiness_passed_at = now()
       where id = (select x.id from public.academy_course_attempts x where x.tutor_id = v_me and x.course_code = a.course_code and x.route in ('course', 'test_out')
                      and x.submitted_at is not null and not x.passed order by x.submitted_at desc limit 1);
      perform public.academy_log(v_me, 'readiness_shown', a.course_code);
    end if;
  else
    update public.academy_delayed_reviews set done_at = now(), score = v_score, total = v_total where attempt_id = a.id;
  end if;

  return jsonb_build_object('route', a.route, 'passed', v_passed, 'score', v_score, 'total', v_total, 'pass_pct', v_ver.pass_pct,
                            'critical_passed', v_critical, 'wrong', v_res -> 'wrong', 'failed_objectives', to_jsonb(v_failed),
                            'practical_next', a.route in ('course', 'test_out') and v_passed);
end;
$$;
revoke all on function public.submit_my_academy_assessment(uuid, integer[]) from public, anon;
grant execute on function public.submit_my_academy_assessment(uuid, integer[]) to authenticated;

-- 6. administrators --------------------------------------------------------------------------------------------------------------------------
-- Load a DRAFT version from the PM's files. The payload carries the answers, so this is how content reaches the database without entering the repository.
-- items[].options: the FIRST option is the correct one. Replaces a draft of the same version; refuses anything already approved.
create or replace function public.admin_academy_load_course(p_payload jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_code text := p_payload ->> 'course_code';
  v_version integer := (p_payload ->> 'version')::int;
  v_status text;
  x jsonb;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if v_code is null or v_version is null then
    raise exception 'invalid_field: course_code and version' using errcode = '22023';
  end if;
  select v.status into v_status from public.academy_course_versions v where v.course_code = v_code and v.version = v_version;
  if v_status is not null and v_status <> 'DRAFT' then
    raise exception 'course_locked: only a draft can be replaced; make a new version' using errcode = '55000';
  end if;
  if v_status is null then
    insert into public.academy_course_versions (course_code, version, title, minutes, pass_pct, can_test_out, requires_safeguarding)
    values (v_code, v_version, p_payload ->> 'title', (p_payload ->> 'minutes')::int, coalesce((p_payload ->> 'pass_pct')::int, 80),
            coalesce((p_payload ->> 'can_test_out')::boolean, true), coalesce((p_payload ->> 'requires_safeguarding')::boolean, false));
  else
    delete from public.academy_course_items where course_code = v_code and version = v_version;
    delete from public.academy_course_units where course_code = v_code and version = v_version;
    delete from public.academy_course_remediation where course_code = v_code and version = v_version;
    update public.academy_course_versions set title = p_payload ->> 'title', minutes = (p_payload ->> 'minutes')::int,
           pass_pct = coalesce((p_payload ->> 'pass_pct')::int, 80), can_test_out = coalesce((p_payload ->> 'can_test_out')::boolean, true),
           requires_safeguarding = coalesce((p_payload ->> 'requires_safeguarding')::boolean, false)
     where course_code = v_code and version = v_version;
  end if;
  for x in select * from jsonb_array_elements(coalesce(p_payload -> 'units', '[]'::jsonb)) loop
    insert into public.academy_course_units (course_code, version, sequence, title, content, minutes, required)
    values (v_code, v_version, (x ->> 'sequence')::int, x ->> 'title', x ->> 'content', (x ->> 'minutes')::int, coalesce((x ->> 'required')::boolean, true));
  end loop;
  for x in select * from jsonb_array_elements(coalesce(p_payload -> 'items', '[]'::jsonb)) loop
    insert into public.academy_course_items (course_code, version, code, form, objective, competency, critical, question, options, explanation)
    values (v_code, v_version, x ->> 'code', x ->> 'form', x ->> 'objective', x ->> 'competency', coalesce((x ->> 'critical')::boolean, false), x ->> 'question',
            array(select jsonb_array_elements_text(x -> 'options')), x ->> 'explanation');
  end loop;
  for x in select * from jsonb_array_elements(coalesce(p_payload -> 'remediation', '[]'::jsonb)) loop
    insert into public.academy_course_remediation (course_code, version, objective, title, content)
    values (v_code, v_version, x ->> 'objective', x ->> 'title', x ->> 'content');
  end loop;
  return jsonb_build_object('course_code', v_code, 'version', v_version, 'status', 'DRAFT',
    'units', (select count(*) from public.academy_course_units u where u.course_code = v_code and u.version = v_version),
    'items', (select count(*) from public.academy_course_items i where i.course_code = v_code and i.version = v_version),
    'remediation', (select count(*) from public.academy_course_remediation r where r.course_code = v_code and r.version = v_version));
end;
$$;
revoke all on function public.admin_academy_load_course(jsonb) from public, anon;
grant execute on function public.admin_academy_load_course(jsonb) to authenticated;

-- the checks an approval needs, in words, so the admin screen can show what is missing
create or replace function public.academy_course_problems(p_code text, p_version integer)
returns text[] language plpgsql stable security definer set search_path = public as $$
declare
  v_out text[] := '{}';
  v_pass_objs text[];
  v_form text;
  v_n integer;
  v_a record;
begin
  if not exists (select 1 from public.academy_course_units u where u.course_code = p_code and u.version = p_version) then
    v_out := array_append(v_out, 'no units');
  end if;
  foreach v_form in array array['A', 'B'] loop
    select count(*) into v_n from public.academy_course_items i where i.course_code = p_code and i.version = p_version and i.form = v_form and i.active;
    if v_n < 10 then v_out := v_out || format('form %s has %s items, needs at least 10', v_form, v_n); end if;
    if not exists (select 1 from public.academy_course_items i where i.course_code = p_code and i.version = p_version and i.form = v_form and i.active and i.critical) then
      v_out := v_out || format('form %s has no critical item', v_form);
    end if;
  end loop;
  -- the two forms must match objective by objective, and in critical items (equivalence of design, not of difficulty)
  for v_a in
    select coalesce(a.objective, b.objective) as objective, coalesce(a.n, 0) as na, coalesce(b.n, 0) as nb, coalesce(a.c, 0) as ca, coalesce(b.c, 0) as cb
      from (select objective, count(*) n, count(*) filter (where critical) c from public.academy_course_items where course_code = p_code and version = p_version and form = 'A' and active group by objective) a
      full join (select objective, count(*) n, count(*) filter (where critical) c from public.academy_course_items where course_code = p_code and version = p_version and form = 'B' and active group by objective) b
        on a.objective = b.objective
     where coalesce(a.n, 0) <> coalesce(b.n, 0) or coalesce(a.c, 0) <> coalesce(b.c, 0)
  loop
    v_out := v_out || format('forms not equivalent on %s (A has %s items/%s critical, B has %s/%s)', v_a.objective, v_a.na, v_a.ca, v_a.nb, v_a.cb);
  end loop;
  select count(*) into v_n from public.academy_course_items i where i.course_code = p_code and i.version = p_version and i.form = 'D' and i.active;
  if v_n < 3 then v_out := v_out || format('delayed review form D has %s items, needs at least 3', v_n); end if;
  select coalesce(array_agg(distinct i.objective), '{}') into v_pass_objs from public.academy_course_items i
   where i.course_code = p_code and i.version = p_version and i.form in ('A', 'B') and i.active;
  for v_a in select o as objective from unnest(v_pass_objs) o
              where not exists (select 1 from public.academy_course_remediation r where r.course_code = p_code and r.version = p_version and r.objective = o)
  loop
    v_out := v_out || format('no remediation card for %s', v_a.objective);
  end loop;
  -- readiness after a fail draws 3 fresh items on the weak objectives: every objective needs at least 2 of its own, or a failed tutor would be stuck
  for v_a in select o as objective from unnest(v_pass_objs) o
              where (select count(*) from public.academy_course_items i where i.course_code = p_code and i.version = p_version and i.form = 'R' and i.active and i.objective = o) < 2
  loop
    v_out := v_out || format('readiness form R needs at least 2 items for %s', v_a.objective);
  end loop;
  return v_out;
end;
$$;
revoke all on function public.academy_course_problems(text, integer) from public, anon, authenticated, service_role;

create or replace function public.admin_academy_courses()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('code', v.course_code, 'version', v.version, 'title', v.title, 'status', v.status, 'minutes', v.minutes,
      'can_test_out', v.can_test_out, 'approved_by_name', v.approved_by_name, 'published_at', v.published_at,
      'units', (select count(*) from public.academy_course_units u where u.course_code = v.course_code and u.version = v.version),
      'items', (select count(*) from public.academy_course_items i where i.course_code = v.course_code and i.version = v.version),
      'problems', case when v.status = 'DRAFT' then to_jsonb(public.academy_course_problems(v.course_code, v.version)) else '[]'::jsonb end)
      order by v.course_code, v.version desc) from public.academy_course_versions v), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_academy_courses() from public, anon;
grant execute on function public.admin_academy_courses() to authenticated;

-- the reviewer's view: the whole version with the correct answers
create or replace function public.admin_academy_course(p_code text, p_version integer default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_ver public.academy_course_versions;
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  select * into v_ver from public.academy_course_versions v
   where v.course_code = p_code and v.version = coalesce(p_version, (select max(x.version) from public.academy_course_versions x where x.course_code = p_code));
  if v_ver.course_code is null then
    return null;
  end if;
  return jsonb_build_object(
    'code', v_ver.course_code, 'version', v_ver.version, 'title', v_ver.title, 'status', v_ver.status, 'minutes', v_ver.minutes, 'pass_pct', v_ver.pass_pct,
    'can_test_out', v_ver.can_test_out, 'approved_by_name', v_ver.approved_by_name, 'approval_reference', v_ver.approval_reference, 'published_at', v_ver.published_at,
    'problems', to_jsonb(public.academy_course_problems(v_ver.course_code, v_ver.version)),
    'units', coalesce((select jsonb_agg(jsonb_build_object('sequence', u.sequence, 'title', u.title, 'minutes', u.minutes, 'content', u.content) order by u.sequence)
                from public.academy_course_units u where u.course_code = v_ver.course_code and u.version = v_ver.version), '[]'::jsonb),
    'items', coalesce((select jsonb_agg(jsonb_build_object('code', i.code, 'form', i.form, 'objective', i.objective, 'competency', i.competency, 'critical', i.critical,
                'question', i.question, 'options', i.options, 'explanation', i.explanation, 'active', i.active) order by i.form, i.code)
                from public.academy_course_items i where i.course_code = v_ver.course_code and i.version = v_ver.version), '[]'::jsonb),
    'remediation', coalesce((select jsonb_agg(jsonb_build_object('objective', r.objective, 'title', r.title, 'content', r.content) order by r.objective)
                from public.academy_course_remediation r where r.course_code = v_ver.course_code and r.version = v_ver.version), '[]'::jsonb));
end;
$$;
revoke all on function public.admin_academy_course(text, integer) from public, anon;
grant execute on function public.admin_academy_course(text, integer) to authenticated;

-- "I have reviewed this content and it may be shown to tutors." Super admin only; the reviewer's name and a reference are recorded.
create or replace function public.admin_academy_approve_course(p_code text, p_version integer, p_reviewer_name text, p_reference text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_ver public.academy_course_versions;
  v_problems text[];
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_reviewer_name, ''))) < 3 or char_length(btrim(coalesce(p_reference, ''))) < 3 then
    raise exception 'invalid_field: give the reviewer''s name and how the review was done' using errcode = '22023';
  end if;
  select * into v_ver from public.academy_course_versions v where v.course_code = p_code and v.version = p_version for update;
  if v_ver.course_code is null or v_ver.status <> 'DRAFT' then
    raise exception 'only a draft version can be approved' using errcode = '55000';
  end if;
  v_problems := public.academy_course_problems(p_code, p_version);
  if cardinality(v_problems) > 0 then
    raise exception 'course_incomplete: %', array_to_string(v_problems, '; ') using errcode = '55000';
  end if;
  update public.academy_course_versions set status = 'RETIRED' where course_code = p_code and status = 'APPROVED';
  update public.academy_course_versions
     set status = 'APPROVED', approved_by_name = btrim(p_reviewer_name), approval_reference = btrim(p_reference), approved_by = auth.uid(), published_at = now()
   where course_code = p_code and version = p_version;
end;
$$;
revoke all on function public.admin_academy_approve_course(text, integer, text, text) from public, anon;
grant execute on function public.admin_academy_approve_course(text, integer, text, text) to authenticated;

-- measurement (amendment 12): how the course behaves, counts only. Small numbers stay small; this is not proof that a course makes anyone teach better.
create or replace function public.admin_academy_course_stats(p_code text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'course', p_code,
    'tutors_started', (select count(distinct a.tutor_id) from public.academy_course_attempts a where a.course_code = p_code and a.route in ('course', 'test_out')),
    'tutors_passed_knowledge', (select count(distinct c.tutor_id) from public.academy_course_completions c where c.course_code = p_code),
    'tutors_done', (select count(distinct c.tutor_id) from public.academy_course_completions c where c.course_code = p_code and c.practical_passed_at is not null),
    'tested_out', (select count(*) from public.academy_course_completions c where c.course_code = p_code and c.route = 'test_out'),
    'first_attempt_passed', (select count(*) from (select distinct on (a.tutor_id) a.passed from public.academy_course_attempts a
                              where a.course_code = p_code and a.route in ('course', 'test_out') and a.submitted_at is not null order by a.tutor_id, a.submitted_at) f where f.passed),
    'attempts_submitted', (select count(*) from public.academy_course_attempts a where a.course_code = p_code and a.route in ('course', 'test_out') and a.submitted_at is not null),
    'weakest_objectives', coalesce((select jsonb_object_agg(o.objective, o.n) from (select u as objective, count(*) n from public.academy_course_attempts a,
                              unnest(a.failed_objectives) u where a.course_code = p_code and a.route in ('course', 'test_out') group by u) o), '{}'::jsonb),
    'reviews_done', (select count(*) from public.academy_delayed_reviews r where r.course_code = p_code and r.done_at is not null),
    'reviews_pending', (select count(*) from public.academy_delayed_reviews r where r.course_code = p_code and r.done_at is null));
end;
$$;
revoke all on function public.admin_academy_course_stats(text) from public, anon;
grant execute on function public.admin_academy_course_stats(text) to authenticated;
