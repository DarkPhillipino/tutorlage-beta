-- TRAVEL CHARGING IN MONTHLY PLANS (PM lines 95 and 98, 28 Nov 2026, with the cancelling rule of the same day). NOT APPLIED to production.
--
-- THE RULE
--   * Up to 10 km each way by road the lesson price is all and the tutor pays their own travel. Further, at the family's request, the family also pays travel:
--     each km beyond 10, there and back, times R4.95 (the SARS prescribed rate from 1 March 2026), rounded to the rand. Both distances and the rate are settings.
--   * In person is offered up to 25 km each way (further is online). A tutor may set a shorter limit.
--   * The tutor agrees it BEFORE anything is booked: a plan with travel is a request the tutor accepts, then the family confirms.
--   * Charged once a visit: lessons that follow one another (a gap of 30 minutes at most) at one place on one day, for one payer and tutor.
--   * Money moves with the lesson, with no commission: taken from the family's lesson credit when the lesson is booked; added to the tutor's earnings when
--     the lesson's share is (a completed lesson, or one the family cancelled on the day); back to the family whenever the whole lesson price goes back
--     (cancelled before the day, cancelled by the tutor, an account closed, a serious event, a full refund by a finance admin). A visit with two lessons
--     gives the travel back only when both go back.
-- Deleting the setting travel_rate_rand_per_km switches charging off: no distance is asked and nothing is charged.
-- No new foreign keys. Money functions are not edited, except wallet_booking_totals (travel waiting for the tutor is money owed to others) and
-- my_cancel_terms (the amount a family is told includes the travel). Running this twice changes nothing.
-- Undo: Drake/programmer/rollbacks/20261201120000_plan_travel_ROLLBACK.sql. Test: supabase/tests/plan_travel.sql.

insert into public.system_settings (setting_key, setting_value, description) values
  ('travel_rate_rand_per_km', '4.95'::jsonb,
   'Rand a family pays for each km beyond the free distance, there and back, for an in-person visit (the SARS prescribed rate). Delete to charge no travel and ask no distance.'),
  ('travel_free_km_each_way', '10'::jsonb, 'Km each way by road for which the tutor pays their own travel.'),
  ('travel_max_km_each_way', '25'::jsonb, 'The furthest, in km each way by road, that an in-person lesson is offered. A tutor may set a shorter limit.')
on conflict (setting_key) do nothing;

alter table public.tutor_plan_settings add column if not exists travel_max_km smallint check (travel_max_km between 0 and 100);
alter table public.lesson_plan_requests add column if not exists distance_km numeric(5, 1) check (distance_km between 0 and 1000);
alter table public.lesson_plan_requests add column if not exists travel_per_visit integer not null default 0 check (travel_per_visit >= 0);
alter table public.lesson_plan_requests add column if not exists travel_rand integer not null default 0 check (travel_rand >= 0);
alter table public.lesson_plans add column if not exists distance_km numeric(5, 1) check (distance_km between 0 and 1000);
alter table public.lesson_plans add column if not exists travel_per_visit integer not null default 0 check (travel_per_visit >= 0);
alter table public.lesson_plans add column if not exists travel_rand integer not null default 0 check (travel_rand >= 0);

-- 1. one line per visit that carries travel money, and the lessons of that visit. Money records: no foreign keys, closed to the app. -----------------------
create table if not exists public.lesson_travel (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null,
  payer_id uuid not null,
  tutor_id uuid not null,
  visit_day date not null,
  place_key text not null,
  amount_rand integer not null check (amount_rand > 0),
  charged_at timestamptz not null default now(),
  paid_at timestamptz,
  returned_at timestamptz,
  reversed_rand integer not null default 0,
  shortfall_rand integer not null default 0
);
create index if not exists lesson_travel_open on public.lesson_travel (tutor_id) where paid_at is null and returned_at is null;
create index if not exists lesson_travel_visit on public.lesson_travel (payer_id, tutor_id, visit_day) where returned_at is null;
create table if not exists public.lesson_travel_lessons (
  session_id uuid primary key,
  travel_id uuid not null references public.lesson_travel (id) on delete cascade,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  money_back_at timestamptz                      -- this lesson's whole price went back
);
create index if not exists lesson_travel_lessons_visit on public.lesson_travel_lessons (travel_id);
alter table public.lesson_travel enable row level security;
alter table public.lesson_travel_lessons enable row level security;
revoke all on public.lesson_travel, public.lesson_travel_lessons from public, anon, authenticated, service_role;

