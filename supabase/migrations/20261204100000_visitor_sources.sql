-- WHERE PEOPLE COME FROM (CEO, 29 Nov 2026; PM line 118). NOT APPLIED to production.
-- A visitor's FIRST source (the link's tag, a tutor's code, or the kind of site that referred them), kept against the random number the browser keeps
-- (the founding page's own); at most one "visit" and one "sign-up page open" per browser per day; and the first source of each NEW account.
-- Never stored: an IP address, a full referring address, search words, a cookie. The tables are closed to the app: only these functions touch them.

create table if not exists public.visit_sources (
  visitor_id uuid primary key,
  source text not null check (source in ('tag', 'tutor', 'google', 'search', 'whatsapp', 'social', 'site', 'direct')),
  -- the ?src= tag, or the tutor code, lower case; null for the other kinds
  tag text check (tag ~ '^[a-z0-9_-]{1,32}$'),
  first_page text not null check (first_page in ('home', 'teach', 'tutor', 'signup', 'signin', 'about', 'legal', 'other')),
  created_at timestamptz not null default now(),
  check ((source in ('tag', 'tutor')) = (tag is not null))
);
create index if not exists visit_sources_created_idx on public.visit_sources (created_at);

create table if not exists public.visit_days (
  visitor_id uuid not null references public.visit_sources (visitor_id) on delete cascade,
  day date not null,
  event text not null check (event in ('visit', 'signup_open')),
  primary key (visitor_id, day, event)
);
create index if not exists visit_days_day_idx on public.visit_days (day);

-- No key to profiles on purpose: the row is removed by the closure trigger below, and by the clean-up if the profile is gone.
create table if not exists public.account_sources (
  profile_id uuid primary key,
  source text not null check (source in ('tag', 'tutor', 'google', 'search', 'whatsapp', 'social', 'site', 'direct')),
  tag text check (tag ~ '^[a-z0-9_-]{1,32}$'),
  first_page text not null,
  first_seen timestamptz not null,
  recorded_at timestamptz not null default now()
);

alter table public.visit_sources enable row level security;
alter table public.visit_days enable row level security;
alter table public.account_sources enable row level security;
revoke all on public.visit_sources, public.visit_days, public.account_sources from public, anon, authenticated, service_role;

-- One count. Limited per browser by the table itself (one line per event per day) and over all browsers by a cap on NEW numbers per hour, so that a
-- script inventing numbers cannot fill the table. Anything not of the expected shape is ignored without an error.
create or replace function public.log_visit(p_visitor uuid, p_event text, p_source text, p_tag text, p_page text)
returns void language plpgsql volatile security definer set search_path = public as $f$
declare
  v_tag text := nullif(lower(btrim(coalesce(p_tag, ''))), '');
begin
  if p_visitor is null or p_event not in ('visit', 'signup_open')
     or p_source not in ('tag', 'tutor', 'google', 'search', 'whatsapp', 'social', 'site', 'direct')
     or p_page not in ('home', 'teach', 'tutor', 'signup', 'signin', 'about', 'legal', 'other') then
    return;
  end if;
  if p_source in ('tag', 'tutor') then
    if v_tag is null or v_tag !~ '^[a-z0-9_-]{1,32}$' then return; end if;
  else
    v_tag := null;
  end if;
  if not exists (select 1 from public.visit_sources s where s.visitor_id = p_visitor) then
    if (select count(*) from public.visit_sources s where s.created_at > now() - interval '1 hour') >= 3000 then return; end if;
    insert into public.visit_sources (visitor_id, source, tag, first_page) values (p_visitor, p_source, v_tag, p_page)
      on conflict (visitor_id) do nothing;     -- the FIRST source wins
  end if;
  insert into public.visit_days (visitor_id, day, event) values (p_visitor, (now() at time zone 'Africa/Johannesburg')::date, p_event)
    on conflict do nothing;
end
$f$;

-- The first source of the signed-in person's account, once, for an account made in the last 14 days. The browser number given at sign-up (kept with the
-- sign-up, so an e-mail confirmed on another phone still counts) comes before the one of the browser calling now.
create or replace function public.record_my_source(p_visitor uuid)
returns void language plpgsql volatile security definer set search_path = public as $f$
declare
  v_uid uuid := auth.uid();
  v_meta text;
  v_given uuid;
