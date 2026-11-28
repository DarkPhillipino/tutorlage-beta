-- MONTHLY PLANS, VERSION 1 (PM lines 91 to 94 and 96, 28 Nov 2026; spec "Monthly plans in the app: build spec (28 Nov 2026)").
-- A tutor whose page books on confirm switches plans on and says the most lessons a week for each of the 4 weeks. A family books 4, 8 or 12 one-hour lessons
-- (never more than the tutor has room for), or a package of exactly that room, or asks the tutor for a custom number. ONE confirm books every lesson or none.
-- Each lesson is made by the existing confirm_page_booking, inside one transaction: the same row rule and checks, the same hold, code use, lesson, cancelling,
-- refunds and payout as a single booking. No existing booking or money function is edited. No new price, discount or refund rule.
--   NEW tables     tutor_plan_settings, tutor_contact_approvals, lesson_plans, lesson_plan_lessons, lesson_plan_requests (closed to the app; functions only)
--   NEW functions  the tutor: my_plan_settings, set_my_plan_settings, answer_plan_request
--                  the family: tutor_plan_offer, confirm_lesson_plan, start_lesson_plan, finish_lesson_plan, lesson_plan_result, request_custom_plan,
--                  cancel_plan_request, set_plan_contact (start and finish refuse unless confirm_lesson_plan is running)
--                  a super admin: admin_set_tutor_contact_approval; the daily job: send_lesson_plan_renewal_notices
--                  internal: tutor_plan_on, tutor_contact_allowed, plan_first_day, tutor_plan_weeks, plan_sizes_for, lesson_plan_dates_problem,
--                  lesson_plan_choices_problem
--   NEW settings   current_plan_agreement_version (online), current_plan_agreement_version_visit (approved tutors), direct_contact_since_terms_version
--   NEW job        lesson-plan-renewal, daily 07:15 South African time
--   CHANGED        public_tutor_page answers 'plans'; notify_tutor_not_joined leaves lessons agreed to be in person out
-- Nothing is offered until a tutor switches plans on (default off). Direct contact and in person are offered only for a tutor a super admin has approved AND
-- once the current Terms are the version named in direct_contact_since_terms_version or later (delete that setting to switch both off).
-- Running this twice changes nothing. UNDO: Drake/programmer/rollbacks/20261128190000_monthly_plans_ROLLBACK.sql

insert into public.system_settings (setting_key, setting_value, description) values
  ('current_plan_agreement_version', '"2026-11-28-online"'::jsonb,
   'The version of the monthly plan agreement for online lessons (eight points). Change it only together with the words in the app.'),
  ('current_plan_agreement_version_visit', '"2026-11-28b"'::jsonb,
   'The version of the monthly plan agreement for a tutor approved for direct contact and in-person lessons (nine points). Change it only together with the words in the app.'),
  ('direct_contact_since_terms_version', '"2026-11-28b"'::jsonb,
   'Direct contact and in-person lessons are offered for approved tutors only while the current Terms version is this one or later. Delete to switch both off.')
on conflict (setting_key) do nothing;

-- 1. the tables ------------------------------------------------------------------------------------------------------------------------------------------------
create table if not exists public.tutor_plan_settings (
  tutor_id uuid primary key references public.tutor_profiles (id) on delete cascade,
  is_on boolean not null default false,
  -- the most lessons in week 1, 2, 3 and 4 of a plan, every lesson already booked in that week included
  week_limits smallint[] not null default '{3,3,3,3}'
    check (array_ndims(week_limits) = 1 and cardinality(week_limits) = 4 and week_limits <@ array[0, 1, 2, 3, 4, 5, 6, 7]::smallint[]),
  updated_at timestamptz not null default now()
);

create table if not exists public.tutor_contact_approvals (
  tutor_id uuid primary key references public.tutor_profiles (id) on delete cascade,
  approved boolean not null,
  changed_at timestamptz not null default now(),
  changed_by uuid
);

-- The record of one plan and of what was agreed for it. No foreign keys on purpose (the money records work the same way): it must survive what it describes.
create table if not exists public.lesson_plans (
  id uuid primary key default gen_random_uuid(),
  payer_id uuid not null,                       -- the account that accepted the agreement and paid
  student_id uuid not null,
  tutor_id uuid not null,
  reference text not null check (reference ~ '^[A-Za-z0-9_-]{8,190}$'),
  lessons smallint not null check (lessons between 1 and 28),
  custom boolean not null default false,
  subject_name text,
  grade_level text,
  level_id text not null,
  total_rand integer not null check (total_rand > 0),
  discount_rand integer not null default 0 check (discount_rand >= 0),
  agreement_version text not null,
  agreed_at timestamptz not null default now(),
  mode text check (mode in ('online', 'in_person')),                 -- null: the tutor is not approved, so lessons are online and nothing was asked
  place text check (length(place) <= 200),
  contact_choice text check (contact_choice in ('direct', 'parent')), -- null: nothing was asked
  contact_detail text check (length(contact_detail) <= 80),
  contact_changed_at timestamptz,
  plan_from date not null,
  first_start timestamptz not null,
  last_start timestamptz not null,
  reminded_at timestamptz,
  created_at timestamptz not null default now(),
  constraint lesson_plans_once unique (payer_id, reference)
);
create index if not exists lesson_plans_waiting_reminder on public.lesson_plans (last_start) where reminded_at is null;
create index if not exists lesson_plans_tutor on public.lesson_plans (tutor_id);

create table if not exists public.lesson_plan_lessons (
  plan_id uuid not null references public.lesson_plans (id) on delete cascade,
  seq smallint not null check (seq between 1 and 28),
  request_id uuid not null unique,
  session_id uuid not null,
  starts_at timestamptz not null,
  price_rand integer not null check (price_rand > 0),
  primary key (plan_id, seq)
);
create index if not exists lesson_plan_lessons_session on public.lesson_plan_lessons (session_id);