-- 2. the sums (internal) ----------------------------------------------------------------------------------------------------------------------------------------
create or replace function public.travel_setting(p_key text)
returns numeric language sql stable security definer set search_path = public as $f$
  select case when s.setting_value #>> '{}' ~ '^[0-9]+(\.[0-9]+)?$' then (s.setting_value #>> '{}')::numeric end
    from public.system_settings s where s.setting_key = p_key;
$f$;

-- null: travel charging is off
create or replace function public.plan_travel_terms(p_tutor uuid)
returns jsonb language sql stable security definer set search_path = public as $f$
  select case when public.travel_setting('travel_rate_rand_per_km') > 0 then jsonb_build_object(
    'rate', public.travel_setting('travel_rate_rand_per_km'),
    'free_km', coalesce(public.travel_setting('travel_free_km_each_way'), 10),
    'max_km', coalesce(public.travel_setting('travel_max_km_each_way'), 25),
    'tutor_max_km', (select s.travel_max_km from public.tutor_plan_settings s where s.tutor_id = p_tutor),
    'limit_km', least(coalesce(public.travel_setting('travel_max_km_each_way'), 25),
                      coalesce((select s.travel_max_km from public.tutor_plan_settings s where s.tutor_id = p_tutor), 1000))) end;
$f$;

create or replace function public.travel_per_visit(p_km numeric)
returns integer language sql stable security definer set search_path = public as $f$
  select case when public.travel_setting('travel_rate_rand_per_km') > 0 and p_km > coalesce(public.travel_setting('travel_free_km_each_way'), 10)
              then round((p_km - coalesce(public.travel_setting('travel_free_km_each_way'), 10)) * 2 * public.travel_setting('travel_rate_rand_per_km'))::integer
              else 0 end;
$f$;

create or replace function public.travel_place_key(p_place text)
returns text language sql immutable set search_path = public as $f$
  select regexp_replace(lower(coalesce(p_place, '')), '[^[:alnum:]]+', '', 'g');
$f$;

-- the visit a lesson would join: same payer, tutor, day and place, following or followed by one of its lessons within 30 minutes
create or replace function public.travel_visit_for(p_payer uuid, p_tutor uuid, p_place text, p_start timestamptz, p_end timestamptz)
returns uuid language sql stable security definer set search_path = public as $f$
  select t.id
    from public.lesson_travel t
   where t.payer_id = p_payer and t.tutor_id = p_tutor and t.returned_at is null
     and t.visit_day = (p_start at time zone 'Africa/Johannesburg')::date and t.place_key = public.travel_place_key(p_place)
     and exists (select 1 from public.lesson_travel_lessons l
                  where l.travel_id = t.id and l.money_back_at is null
                    and (p_start - l.ends_at between interval '0' and interval '30 minutes' or l.starts_at - p_end between interval '0' and interval '30 minutes'))
   order by t.charged_at
   limit 1;
$f$;

-- how much travel a plan of these one-hour lessons would take now
create or replace function public.plan_travel_total(p_payer uuid, p_tutor uuid, p_place text, p_starts timestamptz[], p_km numeric)
returns integer language sql stable security definer set search_path = public as $f$
  select public.travel_per_visit(p_km)
         * (select count(*)::integer from unnest(p_starts) x where public.travel_visit_for(p_payer, p_tutor, p_place, x, x + interval '1 hour') is null);
$f$;

