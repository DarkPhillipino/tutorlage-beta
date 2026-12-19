-- Tutorlage Academy, D22: cost entries and a read-only cost summary (PM line 215 step 5). Not applied to any database by this commit.
--
-- WHAT IT IS. A ledger of what the Academy actually cost, typed in by the CEO or Accounting (never estimated, never filled from a formula), and one read-only summary that
-- sets those entered costs beside three COUNTS taken from Academy tables, each on its own line:
--   cost per enrolment            = entered cost / enrolments granted in the period (free, admin grant and purchase alike: access given)
--   cost per completion           = entered cost / completions in the period (a knowledge pass; the count of those with the practical scored is shown beside it)
--   cost per approved progression = entered cost / tutors with an ELIGIBLE Tier 4 snapshot in the period (the Academy's own record of "the rule was met"; this file
--                                   adds no promotion history because none exists in the database)
-- The three are NEVER combined into one number and the words "cost per productive tutor" appear nowhere. When a count is zero the figure is "not available" (null),
-- never zero and never a guess. Amounts are kept per currency and never converted or added across currencies.
-- Cost entries are append-only in spirit: an entry is VOIDED with a reason (kept, shown, left out of the sums), never edited or deleted.
-- Who: super admin and finance manager enter, void and read. Nobody else, including the verification officer, a tutor, a student, a parent, anonymous.
-- Touches nothing else: no price, no level, no wallet, no ledger, no commission. UNDO: drop the four functions and the table.

create table if not exists public.academy_cost_entries (
  id uuid primary key default gen_random_uuid(),
  period_start date not null,
  period_end date not null,
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  category text not null check (category in ('platform', 'reviewers', 'content_development', 'payments', 'support', 'other')),
  amount_cents bigint not null check (amount_cents > 0),
  note text not null check (char_length(btrim(note)) >= 10),                  -- what it is and where the figure comes from (an invoice or ledger reference)
  entered_by uuid references public.profiles(id) on delete set null,
  entered_at timestamptz not null default now(),
  voided_at timestamptz,
  voided_by uuid references public.profiles(id) on delete set null,
  void_reason text,
  constraint academy_cost_period_valid check (period_end >= period_start),
  constraint academy_cost_void_complete check ((voided_at is null) = (void_reason is null) and (voided_at is null) = (voided_by is null)
    and (void_reason is null or char_length(btrim(void_reason)) >= 10))
);
create index if not exists academy_cost_entries_period on public.academy_cost_entries (period_start, period_end);
alter table public.academy_cost_entries enable row level security;
revoke all on public.academy_cost_entries from public, anon, authenticated, service_role;

-- only a void may change a row; no other edit and no delete
create or replace function public.academy_cost_entries_guard()
returns trigger language plpgsql as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'a cost entry is voided with a reason, never deleted' using errcode = '55000';
  end if;
  if old.voided_at is not null
     or (to_jsonb(new) - 'voided_at' - 'voided_by' - 'void_reason') is distinct from (to_jsonb(old) - 'voided_at' - 'voided_by' - 'void_reason') then
    raise exception 'a cost entry cannot be edited; void it with a reason and enter the corrected figure' using errcode = '55000';
  end if;
  return new;
end;
$$;
revoke all on function public.academy_cost_entries_guard() from public, anon, authenticated, service_role;
drop trigger if exists academy_cost_entries_guard on public.academy_cost_entries;
create trigger academy_cost_entries_guard before update or delete on public.academy_cost_entries for each row execute function public.academy_cost_entries_guard();

