-- TUTORLAGE ACADEMY: the small fixes release (PM line 217, 15 to 18 Dec 2026). Switched OFF like everything else here: every tutor function still answers
-- "not available" until academy_enabled is true. Additive, and it replaces the PM's functions only where the text below says so.
--   1. a paid offer now gates the course screens and the start functions (enrolment_needed); with no offer, or a free offer, nothing changes for anyone;
--   2. table limits raised so the eight Adaptive Teaching courses load faithfully (a unit up to 1200 minutes, a course up to 6000), and two new columns
--      on a course version hold the misconception probes and the reflection prompt;
--   3. `required` on my_academy_courses (the Foundations list is required, an Adaptive Teaching course never is);
--   4. an open attempt on a RETIRED version can be finished or abandoned and the course restarted on the current version, never stuck;
--   5. a newly approved version never resets an earlier completion: it stays valid (course screen, the Foundations check, the Tier 4 gate) unless the CEO
--      records that a later version supersedes it. That is a recorded decision (who, when, why), never automatic.
-- Functions REPLACED whole: my_academy_courses, my_academy_course, academy_course_done, admin_academy_load_course.
-- Functions PATCHED in place (exact text, one place each; the migration stops if the text is not found): complete_my_academy_unit, start_my_academy_assessment,
-- start_my_academy_readiness, submit_my_academy_assessment, admin_academy_course, academy_tier_gate_calc.
-- UNDO: drop the new functions, the supersession table and the two columns; restore the replaced and patched functions from migrations 20261228110000 and
-- 20261228120000; put the two minutes checks back to 5..600 and 1..120.

-- 0. a temporary patch helper (dropped at the end): replaces exact pieces of a function's text, stops if a piece is not found the expected number of times
create or replace function public.academy_patch_function_text(p_sig regprocedure, p_marker text, p_old text[], p_new text[], p_count integer[])
returns void language plpgsql set search_path = public as $$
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

-- 1. limits and the two new columns -----------------------------------------------------------------------------------------------------------------
do $$
declare c record;
begin
  for c in select conrelid::regclass as t, conname from pg_constraint
            where contype = 'c' and conrelid in ('public.academy_course_versions'::regclass, 'public.academy_course_units'::regclass)
              and pg_get_constraintdef(oid) ~ 'minutes' loop
    execute format('alter table %s drop constraint %I', c.t, c.conname);
  end loop;
end $$;
alter table public.academy_course_versions add constraint academy_course_minutes_range check (minutes between 5 and 6000);
alter table public.academy_course_units add constraint academy_unit_minutes_range check (minutes between 1 and 1200);
alter table public.academy_course_versions add column if not exists misconceptions jsonb not null default '[]'::jsonb;
alter table public.academy_course_versions add column if not exists reflection_prompt text;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'academy_course_misconceptions_array') then
    alter table public.academy_course_versions add constraint academy_course_misconceptions_array check (jsonb_typeof(misconceptions) = 'array' and jsonb_array_length(misconceptions) <= 30);
  end if;
end $$;

-- 2. recorded decisions that a later version supersedes earlier completions --------------------------------------------------------------------------
create table if not exists public.academy_course_supersessions (
  id uuid primary key default gen_random_uuid(),
  course_code text not null,
  version integer not null,                                -- the later version that supersedes every EARLIER completion of the course
  decided_by_name text not null check (char_length(btrim(decided_by_name)) >= 3),
  decision_reference text not null check (char_length(btrim(decision_reference)) >= 3),
  decided_by uuid references public.admin_profiles(id) on delete set null,
  decided_at timestamptz not null default now(),
  foreign key (course_code, version) references public.academy_course_versions(course_code, version) on delete restrict,
  unique (course_code, version)
);
alter table public.academy_course_supersessions enable row level security;
revoke all on public.academy_course_supersessions from public, anon, authenticated, service_role;

