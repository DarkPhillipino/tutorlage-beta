-- COMMISSION AND TUTOR CREDIT TO THE CENT (PM line 128 F2, design accepted in line 140; Economist report of 30 Nov, C5). SWITCHED OFF. NOT APPLIED to production.
--
-- The wallet stays in whole rand: no wallet column changes. A tutor's cents are CARRIED per tutor (0 to 99) beside the wallet. One function posts an exact
-- amount: the whole rands go to the wallet through wallet_post, the rest is carried; taking money back takes the next whole rand up and carries the change.
-- So wallet rand plus carried cents is always the exact amount, and nothing is made or lost.
--
-- OFF (commission_in_cents_enabled = false): every figure is as before. A request records at the moment it is made whether it is worked to the cent, so
-- switching on or off never changes a lesson already asked for.
--
--   NEW setting   commission_in_cents_enabled (false)
--   NEW tables    tutor_cents (the carry), tutor_cents_ledger (append only; each line adds up by a table rule)
--   NEW columns   session_requests.in_cents; tutor_code_fees.amount_exact
--   WIDENED       tutor_code_fees.returned_rand, late_cancellations.tutor_reduced_rand and tutor_shortfall_rand: whole numbers become numbers to the cent
--   CHANGED       the functions listed in the patch block at the end (each change is marked F2c), and nothing else in them
--   Closing an account rounds the carry up to R1. A code fee holds the next whole rand up and gives the difference back through the carry when taken.
-- Undo: Drake/programmer/rollbacks/20261213100000_commission_in_cents_ROLLBACK.sql. Test: supabase/tests/commission_in_cents.sql.

insert into public.system_settings (setting_key, setting_value, description) values
  ('commission_in_cents_enabled', 'false'::jsonb,
   'Commission and tutor credit are worked to the cent, with each tutor''s cents carried beside the whole-rand wallet. Applies to requests made after it is switched on. OFF until the PM says; needs the Terms sentence first.')
on conflict (setting_key) do nothing;

alter table public.session_requests add column if not exists in_cents boolean not null default false;
alter table public.tutor_code_fees add column if not exists amount_exact numeric(12, 2) check (amount_exact > 0);
alter table public.tutor_code_fees alter column returned_rand type numeric;
alter table public.late_cancellations alter column tutor_reduced_rand type numeric;
alter table public.late_cancellations alter column tutor_shortfall_rand type numeric;

create table if not exists public.tutor_cents (
  profile_id uuid primary key,
  carry_cents integer not null default 0 check (carry_cents between 0 and 99),
  updated_at timestamptz not null default now()
);

create table if not exists public.tutor_cents_ledger (
  seq bigint generated always as identity primary key,
  profile_id uuid not null,
  kind text not null check (kind in ('session_credit', 'refund', 'refund_reversal', 'closing_round_up')),
  amount numeric(12, 2) not null check (amount <> 0),
  whole_rand integer not null,
  carry_before integer not null check (carry_before between 0 and 99),
  carry_after integer not null check (carry_after between 0 and 99),
  idempotency_key text not null unique check (length(idempotency_key) between 1 and 200),
  wallet_ledger_id uuid,
  request_id uuid,
  session_id uuid,
  actor_id uuid,
  note text check (length(note) <= 500),
  created_at timestamptz not null default now(),
  constraint tutor_cents_adds_up check (carry_before + (amount * 100)::bigint = carry_after + whole_rand::bigint * 100),
  constraint tutor_cents_direction check ((kind = 'refund_reversal') = (amount < 0)),
  constraint tutor_cents_wallet_line check ((whole_rand = 0) = (wallet_ledger_id is null))
);
create index if not exists tutor_cents_ledger_profile on public.tutor_cents_ledger (profile_id, seq);
create index if not exists tutor_cents_ledger_session on public.tutor_cents_ledger (session_id) where session_id is not null;
alter table public.tutor_cents enable row level security;
alter table public.tutor_cents_ledger enable row level security;
revoke all on public.tutor_cents, public.tutor_cents_ledger from public, anon, authenticated;

-- The lines are only added to (the retention clean-up removes them together with the wallet), and the carry changes only through the functions below.
create or replace function public.tutor_cents_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'DELETE' and coalesce(current_setting('tutorlage.purging_wallet_ledger', true), '') = 'on' then
    return old;
  end if;
  if tg_table_name = 'tutor_cents' then
    if tg_op = 'INSERT' and new.carry_cents = 0 then
      return new;
    end if;
    if tg_op = 'UPDATE' and coalesce(current_setting('tutorlage.cents_writing', true), '') = 'on' and new.profile_id = old.profile_id then
      return new;
    end if;
  end if;
  raise exception 'A tutor''s carried cents change only through their ledger' using errcode = '42501';
end
$$;
revoke all on function public.tutor_cents_guard() from public, anon, authenticated;
drop trigger if exists tutor_cents_ledger_no_change on public.tutor_cents_ledger;
create trigger tutor_cents_ledger_no_change before delete or update on public.tutor_cents_ledger for each row execute function public.tutor_cents_guard();
drop trigger if exists tutor_cents_ledger_no_truncate on public.tutor_cents_ledger;
create trigger tutor_cents_ledger_no_truncate before truncate on public.tutor_cents_ledger for each statement execute function public.tutor_cents_guard();
drop trigger if exists tutor_cents_guard_row on public.tutor_cents;
create trigger tutor_cents_guard_row before insert or update or delete on public.tutor_cents for each row execute function public.tutor_cents_guard();
drop trigger if exists tutor_cents_guard_truncate on public.tutor_cents;
create trigger tutor_cents_guard_truncate before truncate on public.tutor_cents for each statement execute function public.tutor_cents_guard();

-- A visit's travel is paid to the tutor when the lesson's credit is posted. A credit wholly carried (under R1) has no wallet line, so it starts it from here.
drop trigger if exists trg_settle_lesson_travel_cents on public.tutor_cents_ledger;
create trigger trg_settle_lesson_travel_cents after insert on public.tutor_cents_ledger for each row
  when (new.whole_rand = 0 and new.kind = 'session_credit' and new.session_id is not null) execute function public.settle_lesson_travel();

-- Whether a request is worked to the cent is fixed when it is made, whoever makes it; nobody using the app can write it.
create or replace function public.request_set_in_cents()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  new.in_cents := coalesce((select s.setting_value = 'true'::jsonb from public.system_settings s where s.setting_key = 'commission_in_cents_enabled'), false);
  return new;
end
$$;
revoke all on function public.request_set_in_cents() from public, anon, authenticated;
drop trigger if exists zz_request_set_in_cents on public.session_requests;
create trigger zz_request_set_in_cents before insert on public.session_requests for each row execute function public.request_set_in_cents();

create or replace function public.request_keep_in_cents()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user in ('authenticated', 'anon') then
    new.in_cents := old.in_cents;
  end if;
  return new;
