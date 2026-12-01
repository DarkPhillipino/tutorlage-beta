-- 30 Nov 2026 (PM lines 123 and 124, CEO: "the discount codes will have to be set by the tutor and taken out of their commission, leaving our rates fixed practically
-- indefinitely ... a system that allows tutors to create their own discount codes"). PREPARED ONLY: it is switched off (setting tutor_codes_open) until the CEO says yes.
--
-- WHAT IT ADDS
--   1. A tutor page ADDRESS of its own (tutor_page_addresses), filled from today's codes, so a public page no longer depends on a discount code being active.
--   2. A tutor's OWN discount codes: the tutor chooses the size and the number of lessons; a family new to that tutor joins with the code; the discount comes
--      off that tutor's lessons only and out of the TUTOR'S SHARE only. Our commission stays on the list price. The share can never go below zero.
--   3. All limits are settings.
-- WHAT IT DOES NOT CHANGE: any commission rate; the existing Tutorlage-funded codes (they keep their size, lessons and who pays; they are still created for new
-- tutors); card payments (they carry no discount); the tutor bonus.
-- RULES (the Economist's section 4, the PM's settings): one discount per lesson (a Tutorlage code with lessons left goes first, and a tutor's code cannot be
-- joined meanwhile); joining closes at most 90 days after the code is set (renewable); lessons are used within 90 days of joining; switching a code off stops new
-- families only, families who joined keep what they were shown; a refunded lesson gives the use back; a same-day cancellation uses it and the tutor is paid the
-- discounted share.
-- Rollback: Drake/programmer/rollbacks/20261210100000_tutor_discount_codes_ROLLBACK.sql

-- 1. Settings --------------------------------------------------------------------------------------------------------------------------------------------
insert into public.system_settings (setting_key, setting_value, description) values
  ('tutor_codes_open', 'false'::jsonb, 'Tutors'' own discount codes: true lets tutors make codes and families join them. false hides them; families who already joined keep their discount.'),
  ('tutor_code_percents', '[5, 10, 15, 20]'::jsonb, 'Tutors'' own discount codes: the sizes a tutor can choose, in percent. A size above tutor_code_max_percent is not offered.'),
  ('tutor_code_max_percent', '20'::jsonb, 'Tutors'' own discount codes: the largest discount, in percent (never more than 30).'),
  ('tutor_code_max_lessons', '3'::jsonb, 'Tutors'' own discount codes: the most discounted lessons one family can get.'),
  ('tutor_code_join_days', '90'::jsonb, 'Tutors'' own discount codes: families can join a code for this many days after the tutor sets or renews it.'),
  ('tutor_code_use_days', '90'::jsonb, 'Tutors'' own discount codes: the discounted lessons must start within this many days of the family joining.'),
  ('tutor_code_max_active', '3'::jsonb, 'Tutors'' own discount codes: the most codes one tutor can have open at a time.')
on conflict (setting_key) do nothing;

create or replace function public.tutor_codes_open() returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select s.setting_value #>> '{}' from public.system_settings s where s.setting_key = 'tutor_codes_open') = 'true', false);
$$;

create or replace function public.tutor_code_percent_choices() returns integer[] language plpgsql stable security definer set search_path = public as $$
declare
  v_cap integer := least(greatest(public.wallet_int_setting('tutor_code_max_percent', 20), 0), 30);
  v_list jsonb;
  v_out integer[];
begin
  select s.setting_value into v_list from public.system_settings s where s.setting_key = 'tutor_code_percents';
  if v_list is null or jsonb_typeof(v_list) <> 'array' then
    v_list := '[5, 10, 15, 20]'::jsonb;
  end if;
  select coalesce(array_agg(distinct x::integer order by x::integer), '{}') into v_out
    from jsonb_array_elements_text(v_list) x
   where x ~ '^[0-9]{1,2}$' and x::integer between 1 and v_cap;
  return v_out;
end;
$$;

-- 2. The tutor page address --------------------------------------------------------------------------------------------------------------------------------
create table if not exists public.tutor_page_addresses (
  tutor_id uuid primary key references public.tutor_profiles (id) on delete cascade,
  address text not null unique check (address ~ '^[A-Z0-9][A-Z0-9_-]{2,31}$'),
  created_at timestamptz not null default now()
);
alter table public.tutor_page_addresses enable row level security;
revoke all on public.tutor_page_addresses from public, anon, authenticated;

insert into public.tutor_page_addresses (tutor_id, address)
select c.owner_tutor_id, upper(c.code) from public.promo_codes c where c.owner_tutor_id is not null
on conflict do nothing;

-- 3. A tutor's own codes, who joined them, and the lessons used ---------------------------------------------------------------------------------------------
create table if not exists public.tutor_discount_codes (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles (id) on delete cascade,
  code text not null unique check (code ~ '^[A-Z0-9][A-Z0-9_-]{2,31}$'),
  percent_off integer not null check (percent_off between 1 and 30),
  lessons integer not null check (lessons between 1 and 20),
  join_until timestamptz not null,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists tutor_discount_codes_tutor_idx on public.tutor_discount_codes (tutor_id);

-- The size and the number of lessons are copied at the moment of joining: a family keeps what it was shown.
create table if not exists public.tutor_discount_joins (
  id uuid primary key default gen_random_uuid(),
  code_id uuid not null references public.tutor_discount_codes (id) on delete cascade,
  tutor_id uuid not null,
  family_id uuid not null,
  percent_off integer not null check (percent_off between 1 and 30),
  lessons integer not null check (lessons between 1 and 20),
  joined_at timestamptz not null default now(),
  use_until timestamptz not null,
  constraint tutor_discount_joins_one_per_tutor unique (family_id, tutor_id)
);
create index if not exists tutor_discount_joins_code_idx on public.tutor_discount_joins (code_id);

create table if not exists public.tutor_discount_uses (
  id uuid primary key default gen_random_uuid(),
  join_id uuid not null references public.tutor_discount_joins (id) on delete cascade,
  request_id uuid not null,
  session_id uuid,
  list_rand integer not null check (list_rand > 0),
  amount_off integer not null check (amount_off > 0),
  created_at timestamptz not null default now(),
  returned_at timestamptz,
  returned_reason text check (length(returned_reason) <= 200),
  constraint tutor_discount_uses_request_key unique (request_id)
);
create index if not exists tutor_discount_uses_join_idx on public.tutor_discount_uses (join_id);

alter table public.tutor_discount_codes enable row level security;
alter table public.tutor_discount_joins enable row level security;
alter table public.tutor_discount_uses enable row level security;
revoke all on public.tutor_discount_codes, public.tutor_discount_joins, public.tutor_discount_uses from public, anon, authenticated;

-- The part of a lesson's discount that the tutor pays (0, or the whole discount). promo_discount_rand stays the discount the family got.
alter table public.session_requests add column if not exists tutor_discount_rand integer not null default 0 check (tutor_discount_rand >= 0);
alter table public.sessions add column if not exists tutor_discount_rand integer not null default 0 check (tutor_discount_rand >= 0);

-- 4. One code space: a tutor's discount code is never another code or a page address ------------------------------------------------------------------------
create or replace function public.guard_code_space() returns trigger language plpgsql security definer set search_path = public as $$
declare
  v text := upper(btrim(to_jsonb(new) ->> (case when tg_table_name = 'tutor_page_addresses' then 'address' else 'code' end)));
  v_owner uuid;
begin
  perform pg_advisory_xact_lock(hashtextextended('code_space:' || coalesce(v, ''), 0));
  if tg_table_name = 'tutor_discount_codes' then
    if exists (select 1 from public.promo_codes c where upper(c.code) = v) or exists (select 1 from public.tutor_page_addresses a where a.address = v) then
      raise exception 'That code is taken. Choose another.' using errcode = '23505';
    end if;
    return new;
  end if;
  if exists (select 1 from public.tutor_discount_codes d where d.code = v) then
    raise exception 'That code is taken. Choose another.' using errcode = '23505';
  end if;
  v_owner := (to_jsonb(new) ->> (case when tg_table_name = 'tutor_page_addresses' then 'tutor_id' else 'owner_tutor_id' end))::uuid;
  if tg_table_name = 'promo_codes' then
    if exists (select 1 from public.tutor_page_addresses a where a.address = v and a.tutor_id is distinct from v_owner) then
      raise exception 'That code is taken. Choose another.' using errcode = '23505';
    end if;
  elsif exists (select 1 from public.promo_codes c where upper(c.code) = v and c.owner_tutor_id is distinct from v_owner) then
    raise exception 'That code is taken. Choose another.' using errcode = '23505';
  end if;
  return new;
end;
$$;

drop trigger if exists guard_code_space on public.tutor_discount_codes;
create trigger guard_code_space before insert or update of code on public.tutor_discount_codes for each row execute function public.guard_code_space();
drop trigger if exists guard_code_space on public.promo_codes;
create trigger guard_code_space before insert or update of code, owner_tutor_id on public.promo_codes for each row execute function public.guard_code_space();
drop trigger if exists guard_code_space on public.tutor_page_addresses;
create trigger guard_code_space before insert or update on public.tutor_page_addresses for each row execute function public.guard_code_space();

-- A tutor who is given a Tutorlage code (as every approved tutor is today) gets the same word as the page address.
create or replace function public.page_address_from_code() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.owner_tutor_id is not null then
    insert into public.tutor_page_addresses (tutor_id, address) values (new.owner_tutor_id, upper(new.code)) on conflict (tutor_id) do nothing;
  end if;
  return null;
end;
$$;
drop trigger if exists page_address_from_code on public.promo_codes;
create trigger page_address_from_code after insert or update of owner_tutor_id on public.promo_codes for each row execute function public.page_address_from_code();

create or replace function public.tutor_by_page_address(p_address text) returns uuid language sql stable security definer set search_path = public as $$
  select a.tutor_id from public.tutor_page_addresses a where a.address = public.promo_normalise(p_address);
$$;

-- The tutor's address, made from the tutor's name when there is none (so a page does not need a code).
create or replace function public.ensure_tutor_page_address(p_tutor uuid) returns text language plpgsql security definer set search_path = public as $$
declare
  v text;
  v_base text;
  v_try text;
  v_i integer := 0;
begin
  perform pg_advisory_xact_lock(hashtextextended('tutor_page_address:' || p_tutor::text, 0));
  select a.address into v from public.tutor_page_addresses a where a.tutor_id = p_tutor;
  if found then
    return v;
  end if;
  v_base := public.tutor_code_candidate(coalesce(public.tutor_chosen_code_name(p_tutor),
              (select split_part(btrim(coalesce(p.full_name, '')), ' ', 1) from public.profiles p where p.id = p_tutor), 'Tutor'));
  while v_i < 200 loop
    v_try := case when v_i = 0 then v_base when v_i < 100 then left(v_base, 29) || v_i::text else left(v_base, 24) || floor(random() * 90000 + 10000)::integer::text end;
    begin
      insert into public.tutor_page_addresses (tutor_id, address) values (p_tutor, v_try);
      return v_try;
    exception when unique_violation then
      v_i := v_i + 1;
    end;
  end loop;
  return null;
end;
$$;

-- 5. Taking a use (called where the money is put on hold) --------------------------------------------------------------------------------------------------
create or replace function public.tutor_discount_waiting(p_family uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.tutor_discount_joins j
                  where j.family_id = p_family and now() <= j.use_until
                    and (select count(*) from public.tutor_discount_uses u where u.join_id = j.id and u.returned_at is null) < j.lessons);
$$;

-- Only a request addressed to the tutor whose code the family joined; never an open request. Returns the rand off (0 = none). The caller (promo_take_use) has
-- locked the payer's row, so requests sent at the same moment are counted one after the other.
create or replace function public.tutor_discount_take(p_request uuid, p_payer uuid, p_list integer) returns integer language plpgsql security definer set search_path = public as $$
declare
  r record;
  j public.tutor_discount_joins;
  v_existing integer;
  v_pct numeric;
  v_off integer;
begin
  if p_list is null or p_list < 1 then
    return 0;
  end if;
  select q.requested_tutor_id, q.requested_start into r from public.session_requests q where q.id = p_request;
  if r.requested_tutor_id is null then
    return 0;
  end if;
  select u.amount_off into v_existing from public.tutor_discount_uses u where u.request_id = p_request and u.returned_at is null;
  if found then
    return v_existing;
  end if;
  select * into j from public.tutor_discount_joins x where x.family_id = p_payer and x.tutor_id = r.requested_tutor_id for update;
  if not found or now() > j.use_until or r.requested_start > j.use_until
     or (select count(*) from public.tutor_discount_uses u where u.join_id = j.id and u.returned_at is null) >= j.lessons then
    return 0;
  end if;
  v_pct := public.request_commission_pct(p_request, (select tp.current_tier_id from public.tutor_profiles tp where tp.id = r.requested_tutor_id));
  if v_pct is null then
    return 0;
  end if;
  -- never more than the tutor's share: our commission, on the list price, stays whole
  v_off := least(p_list - public.promo_paid_rand(p_list, j.percent_off), p_list - round(p_list * v_pct / 100)::integer);
  if v_off < 1 or p_list - v_off < 1 then
    return 0;
  end if;
  insert into public.tutor_discount_uses (join_id, request_id, list_rand, amount_off) values (j.id, p_request, p_list, v_off);
  update public.session_requests set tutor_discount_rand = v_off where id = p_request;
  return v_off;
end;
$$;

-- 6. The family: join a code, and see the price before confirming -------------------------------------------------------------------------------------------
create or replace function public.join_tutor_code(p_code text, p_tutor uuid default null) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_norm text := public.promo_normalise(p_code);
  v_key text := public.promo_attempt_key();
  v_role text;
  c public.tutor_discount_codes;
  j public.tutor_discount_joins;
  v_name text;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select p.role::text into v_role from public.profiles p where p.id = v_uid for update;
  if v_role is null or v_role not in ('parent', 'student') then
    return jsonb_build_object('joined', false, 'reason', 'not_eligible');
  end if;
  if v_norm is null then
    return jsonb_build_object('joined', false, 'reason', 'invalid');
  end if;
  if public.promo_attempts_blocked(v_key) then
    return jsonb_build_object('joined', false, 'reason', 'limited');
  end if;
  select * into c from public.tutor_discount_codes d where d.code = v_norm for update;
  if not found or (p_tutor is not null and c.tutor_id <> p_tutor) then
    insert into public.promo_code_attempts (bucket) values (v_key);
    return jsonb_build_object('joined', false, 'reason', case when c.id is null then 'invalid' else 'other_tutor' end);
  end if;
  v_name := coalesce((select nullif(public.display_name_part(split_part(btrim(coalesce(p.full_name, '')), ' ', 1)), '') from public.profiles p where p.id = c.tutor_id), 'this tutor');
  select * into j from public.tutor_discount_joins x where x.family_id = v_uid and x.tutor_id = c.tutor_id;
  if found then
    return jsonb_build_object('joined', true, 'already', true, 'percent', j.percent_off, 'lessons', j.lessons, 'until', j.use_until, 'first_name', v_name,
             'left', case when now() > j.use_until then 0 else greatest(j.lessons - (select count(*) from public.tutor_discount_uses u where u.join_id = j.id and u.returned_at is null), 0) end);
  end if;
  if not public.tutor_codes_open() or not c.active or now() >= c.join_until or not (c.percent_off <= any (public.tutor_code_percent_choices()))
     or not exists (select 1 from public.tutor_profiles tp where tp.id = c.tutor_id and tp.is_verified) then
    return jsonb_build_object('joined', false, 'reason', 'closed', 'first_name', v_name);
  end if;
  if c.tutor_id = v_uid then
    return jsonb_build_object('joined', false, 'reason', 'self');
  end if;
  -- new to this tutor: no lesson held, done or coming with this tutor for this account or for a learner it books for
  if exists (select 1 from public.sessions s where s.tutor_id = c.tutor_id and s.status not in ('cancelled_by_tutor', 'cancelled_by_student')
              and (s.booked_by_profile_id = v_uid or s.student_id = v_uid or public.can_book_for(s.student_id)))
     or exists (select 1 from public.late_cancellations l where l.tutor_id = c.tutor_id and l.payer_id = v_uid and l.excused_at is null) then
    return jsonb_build_object('joined', false, 'reason', 'not_new', 'first_name', v_name);
  end if;
  if exists (select 1 from public.promo_quote_row(v_uid, 1000)) then
    return jsonb_build_object('joined', false, 'reason', 'has_discount', 'first_name', v_name);
  end if;
  insert into public.tutor_discount_joins (code_id, tutor_id, family_id, percent_off, lessons, use_until)
  values (c.id, c.tutor_id, v_uid, c.percent_off, c.lessons, now() + make_interval(days => greatest(public.wallet_int_setting('tutor_code_use_days', 90), 1)))
  returning * into j;
  return jsonb_build_object('joined', true, 'already', false, 'percent', j.percent_off, 'lessons', j.lessons, 'until', j.use_until, 'first_name', v_name, 'left', j.lessons);
end;
$$;

-- What the signed-in person would pay a given tutor for a price (whole rands): a Tutorlage code with lessons left first (as my_promo_quote answers), otherwise
-- the tutor's own code this person joined. Same shape as my_promo_quote, plus where it comes from and, for a tutor's code, the last day a lesson can start.
create or replace function public.my_lesson_discount(p_tutor uuid, p_list_rand integer) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  q record;
  j public.tutor_discount_joins;
  v_used integer;
  v_pct numeric;
  v_off integer;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select * into q from public.promo_quote_row(v_uid, p_list_rand);
  if q.q_code_id is not null then
    return jsonb_build_object('applies', true, 'source', 'tutorlage', 'percent', q.q_percent, 'list_rand', p_list_rand, 'discount_rand', q.q_discount, 'pay_rand', q.q_pay,
                              'lesson_number', q.q_lesson, 'lessons', q.q_lessons);
  end if;
  select * into j from public.tutor_discount_joins x where x.family_id = v_uid and x.tutor_id = p_tutor;
  if not found or now() > j.use_until or p_list_rand is null or p_list_rand < 1 then
    return jsonb_build_object('applies', false);
  end if;
  select count(*)::integer into v_used from public.tutor_discount_uses u where u.join_id = j.id and u.returned_at is null;
  select s.commission_rate_pct into v_pct from public.tutor_profiles tp join public.sub_tier_definitions s on s.id = tp.current_sub_tier_id where tp.id = p_tutor;
  if v_used >= j.lessons or v_pct is null then
    return jsonb_build_object('applies', false);
  end if;
  v_off := least(p_list_rand - public.promo_paid_rand(p_list_rand, j.percent_off), p_list_rand - round(p_list_rand * v_pct / 100)::integer);
  if v_off < 1 or p_list_rand - v_off < 1 then
    return jsonb_build_object('applies', false);
  end if;
  return jsonb_build_object('applies', true, 'source', 'tutor', 'percent', j.percent_off, 'list_rand', p_list_rand, 'discount_rand', v_off, 'pay_rand', p_list_rand - v_off,
                            'lesson_number', v_used + 1, 'lessons', j.lessons, 'until', j.use_until);
end;
$$;

-- 7. The tutor: see, make, renew and switch off ------------------------------------------------------------------------------------------------------------
create or replace function public.my_discount_codes() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  t record;
  v_choices integer[] := public.tutor_code_percent_choices();
  v_comm integer;
  v_price integer;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select tp.is_verified, s.max_allowed_rate, s.commission_rate_pct into t
    from public.tutor_profiles tp left join public.sub_tier_definitions s on s.id = tp.current_sub_tier_id where tp.id = v_uid;
  if not found then
    return jsonb_build_object('is_tutor', false, 'open', false);
  end if;
  v_price := round(t.max_allowed_rate)::integer;
  v_comm := round(v_price * t.commission_rate_pct / 100)::integer;
  return jsonb_build_object(
    'is_tutor', true,
    'open', public.tutor_codes_open(),
    'can_make', coalesce(t.is_verified, false) and v_price is not null and v_comm is not null,
    'percents', to_jsonb(v_choices),
    'max_lessons', greatest(public.wallet_int_setting('tutor_code_max_lessons', 3), 1),
    'join_days', greatest(public.wallet_int_setting('tutor_code_join_days', 90), 1),
    'use_days', greatest(public.wallet_int_setting('tutor_code_use_days', 90), 1),
    'max_open', greatest(public.wallet_int_setting('tutor_code_max_active', 3), 0),
    'price_rand', v_price,
    'share_rand', v_price - v_comm,
    'preview', coalesce((select jsonb_agg(jsonb_build_object('percent', p.pct, 'family_pays', v_price - d.off, 'discount_rand', d.off, 'you_receive', v_price - v_comm - d.off) order by p.pct)
                  from unnest(v_choices) p(pct)
                  cross join lateral (select greatest(least(v_price - public.promo_paid_rand(v_price, p.pct), v_price - v_comm), 0) as off) d
                 where v_price is not null and v_comm is not null), '[]'::jsonb),
    'codes', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'code', c.code, 'percent', c.percent_off, 'lessons', c.lessons, 'join_until', c.join_until,
                         'state', case when not c.active then 'off' when now() >= c.join_until or not (c.percent_off <= any (v_choices)) then 'closed' else 'open' end,
                         'families', (select count(*) from public.tutor_discount_joins j where j.code_id = c.id),
                         'lessons_used', (select count(*) from public.tutor_discount_uses u join public.tutor_discount_joins j on j.id = u.join_id where j.code_id = c.id and u.returned_at is null),
                         'discount_rand', coalesce((select sum(u.amount_off) from public.tutor_discount_uses u join public.tutor_discount_joins j on j.id = u.join_id where j.code_id = c.id and u.returned_at is null), 0)
                       ) order by c.created_at desc)
                  from public.tutor_discount_codes c where c.tutor_id = v_uid), '[]'::jsonb));
