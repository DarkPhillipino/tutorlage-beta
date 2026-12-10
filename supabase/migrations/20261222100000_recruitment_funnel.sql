-- RECRUITMENT FUNNEL (CEO's "Recruitment conversion optimisation specification", 10 Dec 2026). Applied to production 11 Dec 2026 with the CEO's yes.
-- Adds to what is already counted (founding_page_events: /teach opens and "See more"; visit_sources/visit_days: first source and sign-up page opens;
-- account_sources: an account's first source). Nothing existing is changed.
--
--   NEW  table     public.recruitment_events      one line per counted step of a would-be tutor: fixed words only (event name, page, device, step, error code),
--                                                 the random browser number, the first source and the experiment side. No name, e-mail, phone, birth date,
--                                                 password, document, typed text or address is accepted (every column is checked against a fixed list or shape).
--   NEW  table     public.recruitment_accounts    the browser number of a NEW tutor account made with Google (an e-mail sign-up already carries it in the
--                                                 sign-up details), so its registration can be counted on the side of the experiment it saw.
--   NEW  function  log_recruitment_event(jsonb)   signed-out allowed; ignores anything of the wrong shape; never raises; a repeated event id is kept once.
--   NEW  function  record_my_recruitment(uuid)    signed-in; once per new tutor account (made in the last 14 days).
--   NEW  function  admin_recruitment_funnel(date, date, text, text, text)   admins only; totals only (never a person).
--   NEW  function  delete_old_recruitment_events() + daily job: lines older than 13 months are removed.
--
-- "Registered" is NEVER a browser's claim: it is a tutor account in auth.users/profiles. Verified, documents sent and the rest are read from the tables
-- the app already writes. A browser can add counts only to the visitor-level lines (views, clicks, starts), and those are capped per browser and per hour.

create table if not exists public.recruitment_events (
  id bigint generated always as identity primary key,
  event_id uuid not null unique,
  created_at timestamptz not null default now(),
  event_name text not null check (event_name in (
    'teach_landing_view', 'teach_variant_exposed', 'teach_signup_click', 'teach_details_open', 'teach_details_close',
    'tutor_registration_view', 'tutor_registration_start', 'tutor_registration_step_view', 'tutor_registration_step_complete',
    'tutor_registration_validation_error', 'tutor_registration_submit')),
  visitor_id uuid not null,
  session_id uuid,
  source_kind text check (source_kind in ('tag', 'tutor', 'google', 'search', 'whatsapp', 'social', 'site', 'direct')),
  campaign_tag text check (campaign_tag ~ '^[a-z0-9_-]{1,32}$'),
  experiment_id text check (experiment_id ~ '^[a-z0-9_]{1,40}$'),
  variant_id text check (variant_id in ('control', 'treatment')),
  page text not null check (page in ('teach', 'signup', 'onboarding')),
  device text check (device in ('mobile', 'tablet', 'desktop')),
  step_id text check (step_id in ('account_details', 'tutor_type', 'documents')),
  field_category text check (field_category in ('date_of_birth', 'password', 'consent', 'email', 'account')),
  error_code text check (error_code in ('invalid_date', 'under_18', 'password_mismatch', 'password_rule', 'terms_not_accepted',
                                        'account_refused', 'email_not_sent', 'rate_limited', 'server_error', 'other')),
  schema_version smallint not null default 1,
  check ((experiment_id is null) = (variant_id is null))
);
create index if not exists recruitment_events_created_idx on public.recruitment_events (created_at);
create index if not exists recruitment_events_visitor_idx on public.recruitment_events (visitor_id, created_at);

create table if not exists public.recruitment_accounts (
  profile_id uuid primary key,
  visitor_id uuid not null,
  linked_at timestamptz not null default now()
);

alter table public.recruitment_events enable row level security;
alter table public.recruitment_accounts enable row level security;
revoke all on public.recruitment_events, public.recruitment_accounts from public, anon, authenticated, service_role;

-- One count from a browser. Shape is checked here as well as by the table, so a bad line is dropped quietly instead of raising. Limits: 60 lines per
-- browser number per hour, and at most 5000 new browser numbers per hour over all browsers (a script inventing numbers cannot fill the table).
create or replace function public.log_recruitment_event(p_event jsonb)
returns void language plpgsql volatile security definer set search_path = public as $f$
declare
  v_id uuid; v_visitor uuid; v_session uuid;
  v_name text := p_event ->> 'event_name';
  v_page text := p_event ->> 'page';
  v_exp text := nullif(p_event ->> 'experiment_id', '');
  v_var text := nullif(p_event ->> 'variant_id', '');
  v_src text := nullif(p_event ->> 'source_kind', '');
  v_tag text := nullif(lower(btrim(coalesce(p_event ->> 'campaign_tag', ''))), '');
  v_dev text := nullif(p_event ->> 'device', '');
  v_step text := nullif(p_event ->> 'step_id', '');
  v_field text := nullif(p_event ->> 'field_category', '');
  v_code text := nullif(p_event ->> 'error_code', '');
  uuid_re constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
begin
  if jsonb_typeof(p_event) is distinct from 'object' then return; end if;
  if coalesce(p_event ->> 'event_id', '') !~* uuid_re or coalesce(p_event ->> 'visitor_id', '') !~* uuid_re then return; end if;
  v_id := (p_event ->> 'event_id')::uuid;
  v_visitor := (p_event ->> 'visitor_id')::uuid;
  if coalesce(p_event ->> 'session_id', '') ~* uuid_re then v_session := (p_event ->> 'session_id')::uuid; end if;
  if v_name is null or v_name not in ('teach_landing_view', 'teach_variant_exposed', 'teach_signup_click', 'teach_details_open', 'teach_details_close',
       'tutor_registration_view', 'tutor_registration_start', 'tutor_registration_step_view', 'tutor_registration_step_complete',
       'tutor_registration_validation_error', 'tutor_registration_submit') then return; end if;
  if v_page is null or v_page not in ('teach', 'signup', 'onboarding') then return; end if;
  if v_src is not null and v_src not in ('tag', 'tutor', 'google', 'search', 'whatsapp', 'social', 'site', 'direct') then v_src := null; end if;
  if v_tag is not null and v_tag !~ '^[a-z0-9_-]{1,32}$' then v_tag := null; end if;
  if v_exp is null or v_exp !~ '^[a-z0-9_]{1,40}$' or v_var is null or v_var not in ('control', 'treatment') then v_exp := null; v_var := null; end if;
  if v_name = 'teach_variant_exposed' and v_exp is null then return; end if;
  if v_dev is not null and v_dev not in ('mobile', 'tablet', 'desktop') then v_dev := null; end if;
  if v_step is not null and v_step not in ('account_details', 'tutor_type', 'documents') then v_step := null; end if;
  if v_field is not null and v_field not in ('date_of_birth', 'password', 'consent', 'email', 'account') then v_field := null; end if;
  if v_code is not null and v_code not in ('invalid_date', 'under_18', 'password_mismatch', 'password_rule', 'terms_not_accepted',
       'account_refused', 'email_not_sent', 'rate_limited', 'server_error', 'other') then v_code := null; end if;
  if (select count(*) from public.recruitment_events e where e.visitor_id = v_visitor and e.created_at > now() - interval '1 hour') >= 60 then return; end if;
  if not exists (select 1 from public.recruitment_events e where e.visitor_id = v_visitor)
     and (select count(distinct e.visitor_id) from public.recruitment_events e where e.created_at > now() - interval '1 hour') >= 5000 then return; end if;
  insert into public.recruitment_events (event_id, event_name, visitor_id, session_id, source_kind, campaign_tag, experiment_id, variant_id, page, device, step_id, field_category, error_code)
  values (v_id, v_name, v_visitor, v_session, v_src, v_tag, v_exp, v_var, v_page, v_dev, v_step, v_field, v_code)
  on conflict (event_id) do nothing;
exception when others then
  return; -- counting never fails a page
end
$f$;

-- The browser number of the signed-in person's NEW tutor account, once. The number given at sign-up (in the sign-up details) wins over the one of the
-- browser calling now, as in record_my_source.
create or replace function public.record_my_recruitment(p_visitor uuid)
returns void language plpgsql volatile security definer set search_path = public as $f$
declare
  v_uid uuid := auth.uid();
  v_meta text;
  v_visitor uuid := p_visitor;
begin
  if v_uid is null or p_visitor is null then return; end if;
  if exists (select 1 from public.recruitment_accounts a where a.profile_id = v_uid) then return; end if;
  if not exists (select 1 from public.profiles p where p.id = v_uid and p.role::text = 'tutor') then return; end if;
  select u.raw_user_meta_data ->> 'visitor_id' into v_meta from auth.users u where u.id = v_uid and u.created_at > now() - interval '14 days';
  if not found then return; end if;
  if v_meta ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then v_visitor := v_meta::uuid; end if;
  insert into public.recruitment_accounts (profile_id, visitor_id) values (v_uid, v_visitor) on conflict (profile_id) do nothing;
end
$f$;

-- THE REPORT (admins only, totals only). Dates are South African days, both included. p_tag: one campaign tag (e.g. 'f1') or null for all traffic.
-- p_experiment: an experiment id, to split everything by the side each browser was SHOWN (its first exposure); null = no split.
-- p_device: 'mobile' | 'tablet' | 'desktop' for the visitor lines (the device of the browser's first landing view); accounts are not split by device.
-- A browser number joins a visitor line to an account; a person who signed up on another browser than the one that saw /teach is still counted as an
-- account (by first source) but falls outside the experiment split ("unknown").
create or replace function public.admin_recruitment_funnel(p_from date default null, p_to date default null, p_tag text default null, p_experiment text default null, p_device text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare
  v_to date := coalesce(p_to, (now() at time zone 'Africa/Johannesburg')::date);
  v_from date := coalesce(p_from, coalesce(p_to, (now() at time zone 'Africa/Johannesburg')::date) - 27);
  v_tag text := nullif(lower(btrim(coalesce(p_tag, ''))), '');
  v_exp text := nullif(btrim(coalesce(p_experiment, '')), '');
  v_dev text := nullif(p_device, '');
  v_lo timestamptz;
  v_hi timestamptz;
  v_out jsonb;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if v_from > v_to or v_to - v_from > 400 then raise exception 'Choose a range of at most 400 days' using errcode = '22023'; end if;
  v_lo := (v_from::timestamp at time zone 'Africa/Johannesburg');
  v_hi := ((v_to + 1)::timestamp at time zone 'Africa/Johannesburg');

  with ev as (
    select e.* from public.recruitment_events e where e.created_at >= v_lo and e.created_at < v_hi
  ),
  -- each browser's first source: the existing first-touch rule (visit_sources), else the tag its first counted step carried
  vis as (
    select e.visitor_id,
           coalesce(min(s.tag) filter (where s.source in ('tag', 'tutor')), (array_agg(e.campaign_tag order by e.created_at) filter (where e.campaign_tag is not null))[1]) as tag,
           (array_agg(e.device order by e.created_at) filter (where e.event_name = 'teach_landing_view'))[1] as device,
           case when v_exp is null then 'all'
                else coalesce((array_agg(x.variant_id order by x.created_at) filter (where x.variant_id is not null))[1], 'not_in_experiment') end as side
      from ev e
      left join public.visit_sources s on s.visitor_id = e.visitor_id
      left join public.recruitment_events x on x.visitor_id = e.visitor_id and x.event_name = 'teach_variant_exposed' and x.experiment_id = v_exp
     group by e.visitor_id
  ),
  vis_f as (
    select * from vis where (v_tag is null or tag = v_tag) and (v_dev is null or device = v_dev)
  ),
  vlines as (
    select v.side,
      count(distinct e.visitor_id) filter (where e.event_name = 'teach_landing_view') as landing_visitors,
      count(distinct e.visitor_id) filter (where e.event_name = 'teach_variant_exposed') as exposed_visitors,
      count(distinct e.visitor_id) filter (where e.event_name = 'teach_signup_click') as signup_clickers,
      count(distinct e.visitor_id) filter (where e.event_name = 'teach_details_open') as details_openers,
      count(distinct e.visitor_id) filter (where e.event_name = 'tutor_registration_view') as registration_viewers,
      count(distinct e.visitor_id) filter (where e.event_name = 'tutor_registration_start') as registration_starters,
      count(distinct e.visitor_id) filter (where e.event_name = 'tutor_registration_submit') as registration_submitters,
      count(distinct e.visitor_id) filter (where e.event_name = 'tutor_registration_validation_error') as visitors_with_errors,
      count(distinct e.visitor_id) filter (where e.event_name = 'tutor_registration_step_view' and e.step_id = 'tutor_type') as reached_tutor_type,
      count(distinct e.visitor_id) filter (where e.event_name = 'tutor_registration_step_view' and e.step_id = 'documents') as reached_documents
    from vis_f v join ev e on e.visitor_id = v.visitor_id
    group by v.side
  ),
  errs as (
    select k.side, jsonb_object_agg(k.code, k.n) as validation_errors
      from (select v2.side, coalesce(e.field_category, 'unknown') || ':' || coalesce(e.error_code, 'unknown') as code, count(*) as n
              from vis_f v2 join ev e on e.visitor_id = v2.visitor_id
             where e.event_name = 'tutor_registration_validation_error' group by 1, 2) k
     group by k.side
  ),
  -- tutor accounts made in the range (the server's own record: this is "registration completed")
  acc as (
    select p.id, u.email_confirmed_at,
           coalesce(case when (u.raw_user_meta_data ->> 'visitor_id') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                         then (u.raw_user_meta_data ->> 'visitor_id')::uuid end, ra.visitor_id) as visitor_id,
           asrc.tag as account_tag
      from public.profiles p
      join auth.users u on u.id = p.id
      left join public.recruitment_accounts ra on ra.profile_id = p.id
      left join public.account_sources asrc on asrc.profile_id = p.id
     where p.role::text = 'tutor' and p.created_at >= v_lo and p.created_at < v_hi
       and not public.source_test_account(p.id)
  ),
  acc_f as (
    select a.*,
           coalesce(a.account_tag, s.tag, (select min(e.campaign_tag) from public.recruitment_events e where e.visitor_id = a.visitor_id)) as tag,
           case when v_exp is null then 'all'
                else coalesce((select x.variant_id from public.recruitment_events x where x.visitor_id = a.visitor_id and x.event_name = 'teach_variant_exposed'
                                and x.experiment_id = v_exp order by x.created_at limit 1), 'not_in_experiment') end as side
      from acc a left join public.visit_sources s on s.visitor_id = a.visitor_id
  ),
  alines as (
    select a.side,
      count(*) as accounts_created,
      count(*) filter (where a.email_confirmed_at is not null) as email_confirmed,
      count(*) filter (where exists (select 1 from public.tutor_onboarding o where o.tutor_id = a.id and o.track is not null)) as tutor_type_chosen,
      count(*) filter (where exists (select 1 from public.tutor_verification_documents d where d.tutor_id = a.id)) as documents_sent,
      count(*) filter (where exists (select 1 from public.tutor_onboarding o where o.tutor_id = a.id and o.completed_at is not null)) as onboarding_finished,
      count(*) filter (where exists (select 1 from public.tutor_profiles t where t.id = a.id and t.is_verified)) as verified,
      count(*) filter (where exists (select 1 from public.session_requests q where q.tutor_id = a.id and q.status::text = 'accepted')) as with_accepted_request
    from acc_f a
    where (v_tag is null or a.tag = v_tag) and coalesce(a.tag, '') not like 'test%'
    group by a.side
  ),
  sides as (select side from vlines union select side from alines)
  select jsonb_build_object(
    'from', v_from, 'to', v_to, 'tag', v_tag, 'experiment', v_exp, 'device', v_dev,
    'counting_since', (select min(created_at) from public.recruitment_events),
    'sides', coalesce((select jsonb_agg(jsonb_build_object(
        'side', s.side,
        'landing_visitors', vl.landing_visitors, 'exposed_visitors', vl.exposed_visitors, 'signup_clickers', vl.signup_clickers,
        'details_openers', vl.details_openers, 'registration_viewers', vl.registration_viewers, 'registration_starters', vl.registration_starters,
        'registration_submitters', vl.registration_submitters, 'visitors_with_errors', vl.visitors_with_errors,
        'reached_tutor_type', vl.reached_tutor_type, 'reached_documents', vl.reached_documents,
        'validation_errors', coalesce(er.validation_errors, '{}'::jsonb),
        'accounts_created', coalesce(al.accounts_created, 0), 'email_confirmed', coalesce(al.email_confirmed, 0),
        'tutor_type_chosen', coalesce(al.tutor_type_chosen, 0), 'documents_sent', coalesce(al.documents_sent, 0),
        'onboarding_finished', coalesce(al.onboarding_finished, 0), 'verified', coalesce(al.verified, 0),
        'with_accepted_request', coalesce(al.with_accepted_request, 0)) order by s.side)
      from sides s left join vlines vl on vl.side = s.side left join alines al on al.side = s.side left join errs er on er.side = s.side), '[]'::jsonb),
    -- the /teach page's older counter, for the same tag and days (kept for comparison with figures quoted before this report existed)
    'legacy_teach_openers', (select count(distinct f.visitor_id) from public.founding_page_events f
                              where f.event = 'open' and f.created_at >= v_lo and f.created_at < v_hi and (v_tag is null or coalesce(f.first_src, f.src) = v_tag)),
    'unavailable', jsonb_build_object(
      'ad_clicks', 'Counted by the advertising platform; not connected to Tutorlage. Enter it by hand when comparing.',
      'ad_spend', 'Not recorded anywhere in Tutorlage; no cost per registration can be worked out.',
      'activated', 'No approved definition of an active tutor exists yet. "with_accepted_request" is shown instead and is not the same thing.',
      'approved', 'Tutorlage has one step: a verified tutor may accept requests. "verified" is that step.')
  ) into v_out;
  return v_out;
end
$f$;

-- Lines older than 13 months go (the report never looks further back than 400 days).
create or replace function public.delete_old_recruitment_events()
returns void language sql volatile security definer set search_path = public as $f$
  delete from public.recruitment_events where created_at < now() - interval '13 months';
  delete from public.recruitment_accounts a where not exists (select 1 from public.profiles p where p.id = a.profile_id);
$f$;

revoke all on function public.log_recruitment_event(jsonb) from public, service_role;
grant execute on function public.log_recruitment_event(jsonb) to anon, authenticated;
revoke all on function public.record_my_recruitment(uuid) from public, anon, service_role;
grant execute on function public.record_my_recruitment(uuid) to authenticated;
revoke all on function public.admin_recruitment_funnel(date, date, text, text, text) from public, anon, service_role;
grant execute on function public.admin_recruitment_funnel(date, date, text, text, text) to authenticated;
revoke all on function public.delete_old_recruitment_events() from public, anon, authenticated, service_role;

-- Closing an account removes its browser-number link (written into the closure record like the other things removed).
create or replace function public.close_account_recruitment()
returns trigger language plpgsql security definer set search_path = public as $f$
declare n integer;
begin
  delete from public.recruitment_accounts where profile_id = new.profile_id;
  get diagnostics n = row_count;
  if n > 0 then new.deleted := coalesce(new.deleted, '{}'::jsonb) || jsonb_build_object('recruitment_account', n); end if;
  return new;
end
$f$;
revoke all on function public.close_account_recruitment() from public, anon, authenticated, service_role;
drop trigger if exists close_account_recruitment on public.account_deletion_records;
create trigger close_account_recruitment before insert on public.account_deletion_records
  for each row execute function public.close_account_recruitment();

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('delete-old-recruitment-events') where exists (select 1 from cron.job where jobname = 'delete-old-recruitment-events');
    perform cron.schedule('delete-old-recruitment-events', '41 1 * * *', 'select public.delete_old_recruitment_events();');
  end if;
end $$;