end
$$;
revoke all on function public.request_keep_in_cents() from public, anon, authenticated;
drop trigger if exists zz_request_keep_in_cents on public.session_requests;
create trigger zz_request_keep_in_cents before update on public.session_requests for each row execute function public.request_keep_in_cents();

-- "R227" for a whole amount, "R57.60" for one with cents.
create or replace function public.rand_text(p_amount numeric)
returns text
language sql
immutable
set search_path = public
as $$
  select 'R' || case when p_amount = trunc(p_amount) then trunc(p_amount)::bigint::text else to_char(p_amount, 'FM999999999990.00') end;
$$;
revoke all on function public.rand_text(numeric) from public, anon, authenticated;

create or replace function public.commission_in_cents_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select s.setting_value = 'true'::jsonb from public.system_settings s where s.setting_key = 'commission_in_cents_enabled'), false);
$$;
revoke all on function public.commission_in_cents_on() from public, anon, authenticated;

-- THE ONE ANSWER to "what is our commission on this request, in rand": to the cent where the request is worked in cents, else rounded to p_places as before
-- (0 for credit, 2 for a card charge). null where no rate is set.
create or replace function public.request_commission_rand(p_request_id uuid, p_tutor_tier integer, p_list numeric, p_places integer)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select round(p_list * public.request_commission_pct(r.id, p_tutor_tier) / 100, case when r.in_cents then 2 else p_places end)
    from public.session_requests r where r.id = p_request_id;
$$;
revoke all on function public.request_commission_rand(uuid, integer, numeric, integer) from public, anon, authenticated;

