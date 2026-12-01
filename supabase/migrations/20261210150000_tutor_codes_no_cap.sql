-- 1 Dec 2026 (PM line 127; Economist part H, "replaces my 20% cap"): TUTORS' OWN CODES WITHOUT A CAP, down to nothing to pay, with our commission SECURED WHEN
-- THE LESSON IS BOOKED. PREPARED for release 3, after 20261210100000 to 20261210140000. Not releasable until its own proof says so; the capped version is the
-- five files before this one.
--
--   * Any whole percent from 1 to 100 and any number of lessons (settings, now 100 and 1000).
--   * Our commission stays on the LIST price. Where the family's payment is smaller than the commission, the tutor owes the difference: it is HELD from the
--     tutor's earnings (or money the tutor paid in) at the moment the booking is made; if it is not there, the booking does not go through. It is taken when the
--     lesson is booked, and given back when the lesson's use is given back (not taken up, cancelled and refunded). Cancelled on the day: it stays.
--   * A lesson the family pays nothing for does not count towards the tutor's hours or ratings, and no notice says "R0 was taken".
-- Rollback: switch tutor_codes_open off; Drake/programmer/rollbacks/20261210150000_tutor_codes_no_cap_ROLLBACK.sql (refuses once any fee exists).

-- 1. Limits ------------------------------------------------------------------------------------------------------------------------------------------------
update public.system_settings set setting_value = '100'::jsonb, description = 'Tutors'' own discount codes: the largest discount, in percent (100 = the family pays nothing).' where setting_key = 'tutor_code_max_percent';
update public.system_settings set setting_value = '1000'::jsonb, description = 'Tutors'' own discount codes: the most discounted lessons one family can get.' where setting_key = 'tutor_code_max_lessons';
update public.system_settings set setting_value = '[10, 25, 50, 100]'::jsonb, description = 'Tutors'' own discount codes: the sizes offered as buttons; a tutor may also type any whole size up to tutor_code_max_percent.' where setting_key = 'tutor_code_percents';

alter table public.tutor_discount_codes drop constraint if exists tutor_discount_codes_percent_off_check, drop constraint if exists tutor_discount_codes_lessons_check;
alter table public.tutor_discount_codes add constraint tutor_discount_codes_percent_off_check check (percent_off between 1 and 100), add constraint tutor_discount_codes_lessons_check check (lessons between 1 and 100000);
alter table public.tutor_discount_joins drop constraint if exists tutor_discount_joins_percent_off_check, drop constraint if exists tutor_discount_joins_lessons_check;
alter table public.tutor_discount_joins add constraint tutor_discount_joins_percent_off_check check (percent_off between 1 and 100), add constraint tutor_discount_joins_lessons_check check (lessons between 1 and 100000);

-- A lesson the family pays nothing for: amounts of R0 are allowed where they were not.
alter table public.session_requests drop constraint if exists session_requests_wallet_hold_rand_check;
alter table public.session_requests add constraint session_requests_wallet_hold_rand_check check (wallet_hold_rand is null or wallet_hold_rand > 0 or (wallet_hold_rand = 0 and tutor_discount_rand > 0));
alter table public.late_cancellations drop constraint if exists late_cancellations_price_rand_check;
alter table public.late_cancellations add constraint late_cancellations_price_rand_check check (price_rand >= 0);
alter table public.lesson_plans drop constraint if exists lesson_plans_total_rand_check;
alter table public.lesson_plans add constraint lesson_plans_total_rand_check check (total_rand >= 0);
alter table public.lesson_plan_lessons drop constraint if exists lesson_plan_lessons_price_rand_check;
alter table public.lesson_plan_lessons add constraint lesson_plan_lessons_price_rand_check check (price_rand >= 0);
alter table public.lesson_plan_requests drop constraint if exists lesson_plan_requests_price_rand_check;
alter table public.lesson_plan_requests add constraint lesson_plan_requests_price_rand_check check (price_rand >= 0);

create or replace function public.tutor_code_max_percent() returns integer language sql stable security definer set search_path = public as $$
  select least(greatest(public.wallet_int_setting('tutor_code_max_percent', 20), 0), 100);
$$;
revoke all on function public.tutor_code_max_percent() from public, anon, authenticated, service_role;

