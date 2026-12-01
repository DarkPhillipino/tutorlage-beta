-- 1 Dec 2026 (PM line 130, queued after releases 2 and 3): FINANCE AND TUTORS' CODE FEES. PREPARED, NOT APPLIED. Run after release 3's files (no-cap).
--   * A finance refund AFTER a finished discounted lesson returns our fee to the tutor by itself, in the same share as the family gets back (all of it on a full
--     refund). It never blocks the refund.
--   * A finished lesson the family paid nothing for has nothing to refund: finance returns the tutor's fee on its own (admin_return_code_fee).
--   * The wallet screens can show the fees: per lesson (admin_wallet_sessions, now also listing the lessons paid nothing for) and in all (admin_code_fee_totals).
--   * admin_make_missing_tutor_codes refuses while automatic codes are off.
-- Rollback: Drake/programmer/rollbacks/20261211100000_code_fees_followups_ROLLBACK.sql
do $$
begin
  if to_regclass('public.tutor_code_fees') is null then
    raise exception 'code fees: run release 3''s no-cap files first (there is no table tutor_code_fees)';
  end if;
end $$;

-- 1. How much of a taken fee has gone back -------------------------------------------------------------------------------------------------------------------
alter table public.tutor_code_fees add column if not exists returned_rand integer not null default 0;
update public.tutor_code_fees set returned_rand = amount_rand where state = 'returned' and returned_rand <> amount_rand;
alter table public.tutor_code_fees drop constraint if exists tutor_code_fees_returned_check;
alter table public.tutor_code_fees add constraint tutor_code_fees_returned_check check (returned_rand >= 0 and returned_rand <= amount_rand);

-- The whole of what is left goes back when the lesson's use is given back (as before; now less anything a refund already returned).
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
    if f.amount_rand > f.returned_rand then
      perform public.wallet_post(f.tutor_id, 'refund', f.amount_rand - f.returned_rand, 0, 'fee-return:' || p_request, null, 'Our fee returned: the discounted lesson was refunded');
    end if;
    update public.tutor_code_fees set state = 'returned', returned_rand = amount_rand, settled_at = now() where request_id = p_request;
  end if;
exception when others then
  perform public.wallet_notify_finance('wallet_release_failed', 'A tutor''s code fee was not returned', format('Request %s: the fee could not be returned: %s', p_request, sqlerrm));
end;
$$;

-- A finance refund of a finished lesson: the same share of our fee goes back (rounded on the running total, so the parts never add up to more than the fee).
create or replace function public.tutor_fee_refund_share(p_request uuid, p_refunded_total integer, p_price integer, p_key uuid) returns integer language plpgsql security definer set search_path = public as $$
declare
  f public.tutor_code_fees;
  v_target integer;
  v_now integer;
begin
  select * into f from public.tutor_code_fees where request_id = p_request and state = 'charged' for update;
  if not found or p_price is null or p_price < 1 then
    return 0;
  end if;
  v_target := least(round(f.amount_rand::numeric * p_refunded_total / p_price)::integer, f.amount_rand);
  v_now := v_target - f.returned_rand;
  if v_now < 1 then
    return 0;
  end if;
  perform public.wallet_post(f.tutor_id, 'refund', v_now, 0, 'fee-refund:' || p_key, auth.uid(), 'Our fee returned: the family was refunded for a lesson you discounted');
  update public.tutor_code_fees set returned_rand = v_target, state = case when v_target = amount_rand then 'returned' else state end, settled_at = now() where request_id = p_request;
  perform public.wallet_notify(f.tutor_id, 'wallet_adjusted', 'Your balance was updated',
    format('R%s of our fee for a lesson you discounted is back in your earnings, because the family was refunded for it.', v_now));
  return v_now;
end;
$$;
revoke all on function public.tutor_fee_refund_share(uuid, integer, integer, uuid) from public, anon, authenticated, service_role;