end;
$$;

create or replace function public.tutor_open_code_count(p_tutor uuid, p_except uuid default null) returns integer language sql stable security definer set search_path = public as $$
  select count(*)::integer from public.tutor_discount_codes c
   where c.tutor_id = p_tutor and c.active and now() < c.join_until and c.id is distinct from p_except;
$$;

create or replace function public.create_discount_code(p_code text, p_percent integer, p_lessons integer) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_norm text := public.promo_normalise(p_code);
  v_max integer := greatest(public.wallet_int_setting('tutor_code_max_lessons', 3), 1);
  v_open integer := greatest(public.wallet_int_setting('tutor_code_max_active', 3), 0);
  v_ok boolean;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select coalesce(tp.is_verified, false) and tp.current_sub_tier_id is not null into v_ok from public.tutor_profiles tp where tp.id = v_uid for update;
  if v_ok is null then
    raise exception 'Only a tutor can make a code.' using errcode = '42501';
  end if;
  if not public.tutor_codes_open() then
    raise exception 'Tutor codes are not open.' using errcode = '55000';
  end if;
  if not v_ok then
    raise exception 'You can make a code once you are approved.' using errcode = '55000';
  end if;
  if v_norm is null then
    raise exception 'A code is 3 to 32 letters or numbers, with no spaces.' using errcode = '22023';
  end if;
  if p_percent is null or not (p_percent = any (public.tutor_code_percent_choices())) then
    raise exception 'Choose one of the discounts offered.' using errcode = '22023';
  end if;
  if p_lessons is null or p_lessons < 1 or p_lessons > v_max then
    raise exception 'Choose 1 to % lessons.', v_max using errcode = '22023';
  end if;
  if public.tutor_open_code_count(v_uid) >= v_open then
    raise exception 'You can have % open codes at a time. Switch one off first.', v_open using errcode = '55000';
  end if;
  begin
    insert into public.tutor_discount_codes (tutor_id, code, percent_off, lessons, join_until)
    values (v_uid, v_norm, p_percent, p_lessons, now() + make_interval(days => greatest(public.wallet_int_setting('tutor_code_join_days', 90), 1)));
  exception when unique_violation then
    raise exception 'That code is taken. Choose another.' using errcode = '23505';
  end;
  return public.my_discount_codes();