-- A custom package the tutor is asked about. Nothing is booked, held or charged by a row here.
create table if not exists public.lesson_plan_requests (
  id uuid primary key default gen_random_uuid(),
  payer_id uuid not null,
  student_id uuid not null,
  tutor_id uuid not null,
  enrollment_id uuid not null,
  level_id text not null,
  subject_name text,
  grade_level text,
  reference text not null check (reference ~ '^[A-Za-z0-9_-]{8,190}$'),
  plan_from date not null,
  starts timestamptz[] not null,
  price_rand integer not null check (price_rand > 0),     -- what the family was shown when asking
  mode text check (mode in ('online', 'in_person')),
  place text check (length(place) <= 200),
  status text not null default 'asked' check (status in ('asked', 'accepted', 'declined', 'cancelled', 'booked', 'expired')),
  asked_at timestamptz not null default now(),
  answered_at timestamptz,
  expires_at timestamptz not null,
  plan_id uuid,
  constraint lesson_plan_requests_once unique (payer_id, reference)
);
create index if not exists lesson_plan_requests_tutor on public.lesson_plan_requests (tutor_id, status);

alter table public.tutor_plan_settings enable row level security;
alter table public.tutor_contact_approvals enable row level security;
alter table public.lesson_plans enable row level security;
alter table public.lesson_plan_lessons enable row level security;
alter table public.lesson_plan_requests enable row level security;
revoke all on public.tutor_plan_settings, public.tutor_contact_approvals, public.lesson_plans, public.lesson_plan_lessons, public.lesson_plan_requests
  from public, anon, authenticated, service_role;