-- PATCHES, each in place: the old words must occur once (spacing aside) or the file stops and changes nothing; a re-run is a no-op.
create or replace function public.code_fees_patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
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
  if v_n <> 1 then
    raise exception 'code fees: % : expected once, found % : %', p_fn, v_n, p_old;
  end if;
  execute regexp_replace(v_def, v_find, replace(v_new, '\', '\\'), 'g');
end;
$$;
revoke all on function public.code_fees_patch(regprocedure, text, text) from public, anon, authenticated, service_role;

-- 2. The finance refund returns the fee by itself ------------------------------------------------------------------------------------------------------------
select public.code_fees_patch('public.admin_refund_to_wallet(uuid,integer,text,boolean,uuid)',
$o$v_ledger uuid;$o$,
$n$v_ledger uuid;
  v_fee integer := 0;  -- CODE FEES: how much of our fee on a discounted lesson went back with this refund$n$);
select public.code_fees_patch('public.admin_refund_to_wallet(uuid,integer,text,boolean,uuid)',
$o$v_day := to_char(s.scheduled_start at time zone 'Africa/Johannesburg', 'FMDD FMMon');$o$,
$n$-- CODE FEES refund: our fee on a discounted lesson goes back to the tutor in the same share; never blocks the refund
  begin
    v_fee := public.tutor_fee_refund_share(r.id, v_done + p_amount, v_price, p_key);
  exception when others then
    perform public.wallet_notify_finance('wallet_release_failed', 'A tutor''s code fee was not returned',
      format('Session %s was refunded but the tutor''s code fee could not be returned: %s', p_session, sqlerrm));
  end;
  v_day := to_char(s.scheduled_start at time zone 'Africa/Johannesburg', 'FMDD FMMon');$n$);
select public.code_fees_patch('public.admin_refund_to_wallet(uuid,integer,text,boolean,uuid)',
$o$jsonb_build_object('amount_rand', p_amount, 'tutor_reduced_rand', v_reduced, 'tutor_shortfall_rand', v_short, 'reason', v_comment)$o$,
$n$jsonb_build_object('amount_rand', p_amount, 'tutor_reduced_rand', v_reduced, 'tutor_shortfall_rand', v_short, 'tutor_fee_returned_rand', v_fee, 'reason', v_comment)$n$);
select public.code_fees_patch('public.admin_refund_to_wallet(uuid,integer,text,boolean,uuid)',
$o$'tutor_credited', v_credit is not null, 'tutor_reduced_rand', v_reduced, 'tutor_shortfall_rand', v_short);$o$,
$n$'tutor_credited', v_credit is not null, 'tutor_reduced_rand', v_reduced, 'tutor_shortfall_rand', v_short, 'tutor_fee_returned_rand', v_fee);$n$);