-- null = fine, else the sentence to show. p_request: the accepted custom package, or null for a direct confirm.
create or replace function public.plan_travel_problem(p_tutor uuid, p_mode text, p_km text, p_request uuid, p_direct boolean)
returns text language plpgsql stable security definer set search_path = public as $f$
declare
  v_terms jsonb := public.plan_travel_terms(p_tutor);
  v_km numeric;
  v_name text := coalesce((select nullif(public.display_name_part(split_part(btrim(coalesce(full_name, '')), ' ', 1)), '') from public.profiles where id = p_tutor), 'This tutor');
begin
  if v_terms is null or p_mode is distinct from 'in_person' then
    return case when p_km is null then null else 'Choose online or in person again.' end;
  end if;
  if p_km is null or p_km !~ '^[0-9]{1,3}(\.[0-9])?$' then
    return 'Say how far it is, in km each way by road (for example 14 or 14.5).';
  end if;
  v_km := p_km::numeric;
  if v_km > (v_terms ->> 'limit_km')::numeric then
    return format('%s teaches in person up to %s km each way by road. Further away, choose online.', v_name, v_terms ->> 'limit_km');
  end if;
  if p_direct and public.travel_per_visit(v_km) > 0 then
    return format('%s must agree the travel first. Press Ask %s, then confirm once it is accepted.', v_name, v_name);
  end if;
  if p_request is not null and not exists (select 1 from public.lesson_plan_requests r where r.id = p_request and r.distance_km = v_km
                                             and r.travel_per_visit = public.travel_per_visit(v_km)) then
    return format('That is not the travel %s agreed. Cancel the request and ask again.', v_name);
  end if;
  return null;
end
$f$;

-- 3. a request with a distance. The row is made by the existing request_custom_plan; this passes the distance to it. ----------------------------------------
create or replace function public.plan_request_travel()
returns trigger language plpgsql security definer set search_path = public as $f$
declare
  v_km text := nullif(current_setting('tutorlage.plan_km', true), '');
  v_problem text;
begin
  v_problem := public.plan_travel_problem(new.tutor_id, new.mode, v_km, null, false);
  if v_problem is not null then
    raise exception '%', v_problem;
  end if;
  if v_km is not null then
    new.distance_km := v_km::numeric;
    new.travel_per_visit := public.travel_per_visit(new.distance_km);
    new.travel_rand := public.plan_travel_total(new.payer_id, new.tutor_id, new.place, new.starts, new.distance_km);
  end if;
  return new;
end
$f$;
drop trigger if exists trg_plan_request_travel on public.lesson_plan_requests;
create trigger trg_plan_request_travel before insert on public.lesson_plan_requests
  for each row execute function public.plan_request_travel();

create or replace function public.request_visit_plan(p_student uuid, p_enrollment uuid, p_tutor uuid, p_level text, p_from date, p_starts timestamptz[], p_price integer,
                                                     p_reference text, p_place text, p_distance_km numeric)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v_out jsonb;
  v_row public.lesson_plan_requests;
  v_avail integer;
begin
  perform set_config('tutorlage.plan_km', coalesce(trim_scale(p_distance_km)::text, ''), true);
  v_out := public.request_custom_plan(p_student, p_enrollment, p_tutor, p_level, p_from, p_starts, p_price, p_reference, 'in_person', p_place);
  perform set_config('tutorlage.plan_km', '', true);
  select * into v_row from public.lesson_plan_requests where id = (v_out ->> 'request_id')::uuid;
  -- the credit must cover the lessons AND the travel when asking (it is checked again when confirming)
  select coalesce((select w.available_rand from public.wallets w where w.profile_id = auth.uid()), 0) into v_avail;
  if not coalesce((v_out ->> 'already')::boolean, false) and v_avail < v_row.price_rand + v_row.travel_rand then
    raise exception 'Your credit has R%. The lessons cost R% and the travel R%. Add R% or more.', v_avail, v_row.price_rand, v_row.travel_rand,
      v_row.price_rand + v_row.travel_rand - v_avail
      using errcode = '55000', detail = 'wallet_too_low', hint = (v_row.price_rand + v_row.travel_rand - v_avail)::text;
  end if;
  return v_out || jsonb_build_object('travel_rand', v_row.travel_rand, 'travel_per_visit', v_row.travel_per_visit);
