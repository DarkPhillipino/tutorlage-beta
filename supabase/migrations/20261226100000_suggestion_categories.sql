-- HELP SHAPE TUTORLAGE: the Suggestions box gets categories, a page, a reference code and two more statuses (CEO directive on startup positioning, 11 Dec 2026;
-- PM lines 182, 183 and 195; build plan section 10). It EXTENDS the Suggestions feature of 20261105120000; there is no second feedback table.
--
-- WHAT THIS MIGRATION ADDS (it removes no column, row, table or function):
--   NEW  columns on public.platform_suggestions: category, route, reference, related_issue, resolved_at (all nullable; old rows stay as they are)
--   WIDER status list: 'deferred' and 'investigating' join new, read, planned, done, dismissed (read = triaged, planned = accepted, dismissed = rejected)
--   REPLACED  function platform_suggestions_before_insert()   now also gives each new row its reference code and clears related_issue and resolved_at
--   REPLACED  function admin_handle_suggestion(uuid, text, text)   same arguments; knows the new statuses and sets resolved_at on done or dismissed
--   NEW  function send_platform_suggestion(text, text, text)   what the app calls from now on: checks the category, keeps the page's path only, returns the reference
--   NEW  function admin_set_suggestion_issue(uuid, text)       the admin's note of which issue or change a suggestion belongs to
--   NEW  function delete_old_platform_suggestions() + daily job: a suggestion is removed 24 months after it was sent (not for a person under a safety hold)
--
-- THE APP THAT IS LIVE TODAY KEEPS WORKING after this file is applied: it inserts user_id and body as before (category and page stay empty, shown to admins
-- as "General feedback"). So apply this BEFORE publishing the new site and admin app.
-- WHO CAN DO WHAT is unchanged: a signed-in person adds their own and can read none of the table; signed-out visitors and the server's key can do nothing;
-- an active admin reads every row and changes status, internal note and related issue through the two admin functions only.
-- Undo: supabase/undo/20261226100000_suggestion_categories_undo.sql (run by hand).

-- 1. the columns and their shapes ----------------------------------------------------------------------------------------------------------------
alter table public.platform_suggestions
  add column if not exists category text,
  add column if not exists route text,
  add column if not exists reference text,
  add column if not exists related_issue text,
  add column if not exists resolved_at timestamptz;

alter table public.platform_suggestions drop constraint if exists platform_suggestions_status_values;
alter table public.platform_suggestions add constraint platform_suggestions_status_values
  check (status in ('new', 'read', 'planned', 'done', 'dismissed', 'deferred', 'investigating'));

alter table public.platform_suggestions drop constraint if exists platform_suggestions_category_values;
alter table public.platform_suggestions add constraint platform_suggestions_category_values
  check (category is null or category in ('general', 'feature', 'website_problem', 'tutor_experience', 'student_experience', 'accessibility', 'other'));

alter table public.platform_suggestions drop constraint if exists platform_suggestions_route_shape;
alter table public.platform_suggestions add constraint platform_suggestions_route_shape
  check (route is null or route ~ '^/[A-Za-z0-9/_.~%-]{0,119}$');

alter table public.platform_suggestions drop constraint if exists platform_suggestions_reference_shape;
alter table public.platform_suggestions add constraint platform_suggestions_reference_shape
  check (reference is null or reference ~ '^FB-[2-9A-HJKMNP-Z]{4}$');

alter table public.platform_suggestions drop constraint if exists platform_suggestions_related_issue_length;
alter table public.platform_suggestions add constraint platform_suggestions_related_issue_length
  check (related_issue is null or char_length(related_issue) between 1 and 200);

create unique index if not exists platform_suggestions_reference_idx on public.platform_suggestions (reference) where reference is not null;

-- 2. before an insert: as before, plus the reference code ----------------------------------------------------------------------------------------
create or replace function public.platform_suggestions_before_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_recent integer;
  c_limit constant integer := 5;
  -- no 0, 1, I, L or O: a person may read the code out over the phone
  c_letters constant text := '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
  v_ref text;
  v_try integer := 0;
begin
  select p.role::text into v_role from public.profiles p where p.id = new.user_id;
  if v_role is null then
    raise exception 'We could not find your account. Please sign in again.' using errcode = '23503';
  end if;

  new.body := btrim(coalesce(new.body, ''), E' \t\r\n');
  if char_length(new.body) < 1 then
    raise exception 'Please write your suggestion first.' using errcode = '22023';
  end if;
  if char_length(new.body) > 1000 then
    raise exception 'Please keep your suggestion to 1,000 characters or fewer.' using errcode = '22023';
  end if;

  -- At most 5 in any 24 hours per person. The lock makes two sends at the same moment count one after the other.
  perform pg_advisory_xact_lock(hashtextextended('platform_suggestions:' || new.user_id::text, 0));
  select count(*) into v_recent from public.platform_suggestions s
  where s.user_id = new.user_id and s.created_at > now() - interval '24 hours';
  if v_recent >= c_limit then
    raise exception 'You can send up to 5 suggestions a day. Please try again tomorrow.' using errcode = '54000';
  end if;

  -- A short code the person can quote. Tried again if it is taken (31^4 codes); the unique index is the last word.
  loop
    v_try := v_try + 1;
    v_ref := 'FB-' || (select string_agg(substr(c_letters, 1 + floor(random() * length(c_letters))::int, 1), '') from generate_series(1, 4));
    exit when v_try >= 20 or not exists (select 1 from public.platform_suggestions s where s.reference = v_ref);
  end loop;

  -- What the database decides, whatever the caller sent.
  new.role := v_role;
  new.status := 'new';
  new.admin_note := null;
  new.handled_at := null;
  new.handled_by := null;
  new.created_at := now();
  new.reference := v_ref;
  new.related_issue := null;
  new.resolved_at := null;
  return new;
