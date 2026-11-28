-- MONTHLY PLANS, VERSION 1 (PM line 91, 28 Nov 2026; spec "Monthly plans in the app: build spec (28 Nov 2026)").
-- A tutor whose page books on confirm switches plans on and chooses the sizes: 4, 8 or 12 one-hour lessons within 4 weeks. A family chooses the weekly day or
-- days and time, accepts the plan agreement, and ONE confirm books every lesson or none.
-- Each lesson is made by the existing confirm_page_booking, inside one transaction: the same row rules and checks, the same hold, code use, lesson, notices,
-- cancelling, refunds and payout as a single booking. No existing booking or money function is edited. No new price, discount or refund rule.
--   NEW tables     tutor_plan_settings, lesson_plans, lesson_plan_lessons (closed to the app; the functions below are the only way in)
--   NEW functions  tutor_plan_sizes (internal); my_plan_settings, set_my_plan_sizes (the tutor); confirm_lesson_plan, start_lesson_plan, finish_lesson_plan,
--                  lesson_plan_result (the family; start and finish refuse unless confirm_lesson_plan is running); send_lesson_plan_renewal_notices (the daily job)
--   NEW setting    current_plan_agreement_version (the app shows the agreement of this version; any other is refused)
--   NEW job        lesson-plan-renewal, daily 07:15 South African time
--   CHANGED        public_tutor_page answers 'plan_sizes' as well
-- Nothing is offered until a tutor switches plans on (default off). Running this twice changes nothing.
-- UNDO: Drake/programmer/rollbacks/20261128190000_monthly_plans_ROLLBACK.sql

insert into public.system_settings (setting_key, setting_value, description)
values ('current_plan_agreement_version', '"2026-11-28"'::jsonb,
        'The version of the monthly plan agreement a family accepts when booking a plan. Change it only together with the words in the app.')
on conflict (setting_key) do nothing;

-- 1. the tables ------------------------------------------------------------------------------------------------------------------------------------------------
create table if not exists public.tutor_plan_settings (
  tutor_id uuid primary key references public.tutor_profiles (id) on delete cascade,
  sizes smallint[] not null default '{}' check (sizes <@ array[4, 8, 12]::smallint[]),
  updated_at timestamptz not null default now()
);

-- The record of one plan and of the agreement accepted for it. No foreign keys on purpose (the money records work the same way): it must survive what it describes.
create table if not exists public.lesson_plans (
  id uuid primary key default gen_random_uuid(),
  payer_id uuid not null,                       -- the account that accepted the agreement and paid
  student_id uuid not null,
  tutor_id uuid not null,
  reference text not null check (reference ~ '^[A-Za-z0-9_-]{8,190}$'),
  lessons smallint not null check (lessons in (4, 8, 12)),
  subject_name text,
  grade_level text,
  level_id text not null,
  total_rand integer not null check (total_rand > 0),
  discount_rand integer not null default 0 check (discount_rand >= 0),
  agreement_version text not null,
  agreed_at timestamptz not null default now(),
  first_start timestamptz not null,
  last_start timestamptz not null,
  reminded_at timestamptz,
  created_at timestamptz not null default now(),
  constraint lesson_plans_once unique (payer_id, reference)
);
create index if not exists lesson_plans_waiting_reminder on public.lesson_plans (last_start) where reminded_at is null;

create table if not exists public.lesson_plan_lessons (
  plan_id uuid not null references public.lesson_plans (id) on delete cascade,
  seq smallint not null check (seq between 1 and 12),
  request_id uuid not null unique,
  session_id uuid not null,
  starts_at timestamptz not null,
  price_rand integer not null check (price_rand > 0),
  primary key (plan_id, seq)
);

alter table public.tutor_plan_settings enable row level security;
alter table public.lesson_plans enable row level security;
alter table public.lesson_plan_lessons enable row level security;
revoke all on public.tutor_plan_settings, public.lesson_plans, public.lesson_plan_lessons from public, anon, authenticated, service_role;