create or replace function public.admin_academy_add_cost(p_start date, p_end date, p_currency text, p_category text, p_amount_cents bigint, p_note text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.admin_role_in(array['super_admin', 'finance_manager']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  insert into public.academy_cost_entries (period_start, period_end, currency, category, amount_cents, note, entered_by)
  values (p_start, p_end, upper(btrim(p_currency)), p_category, p_amount_cents, btrim(p_note), auth.uid()) returning id into v_id;
  return v_id;
exception when check_violation or not_null_violation then
  raise exception 'invalid_field: a period, a three-letter currency, a category, an amount above zero (in cents) and a note of at least ten characters saying where the figure comes from' using errcode = '22023';
end;
$$;
revoke all on function public.admin_academy_add_cost(date, date, text, text, bigint, text) from public, anon;
grant execute on function public.admin_academy_add_cost(date, date, text, text, bigint, text) to authenticated;

create or replace function public.admin_academy_void_cost(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.admin_role_in(array['super_admin', 'finance_manager']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception 'invalid_field: say why the entry is voided' using errcode = '22023';
  end if;
  update public.academy_cost_entries set voided_at = now(), voided_by = auth.uid(), void_reason = btrim(p_reason) where id = p_id and voided_at is null returning id into v_id;
  if v_id is null then
    raise exception 'no open entry' using errcode = '22023';
  end if;
end;
$$;
revoke all on function public.admin_academy_void_cost(uuid, text) from public, anon;
grant execute on function public.admin_academy_void_cost(uuid, text) to authenticated;

create or replace function public.admin_academy_costs(p_from date default null, p_to date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin', 'finance_manager']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'period_start', c.period_start, 'period_end', c.period_end, 'currency', c.currency, 'category', c.category,
           'amount_cents', c.amount_cents, 'note', c.note, 'entered_at', c.entered_at, 'voided', c.voided_at is not null, 'void_reason', c.void_reason)
           order by c.period_start desc, c.entered_at desc)
         from public.academy_cost_entries c
         where (p_from is null or c.period_end >= p_from) and (p_to is null or c.period_start <= p_to)), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_academy_costs(date, date) from public, anon;
grant execute on function public.admin_academy_costs(date, date) to authenticated;

-- the summary: costs ENTERED whose whole period lies inside [p_from, p_to], and the three counts for the same dates. Read-only.
create or replace function public.admin_academy_cost_summary(p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_enrol integer;
  v_comp integer;
  v_comp_practical integer;
  v_prog integer;
  v_rows jsonb;
begin
  if not public.admin_role_in(array['super_admin', 'finance_manager']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'invalid_field: a start date and an end date, the end not before the start' using errcode = '22023';
  end if;
  select count(*) into v_enrol from public.academy_enrolments e where e.granted_at >= p_from::timestamptz and e.granted_at < (p_to + 1)::timestamptz;
  select count(*), count(*) filter (where c.practical_passed_at is not null) into v_comp, v_comp_practical
    from public.academy_course_completions c where c.knowledge_passed_at >= p_from::timestamptz and c.knowledge_passed_at < (p_to + 1)::timestamptz;
  select count(distinct s.tutor_id) into v_prog from public.academy_tier_eligibility_snapshots s
   where s.outcome = 'ELIGIBLE' and s.taken_at >= p_from::timestamptz and s.taken_at < (p_to + 1)::timestamptz;
  select coalesce(jsonb_agg(jsonb_build_object(
           'currency', t.currency, 'entered_cost_cents', t.total, 'entries', t.n,
           'by_category', t.cats,
           'per_enrolment_cents', case when v_enrol > 0 then round(t.total::numeric / v_enrol) end,
           'per_completion_cents', case when v_comp > 0 then round(t.total::numeric / v_comp) end,
           'per_approved_progression_cents', case when v_prog > 0 then round(t.total::numeric / v_prog) end) order by t.currency), '[]'::jsonb)
    into v_rows
    from (select c.currency, sum(c.amount_cents) as total, count(*) as n,
                 (select jsonb_object_agg(x.category, x.s) from (select c2.category, sum(c2.amount_cents) as s from public.academy_cost_entries c2
                    where c2.voided_at is null and c2.currency = c.currency and c2.period_start >= p_from and c2.period_end <= p_to group by c2.category) x) as cats
            from public.academy_cost_entries c
           where c.voided_at is null and c.period_start >= p_from and c.period_end <= p_to group by c.currency) t;
  return jsonb_build_object(
    'from', p_from, 'to', p_to,
    'counts', jsonb_build_object('enrolments', v_enrol, 'completions', v_comp, 'completions_with_practical_scored', v_comp_practical, 'approved_progressions', v_prog),
    'by_currency', v_rows,
    'notes', jsonb_build_array(
      'Costs are only what was entered by the CEO or Accounting for periods inside these dates; nothing is estimated and nothing is converted between currencies.',
      'A figure is null (not available) when its count is zero.',
      'Approved progression means a tutor with an ELIGIBLE Tier 4 snapshot in these dates under the active rule.',
      'The three figures are separate and are never combined.'));
end;
$$;
revoke all on function public.admin_academy_cost_summary(date, date) from public, anon;
grant execute on function public.admin_academy_cost_summary(date, date) to authenticated;
