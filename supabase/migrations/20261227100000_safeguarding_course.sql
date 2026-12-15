-- SAFEGUARDING PHASE 5a (CEO source s48 to s60; PM decision D10; CEO 15 Dec 2026: "build it, I review the content"): the mandatory course.
-- A course VERSION is DRAFT until a super admin records who reviewed it; only an APPROVED version is ever shown to a tutor. Answers never leave the
-- server: the browser gets the questions with the options shuffled and sends back positions; scoring happens here. Each attempt holds EVERY critical
-- question plus others drawn at random up to the version's total (20); passing needs the pass mark (16) AND every critical question right; attempts
-- are unlimited; wrong answers come back with their explanation. Progress is kept on the server, so it resumes on any device.
-- The content is loaded by 20261227100100_safeguarding_course_items_seed.sql (kept out of the public repository because it holds the answers).
-- The course does NOT by itself gate teaching: that is policy training_requirements.course_gate_live, which stays false until a later, approved policy
-- version. safeguarding_capabilities_for is replaced so that, when the gate is live, a tutor with a current completion can still reach state D.
-- Additive. UNDO: drop the functions and the six tables below; restore safeguarding_capabilities_for from 20261225160000.

create table if not exists public.safeguarding_course_versions (
  version integer primary key check (version > 0),
  title text not null,
  status text not null default 'DRAFT' check (status in ('DRAFT', 'APPROVED', 'RETIRED')),
  questions_per_attempt integer not null default 20 check (questions_per_attempt between 1 and 100),
  pass_mark integer not null default 16 check (pass_mark between 1 and 100),
  renewal_months integer not null default 12 check (renewal_months between 1 and 120),
  approved_by_name text,
  approved_by uuid references public.admin_profiles(id) on delete set null,
  approval_reference text,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  constraint safeguarding_course_approved_complete check (status <> 'APPROVED' or (approved_by_name is not null and approval_reference is not null and published_at is not null)),
  constraint safeguarding_course_pass_fits check (pass_mark <= questions_per_attempt)
);
-- only one version is shown at a time
create unique index if not exists safeguarding_course_one_approved on public.safeguarding_course_versions ((status)) where status = 'APPROVED';

create table if not exists public.safeguarding_course_modules (
  id uuid primary key default gen_random_uuid(),
  course_version integer not null references public.safeguarding_course_versions(version) on delete restrict,
  sequence integer not null check (sequence > 0),
  title text not null,
  content text not null,
  estimated_minutes integer not null check (estimated_minutes between 1 and 120),
  required boolean not null default true,
  unique (course_version, sequence)
);

create table if not exists public.safeguarding_assessment_questions (
  id uuid primary key default gen_random_uuid(),
  course_version integer not null references public.safeguarding_course_versions(version) on delete restrict,
  module_sequence integer not null,
  code text not null,
  question text not null,
  options text[] not null check (cardinality(options) between 2 and 6),   -- the FIRST option is the correct one; shuffled per attempt
  explanation text not null,
  critical boolean not null default false,
  active boolean not null default true,
  unique (course_version, code)
);

create table if not exists public.tutor_course_progress (
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  module_id uuid not null references public.safeguarding_course_modules(id) on delete cascade,
  completed_at timestamptz not null default now(),
  primary key (tutor_id, module_id)
);

create table if not exists public.safeguarding_assessment_attempts (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  course_version integer not null references public.safeguarding_course_versions(version) on delete restrict,
  -- [{"q": question id, "order": [which option (1-based) sits at each shown position]}]
  items jsonb not null,
  created_at timestamptz not null default now(),
  submitted_at timestamptz,
  score integer,
  critical_passed boolean,
  passed boolean
);
create unique index if not exists safeguarding_attempt_one_open on public.safeguarding_assessment_attempts (tutor_id, course_version) where submitted_at is null;