end;
$$;

create or replace function public.change_discount_code(p_id uuid, p_action text) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  c public.tutor_discount_codes;
  v_open integer := greatest(public.wallet_int_setting('tutor_code_max_active', 3), 0);
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  perform 1 from public.tutor_profiles where id = v_uid for update;
  select * into c from public.tutor_discount_codes d where d.id = p_id and d.tutor_id = v_uid for update;
  if not found or p_action is null or p_action not in ('off', 'renew') then
    raise exception 'That code is not yours, or does not exist.' using errcode = '42501';
  end if;
  if p_action = 'off' then
    update public.tutor_discount_codes set active = false, updated_at = now() where id = c.id;
  else
    if not public.tutor_codes_open() or not exists (select 1 from public.tutor_profiles tp where tp.id = v_uid and tp.is_verified) then
      raise exception 'Tutor codes are not open.' using errcode = '55000';
    end if;
    if not (c.percent_off = any (public.tutor_code_percent_choices())) or c.lessons > greatest(public.wallet_int_setting('tutor_code_max_lessons', 3), 1) then
      raise exception 'This discount is no longer offered. Make a new code.' using errcode = '55000';
    end if;
    if public.tutor_open_code_count(v_uid, c.id) >= v_open then
      raise exception 'You can have % open codes at a time. Switch one off first.', v_open using errcode = '55000';
    end if;
    update public.tutor_discount_codes set active = true, join_until = now() + make_interval(days => greatest(public.wallet_int_setting('tutor_code_join_days', 90), 1)), updated_at = now()
     where id = c.id;
  end if;
  return public.my_discount_codes();
