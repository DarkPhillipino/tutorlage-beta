-- PM line 128, item F12 (Economist report of 30 Nov 2026, parts C6 and F row 12), 1 Dec 2026. PREPARED, SWITCHED OFF, NOT APPLIED.
-- An admin figure for lesson sales over any 12 months, with a warning at R1.5 million. For finance and super admins only; it only reads.
-- LESSON SALES = what families paid for lessons, whichever way we are classed (the figure that counts if Tutorlage is called the seller):
--   finished lessons paid from credit (less refunds to the family) and by card, lessons cancelled on the day and not refunded, and visit travel.
--   Credit added to a wallet is not a sale. Each is counted on the day of the lesson (South African date).
-- last_12_months: the 12 months up to today. highest_12_months: the largest total of any 12 calendar months in a row. booked_ahead: paid, still to happen.
-- warning: 'reached' (either figure is at the amount), 'expected' (the last 12 months plus what is booked ahead is), or null.
-- Switch: lesson_sales_watch_enabled (false). Amount: lesson_sales_warning_rand (1500000). Card lessons are counted and also shown on their own,
-- because card payments are still in test mode: those amounts are test payments until the gateway is live.
-- Undo: Drake/programmer/rollbacks/20261212120000_lesson_sales_watch_ROLLBACK.sql. Test: supabase/tests/lesson_sales_watch.sql.

insert into public.system_settings (setting_key, setting_value, description) values
  ('lesson_sales_watch_enabled', 'false'::jsonb, 'Admin: show lesson sales over any 12 months, with a warning near the VAT point. OFF until the PM says.'),
  ('lesson_sales_warning_rand', '1500000'::jsonb, 'Admin: the lesson sales in any 12 months at which the warning shows (Economist, 30 Nov 2026).')
on conflict (setting_key) do nothing;

create or replace function public.admin_lesson_sales()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_today date := (now() at time zone 'Africa/Johannesburg')::date;
  v_since date := ((now() at time zone 'Africa/Johannesburg')::date - interval '12 months')::date;  -- the last 12 months are the days after this one
  v_threshold numeric;
  v_last numeric;
  v_card numeric;
  v_high numeric;
  v_high_end date;
  v_booked numeric;
  v_months jsonb;
begin
  if auth.uid() is null or not public.wallet_is_finance_admin() then
    raise exception 'Finance admins only' using errcode = '42501';
  end if;
  if not coalesce((select x.setting_value = 'true'::jsonb from public.system_settings x where x.setting_key = 'lesson_sales_watch_enabled'), false) then
    return jsonb_build_object('on', false);
  end if;
  v_threshold := coalesce((select (x.setting_value #>> '{}')::numeric from public.system_settings x where x.setting_key = 'lesson_sales_warning_rand'), 1500000);

  with sales as (
    -- finished lessons paid from credit, less what went back to the family
    select (coalesce(s.completed_at, s.scheduled_start) at time zone 'Africa/Johannesburg')::date as day,
           s.gross_amount - coalesce((select sum(l.available_delta) from public.wallet_ledger l
                                       where l.session_id = s.id and l.kind = 'refund' and l.profile_id is distinct from s.tutor_id), 0) as rand,
           false as card
      from public.sessions s
     where s.status = 'completed' and s.wallet_paid and not coalesce(s.free_session, false)
    union all
    -- finished lessons paid by card and not refunded
    select (coalesce(s.completed_at, s.scheduled_start) at time zone 'Africa/Johannesburg')::date, s.gross_amount, true
      from public.sessions s
     where s.status = 'completed' and not coalesce(s.wallet_paid, false) and not coalesce(s.free_session, false)
       and exists (select 1 from public.session_requests r where r.resulting_session_id = s.id and r.payment_status = 'paid' and r.refunded_at is null)
    union all
    -- cancelled on the day, so the family paid and was not refunded
    select (c.lesson_start at time zone 'Africa/Johannesburg')::date, c.price_rand, c.paid_by = 'card'
      from public.late_cancellations c
     where c.excused_at is null
    union all
    -- travel for a visit that has happened
    select t.visit_day, t.amount_rand, false
      from public.lesson_travel t
     where t.paid_at is not null and t.returned_at is null
  ),
  monthly as (
    select date_trunc('month', day)::date as month, sum(rand) as rand from sales where day <= v_today group by 1
  ),
  calendar as (
    select m::date as month, coalesce(o.rand, 0) as rand
      from generate_series(least(coalesce((select min(month) from monthly), date_trunc('month', v_today)::date), (date_trunc('month', v_today) - interval '11 months')::date),
                           date_trunc('month', v_today)::date, interval '1 month') m
      left join monthly o on o.month = m::date
  ),
  windows as (
    select month, sum(rand) over (order by month rows between 11 preceding and current row) as rand from calendar
  )
  select coalesce((select sum(rand) from sales where day > v_since and day <= v_today), 0),
         coalesce((select sum(rand) from sales where day > v_since and day <= v_today and card), 0),
         (select w.rand from windows w order by w.rand desc, w.month desc limit 1),
         (select w.month from windows w order by w.rand desc, w.month desc limit 1),
         (select jsonb_agg(jsonb_build_object('month', to_char(c.month, 'YYYY-MM'), 'rand', c.rand) order by c.month desc)
            from calendar c where c.month > (date_trunc('month', v_today) - interval '12 months')::date)
    into v_last, v_card, v_high, v_high_end, v_months;

  v_booked := coalesce((select sum(s.gross_amount) from public.sessions s
                         where s.status in ('pending_confirmation', 'scheduled', 'in_progress') and not coalesce(s.free_session, false)
                           and (s.wallet_paid or exists (select 1 from public.session_requests r where r.resulting_session_id = s.id and r.payment_status = 'paid' and r.refunded_at is null))), 0)
            + coalesce((select sum(t.amount_rand) from public.lesson_travel t where t.paid_at is null and t.returned_at is null), 0);

  return jsonb_build_object(
    'on', true, 'as_at', v_today, 'warning_rand', v_threshold,
    'last_12_months_rand', v_last, 'of_which_card_rand', v_card,
    'highest_12_months_rand', v_high, 'highest_12_months_to', to_char(v_high_end, 'YYYY-MM'),
    'booked_ahead_rand', v_booked,
    'warning', case when greatest(v_last, v_high) >= v_threshold then 'reached' when v_last + v_booked >= v_threshold then 'expected' end,
    'months', v_months);
end;
$$;
revoke all on function public.admin_lesson_sales() from public, anon, service_role;
grant execute on function public.admin_lesson_sales() to authenticated;