begin
  if v_uid is null then return; end if;
  if exists (select 1 from public.account_sources a where a.profile_id = v_uid) then return; end if;
  -- A learner under 18 has no source stored on the account (PM, 30 Nov 2026); a learner account with no date of birth yet is treated the same.
  if exists (select 1 from public.profiles pr where pr.id = v_uid
              and (pr.date_of_birth > ((now() at time zone 'Africa/Johannesburg')::date - interval '18 years')::date
                   or (pr.role::text = 'student' and pr.date_of_birth is null))) then return; end if;
  select u.raw_user_meta_data ->> 'visitor_id' into v_meta from auth.users u where u.id = v_uid and u.created_at > now() - interval '14 days';
  if not found then return; end if;
  if v_meta ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then v_given := v_meta::uuid; end if;
  insert into public.account_sources (profile_id, source, tag, first_page, first_seen)
  select v_uid, s.source, s.tag, s.first_page, s.created_at from public.visit_sources s
   where s.visitor_id in (v_given, p_visitor)
   order by (s.visitor_id is not distinct from v_given) desc
   limit 1
  on conflict (profile_id) do nothing;
end
$f$;

-- Accounts that are ours or for testing: the same four lists the paying-customer count leaves out.
create or replace function public.source_test_account(p_id uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select exists (select 1 from public.review_accounts r where r.user_id = p_id)
      or exists (select 1 from public.wallet_online_staff s where s.profile_id = p_id)
      or exists (select 1 from public.admin_profiles a where a.id = p_id)
      or exists (select 1 from public.paying_customer_exclusions x where x.profile_id = p_id);
$f$;

-- The admin screen: totals only, by first source and by week (Monday, South African time). Accounts, verified tutors and booking families are counted in
-- the week the account was made; "verified" and "booked" are as they stand today.
create or replace function public.admin_where_from(p_weeks integer default 8)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare
  v_weeks integer := least(greatest(coalesce(p_weeks, 8), 1), 53);
  v_from date := date_trunc('week', now() at time zone 'Africa/Johannesburg')::date - (v_weeks - 1) * 7;
  v_rows jsonb;
  v_faculty jsonb;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  with v as (
    select date_trunc('week', d.day)::date as week, s.source, s.tag,
           count(distinct d.visitor_id) filter (where d.event = 'visit') as visitors,
           count(distinct d.visitor_id) filter (where d.event = 'signup_open') as signup_opens
      from public.visit_days d join public.visit_sources s on s.visitor_id = d.visitor_id
     where d.day >= v_from and coalesce(s.tag, '') not like 'test%'
     group by 1, 2, 3
  ), a as (
    select date_trunc('week', p.created_at at time zone 'Africa/Johannesburg')::date as week,
           coalesce(x.source, 'none') as source, x.tag,
           count(*) as accounts,
           count(*) filter (where exists (select 1 from public.tutor_profiles t where t.id = p.id and t.is_verified)) as verified_tutors,
           count(*) filter (where exists (select 1 from public.session_requests q where q.requested_by_profile_id = p.id and q.status = 'accepted')) as booking
      from public.profiles p left join public.account_sources x on x.profile_id = p.id
     where (p.created_at at time zone 'Africa/Johannesburg')::date >= v_from
       and coalesce(x.tag, '') not like 'test%' and not public.source_test_account(p.id)
     group by 1, 2, 3
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'week', week, 'source', source, 'tag', tag, 'visitors', coalesce(visitors, 0), 'signup_opens', coalesce(signup_opens, 0),
           'accounts', coalesce(accounts, 0), 'verified_tutors', coalesce(verified_tutors, 0), 'booking', coalesce(booking, 0))
           order by week desc, source, tag), '[]'::jsonb)
    into v_rows
    from (select coalesce(v.week, a.week) as week, coalesce(v.source, a.source) as source, coalesce(v.tag, a.tag) as tag,
                 v.visitors, v.signup_opens, a.accounts, a.verified_tutors, a.booking
            from v full join a on a.week = v.week and a.source = v.source and a.tag is not distinct from v.tag) j;
  -- The message to the faculty head (tutorlage.com/teach?src=f1), counted by the founding page since it went out.
  select jsonb_build_object('since', '2026-11-28',
           'visitors', count(distinct e.visitor_id) filter (where e.event = 'open'),
           'see_more', count(distinct e.visitor_id) filter (where e.event = 'see_more'),
           'form_starts', count(distinct e.visitor_id) filter (where e.event = 'form_start'),
           'joins', count(distinct e.visitor_id) filter (where e.event = 'join'))
    into v_faculty
    from public.founding_page_events e
   where coalesce(e.first_src, e.src) = 'f1' and e.created_at >= timestamptz '2026-11-28 00:00:00+02';
  return jsonb_build_object('weeks', v_weeks, 'from', v_from, 'rows', v_rows, 'faculty', v_faculty,
    'counting_since', (select min(created_at) from public.visit_sources));