-- 3. A lesson paid nothing for: the fee goes back on its own ----------------------------------------------------------------------------------------------------
create or replace function public.admin_return_code_fee(p_session uuid, p_comment text, p_key uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_comment text := nullif(btrim(coalesce(p_comment, '')), '');
  v_old uuid;
  s public.sessions;
  r public.session_requests;
  f public.tutor_code_fees;
  v_amount integer;
  v_ledger uuid;
begin
  if auth.uid() is null or not public.wallet_is_finance_admin() then
    raise exception 'Finance admins only' using errcode = '42501';
  end if;
  if p_key is null then
    raise exception 'The screen must send a one-time key' using errcode = '22023';
  end if;
  select l.id into v_old from public.wallet_ledger l where l.idempotency_key = 'fee-refund:' || p_key;
  if found then
    return jsonb_build_object('ledger_id', v_old, 'already', true);
  end if;
  if v_comment is null or length(v_comment) < 5 or length(v_comment) > 400 then
    raise exception 'A written reason is needed (5 to 400 characters)' using errcode = '22023';
  end if;
  select * into s from public.sessions where id = p_session for update;
  if not found then
    raise exception 'No such session' using errcode = 'P0002';
  end if;
  select * into r from public.session_requests q where q.resulting_session_id = p_session and q.paid_from_wallet for update;
  if not found or r.tutor_discount_rand is null or r.tutor_discount_rand < 1 then
    raise exception 'That lesson did not use a tutor''s discount code' using errcode = '22023';
  end if;
  if coalesce(r.wallet_hold_rand, -1) <> 0 then
    raise exception 'The family paid for that lesson: refund the family, and our fee goes back with the refund.' using errcode = '55000';
  end if;
  if s.status <> 'completed' then
    raise exception 'Only a finished session can be dealt with here. A booked session is cancelled instead, and then the fee goes back by itself.' using errcode = '55000';
  end if;
  select * into f from public.tutor_code_fees where request_id = r.id and state = 'charged' for update;
  if not found or f.amount_rand <= f.returned_rand then
    raise exception 'There is no fee of ours left to return for this lesson' using errcode = '55000';
  end if;
  v_amount := f.amount_rand - f.returned_rand;
  v_ledger := public.wallet_post(f.tutor_id, 'refund', v_amount, 0, 'fee-refund:' || p_key, auth.uid(), 'Our fee returned: ' || v_comment);
  update public.tutor_code_fees set returned_rand = amount_rand, state = 'returned', settled_at = now() where request_id = r.id;
  perform public.wallet_notify(f.tutor_id, 'wallet_adjusted', 'Your balance was updated',
    format('R%s of our fee for your lesson on %s is back in your earnings. %s', v_amount, to_char(s.scheduled_start at time zone 'Africa/Johannesburg', 'FMDD FMMon'), v_comment));
  perform public.log_admin_event('wallet_adjusted', 'session', p_session, jsonb_build_object('tutor_code_fee_returned_rand', v_amount, 'tutor_id', f.tutor_id, 'reason', v_comment));
  return jsonb_build_object('ledger_id', v_ledger, 'already', false, 'returned_rand', v_amount);
end;
$$;
revoke all on function public.admin_return_code_fee(uuid, text, uuid) from public, anon, service_role;
grant execute on function public.admin_return_code_fee(uuid, text, uuid) to authenticated;

-- 4. The screens -----------------------------------------------------------------------------------------------------------------------------------------------
-- The sessions a person's wallet paid for, now with the tutor's code: what the family's price was cut by, our fee on it and what of the fee went back. A lesson
-- the family paid nothing for has no charge line, so it is added from the request. (The columns changed, so the function is made again.)
drop function if exists public.admin_wallet_sessions(uuid);
create function public.admin_wallet_sessions(p_profile uuid)
returns table (session_id uuid, scheduled_start timestamptz, status text, price_rand integer, refunded_rand integer, tutor_id uuid,
               tutor_share_rand integer, tutor_credited boolean, tutor_reduced_rand integer, code_discount_rand integer, tutor_fee_rand integer, tutor_fee_returned_rand integer)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
begin
  if auth.uid() is null or not public.wallet_is_finance_admin() then
    raise exception 'Finance admins only' using errcode = '42501';
  end if;
  return query
    select s.id, s.scheduled_start, s.status::text, x.price,
           coalesce((select sum(a.available_delta) from public.wallet_ledger a where a.kind = 'refund' and a.session_id = s.id and a.profile_id = p_profile), 0)::integer,
           s.tutor_id,
           coalesce((select c.available_delta from public.wallet_ledger c where c.idempotency_key = 'credit:' || s.id), 0)::integer,
           exists (select 1 from public.wallet_ledger c where c.idempotency_key = 'credit:' || s.id),
           coalesce((select -sum(a.available_delta) from public.wallet_ledger a where a.kind = 'refund_reversal' and a.session_id = s.id), 0)::integer,
           coalesce(q.tutor_discount_rand, 0)::integer,
           coalesce(f.amount_rand, 0)::integer,
           coalesce(f.returned_rand, 0)::integer
    from (select l.session_id as sid, (-l.held_delta)::integer as price from public.wallet_ledger l where l.profile_id = p_profile and l.kind = 'charge' and l.session_id is not null
          union all
          select z.resulting_session_id, 0 from public.session_requests z
           where z.requested_by_profile_id = p_profile and z.paid_from_wallet and z.wallet_hold_rand = 0 and z.tutor_discount_rand > 0 and z.resulting_session_id is not null) x
    join public.sessions s on s.id = x.sid
    left join public.session_requests q on q.resulting_session_id = s.id and q.paid_from_wallet
    left join public.tutor_code_fees f on f.request_id = q.id and f.state in ('charged', 'returned')
    order by s.scheduled_start desc
    limit 25;
end;
$$;
revoke all on function public.admin_wallet_sessions(uuid) from public, anon;
grant execute on function public.admin_wallet_sessions(uuid) to authenticated, service_role;  -- the rights it had before it was made again

-- Our fees from tutors' codes in all: held for lessons not booked yet, taken (less what went back), and returned.
create or replace function public.admin_code_fee_totals() returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.wallet_is_finance_admin() then
    raise exception 'Finance admins only' using errcode = '42501';
  end if;
  return (select jsonb_build_object(
    'held_rand', coalesce(sum(f.amount_rand) filter (where f.state = 'held'), 0),
    'held_lessons', count(*) filter (where f.state = 'held'),
    'taken_rand', coalesce(sum(f.amount_rand - f.returned_rand) filter (where f.state in ('charged', 'returned')), 0),
    'taken_lessons', count(*) filter (where f.state = 'charged'),
    'returned_rand', coalesce(sum(f.returned_rand), 0))
    from public.tutor_code_fees f);
end;
$$;
revoke all on function public.admin_code_fee_totals() from public, anon, service_role;
grant execute on function public.admin_code_fee_totals() to authenticated;

-- 5. No Tutorlage codes by hand in bulk while automatic codes are off ------------------------------------------------------------------------------------------
select public.code_fees_patch('public.admin_make_missing_tutor_codes()',
$o$for t in select tp.id from public.tutor_profiles tp$o$,
$n$if not public.tutor_bonus_flag('tutor_personal_codes_auto', true) then  -- CODE FEES: off since our codes closed
    raise exception 'Automatic Tutorlage codes are switched off: tutors make their own discount codes. Nothing was made.' using errcode = '55000';
  end if;
  for t in select tp.id from public.tutor_profiles tp$n$);

drop function public.code_fees_patch(regprocedure, text, text);