create or replace function public.tutor_code_percent_choices() returns integer[] language plpgsql stable security definer set search_path = public as $$
declare
  v_cap integer := public.tutor_code_max_percent();
  v_list jsonb;
  v_out integer[];
begin
  select s.setting_value into v_list from public.system_settings s where s.setting_key = 'tutor_code_percents';
  if v_list is null or jsonb_typeof(v_list) <> 'array' then
    v_list := '[10, 25, 50, 100]'::jsonb;
  end if;
  select coalesce(array_agg(distinct x::integer order by x::integer), '{}') into v_out
    from jsonb_array_elements_text(v_list) x
   where x ~ '^[0-9]{1,3}$' and x::integer between 1 and v_cap;
  return v_out;
end;
$$;

-- 2. The tutor's fee: what the tutor owes when a lesson is booked ------------------------------------------------------------------------------------------
create table if not exists public.tutor_code_fees (
  request_id uuid primary key,
  tutor_id uuid not null,
  amount_rand integer not null check (amount_rand > 0),
  state text not null default 'held' check (state in ('held', 'charged', 'released', 'returned')),
  created_at timestamptz not null default now(),
  settled_at timestamptz
);
create index if not exists tutor_code_fees_tutor_idx on public.tutor_code_fees (tutor_id, state);
alter table public.tutor_code_fees enable row level security;
revoke all on public.tutor_code_fees from public, anon, authenticated;

create or replace function public.tutor_code_owes(p_list integer, p_off integer, p_pct numeric) returns integer language sql immutable set search_path = public as $$
  select greatest(round(p_list * p_pct / 100)::integer - (p_list - p_off), 0);
$$;

create or replace function public.tutor_fee_charge(p_request uuid) returns void language plpgsql security definer set search_path = public as $$
declare f public.tutor_code_fees;
begin
  select * into f from public.tutor_code_fees where request_id = p_request and state = 'held' for update;
  if not found then
    return;
  end if;
  perform public.wallet_post(f.tutor_id, 'charge', 0, -f.amount_rand, 'fee-charge:' || p_request, null, 'Our fee for a lesson you discounted');
  update public.tutor_code_fees set state = 'charged', settled_at = now() where request_id = p_request;
exception when others then
  perform public.wallet_notify_finance('wallet_credit_failed', 'A tutor''s code fee did not go through', format('Request %s: the fee could not be taken: %s', p_request, sqlerrm));
end;
$$;

create or replace function public.tutor_fee_return(p_request uuid) returns void language plpgsql security definer set search_path = public as $$
declare f public.tutor_code_fees;
begin
  select * into f from public.tutor_code_fees where request_id = p_request and state in ('held', 'charged') for update;
  if not found then
    return;
  end if;
  if f.state = 'held' then
    perform public.wallet_post(f.tutor_id, 'release', f.amount_rand, -f.amount_rand, 'fee-release:' || p_request, null, 'Held for a discounted lesson that did not go ahead');
    update public.tutor_code_fees set state = 'released', settled_at = now() where request_id = p_request;
  else
    perform public.wallet_post(f.tutor_id, 'refund', f.amount_rand, 0, 'fee-return:' || p_request, null, 'Our fee returned: the discounted lesson was refunded');
    update public.tutor_code_fees set state = 'returned', settled_at = now() where request_id = p_request;
  end if;
exception when others then
  perform public.wallet_notify_finance('wallet_release_failed', 'A tutor''s code fee was not returned', format('Request %s: the fee could not be returned: %s', p_request, sqlerrm));
end;
$$;
revoke all on function public.tutor_code_owes(integer, integer, numeric), public.tutor_fee_charge(uuid), public.tutor_fee_return(uuid) from public, anon, authenticated, service_role;