create table if not exists public.safeguarding_course_completions (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  course_version integer not null references public.safeguarding_course_versions(version) on delete restrict,
  attempt_id uuid not null unique references public.safeguarding_assessment_attempts(id) on delete cascade,
  completed_at timestamptz not null default now(),
  renewal_due_at timestamptz not null
);
create index if not exists safeguarding_course_completions_tutor on public.safeguarding_course_completions (tutor_id, course_version, completed_at desc);

-- No browser reads or writes these tables: everything goes through the functions below.
alter table public.safeguarding_course_versions enable row level security;
alter table public.safeguarding_course_modules enable row level security;
alter table public.safeguarding_assessment_questions enable row level security;
alter table public.tutor_course_progress enable row level security;
alter table public.safeguarding_assessment_attempts enable row level security;
alter table public.safeguarding_course_completions enable row level security;
revoke all on public.safeguarding_course_versions, public.safeguarding_course_modules, public.safeguarding_assessment_questions,
  public.tutor_course_progress, public.safeguarding_assessment_attempts, public.safeguarding_course_completions from public, anon, authenticated, service_role;

-- What was approved cannot be edited afterwards: a change is a new version.
create or replace function public.safeguarding_course_content_guard()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_version integer := case when tg_op = 'DELETE' then old.course_version else new.course_version end;
begin
  if exists (select 1 from public.safeguarding_course_versions v where v.version = v_version and v.status <> 'DRAFT') then
    raise exception 'course_locked: an approved course version cannot be changed; make a new version' using errcode = '42501';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$$;
revoke all on function public.safeguarding_course_content_guard() from public, anon, authenticated;
drop trigger if exists safeguarding_course_modules_guard on public.safeguarding_course_modules;
create trigger safeguarding_course_modules_guard before insert or update or delete on public.safeguarding_course_modules
  for each row execute function public.safeguarding_course_content_guard();
drop trigger if exists safeguarding_assessment_questions_guard on public.safeguarding_assessment_questions;
create trigger safeguarding_assessment_questions_guard before insert or update or delete on public.safeguarding_assessment_questions
  for each row execute function public.safeguarding_course_content_guard();

create or replace function public.safeguarding_course_live()
returns integer language sql stable security definer set search_path = public as $$
  select v.version from public.safeguarding_course_versions v where v.status = 'APPROVED';
$$;
revoke all on function public.safeguarding_course_live() from public, anon, authenticated, service_role;

-- A tutor's training is current: a completion of the live version whose renewal date has not passed.
create or replace function public.safeguarding_course_done(p_tutor uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.safeguarding_course_completions c
                  where c.tutor_id = p_tutor and c.course_version = public.safeguarding_course_live() and c.renewal_due_at > now());
$$;
revoke all on function public.safeguarding_course_done(uuid) from public, anon, authenticated, service_role;

create or replace function public.safeguarding_course_caller()
returns uuid language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null or not exists (select 1 from public.tutor_profiles t where t.id = v_me) then
    raise exception 'not_a_tutor' using errcode = '42501';
  end if;
  if public.account_is_closed(v_me) then
    raise exception 'account_closed' using errcode = '42501';
  end if;
  return v_me;
end;
$$;
revoke all on function public.safeguarding_course_caller() from public, anon, authenticated, service_role;

create or replace function public.my_safeguarding_course()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := public.safeguarding_course_caller();
  v_ver public.safeguarding_course_versions;
  v_done public.safeguarding_course_completions;
  v_last public.safeguarding_assessment_attempts;