-- 2. what a tutor offers (internal) --------------------------------------------------------------------------------------------------------------------------------
create or replace function public.tutor_plan_on(p_tutor uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select coalesce((select s.is_on and public.tutor_books_on_confirm(p_tutor) and public.wallet_open() from public.tutor_plan_settings s where s.tutor_id = p_tutor), false);
$f$;

create or replace function public.tutor_contact_allowed(p_tutor uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select exists (select 1 from public.tutor_contact_approvals a where a.tutor_id = p_tutor and a.approved)
     and coalesce((select (c.setting_value #>> '{}') >= (s.setting_value #>> '{}')
                     from public.system_settings s, public.system_settings c
                    where s.setting_key = 'direct_contact_since_terms_version' and c.setting_key = 'current_terms_version'
                      and coalesce(s.setting_value #>> '{}', '') <> ''), false);
$f$;

-- The four weeks of a plan are counted from two days ahead: every weekday is in each week once, and every time in them is more than 24 hours away.
create or replace function public.plan_first_day()
returns date language sql stable set search_path = public as $f$
  select (now() at time zone 'Africa/Johannesburg')::date + 2;
$f$;

-- Room in each of the four weeks: the days that have a free hour (a plan has at most one lesson a day), but never more than the tutor's maximum for that week
-- less the lessons already booked in it.
create or replace function public.tutor_plan_weeks(p_tutor uuid, p_from date)
returns table (week integer, week_from date, open_days integer, booked integer, week_limit integer, capacity integer)
language sql stable security definer set search_path = public as $f$
  with w as (
    select n as week, p_from + 7 * (n - 1) as week_from, coalesce((select s.week_limits[n] from public.tutor_plan_settings s where s.tutor_id = p_tutor), 3)::integer as week_limit
      from generate_series(1, 4) n
  ), c as (
    select w.week, w.week_from, w.week_limit,
      (select count(*)::integer from generate_series(0, 6) d
        where exists (select 1 from generate_series(0, 46) i
                       cross join lateral (select ((w.week_from + d) + make_interval(mins => i * 30)) at time zone 'Africa/Johannesburg' as at_time) t
                       where case when not public.tutor_hours_cover(p_tutor, extract(dow from w.week_from + d)::integer, i * 30, i * 30 + 60) then false
                                  when t.at_time < now() + interval '24 hours' then false
                                  else public.tutor_free_problem(p_tutor, t.at_time, 1, null) is null end)) as open_days,
      (select count(*)::integer from public.sessions s
        where s.tutor_id = p_tutor and s.status in ('pending_confirmation', 'scheduled', 'in_progress', 'completed')
          and (s.scheduled_start at time zone 'Africa/Johannesburg')::date between w.week_from and w.week_from + 6) as booked
      from w
  )
  select c.week, c.week_from, c.open_days, c.booked, c.week_limit, least(c.open_days, greatest(c.week_limit - c.booked, 0)) from c order by c.week;
$f$;

-- 4, 8 and 12 where there is room for them, and a package of exactly the room when that is another number. Nothing above the room.
create or replace function public.plan_sizes_for(p_capacity integer)
returns integer[] language sql immutable set search_path = public as $f$
  select coalesce(array_agg(distinct x order by x), '{}'::integer[]) from unnest(array[4, 8, 12, p_capacity]) x where x between 1 and p_capacity;
$f$;

-- The shape of a plan's dates: in order, one a day, inside the four weeks, no week above its room. null = fine, else the sentence to show.
create or replace function public.lesson_plan_dates_problem(p_tutor uuid, p_from date, p_starts timestamptz[])
returns text language plpgsql stable security definer set search_path = public as $f$
declare
  v_n integer := coalesce(cardinality(p_starts), 0);
  v_week record;
begin
  -- one plain list, counted from 1, with nothing missing (array_position itself fails on a list of lists, so the shape is checked first)
  if p_from is null or v_n < 1 or v_n > 28 or array_ndims(p_starts) <> 1 or array_lower(p_starts, 1) <> 1 then
    return 'Choose your lessons again.';
  end if;
  if array_position(p_starts, null) is not null or exists (select 1 from generate_series(2, v_n) i where p_starts[i] <= p_starts[i - 1]) then
    return 'Choose your lessons again.';
  end if;
  if exists (select 1 from unnest(p_starts) x where (x at time zone 'Africa/Johannesburg')::date not between p_from and p_from + 27) then
    return 'All the lessons of a plan fall within its 4 weeks. Reload this page and choose your times again.';
  end if;
  if (select count(distinct (x at time zone 'Africa/Johannesburg')::date) from unnest(p_starts) x) <> v_n then
    return 'A plan has at most one lesson a day. Choose a different day for each lesson.';
  end if;
  for v_week in select * from public.tutor_plan_weeks(p_tutor, p_from) loop
    if (select count(*) from unnest(p_starts) x where (x at time zone 'Africa/Johannesburg')::date between v_week.week_from and v_week.week_from + 6) > v_week.capacity then
      return format('There is room for %s %s in the week of %s. Reload this page and choose again.', v_week.capacity,
                    case when v_week.capacity = 1 then 'lesson' else 'lessons' end, to_char(v_week.week_from, 'FMDD FMMonth'));
    end if;
  end loop;
  return null;
end
$f$;

-- What the family chose on the agreement step. Only an approved tutor has anything to choose; the contact choice belongs to a parent or guardian.
create or replace function public.lesson_plan_choices_problem(p_tutor uuid, p_payer uuid, p_mode text, p_place text, p_contact text, p_detail text, p_need_contact boolean)
returns text language plpgsql stable security definer set search_path = public as $f$
declare
  v_parent boolean := exists (select 1 from public.profiles p where p.id = p_payer and p.role::text = 'parent');
begin
  if not public.tutor_contact_allowed(p_tutor) then
    if p_mode is not null or p_place is not null or p_contact is not null or p_detail is not null then
      return 'Lessons with this tutor are online and contact is through the parent or guardian. Reload this page and try again.';
    end if;
    return null;
  end if;
  if p_mode is null or p_mode not in ('online', 'in_person') then
    return 'Choose online or in person.';
  end if;
  if p_mode = 'in_person' and length(btrim(coalesce(p_place, ''))) not between 3 and 200 then
    return 'Say where the in-person lessons will be.';
  end if;
  if p_mode = 'online' and p_place is not null then
    return 'Choose online or in person again.';
  end if;
  if not p_need_contact then
    return null;
  end if;
  if not v_parent then
    if p_contact is not null or p_detail is not null then
      return 'Reload this page and try again.';
    end if;
    return null;
  end if;
  if p_contact is null or p_contact not in ('direct', 'parent') then
    return 'Choose how the tutor may contact the learner.';
  end if;
  if p_contact = 'direct' and length(btrim(coalesce(p_detail, ''))) not between 3 and 80 then
    return 'Give the number or app the tutor may use.';
  end if;
  if p_contact = 'parent' and p_detail is not null then
    return 'Choose how the tutor may contact the learner again.';
  end if;
  return null;
end
$f$;

revoke all on function public.tutor_plan_on(uuid) from public, anon, authenticated, service_role;
revoke all on function public.tutor_contact_allowed(uuid) from public, anon, authenticated, service_role;
revoke all on function public.plan_first_day() from public, anon, authenticated, service_role;
revoke all on function public.tutor_plan_weeks(uuid, date) from public, anon, authenticated, service_role;
revoke all on function public.plan_sizes_for(integer) from public, anon, authenticated, service_role;
revoke all on function public.lesson_plan_dates_problem(uuid, date, timestamptz[]) from public, anon, authenticated, service_role;
revoke all on function public.lesson_plan_choices_problem(uuid, uuid, text, text, text, text, boolean) from public, anon, authenticated, service_role;

-- 3. the tutor ---------------------------------------------------------------------------------------------------------------------------------------------------
create or replace function public.my_plan_settings()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare
  v_uid uuid := auth.uid();
  s public.tutor_plan_settings;
  v_from date := public.plan_first_day();
  v_weeks jsonb;
  v_capacity integer;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if not exists (select 1 from public.tutor_profiles tp where tp.id = v_uid) then
    return jsonb_build_object('is_tutor', false);
  end if;
  select * into s from public.tutor_plan_settings where tutor_id = v_uid;
  select jsonb_agg(jsonb_build_object('from', w.week_from, 'open_days', w.open_days, 'booked', w.booked, 'limit', w.week_limit, 'capacity', w.capacity) order by w.week),
         sum(w.capacity)::integer
    into v_weeks, v_capacity from public.tutor_plan_weeks(v_uid, v_from) w;
  return jsonb_build_object(
    'is_tutor', true,
    'page_on', exists (select 1 from public.tutor_public_profile x where x.tutor_id = v_uid and x.is_public)
               and exists (select 1 from public.tutor_profiles tp where tp.id = v_uid and tp.is_verified),
    'books_on_confirm', public.my_page_books_on_confirm(),
    'on', coalesce(s.is_on, false),
    'week_limits', to_jsonb(coalesce(s.week_limits, '{3,3,3,3}'::smallint[])),
    'weeks', v_weeks, 'capacity', v_capacity, 'sizes', to_jsonb(public.plan_sizes_for(v_capacity)),
    'contact_allowed', public.tutor_contact_allowed(v_uid),
    -- custom packages waiting for this tutor, and the accepted ones the family has not confirmed yet
    'requests', coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'status', r.status, 'learner', public.display_name_part(split_part(btrim(coalesce(p.full_name, '')), ' ', 1)),
                       'subject', r.subject_name, 'grade', r.grade_level, 'starts', to_jsonb(r.starts), 'price_rand', r.price_rand, 'mode', r.mode, 'place', r.place,
                       'expires_at', r.expires_at) order by r.asked_at)
        from public.lesson_plan_requests r left join public.profiles p on p.id = r.student_id
       where r.tutor_id = v_uid and r.status in ('asked', 'accepted') and r.expires_at > now()), '[]'::jsonb),
    -- plans with a lesson still to come: where, and how the parent allows contact (the number only while the tutor is approved and direct contact is allowed)
    'plans', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'learner', public.display_name_part(split_part(btrim(coalesce(pr.full_name, '')), ' ', 1)), 'subject', p.subject_name,
                       'upcoming', u.n, 'next_start', u.next_start, 'mode', p.mode, 'place', p.place, 'contact', p.contact_choice,
                       'contact_detail', case when p.contact_choice = 'direct' and public.tutor_contact_allowed(v_uid) then p.contact_detail end) order by u.next_start)
        from public.lesson_plans p
        cross join lateral (select count(*)::integer as n, min(x.scheduled_start) as next_start
                              from public.lesson_plan_lessons l join public.sessions x on x.id = l.session_id
                             where l.plan_id = p.id and x.status in ('pending_confirmation', 'scheduled', 'in_progress')
                               and x.scheduled_start + (x.duration_hours::float8 * interval '1 hour') > now()) u
        left join public.profiles pr on pr.id = p.student_id
       where p.tutor_id = v_uid and u.n > 0), '[]'::jsonb));