-- 3. Taking a use: the whole discount, and what the tutor owes held at once ---------------------------------------------------------------------------------
create or replace function public.tutor_discount_take(p_request uuid, p_payer uuid, p_list integer) returns integer language plpgsql security definer set search_path = public as $$
declare
  r record;
  j public.tutor_discount_joins;
  v_existing integer;
  v_pct numeric;
  v_off integer;
  v_owes integer;
  v_name text;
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
  v_off := p_list - public.promo_paid_rand(p_list, j.percent_off);
  if v_off < 1 then
    return 0;
  end if;
  v_owes := public.tutor_code_owes(p_list, v_off, v_pct);
  if v_owes > 0 then
    begin
      perform public.wallet_post(r.requested_tutor_id, 'hold', -v_owes, v_owes, 'fee-hold:' || p_request, null, 'Held for our fee on a lesson you discounted');
    exception when others then
      if sqlerrm <> 'wallet_too_low' then
        raise;
      end if;
      v_name := coalesce((select nullif(public.display_name_part(split_part(btrim(coalesce(p.full_name, '')), ' ', 1)), '') from public.profiles p where p.id = r.requested_tutor_id), 'This tutor');
      raise exception using errcode = '55000', detail = 'tutor_fee_short',
        message = v_name || '''s discount cannot be used for this booking yet: ' || v_name || ' has to add money first. Nothing was booked and nothing was taken from your credit.';
    end;
    insert into public.tutor_code_fees (request_id, tutor_id, amount_rand) values (p_request, r.requested_tutor_id, v_owes);
  end if;
  insert into public.tutor_discount_uses (join_id, request_id, list_rand, amount_off) values (j.id, p_request, p_list, v_off);
  update public.session_requests set tutor_discount_rand = v_off where id = p_request;
  return v_off;
end;
$$;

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
  v_off := p_list_rand - public.promo_paid_rand(p_list_rand, j.percent_off);
  if v_off < 1 then
    return jsonb_build_object('applies', false);
  end if;
  -- tutor_covered: false where the tutor does not hold what one such lesson needs, so a booking would be refused
  return jsonb_build_object('applies', true, 'source', 'tutor', 'percent', j.percent_off, 'list_rand', p_list_rand, 'discount_rand', v_off, 'pay_rand', p_list_rand - v_off,
                            'lesson_number', v_used + 1, 'lessons', j.lessons, 'until', j.use_until,
                            'tutor_covered', public.tutor_code_owes(p_list_rand, v_off, v_pct) <= coalesce((select w.available_rand from public.wallets w where w.profile_id = p_tutor), 0));
end;
$$;

-- 4. The tutor: any size, seen in rand before saving --------------------------------------------------------------------------------------------------------
create or replace function public.tutor_code_preview(p_percent integer) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_price integer;
  v_pct numeric;
  v_comm integer;
  v_off integer;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select round(s.max_allowed_rate)::integer, s.commission_rate_pct into v_price, v_pct
    from public.tutor_profiles tp join public.sub_tier_definitions s on s.id = tp.current_sub_tier_id where tp.id = v_uid;
  if v_price is null or p_percent is null or p_percent < 1 or p_percent > public.tutor_code_max_percent() then
    return null;
  end if;
  v_comm := round(v_price * v_pct / 100)::integer;
  v_off := v_price - public.promo_paid_rand(v_price, p_percent);
  return jsonb_build_object('percent', p_percent, 'family_pays', v_price - v_off, 'discount_rand', v_off,
                            'you_receive', greatest(v_price - v_comm - v_off, 0), 'you_pay', public.tutor_code_owes(v_price, v_off, v_pct));
end;
$$;
revoke all on function public.tutor_code_preview(integer) from public, anon;
grant execute on function public.tutor_code_preview(integer) to authenticated;

-- PATCHES, each in place: the old words must occur the stated number of times (spacing aside) or the file stops and changes nothing; a re-run is a no-op.
create or replace function public.no_cap_patch(p_fn regprocedure, p_old text, p_new text, p_times integer default 1) returns void language plpgsql set search_path = public as $$
declare
  v_def text := replace(pg_get_functiondef(p_fn), E'\r\n', E'\n');
  v_new text := btrim(replace(p_new, E'\r\n', E'\n'), E' \n');
  v_find text := regexp_replace(regexp_replace(btrim(replace(p_old, E'\r\n', E'\n'), E' \n'), '([].^$*+?(){}|\\[])', '\\\1', 'g'), '\s+', '\\s+', 'g');
  v_n integer;
begin
  if position(v_new in v_def) > 0 then
    return;
  end if;
  select count(*)::integer into v_n from regexp_matches(v_def, v_find, 'g');
  if v_n <> p_times then
    raise exception 'no cap: % : expected %, found % : %', p_fn, p_times, v_n, p_old;
  end if;
  execute regexp_replace(v_def, v_find, replace(v_new, '\', '\\'), 'g');
end;
$$;
revoke all on function public.no_cap_patch(regprocedure, text, text, integer) from public, anon, authenticated, service_role;

-- 4a. choosing, joining, renewing: any size up to the cap
select public.no_cap_patch('public.create_discount_code(text,integer,integer)',
$o$if p_percent is null or not (p_percent = any (public.tutor_code_percent_choices())) then
    raise exception 'Choose one of the discounts offered.' using errcode = '22023';
  end if;$o$,
$n$if p_percent is null or p_percent < 1 or p_percent > public.tutor_code_max_percent() then
    raise exception 'Choose a discount from 1 to % percent.', public.tutor_code_max_percent() using errcode = '22023';
  end if;$n$);
select public.no_cap_patch('public.join_tutor_code(text,uuid)',
$o$not (c.percent_off <= any (public.tutor_code_percent_choices()))$o$,
$n$c.percent_off > public.tutor_code_max_percent()$n$);
select public.no_cap_patch('public.change_discount_code(uuid,text)',
$o$if not (c.percent_off = any (public.tutor_code_percent_choices())) or$o$,
$n$if c.percent_off > public.tutor_code_max_percent() or$n$);
select public.no_cap_patch('public.my_discount_codes()',
$o$not (c.percent_off <= any (v_choices))$o$,
$n$c.percent_off > public.tutor_code_max_percent()$n$);
select public.no_cap_patch('public.my_discount_codes()',
$o$'preview', coalesce($o$,
$n$'max_percent', public.tutor_code_max_percent(),
    'balance_rand', coalesce((select w.available_rand from public.wallets w where w.profile_id = v_uid), 0),
    'preview', coalesce($n$);
-- a family joining a code whose lessons need the tutor's money: the tutor is told, if there is not enough for them
select public.no_cap_patch('public.join_tutor_code(text,uuid)',
$o$returning * into j;$o$,
$n$returning * into j;
  perform public.tutor_code_tell_short(c.tutor_id, j.percent_off, j.lessons);  -- NO CAP$n$);

create or replace function public.tutor_code_tell_short(p_tutor uuid, p_percent integer, p_lessons integer) returns void language plpgsql security definer set search_path = public as $$
declare
  v_price integer;
  v_pct numeric;
  v_one integer;
  v_have integer;
begin
  select round(s.max_allowed_rate)::integer, s.commission_rate_pct into v_price, v_pct
    from public.tutor_profiles tp join public.sub_tier_definitions s on s.id = tp.current_sub_tier_id where tp.id = p_tutor;
  if v_price is null then
    return;
  end if;
  v_one := public.tutor_code_owes(v_price, v_price - public.promo_paid_rand(v_price, p_percent), v_pct);
  v_have := coalesce((select w.available_rand from public.wallets w where w.profile_id = p_tutor), 0);
  if v_one > 0 and v_have < v_one * least(p_lessons, 3) then
    insert into public.notifications (profile_id, type, title, body)
    values (p_tutor, 'tutor_code_fee_short', 'A family joined with your code: add money for it',
            format('Each 1-hour lesson they book at your discount needs R%s from your credit when it is booked; you have R%s. Without it their booking does not go through.', v_one, v_have));
  end if;
exception when others then
  null;  -- a notice must never stop a family joining
end;
$$;
revoke all on function public.tutor_code_tell_short(uuid, integer, integer) from public, anon, authenticated, service_role;

-- 4b. the fee follows the use
select public.no_cap_patch('public.promo_use_link_session()',
$o$update public.tutor_discount_uses set session_id = new.resulting_session_id where request_id = new.id and session_id is null;$o$,
$n$update public.tutor_discount_uses set session_id = new.resulting_session_id where request_id = new.id and session_id is null;
  perform public.tutor_fee_charge(new.id);  -- NO CAP: the held fee is taken when the lesson is booked$n$);
select public.no_cap_patch('public.promo_return_use()',
$o$update public.tutor_discount_uses
     set returned_at = now(), returned_reason = left(new.status || ' / ' || new.payment_status, 200)
   where request_id = new.id and returned_at is null;$o$,
$n$update public.tutor_discount_uses
     set returned_at = now(), returned_reason = left(new.status || ' / ' || new.payment_status, 200)
   where request_id = new.id and returned_at is null;
  perform public.tutor_fee_return(new.id);  -- NO CAP: and the tutor's fee goes back with the use$n$);

-- 4c. a lesson the family pays nothing for
select public.no_cap_patch('public.send_request_wallet(uuid)',
$o$perform public.wallet_hold_for_request(v_req.id, v_uid, v_amount - v_discount);$o$,
$n$if v_amount - v_discount > 0 then perform public.wallet_hold_for_request(v_req.id, v_uid, v_amount - v_discount); end if;$n$);
select public.no_cap_patch('public.create_wallet_session(uuid,uuid,integer)',
$o$or coalesce(v_req.wallet_hold_rand, 0) < 1
     or not exists (select 1 from public.wallet_ledger where idempotency_key = 'hold:' || p_request_id) then$o$,
$n$or v_req.wallet_hold_rand is null or (v_req.wallet_hold_rand < 1 and v_req.tutor_discount_rand = 0)
     or (v_req.wallet_hold_rand > 0 and not exists (select 1 from public.wallet_ledger where idempotency_key = 'hold:' || p_request_id)) then$n$);
select public.no_cap_patch('public.create_wallet_session(uuid,uuid,integer)',
$o$perform public.wallet_post(v_req.requested_by_profile_id, 'charge', 0, -v_price, 'charge:' || p_request_id, p_tutor_id, null, p_request_id, v_session);$o$,
$n$if v_price > 0 then perform public.wallet_post(v_req.requested_by_profile_id, 'charge', 0, -v_price, 'charge:' || p_request_id, p_tutor_id, null, p_request_id, v_session); end if;$n$);
select public.no_cap_patch('public.create_wallet_session(uuid,uuid,integer)',
$o$|| ', ' || to_char(v_req.requested_start at time zone 'Africa/Johannesburg', 'FMDy FMDD FMMon HH24:MI') || ' SAST, is booked. R' || v_price
                || ' was taken from your credit. Open Sessions to see it and, closer to the time, the meeting link.'
           else 'Your session is booked. R' || v_price || ' was taken from your credit. Open Sessions to see your tutor and, closer to the time, the meeting link.' end,$o$,
$n$|| ', ' || to_char(v_req.requested_start at time zone 'Africa/Johannesburg', 'FMDy FMDD FMMon HH24:MI') || ' SAST, is booked. '
                || case when v_price > 0 then 'R' || v_price || ' was taken from your credit.' else 'Nothing was taken from your credit.' end || ' Open Sessions to see it and, closer to the time, the meeting link.'
           else 'Your session is booked. ' || case when v_price > 0 then 'R' || v_price || ' was taken from your credit.' else 'Nothing was taken from your credit.' end || ' Open Sessions to see your tutor and, closer to the time, the meeting link.' end,$n$);
select public.no_cap_patch('public.wallet_credit_tutor()',
$o$or not exists (select 1 from public.wallet_ledger where idempotency_key = 'charge:' || r.id)$o$,
$n$or (r.wallet_hold_rand > 0 and not exists (select 1 from public.wallet_ledger where idempotency_key = 'charge:' || r.id))$n$);
select public.no_cap_patch('public.cancel_session(uuid,text,boolean)',
$o$perform public.wallet_post(v_request.requested_by_profile_id, 'refund', v_request.wallet_hold_rand, 0, 'refund:' || p_session_id, v_uid,
                               'Session cancelled', v_request.id, p_session_id);$o$,
$n$if v_request.wallet_hold_rand > 0 then perform public.wallet_post(v_request.requested_by_profile_id, 'refund', v_request.wallet_hold_rand, 0, 'refund:' || p_session_id, v_uid,
                               'Session cancelled', v_request.id, p_session_id); end if;$n$);
select public.no_cap_patch('public.cancel_session(uuid,text,boolean)',
$o$'Your tutor cancelled the session. R' || v_request.wallet_hold_rand || ' is back in your credit.'$o$,
$n$'Your tutor cancelled the session. ' || case when v_request.wallet_hold_rand > 0 then 'R' || v_request.wallet_hold_rand || ' is back in your credit.' else 'Nothing had been taken from your credit.' end$n$);
select public.no_cap_patch('public.cancel_session(uuid,text,boolean)',
$o$'R' || v_request.wallet_hold_rand || ' is back in your credit.', p_session_id);$o$,
$n$case when v_request.wallet_hold_rand > 0 then 'R' || v_request.wallet_hold_rand || ' is back in your credit.' else 'Nothing had been taken from your credit.' end, p_session_id);$n$);
select public.no_cap_patch('public.closure_cancel_session(uuid,boolean)',
$o$perform public.wallet_post(v_r.requested_by_profile_id, 'refund', v_r.wallet_hold_rand, 0, 'refund:' || p_session, null,
                               'Session cancelled by an account closure', v_r.id, p_session);$o$,
$n$if v_r.wallet_hold_rand > 0 then perform public.wallet_post(v_r.requested_by_profile_id, 'refund', v_r.wallet_hold_rand, 0, 'refund:' || p_session, null,
                               'Session cancelled by an account closure', v_r.id, p_session); end if;$n$);
select public.no_cap_patch('public.record_late_cancel(uuid,text,uuid,text)',
$o$if s.id is null or r.id is null or coalesce(v_price, 0) <= 0 then$o$,
$n$if s.id is null or r.id is null or v_price is null or v_price < 0 or (v_price = 0 and coalesce(r.tutor_discount_rand, 0) = 0) then$n$);
select public.no_cap_patch('public.record_late_cancel(uuid,text,uuid,text)',
$o$'The family cancelled the lesson on ' || v_day || ' on the day itself, so they are not refunded. Your share of R' || trim_scale(greatest(coalesce(s.tutor_payout_amount, 0), 0))
            || ' is added to your earnings from ' || v_when || ', unless a refund is agreed because something serious happened to them.'$o$,
$n$'The family cancelled the lesson on ' || v_day || ' on the day itself, so they are not refunded. '
            || case when coalesce(s.tutor_payout_amount, 0) > 0 then 'Your share of R' || trim_scale(s.tutor_payout_amount) || ' is added to your earnings from ' || v_when || ', unless a refund is agreed because something serious happened to them.'
                    else 'The lesson counts as used under your discount, and no share is due for it.' end$n$);
select public.no_cap_patch('public.record_late_cancel(uuid,text,uuid,text)',
$o$'The lesson on ' || v_day || ' was cancelled on the day itself, so R' || trim_scale(v_price) || ' is not refunded. If something serious happened that you can prove,'
            || ' such as a death or a stay in hospital, email support@tutorlage.com with the proof and we will refund it.'$o$,
$n$case when v_price > 0 then 'The lesson on ' || v_day || ' was cancelled on the day itself, so R' || trim_scale(v_price) || ' is not refunded. If something serious happened that you can prove,'
            || ' such as a death or a stay in hospital, email support@tutorlage.com with the proof and we will refund it.'
          else 'The lesson on ' || v_day || ' was cancelled on the day itself. It counts as one of your discounted lessons. Nothing had been taken from your credit.' end$n$);
select public.no_cap_patch('public.late_cancel_pay_due()',
$o$or not exists (select 1 from public.wallet_ledger where idempotency_key = 'charge:' || x.request_id)$o$,
$n$or (x.price_rand > 0 and not exists (select 1 from public.wallet_ledger where idempotency_key = 'charge:' || x.request_id))$n$);
select public.no_cap_patch('public.admin_excuse_late_cancel(uuid,text,text,uuid)',
$o$perform public.wallet_post(r.requested_by_profile_id, 'refund', v_price::integer, 0, 'refund:' || p_session, auth.uid(),
                               'Serious event: lesson refunded', r.id, p_session);$o$,
$n$if v_price > 0 then perform public.wallet_post(r.requested_by_profile_id, 'refund', v_price::integer, 0, 'refund:' || p_session, auth.uid(),
                               'Serious event: lesson refunded', r.id, p_session); end if;$n$);
select public.no_cap_patch('public.admin_excuse_late_cancel(uuid,text,text,uuid)',
$o$case when r.payment_status = 'wallet_paid' then 'R' || trim_scale(v_price) || ' for the lesson on ' || v_day || ' is back in your credit.'$o$,
$n$case when v_price = 0 then 'The lesson on ' || v_day || ' no longer counts as one of your discounted lessons. Nothing had been taken from your credit.'
               when r.payment_status = 'wallet_paid' then 'R' || trim_scale(v_price) || ' for the lesson on ' || v_day || ' is back in your credit.'$n$);
select public.no_cap_patch('public.expire_stale_paid_requests()',
$o$'Your R' || coalesce(req.wallet_hold_rand, round(req.charged_amount)) /* PROMO CODES expiry 2 (CEO, 5 Nov 2026) */ || ' is back in your credit.'$o$,
$n$case when coalesce(req.wallet_hold_rand, 1) = 0 then 'Nothing had been taken from your credit.' else 'Your R' || coalesce(req.wallet_hold_rand, round(req.charged_amount)) /* PROMO CODES expiry 2 (CEO, 5 Nov 2026) */ || ' is back in your credit.' end$n$, 2);
select public.no_cap_patch('public.decline_session_request(uuid)',
$o$'Your R' || coalesce(v_req.wallet_hold_rand, round(v_req.charged_amount)) /* PROMO CODES decline (CEO, 5 Nov 2026) */ || ' is back in your credit.'$o$,
$n$case when coalesce(v_req.wallet_hold_rand, 1) = 0 then 'Nothing had been taken from your credit.' else 'Your R' || coalesce(v_req.wallet_hold_rand, round(v_req.charged_amount)) /* PROMO CODES decline (CEO, 5 Nov 2026) */ || ' is back in your credit.' end$n$);
select public.no_cap_patch('public.start_lesson_plan(uuid,uuid,uuid,text,date,timestamptz[],integer[],text,text,jsonb,uuid)',
$o$exists (select 1 from unnest(p_prices) x where x < 1)$o$,
$n$exists (select 1 from unnest(p_prices) x where x < 0)$n$);
select public.no_cap_patch('public.finish_lesson_plan(uuid,uuid[])',
$o$format('Your monthly plan with %s%s is booked: %s (SAST). R%s was taken from your credit. %s', v_tutor, v_subject, v_when, v_total,$o$,
$n$format('Your monthly plan with %s%s is booked: %s (SAST). %s %s', v_tutor, v_subject, v_when, case when v_total > 0 then 'R' || v_total || ' was taken from your credit.' else 'Nothing was taken from your credit.' end,$n$);
select public.no_cap_patch('public.request_custom_plan(uuid,uuid,uuid,text,date,timestamptz[],integer,text,text,text)',
$o$if p_price is null or p_price < 1 or$o$,
$n$if p_price is null or p_price < 0 or$n$);

-- 4d. lessons the family paid nothing for do not count towards hours or ratings
select public.no_cap_patch('public.fn_recalculate_tutor_tier(uuid)',
$o$from public.sessions where tutor_id = p_tutor_id and status = 'completed'$o$,
$n$from public.sessions where tutor_id = p_tutor_id and status = 'completed' and not (coalesce(gross_amount, 0) = 0 and tutor_discount_rand > 0)$n$, 2);
select public.no_cap_patch('public.fn_recalculate_tutor_tier(uuid)',
$o$from public.reviews where tutor_id = p_tutor_id;$o$,
$n$from public.reviews rv where rv.tutor_id = p_tutor_id and not exists (select 1 from public.sessions s0 where s0.id = rv.session_id and coalesce(s0.gross_amount, 0) = 0 and s0.tutor_discount_rand > 0);$n$);
-- and such a review is not shown to the public as one of the tutor's ratings (the tutor still reads it)
select public.no_cap_patch('public.public_tutor_reviews(uuid)',
$o$where r.tutor_id = p_tutor_id$o$,
$n$where r.tutor_id = p_tutor_id
    and (p_tutor_id is not distinct from auth.uid()
         or not exists (select 1 from public.sessions s0 where s0.id = r.session_id and coalesce(s0.gross_amount, 0) = 0 and s0.tutor_discount_rand > 0))$n$);

drop function public.no_cap_patch(regprocedure, text, text, integer);