-- 2. what a tutor offers ---------------------------------------------------------------------------------------------------------------------------------------
-- The sizes a family can book now: nothing unless the tutor switched them on, the page books on confirm and credit payments are open. Internal.
create or replace function public.tutor_plan_sizes(p_tutor uuid)
returns smallint[] language sql stable security definer set search_path = public as $f$
  select coalesce(
    (select s.sizes from public.tutor_plan_settings s
      where s.tutor_id = p_tutor and public.tutor_books_on_confirm(p_tutor) and public.wallet_open()),
    '{}'::smallint[]);
$f$;
revoke all on function public.tutor_plan_sizes(uuid) from public, anon, authenticated, service_role;

create or replace function public.my_plan_settings()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if not exists (select 1 from public.tutor_profiles tp where tp.id = auth.uid()) then
    return jsonb_build_object('is_tutor', false);
  end if;
  return jsonb_build_object(
    'is_tutor', true,
    'page_on', exists (select 1 from public.tutor_public_profile x where x.tutor_id = auth.uid() and x.is_public)
               and exists (select 1 from public.tutor_profiles tp where tp.id = auth.uid() and tp.is_verified),
    'books_on_confirm', public.my_page_books_on_confirm(),
    'sizes', to_jsonb(coalesce((select s.sizes from public.tutor_plan_settings s where s.tutor_id = auth.uid()), '{}'::smallint[])));
end
$f$;

create or replace function public.set_my_plan_sizes(p_sizes integer[])
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v_sizes smallint[];
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if not exists (select 1 from public.tutor_profiles tp where tp.id = auth.uid()) then
    raise exception 'Only a tutor offers monthly plans' using errcode = '42501';
  end if;
  if exists (select 1 from unnest(coalesce(p_sizes, '{}'::integer[])) x where x is null or x not in (4, 8, 12)) then
    raise exception 'A plan has 4, 8 or 12 lessons.';
  end if;
  select coalesce(array_agg(distinct x::smallint order by x::smallint), '{}'::smallint[]) into v_sizes from unnest(coalesce(p_sizes, '{}'::integer[])) x;
  -- Switching off is always allowed. Switching on needs a page that books on confirm: a request that waits 48 hours to be accepted cannot make a dependable plan.
  if cardinality(v_sizes) > 0 and not public.my_page_books_on_confirm() then
    raise exception 'Monthly plans need a page where families book without asking you first. Switch your page on and accept the current Terms of Service first.';
  end if;
  insert into public.tutor_plan_settings (tutor_id, sizes, updated_at) values (auth.uid(), v_sizes, now())
  on conflict (tutor_id) do update set sizes = excluded.sizes, updated_at = now();
  return public.my_plan_settings();
end
$f$;

-- 3. booking a plan --------------------------------------------------------------------------------------------------------------------------------------------
-- The plan already booked under this reference by the signed-in account, or null.
create or replace function public.lesson_plan_result(p_reference text)
returns jsonb language sql stable security definer set search_path = public as $f$
  select jsonb_build_object('booked', true, 'plan_id', p.id, 'paid_rand', p.total_rand, 'discount_rand', p.discount_rand,
           'lessons', (select jsonb_agg(jsonb_build_object('start', l.starts_at, 'session_id', l.session_id, 'paid_rand', l.price_rand) order by l.seq)
                         from public.lesson_plan_lessons l where l.plan_id = p.id),
           'available_rand', (select w.available_rand from public.wallets w where w.profile_id = p.payer_id))
    from public.lesson_plans p
   where p.payer_id = auth.uid() and p.reference = p_reference
     and exists (select 1 from public.lesson_plan_lessons l where l.plan_id = p.id);
$f$;

-- Everything that concerns the plan as a whole, checked before the first lesson is made. Only ever from confirm_lesson_plan, in the same transaction.
create or replace function public.start_lesson_plan(p_student uuid, p_enrollment uuid, p_tutor uuid, p_level text, p_starts timestamptz[], p_prices integer[],
                                                    p_reference text, p_agreement text)
