-- LESSON RECEIPTS (PM line 128 F5, design accepted in line 144; Economist report of 30 Nov, part F row 5). NOT APPLIED to production; off by default, and
-- while it is off nothing is asked, recorded or shown.
--
-- While lesson_receipts_enabled is true:
--   * a tutor gives their name and home address on the Teaching page;
--   * every lesson booked keeps one record (tutor, name and address as then known). It can only be added to: the one change allowed is filling an address
--     that was still empty when the tutor saves one. It goes only when the lesson itself is deleted (the 7-year money-records job);
--   * the person who paid and the tutor see "Taught by .., collected by Tutorlage, our fee R.." on the lesson and can open its receipt. A lesson nothing was
--     paid for, with no fee charged to the tutor, has no receipt. Finance may open any receipt. The home address is NEVER in any receipt or line: it is
--     read back only by the tutor who gave it (Teaching page) and, for the records or a copy of a tutor's information, from the database.
-- Closing an account removes the tutor's saved name and address; the per-lesson records stay with the money records.
--
--   NEW setting  lesson_receipts_enabled (false)
--   NEW          tables tutor_receipt_details, lesson_receipts; functions lesson_receipts_on, my_receipt_details, set_my_receipt_details,
--                my_lesson_receipt_lines, lesson_receipt; triggers zz_session_receipt (sessions), close_account_receipts
--   CHANGED      retention_run_money_records (expects the new link to sessions and counts the records that go with a lesson)
-- Undo: Drake/programmer/rollbacks/20261215100000_lesson_receipts_ROLLBACK.sql. Test: supabase/tests/lesson_receipts.sql.

insert into public.system_settings (setting_key, setting_value, description) values
  ('lesson_receipts_enabled', 'false'::jsonb, 'Lesson receipts: tutors give their name and home address, each lesson booked keeps them, and the payer and tutor see who taught, who collected and our fee.')
on conflict (setting_key) do nothing;

create or replace function public.lesson_receipts_on()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select s.setting_value = 'true'::jsonb from public.system_settings s where s.setting_key = 'lesson_receipts_enabled'), false);
$$;
revoke all on function public.lesson_receipts_on() from public, anon, authenticated;

-- What a tutor has given. Read and written only through the functions below.
create table if not exists public.tutor_receipt_details (
  tutor_id uuid primary key,   -- no link to the profile: closing the account removes the row (trigger below)
  full_name text not null check (char_length(full_name) between 2 and 120),
  home_address text not null check (char_length(home_address) between 10 and 300),
  updated_at timestamptz not null default now()
);
alter table public.tutor_receipt_details enable row level security;
revoke all on public.tutor_receipt_details from public, anon, authenticated;

-- One line per lesson, kept as long as the lesson's money records.
create table if not exists public.lesson_receipts (
  session_id uuid primary key references public.sessions (id) on delete cascade,
  tutor_id uuid not null,
  tutor_name text not null,
  tutor_address text,
  recorded_at timestamptz not null default now(),
  address_added_at timestamptz
);
create index if not exists lesson_receipts_tutor on public.lesson_receipts (tutor_id);
alter table public.lesson_receipts enable row level security;
revoke all on public.lesson_receipts from public, anon, authenticated;

create or replace function public.lesson_receipts_are_kept()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'DELETE' and not exists (select 1 from public.sessions s where s.id = old.session_id) then
    return old;   -- only together with the lesson itself
  end if;
  if tg_op = 'UPDATE' and old.tutor_address is null and new.tutor_address is not null
     and (new.session_id, new.tutor_id, new.tutor_name, new.recorded_at) is not distinct from (old.session_id, old.tutor_id, old.tutor_name, old.recorded_at) then
    return new;   -- an empty address filled in
  end if;
  raise exception 'Receipt records can only be added to' using errcode = '42501';
end
$$;
revoke all on function public.lesson_receipts_are_kept() from public, anon, authenticated;
drop trigger if exists lesson_receipts_are_kept on public.lesson_receipts;
create trigger lesson_receipts_are_kept before update or delete on public.lesson_receipts
  for each row execute function public.lesson_receipts_are_kept();
drop trigger if exists lesson_receipts_are_never_emptied on public.lesson_receipts;
create trigger lesson_receipts_are_never_emptied before truncate on public.lesson_receipts
  for each statement execute function public.lesson_receipts_are_kept();

-- Written when the lesson is made, whichever way it was booked.
create or replace function public.lesson_receipt_record()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.tutor_id is null or new.free_session or not public.lesson_receipts_on() then
    return new;
  end if;
  insert into public.lesson_receipts (session_id, tutor_id, tutor_name, tutor_address)
  select new.id, new.tutor_id,
         coalesce((select d.full_name from public.tutor_receipt_details d where d.tutor_id = new.tutor_id),
                  (select nullif(btrim(p.full_name), '') from public.profiles p where p.id = new.tutor_id), 'Your tutor'),
         (select d.home_address from public.tutor_receipt_details d where d.tutor_id = new.tutor_id)
  on conflict (session_id) do nothing;
  return new;