create or replace function public.academy_supersession_append_only()
returns trigger language plpgsql as $$
begin
  raise exception 'append_only: a recorded decision cannot be changed or removed' using errcode = '42501';
end;
$$;
revoke all on function public.academy_supersession_append_only() from public, anon, authenticated;
drop trigger if exists academy_supersessions_append_only on public.academy_course_supersessions;
create trigger academy_supersessions_append_only before update or delete on public.academy_course_supersessions
  for each row execute function public.academy_supersession_append_only();

-- the completion that still counts for a tutor and a course: the best one on ANY version that no recorded decision supersedes
create or replace function public.academy_valid_completion(p_tutor uuid, p_code text, p_practical boolean default false)
returns public.academy_course_completions language sql stable security definer set search_path = public as $$
  select c.* from public.academy_course_completions c
   where c.tutor_id = p_tutor and c.course_code = p_code and (not p_practical or c.practical_passed_at is not null)
     and not exists (select 1 from public.academy_course_supersessions s where s.course_code = c.course_code and s.version > c.version)
   order by (c.practical_passed_at is not null) desc, c.version desc limit 1
$$;
revoke all on function public.academy_valid_completion(uuid, text, boolean) from public, anon, authenticated, service_role;

create or replace function public.admin_academy_record_supersession(p_code text, p_version integer, p_name text, p_reference text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_status text;
  v_id uuid;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_name, ''))) < 3 or char_length(btrim(coalesce(p_reference, ''))) < 3 then
    raise exception 'invalid_field: give the name of whoever decided and the reason' using errcode = '22023';
  end if;
  select v.status into v_status from public.academy_course_versions v where v.course_code = p_code and v.version = p_version;
  if v_status is null or v_status = 'DRAFT' then
    raise exception 'invalid_field: only a version that has been approved can supersede' using errcode = '22023';
  end if;
  if not exists (select 1 from public.academy_course_versions v where v.course_code = p_code and v.version < p_version) then
    raise exception 'invalid_field: there is no earlier version to supersede' using errcode = '22023';
  end if;
  if exists (select 1 from public.academy_course_supersessions s where s.course_code = p_code and s.version = p_version) then
    raise exception 'already_recorded' using errcode = '55000';
  end if;
  insert into public.academy_course_supersessions (course_code, version, decided_by_name, decision_reference, decided_by)
  values (p_code, p_version, btrim(p_name), btrim(p_reference), auth.uid()) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.admin_academy_record_supersession(text, integer, text, text) from public, anon;
grant execute on function public.admin_academy_record_supersession(text, integer, text, text) to authenticated;

create or replace function public.admin_academy_supersessions(p_code text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('course_code', s.course_code, 'version', s.version, 'decided_by_name', s.decided_by_name,
                   'decision_reference', s.decision_reference, 'decided_at', s.decided_at) order by s.course_code, s.version)
                   from public.academy_course_supersessions s where p_code is null or s.course_code = p_code), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_academy_supersessions(text) from public, anon;
grant execute on function public.admin_academy_supersessions(text) to authenticated;