-- The same for a figure shown before any request exists (a tutor's own code): the tutor's level today.
create or replace function public.tutor_commission_rand(p_tutor uuid, p_list numeric)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select round(p_list * s.commission_rate_pct / 100, case when public.commission_in_cents_on() then 2 else 0 end)
    from public.tutor_profiles tp join public.sub_tier_definitions s on s.id = tp.current_sub_tier_id where tp.id = p_tutor;
$$;
revoke all on function public.tutor_commission_rand(uuid, numeric) from public, anon, authenticated;

-- What a tutor owes us on a lesson they discounted: our commission less what the family pays, never below nothing.
create or replace function public.tutor_code_owes_exact(p_commission numeric, p_list numeric, p_off numeric)
returns numeric
language sql
immutable
set search_path = public
as $$
  select greatest(p_commission - (p_list - p_off), 0);
$$;
revoke all on function public.tutor_code_owes_exact(numeric, numeric, numeric) from public, anon, authenticated;

create or replace function public.account_is_closed(p_profile uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.account_closures c where c.profile_id = p_profile and c.status in ('closed', 'db_deleted', 'done'));
$$;
revoke all on function public.account_is_closed(uuid) from public, anon, authenticated;

-- R1 where cents are carried (what closing the account would add to the wallet), else nothing.
create or replace function public.tutor_cents_up_rand(p_profile uuid)
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select case when exists (select 1 from public.tutor_cents c where c.profile_id = p_profile and c.carry_cents > 0) then 1 else 0 end;
$$;
revoke all on function public.tutor_cents_up_rand(uuid) from public, anon, authenticated;

-- A closed account is owed whole rand: the carry becomes R1 in the wallet. 1 where it did, 0 where nothing was carried.
create or replace function public.tutor_cents_round_up(p_profile uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_carry integer;
  v_key text;
  v_wallet uuid;
begin
  perform 1 from public.wallets where profile_id = p_profile for update;
  select carry_cents into v_carry from public.tutor_cents where profile_id = p_profile for update;
  if coalesce(v_carry, 0) = 0 then
    return 0;
  end if;
  v_key := 'centsclose:' || p_profile || ':' || (select count(*) + 1 from public.tutor_cents_ledger where profile_id = p_profile and kind = 'closing_round_up');
  v_wallet := public.wallet_post(p_profile, 'adjustment', 1, 0, v_key, null, 'Cents rounded up to R1 because the account is closed');
  insert into public.tutor_cents_ledger (profile_id, kind, amount, whole_rand, carry_before, carry_after, idempotency_key, wallet_ledger_id, note)
  values (p_profile, 'closing_round_up', (100 - v_carry)::numeric / 100, 1, v_carry, 0, v_key, v_wallet, 'Cents rounded up to R1 because the account is closed');
  perform set_config('tutorlage.cents_writing', 'on', true);
  update public.tutor_cents set carry_cents = 0, updated_at = now() where profile_id = p_profile;
  perform set_config('tutorlage.cents_writing', 'off', true);
  return 1;
end
$$;
revoke all on function public.tutor_cents_round_up(uuid) from public, anon, authenticated;

-- THE ONE FUNCTION that moves an exact amount to or from a tutor. The answer is the whole rand that moved in the wallet (negative when taken; 0 when it only
-- moved the carry). A taking the wallet cannot cover raises 'wallet_too_low' and changes nothing. The same key twice changes nothing.
create or replace function public.tutor_cents_post(p_profile uuid, p_kind text, p_amount numeric, p_key text, p_actor uuid default null, p_note text default null,
                                                  p_request uuid default null, p_session uuid default null)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old public.tutor_cents_ledger;
  v_carry integer;
  v_total bigint;
  v_whole integer;
  v_after integer;
  v_wallet uuid;
begin
  if p_key is null or length(btrim(p_key)) = 0 then
    raise exception 'A posting needs an idempotency key' using errcode = '22023';
  end if;
  if p_amount is null or p_amount = 0 or p_amount <> round(p_amount, 2) or p_kind is null or p_kind not in ('session_credit', 'refund', 'refund_reversal')
     or (p_kind = 'refund_reversal') <> (p_amount < 0) then
    raise exception 'That is not a posting to the cent' using errcode = '22023';
  end if;
  perform public.wallet_ensure(p_profile);
  perform 1 from public.wallets where profile_id = p_profile for update;
  select * into v_old from public.tutor_cents_ledger where idempotency_key = p_key;
  if found then
    if v_old.profile_id <> p_profile or v_old.kind <> p_kind or v_old.amount <> p_amount then
      raise exception 'That posting key was already used for a different posting' using errcode = '23505';
    end if;
    return v_old.whole_rand;
  end if;
  insert into public.tutor_cents (profile_id) values (p_profile) on conflict (profile_id) do nothing;
  select carry_cents into v_carry from public.tutor_cents where profile_id = p_profile for update;
  v_total := v_carry + (p_amount * 100)::bigint;
  v_whole := floor(v_total / 100.0)::integer;
  v_after := (v_total - v_whole * 100)::integer;
  if v_whole <> 0 then
    v_wallet := public.wallet_post(p_profile, p_kind, v_whole, 0, p_key, p_actor, p_note, p_request, p_session);
  end if;
  insert into public.tutor_cents_ledger (profile_id, kind, amount, whole_rand, carry_before, carry_after, idempotency_key, wallet_ledger_id, request_id, session_id, actor_id, note)
  values (p_profile, p_kind, p_amount, v_whole, v_carry, v_after, p_key, v_wallet, p_request, p_session, p_actor, p_note);
  perform set_config('tutorlage.cents_writing', 'on', true);
  update public.tutor_cents set carry_cents = v_after, updated_at = now() where profile_id = p_profile;
  perform set_config('tutorlage.cents_writing', 'off', true);
  -- money that arrives for an account already closed is rounded up at once
  if v_after > 0 and public.account_is_closed(p_profile) then
    perform public.tutor_cents_round_up(p_profile);
  end if;
  return v_whole;
end
$$;
revoke all on function public.tutor_cents_post(uuid, text, numeric, text, uuid, text, uuid, uuid) from public, anon, authenticated;

-- A lesson's share to the cent, with the notice that says the exact figure and what is carried.
create or replace function public.tutor_cents_credit_lesson(p_tutor uuid, p_amount numeric, p_request uuid, p_session uuid, p_note text, p_what text)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_whole integer;
  v_carry integer;
  v_new boolean := not exists (select 1 from public.tutor_cents_ledger where idempotency_key = 'credit:' || p_session);
begin
  v_whole := public.tutor_cents_post(p_tutor, 'session_credit', p_amount, 'credit:' || p_session, null, p_note, p_request, p_session);
  if v_new then
    select carry_cents into v_carry from public.tutor_cents where profile_id = p_tutor;
    perform public.wallet_notify(p_tutor, 'wallet_session_credit', 'Money added to your earnings',
      format('%s %s Cents carried to next time: %sc.', public.rand_text(p_amount), p_what, coalesce(v_carry, 0)));
  end if;
  return v_whole;
end
$$;
revoke all on function public.tutor_cents_credit_lesson(uuid, numeric, uuid, uuid, text, text) from public, anon, authenticated;

-- A tutor's own exact figures, for the earnings screen: the carry, and the latest lines. null for anyone with none.
create or replace function public.my_tutor_cents()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if not exists (select 1 from public.tutor_cents_ledger where profile_id = v_uid) then
    return null;
  end if;
  return jsonb_build_object(
    'carry_cents', coalesce((select c.carry_cents from public.tutor_cents c where c.profile_id = v_uid), 0),
    'lines', (select coalesce(jsonb_agg(jsonb_build_object('at', x.created_at, 'kind', x.kind, 'amount', x.amount, 'wallet_rand', x.whole_rand, 'carry_after', x.carry_after,
                       'lesson_start', s.scheduled_start, 'note', x.note) order by x.seq desc), '[]'::jsonb)
                from (select * from public.tutor_cents_ledger l where l.profile_id = v_uid order by l.seq desc limit 50) x
                left join public.sessions s on s.id = x.session_id));
end
$$;
revoke all on function public.my_tutor_cents() from public, anon;
grant execute on function public.my_tutor_cents() to authenticated;

-- ---- the functions that change, one piece at a time (each piece carries the mark F2c; running the file again changes nothing) -----------------------------
do $f2c$
declare
  f record;
  c record;
  v_def text;
  v_start text;
  v_role text;
begin
  create temporary table if not exists tl_patches_f2c (fn text, n integer, old text, new text, grants text[]) on commit drop;
  delete from tl_patches_f2c;
  insert into tl_patches_f2c values
      ($p$public.create_wallet_session(uuid, uuid, integer)$p$, 1, $p$  v_comm integer;
$p$, $p$  v_comm numeric(12, 2);  /* F2c */
$p$, null::text[]),
      ($p$public.create_wallet_session(uuid, uuid, integer)$p$, 2, $p$  v_comm := round(v_list * v_pct / 100)::integer;$p$, $p$  v_comm := public.request_commission_rand(p_request_id, p_tier, v_list, 0);  /* F2c */$p$, null::text[]),
      ($p$public.claim_session_request(uuid, uuid)$p$, 1, $p$  v_commission_amount := round(v_req.charged_amount * v_commission / 100, 2);$p$, $p$  v_commission_amount := public.request_commission_rand(p_request_id, v_tutor.current_tier_id, v_req.charged_amount, 2);  /* F2c */$p$, null::text[]),
      ($p$public.wallet_credit_tutor()$p$, 1, $p$  if exists (select 1 from public.wallet_ledger where idempotency_key = 'credit:' || new.id) then
    return new;
  end if;$p$, $p$  if exists (select 1 from public.wallet_ledger where idempotency_key = 'credit:' || new.id)
     or exists (select 1 from public.tutor_cents_ledger where idempotency_key = 'credit:' || new.id) /* F2c */ then
    return new;
  end if;$p$, null::text[]),
      ($p$public.wallet_credit_tutor()$p$, 2, $p$      v_share := new.tutor_payout_amount::integer;
      if v_share > 0 then$p$, $p$      if r.in_cents then  /* F2c */
        v_share := 0;
        if new.tutor_payout_amount > 0 then
          perform public.tutor_cents_credit_lesson(new.tutor_id, new.tutor_payout_amount, r.id, new.id, 'Session completed', 'for a completed session was added to your earnings.');
        end if;
      else
        v_share := new.tutor_payout_amount::integer;
      end if;
      if v_share > 0 then$p$, null::text[]),
      ($p$public.wallet_credit_card_session(uuid)$p$, 1, $p$  if exists (select 1 from public.wallet_ledger where idempotency_key = 'credit:' || p_session) then
    return 0;
  end if;$p$, $p$  if exists (select 1 from public.wallet_ledger where idempotency_key = 'credit:' || p_session)
     or exists (select 1 from public.tutor_cents_ledger where idempotency_key = 'credit:' || p_session) /* F2c */ then
    return 0;
  end if;$p$, null::text[]),
      ($p$public.wallet_credit_card_session(uuid)$p$, 2, $p$  if v_expected <> round(v_expected) then$p$, $p$  if v_expected <> round(v_expected) and not r.in_cents /* F2c */ then$p$, null::text[]),
      ($p$public.wallet_credit_card_session(uuid)$p$, 3, $p$  v_share := v_expected::integer;
$p$, $p$  if r.in_cents then  /* F2c */
    if v_expected = 0 then
      return 0;
    end if;
    return public.tutor_cents_credit_lesson(s.tutor_id, v_expected, r.id, p_session, 'Session completed (card payment)', 'for a completed session was added to your earnings.');
  end if;
  v_share := v_expected::integer;
$p$, null::text[]),
      ($p$public.late_cancel_pay_due()$p$, 1, $p$      if x.tutor_share_rand <> round(x.tutor_share_rand) then$p$, $p$      if x.tutor_share_rand <> round(x.tutor_share_rand) and not coalesce(r.in_cents, false) /* F2c */ then$p$, null::text[]),
      ($p$public.late_cancel_pay_due()$p$, 2, $p$      v_share := x.tutor_share_rand::integer;
$p$, $p$      if r.in_cents then  /* F2c */
        v_share := 0;
        if x.tutor_share_rand > 0 then
          perform public.tutor_cents_credit_lesson(x.tutor_id, x.tutor_share_rand, x.request_id, x.session_id, 'Lesson cancelled on the day',
            format('was added to your earnings for the lesson on %s that the family cancelled on the day.', to_char(x.lesson_start at time zone 'Africa/Johannesburg', 'FMDD FMMon')));
        end if;
      else
        v_share := x.tutor_share_rand::integer;
      end if;
$p$, null::text[]),
      ($p$public.record_late_cancel(uuid, text, uuid, text)$p$, 1, $p$'Your share of R' || trim_scale(s.tutor_payout_amount) || ' is added$p$, $p$'Your share of ' || public.rand_text(s.tutor_payout_amount) /* F2c */ || ' is added$p$, null::text[]),
      ($p$public.admin_excuse_late_cancel(uuid, text, text, uuid)$p$, 1, $p$  v_reduced integer := 0;
  v_short integer := 0;
$p$, $p$  v_reduced numeric := 0;  /* F2c */
  v_short numeric := 0;
$p$, null::text[]),
      ($p$public.admin_excuse_late_cancel(uuid, text, text, uuid)$p$, 2, $p$    return jsonb_build_object('already', true, 'refunded_rand', trim_scale(l.price_rand), 'tutor_reduced_rand', l.tutor_reduced_rand, 'tutor_shortfall_rand', l.tutor_shortfall_rand);$p$, $p$    return jsonb_build_object('already', true, 'refunded_rand', trim_scale(l.price_rand), 'tutor_reduced_rand', trim_scale(l.tutor_reduced_rand) /* F2c */, 'tutor_shortfall_rand', trim_scale(l.tutor_shortfall_rand));$p$, null::text[]),
      ($p$public.admin_excuse_late_cancel(uuid, text, text, uuid)$p$, 3, $p$      perform public.wallet_post(l.tutor_id, 'refund_reversal', -(l.tutor_share_rand::integer), 0, 'excusetutor:' || p_session, auth.uid(),
                                 'A lesson cancelled on the day was refunded', r.id, p_session);
      v_reduced := l.tutor_share_rand::integer;$p$, $p$      if r.in_cents then  /* F2c */
        perform public.tutor_cents_post(l.tutor_id, 'refund_reversal', -l.tutor_share_rand, 'excusetutor:' || p_session, auth.uid(),
                                        'A lesson cancelled on the day was refunded', r.id, p_session);
      else
        perform public.wallet_post(l.tutor_id, 'refund_reversal', -(l.tutor_share_rand::integer), 0, 'excusetutor:' || p_session, auth.uid(),
                                   'A lesson cancelled on the day was refunded', r.id, p_session);
      end if;
      v_reduced := trim_scale(l.tutor_share_rand);$p$, null::text[]),
      ($p$public.admin_excuse_late_cancel(uuid, text, text, uuid)$p$, 4, $p$      v_short := l.tutor_share_rand::integer;$p$, $p$      v_short := trim_scale(l.tutor_share_rand);  /* F2c */$p$, null::text[]),
      ($p$public.admin_excuse_late_cancel(uuid, text, text, uuid)$p$, 5, $p$            || case when v_reduced > 0 then 'R' || v_reduced || ' was taken back from your earnings.'
                    when v_short > 0 then 'We will contact you about the R' || v_short || ' you were paid for it.'$p$, $p$            || case when v_reduced > 0 then public.rand_text(v_reduced) /* F2c */ || ' was taken back from your earnings.'
                    when v_short > 0 then 'We will contact you about the ' || public.rand_text(v_short) || ' you were paid for it.'$p$, null::text[]),
      ($p$public.admin_excuse_late_cancel(uuid, text, text, uuid)$p$, 6, $p$  return jsonb_build_object('already', false, 'refunded_rand', trim_scale(v_price), 'tutor_reduced_rand', v_reduced, 'tutor_shortfall_rand', v_short, 'was_booked', v_new);$p$, $p$  return jsonb_build_object('already', false, 'refunded_rand', trim_scale(v_price), 'tutor_reduced_rand', trim_scale(v_reduced) /* F2c */, 'tutor_shortfall_rand', trim_scale(v_short), 'was_booked', v_new);$p$, null::text[]),
      ($p$public.admin_refund_to_wallet(uuid, integer, text, boolean, uuid)$p$, 1, $p$  v_credit integer;
  v_reversed integer;
  v_reduce integer := 0;
  v_reduced integer := 0;
  v_short integer := 0;$p$, $p$  v_credit numeric;  /* F2c */
  v_reversed numeric;
  v_reduce numeric := 0;
  v_reduced numeric := 0;
  v_short numeric := 0;$p$, null::text[]),
      ($p$public.admin_refund_to_wallet(uuid, integer, text, boolean, uuid)$p$, 2, $p$  v_fee integer := 0;$p$, $p$  v_fee numeric := 0;  /* F2c */$p$, null::text[]),
      ($p$public.admin_refund_to_wallet(uuid, integer, text, boolean, uuid)$p$, 3, $p$  select coalesce(-sum(l.available_delta), 0) into v_reversed from public.wallet_ledger l where l.kind = 'refund_reversal' and l.session_id = p_session;
$p$, $p$  select coalesce(-sum(l.available_delta), 0) into v_reversed from public.wallet_ledger l where l.kind = 'refund_reversal' and l.session_id = p_session;
  if r.in_cents then  /* F2c */
    select l.amount into v_credit from public.tutor_cents_ledger l where l.idempotency_key = 'credit:' || p_session;
    select coalesce(-sum(l.amount), 0) into v_reversed from public.tutor_cents_ledger l where l.kind = 'refund_reversal' and l.session_id = p_session;
  end if;
$p$, null::text[]),
      ($p$public.admin_refund_to_wallet(uuid, integer, text, boolean, uuid)$p$, 4, $p$    v_reduce := greatest(round((v_done + p_amount)::numeric * v_credit / v_price)::integer - v_reversed, 0);$p$, $p$    v_reduce := trim_scale(greatest(round((v_done + p_amount)::numeric * v_credit / v_price, case when r.in_cents then 2 else 0 end) /* F2c */ - v_reversed, 0));$p$, null::text[]),
      ($p$public.admin_refund_to_wallet(uuid, integer, text, boolean, uuid)$p$, 5, $p$      perform public.wallet_post(s.tutor_id, 'refund_reversal', -v_reduce, 0, 'adminrefundtutor:' || p_key, auth.uid(), 'The learner was refunded for this session', r.id, p_session);
$p$, $p$      if r.in_cents then  /* F2c */
        perform public.tutor_cents_post(s.tutor_id, 'refund_reversal', -v_reduce, 'adminrefundtutor:' || p_key, auth.uid(), 'The learner was refunded for this session', r.id, p_session);
      else
        perform public.wallet_post(s.tutor_id, 'refund_reversal', -(v_reduce::integer), 0, 'adminrefundtutor:' || p_key, auth.uid(), 'The learner was refunded for this session', r.id, p_session);
      end if;
$p$, null::text[]),
      ($p$public.admin_refund_to_wallet(uuid, integer, text, boolean, uuid)$p$, 6, $p$      format('R%s was taken from your earnings because the learner was refunded for your session on %s.', v_reduced, v_day));$p$, $p$      format('%s was taken from your earnings because the learner was refunded for your session on %s.', public.rand_text(v_reduced) /* F2c */, v_day));$p$, null::text[]),
      ($p$public.admin_refund_to_wallet(uuid, integer, text, boolean, uuid)$p$, 7, $p$    jsonb_build_object('amount_rand', p_amount, 'tutor_reduced_rand', v_reduced, 'tutor_shortfall_rand', v_short, 'tutor_fee_returned_rand', v_fee, 'reason', v_comment));$p$, $p$    jsonb_build_object('amount_rand', p_amount, 'tutor_reduced_rand', trim_scale(v_reduced) /* F2c */, 'tutor_shortfall_rand', trim_scale(v_short), 'tutor_fee_returned_rand', trim_scale(v_fee), 'reason', v_comment));$p$, null::text[]),
      ($p$public.admin_refund_to_wallet(uuid, integer, text, boolean, uuid)$p$, 8, $p$    'tutor_credited', v_credit is not null, 'tutor_reduced_rand', v_reduced, 'tutor_shortfall_rand', v_short, 'tutor_fee_returned_rand', v_fee);$p$, $p$    'tutor_credited', v_credit is not null, 'tutor_reduced_rand', trim_scale(v_reduced) /* F2c */, 'tutor_shortfall_rand', trim_scale(v_short), 'tutor_fee_returned_rand', trim_scale(v_fee));$p$, null::text[]),
      ($p$public.tutor_discount_take(uuid, uuid, integer)$p$, 1, $p$  v_owes integer;
$p$, $p$  v_owes integer;
  v_exact numeric(12, 2);  /* F2c */
$p$, null::text[]),
      ($p$public.tutor_discount_take(uuid, uuid, integer)$p$, 2, $p$  select q.requested_tutor_id, q.requested_start into r from public.session_requests q where q.id = p_request;$p$, $p$  select q.requested_tutor_id, q.requested_start, q.in_cents /* F2c */ into r from public.session_requests q where q.id = p_request;$p$, null::text[]),
      ($p$public.tutor_discount_take(uuid, uuid, integer)$p$, 3, $p$  v_owes := public.tutor_code_owes(p_list, v_off, v_pct);
$p$, $p$  v_exact := public.tutor_code_owes_exact(public.request_commission_rand(p_request, (select tp.current_tier_id from public.tutor_profiles tp where tp.id = r.requested_tutor_id), p_list, 0), p_list, v_off);  /* F2c */
  v_owes := ceil(v_exact)::integer;  -- the next whole rand up is held; the change comes back through the carry when the fee is taken
$p$, null::text[]),
      ($p$public.tutor_discount_take(uuid, uuid, integer)$p$, 4, $p$    insert into public.tutor_code_fees (request_id, tutor_id, amount_rand) values (p_request, r.requested_tutor_id, v_owes);$p$, $p$    insert into public.tutor_code_fees (request_id, tutor_id, amount_rand, amount_exact) values (p_request, r.requested_tutor_id, v_owes, case when r.in_cents then v_exact end);  /* F2c */$p$, null::text[]),
      ($p$public.tutor_fee_charge(uuid)$p$, 1, $p$  update public.tutor_code_fees set state = 'charged', settled_at = now() where request_id = p_request;
$p$, $p$  update public.tutor_code_fees set state = 'charged', settled_at = now() where request_id = p_request;
  if f.amount_rand > f.amount_exact then  /* F2c: what was held above the exact fee goes back */
    perform public.tutor_cents_post(f.tutor_id, 'refund', f.amount_rand - f.amount_exact, 'fee-change:' || p_request, null, 'The cents of a held fee, given back');
  end if;
$p$, null::text[]),
      ($p$public.tutor_fee_return(uuid)$p$, 1, $p$    if f.amount_rand > f.returned_rand then
      perform public.wallet_post(f.tutor_id, 'refund', f.amount_rand - f.returned_rand, 0, 'fee-return:' || p_request, null, 'Our fee returned: the discounted lesson was refunded');
    end if;
    update public.tutor_code_fees set state = 'returned', returned_rand = amount_rand, settled_at = now() where request_id = p_request;$p$, $p$    if coalesce(f.amount_exact, f.amount_rand) > f.returned_rand then  /* F2c */
      if f.amount_exact is not null then
        perform public.tutor_cents_post(f.tutor_id, 'refund', f.amount_exact - f.returned_rand, 'fee-return:' || p_request, null, 'Our fee returned: the discounted lesson was refunded');
      else
        perform public.wallet_post(f.tutor_id, 'refund', (f.amount_rand - f.returned_rand)::integer, 0, 'fee-return:' || p_request, null, 'Our fee returned: the discounted lesson was refunded');
      end if;
    end if;
    update public.tutor_code_fees set state = 'returned', returned_rand = trim_scale(coalesce(amount_exact, amount_rand)), settled_at = now() where request_id = p_request;$p$, null::text[]),
      ($p$public.tutor_fee_refund_share(uuid, integer, integer, uuid)$p$, 1, $p$ RETURNS integer
$p$, $p$ RETURNS numeric
$p$, array[]::text[]),
      ($p$public.tutor_fee_refund_share(uuid, integer, integer, uuid)$p$, 2, $p$  v_target integer;
  v_now integer;$p$, $p$  v_target numeric(12, 2);  /* F2c */
  v_now numeric(12, 2);
  v_fee numeric(12, 2);$p$, array[]::text[]),
      ($p$public.tutor_fee_refund_share(uuid, integer, integer, uuid)$p$, 3, $p$  v_target := least(round(f.amount_rand::numeric * p_refunded_total / p_price)::integer, f.amount_rand);
  v_now := v_target - f.returned_rand;
  if v_now < 1 then
    return 0;
  end if;
  perform public.wallet_post(f.tutor_id, 'refund', v_now, 0, 'fee-refund:' || p_key, auth.uid(), 'Our fee returned: the family was refunded for a lesson you discounted');
  update public.tutor_code_fees set returned_rand = v_target, state = case when v_target = amount_rand then 'returned' else state end, settled_at = now() where request_id = p_request;$p$, $p$  v_fee := coalesce(f.amount_exact, f.amount_rand);  /* F2c */
  v_target := least(round(v_fee * p_refunded_total / p_price, case when f.amount_exact is null then 0 else 2 end), v_fee);
  v_now := v_target - f.returned_rand;
  if v_now <= 0 then
    return 0;
  end if;
  if f.amount_exact is not null then
    perform public.tutor_cents_post(f.tutor_id, 'refund', v_now, 'fee-refund:' || p_key, auth.uid(), 'Our fee returned: the family was refunded for a lesson you discounted');
  else
    perform public.wallet_post(f.tutor_id, 'refund', v_now::integer, 0, 'fee-refund:' || p_key, auth.uid(), 'Our fee returned: the family was refunded for a lesson you discounted');
  end if;
  update public.tutor_code_fees set returned_rand = trim_scale(v_target), state = case when v_target = v_fee then 'returned' else state end, settled_at = now() where request_id = p_request;$p$, array[]::text[]),
      ($p$public.tutor_fee_refund_share(uuid, integer, integer, uuid)$p$, 4, $p$    format('R%s of our fee for a lesson you discounted is back in your earnings, because the family was refunded for it.', v_now));
  return v_now;$p$, $p$    format('%s of our fee for a lesson you discounted is back in your earnings, because the family was refunded for it.', public.rand_text(v_now) /* F2c */));
  return trim_scale(v_now);$p$, array[]::text[]),
      ($p$public.admin_return_code_fee(uuid, text, uuid)$p$, 1, $p$  v_amount integer;
$p$, $p$  v_amount numeric(12, 2);  /* F2c */
$p$, null::text[]),
      ($p$public.admin_return_code_fee(uuid, text, uuid)$p$, 2, $p$  if found then
    return jsonb_build_object('ledger_id', v_old, 'already', true);
  end if;$p$, $p$  if found or exists (select 1 from public.tutor_cents_ledger c where c.idempotency_key = 'fee-refund:' || p_key) /* F2c */ then
    return jsonb_build_object('ledger_id', v_old, 'already', true);
  end if;$p$, null::text[]),
      ($p$public.admin_return_code_fee(uuid, text, uuid)$p$, 3, $p$  if not found or f.amount_rand <= f.returned_rand then$p$, $p$  if not found or coalesce(f.amount_exact, f.amount_rand) /* F2c */ <= f.returned_rand then$p$, null::text[]),
      ($p$public.admin_return_code_fee(uuid, text, uuid)$p$, 4, $p$  v_amount := f.amount_rand - f.returned_rand;
  v_ledger := public.wallet_post(f.tutor_id, 'refund', v_amount, 0, 'fee-refund:' || p_key, auth.uid(), 'Our fee returned: ' || v_comment);
  update public.tutor_code_fees set returned_rand = amount_rand, state = 'returned', settled_at = now() where request_id = r.id;$p$, $p$  v_amount := coalesce(f.amount_exact, f.amount_rand) - f.returned_rand;  /* F2c */
  if f.amount_exact is not null then
    perform public.tutor_cents_post(f.tutor_id, 'refund', v_amount, 'fee-refund:' || p_key, auth.uid(), 'Our fee returned: ' || v_comment);
    select c.wallet_ledger_id into v_ledger from public.tutor_cents_ledger c where c.idempotency_key = 'fee-refund:' || p_key;
  else
    v_ledger := public.wallet_post(f.tutor_id, 'refund', v_amount::integer, 0, 'fee-refund:' || p_key, auth.uid(), 'Our fee returned: ' || v_comment);
  end if;
  update public.tutor_code_fees set returned_rand = trim_scale(coalesce(amount_exact, amount_rand)), state = 'returned', settled_at = now() where request_id = r.id;$p$, null::text[]),
      ($p$public.admin_return_code_fee(uuid, text, uuid)$p$, 5, $p$    format('R%s of our fee for your lesson on %s is back in your earnings. %s', v_amount, to_char(s.scheduled_start at time zone 'Africa/Johannesburg', 'FMDD FMMon'), v_comment));
  perform public.log_admin_event('wallet_adjusted', 'session', p_session, jsonb_build_object('tutor_code_fee_returned_rand', v_amount, 'tutor_id', f.tutor_id, 'reason', v_comment));
  return jsonb_build_object('ledger_id', v_ledger, 'already', false, 'returned_rand', v_amount);$p$, $p$    format('%s of our fee for your lesson on %s is back in your earnings. %s', public.rand_text(v_amount) /* F2c */, to_char(s.scheduled_start at time zone 'Africa/Johannesburg', 'FMDD FMMon'), v_comment));
  perform public.log_admin_event('wallet_adjusted', 'session', p_session, jsonb_build_object('tutor_code_fee_returned_rand', trim_scale(v_amount), 'tutor_id', f.tutor_id, 'reason', v_comment));
  return jsonb_build_object('ledger_id', v_ledger, 'already', false, 'returned_rand', trim_scale(v_amount));$p$, null::text[]),
      ($p$public.my_discount_codes()$p$, 1, $p$  v_comm integer;
$p$, $p$  v_comm numeric(12, 2);  /* F2c */
$p$, null::text[]),
      ($p$public.my_discount_codes()$p$, 2, $p$  v_comm := round(v_price * t.commission_rate_pct / 100)::integer;$p$, $p$  v_comm := public.tutor_commission_rand(v_uid, v_price);  /* F2c */$p$, null::text[]),
      ($p$public.my_discount_codes()$p$, 3, $p$    'share_rand', v_price - v_comm,$p$, $p$    'share_rand', trim_scale(v_price - v_comm),  /* F2c */$p$, null::text[]),
      ($p$public.my_discount_codes()$p$, 4, $p$    'preview', coalesce((select jsonb_agg(jsonb_build_object('percent', p.pct, 'family_pays', v_price - d.off, 'discount_rand', d.off, 'you_receive', v_price - v_comm - d.off) order by p.pct)$p$, $p$    'preview', coalesce((select jsonb_agg(jsonb_build_object('percent', p.pct, 'family_pays', v_price - d.off, 'discount_rand', d.off, 'you_receive', trim_scale(v_price - v_comm - d.off)) /* F2c */ order by p.pct)$p$, null::text[]),
      ($p$public.my_discount_codes()$p$, 5, $p$                  cross join lateral (select greatest(least(v_price - public.promo_paid_rand(v_price, p.pct), v_price - v_comm), 0) as off) d$p$, $p$                  cross join lateral (select greatest(least(v_price - public.promo_paid_rand(v_price, p.pct), floor(v_price - v_comm)::integer), 0) /* F2c */ as off) d$p$, null::text[]),
      ($p$public.tutor_code_preview(integer)$p$, 1, $p$  v_comm integer;
$p$, $p$  v_comm numeric(12, 2);  /* F2c */
$p$, null::text[]),
      ($p$public.tutor_code_preview(integer)$p$, 2, $p$  v_comm := round(v_price * v_pct / 100)::integer;$p$, $p$  v_comm := public.tutor_commission_rand(v_uid, v_price);  /* F2c */$p$, null::text[]),
      ($p$public.tutor_code_preview(integer)$p$, 3, $p$                            'you_receive', greatest(v_price - v_comm - v_off, 0), 'you_pay', public.tutor_code_owes(v_price, v_off, v_pct));$p$, $p$                            'you_receive', trim_scale(greatest(v_price - v_comm - v_off, 0)) /* F2c */, 'you_pay', trim_scale(public.tutor_code_owes_exact(v_comm, v_price, v_off)),
                            'you_hold', ceil(public.tutor_code_owes_exact(v_comm, v_price, v_off))::integer);$p$, null::text[]),
      ($p$public.tutor_code_tell_short(uuid, integer, integer)$p$, 1, $p$  v_one := public.tutor_code_owes(v_price, v_price - public.promo_paid_rand(v_price, p_percent), v_pct);$p$, $p$  v_one := ceil(public.tutor_code_owes_exact(public.tutor_commission_rand(p_tutor, v_price), v_price, v_price - public.promo_paid_rand(v_price, p_percent)))::integer;  /* F2c */$p$, null::text[]),
      ($p$public.my_lesson_discount(uuid, integer)$p$, 1, $p$                            'tutor_covered', public.tutor_code_owes(p_list_rand, v_off, v_pct) <= coalesce((select w.available_rand from public.wallets w where w.profile_id = p_tutor), 0));$p$, $p$                            'tutor_covered', ceil(public.tutor_code_owes_exact(public.tutor_commission_rand(p_tutor, p_list_rand), p_list_rand, v_off)) /* F2c */ <= coalesce((select w.available_rand from public.wallets w where w.profile_id = p_tutor), 0));$p$, null::text[]),
      ($p$public.available_requests_for_tutor()$p$, 1, $p$expires_at timestamp with time zone)