end
$f$;

create or replace function public.set_my_travel_limit(p_km integer)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v_uid uuid := auth.uid();
  v_max numeric := coalesce(public.travel_setting('travel_max_km_each_way'), 25);
begin
  if v_uid is null or not exists (select 1 from public.tutor_profiles where id = v_uid) then
    raise exception 'Only a tutor sets this' using errcode = '42501';
  end if;
  if p_km is not null and (p_km < 0 or p_km > v_max) then
    raise exception 'Choose from 0 to % km each way.', v_max;
  end if;
  insert into public.tutor_plan_settings (tutor_id, travel_max_km) values (v_uid, p_km)
  on conflict (tutor_id) do update set travel_max_km = excluded.travel_max_km, updated_at = now();
  return public.my_plan_settings();
end
$f$;

-- 4. the money -----------------------------------------------------------------------------------------------------------------------------------------------------
-- Only from finish_lesson_plan, in the transaction that books the lessons: any failure undoes the whole booking.
create or replace function public.charge_plan_travel(p_plan uuid)
returns integer language plpgsql security definer set search_path = public as $f$
declare
  p public.lesson_plans;
  l record;
  v_visit uuid;
  v_total integer := 0;
begin
  select * into p from public.lesson_plans where id = p_plan for update;
  if not found or p.travel_per_visit <= 0 then
    return 0;
  end if;
  for l in
    select x.session_id, x.starts_at, x.starts_at + interval '1 hour' as ends_at
      from public.lesson_plan_lessons x where x.plan_id = p.id order by x.starts_at
  loop
    v_visit := public.travel_visit_for(p.payer_id, p.tutor_id, p.place, l.starts_at, l.ends_at);
    if v_visit is null then
      insert into public.lesson_travel (plan_id, payer_id, tutor_id, visit_day, place_key, amount_rand)
      values (p.id, p.payer_id, p.tutor_id, (l.starts_at at time zone 'Africa/Johannesburg')::date, public.travel_place_key(p.place), p.travel_per_visit)
      returning id into v_visit;
      perform public.wallet_post(p.payer_id, 'hold', -p.travel_per_visit, p.travel_per_visit, 'travelhold:' || v_visit, p.payer_id, 'Travel for a visit');
      perform public.wallet_post(p.payer_id, 'charge', 0, -p.travel_per_visit, 'travelcharge:' || v_visit, null, 'Travel for a visit');
      v_total := v_total + p.travel_per_visit;
    end if;
    insert into public.lesson_travel_lessons (session_id, travel_id, starts_at, ends_at) values (l.session_id, v_visit, l.starts_at, l.ends_at);
  end loop;
  return v_total;
end
$f$;

-- Travel follows the lesson's money. It never blocks that money: a failure here is told to the finance admins.
create or replace function public.settle_lesson_travel()
returns trigger language plpgsql security definer set search_path = public as $f$
declare
  t public.lesson_travel;
  v_price integer;
  v_back integer;
  v_day text;