end
$f$;

create or replace function public.set_my_plan_settings(p_on boolean, p_week_limits integer[])
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if not exists (select 1 from public.tutor_profiles tp where tp.id = v_uid) then
    raise exception 'Only a tutor offers monthly plans' using errcode = '42501';
  end if;
  if p_on is null or coalesce(cardinality(p_week_limits), 0) <> 4 or array_ndims(p_week_limits) <> 1 then
    raise exception 'Give the most lessons for each of the 4 weeks, from 0 to 7.';
  end if;
  if array_position(p_week_limits, null) is not null or exists (select 1 from unnest(p_week_limits) x where x not between 0 and 7) then
    raise exception 'Give the most lessons for each of the 4 weeks, from 0 to 7.';
  end if;
  -- Switching off is always allowed. Switching on needs a page that books on confirm: a request that waits 48 hours to be accepted cannot make a dependable plan.
  if p_on and not public.my_page_books_on_confirm() then
    raise exception 'Monthly plans need a page where families book without asking you first. Switch your page on and accept the current Terms of Service first.';
  end if;
  insert into public.tutor_plan_settings (tutor_id, is_on, week_limits, updated_at)
  values (v_uid, p_on, array[p_week_limits[array_lower(p_week_limits, 1)], p_week_limits[array_lower(p_week_limits, 1) + 1],
                             p_week_limits[array_lower(p_week_limits, 1) + 2], p_week_limits[array_lower(p_week_limits, 1) + 3]]::smallint[], now())
  on conflict (tutor_id) do update set is_on = excluded.is_on, week_limits = excluded.week_limits, updated_at = now();
  return public.my_plan_settings();
end
$f$;

create or replace function public.answer_plan_request(p_request uuid, p_accept boolean)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v_uid uuid := auth.uid();
  r public.lesson_plan_requests;
  v_tutor text;
  v_code text;
  v_problem text;
  v_busy timestamptz;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  -- the tutor's row before the request's, the order a confirm takes them in
  perform 1 from public.tutor_profiles where id = v_uid for update;
  select * into r from public.lesson_plan_requests where id = p_request and tutor_id = v_uid for update;
  if not found or p_accept is null then
    raise exception 'That request is not yours, or does not exist.' using errcode = '42501';
  end if;
  if r.status <> 'asked' or r.expires_at <= now() then
    raise exception 'That request can no longer be answered.';
  end if;
  v_tutor := coalesce((select nullif(public.display_name_part(split_part(btrim(coalesce(full_name, '')), ' ', 1)), '') from public.profiles where id = v_uid), 'Your tutor');
  select c.code into v_code from public.promo_codes c where c.owner_tutor_id = v_uid and c.active limit 1;
  if p_accept then
    if not public.tutor_plan_on(v_uid) then
      raise exception 'Switch monthly plans on before you accept.';
    end if;
    v_problem := public.lesson_plan_dates_problem(v_uid, r.plan_from, r.starts);
    select min(x) into v_busy from unnest(r.starts) x where x < now() + interval '24 hours' or public.tutor_free_problem(v_uid, x, 1, null) is not null;
    if v_busy is not null then
      raise exception 'You cannot accept: % is no longer open. Decline, so the family can choose again.', to_char(v_busy at time zone 'Africa/Johannesburg', 'FMDy FMDD FMMon HH24:MI');
    end if;
    if v_problem is not null then
      raise exception 'You cannot accept: these lessons are more than your weeks have room for. Raise the weekly maximum, or decline.';
    end if;
    update public.lesson_plan_requests set status = 'accepted', answered_at = now(), expires_at = least(now() + interval '48 hours', r.starts[1] - interval '24 hours')
     where id = r.id;
    insert into public.notifications (profile_id, type, title, body)
    values (r.payer_id, 'plan_request_answered', v_tutor || ' accepted your custom package',
            format('Open %s''s page, tutorlage.com/t/%s, and press Confirm to book all %s lessons. Nothing is booked or charged until you do.', v_tutor, v_code, cardinality(r.starts)));
  else
    update public.lesson_plan_requests set status = 'declined', answered_at = now() where id = r.id;
    insert into public.notifications (profile_id, type, title, body)
    values (r.payer_id, 'plan_request_answered', v_tutor || ' cannot take your custom package',
            format('Nothing was booked or charged. You can choose again on %s''s page, tutorlage.com/t/%s.', v_tutor, v_code));
  end if;
  return public.my_plan_settings();
end
$f$;

