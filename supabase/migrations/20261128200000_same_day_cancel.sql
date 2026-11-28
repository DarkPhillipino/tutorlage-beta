-- NO REFUND FOR A FAMILY CANCELLING ON THE DAY OF THE LESSON (CEO, 28 Nov 2026): "cancelling on the day of a lesson is too short notice and doesnt
-- constitute a refund unless something serious came up that can be proven such as death and hospitilazition otherwise a refund cant be given for
-- cancellations that happen on the day whether or not a tutor set off".
--
-- THE RULE
--   * "The day" starts at 00:00 South African time on the lesson's date. Before it, a cancellation returns the full price to credit, as before.
--   * On the day, a cancellation by the family (the learner, whoever booked, a guardian, or a family closing its account) returns nothing. The
--     tutor's share is paid as if the lesson had taken place (after the usual 48 hours, and never while a problem report is open) and Tutorlage
--     keeps its commission. A promo code use counts: the discounted price was paid.
--   * A serious event the family proves (death, hospitalisation): a finance admin refunds in full; a share already paid to the tutor is taken back
--     as far as their balance covers it (never below zero) and the rest is reported to the admin.
--   * The tutor cancelling, and a request no tutor accepted, are unchanged: full refund.
--   * ONLY for a lesson whose request was made after its payer accepted the Terms version named in the setting
--     same_day_cancel_since_terms_version (or a later one). Anyone else keeps the earlier rule. Deleting the setting switches the rule off.
--   * Money is never kept without the family having been told at the moment of cancelling: cancel_session() refuses a late family cancel (detail
--     late_no_refund) until the caller says p_no_refund_ok. An old screen that does not send it therefore cancels nothing.
--
-- Safe to apply before the site is published: nobody can have accepted a version at or above the setting until the version settings move
-- (20261128170000_direct_contact_terms.sql), so the rule is inert until then.
-- Undo: Drake/programmer/rollbacks/20261128200000_same_day_cancel_ROLLBACK.sql

insert into public.system_settings (setting_key, setting_value, description) values
  ('same_day_cancel_since_terms_version', '"2026-11-28b"'::jsonb,
   'A lesson requested after its payer accepted this Terms version or a later one: a family cancelling on the day of the lesson gets no refund. Delete to switch the rule off.'),
  ('late_cancel_pay_after_hours', '48'::jsonb,
   'Hours after the scheduled end before the tutor is paid their share of a lesson the family cancelled on the day (time for proof of a serious event).')
on conflict (setting_key) do nothing;

-- 1. the record of every lesson whose money was kept (or refunded for a serious event). A money record: no foreign key, so it outlives accounts. ------
create table if not exists public.late_cancellations (
  session_id uuid primary key,
  request_id uuid not null,
  payer_id uuid not null,
  tutor_id uuid not null,
  cancelled_by uuid,
  how text not null check (how in ('family', 'account_closure', 'excused_by_admin')),
  paid_by text not null check (paid_by in ('credit', 'card')),
  lesson_start timestamptz not null,
  cancelled_at timestamptz not null default now(),
  price_rand numeric(12, 2) not null check (price_rand > 0),
  tutor_share_rand numeric(12, 2) not null check (tutor_share_rand >= 0),
  pay_due_at timestamptz not null,
  tutor_paid_at timestamptz,
  pay_failed_at timestamptz,
  excused_at timestamptz,
  excused_by uuid,
  excuse_kind text check (excuse_kind in ('death', 'hospitalisation', 'other_serious')),
  excuse_note text check (length(excuse_note) <= 500),
  excuse_key uuid unique,
  tutor_reduced_rand integer not null default 0,
  tutor_shortfall_rand integer not null default 0,
  constraint late_cancellations_excuse check ((excused_at is null) = (excused_by is null) and (excused_at is null) = (excuse_kind is null)),
  constraint late_cancellations_admin_only check (how <> 'excused_by_admin' or excused_at is not null)
);
create index if not exists late_cancellations_due_idx on public.late_cancellations (pay_due_at) where tutor_paid_at is null and excused_at is null;
create index if not exists late_cancellations_tutor_idx on public.late_cancellations (tutor_id) where tutor_paid_at is null and excused_at is null;
create index if not exists late_cancellations_request_idx on public.late_cancellations (request_id);
alter table public.late_cancellations enable row level security;
revoke all on public.late_cancellations from public, anon, authenticated, service_role;