begin
  select v.* into t from public.lesson_travel v join public.lesson_travel_lessons l on l.travel_id = v.id where l.session_id = new.session_id for update of v;
  if not found or t.returned_at is not null then
    return new;
  end if;
  begin
    v_day := to_char(t.visit_day, 'FMDD FMMon');
    if new.kind = 'session_credit' and new.idempotency_key = 'credit:' || new.session_id then
      if t.paid_at is null then
        perform public.wallet_post(t.tutor_id, 'session_credit', t.amount_rand, 0, 'travelcredit:' || t.id, null, 'Travel for a visit');
        update public.lesson_travel set paid_at = now() where id = t.id;
        perform public.wallet_notify(t.tutor_id, 'wallet_session_credit', 'Travel added to your earnings',
          format('R%s travel for your visit on %s was added to your earnings.', t.amount_rand, v_day));
      end if;
    elsif new.kind = 'refund' and new.profile_id = t.payer_id then
      select r.wallet_hold_rand into v_price from public.session_requests r where r.resulting_session_id = new.session_id;
      select coalesce(sum(x.available_delta), 0) into v_back from public.wallet_ledger x where x.kind = 'refund' and x.session_id = new.session_id and x.profile_id = t.payer_id;
      if v_price is not null and v_back >= v_price then
        update public.lesson_travel_lessons set money_back_at = now() where session_id = new.session_id;
        if not exists (select 1 from public.lesson_travel_lessons l where l.travel_id = t.id and l.money_back_at is null) then
          if t.paid_at is not null then
            begin
              perform public.wallet_post(t.tutor_id, 'refund_reversal', -t.amount_rand, 0, 'travelreverse:' || t.id, new.actor_id, 'Travel taken back: the visit did not happen');
              update public.lesson_travel set reversed_rand = t.amount_rand where id = t.id;
            exception when others then
              if sqlerrm <> 'wallet_too_low' then
                raise;
              end if;
              update public.lesson_travel set shortfall_rand = t.amount_rand where id = t.id;
              perform public.wallet_notify_finance('wallet_credit_failed', 'Travel could not be taken back',
                format('R%s travel paid for the visit on %s was returned to the family, but the tutor''s earnings do not cover taking it back.', t.amount_rand, v_day));
            end;
          end if;
          perform public.wallet_post(t.payer_id, 'refund', t.amount_rand, 0, 'travelrefund:' || t.id, new.actor_id, 'Travel returned');
          update public.lesson_travel set returned_at = now() where id = t.id;
          perform public.wallet_notify(t.payer_id, 'wallet_refunded', 'Travel is back in your credit',
            format('R%s travel for the visit on %s is back in your credit.', t.amount_rand, v_day));
        end if;
      end if;
    end if;
  exception when others then
    perform public.wallet_notify_finance('wallet_credit_failed', 'Travel money did not move',
      format('The travel for session %s could not be settled: %s', new.session_id, sqlerrm));
  end;
  return new;
end
$f$;
drop trigger if exists trg_settle_lesson_travel on public.wallet_ledger;
create trigger trg_settle_lesson_travel after insert on public.wallet_ledger
  for each row when (new.session_id is not null and new.kind in ('session_credit', 'refund')) execute function public.settle_lesson_travel();

-- a family cancelling on the day is told that the travel goes to the tutor too
create or replace function public.notify_late_travel()
returns trigger language plpgsql security definer set search_path = public as $f$
declare
  v_amount integer;
begin
  if new.excused_at is not null then
    return new;
  end if;
  select t.amount_rand into v_amount from public.lesson_travel t join public.lesson_travel_lessons l on l.travel_id = t.id
   where l.session_id = new.session_id and t.returned_at is null
     and not exists (select 1 from public.lesson_travel_lessons o join public.sessions s on s.id = o.session_id
                      where o.travel_id = t.id and o.session_id <> new.session_id and o.money_back_at is null and s.status = 'scheduled');
  if v_amount is not null then
    insert into public.notifications (profile_id, type, title, body, related_session_id)
    values (new.payer_id, 'session_cancelled', 'The travel goes to the tutor',
            format('Because the lesson was cancelled on the day, the R%s travel for that visit goes to the tutor, unless something serious that you prove is refunded.', v_amount),
            new.session_id);
  end if;
  return new;
end
$f$;
drop trigger if exists trg_notify_late_travel on public.late_cancellations;
create trigger trg_notify_late_travel after insert on public.late_cancellations
  for each row execute function public.notify_late_travel();

-- the travel a family gets back, or loses, with this one lesson (0 while another lesson of the visit stays booked)
create or replace function public.lesson_travel_at_stake(p_session uuid)
returns integer language sql stable security definer set search_path = public as $f$
  select coalesce((select t.amount_rand from public.lesson_travel t join public.lesson_travel_lessons l on l.travel_id = t.id
                    where l.session_id = p_session and t.returned_at is null and t.paid_at is null
                      and not exists (select 1 from public.lesson_travel_lessons o join public.sessions s on s.id = o.session_id
                                       where o.travel_id = t.id and o.session_id <> p_session and o.money_back_at is null and s.status in ('scheduled', 'completed'))), 0);