-- 4. the family ----------------------------------------------------------------------------------------------------------------------------------------------------
-- Everything the booking page of one tutor needs about plans: the room in each week, the sizes, and this account's own requests and plans with the tutor.
create or replace function public.tutor_plan_offer(p_code text)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare
  v_uid uuid := auth.uid();
  v_tutor uuid;
  v_on boolean;
  v_from date := public.plan_first_day();
  v_weeks jsonb;
  v_capacity integer := 0;
  v_allowed boolean;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if public.public_tutor_page(p_code) is null then
    return null;
  end if;
  select pc.owner_tutor_id into v_tutor from public.promo_codes pc where pc.code = public.promo_normalise(p_code) and pc.owner_tutor_id is not null and pc.active limit 1;
  v_on := public.tutor_plan_on(v_tutor);
  v_allowed := public.tutor_contact_allowed(v_tutor);
  if v_on then
    select jsonb_agg(jsonb_build_object('from', w.week_from, 'capacity', w.capacity) order by w.week), sum(w.capacity)::integer
      into v_weeks, v_capacity from public.tutor_plan_weeks(v_tutor, v_from) w;
  end if;
  return jsonb_build_object(
    'on', v_on, 'from', v_from, 'weeks', coalesce(v_weeks, '[]'::jsonb), 'capacity', coalesce(v_capacity, 0),
    'sizes', to_jsonb(public.plan_sizes_for(coalesce(v_capacity, 0))), 'contact_allowed', v_allowed,
    'agreement_version', (select s.setting_value #>> '{}' from public.system_settings s
                           where s.setting_key = case when v_allowed then 'current_plan_agreement_version_visit' else 'current_plan_agreement_version' end),
    'requests', coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'status', case when r.status in ('asked', 'accepted') and r.expires_at <= now() then 'expired' else r.status end,
                       'student_id', r.student_id, 'learner', public.display_name_part(split_part(btrim(coalesce(p.full_name, '')), ' ', 1)),
                       'enrollment_id', r.enrollment_id, 'subject', r.subject_name, 'grade', r.grade_level, 'level_id', r.level_id, 'from', r.plan_from, 'starts', to_jsonb(r.starts), 'mode', r.mode,
                       'place', r.place, 'expires_at', r.expires_at) order by r.asked_at desc)
        from public.lesson_plan_requests r left join public.profiles p on p.id = r.student_id
       where r.payer_id = v_uid and r.tutor_id = v_tutor and r.status in ('asked', 'accepted', 'declined', 'expired') and r.asked_at > now() - interval '7 days'), '[]'::jsonb),
    'plans', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'learner', public.display_name_part(split_part(btrim(coalesce(pr.full_name, '')), ' ', 1)), 'subject', p.subject_name,
                       'upcoming', u.n, 'next_start', u.next_start, 'mode', p.mode, 'place', p.place, 'contact', p.contact_choice, 'contact_detail', p.contact_detail)
                       order by u.next_start)
        from public.lesson_plans p
        cross join lateral (select count(*)::integer as n, min(x.scheduled_start) as next_start
                              from public.lesson_plan_lessons l join public.sessions x on x.id = l.session_id
                             where l.plan_id = p.id and x.status in ('pending_confirmation', 'scheduled', 'in_progress')
                               and x.scheduled_start + (x.duration_hours::float8 * interval '1 hour') > now()) u
        left join public.profiles pr on pr.id = p.student_id
       where p.payer_id = v_uid and p.tutor_id = v_tutor and u.n > 0), '[]'::jsonb));
end
$f$;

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
create or replace function public.start_lesson_plan(p_student uuid, p_enrollment uuid, p_tutor uuid, p_level text, p_from date, p_starts timestamptz[], p_prices integer[],
                                                    p_reference text, p_agreement text, p_choices jsonb, p_request uuid)