end;
$$;
revoke all on function public.platform_suggestions_before_insert() from public, anon, authenticated, service_role;

-- 3. what the app calls ---------------------------------------------------------------------------------------------------------------------------
-- A function and not a plain insert, because the person must be given the reference and they cannot read the table. The page is kept as a path only:
-- anything after ? or # is dropped, and a value that is not a plain path is left out (the suggestion is still taken).
create or replace function public.send_platform_suggestion(p_body text, p_category text default null, p_route text default null)
returns text
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_category text := coalesce(nullif(p_category, ''), 'general');
  v_route text := split_part(split_part(coalesce(p_route, ''), '?', 1), '#', 1);
  v_ref text;
begin
  if v_uid is null then
    raise exception 'Please sign in to send a suggestion.' using errcode = '42501';
  end if;
  if v_category not in ('general', 'feature', 'website_problem', 'tutor_experience', 'student_experience', 'accessibility', 'other') then
    raise exception 'Please choose a category from the list.' using errcode = '22023';
  end if;
  if v_route !~ '^/[A-Za-z0-9/_.~%-]{0,119}$' then v_route := null; end if;
  insert into public.platform_suggestions (user_id, body, category, route)
  values (v_uid, p_body, v_category, v_route)
  returning reference into v_ref;
  return v_ref;
end;
$$;
revoke all on function public.send_platform_suggestion(text, text, text) from public, anon, service_role;
grant execute on function public.send_platform_suggestion(text, text, text) to authenticated;

-- 4. the admin's writes ---------------------------------------------------------------------------------------------------------------------------
create or replace function public.admin_handle_suggestion(p_id uuid, p_status text, p_note text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  r public.platform_suggestions;
begin
  if auth.uid() is null or not public.is_active_admin() then
    raise exception 'Only an active admin can handle suggestions' using errcode = '42501';
  end if;
  if p_status is null or p_status not in ('new', 'read', 'planned', 'done', 'dismissed', 'deferred', 'investigating') then
    raise exception 'Choose a status: new, read, investigating, planned, deferred, done or dismissed' using errcode = '22023';
  end if;
  if v_note is not null and char_length(v_note) > 1000 then
    raise exception 'The note can be 1,000 characters at most' using errcode = '22023';
  end if;
  update public.platform_suggestions
  set status = p_status,
      admin_note = v_note,
      handled_at = case when p_status = 'new' then null else now() end,
      handled_by = case when p_status = 'new' then null else auth.uid() end,
      -- when it was finished with; saving a note again later does not move the time
      resolved_at = case when p_status in ('done', 'dismissed') then coalesce(resolved_at, now()) else null end
  where id = p_id
  returning * into r;
  if not found then
    raise exception 'No such suggestion' using errcode = 'P0002';
  end if;
  return jsonb_build_object('id', r.id, 'status', r.status, 'admin_note', r.admin_note, 'handled_at', r.handled_at, 'handled_by', r.handled_by, 'resolved_at', r.resolved_at);
end;
$$;
revoke all on function public.admin_handle_suggestion(uuid, text, text) from public, anon;
grant execute on function public.admin_handle_suggestion(uuid, text, text) to authenticated;

create or replace function public.admin_set_suggestion_issue(p_id uuid, p_related_issue text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_issue text := nullif(btrim(coalesce(p_related_issue, ''), E' \t\r\n'), '');
  r public.platform_suggestions;
begin
  if auth.uid() is null or not public.is_active_admin() then
    raise exception 'Only an active admin can handle suggestions' using errcode = '42501';
  end if;
  if v_issue is not null and char_length(v_issue) > 200 then
    raise exception 'The related issue can be 200 characters at most' using errcode = '22023';
  end if;
  update public.platform_suggestions set related_issue = v_issue where id = p_id returning * into r;
  if not found then
    raise exception 'No such suggestion' using errcode = 'P0002';
  end if;
  return jsonb_build_object('id', r.id, 'related_issue', r.related_issue);
end;
$$;
revoke all on function public.admin_set_suggestion_issue(uuid, text) from public, anon, service_role;
grant execute on function public.admin_set_suggestion_issue(uuid, text) to authenticated;

-- 5. removed after 24 months ------------------------------------------------------------------------------------------------------------------------
-- Its own small daily job, like the recruitment counting's (the central retention job is behind a master switch and did not cover this table). A person
-- under a safety hold keeps theirs until the hold ends. A closed account's suggestions already go at closure (20261105120000).
create or replace function public.delete_old_platform_suggestions()
returns void
language sql
volatile
security definer
set search_path = public
as $$
  delete from public.platform_suggestions s
  where s.created_at < now() - interval '24 months' and not public.retention_any_protected(s.user_id);
$$;
revoke all on function public.delete_old_platform_suggestions() from public, anon, authenticated, service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('delete-old-suggestions') where exists (select 1 from cron.job where jobname = 'delete-old-suggestions');
    perform cron.schedule('delete-old-suggestions', '47 1 * * *', 'select public.delete_old_platform_suggestions();');
  end if;
end $$;