returns uuid language plpgsql security definer set search_path = public as $f$
declare
  v_uid uuid := auth.uid();
  v_n integer := coalesce(cardinality(p_starts), 0);
  v_level text;
  v_name text;
  v_total integer;
  v_avail integer;
  v_first date;
  v_today date := (now() at time zone 'Africa/Johannesburg')::date;
  v_subject text;
  v_grade text;
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if coalesce(current_setting('tutorlage.plan_confirm', true), '') <> coalesce(p_reference, '-') then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  -- Two plain lists, counted from 1, with nothing missing (array_position would itself fail on a list of lists, so the shape is checked first).
  if v_n not in (4, 8, 12) or array_ndims(p_starts) <> 1 or array_lower(p_starts, 1) <> 1 or coalesce(cardinality(p_prices), 0) <> v_n
     or array_ndims(p_prices) <> 1 or array_lower(p_prices, 1) <> 1 then
    raise exception 'Choose your lessons again.';
  end if;
  if array_position(p_starts, null) is not null or array_position(p_prices, null) is not null or exists (select 1 from unnest(p_prices) x where x < 1) then
    raise exception 'Choose your lessons again.';
  end if;
  -- The tutor's row first (the row finish_page_booking locks): a second family waits here and then sees these lessons. Then this account's row (the row a code
  -- use locks), so two plans of one account are counted one after the other.
  select current_sub_tier_id into v_level from public.tutor_profiles where id = p_tutor for update;
  perform 1 from public.profiles where id = v_uid for update;
  select coalesce(nullif(public.display_name_part(split_part(btrim(coalesce(full_name, '')), ' ', 1)), ''), 'This tutor') into v_name from public.profiles where id = p_tutor;
  v_name := coalesce(v_name, 'This tutor');
  if v_level is null or not public.tutor_books_on_confirm(p_tutor) or not public.tutor_page_open_to(p_tutor, v_uid) then
    raise exception '% cannot be booked from this page right now. Reload the page and try again.', v_name;
  end if;
  if not (v_n = any (public.tutor_plan_sizes(p_tutor))) then
    raise exception '% does not offer a plan of % lessons now. Reload this page and try again.', v_name, v_n;
  end if;
  if p_agreement is distinct from (select s.setting_value #>> '{}' from public.system_settings s where s.setting_key = 'current_plan_agreement_version') then
    raise exception 'The plan agreement has changed. Reload this page and read it again before you confirm.';
  end if;
  if not public.can_book_for(p_student) then
    raise exception 'You can''t make this booking.' using errcode = '42501';
  end if;
  select e.subject_name, e.grade_level into v_subject, v_grade from public.student_subject_enrollments e where e.id = p_enrollment and e.student_id = p_student;
  if not found then
    raise exception 'Choose the subject and grade again.';
  end if;
  -- THE DATES. In order of time; one lesson a day; a weekly pattern (a quarter as many weekday-and-time pairs as lessons, each four weeks running); all inside
  -- 28 days counted from the first lesson, which is at most 8 days ahead (so the first free week can be any weekday, today's included).
  if exists (select 1 from generate_series(2, v_n) i where p_starts[i] <= p_starts[i - 1]) then
    raise exception 'Choose your lessons again.';
  end if;
  if p_starts[1] < now() + interval '24 hours' then
    raise exception 'Choose times at least 24 hours from now.';
  end if;
  v_first := (p_starts[1] at time zone 'Africa/Johannesburg')::date;
  if v_first > v_today + 8 then
    raise exception 'A plan starts within the next 8 days. Reload this page and choose your times again.';
  end if;
  if (p_starts[v_n] at time zone 'Africa/Johannesburg')::date > v_first + 27 then
    raise exception 'All the lessons of a plan fall within 4 weeks. Choose your times again.';
  end if;
  if (select count(distinct (x at time zone 'Africa/Johannesburg')::date) from unnest(p_starts) x) <> v_n then
    raise exception 'A plan has at most one lesson a day. Choose a different day for each lesson of the week.';
  end if;
  if (select count(*) <> v_n / 4 or bool_or(g.c <> 4)
        from (select count(*) as c from unnest(p_starts) x
               group by extract(isodow from (x at time zone 'Africa/Johannesburg')), (x at time zone 'Africa/Johannesburg')::time) g) then
    raise exception 'A plan repeats the same days and times for 4 weeks. Choose your times again.';
  end if;
  -- Credit for the WHOLE plan before anything is made. Each lesson's own hold is checked again, price by price.
  select sum(x)::integer into v_total from unnest(p_prices) x;
  select w.available_rand into v_avail from public.wallets w where w.profile_id = v_uid;
  v_avail := coalesce(v_avail, 0);
  if v_avail < v_total then
    raise exception 'Your credit has R%. These % lessons cost R%. Add R% or more.', v_avail, v_n, v_total, v_total - v_avail
      using errcode = '55000', detail = 'wallet_too_low', hint = (v_total - v_avail)::text;
  end if;
  insert into public.lesson_plans (payer_id, student_id, tutor_id, reference, lessons, subject_name, grade_level, level_id, total_rand, agreement_version, first_start, last_start)
  values (v_uid, p_student, p_tutor, p_reference, v_n, v_subject, v_grade, p_level, v_total, p_agreement, p_starts[1], p_starts[v_n])
  returning id into v_id;
  return v_id;
end
$f$;

-- Ties the lessons just made to the plan, and replaces the one-notice-per-lesson bells with one for the tutor and one for the family.
create or replace function public.finish_lesson_plan(p_plan uuid, p_requests uuid[])
returns void language plpgsql security definer set search_path = public as $f$
declare
  v_uid uuid := auth.uid();
  p public.lesson_plans;
  v_rows integer;
  v_total integer;
  v_discount integer;
  v_when text;
  v_first_session uuid;
  v_sessions uuid[];
  v_tutor text;
  v_learner text;
  v_subject text;
begin
  select * into p from public.lesson_plans where id = p_plan and payer_id = v_uid for update;
  if v_uid is null or not found or coalesce(current_setting('tutorlage.plan_confirm', true), '') <> p.reference
     or exists (select 1 from public.lesson_plan_lessons l where l.plan_id = p_plan) then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  insert into public.lesson_plan_lessons (plan_id, seq, request_id, session_id, starts_at, price_rand)
  select p.id, u.n, r.id, r.resulting_session_id, r.requested_start, r.wallet_hold_rand
    from unnest(p_requests) with ordinality u(id, n)
    join public.session_requests r on r.id = u.id
   where r.requested_by_profile_id = v_uid and r.requested_tutor_id = p.tutor_id and r.student_id = p.student_id and r.status = 'accepted'
     and r.resulting_session_id is not null and r.paystack_reference = p.reference || '_L' || lpad(u.n::text, 2, '0');
  get diagnostics v_rows = row_count;
  if v_rows <> p.lessons or coalesce(cardinality(p_requests), 0) <> p.lessons then
    raise exception 'The plan could not be booked. Please try again.';
  end if;
  select sum(l.price_rand)::integer, coalesce(sum(r.promo_discount_rand), 0)::integer,
         string_agg(to_char(l.starts_at at time zone 'Africa/Johannesburg', 'FMDy FMDD FMMon HH24:MI'), ', ' order by l.seq),
         (array_agg(l.session_id order by l.seq))[1], array_agg(l.session_id)
    into v_total, v_discount, v_when, v_first_session, v_sessions
    from public.lesson_plan_lessons l join public.session_requests r on r.id = l.request_id
   where l.plan_id = p.id;
  if v_total is distinct from p.total_rand then
    raise exception 'The price has changed. Reload this page and check it before you confirm.';
  end if;
  update public.lesson_plans set discount_rand = v_discount where id = p.id;

  v_tutor := coalesce((select nullif(public.display_name_part(split_part(btrim(coalesce(full_name, '')), ' ', 1)), '') from public.profiles where id = p.tutor_id), 'your tutor');
  v_learner := coalesce((select nullif(split_part(btrim(coalesce(full_name, '')), ' ', 1), '') from public.profiles where id = p.student_id), 'your learner');
  v_subject := coalesce(' (' || p.subject_name || ')', '');
  delete from public.notifications n where n.related_session_id = any (v_sessions) and n.type in ('session_booked', 'request_accepted');
  insert into public.notifications (profile_id, type, title, body, related_session_id)
  values (p.tutor_id, 'session_booked', 'A monthly plan was booked from your page',
          format('Booked: %s%s, %s lessons: %s (SAST). You do not need to accept them. If you cannot teach one, cancel it under Sessions.', v_learner, v_subject, p.lessons, v_when),
          v_first_session);
  insert into public.notifications (profile_id, type, title, body, related_session_id)
  select distinct x, 'request_accepted', format('Your %s lessons are booked', p.lessons),
         format('Your monthly plan with %s%s is booked: %s (SAST). R%s was taken from your credit. Open Sessions to see the lessons and, closer to each time, the meeting link.',
                v_tutor, v_subject, v_when, v_total),
         v_first_session
    from unnest(array[p.student_id, p.payer_id]) x;
end
$f$;

-- ONE step, run AS THE FAMILY so that every lesson passes the same row rule and insert checks as a single booking. Any refusal undoes the whole call: no plan,
-- no lesson, no hold, no code use. A second tap or a retry with the same reference gets the plan already made.
create or replace function public.confirm_lesson_plan(p_student uuid, p_enrollment uuid, p_tutor uuid, p_level text, p_starts timestamptz[], p_prices integer[],
                                                      p_reference text, p_agreement text)
returns jsonb language plpgsql security invoker set search_path = public as $f$
declare
  v_old jsonb;
  v_plan uuid;
  v_one jsonb;
  v_requests uuid[] := '{}';
  v_state text;
  v_message text;
  i integer;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if p_reference is null or p_reference !~ '^[A-Za-z0-9_-]{8,190}$' then
    raise exception 'A valid booking reference is required';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('lesson_plan:' || p_reference, 0));
  v_old := public.lesson_plan_result(p_reference);
  if v_old is not null then
    return v_old || jsonb_build_object('already', true);
  end if;
  perform set_config('tutorlage.plan_confirm', p_reference, true);
  v_plan := public.start_lesson_plan(p_student, p_enrollment, p_tutor, p_level, p_starts, p_prices, p_reference, p_agreement);
  for i in 1 .. cardinality(p_starts) loop
    begin
      v_one := public.confirm_page_booking(p_student, p_enrollment, p_tutor, p_level, p_starts[i], 1, p_reference || '_L' || lpad(i::text, 2, '0'), p_prices[i]);
    exception when others then
      get stacked diagnostics v_state = returned_sqlstate, v_message = message_text;
      -- A refusal about this lesson's time names its date. Every other refusal is passed on as it is.
      if v_message ~ 'available at that time|at least 24 hours' then
        raise exception using errcode = v_state,
          message = to_char(p_starts[i] at time zone 'Africa/Johannesburg', 'FMDay FMDD FMMonth, HH24:MI') || ': ' || v_message,
          detail = 'lesson_plan_date:' || to_char(p_starts[i] at time zone 'Africa/Johannesburg', 'YYYY-MM-DD HH24:MI');
      end if;
      raise;
    end;
    if coalesce((v_one ->> 'already')::boolean, false) then
      raise exception 'That booking attempt cannot be used again. Reload this page and try again.';
    end if;
    v_requests := v_requests || (v_one ->> 'request_id')::uuid;
  end loop;
  perform public.finish_lesson_plan(v_plan, v_requests);
  perform set_config('tutorlage.plan_confirm', '', true);
  return public.lesson_plan_result(p_reference) || jsonb_build_object('already', false);
end
$f$;

-- 4. renewal is not automatic: one notice a week before the last lesson ----------------------------------------------------------------------------------------
create or replace function public.send_lesson_plan_renewal_notices()
returns integer language plpgsql security definer set search_path = public as $f$
declare
  r record;
  v_sent integer := 0;
begin
  for r in
    select p.id, p.payer_id, t.last_live,
           coalesce(nullif(public.display_name_part(split_part(btrim(coalesce(pr.full_name, '')), ' ', 1)), ''), 'your tutor') as tutor,
           pc.code
      from public.lesson_plans p
      cross join lateral (select max(s.scheduled_start) as last_live
                            from public.lesson_plan_lessons l join public.sessions s on s.id = l.session_id
                           where l.plan_id = p.id and s.status not in ('cancelled_by_tutor', 'cancelled_by_student')) t
      join public.profiles pr on pr.id = p.tutor_id
      join lateral (select c.code from public.promo_codes c where c.owner_tutor_id = p.tutor_id and c.active limit 1) pc on true
     where p.reminded_at is null
       and t.last_live > now() and t.last_live <= now() + interval '7 days'
       and exists (select 1 from public.profiles a where a.id = p.payer_id)
       and not exists (select 1 from public.account_closures c where c.profile_id in (p.payer_id, p.student_id) and c.status in ('closed', 'db_deleted', 'done'))
       -- only while the tutor still offers plans and the page is on, and not once the family has already booked the next one
       and cardinality(public.tutor_plan_sizes(p.tutor_id)) > 0
       and public.tutor_page_open_to(p.tutor_id, p.payer_id)
       and not exists (select 1 from public.lesson_plans n
                        where n.payer_id = p.payer_id and n.student_id = p.student_id and n.tutor_id = p.tutor_id and n.id <> p.id and n.last_start > p.last_start)
       for update of p skip locked
  loop
    insert into public.notifications (profile_id, type, title, body)
    values (r.payer_id, 'lesson_plan_renewal', 'Book your next 4 weeks',
            format('The last lesson of your plan with %s is on %s (SAST). A plan does not renew by itself: to keep your times, book your next 4 weeks on %s''s page, tutorlage.com/t/%s.',
                   r.tutor, to_char(r.last_live at time zone 'Africa/Johannesburg', 'FMDy FMDD FMMon HH24:MI'), r.tutor, r.code));
    update public.lesson_plans set reminded_at = now() where id = r.id;
    v_sent := v_sent + 1;
  end loop;
  return v_sent;
end
$f$;

revoke all on function public.my_plan_settings() from public, anon;
revoke all on function public.set_my_plan_sizes(integer[]) from public, anon;
revoke all on function public.lesson_plan_result(text) from public, anon;
revoke all on function public.start_lesson_plan(uuid, uuid, uuid, text, timestamptz[], integer[], text, text) from public, anon;
revoke all on function public.finish_lesson_plan(uuid, uuid[]) from public, anon;
revoke all on function public.confirm_lesson_plan(uuid, uuid, uuid, text, timestamptz[], integer[], text, text) from public, anon;
revoke all on function public.send_lesson_plan_renewal_notices() from public, anon, authenticated, service_role;
grant execute on function public.my_plan_settings() to authenticated;
grant execute on function public.set_my_plan_sizes(integer[]) to authenticated;
grant execute on function public.lesson_plan_result(text) to authenticated;
grant execute on function public.start_lesson_plan(uuid, uuid, uuid, text, timestamptz[], integer[], text, text) to authenticated;
grant execute on function public.finish_lesson_plan(uuid, uuid[]) to authenticated;
grant execute on function public.confirm_lesson_plan(uuid, uuid, uuid, text, timestamptz[], integer[], text, text) to authenticated;

-- 5. the tutor's page says which plans it offers --------------------------------------------------------------------------------------------------------------
do $patch$
declare
  c_old constant text := $o$'books_on_confirm', public.tutor_books_on_confirm(v_tutor),$o$;
  c_new constant text := $n$'books_on_confirm', public.tutor_books_on_confirm(v_tutor), 'plan_sizes', to_jsonb(public.tutor_plan_sizes(v_tutor)),$n$;
  v_def text := pg_get_functiondef('public.public_tutor_page(text)'::regprocedure);
  v_hits integer;
begin
  if position(c_new in v_def) > 0 then
    return;  -- already patched
  end if;
  v_hits := (length(v_def) - length(replace(v_def, c_old, ''))) / length(c_old);
  if v_hits <> 1 then
    raise exception 'monthly plans: public_tutor_page expected the old text once, found %', v_hits;
  end if;
  execute replace(v_def, c_old, c_new);
end
$patch$;

select cron.schedule('lesson-plan-renewal', '15 5 * * *', 'select public.send_lesson_plan_renewal_notices();');