end
$f$;

-- The source shown beside a person.
create or replace function public.admin_account_sources(p_ids uuid[])
returns table (profile_id uuid, source text, tag text, first_page text, first_seen timestamptz)
language plpgsql stable security definer set search_path = public as $f$
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return query select a.profile_id, a.source, a.tag, a.first_page, a.first_seen from public.account_sources a
                where a.profile_id = any (p_ids[1:500]);
end
$f$;

revoke all on function public.log_visit(uuid, text, text, text, text) from public, service_role;
grant execute on function public.log_visit(uuid, text, text, text, text) to anon, authenticated;
revoke all on function public.record_my_source(uuid) from public, anon, service_role;
grant execute on function public.record_my_source(uuid) to authenticated;
revoke all on function public.source_test_account(uuid) from public, anon, authenticated, service_role;
revoke all on function public.admin_where_from(integer) from public, anon, service_role;
grant execute on function public.admin_where_from(integer) to authenticated;
revoke all on function public.admin_account_sources(uuid[]) from public, anon, service_role;
grant execute on function public.admin_account_sources(uuid[]) to authenticated;

-- Closing an account removes its source (written into the closure record like the other things removed).
create or replace function public.close_account_visit_source()
returns trigger language plpgsql security definer set search_path = public as $f$
declare n integer;
begin
  delete from public.account_sources where profile_id = new.profile_id;
  get diagnostics n = row_count;
  if n > 0 then new.deleted := coalesce(new.deleted, '{}'::jsonb) || jsonb_build_object('account_source', n); end if;
  return new;
end
$f$;
revoke all on function public.close_account_visit_source() from public, anon, authenticated, service_role;
drop trigger if exists close_account_visit_source on public.account_deletion_records;
create trigger close_account_visit_source before insert on public.account_deletion_records
  for each row execute function public.close_account_visit_source();

-- Daily: visit counts older than 25 months, and a source whose account no longer exists.
create or replace function public.delete_old_visit_counts()
returns void language sql volatile security definer set search_path = public as $f$
  delete from public.visit_sources s where s.created_at < now() - interval '25 months'
     and not exists (select 1 from public.visit_days d where d.visitor_id = s.visitor_id and d.day >= (now() - interval '25 months')::date);
  delete from public.visit_days where day < (now() - interval '25 months')::date;
  delete from public.account_sources a where not exists (select 1 from public.profiles p where p.id = a.profile_id);
$f$;
revoke all on function public.delete_old_visit_counts() from public, anon, authenticated, service_role;
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('delete-old-visit-counts') where exists (select 1 from cron.job where jobname = 'delete-old-visit-counts');
    perform cron.schedule('delete-old-visit-counts', '37 1 * * *', 'select public.delete_old_visit_counts();');
  end if;
end $$;