returns uuid language plpgsql security definer set search_path = public as $f$
declare
  v_uid uuid := auth.uid();
  v_n integer := coalesce(cardinality(p_starts), 0);
  v_level text;
  v_name text;
  v_total integer;
  v_avail integer;
  v_capacity integer;
  v_subject text;
  v_grade text;
  v_problem text;
  q public.lesson_plan_requests;
  v_mode text := p_choices ->> 'mode';
  v_place text := nullif(btrim(coalesce(p_choices ->> 'place', '')), '');
  v_contact text := p_choices ->> 'contact';
  v_detail text := nullif(btrim(coalesce(p_choices ->> 'contact_detail', '')), '');
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if coalesce(current_setting('tutorlage.plan_confirm', true), '') <> coalesce(p_reference, '-') then
    raise exception 'Not allowed' using errcode = '42501';
  end if;
  -- The tutor's row first (the row finish_page_booking locks): a second family waits here and then sees these lessons. Then this account's row (the row a code
  -- use locks), so two plans of one account are counted one after the other.
  select current_sub_tier_id into v_level from public.tutor_profiles where id = p_tutor for update;
  perform 1 from public.profiles where id = v_uid for update;
  v_name := coalesce((select nullif(public.display_name_part(split_part(btrim(coalesce(full_name, '')), ' ', 1)), '') from public.profiles where id = p_tutor), 'This tutor');
  if v_level is null or not public.tutor_books_on_confirm(p_tutor) or not public.tutor_page_open_to(p_tutor, v_uid) then
    raise exception '% cannot be booked from this page right now. Reload the page and try again.', v_name;
  end if;
  if not public.tutor_plan_on(p_tutor) then
    raise exception '% does not offer monthly plans now. Reload this page and try again.', v_name;
  end if;
  if p_agreement is distinct from (select s.setting_value #>> '{}' from public.system_settings s
        where s.setting_key = case when public.tutor_contact_allowed(p_tutor) then 'current_plan_agreement_version_visit' else 'current_plan_agreement_version' end) then
    raise exception 'The plan agreement has changed. Reload this page and read it again before you confirm.';
  end if;
  if not public.can_book_for(p_student) then
    raise exception 'You can''t make this booking.' using errcode = '42501';
  end if;
  select e.subject_name, e.grade_level into v_subject, v_grade from public.student_subject_enrollments e where e.id = p_enrollment and e.student_id = p_student;
  if not found then
    raise exception 'Choose the subject and grade again.';
  end if;
  v_problem := public.lesson_plan_choices_problem(p_tutor, v_uid, v_mode, v_place, v_contact, v_detail, true);
  if v_problem is not null then
    raise exception '%', v_problem;
  end if;
  if coalesce(cardinality(p_prices), 0) <> v_n or array_ndims(p_prices) <> 1 or array_lower(p_prices, 1) <> 1 then
    raise exception 'Choose your lessons again.';
  end if;
  if array_position(p_prices, null) is not null or exists (select 1 from unnest(p_prices) x where x < 1) then
    raise exception 'Choose your lessons again.';
  end if;
  v_problem := public.lesson_plan_dates_problem(p_tutor, p_from, p_starts);
  if v_problem is not null then
    raise exception '%', v_problem;
  end if;
  if p_request is null then
    -- a size from the list, in the four weeks the page showed (a page left open over midnight is still accepted)
    if p_from < public.plan_first_day() - 1 or p_from > public.plan_first_day() then
      raise exception 'Reload this page and choose your times again.';
    end if;
    select sum(w.capacity)::integer into v_capacity from public.tutor_plan_weeks(p_tutor, p_from) w;
    if not (v_n = any (public.plan_sizes_for(v_capacity))) then
      raise exception '% does not offer a plan of % lessons now. Reload this page and try again.', v_name, v_n;
    end if;
  else
    -- a custom package: exactly what the tutor accepted
    select * into q from public.lesson_plan_requests where id = p_request and payer_id = v_uid for update;
    if not found or q.status <> 'accepted' or q.expires_at <= now() then
      raise exception 'That custom package is not waiting for your confirmation. Reload this page.';
    end if;
    if q.tutor_id <> p_tutor or q.student_id <> p_student or q.enrollment_id <> p_enrollment or q.level_id <> p_level or q.plan_from <> p_from or q.starts <> p_starts
       or q.mode is distinct from v_mode or q.place is distinct from v_place then
      raise exception 'That is not what % accepted. Reload this page and try again.', v_name;
    end if;
  end if;
  -- Credit for the WHOLE plan before anything is made. Each lesson's own hold is checked again, price by price.
  select sum(x)::integer into v_total from unnest(p_prices) x;
  select w.available_rand into v_avail from public.wallets w where w.profile_id = v_uid;
  v_avail := coalesce(v_avail, 0);
  if v_avail < v_total then
    raise exception 'Your credit has R%. These % lessons cost R%. Add R% or more.', v_avail, v_n, v_total, v_total - v_avail
      using errcode = '55000', detail = 'wallet_too_low', hint = (v_total - v_avail)::text;
  end if;
  insert into public.lesson_plans (payer_id, student_id, tutor_id, reference, lessons, custom, subject_name, grade_level, level_id, total_rand, agreement_version,
                                   mode, place, contact_choice, contact_detail, plan_from, first_start, last_start)
  values (v_uid, p_student, p_tutor, p_reference, v_n, p_request is not null, v_subject, v_grade, p_level, v_total, p_agreement,
          v_mode, v_place, v_contact, v_detail, p_from, p_starts[1], p_starts[v_n])
  returning id into v_id;
  if p_request is not null then
    update public.lesson_plan_requests set status = 'booked', plan_id = v_id where id = p_request;
  end if;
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
  v_how text;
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
  -- A notice stays after the parent changes the choice, so it carries no place and no number: those are read from the live list.
  v_how := case when p.mode = 'in_person' then ' These lessons are IN PERSON.' else '' end
        || case p.contact_choice when 'direct' then ' The parent allows direct contact.' when 'parent' then ' Contact is through the parent or guardian only.' else '' end
        || case when p.mode is not null then ' See the details under Teach.' else '' end;
  delete from public.notifications n where n.related_session_id = any (v_sessions) and n.type in ('session_booked', 'request_accepted');
  insert into public.notifications (profile_id, type, title, body, related_session_id)
  values (p.tutor_id, 'session_booked', 'A monthly plan was booked from your page',
          format('Booked: %s%s, %s lessons: %s (SAST).%s %s', v_learner, v_subject, p.lessons, v_when, v_how,
                 case when p.custom then 'This is the custom package you accepted.' else 'You do not need to accept them. If you cannot teach one, cancel it under Sessions.' end),
          v_first_session);
  insert into public.notifications (profile_id, type, title, body, related_session_id)
  select distinct x, 'request_accepted', format('Your %s lessons are booked', p.lessons),
         format('Your monthly plan with %s%s is booked: %s (SAST). R%s was taken from your credit. %s', v_tutor, v_subject, v_when, v_total,
                case when p.mode = 'in_person' then 'The lessons are in person. Open Sessions to see them.'
                     else 'Open Sessions to see the lessons and, closer to each time, the meeting link.' end),
         v_first_session
    from unnest(array[p.student_id, p.payer_id]) x;
end
$f$;

-- ONE step, run AS THE FAMILY so that every lesson passes the same row rule and insert checks as a single booking. Any refusal undoes the whole call: no plan,
-- no lesson, no hold, no code use. A second tap or a retry with the same reference gets the plan already made.
create or replace function public.confirm_lesson_plan(p_student uuid, p_enrollment uuid, p_tutor uuid, p_level text, p_from date, p_starts timestamptz[], p_prices integer[],
                                                      p_reference text, p_agreement text, p_choices jsonb default '{}'::jsonb, p_request uuid default null)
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
  v_plan := public.start_lesson_plan(p_student, p_enrollment, p_tutor, p_level, p_from, p_starts, p_prices, p_reference, p_agreement, coalesce(p_choices, '{}'::jsonb), p_request);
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