$f$;

revoke all on function public.travel_setting(text) from public, anon, authenticated, service_role;
revoke all on function public.plan_travel_terms(uuid) from public, anon, authenticated, service_role;
revoke all on function public.travel_per_visit(numeric) from public, anon, authenticated, service_role;
revoke all on function public.travel_place_key(text) from public, anon, authenticated, service_role;
revoke all on function public.travel_visit_for(uuid, uuid, text, timestamptz, timestamptz) from public, anon, authenticated, service_role;
revoke all on function public.plan_travel_total(uuid, uuid, text, timestamptz[], numeric) from public, anon, authenticated, service_role;
revoke all on function public.plan_travel_problem(uuid, text, text, uuid, boolean) from public, anon, authenticated, service_role;
revoke all on function public.plan_request_travel() from public, anon, authenticated, service_role;
revoke all on function public.charge_plan_travel(uuid) from public, anon, authenticated, service_role;
revoke all on function public.settle_lesson_travel() from public, anon, authenticated, service_role;
revoke all on function public.notify_late_travel() from public, anon, authenticated, service_role;
revoke all on function public.lesson_travel_at_stake(uuid) from public, anon, authenticated, service_role;
revoke all on function public.request_visit_plan(uuid, uuid, uuid, text, date, timestamptz[], integer, text, text, numeric) from public, anon;
grant execute on function public.request_visit_plan(uuid, uuid, uuid, text, date, timestamptz[], integer, text, text, numeric) to authenticated;
revoke all on function public.set_my_travel_limit(integer) from public, anon;
grant execute on function public.set_my_travel_limit(integer) to authenticated;

-- 5. the existing functions learn about travel (each old text must occur exactly once) -----------------------------------------------------------------------
do $patch$
declare
  e record;
  v_def text;
  v_new text;
  v_hits integer;