end
$$;
revoke all on function public.lesson_receipt_record() from public, anon, authenticated;
drop trigger if exists zz_session_receipt on public.sessions;
create trigger zz_session_receipt after insert on public.sessions
  for each row execute function public.lesson_receipt_record();

create or replace function public.my_receipt_details()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if not public.lesson_receipts_on() or not exists (select 1 from public.tutor_profiles t where t.id = auth.uid()) then
    return jsonb_build_object('open', false);
  end if;
  return jsonb_build_object('open', true,
    'name', (select d.full_name from public.tutor_receipt_details d where d.tutor_id = auth.uid()),
    'address', (select d.home_address from public.tutor_receipt_details d where d.tutor_id = auth.uid()),
    'account_name', (select p.full_name from public.profiles p where p.id = auth.uid()));
end
$$;
revoke all on function public.my_receipt_details() from public, anon;
grant execute on function public.my_receipt_details() to authenticated;

create or replace function public.set_my_receipt_details(p_name text, p_address text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  v_address text;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if not public.lesson_receipts_on() or not exists (select 1 from public.tutor_profiles t where t.id = auth.uid()) then
    raise exception 'Receipt details are not being asked for' using errcode = '55000';
  end if;
  -- Line breaks are kept; other runs of spaces become one space and empty lines go.
  v_address := regexp_replace(replace(replace(coalesce(p_address, ''), E'\r\n', E'\n'), E'\r', E'\n'), '[ \t]+', ' ', 'g');
  v_address := btrim(regexp_replace(v_address, ' ?(\n ?)+', E'\n', 'g'), E' \n');
  if char_length(v_name) < 2 or char_length(v_name) > 120 or v_name ~ '[[:cntrl:]]' then
    raise exception 'Give your name and surname (up to 120 characters)' using errcode = '22023';
  end if;
  if char_length(v_address) < 10 or char_length(v_address) > 300 or replace(v_address, E'\n', ' ') ~ '[[:cntrl:]]' then
    raise exception 'Give your home address in full: street, area, town and postal code (10 to 300 characters)' using errcode = '22023';
  end if;
  insert into public.tutor_receipt_details (tutor_id, full_name, home_address, updated_at) values (auth.uid(), v_name, v_address, now())
  on conflict (tutor_id) do update set full_name = excluded.full_name, home_address = excluded.home_address, updated_at = excluded.updated_at;
  update public.lesson_receipts set tutor_address = v_address, address_added_at = now() where tutor_id = auth.uid() and tutor_address is null;
  return public.my_receipt_details();
end
$$;
revoke all on function public.set_my_receipt_details(text, text) from public, anon;
grant execute on function public.set_my_receipt_details(text, text) to authenticated;

-- One receipt's figures, from the lesson's own money records. No address. Callers check who is asking.
create or replace function public.lesson_receipt_data(p_session uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  s public.sessions;
  x public.lesson_receipts;
  r public.session_requests;
  f public.tutor_code_fees;
  v_price numeric;
  v_theirs numeric;
  v_credit numeric;
  v_card numeric := 0;
  v_fee numeric;
  v_given_up boolean;
  v_waiting boolean := false;
begin
  select * into x from public.lesson_receipts where session_id = p_session;
  if not found then
    return null;
  end if;
  select * into s from public.sessions where id = p_session;
  select * into r from public.session_requests where resulting_session_id = p_session order by created_at desc limit 1;
  select * into f from public.tutor_code_fees where request_id = r.id;
  if s.gross_amount <= 0 and f.request_id is null then
    return null;   -- nothing was paid and the tutor was charged no fee
  end if;
  v_price := s.gross_amount + s.promo_discount_rand;      -- the price before any discount
  v_theirs := s.tutor_discount_rand;
  -- A cancelled lesson whose payment went back (or is on its way back): we keep no fee. A late cancellation that is not refunded keeps its payment status.
  v_given_up := coalesce(s.status::text like 'cancelled%' and r.payment_status in
    ('wallet_refunded', 'refunded', 'refund_pending', 'refund_queued', 'refund_needs_attention', 'refund_failed'), false);
  select coalesce(sum(l.available_delta), 0) into v_credit from public.wallet_ledger l
   where l.session_id = p_session and l.kind = 'refund' and l.profile_id = s.booked_by_profile_id;
  if r.payment_status in ('refunded', 'refund_pending', 'refund_queued', 'refund_needs_attention', 'refund_failed') then
    v_card := coalesce(r.charged_amount, s.gross_amount);
    v_waiting := r.payment_status <> 'refunded';
  end if;
  v_fee := case when v_given_up then 0
                else coalesce(r.commission_amount, greatest(v_price - v_theirs - s.tutor_payout_amount, 0)) end;
  return jsonb_build_object(
    'session_id', s.id,
    'number', 'TL-' || upper(left(replace(s.id::text, '-', ''), 10)),
    'booked_at', s.created_at,
    'lesson_start', s.scheduled_start,
    'hours', trim_scale(s.duration_hours),
    'subject', (select e.subject_name from public.student_subject_enrollments e where e.id = s.enrollment_id),
    'status', case when s.status::text = 'completed' then 'completed' when s.status::text like 'cancelled%' then 'cancelled' else 'booked' end,
    'tutor_name', x.tutor_name,
    'price', trim_scale(v_price),
    'our_discount', trim_scale(greatest(s.promo_discount_rand - v_theirs, 0)),
    'tutor_discount', trim_scale(v_theirs),
    'paid', trim_scale(s.gross_amount),
    'paid_with', case when coalesce(r.paid_from_wallet, s.wallet_paid) then 'credit' else 'card' end,
    'refunded_to_credit', trim_scale(v_credit),
    'refunded_to_card', trim_scale(v_card),
    'card_refund_waiting', v_waiting,
    'fee', trim_scale(v_fee),
    'fee_given_up', v_given_up,
    'fee_returned_to_tutor', trim_scale(case when v_given_up then 0 else coalesce(f.returned_rand, 0) end));
end
$$;
revoke all on function public.lesson_receipt_data(uuid) from public, anon, authenticated;

-- A receipt for the person who paid or the tutor (while receipts are on), or for finance (always). Anyone else gets nothing.
create or replace function public.lesson_receipt(p_session uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if public.wallet_is_finance_admin() or (public.lesson_receipts_on() and exists (select 1 from public.sessions s
        where s.id = p_session and auth.uid() in (s.booked_by_profile_id, s.tutor_id))) then
    return public.lesson_receipt_data(p_session);
  end if;
  return null;
end
$$;
revoke all on function public.lesson_receipt(uuid) from public, anon;
grant execute on function public.lesson_receipt(uuid) to authenticated;

-- The one line shown on each of the caller's lessons that has a receipt.
create or replace function public.my_lesson_receipt_lines(p_sessions uuid[])
returns table (session_id uuid, tutor_name text, fee_rand numeric, fee_given_up boolean)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if not public.lesson_receipts_on() then
    return;
  end if;
  return query
    select s.id, q.d ->> 'tutor_name', (q.d ->> 'fee')::numeric, (q.d ->> 'fee_given_up')::boolean
      from public.sessions s
      cross join lateral (select public.lesson_receipt_data(s.id) as d) q
     where s.id = any ((p_sessions)[1:500]) and auth.uid() in (s.booked_by_profile_id, s.tutor_id) and q.d is not null;
end
$$;
revoke all on function public.my_lesson_receipt_lines(uuid[]) from public, anon;
grant execute on function public.my_lesson_receipt_lines(uuid[]) to authenticated;

-- Closing an account: the saved name and address go with the rest of the account's details. The per-lesson records are money records and stay.
create or replace function public.close_account_receipts()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare n integer;
begin
  delete from public.tutor_receipt_details where tutor_id = new.profile_id;
  get diagnostics n = row_count;
  if n > 0 then
    new.deleted := coalesce(new.deleted, '{}'::jsonb) || jsonb_build_object('receipt_details', n);
  end if;
  return new;
end
$$;
revoke all on function public.close_account_receipts() from public, anon, authenticated, service_role;
drop trigger if exists close_account_receipts on public.account_deletion_records;
create trigger close_account_receipts before insert on public.account_deletion_records
  for each row execute function public.close_account_receipts();

do $f5$
declare
  f record;
  c record;
  v_def text;
  v_start text;
  v_role text;
begin
  create temporary table if not exists tl_patches_f5 (fn text, n integer, old text, new text, grants text[]) on commit drop;
  delete from tl_patches_f5;
  insert into tl_patches_f5 values
      ($p$public.retention_run_money_records()$p$, 1, $p$  n4 integer;
$p$, $p$  n4 integer;
  n5 integer := 0;  /* F5 */
$p$, null::text[]),
      ($p$public.retention_run_money_records()$p$, 2, $p$'platform_disputes.session_id:c', 'reviews.session_id:c',$p$, $p$'lesson_receipts.session_id:c', /* F5 */ 'platform_disputes.session_id:c', 'reviews.session_id:c',$p$, null::text[]),
      ($p$public.retention_run_money_records()$p$, 3, $p$  delete from public.sessions where id = any (v_ids);
$p$, $p$  select count(*) into n5 from public.lesson_receipts where session_id = any (v_ids);  /* F5: they go with their lesson */
  delete from public.sessions where id = any (v_ids);
$p$, null::text[]),
      ($p$public.retention_run_money_records()$p$, 4, $p$  return jsonb_build_object('years', v_years,$p$, $p$  if n5 > 0 then v_del := v_del || jsonb_build_object('lesson_receipts', n5); end if;  /* F5 */
  return jsonb_build_object('years', v_years,$p$, null::text[]);
  for f in select p.fn, min(p.grants) as grants from tl_patches_f5 p group by p.fn order by p.fn loop
    v_def := pg_get_functiondef(f.fn::regprocedure);
    v_start := v_def;
    for c in select * from tl_patches_f5 p where p.fn = f.fn order by p.n  loop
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
  drop table tl_patches_f5;
end
$f5$;