begin
  select * into v_ver from public.safeguarding_course_versions where status = 'APPROVED';
  if v_ver.version is null then
    return jsonb_build_object('available', false);
  end if;
  select * into v_done from public.safeguarding_course_completions c
   where c.tutor_id = v_me and c.course_version = v_ver.version order by c.completed_at desc limit 1;
  select * into v_last from public.safeguarding_assessment_attempts a
   where a.tutor_id = v_me and a.course_version = v_ver.version and a.submitted_at is not null order by a.submitted_at desc limit 1;
  return jsonb_build_object(
    'available', true,
    'version', v_ver.version,
    'title', v_ver.title,
    'questions_per_attempt', v_ver.questions_per_attempt,
    'pass_mark', v_ver.pass_mark,
    'modules', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'sequence', m.sequence, 'title', m.title, 'minutes', m.estimated_minutes,
                  'required', m.required, 'content', m.content,
                  'completed', exists (select 1 from public.tutor_course_progress p where p.tutor_id = v_me and p.module_id = m.id)) order by m.sequence)
                from public.safeguarding_course_modules m where m.course_version = v_ver.version), '[]'::jsonb),
    'completion', case when v_done.id is null then null else jsonb_build_object('completed_at', v_done.completed_at, 'renewal_due_at', v_done.renewal_due_at,
                  'current', v_done.renewal_due_at > now(),
                  'score', (select a.score from public.safeguarding_assessment_attempts a where a.id = v_done.attempt_id),
                  'total', (select jsonb_array_length(a.items) from public.safeguarding_assessment_attempts a where a.id = v_done.attempt_id)) end,
    'last_attempt', case when v_last.id is null then null else jsonb_build_object('passed', v_last.passed, 'score', v_last.score,
                  'total', jsonb_array_length(v_last.items), 'submitted_at', v_last.submitted_at) end);
end;
$$;
revoke all on function public.my_safeguarding_course() from public, anon;
grant execute on function public.my_safeguarding_course() to authenticated;