end;
$$;

-- Requests waiting for this tutor that carry the tutor's own discount, so the Teach screen shows the right amount.
create or replace function public.my_request_discounts() returns table (request_id uuid, discount_rand integer) language sql stable security definer set search_path = public as $$
  select r.id, r.tutor_discount_rand from public.session_requests r
   where r.requested_tutor_id = auth.uid() and r.tutor_id is null and r.status = 'pending' and r.tutor_discount_rand > 0;
$$;

revoke all on function public.tutor_codes_open(), public.tutor_code_percent_choices(), public.guard_code_space(), public.page_address_from_code(),
  public.tutor_by_page_address(text), public.ensure_tutor_page_address(uuid), public.tutor_discount_waiting(uuid), public.tutor_discount_take(uuid, uuid, integer),
  public.tutor_open_code_count(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function public.join_tutor_code(text, uuid), public.my_lesson_discount(uuid, integer), public.my_discount_codes(), public.create_discount_code(text, integer, integer),
  public.change_discount_code(uuid, text), public.my_request_discounts() from public, anon;
grant execute on function public.join_tutor_code(text, uuid), public.my_lesson_discount(uuid, integer), public.my_discount_codes(), public.create_discount_code(text, integer, integer),
  public.change_discount_code(uuid, text), public.my_request_discounts() to authenticated;

-- 8. PATCHES to what exists (each in place; the old words must occur exactly once, spacing aside, or the file stops and changes nothing; a re-run is a no-op) --
create or replace function public.tutor_codes_patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
declare
  v_def text := replace(pg_get_functiondef(p_fn), E'\r\n', E'\n');
  v_new text := btrim(replace(p_new, E'\r\n', E'\n'), E' \n');
  -- the old words, where any run of spaces or line breaks matches any other (the stored text of a function differs in its line breaks)
  v_find text := regexp_replace(regexp_replace(btrim(replace(p_old, E'\r\n', E'\n'), E' \n'), '([].^$*+?(){}|\\[])', '\\\1', 'g'), '\s+', '\\s+', 'g');
  v_n integer;
begin
  if position(v_new in v_def) > 0 then
    return;
  end if;
  select count(*)::integer into v_n from regexp_matches(v_def, v_find, 'g');
  if v_n <> 1 then
    raise exception 'tutor codes: % : expected once, found % : %', p_fn, v_n, p_old;
  end if;
  execute regexp_replace(v_def, v_find, replace(v_new, '\', '\\'));
end;
$$;
revoke all on function public.tutor_codes_patch(regprocedure, text, text) from public, anon, authenticated, service_role;

-- 8a. the money
select public.tutor_codes_patch('public.promo_take_use(uuid,uuid,integer)',
$o$  if q.q_code_id is null then
    return 0;
  end if;$o$,
$n$  if q.q_code_id is null then
    return public.tutor_discount_take(p_request, p_payer, p_list);  -- TUTOR CODES: no Tutorlage discount on this lesson, so the tutor's own, if joined
  end if;$n$);

select public.tutor_codes_patch('public.create_wallet_session(uuid,uuid,integer)',
$o$  v_price := v_req.wallet_hold_rand;$o$,
$n$  if v_req.tutor_discount_rand > 0 and v_req.requested_tutor_id is distinct from p_tutor_id then  -- TUTOR CODES: only that tutor's lessons
    raise exception 'Another tutor already accepted this request, or it is no longer available.';
  end if;
  v_price := v_req.wallet_hold_rand;$n$);
select public.tutor_codes_patch('public.create_wallet_session(uuid,uuid,integer)',
$o$wallet_paid, promo_discount_rand /* PROMO CODES session 5 (CEO, 5 Nov 2026) */$o$,
$n$wallet_paid, promo_discount_rand /* PROMO CODES session 5 (CEO, 5 Nov 2026) */, tutor_discount_rand$n$);
select public.tutor_codes_patch('public.create_wallet_session(uuid,uuid,integer)',
$o$v_list - v_comm /* PROMO CODES session 4$o$,
$n$greatest(v_list - v_comm - v_req.tutor_discount_rand, 0) /* TUTOR CODES: the tutor's own code comes out of the tutor's share */ /* PROMO CODES session 4$n$);
select public.tutor_codes_patch('public.create_wallet_session(uuid,uuid,integer)',
$o$coalesce(v_req.promo_discount_rand, 0) /* PROMO CODES session 6 (CEO, 5 Nov 2026) */$o$,
$n$coalesce(v_req.promo_discount_rand, 0) /* PROMO CODES session 6 (CEO, 5 Nov 2026) */, v_req.tutor_discount_rand$n$);

select public.tutor_codes_patch('public.wallet_credit_tutor()',
$o$(r.wallet_hold_rand + coalesce(r.promo_discount_rand, 0) - r.commission_amount /* PROMO CODES credit (CEO, 5 Nov 2026) */)$o$,
$n$greatest(r.wallet_hold_rand + coalesce(r.promo_discount_rand, 0) - r.commission_amount - r.tutor_discount_rand, 0) /* TUTOR CODES credit */ /* PROMO CODES credit (CEO, 5 Nov 2026) */$n$);

select public.tutor_codes_patch('public.late_cancel_pay_due()',
$o$(r.wallet_hold_rand + coalesce(r.promo_discount_rand, 0) - r.commission_amount)::numeric$o$,
$n$greatest(r.wallet_hold_rand + coalesce(r.promo_discount_rand, 0) - r.commission_amount - r.tutor_discount_rand, 0)::numeric$n$);

select public.tutor_codes_patch('public.promo_return_use()',
$o$   where request_id = new.id and returned_at is null;
  return new;$o$,
$n$   where request_id = new.id and returned_at is null;
  update public.tutor_discount_uses
     set returned_at = now(), returned_reason = left(new.status || ' / ' || new.payment_status, 200)
   where request_id = new.id and returned_at is null;  -- TUTOR CODES
  return new;$n$);

select public.tutor_codes_patch('public.promo_use_link_session()',
$o$update public.promo_code_uses set session_id = new.resulting_session_id where request_id = new.id and session_id is null;$o$,
$n$update public.promo_code_uses set session_id = new.resulting_session_id where request_id = new.id and session_id is null;
  update public.tutor_discount_uses set session_id = new.resulting_session_id where request_id = new.id and session_id is null;  -- TUTOR CODES$n$);

select public.tutor_codes_patch('public.guard_promo_flags()',
$o$new.promo_discount_rand := case when tg_op = 'INSERT' then 0 else old.promo_discount_rand end;$o$,
$n$new.promo_discount_rand := case when tg_op = 'INSERT' then 0 else old.promo_discount_rand end;
  new.tutor_discount_rand := case when tg_op = 'INSERT' then 0 else old.tutor_discount_rand end;  -- TUTOR CODES: only the server sets it$n$);

-- 8b. one discount at a time: a Tutorlage code is not added to an account that has a tutor's discount waiting
select public.tutor_codes_patch('public.attach_my_promo_code(text)',
$o$  if p.created_at < now() - interval '24 hours' then$o$,
$n$  if public.tutor_discount_waiting(v_uid) then  -- TUTOR CODES
    return jsonb_build_object('attached', false, 'reason', 'already_has_code');
  end if;
  if p.created_at < now() - interval '24 hours' then$n$);
select public.tutor_codes_patch('public.admin_attach_promo_code(text,text,text)',
$o$  update public.profiles set promo_code_id = c.id, promo_code_entered = c.code$o$,
$n$  if public.tutor_discount_waiting(p.id) then  -- TUTOR CODES
    raise exception 'This account has a tutor''s own discount waiting. Only one discount applies at a time.' using errcode = '55000';
  end if;
  update public.profiles set promo_code_id = c.id, promo_code_entered = c.code$n$);

-- a tutor's code typed into the sign-up box is told where it belongs, not "unknown"
select public.tutor_codes_patch('public.check_promo_code(text)',
$o$  c := public.promo_find_open_code(v_norm);
  if c.id is null then$o$,
$n$  c := public.promo_find_open_code(v_norm);
  if c.id is null and public.tutor_codes_open() and exists (select 1 from public.tutor_discount_codes d where d.code = v_norm and d.active and now() < d.join_until) then
    return jsonb_build_object('valid', false, 'tutor_code', true);  -- TUTOR CODES
  end if;
  if c.id is null then$n$);

-- 8c. the tutor page is found by its address, not by a code
select public.tutor_codes_patch('public.public_tutor_page(text)',
$o$select pc.owner_tutor_id, pc.code into v_tutor, v_code from public.promo_codes pc where pc.code = public.promo_normalise(p_code) and pc.owner_tutor_id is not null and pc.active limit 1;$o$,
$n$select a.tutor_id, a.address into v_tutor, v_code from public.tutor_page_addresses a where a.address = public.promo_normalise(p_code);$n$);
select public.tutor_codes_patch('public.tutor_booking_page(text)',
$o$(select pc.owner_tutor_id from public.promo_codes pc where pc.code = v_page ->> 'code' and pc.owner_tutor_id is not null limit 1)$o$,
$n$public.tutor_by_page_address(v_page ->> 'code'),
    'own_codes', public.tutor_codes_open() and public.tutor_open_code_count(public.tutor_by_page_address(v_page ->> 'code')) > 0$n$);  -- the booking page offers the code box only then
select public.tutor_codes_patch('public.tutor_plan_offer(text)',
$o$select pc.owner_tutor_id into v_tutor from public.promo_codes pc where pc.code = public.promo_normalise(p_code) and pc.owner_tutor_id is not null and pc.active limit 1;$o$,
$n$v_tutor := public.tutor_by_page_address(p_code);$n$);
select public.tutor_codes_patch('public.tutor_page_times(text,numeric,integer)',
$o$select pc.owner_tutor_id into v_tutor from public.promo_codes pc where pc.code = public.promo_normalise(p_code) and pc.owner_tutor_id is not null and pc.active limit 1;$o$,
$n$v_tutor := public.tutor_by_page_address(p_code);$n$);
select public.tutor_codes_patch('public.count_tutor_page_event(text,text)',
$o$  select pc.owner_tutor_id into v_tutor
    from public.promo_codes pc
   where pc.code = public.promo_normalise(p_code) and pc.owner_tutor_id is not null and pc.active
   limit 1;$o$,
$n$  v_tutor := public.tutor_by_page_address(p_code);$n$);
select public.tutor_codes_patch('public.my_public_profile()',
$o$select pc.code into v_code from public.promo_codes pc where pc.owner_tutor_id = auth.uid() and pc.active limit 1;$o$,
$n$select a.address into v_code from public.tutor_page_addresses a where a.tutor_id = auth.uid();$n$);
select public.tutor_codes_patch('public.answer_plan_request(uuid,boolean)',
$o$select c.code into v_code from public.promo_codes c where c.owner_tutor_id = v_uid and c.active limit 1;$o$,
$n$select a.address into v_code from public.tutor_page_addresses a where a.tutor_id = v_uid;$n$);
select public.tutor_codes_patch('public.request_next_step_words(uuid)',
$o$join public.promo_codes pc on pc.owner_tutor_id = r.requested_tutor_id and pc.active$o$,
$n$join (select a.tutor_id, a.address as code from public.tutor_page_addresses a) pc on pc.tutor_id = r.requested_tutor_id$n$);
select public.tutor_codes_patch('public.send_lesson_plan_renewal_notices()',
$o$join lateral (select c.code from public.promo_codes c where c.owner_tutor_id = p.tutor_id and c.active limit 1) pc on true$o$,
$n$join lateral (select a.address as code from public.tutor_page_addresses a where a.tutor_id = p.tutor_id) pc on true$n$);
select public.tutor_codes_patch('public.tutor_public_page_on_verified()',
$o$select pc.code into v_code from public.promo_codes pc where pc.owner_tutor_id = new.id and pc.active order by pc.created_at limit 1;
    if v_code is null or new.current_sub_tier_id is null or new.current_sub_tier_id in ('4C', '4D') then return null; end if;$o$,
$n$if new.current_sub_tier_id is null or new.current_sub_tier_id in ('4C', '4D') then return null; end if;
    v_code := public.ensure_tutor_page_address(new.id);
    if v_code is null then return null; end if;$n$);

drop function public.tutor_codes_patch(regprocedure, text, text);