-- 3. a course is done when a valid completion has its practical scored (replaces the PM's version, which only looked at the current version) ----------
create or replace function public.academy_course_done(p_tutor uuid, p_code text)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare
  v_comp public.academy_course_completions;
  v_req boolean;
  v_ok boolean := true;
begin
  v_comp := public.academy_valid_completion(p_tutor, p_code, true);
  if v_comp.id is null then return false; end if;
  select v.requires_safeguarding into v_req from public.academy_course_versions v where v.course_code = v_comp.course_code and v.version = v_comp.version;
  if coalesce(v_req, false) then
    if to_regprocedure('public.safeguarding_course_done(uuid)') is null then return false; end if;
    execute 'select public.safeguarding_course_done($1)' into v_ok using p_tutor;
  end if;
  return coalesce(v_ok, false);
end;
$$;
revoke all on function public.academy_course_done(uuid, text) from public, anon, authenticated, service_role;

-- 4. the tutor's list and course screen (replaced whole) ----------------------------------------------------------------------------------------------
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
        'required', exists (select 1 from jsonb_array_elements_text(public.academy_standard_value('foundations_courses')) f(code) where f.code = v.course_code),
        'enrolment_needed', not public.academy_course_access_ok(v_me, v.course_code),
        'units_total', (select count(*) from public.academy_course_units u where u.course_code = v.course_code and u.version = v.version and u.required),
        'units_done', (select count(*) from public.academy_course_units u join public.academy_course_progress p on p.unit_id = u.id and p.tutor_id = v_me
                        where u.course_code = v.course_code and u.version = v.version and u.required),
        'knowledge_passed', (public.academy_valid_completion(v_me, v.course_code)).id is not null,
        'practical_passed', (public.academy_valid_completion(v_me, v.course_code, true)).id is not null,
        'done', public.academy_course_done(v_me, v.course_code),
        'open_attempt', (select jsonb_build_object('id', a.id, 'route', a.route, 'version', a.version, 'on_current_version', a.version = v.version)
                           from public.academy_course_attempts a where a.tutor_id = v_me and a.course_code = v.course_code and a.submitted_at is null),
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
  v_open public.academy_course_attempts;
  v_needs_ready boolean;
begin
  if not public.academy_switch('academy_enabled') then
    return jsonb_build_object('available', false);
  end if;
  select * into v_ver from public.academy_course_versions v where v.course_code = p_code and v.status = 'APPROVED';
  if v_ver.course_code is null then
    return jsonb_build_object('available', false);
  end if;
  -- a paid course the tutor has not enrolled in: the facts a tutor needs to decide, and none of the content
  if not public.academy_course_access_ok(v_me, p_code) then
    return jsonb_build_object('available', true, 'enrolment_needed', true, 'code', v_ver.course_code, 'version', v_ver.version, 'title', v_ver.title,
                              'minutes', v_ver.minutes, 'can_test_out', v_ver.can_test_out, 'units', '[]'::jsonb, 'knowledge_passed', false, 'practical_passed', false,
                              'done', false, 'needs_readiness', false, 'remediation', '[]'::jsonb, 'reviews_due', '[]'::jsonb, 'open_attempt', null);
  end if;
  v_done := public.academy_valid_completion(v_me, p_code);
  select * into v_open from public.academy_course_attempts a where a.tutor_id = v_me and a.course_code = p_code and a.submitted_at is null;
  select * into v_last from public.academy_course_attempts a
   where a.tutor_id = v_me and a.course_code = p_code and a.version = v_ver.version and a.route in ('course', 'test_out') and a.submitted_at is not null
   order by a.submitted_at desc limit 1;
  v_needs_ready := v_last.id is not null and not v_last.passed and v_last.readiness_passed_at is null;
  return jsonb_build_object(
    'available', true, 'enrolment_needed', false, 'code', v_ver.course_code, 'version', v_ver.version, 'title', v_ver.title, 'minutes', v_ver.minutes,
    'can_test_out', v_ver.can_test_out, 'pass_pct', v_ver.pass_pct, 'requires_safeguarding', v_ver.requires_safeguarding,
    'misconceptions', v_ver.misconceptions, 'reflection_prompt', v_ver.reflection_prompt,
    'units', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'sequence', u.sequence, 'title', u.title, 'minutes', u.minutes, 'required', u.required,
                 'content', u.content, 'completed', exists (select 1 from public.academy_course_progress p where p.tutor_id = v_me and p.unit_id = u.id)) order by u.sequence)
               from public.academy_course_units u where u.course_code = v_ver.course_code and u.version = v_ver.version), '[]'::jsonb),
    'knowledge_passed', v_done.id is not null,
    'completed_version', v_done.version,
    'earlier_version_superseded', v_done.id is null and exists (select 1 from public.academy_course_completions c where c.tutor_id = v_me and c.course_code = p_code),
    'practical_passed', coalesce((public.academy_valid_completion(v_me, p_code, true)).id is not null, false),
    'done', public.academy_course_done(v_me, p_code),
    'open_attempt', case when v_open.id is null then null else jsonb_build_object('id', v_open.id, 'route', v_open.route, 'version', v_open.version,
                         'on_current_version', v_open.version = v_ver.version) end,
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