-- 2. the two questions ----------------------------------------------------------------------------------------------------------------------------
-- Does the rule apply to the lesson this request made? Paid, and its payer had accepted the Terms that carry the rule when they made the request.
create or replace function public.late_cancel_rule_applies(p_request uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select exists (
    select 1
      from public.session_requests r
      join public.system_settings s on s.setting_key = 'same_day_cancel_since_terms_version' and coalesce(s.setting_value #>> '{}', '') <> ''
      join public.policy_acceptances a on a.profile_id = r.requested_by_profile_id and a.document = 'terms'
       and a.version >= (s.setting_value #>> '{}') and a.accepted_at <= r.created_at
     where r.id = p_request and r.payment_status in ('wallet_paid', 'paid'));
$f$;
revoke all on function public.late_cancel_rule_applies(uuid) from public, anon, authenticated, service_role;

-- Is it already the day of the lesson (South African time)?
create or replace function public.lesson_day_reached(p_start timestamptz)
returns boolean language sql stable set search_path = public as $f$
  select (now() at time zone 'Africa/Johannesburg')::date >= (p_start at time zone 'Africa/Johannesburg')::date;
$f$;
revoke all on function public.lesson_day_reached(timestamptz) from public, anon, authenticated, service_role;

-- 3. keeping the money (private: only cancel_session and closure_cancel_session call it, with the session and request rows already locked) ---------------
create or replace function public.record_late_cancel(p_session uuid, p_how text, p_actor uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $f$
declare
  s record;
  r record;
  v_price numeric;
  v_due timestamptz;
  v_hours integer := public.wallet_int_setting('late_cancel_pay_after_hours', 48);
  v_day text;
  v_when text;
begin
  select * into s from public.sessions where id = p_session;
  select * into r from public.session_requests where resulting_session_id = p_session;
  v_price := case when r.payment_status = 'wallet_paid' then r.wallet_hold_rand else r.charged_amount end;
  if s.id is null or r.id is null or coalesce(v_price, 0) <= 0 then
    raise exception 'No payment was found for this session — contact support';
  end if;
  v_due := greatest(s.scheduled_start + make_interval(mins => (s.duration_hours * 60)::int) + make_interval(hours => v_hours), now());
  insert into public.late_cancellations (session_id, request_id, payer_id, tutor_id, cancelled_by, how, paid_by, lesson_start, price_rand, tutor_share_rand, pay_due_at)
  values (p_session, r.id, r.requested_by_profile_id, s.tutor_id, p_actor, p_how, case when r.payment_status = 'wallet_paid' then 'credit' else 'card' end,
          s.scheduled_start, v_price, greatest(coalesce(s.tutor_payout_amount, 0), 0), v_due);
  -- The record goes in first: the promo code trigger on the request reads it and keeps the use.
  update public.sessions set status = 'cancelled_by_student'::public.session_status where id = p_session;
  update public.session_requests set status = 'cancelled' where id = r.id;
  v_day := to_char(s.scheduled_start at time zone 'Africa/Johannesburg', 'FMDD FMMon');
  v_when := to_char(v_due at time zone 'Africa/Johannesburg', 'FMDD FMMon');
  insert into public.notifications (profile_id, type, title, body, related_session_id)
  values (s.tutor_id, 'session_cancelled', 'A lesson was cancelled on the day',
          'The family cancelled the lesson on ' || v_day || ' on the day itself, so they are not refunded. Your share of R' || trim_scale(greatest(coalesce(s.tutor_payout_amount, 0), 0))
            || ' is added to your earnings from ' || v_when || ', unless a refund is agreed because something serious happened to them.'
            || coalesce(' Reason: ' || nullif(trim(p_reason), ''), ''), p_session),
         (r.requested_by_profile_id, 'session_cancelled', 'Cancelled on the day: not refunded',
          'The lesson on ' || v_day || ' was cancelled on the day itself, so R' || trim_scale(v_price) || ' is not refunded. If something serious happened that you can prove,'
            || ' such as a death or a stay in hospital, email support@tutorlage.com with the proof and we will refund it.', p_session);
end;
$f$;
revoke all on function public.record_late_cancel(uuid, text, uuid, text) from public, anon, authenticated, service_role;

-- 4. cancel_session: a third argument (the old two-argument one is dropped so that a call naming one or two arguments still finds exactly one function) -----
drop function if exists public.cancel_session(uuid, text);
create or replace function public.cancel_session(p_session_id uuid, p_reason text default null::text, p_no_refund_ok boolean default false)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_session record;
  v_request record;
  v_days integer;
  v_clock text;
  v_by_tutor boolean;
  v_secret text;
  v_refund_id bigint;
begin
  select id, student_id, tutor_id, status, scheduled_start, booked_by_profile_id into v_session
  from public.sessions where id = p_session_id for update;
  if not found then
    raise exception 'Session not found' using errcode = '42501';
  end if;

  v_by_tutor := v_session.tutor_id = v_uid;
  if not v_by_tutor and v_uid is distinct from v_session.student_id and v_uid is distinct from v_session.booked_by_profile_id
     and not public.can_act_for_learner(v_session.student_id) then
    raise exception 'Only the learner, the person who booked, or the tutor can cancel this session' using errcode = '42501';
  end if;
  if v_session.status <> 'scheduled' then
    raise exception 'Only an upcoming session can be cancelled';
  end if;
  if now() >= v_session.scheduled_start then
    raise exception 'This session has already started — contact support if something went wrong';
  end if;

  select * into v_request from public.session_requests where resulting_session_id = p_session_id for update;

  -- SAME DAY (CEO, 28 Nov 2026): a family cancelling on the day of the lesson is not refunded.
  if found and not v_by_tutor and public.lesson_day_reached(v_session.scheduled_start) and public.late_cancel_rule_applies(v_request.id) then
    -- A learner under 18 cannot give up the money a parent paid.
    if v_uid = v_session.student_id and v_uid is distinct from v_request.requested_by_profile_id and public.is_minor(v_uid) then
      raise exception 'Cancelling on the day of the lesson gives no refund, so only the person who booked it, or a parent or guardian, can cancel it today.' using errcode = '42501';
    end if;
    if not coalesce(p_no_refund_ok, false) then
      raise exception 'Cancelling on the day of the lesson gives no refund, unless something serious can be proven, such as a death or a stay in hospital. Confirm that you still want to cancel.'
        using errcode = '55000', detail = 'late_no_refund';
    end if;
    perform public.record_late_cancel(p_session_id, 'family', v_uid, p_reason);
    return;
  end if;

  if v_request.id is not null and v_request.payment_status = 'wallet_paid' then
    perform public.wallet_post(v_request.requested_by_profile_id, 'refund', v_request.wallet_hold_rand, 0, 'refund:' || p_session_id, v_uid,
                               'Session cancelled', v_request.id, p_session_id);
    update public.sessions
    set status = case when v_by_tutor then 'cancelled_by_tutor'::public.session_status
                      else 'cancelled_by_student'::public.session_status end
    where id = p_session_id;
    update public.session_requests set status = 'cancelled', payment_status = 'wallet_refunded' where id = v_request.id;
    if v_by_tutor then
      insert into public.notifications (profile_id, type, title, body, related_session_id)
      select distinct p, 'session_cancelled', 'A session was cancelled',
             'Your tutor cancelled the session. R' || v_request.wallet_hold_rand || ' is back in your credit.'
               || coalesce(' Reason: ' || nullif(trim(p_reason), ''), ''),
             p_session_id
      from unnest(array[v_session.student_id, v_session.booked_by_profile_id]) as p
      where p is not null;
    else
      insert into public.notifications (profile_id, type, title, body, related_session_id)
      values (v_session.tutor_id, 'session_cancelled', 'A session was cancelled',
              'The learner cancelled the session.' || coalesce(' Reason: ' || nullif(trim(p_reason), ''), ''), p_session_id),
             (v_request.requested_by_profile_id, 'session_cancelled', 'Session cancelled',
              'R' || v_request.wallet_hold_rand || ' is back in your credit.', p_session_id);
    end if;
    return;
  end if;

  if v_request.id is not null and v_request.payment_status = 'free' then
    update public.sessions
    set status = case when v_by_tutor then 'cancelled_by_tutor'::public.session_status
                      else 'cancelled_by_student'::public.session_status end
    where id = p_session_id;
    update public.session_requests set status = 'cancelled' where id = v_request.id;
    insert into public.notifications (profile_id, type, title, body, related_session_id)
    values (
      case when v_by_tutor then v_session.student_id else v_session.tutor_id end,
      'session_cancelled',
      'A session was cancelled',
      case when v_by_tutor then 'Your tutor cancelled the session. It was a free session, so there is nothing to refund.'
           else 'The learner cancelled the session.' end
        || coalesce(' Reason: ' || nullif(trim(p_reason), ''), ''),
      p_session_id
    );
    return;
  end if;

  if v_request.id is null or v_request.payment_status <> 'paid' then
    raise exception 'No payment to refund was found for this session — contact support';
  end if;

  if not v_by_tutor then
    select coalesce((select (setting_value #>> '{}')::integer from public.system_settings where setting_key = 'cancellation_window_days'), 7),
           coalesce((select setting_value #>> '{}' from public.system_settings where setting_key = 'cancellation_clock_start'), 'payment')
    into v_days, v_clock;
    if v_clock = 'payment' and now() > coalesce(v_request.charged_at, v_request.created_at) + make_interval(days => v_days) then
      raise exception 'The % day cancellation window for this booking has closed', v_days;
    end if;
  end if;

  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'paystack_secret_key';
  if v_secret is null then
    raise exception 'Refunds aren''t set up on this server yet — contact support';
  end if;

  select net.http_post(
    url := 'https://api.paystack.co/refund',
    headers := jsonb_build_object('Authorization', 'Bearer ' || v_secret, 'Content-Type', 'application/json'),
    body := jsonb_build_object('transaction', coalesce(v_request.charge_reference, v_request.paystack_reference))
  ) into v_refund_id;

  update public.sessions
  set status = case when v_by_tutor then 'cancelled_by_tutor'::public.session_status
                    else 'cancelled_by_student'::public.session_status end
  where id = p_session_id;

  update public.session_requests
  set status = 'cancelled', payment_status = 'refund_pending', refund_request_id = v_refund_id,
      refund_requested_at = now()
  where id = v_request.id;

  insert into public.notifications (profile_id, type, title, body, related_session_id)
  values (
    case when v_by_tutor then v_session.student_id else v_session.tutor_id end,
    'session_cancelled',
    'A session was cancelled',
    case when v_by_tutor
         then 'Your tutor cancelled the session. Your payment is being refunded in full — once Paystack has processed it, it can take up to 10 business days to reach your account.'
         else 'The learner cancelled the session.' end
      || coalesce(' Reason: ' || nullif(trim(p_reason), ''), ''),
    p_session_id
  );
end;
$function$;
revoke all on function public.cancel_session(uuid, text, boolean) from public, anon;
grant execute on function public.cancel_session(uuid, text, boolean) to authenticated;

-- 5. closing an account on the day of a lesson is the family cancelling it. An account Tutorlage closes under its Terms is refunded as before. ----------
create or replace function public.closure_cancel_session(p_session uuid, p_by_tutor boolean)
returns text
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_s record;
  v_r record;
  v_out text;
begin
  select id, student_id, tutor_id, status, scheduled_start, booked_by_profile_id into v_s from public.sessions where id = p_session for update;
  if not found or v_s.status not in ('scheduled', 'pending_confirmation') or now() >= v_s.scheduled_start then
    return 'skipped';
  end if;
  select * into v_r from public.session_requests where resulting_session_id = p_session for update;
  -- SAME DAY (CEO, 28 Nov 2026)
  if v_r.id is not null and not p_by_tutor and public.lesson_day_reached(v_s.scheduled_start) and public.late_cancel_rule_applies(v_r.id)
     and not exists (select 1 from public.account_closures c where c.started_how = 'admin_terms' and c.closed_at = now()
                      and c.profile_id in (v_s.student_id, v_s.booked_by_profile_id, v_r.requested_by_profile_id)) then
    perform public.record_late_cancel(p_session, 'account_closure', null, null);
    return 'kept';
  end if;
  -- FREE SESSIONS (CEO, 2 Nov 2026): nothing was charged, so nothing to refund and nothing for an admin to check.
  if v_r.id is not null and v_r.payment_status = 'free' then
    update public.session_requests set status = 'cancelled' where id = v_r.id and status <> 'cancelled';
    v_out := 'cancelled';
  elsif v_r.id is not null and v_r.payment_status = 'wallet_paid' then
    -- WALLET BOOKING closure (CEO, 2 Nov 2026): the full price goes back to the payer's wallet as credit; no card, no Paystack call.
    perform public.wallet_post(v_r.requested_by_profile_id, 'refund', v_r.wallet_hold_rand, 0, 'refund:' || p_session, null,
                               'Session cancelled by an account closure', v_r.id, p_session);
    update public.session_requests set status = 'cancelled', payment_status = 'wallet_refunded' where id = v_r.id;
    v_out := 'refunded';
  elsif v_r.id is not null and v_r.payment_status = 'paid' then
    perform public.closure_refund(v_r.id, 'cancelled');
    v_out := 'refunded';
  else
    if v_r.id is not null then
      update public.session_requests set status = 'cancelled' where id = v_r.id and status <> 'cancelled';
    end if;
    perform public.notify_active_admins('closure_session_unpaid', 'A closed account had a session with nothing to refund',
      'Session ' || p_session || ' was cancelled by an account closure but no paid request was found for it. Please check it.', p_session);
    v_out := 'cancelled';
  end if;
  update public.sessions
  set status = case when p_by_tutor then 'cancelled_by_tutor'::public.session_status else 'cancelled_by_student'::public.session_status end
  where id = p_session;
  if p_by_tutor then
    insert into public.notifications (profile_id, type, title, body, related_session_id)
    select distinct p, 'session_cancelled', 'A session was cancelled',
           'Your tutor cancelled the session.' || case when v_out = 'refunded' and v_r.payment_status = 'wallet_paid' /* WALLET BOOKING closure notice (CEO, 2 Nov 2026) */
             then ' The full price is back in your credit.'
             when v_out = 'refunded'
             then ' Your payment is being refunded in full — once Paystack has processed it, it can take up to 10 business days to reach your account.' else '' end,
           p_session
    from unnest(array[v_s.student_id, v_s.booked_by_profile_id]) as p where p is not null;
  else
    insert into public.notifications (profile_id, type, title, body, related_session_id)
    values (v_s.tutor_id, 'session_cancelled', 'A session was cancelled', 'The learner cancelled the session.', p_session);
  end if;
  return v_out;
end;
$function$;
revoke all on function public.closure_cancel_session(uuid, boolean) from public, anon, authenticated, service_role;

-- The closing e-mail no longer promises a refund for every cancelled lesson. (Patched in place: the old sentence must occur exactly once.)
do $patch$
declare
  v_def text := pg_get_functiondef('public.closure_start(uuid,uuid,text,uuid,text,timestamptz,text,text,text)'::regprocedure);
  v_old constant text := 'Upcoming sessions were cancelled and refunded in full.';
  v_new constant text := 'Upcoming sessions were cancelled and refunded in full, except any lesson the family cancelled by closing on the day of that lesson (Terms of Service, section 8).';
  v_hits integer;
begin
  if strpos(v_def, v_new) > 0 then
    return;
  end if;
  v_hits := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  if v_hits <> 1 then
    raise exception 'same_day_cancel: closure_start: expected the old e-mail sentence once, found %', v_hits;
  end if;
  execute replace(v_def, v_old, v_new);
end
$patch$;

-- 6. a lesson cancelled on the day was paid for, so its promo code use is not given back (unless a serious event refunds it) ----------------------------
create or replace function public.promo_return_use()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if exists (select 1 from public.late_cancellations l where l.request_id = new.id and l.excused_at is null) then
    return new;   -- SAME DAY (CEO, 28 Nov 2026)
  end if;
  update public.promo_code_uses
     set returned_at = now(), returned_reason = left(new.status || ' / ' || new.payment_status, 200)
   where request_id = new.id and returned_at is null;
  return new;
end;
$$;
revoke all on function public.promo_return_use() from public, anon, authenticated, service_role;

-- 7. paying the tutor, once the waiting time is over -------------------------------------------------------------------------------------------------
create or replace function public.late_cancel_pay_due()
returns integer
language plpgsql
security definer
set search_path = public
as $f$
declare
  x public.late_cancellations;
  r public.session_requests;
  v_share integer;
  n integer := 0;
begin
  for x in
    select * from public.late_cancellations l
     where l.tutor_paid_at is null and l.excused_at is null and l.pay_due_at <= now()
       and not exists (select 1 from public.platform_disputes d where d.session_id = l.session_id and d.status in ('open', 'under_investigation'))
     order by l.pay_due_at
     for update of l skip locked
  loop
    begin
      select * into r from public.session_requests where id = x.request_id;
      if x.paid_by = 'credit' then
        if r.id is null or r.payment_status <> 'wallet_paid' or not exists (select 1 from public.wallet_ledger where idempotency_key = 'charge:' || x.request_id)
           or exists (select 1 from public.wallet_ledger where kind = 'refund' and session_id = x.session_id)
           or x.tutor_share_rand is distinct from (r.wallet_hold_rand + coalesce(r.promo_discount_rand, 0) - r.commission_amount)::numeric then
          raise exception 'the kept payment does not match the record';
        end if;
      else
        if r.id is null or r.payment_status <> 'paid' or r.refunded_at is not null or r.refund_requested_at is not null
           or x.tutor_share_rand is distinct from (r.charged_amount - coalesce(r.commission_amount, 0)
                                                   - case when r.fee_bearer = 'subaccount' then coalesce(r.paystack_fee, 0) else 0 end) then
          raise exception 'the kept card payment does not match the record';
        end if;
      end if;
      if x.tutor_share_rand <> round(x.tutor_share_rand) then
        raise exception 'the tutor share R% has cents; earnings are whole rand', x.tutor_share_rand;
      end if;
      v_share := x.tutor_share_rand::integer;
      if v_share > 0 then
        perform public.wallet_post(x.tutor_id, 'session_credit', v_share, 0, 'credit:' || x.session_id, null, 'Lesson cancelled on the day', x.request_id, x.session_id);
        perform public.wallet_notify(x.tutor_id, 'wallet_session_credit', 'Money added to your earnings',
          format('R%s was added to your earnings for the lesson on %s that the family cancelled on the day.', v_share,
                 to_char(x.lesson_start at time zone 'Africa/Johannesburg', 'FMDD FMMon')));
      end if;
      update public.late_cancellations set tutor_paid_at = now() where session_id = x.session_id;
      n := n + 1;
    exception when others then
      if x.pay_failed_at is null then
        update public.late_cancellations set pay_failed_at = now() where session_id = x.session_id;
        perform public.wallet_notify_finance('wallet_credit_failed', 'A tutor credit did not go through',
          format('Session %s was cancelled on the day but the tutor could not be paid their share: %s', x.session_id, sqlerrm));
      end if;
    end;
  end loop;
  return n;
end;
$f$;
revoke all on function public.late_cancel_pay_due() from public, anon, authenticated, service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('late-cancel-pay') where exists (select 1 from cron.job where jobname = 'late-cancel-pay');
    perform cron.schedule('late-cancel-pay', '*/15 * * * *', 'select public.late_cancel_pay_due();');
  end if;
end $$;

-- 8. what the screens ask ----------------------------------------------------------------------------------------------------------------------------
-- The family, before cancelling: would cancelling now return nothing? (Their own sessions only; a tutor's cancellation always refunds.)
create or replace function public.my_cancel_terms(p_sessions uuid[])
returns table (session_id uuid, rule_applies boolean, no_refund_now boolean, price_rand numeric)
language plpgsql stable security definer set search_path = public as $f$
#variable_conflict use_column
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if coalesce(array_length(p_sessions, 1), 0) > 200 then
    raise exception 'Too many sessions at once' using errcode = '22023';
  end if;
  return query
    select s.id, x.applies,
           x.applies and s.status = 'scheduled' and now() < s.scheduled_start and public.lesson_day_reached(s.scheduled_start),
           case when r.payment_status = 'wallet_paid' then r.wallet_hold_rand::numeric else r.charged_amount end
      from public.sessions s
      join public.session_requests r on r.resulting_session_id = s.id
      cross join lateral (select public.late_cancel_rule_applies(r.id) as applies) x
     where s.id = any (p_sessions) and s.tutor_id is distinct from auth.uid()
       and (auth.uid() in (s.student_id, s.booked_by_profile_id, r.requested_by_profile_id) or public.can_act_for_learner(s.student_id));
end;
$f$;
revoke all on function public.my_cancel_terms(uuid[]) from public, anon;
grant execute on function public.my_cancel_terms(uuid[]) to authenticated;

-- The tutor's "coming" money from lessons cancelled on the day, not yet added to their earnings.
create or replace function public.my_pending_late_shares()
returns jsonb language sql stable security definer set search_path = public as $f$
  select jsonb_build_object('rand', trim_scale(coalesce(sum(l.tutor_share_rand), 0)), 'lessons', count(*), 'next_due_at', min(l.pay_due_at))
    from public.late_cancellations l
   where auth.uid() is not null and l.tutor_id = auth.uid() and l.tutor_paid_at is null and l.excused_at is null and l.tutor_share_rand > 0;
$f$;
revoke all on function public.my_pending_late_shares() from public, anon;
grant execute on function public.my_pending_late_shares() to authenticated;

-- Money owed to tutors includes the shares waiting here, so the bank figure stays right. (Replaces the function from 20261102210000.)
create or replace function public.wallet_booking_totals(p_base jsonb)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with booked as (
    select count(*) as n, coalesce(sum(s.tutor_payout_amount), 0)::integer as share
      from public.sessions s
     where s.wallet_paid and s.status in ('pending_confirmation', 'scheduled', 'in_progress')),
  late as (
    select count(*) as n, coalesce(sum(l.tutor_share_rand), 0)::integer as share
      from public.late_cancellations l
     where l.tutor_paid_at is null and l.excused_at is null)
  select jsonb_build_object(
           'booked_sessions', booked.n,
           'booked_tutor_share_rand', booked.share,
           'late_cancel_lessons', late.n,
           'late_cancel_tutor_share_rand', late.share,
           'held_for_others_rand', coalesce((p_base ->> 'total_rand')::integer, 0) + booked.share + late.share)
  from booked, late;
$$;
revoke all on function public.wallet_booking_totals(jsonb) from public, anon, authenticated, service_role;

-- 9. the finance admin ---------------------------------------------------------------------------------------------------------------------------------
create or replace function public.admin_late_cancellations()
returns table (session_id uuid, lesson_start timestamptz, cancelled_at timestamptz, how text, paid_by text, subject text, payer_id uuid, payer_name text,
               tutor_id uuid, tutor_name text, price_rand numeric, tutor_share_rand numeric, pay_due_at timestamptz, tutor_paid_at timestamptz,
               excused_at timestamptz, excuse_kind text, excuse_note text, tutor_reduced_rand integer, tutor_shortfall_rand integer)
language plpgsql stable security definer set search_path = public as $f$
#variable_conflict use_column
begin
  if auth.uid() is null or not public.wallet_is_finance_admin() then
    raise exception 'Finance admins only' using errcode = '42501';
  end if;
  return query
    select l.session_id, l.lesson_start, l.cancelled_at, l.how, l.paid_by, e.subject_name::text, l.payer_id, p.full_name::text, l.tutor_id, t.full_name::text,
           l.price_rand, l.tutor_share_rand, l.pay_due_at, l.tutor_paid_at, l.excused_at, l.excuse_kind, l.excuse_note, l.tutor_reduced_rand, l.tutor_shortfall_rand
      from public.late_cancellations l
      left join public.session_requests r on r.id = l.request_id
      left join public.student_subject_enrollments e on e.id = r.enrollment_id
      left join public.profiles p on p.id = l.payer_id
      left join public.profiles t on t.id = l.tutor_id
     order by (l.excused_at is null) desc, l.cancelled_at desc
     limit 200;
end;
$f$;
revoke all on function public.admin_late_cancellations() from public, anon;
grant execute on function public.admin_late_cancellations() to authenticated;

-- The family proved something serious: the whole price goes back. For a lesson cancelled on the day, or one still booked (they told support instead of
-- pressing cancel). A finished lesson uses admin_refund_to_wallet, as before. A one-time key makes a double click refund once.
create or replace function public.admin_excuse_late_cancel(p_session uuid, p_kind text, p_note text, p_key uuid)
returns jsonb language plpgsql volatile security definer set search_path = public as $f$
declare
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  s public.sessions;
  r public.session_requests;
  l public.late_cancellations;
  v_price numeric;
  v_new boolean := false;
  v_reduced integer := 0;
  v_short integer := 0;
  v_day text;
begin
  if auth.uid() is null or not public.wallet_is_finance_admin() then
    raise exception 'Finance admins only' using errcode = '42501';
  end if;
  if p_key is null then
    raise exception 'The screen must send a one-time key' using errcode = '22023';
  end if;
  select * into l from public.late_cancellations where excuse_key = p_key;
  if found then
    if l.session_id <> p_session then
      raise exception 'That one-time key was already used for another lesson' using errcode = '23505';
    end if;
    return jsonb_build_object('already', true, 'refunded_rand', trim_scale(l.price_rand), 'tutor_reduced_rand', l.tutor_reduced_rand, 'tutor_shortfall_rand', l.tutor_shortfall_rand);
  end if;
  if p_kind is null or p_kind not in ('death', 'hospitalisation', 'other_serious') then
    raise exception 'Choose what happened' using errcode = '22023';
  end if;
  if v_note is null or length(v_note) < 5 or length(v_note) > 500 then
    raise exception 'A written note is needed (5 to 500 characters): what proof you saw and when. Do not copy medical details into it.' using errcode = '22023';
  end if;
  select * into s from public.sessions where id = p_session for update;
  if not found then
    raise exception 'No such session' using errcode = 'P0002';
  end if;
  select * into r from public.session_requests where resulting_session_id = p_session for update;
  select * into l from public.late_cancellations where session_id = p_session for update;
  if l.session_id is not null then
    if l.excused_at is not null then
      raise exception 'This lesson has already been refunded' using errcode = '55000';
    end if;
  else
    if s.status <> 'scheduled' then
      raise exception 'Only a lesson cancelled on the day, or one still booked, is refunded here. A finished lesson is refunded from the payer''s wallet screen.' using errcode = '55000';
    end if;
    if r.id is null or r.payment_status not in ('wallet_paid', 'paid') then
      raise exception 'No payment to refund was found for this session' using errcode = '22023';
    end if;
    v_new := true;
  end if;
  v_price := case when v_new then case when r.payment_status = 'wallet_paid' then r.wallet_hold_rand else r.charged_amount end else l.price_rand end;
  if r.id is null or r.payment_status not in ('wallet_paid', 'paid') then
    raise exception 'This payment is no longer one that can be refunded here' using errcode = '55000';
  end if;
  if r.payment_status = 'wallet_paid' and exists (select 1 from public.wallet_ledger where kind = 'refund' and session_id = p_session) then
    raise exception 'Money has already gone back for this lesson' using errcode = '55000';
  end if;

  -- The record is written first: the promo code trigger then gives the use back, and the pay job can no longer pay this share.
  if v_new then
    insert into public.late_cancellations (session_id, request_id, payer_id, tutor_id, cancelled_by, how, paid_by, lesson_start, price_rand, tutor_share_rand, pay_due_at,
                                           excused_at, excused_by, excuse_kind, excuse_note, excuse_key)
    values (p_session, r.id, r.requested_by_profile_id, s.tutor_id, auth.uid(), 'excused_by_admin', case when r.payment_status = 'wallet_paid' then 'credit' else 'card' end,
            s.scheduled_start, v_price, greatest(coalesce(s.tutor_payout_amount, 0), 0), now(), now(), auth.uid(), p_kind, v_note, p_key);
  else
    update public.late_cancellations set excused_at = now(), excused_by = auth.uid(), excuse_kind = p_kind, excuse_note = v_note, excuse_key = p_key
     where session_id = p_session;
  end if;

  if not v_new and l.tutor_paid_at is not null and l.tutor_share_rand > 0 then
    begin
      perform public.wallet_post(l.tutor_id, 'refund_reversal', -(l.tutor_share_rand::integer), 0, 'excusetutor:' || p_session, auth.uid(),
                                 'A lesson cancelled on the day was refunded', r.id, p_session);
      v_reduced := l.tutor_share_rand::integer;
    exception when others then
      if sqlerrm <> 'wallet_too_low' then
        raise;
      end if;
      v_short := l.tutor_share_rand::integer;
    end;
    update public.late_cancellations set tutor_reduced_rand = v_reduced, tutor_shortfall_rand = v_short where session_id = p_session;
  end if;

  if v_new then
    update public.sessions set status = 'cancelled_by_student'::public.session_status where id = p_session;
  end if;
  if r.payment_status = 'wallet_paid' then
    perform public.wallet_post(r.requested_by_profile_id, 'refund', v_price::integer, 0, 'refund:' || p_session, auth.uid(),
                               'Serious event: lesson refunded', r.id, p_session);
    update public.session_requests set status = 'cancelled', payment_status = 'wallet_refunded' where id = r.id;
  else
    perform public.closure_refund(r.id, 'cancelled');
  end if;

  v_day := to_char(s.scheduled_start at time zone 'Africa/Johannesburg', 'FMDD FMMon');
  insert into public.notifications (profile_id, type, title, body, related_session_id)
  values (r.requested_by_profile_id, 'wallet_refunded', 'Your lesson was refunded',
          case when r.payment_status = 'wallet_paid' then 'R' || trim_scale(v_price) || ' for the lesson on ' || v_day || ' is back in your credit.'
               else 'Your payment for the lesson on ' || v_day || ' is being refunded to your card.' end, p_session),
         (s.tutor_id, 'session_cancelled', 'A cancelled lesson was refunded to the family',
          'Something serious happened to the family, so the lesson on ' || v_day || ' is refunded to them. '
            || case when v_reduced > 0 then 'R' || v_reduced || ' was taken back from your earnings.'
                    when v_short > 0 then 'We will contact you about the R' || v_short || ' you were paid for it.'
                    else 'No share is paid for it.' end, p_session);
  perform public.log_admin_event('wallet_refunded_to_learner', 'session', p_session,
    jsonb_build_object('kind', 'late_cancel_excused', 'serious', p_kind, 'amount_rand', v_price, 'tutor_reduced_rand', v_reduced, 'tutor_shortfall_rand', v_short, 'was_booked', v_new));
  return jsonb_build_object('already', false, 'refunded_rand', trim_scale(v_price), 'tutor_reduced_rand', v_reduced, 'tutor_shortfall_rand', v_short, 'was_booked', v_new);
end;
$f$;
revoke all on function public.admin_excuse_late_cancel(uuid, text, text, uuid) from public, anon;
grant execute on function public.admin_excuse_late_cancel(uuid, text, text, uuid) to authenticated;