create or replace function public.complete_my_course_module(p_module uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.safeguarding_course_caller();
begin
  if not exists (select 1 from public.safeguarding_course_modules m where m.id = p_module and m.course_version = public.safeguarding_course_live()) then
    raise exception 'module_not_found' using errcode = '22023';
  end if;
  insert into public.tutor_course_progress (tutor_id, module_id) values (v_me, p_module) on conflict do nothing;
end;
$$;
revoke all on function public.complete_my_course_module(uuid) from public, anon;
grant execute on function public.complete_my_course_module(uuid) to authenticated;

-- The questions of an attempt as the browser may see them: no correct answer, no critical flag.
create or replace function public.safeguarding_attempt_questions(p_attempt uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_agg(jsonb_build_object('n', i.ord, 'question', q.question,
           'options', (select jsonb_agg(q.options[(o.value)::int] order by o.ord) from jsonb_array_elements_text(i.value -> 'order') with ordinality o(value, ord)))
         order by i.ord)
    from public.safeguarding_assessment_attempts a
    cross join lateral jsonb_array_elements(a.items) with ordinality i(value, ord)
    join public.safeguarding_assessment_questions q on q.id = (i.value ->> 'q')::uuid
   where a.id = p_attempt;
$$;
revoke all on function public.safeguarding_attempt_questions(uuid) from public, anon, authenticated, service_role;

create or replace function public.start_my_course_assessment()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.safeguarding_course_caller();
  v_ver public.safeguarding_course_versions;
  v_attempt uuid;
  v_items jsonb;
begin
  select * into v_ver from public.safeguarding_course_versions where status = 'APPROVED';
  if v_ver.version is null then
    raise exception 'course_not_available' using errcode = '55000';
  end if;
  if exists (select 1 from public.safeguarding_course_modules m where m.course_version = v_ver.version and m.required
              and not exists (select 1 from public.tutor_course_progress p where p.tutor_id = v_me and p.module_id = m.id)) then
    raise exception 'modules_not_finished' using errcode = '55000';
  end if;
  perform pg_advisory_xact_lock(hashtext('safeguarding-attempt:' || v_me::text));
  select a.id into v_attempt from public.safeguarding_assessment_attempts a
   where a.tutor_id = v_me and a.course_version = v_ver.version and a.submitted_at is null;
  if v_attempt is null then
    with picked as (
      -- every critical question, then others at random up to the total
      select q.id, q.options from public.safeguarding_assessment_questions q
       where q.course_version = v_ver.version and q.active
       order by q.critical desc, random()
       limit greatest(v_ver.questions_per_attempt,
                      (select count(*) from public.safeguarding_assessment_questions c where c.course_version = v_ver.version and c.active and c.critical))
    )
    select jsonb_agg(jsonb_build_object('q', p.id,
             'order', (select jsonb_agg(g order by random()) from generate_series(1, cardinality(p.options)) g)) order by random())
      into v_items from picked p;
    if v_items is null or jsonb_array_length(v_items) < v_ver.questions_per_attempt then
      raise exception 'course_not_available' using errcode = '55000';
    end if;
    insert into public.safeguarding_assessment_attempts (tutor_id, course_version, items) values (v_me, v_ver.version, v_items) returning id into v_attempt;
  end if;
  return jsonb_build_object('attempt_id', v_attempt, 'questions', public.safeguarding_attempt_questions(v_attempt));
end;
$$;
revoke all on function public.start_my_course_assessment() from public, anon;
grant execute on function public.start_my_course_assessment() to authenticated;

-- p_answers: for each question in the shown order, the 0-based position of the chosen option.
create or replace function public.submit_my_course_assessment(p_attempt uuid, p_answers integer[])
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.safeguarding_course_caller();
  a public.safeguarding_assessment_attempts;
  v_ver public.safeguarding_course_versions;
  v_item record;
  v_total integer;
  v_score integer := 0;
  v_critical boolean := true;
  v_right boolean;
  v_wrong jsonb := '[]'::jsonb;
  v_passed boolean;
begin
  select * into a from public.safeguarding_assessment_attempts x where x.id = p_attempt and x.tutor_id = v_me for update;
  if a.id is null then
    raise exception 'attempt_not_found' using errcode = '22023';
  end if;
  if a.submitted_at is not null then
    raise exception 'attempt_already_submitted' using errcode = '55000';
  end if;
  select * into v_ver from public.safeguarding_course_versions where version = a.course_version;
  if v_ver.status <> 'APPROVED' then
    raise exception 'course_not_available' using errcode = '55000';
  end if;
  v_total := jsonb_array_length(a.items);
  if p_answers is null or cardinality(p_answers) <> v_total or array_position(p_answers, null) is not null then
    raise exception 'answer_every_question' using errcode = '22023';
  end if;
  for v_item in
    select i.ord, i.value, q.question, q.explanation, q.critical
      from jsonb_array_elements(a.items) with ordinality i(value, ord)
      join public.safeguarding_assessment_questions q on q.id = (i.value ->> 'q')::uuid
     order by i.ord
  loop
    -- option 1 is the correct one
    v_right := coalesce((v_item.value -> 'order' ->> p_answers[v_item.ord]) = '1', false);
    if v_right then
      v_score := v_score + 1;
    else
      if v_item.critical then v_critical := false; end if;
      v_wrong := v_wrong || jsonb_build_object('n', v_item.ord, 'question', v_item.question, 'explanation', v_item.explanation, 'critical', v_item.critical);
    end if;
  end loop;
  v_passed := v_score >= v_ver.pass_mark and v_critical;
  update public.safeguarding_assessment_attempts set submitted_at = now(), score = v_score, critical_passed = v_critical, passed = v_passed where id = a.id;
  if v_passed then
    insert into public.safeguarding_course_completions (tutor_id, course_version, attempt_id, renewal_due_at)
    values (v_me, a.course_version, a.id, now() + make_interval(months => v_ver.renewal_months));
  end if;
  return jsonb_build_object('passed', v_passed, 'score', v_score, 'total', v_total, 'pass_mark', v_ver.pass_mark,
                            'critical_passed', v_critical, 'wrong', v_wrong);
end;
$$;
revoke all on function public.submit_my_course_assessment(uuid, integer[]) from public, anon;
grant execute on function public.submit_my_course_assessment(uuid, integer[]) to authenticated;

-- The reviewer's view: the whole version with the correct answers.
create or replace function public.admin_safeguarding_course(p_version integer default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_ver public.safeguarding_course_versions;
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  select * into v_ver from public.safeguarding_course_versions v
   where v.version = coalesce(p_version, (select max(x.version) from public.safeguarding_course_versions x));
  if v_ver.version is null then
    return null;
  end if;
  return jsonb_build_object(
    'version', v_ver.version, 'title', v_ver.title, 'status', v_ver.status, 'questions_per_attempt', v_ver.questions_per_attempt,
    'pass_mark', v_ver.pass_mark, 'renewal_months', v_ver.renewal_months, 'approved_by_name', v_ver.approved_by_name,
    'approval_reference', v_ver.approval_reference, 'published_at', v_ver.published_at,
    'modules', coalesce((select jsonb_agg(jsonb_build_object('sequence', m.sequence, 'title', m.title, 'minutes', m.estimated_minutes, 'content', m.content) order by m.sequence)
                  from public.safeguarding_course_modules m where m.course_version = v_ver.version), '[]'::jsonb),
    'questions', coalesce((select jsonb_agg(jsonb_build_object('code', q.code, 'module', q.module_sequence, 'question', q.question, 'options', q.options,
                  'explanation', q.explanation, 'critical', q.critical, 'active', q.active) order by q.critical desc, q.module_sequence, q.code)
                  from public.safeguarding_assessment_questions q where q.course_version = v_ver.version), '[]'::jsonb),
    'completions', (select count(distinct c.tutor_id) from public.safeguarding_course_completions c where c.course_version = v_ver.version));
end;
$$;
revoke all on function public.admin_safeguarding_course(integer) from public, anon;
grant execute on function public.admin_safeguarding_course(integer) to authenticated;

-- "I have reviewed this content and it may be shown to tutors." Super admin only; the reviewer's name and a reference are recorded.
create or replace function public.admin_approve_safeguarding_course(p_version integer, p_reviewer_name text, p_reference text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_ver public.safeguarding_course_versions;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_reviewer_name, ''))) < 3 or char_length(btrim(coalesce(p_reference, ''))) < 3 then
    raise exception 'invalid_field: give the reviewer''s name and how the review was done' using errcode = '22023';
  end if;
  select * into v_ver from public.safeguarding_course_versions where version = p_version for update;
  if v_ver.version is null or v_ver.status <> 'DRAFT' then
    raise exception 'only a draft version can be approved' using errcode = '55000';
  end if;
  if (select count(*) from public.safeguarding_course_modules m where m.course_version = p_version) = 0
     or (select count(*) from public.safeguarding_assessment_questions q where q.course_version = p_version and q.active) < 30 then
    raise exception 'the version needs its modules and at least 30 questions' using errcode = '55000';
  end if;
  update public.safeguarding_course_versions set status = 'RETIRED' where status = 'APPROVED';
  update public.safeguarding_course_versions
     set status = 'APPROVED', approved_by_name = btrim(p_reviewer_name), approval_reference = btrim(p_reference), approved_by = auth.uid(), published_at = now()
   where version = p_version;
end;
$$;
revoke all on function public.admin_approve_safeguarding_course(integer, text, text) from public, anon;
grant execute on function public.admin_approve_safeguarding_course(integer, text, text) to authenticated;

-- With the course gate live, "all required checks verified" still needs the training. Patched on the live text, checked.
do $patch$
declare
  v_def text := replace(pg_get_functiondef('public.safeguarding_capabilities_for(uuid)'::regprocedure), E'\r\n', E'\n');
  v_old constant text := 'and v_all_required and not v_training_live then ''D''';
  v_new constant text := 'and v_all_required and (not v_training_live or public.safeguarding_course_done(p_tutor)) then ''D''';
begin
  if position('safeguarding_course_done' in v_def) > 0 then return; end if;
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'safeguarding_capabilities_for: expected the state D condition once, nothing changed';
  end if;
  execute replace(v_def, v_old, v_new);
end
$patch$;