-- 5. abandon an open attempt that belongs to a RETIRED version (the tutor may also simply finish it) ---------------------------------------------------
create or replace function public.abandon_my_academy_attempt(p_attempt uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.academy_caller_tutor();
  a public.academy_course_attempts;
  v_status text;
begin
  if not public.academy_switch('academy_enabled') then
    raise exception 'academy_not_available' using errcode = '55000';
  end if;
  select * into a from public.academy_course_attempts x where x.id = p_attempt and x.tutor_id = v_me and x.submitted_at is null for update;
  if a.id is null then
    raise exception 'attempt_not_found' using errcode = '22023';
  end if;
  select v.status into v_status from public.academy_course_versions v where v.course_code = a.course_code and v.version = a.version;
  if v_status is distinct from 'RETIRED' then
    raise exception 'attempt_is_current: finish this attempt; only one on an old version of the course can be set aside' using errcode = '55000';
  end if;
  if a.route = 'review' then
    raise exception 'attempt_is_review: a delayed review is finished, not set aside' using errcode = '55000';
  end if;
  delete from public.academy_course_attempts where id = a.id;   -- never submitted: nothing was scored, so nothing else refers to it
end;
$$;
revoke all on function public.abandon_my_academy_attempt(uuid) from public, anon;
grant execute on function public.abandon_my_academy_attempt(uuid) to authenticated;

-- 6. patches to the PM's functions: access (paid offers only), retired attempts, supersession-aware reads ---------------------------------------------
select public.academy_patch_function_text('public.complete_my_academy_unit(uuid)'::regprocedure, 'academy_course_access_ok',
  array['  perform public.academy_touch_started(v_me, v_code);'],
  array[E'  if not public.academy_course_access_ok(v_me, v_code) then\n    raise exception ''enrolment_needed'' using errcode = ''55000'';\n  end if;\n  perform public.academy_touch_started(v_me, v_code);'],
  array[1]);

select public.academy_patch_function_text('public.start_my_academy_assessment(text, text)'::regprocedure, 'academy_course_access_ok',
  array['  if p_route = ''test_out'' and not v_ver.can_test_out then',
        'if exists (select 1 from public.academy_course_completions c where c.tutor_id = v_me and c.course_code = p_code and c.version = v_ver.version) then',
        '  if p_route = ''course'' and exists (select 1 from public.academy_course_units u where u.course_code = p_code and u.version = v_ver.version and u.required'],
  array[E'  if not public.academy_course_access_ok(v_me, p_code) then\n    raise exception ''enrolment_needed'' using errcode = ''55000'';\n  end if;\n  if p_route = ''test_out'' and not v_ver.can_test_out then',
        'if (public.academy_valid_completion(v_me, p_code)).id is not null then',
        '  if p_route = ''course'' and not exists (select 1 from public.academy_course_attempts oa where oa.tutor_id = v_me and oa.course_code = p_code and oa.submitted_at is null) and exists (select 1 from public.academy_course_units u where u.course_code = p_code and u.version = v_ver.version and u.required'],
  array[1, 1, 1]);

select public.academy_patch_function_text('public.start_my_academy_readiness(text)'::regprocedure, 'academy_course_access_ok',
  array['  if v_last.id is null or v_last.passed or v_last.readiness_passed_at is not null then'],
  array[E'  if not public.academy_course_access_ok(v_me, p_code) then\n    raise exception ''enrolment_needed'' using errcode = ''55000'';\n  end if;\n  if v_last.id is null or v_last.passed or v_last.readiness_passed_at is not null then'],
  array[1]);

select public.academy_patch_function_text('public.submit_my_academy_assessment(uuid, integer[])'::regprocedure, 'RETIRED',
  array['  if v_ver.status <> ''APPROVED'' then'],
  array['  if v_ver.status not in (''APPROVED'', ''RETIRED'') then'],
  array[1]);

select public.academy_patch_function_text('public.admin_academy_course(text, integer)'::regprocedure, 'misconceptions',
  array['    ''can_test_out'', v_ver.can_test_out, ''approved_by_name'', v_ver.approved_by_name,'],
  array['    ''can_test_out'', v_ver.can_test_out, ''misconceptions'', v_ver.misconceptions, ''reflection_prompt'', v_ver.reflection_prompt, ''approved_by_name'', v_ver.approved_by_name,'],
  array[1]);

select public.academy_patch_function_text('public.academy_tier_gate_calc(uuid, integer)'::regprocedure, 'academy_course_supersessions',
  array['where c.tutor_id = p_tutor and c.course_code = v_code'],
  array['where c.tutor_id = p_tutor and c.course_code = v_code and not exists (select 1 from public.academy_course_supersessions s where s.course_code = c.course_code and s.version > c.version)'],
  array[1]);

-- 7. loading a draft: now also the misconception probes and the reflection prompt (replaces the PM's function whole) -------------------------------------
create or replace function public.admin_academy_load_course(p_payload jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_code text := p_payload ->> 'course_code';
  v_version integer := (p_payload ->> 'version')::int;
  v_status text;
  v_misc jsonb := coalesce(p_payload -> 'misconceptions', '[]'::jsonb);
  x jsonb;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if v_code is null or v_version is null then
    raise exception 'invalid_field: course_code and version' using errcode = '22023';
  end if;
  if jsonb_typeof(v_misc) <> 'array' then
    raise exception 'invalid_field: misconceptions must be a list' using errcode = '22023';
  end if;
  select v.status into v_status from public.academy_course_versions v where v.course_code = v_code and v.version = v_version;
  if v_status is not null and v_status <> 'DRAFT' then
    raise exception 'course_locked: only a draft can be replaced; make a new version' using errcode = '55000';
  end if;
  if v_status is null then
    insert into public.academy_course_versions (course_code, version, title, minutes, pass_pct, can_test_out, requires_safeguarding, misconceptions, reflection_prompt)
    values (v_code, v_version, p_payload ->> 'title', (p_payload ->> 'minutes')::int, coalesce((p_payload ->> 'pass_pct')::int, 80),
            coalesce((p_payload ->> 'can_test_out')::boolean, true), coalesce((p_payload ->> 'requires_safeguarding')::boolean, false), v_misc, p_payload ->> 'reflection_prompt');
  else
    delete from public.academy_course_items where course_code = v_code and version = v_version;
    delete from public.academy_course_units where course_code = v_code and version = v_version;
    delete from public.academy_course_remediation where course_code = v_code and version = v_version;
    update public.academy_course_versions set title = p_payload ->> 'title', minutes = (p_payload ->> 'minutes')::int,
           pass_pct = coalesce((p_payload ->> 'pass_pct')::int, 80), can_test_out = coalesce((p_payload ->> 'can_test_out')::boolean, true),
           requires_safeguarding = coalesce((p_payload ->> 'requires_safeguarding')::boolean, false), misconceptions = v_misc,
           reflection_prompt = p_payload ->> 'reflection_prompt'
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
    'remediation', (select count(*) from public.academy_course_remediation r where r.course_code = v_code and r.version = v_version),
    'misconceptions', jsonb_array_length(v_misc));
end;
$$;
revoke all on function public.admin_academy_load_course(jsonb) from public, anon;
grant execute on function public.admin_academy_load_course(jsonb) to authenticated;

drop function public.academy_patch_function_text(regprocedure, text, text[], text[], integer[]);