-- A CUSTOM PACKAGE: the family asks. Nothing is booked, held or charged. The family's credit must cover it when asking, and again when confirming.
create or replace function public.request_custom_plan(p_student uuid, p_enrollment uuid, p_tutor uuid, p_level text, p_from date, p_starts timestamptz[], p_price integer,
                                                      p_reference text, p_mode text default null, p_place text default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v_uid uuid := auth.uid();
  v_level text;
  v_name text;
  v_subject text;
  v_grade text;
  v_problem text;
  v_place text := nullif(btrim(coalesce(p_place, '')), '');
  v_avail integer;
  v_busy timestamptz;
  v_list integer;
  v_learner text;
  v_id uuid;
  v_when text;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if p_reference is null or p_reference !~ '^[A-Za-z0-9_-]{8,190}$' then
    raise exception 'A valid booking reference is required';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('lesson_plan_request:' || p_reference, 0));
  select id into v_id from public.lesson_plan_requests where payer_id = v_uid and reference = p_reference;
  if found then
    return jsonb_build_object('asked', true, 'request_id', v_id, 'already', true);
  end if;
  select current_sub_tier_id into v_level from public.tutor_profiles where id = p_tutor for update;
  v_name := coalesce((select nullif(public.display_name_part(split_part(btrim(coalesce(full_name, '')), ' ', 1)), '') from public.profiles where id = p_tutor), 'This tutor');
  if v_level is null or not public.tutor_page_open_to(p_tutor, v_uid) or not public.tutor_plan_on(p_tutor) then
    raise exception '% does not offer monthly plans now. Reload this page and try again.', v_name;
  end if;
  if v_level <> p_level then
    raise exception '%''s price or subjects have changed. Reload this page and try again.', v_name;
  end if;
  if not public.can_book_for(p_student) then
    raise exception 'You can''t make this booking.' using errcode = '42501';
  end if;
  if exists (select 1 from public.learner_tutor_choices where learner_id = p_student and tutor_id = p_tutor and choice = 'avoid') then
    raise exception 'You chose to try someone else instead of this tutor. Undo that under My tutors to ask for them again.';
  end if;
  select e.subject_name, e.grade_level into v_subject, v_grade from public.student_subject_enrollments e where e.id = p_enrollment and e.student_id = p_student;
  if not found or not exists (select 1 from public.tutor_subject_competencies c where c.tutor_id = p_tutor and c.verification_status = 'verified' and c.subject_name = v_subject) then
    raise exception '% cannot take that subject and grade. Choose another subject or grade.', v_name;
  end if;
  if exists (select 1 from public.lesson_plan_requests r where r.payer_id = v_uid and r.student_id = p_student and r.tutor_id = p_tutor
              and r.status in ('asked', 'accepted') and r.expires_at > now()) then
    raise exception 'You already have a custom package waiting with %. Cancel it first to ask for another.', v_name;
  end if;
  v_problem := public.lesson_plan_choices_problem(p_tutor, v_uid, p_mode, v_place, null, null, false);
  if v_problem is not null then
    raise exception '%', v_problem;
  end if;
  if p_from is null or p_from < public.plan_first_day() - 1 or p_from > public.plan_first_day() then
    raise exception 'Reload this page and choose your times again.';
  end if;
  v_problem := public.lesson_plan_dates_problem(p_tutor, p_from, p_starts);
  if v_problem is not null then
    raise exception '%', v_problem;
  end if;
  select min(x) into v_busy from unnest(p_starts) x where x < now() + interval '24 hours' or public.tutor_free_problem(p_tutor, x, 1, null) is not null;
  if v_busy is not null then
    raise exception using message = to_char(v_busy at time zone 'Africa/Johannesburg', 'FMDay FMDD FMMonth, HH24:MI') || ': ' || v_name || ' isn''t available at that time. Choose another time.',
      detail = 'lesson_plan_date:' || to_char(v_busy at time zone 'Africa/Johannesburg', 'YYYY-MM-DD HH24:MI');
  end if;
  -- the price shown is only a note for the tutor and the credit check: the lessons are priced again when they are booked
  select round(s.max_allowed_rate)::integer into v_list from public.sub_tier_definitions s where s.id = v_level;
  if p_price is null or p_price < 1 or p_price > v_list * cardinality(p_starts) then
    raise exception 'The price has changed. Reload this page and check it.';
  end if;
  select w.available_rand into v_avail from public.wallets w where w.profile_id = v_uid;
  v_avail := coalesce(v_avail, 0);
  if v_avail < p_price then
    raise exception 'Your credit has R%. These % lessons cost R%. Add R% or more.', v_avail, cardinality(p_starts), p_price, p_price - v_avail
      using errcode = '55000', detail = 'wallet_too_low', hint = (p_price - v_avail)::text;
  end if;
  insert into public.lesson_plan_requests (payer_id, student_id, tutor_id, enrollment_id, level_id, subject_name, grade_level, reference, plan_from, starts, price_rand, mode, place, expires_at)
  values (v_uid, p_student, p_tutor, p_enrollment, p_level, v_subject, v_grade, p_reference, p_from, p_starts, p_price, p_mode, v_place,
          least(now() + interval '48 hours', p_starts[1] - interval '24 hours'))
  returning id into v_id;
  v_learner := coalesce((select nullif(split_part(btrim(coalesce(full_name, '')), ' ', 1), '') from public.profiles where id = p_student), 'A learner');
  select string_agg(to_char(x at time zone 'Africa/Johannesburg', 'FMDy FMDD FMMon HH24:MI'), ', ' order by x) into v_when from unnest(p_starts) x;
  insert into public.notifications (profile_id, type, title, body)
  values (p_tutor, 'plan_request', 'A custom package request',
          format('%s (%s) asks for %s lessons: %s (SAST).%s Open Teach to accept or decline. Nothing is booked yet.', v_learner, v_subject, cardinality(p_starts), v_when,
                 case when p_mode = 'in_person' then ' In person: the place is under Teach.' else '' end));
  return jsonb_build_object('asked', true, 'request_id', v_id, 'already', false);
end
$f$;

create or replace function public.cancel_plan_request(p_request uuid)
returns void language plpgsql security definer set search_path = public as $f$
declare
  r public.lesson_plan_requests;
begin
  select * into r from public.lesson_plan_requests where id = p_request and payer_id = auth.uid() for update;
  if auth.uid() is null or not found then
    raise exception 'That request is not yours, or does not exist.' using errcode = '42501';
  end if;
  if r.status not in ('asked', 'accepted') then
    return;
  end if;
  update public.lesson_plan_requests set status = 'cancelled' where id = r.id;
  insert into public.notifications (profile_id, type, title, body)
  values (r.tutor_id, 'plan_request', 'A custom package request was cancelled', 'The family cancelled its custom package request. Nothing was booked.');
end
$f$;

-- The parent or guardian changes the contact choice at any time.
create or replace function public.set_plan_contact(p_plan uuid, p_contact text, p_detail text default null)
returns void language plpgsql security definer set search_path = public as $f$
declare
  p public.lesson_plans;
  v_detail text := nullif(btrim(coalesce(p_detail, '')), '');