begin
  for e in
    select * from (values
      -- the family's confirm: the distance is checked, the credit covers the travel, and the plan records it
      ('public.start_lesson_plan(uuid, uuid, uuid, text, date, timestamptz[], integer[], text, text, jsonb, uuid)', 'TRAVEL check',
       $o$  if coalesce(cardinality(p_prices), 0) <> v_n$o$,
       $n$  v_problem := public.plan_travel_problem(p_tutor, v_mode, p_choices ->> 'distance_km', p_request, p_request is null);  -- TRAVEL check
  if v_problem is not null then
    raise exception '%', v_problem;
  end if;
  if coalesce(cardinality(p_prices), 0) <> v_n$n$),
      ('public.start_lesson_plan(uuid, uuid, uuid, text, date, timestamptz[], integer[], text, text, jsonb, uuid)', 'TRAVEL credit',
       $o$  if v_avail < v_total then$o$,
       $n$  if v_avail >= v_total and v_avail < v_total + public.plan_travel_total(v_uid, p_tutor, v_place, p_starts, (p_choices ->> 'distance_km')::numeric) then  -- TRAVEL credit
    raise exception 'Your credit has R%. The lessons cost R% and the travel R%. Add R% or more.', v_avail, v_total,
      public.plan_travel_total(v_uid, p_tutor, v_place, p_starts, (p_choices ->> 'distance_km')::numeric),
      v_total + public.plan_travel_total(v_uid, p_tutor, v_place, p_starts, (p_choices ->> 'distance_km')::numeric) - v_avail
      using errcode = '55000', detail = 'wallet_too_low',
            hint = (v_total + public.plan_travel_total(v_uid, p_tutor, v_place, p_starts, (p_choices ->> 'distance_km')::numeric) - v_avail)::text;
  end if;
  if v_avail < v_total then$n$),
      ('public.start_lesson_plan(uuid, uuid, uuid, text, date, timestamptz[], integer[], text, text, jsonb, uuid)', 'TRAVEL record',
       $o$  returning id into v_id;$o$,
       $n$  returning id into v_id;
  if p_choices ->> 'distance_km' is not null then  -- TRAVEL record
    update public.lesson_plans set distance_km = (p_choices ->> 'distance_km')::numeric,
           travel_per_visit = public.travel_per_visit((p_choices ->> 'distance_km')::numeric) where id = v_id;
  end if;$n$),
      ('public.finish_lesson_plan(uuid, uuid[])', 'TRAVEL charge',
       $o$  update public.lesson_plans set discount_rand = v_discount where id = p.id;$o$,
       $n$  update public.lesson_plans set discount_rand = v_discount, travel_rand = public.charge_plan_travel(p.id) where id = p.id;  -- TRAVEL charge$n$),
      ('public.finish_lesson_plan(uuid, uuid[])', 'TRAVEL told',
       $o$        || case when p.mode is not null then ' See the details under Teach.' else '' end;$o$,
       $n$        || case when p.mode is not null then ' See the details under Teach.' else '' end
        || coalesce((select ' Travel of R' || x.travel_rand || ' is paid to you visit by visit.' from public.lesson_plans x where x.id = p.id and x.travel_rand > 0), '');  -- TRAVEL told$n$),
      ('public.lesson_plan_result(text)', 'travel_rand',
       $o$'paid_rand', p.total_rand,$o$,
       $n$'paid_rand', p.total_rand, 'travel_rand', p.travel_rand,$n$),
      ('public.my_plan_settings()', 'distance_km',
       $o$'mode', r.mode, 'place', r.place,$o$,
       $n$'mode', r.mode, 'place', r.place, 'distance_km', r.distance_km, 'travel_per_visit', r.travel_per_visit, 'travel_rand', r.travel_rand,$n$),
      ('public.my_plan_settings()', 'plan_travel_terms',
       $o$'contact_allowed', public.tutor_contact_allowed(v_uid),$o$,
       $n$'contact_allowed', public.tutor_contact_allowed(v_uid), 'travel', public.plan_travel_terms(v_uid),$n$),
      ('public.tutor_plan_offer(text)', 'distance_km',
       $o$'place', r.place, 'expires_at', r.expires_at)$o$,
       $n$'place', r.place, 'distance_km', r.distance_km, 'travel_per_visit', r.travel_per_visit, 'travel_rand', r.travel_rand, 'expires_at', r.expires_at)$n$),
      ('public.tutor_plan_offer(text)', 'plan_travel_terms',
       $o$'contact_allowed', v_allowed,$o$,
       $n$'contact_allowed', v_allowed, 'travel', public.plan_travel_terms(v_tutor),$n$),
      ('public.wallet_booking_totals(jsonb)', 'lesson_travel',
       $o$+ booked.share + late.share)$o$,
       $n$+ booked.share + late.share
             + coalesce((select sum(t.amount_rand) from public.lesson_travel t where t.paid_at is null and t.returned_at is null), 0))$n$),
      ('public.my_cancel_terms(uuid[])', 'lesson_travel_at_stake',
       $o$case when r.payment_status = 'wallet_paid' then r.wallet_hold_rand::numeric else r.charged_amount end$o$,
       $n$case when r.payment_status = 'wallet_paid' then r.wallet_hold_rand::numeric else r.charged_amount end + public.lesson_travel_at_stake(s.id)$n$)
    ) as t(fn, marker, old_text, new_text)
  loop
    v_def := replace(pg_get_functiondef(e.fn::regprocedure), E'\r\n', E'\n');
    v_new := replace(e.new_text, E'\r\n', E'\n');
    if position(v_new in v_def) > 0 then
      continue;  -- already patched
    end if;
    v_hits := (length(v_def) - length(replace(v_def, replace(e.old_text, E'\r\n', E'\n'), ''))) / length(replace(e.old_text, E'\r\n', E'\n'));
    if v_hits <> 1 then
      raise exception 'plan_travel: % (%) expected the old text once, found %', e.fn, e.marker, v_hits;
    end if;
    execute replace(v_def, replace(e.old_text, E'\r\n', E'\n'), v_new);
  end loop;
end
$patch$;