$p$, $p$expires_at timestamp with time zone, exact_share numeric)
$p$, array['authenticated', 'service_role']::text[]),
      ($p$public.available_requests_for_tutor()$p$, 2, $p$         (r.requested_tutor_id is not null),
         r.expires_at
    from public.session_requests r$p$, $p$         (r.requested_tutor_id is not null),
         r.expires_at,
         case when r.in_cents then trim_scale(r.charged_amount - public.request_commission_rand(r.id, tp.current_tier_id, r.charged_amount, 2)) end  /* F2c */
    from public.session_requests r$p$, array['authenticated', 'service_role']::text[]),
      ($p$public.admin_wallet_sessions(uuid)$p$, 1, $p$tutor_share_rand integer, tutor_credited boolean, tutor_reduced_rand integer, code_discount_rand integer, tutor_fee_rand integer, tutor_fee_returned_rand integer)$p$, $p$tutor_share_rand numeric, tutor_credited boolean, tutor_reduced_rand numeric, code_discount_rand integer, tutor_fee_rand numeric, tutor_fee_returned_rand numeric)$p$, array['authenticated', 'service_role']::text[]),
      ($p$public.admin_wallet_sessions(uuid)$p$, 2, $p$           coalesce((select c.available_delta from public.wallet_ledger c where c.idempotency_key = 'credit:' || s.id), 0)::integer,
           exists (select 1 from public.wallet_ledger c where c.idempotency_key = 'credit:' || s.id),
           coalesce((select -sum(a.available_delta) from public.wallet_ledger a where a.kind = 'refund_reversal' and a.session_id = s.id), 0)::integer,$p$, $p$           trim_scale(coalesce((select c.amount from public.tutor_cents_ledger c where c.idempotency_key = 'credit:' || s.id),
                    (select c.available_delta from public.wallet_ledger c where c.idempotency_key = 'credit:' || s.id), 0)::numeric),  /* F2c */
           exists (select 1 from public.wallet_ledger c where c.idempotency_key = 'credit:' || s.id)
             or exists (select 1 from public.tutor_cents_ledger c where c.idempotency_key = 'credit:' || s.id),
           trim_scale(coalesce(case when q.in_cents then (select -sum(a.amount) from public.tutor_cents_ledger a where a.kind = 'refund_reversal' and a.session_id = s.id)
                                    else (select -sum(a.available_delta) from public.wallet_ledger a where a.kind = 'refund_reversal' and a.session_id = s.id) end, 0)::numeric),$p$, array['authenticated', 'service_role']::text[]),
      ($p$public.admin_wallet_sessions(uuid)$p$, 3, $p$           coalesce(f.amount_rand, 0)::integer,
           coalesce(f.returned_rand, 0)::integer$p$, $p$           trim_scale(coalesce(f.amount_exact, f.amount_rand, 0)::numeric),  /* F2c */
           trim_scale(coalesce(f.returned_rand, 0)::numeric)$p$, array['authenticated', 'service_role']::text[]),
      ($p$public.admin_late_cancellations()$p$, 1, $p$tutor_reduced_rand integer, tutor_shortfall_rand integer)$p$, $p$tutor_reduced_rand numeric, tutor_shortfall_rand numeric)$p$, array['authenticated']::text[]),
      ($p$public.admin_late_cancellations()$p$, 2, $p$l.excuse_note, l.tutor_reduced_rand, l.tutor_shortfall_rand
$p$, $p$l.excuse_note, trim_scale(l.tutor_reduced_rand) /* F2c */, trim_scale(l.tutor_shortfall_rand)
$p$, array['authenticated']::text[]),
      ($p$public.admin_code_fee_totals()$p$, 1, $p$    'taken_rand', coalesce(sum(f.amount_rand - f.returned_rand) filter (where f.state in ('charged', 'returned')), 0),$p$, $p$    'taken_rand', trim_scale(coalesce(sum(coalesce(f.amount_exact, f.amount_rand) - f.returned_rand) filter (where f.state in ('charged', 'returned')), 0)),  /* F2c */$p$, null::text[]),
      ($p$public.admin_code_fee_totals()$p$, 2, $p$    'returned_rand', coalesce(sum(f.returned_rand), 0))$p$, $p$    'returned_rand', trim_scale(coalesce(sum(f.returned_rand), 0)))  /* F2c */$p$, null::text[]),
      ($p$public.wallet_booking_totals(jsonb)$p$, 1, $p$    select count(*) as n, coalesce(sum(s.tutor_payout_amount), 0)::integer as share$p$, $p$    select count(*) as n, trim_scale(coalesce(sum(s.tutor_payout_amount), 0)) /* F2c */ as share$p$, null::text[]),
      ($p$public.wallet_booking_totals(jsonb)$p$, 2, $p$    select count(*) as n, coalesce(sum(l.tutor_share_rand), 0)::integer as share$p$, $p$    select count(*) as n, trim_scale(coalesce(sum(l.tutor_share_rand), 0)) /* F2c */ as share$p$, null::text[]),
      ($p$public.wallet_booking_totals(jsonb)$p$, 3, $p$           'held_for_others_rand', coalesce((p_base ->> 'total_rand')::integer, 0) + booked.share + late.share
             + coalesce((select sum(t.amount_rand) from public.lesson_travel t where t.paid_at is null and t.returned_at is null), 0))$p$, $p$           'tutor_carry_rand', trim_scale(coalesce((select sum(c.carry_cents) from public.tutor_cents c), 0)::numeric / 100),  /* F2c */
           'held_for_others_rand', trim_scale(coalesce((p_base ->> 'total_rand')::integer, 0) + booked.share + late.share
             + coalesce((select sum(c.carry_cents) from public.tutor_cents c), 0)::numeric / 100
             + coalesce((select sum(t.amount_rand) from public.lesson_travel t where t.paid_at is null and t.returned_at is null), 0)))$p$, null::text[]),
      ($p$public.wallet_check_balances()$p$, 1, $p$  bad as (
    select * from j where w_a <> sum_a or w_h <> sum_h or w_a <> last_a or w_h <> last_h or broken > 0)$p$, $p$  cents_bad as (  /* F2c: the carry equals what its lines left over, and every line that moved whole rand has its wallet line */
    select x.profile_id from public.tutor_cents x
     where x.carry_cents <> coalesce((select sum((l.amount * 100)::bigint - l.whole_rand * 100) from public.tutor_cents_ledger l where l.profile_id = x.profile_id), 0)
    union
    select l.profile_id from public.tutor_cents_ledger l
     where l.whole_rand <> 0 and not exists (select 1 from public.wallet_ledger w where w.id = l.wallet_ledger_id and w.profile_id = l.profile_id and w.available_delta = l.whole_rand)),
  bad as (
    select * from j where w_a <> sum_a or w_h <> sum_h or w_a <> last_a or w_h <> last_h or broken > 0 or profile_id in (select c.profile_id from cents_bad c))$p$, null::text[]),
      ($p$public.wallet_check_balances()$p$, 2, $p$    'mismatch_count', (select count(*) from bad),$p$, $p$    'mismatch_count', (select count(*) from bad),
    'cents_mismatch_count', (select count(*) from cents_bad),  /* F2c */$p$, null::text[]),
      ($p$public.closure_start(uuid, uuid, text, uuid, text, timestamp with time zone, text, text, text)$p$, 1, $p$    update public.tutor_profiles set is_dispatch_active = false where id = p_profile;
$p$, $p$    update public.tutor_profiles set is_dispatch_active = false where id = p_profile;
    perform public.tutor_cents_round_up(p_profile);  /* F2c: carried cents become R1 */
$p$, null::text[]),
      ($p$public.closure_wallet_summary(uuid)$p$, 1, $p$  from (select coalesce((select w.available_rand from public.wallets w where w.profile_id = p_profile), 0) as a,$p$, $p$  from (select coalesce((select w.available_rand from public.wallets w where w.profile_id = p_profile), 0) + public.tutor_cents_up_rand(p_profile) /* F2c */ as a,$p$, null::text[]),
      ($p$public.closure_wallet_owes(uuid)$p$, 1, $p$  select coalesce((select w.available_rand + w.held_rand from public.wallets w where w.profile_id = p_profile), 0) > 0
$p$, $p$  select coalesce((select w.available_rand + w.held_rand from public.wallets w where w.profile_id = p_profile), 0) + public.tutor_cents_up_rand(p_profile) /* F2c */ > 0
$p$, null::text[]),
      ($p$public.preview_account_closure(uuid)$p$, 1, $p$        + case when v_p.role = 'tutor' then coalesce((select w.available_rand + w.held_rand from public.wallets w where w.profile_id = v_id), 0) else 0 end;$p$, $p$        + case when v_p.role = 'tutor' then coalesce((select w.available_rand + w.held_rand from public.wallets w where w.profile_id = v_id), 0) + public.tutor_cents_up_rand(v_id) /* F2c */ else 0 end;$p$, null::text[]),
      ($p$public.tutor_bonus_pay(uuid)$p$, 1, $p$  v_keeps := (s.gross_amount - s.tutor_payout_amount)::integer;$p$, $p$  v_keeps := floor(s.gross_amount - s.tutor_payout_amount)::integer;  /* F2c */$p$, null::text[]),
      ($p$public.retention_run_wallet_records()$p$, 1, $p$    where x.available_rand = 0 and x.held_rand = 0
$p$, $p$    where x.available_rand = 0 and x.held_rand = 0
      and not exists (select 1 from public.tutor_cents c where c.profile_id = x.profile_id and c.carry_cents > 0)  /* F2c */
$p$, null::text[]),
      ($p$public.retention_run_wallet_records()$p$, 2, $p$            (select max(l.created_at) from public.wallet_ledger l where l.profile_id = x.profile_id),$p$, $p$            (select max(l.created_at) from public.wallet_ledger l where l.profile_id = x.profile_id),
            (select max(c.created_at) from public.tutor_cents_ledger c where c.profile_id = x.profile_id),  /* F2c */$p$, null::text[]),
      ($p$public.retention_run_wallet_records()$p$, 3, $p$    delete from public.wallets where profile_id = w.profile_id;
$p$, $p$    delete from public.tutor_cents_ledger where profile_id = w.profile_id;  /* F2c */
    delete from public.tutor_cents where profile_id = w.profile_id;
    delete from public.wallets where profile_id = w.profile_id;
$p$, null::text[]),
      ($p$public.retention_has_kept_records(uuid)$p$, 1, $p$      or exists (select 1 from public.wallet_ledger l where l.profile_id = p_profile)
$p$, $p$      or exists (select 1 from public.wallet_ledger l where l.profile_id = p_profile)
      or exists (select 1 from public.tutor_cents_ledger c where c.profile_id = p_profile)  /* F2c */
$p$, null::text[]),
      ($p$public.review_account_keep_reason(uuid)$p$, 1, $p$  if exists (select 1 from public.wallet_ledger l where l.profile_id = p_user) then return 'a wallet ledger line'; end if;$p$, $p$  if exists (select 1 from public.wallet_ledger l where l.profile_id = p_user) then return 'a wallet ledger line'; end if;
  if exists (select 1 from public.tutor_cents_ledger c where c.profile_id = p_user) then return 'a line of carried cents'; end if;  /* F2c */$p$, null::text[]);
  for f in select p.fn, min(p.grants) as grants from tl_patches_f2c p group by p.fn order by p.fn loop
    v_def := pg_get_functiondef(f.fn::regprocedure);
    v_start := v_def;
    for c in select * from tl_patches_f2c p where p.fn = f.fn order by p.n  loop
      if position(c.new in v_def) > 0 then
        continue;  -- already as wanted
      end if;
      if (length(v_def) - length(replace(v_def, c.old, ''))) / length(c.old) <> 1 then
        raise exception '% is not the expected version (change %): nothing changed', f.fn, c.n;
      end if;
      v_def := replace(v_def, c.old, c.new);
    end loop;
    if v_def = v_start then
      continue;
    end if;
    if f.grants is null then
      execute v_def;
    else
      -- the answer's shape changes, so the function is made again, and given exactly the rights it had
      execute 'drop function ' || f.fn;
      execute v_def;
      execute 'revoke all on function ' || f.fn || ' from public, anon, authenticated, service_role';
      foreach v_role in array f.grants loop
        execute 'grant execute on function ' || f.fn || ' to ' || quote_ident(v_role);
      end loop;
    end if;
  end loop;
  drop table tl_patches_f2c;
end
$f2c$;