begin
  select * into p from public.lesson_plans where id = p_plan and payer_id = auth.uid() for update;
  if auth.uid() is null or not found or p.contact_choice is null then
    raise exception 'That plan is not yours, or has no contact choice.' using errcode = '42501';
  end if;
  if p_contact is null or p_contact not in ('direct', 'parent') then
    raise exception 'Choose how the tutor may contact the learner.';
  end if;
  if p_contact = 'direct' and not public.tutor_contact_allowed(p.tutor_id) then
    raise exception 'Direct contact is not offered with this tutor now.';
  end if;
  if p_contact = 'direct' and length(coalesce(v_detail, '')) not between 3 and 80 then
    raise exception 'Give the number or app the tutor may use.';
  end if;
  update public.lesson_plans set contact_choice = p_contact, contact_detail = case when p_contact = 'direct' then v_detail end, contact_changed_at = now() where id = p.id;
  insert into public.notifications (profile_id, type, title, body)
  values (p.tutor_id, 'plan_request', 'A parent changed the contact choice',
          case when p_contact = 'direct' then 'A parent now allows direct contact with the learner. See the details under Teach.'
               else 'A parent now wants contact only through the parent or guardian. Do not contact the learner directly.' end);
end
$f$;

-- 5. who may have direct contact and teach in person: a super admin's decision, one tutor at a time ------------------------------------------------------------------
create or replace function public.admin_set_tutor_contact_approval(p_tutor uuid, p_approved boolean)
returns jsonb language plpgsql security definer set search_path = public as $f$
begin
  if auth.uid() is null or not public.settings_is_super_admin() then
    raise exception 'Super admins only' using errcode = '42501';
  end if;
  if p_approved is null or not exists (select 1 from public.tutor_profiles where id = p_tutor) then
    raise exception 'That tutor does not exist.' using errcode = '22023';
  end if;
  insert into public.tutor_contact_approvals (tutor_id, approved, changed_at, changed_by) values (p_tutor, p_approved, now(), auth.uid())
  on conflict (tutor_id) do update set approved = excluded.approved, changed_at = now(), changed_by = auth.uid();
  return jsonb_build_object('tutor_id', p_tutor, 'approved', p_approved, 'offered', public.tutor_contact_allowed(p_tutor));
end
$f$;

-- 6. the daily job: custom packages that ran out, and one notice a week before the last lesson of a plan ----------------------------------------------------------------
create or replace function public.send_lesson_plan_renewal_notices()
returns integer language plpgsql security definer set search_path = public as $f$
declare
  r record;
  v_sent integer := 0;
begin
  for r in
    update public.lesson_plan_requests q set status = 'expired' where q.status in ('asked', 'accepted') and q.expires_at <= now()
    returning q.payer_id, q.tutor_id
  loop
    insert into public.notifications (profile_id, type, title, body)
    select r.payer_id, 'plan_request_answered', 'Your custom package request ran out', 'Nothing was booked or charged. You can choose again on the tutor''s page.'
     where exists (select 1 from public.profiles a where a.id = r.payer_id);
  end loop;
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
       and public.tutor_plan_on(p.tutor_id)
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

do $rights$
declare
  f text;
begin
  foreach f in array array[
    'public.my_plan_settings()', 'public.set_my_plan_settings(boolean, integer[])', 'public.answer_plan_request(uuid, boolean)', 'public.tutor_plan_offer(text)',
    'public.lesson_plan_result(text)', 'public.start_lesson_plan(uuid, uuid, uuid, text, date, timestamptz[], integer[], text, text, jsonb, uuid)',
    'public.finish_lesson_plan(uuid, uuid[])', 'public.confirm_lesson_plan(uuid, uuid, uuid, text, date, timestamptz[], integer[], text, text, jsonb, uuid)',
    'public.request_custom_plan(uuid, uuid, uuid, text, date, timestamptz[], integer, text, text, text)', 'public.cancel_plan_request(uuid)',
    'public.set_plan_contact(uuid, text, text)', 'public.admin_set_tutor_contact_approval(uuid, boolean)'
  ] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end
$rights$;
revoke all on function public.send_lesson_plan_renewal_notices() from public, anon, authenticated, service_role;

-- 7. the tutor's page says that plans are offered; a lesson agreed to be in person is not reported as a tutor who has not joined the video room ----------------------------
do $patch$
declare
  e record;
  v_def text;
  v_hits integer;
begin
  for e in
    select * from (values
      ('public.public_tutor_page(text)',
       $o$'books_on_confirm', public.tutor_books_on_confirm(v_tutor),$o$,
       $n$'books_on_confirm', public.tutor_books_on_confirm(v_tutor), 'plans', public.tutor_plan_on(v_tutor),$n$),
      ('public.notify_tutor_not_joined()',
       $o$and se.meeting_url is null$o$,
       $n$and se.meeting_url is null
      and not exists (select 1 from public.lesson_plan_lessons pl join public.lesson_plans lp on lp.id = pl.plan_id where pl.session_id = se.id and lp.mode = 'in_person') -- MONTHLY PLANS in person$n$)
    ) as t(fn, old_text, new_text)
  loop
    v_def := replace(pg_get_functiondef(e.fn::regprocedure), E'\r\n', E'\n');
    if position(replace(e.new_text, E'\r\n', E'\n') in v_def) > 0 then
      continue;  -- already patched
    end if;
    v_hits := (length(v_def) - length(replace(v_def, e.old_text, ''))) / length(e.old_text);
    if v_hits <> 1 then
      raise exception 'monthly plans: % expected the old text once, found %', e.fn, v_hits;
    end if;
    execute replace(v_def, e.old_text, replace(e.new_text, E'\r\n', E'\n'));
  end loop;
end
$patch$;

select cron.schedule('lesson-plan-renewal', '15 5 * * *', 'select public.send_lesson_plan_renewal_notices();');
