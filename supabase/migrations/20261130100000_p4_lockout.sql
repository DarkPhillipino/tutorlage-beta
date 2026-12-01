-- Migration B as prepared on 28 Nov 2026 (Project manager/PM log/Monday work), unchanged below this line.
-- MIGRATION B (P4 lockout). Prepared Sat 28 Nov 2026 by the Programmer for the PM. NOT APPLIED. NOT RUN.
--
-- What it does: a signed-in admin can no longer decide a verification by editing tables. Only the database functions can.
--   1. tutor_profiles: a direct API change of is_verified, onboarding_status or verified_at by an admin is refused
--      (verified_at alone is silently kept as it was: the older tutor_funnel_stamps trigger resets it first).
--   2. tutor_verification_documents: a direct API change by an admin of status, admin_notes, reviewed_at, issued_on,
--      document_type, document_url or tutor_id is refused; a row an admin inserts always starts as 'pending'.
--   3. tutor_verification_audits: the direct admin INSERT policy is dropped. Only admin_review_document writes audit lines.
-- Not held by this (unchanged): admin_approve_tutor, admin_reject_tutor, admin_review_document and every other
-- SECURITY DEFINER function (they run as the owner), the server key, cron jobs, the owner in the SQL editor, and
-- everything a tutor who is not an admin does.
--
-- Source: no SQL for B existed before this file. Rebuilt from reports/2026-11-23-p4-step-1.md section 4 and
-- backups/2026-11-23-p4-slice-a/old-texts.sql, and written against the production definitions read on 28 Nov about 05:07 SAST
-- (the two function bodies are byte-for-byte the 23 Nov backup).
--
-- How to apply: FIRST run migration-B-rehearsal.sql (whole file, one call) and get no error. THEN apply this whole file
-- as ONE migration named p4_lockout (Supabase apply_migration). It stops itself if production has changed.
-- Undo: migration-B-undo.sql.

-- 0. Stop if production is not what this file was written against.
do $pre$
declare v text;
begin
  select string_agg(w.fn || ' is ' || coalesce(md5(pg_get_functiondef(p.oid)), 'missing'), ', ') into v
  from (values
    ('tutor_profiles_admin_columns', '31c3c6b1b5a4e837c2fbd848bf167bfc'),
    ('guard_verification_documents', 'b039483d40d0c5bab04a5a34ead84927'),
    ('admin_approve_tutor',          'd55cf56287ea2c3504f04faf00698b02'),
    ('admin_reject_tutor',           '5d1beb7158adba5858462707a817060c'),
    ('admin_review_document',        'e5a82f51063ca27f1d93a96d6203b820'),
    ('tutor_readiness',              '9c8d017d637f4cf988e369aab138e13c')
  ) w(fn, want)
  left join pg_proc p on p.pronamespace = 'public'::regnamespace and p.proname = w.fn
  where p.oid is null or md5(pg_get_functiondef(p.oid)) <> w.want;
  if v is not null then
    raise exception 'Migration B stopped: these definitions changed since it was written: %', v;
  end if;
  if (select count(*) from pg_policies where schemaname = 'public' and tablename = 'tutor_verification_audits' and cmd in ('INSERT', 'ALL')) <> 1
     or not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'tutor_verification_audits'
                    and policyname = 'Verification staff add audits' and cmd = 'INSERT') then
    raise exception 'Migration B stopped: the insert policies on tutor_verification_audits are not the ones expected (already applied?)';
  end if;
end $pre$;

-- 1. tutor_profiles
create or replace function public.tutor_profiles_admin_columns()
 returns trigger
 language plpgsql
 set search_path to 'public'
as $function$
begin
  -- Only a call made through the API is held (the owner, SECURITY DEFINER functions and the server key are not). A tutor's own edit is held
  -- by guard_tutor_profiles; this is the same list for an admin's edit.
  if current_user not in ('authenticated', 'anon') or not public.is_active_admin() then
    return new;
  end if;
  -- Migration B: approval is decided by admin_approve_tutor and admin_reject_tutor only (they run as the owner, so they pass the test above).
  if (new.is_verified, new.onboarding_status, new.verified_at) is distinct from (old.is_verified, old.onboarding_status, old.verified_at) then
    raise exception 'Approval is decided with Approve or Reject on the tutor''s page; it cannot be edited directly'
      using errcode = '42501';
  end if;
  if (new.id, new.created_at, new.current_tier_id, new.current_sub_tier_id, new.credential_floor_sub_tier_id, new.total_completed_hours,
      new.avg_rating, new.total_reviews_count, new.repeat_student_rate_pct, new.avg_grade_uplift_pct, new.qualified_uplift_students_count,
      new.total_sessions_completed, new.fast_track_status)
     is distinct from
     (old.id, old.created_at, old.current_tier_id, old.current_sub_tier_id, old.credential_floor_sub_tier_id, old.total_completed_hours,
      old.avg_rating, old.total_reviews_count, old.repeat_student_rate_pct, old.avg_grade_uplift_pct, old.qualified_uplift_students_count,
      old.total_sessions_completed, old.fast_track_status) then
    raise exception 'Level, hours, rating and review figures are worked out by Tutorlage; use Assign a level on the tutor''s page'
      using errcode = '42501';
  end if;
  return new;
end;
$function$;

-- 2. tutor_verification_documents
create or replace function public.guard_verification_documents()
 returns trigger
 language plpgsql
 set search_path to 'public'
as $function$
begin
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  -- Migration B: an admin signed in through the API cannot decide a document or change what was reviewed; admin_review_document does that
  -- (it runs as the owner, so it passes the test above). An admin who is also a tutor adds and removes their own files like any tutor.
  if public.is_active_admin() then
    if tg_op = 'INSERT' then
      new.status := 'pending';
      new.admin_notes := null;
      new.reviewed_at := null;
      return new;
    end if;
    if (new.status, new.admin_notes, new.reviewed_at, new.issued_on, new.document_type, new.document_url, new.tutor_id)
       is distinct from
       (old.status, old.admin_notes, old.reviewed_at, old.issued_on, old.document_type, old.document_url, old.tutor_id) then
      raise exception 'A document is decided with Verify or Reject on the tutor''s page; its file, kind, date and decision cannot be edited directly'
        using errcode = '42501';
    end if;
    return new;
  end if;
  -- A stored file must sit in the tutor's own folder (a web address is allowed: proof of experience can be a link).
  if (tg_op = 'INSERT' or new.document_url is distinct from old.document_url)
     and new.document_url !~* '^https?://'
     and (split_part(new.document_url, '/', 1) <> new.tutor_id::text or new.document_url like '%..%') then
    raise exception 'A document must be uploaded to your own folder' using errcode = '42501';
  end if;
  if tg_op = 'INSERT' then
    new.status := 'pending';
    new.admin_notes := null;
    new.reviewed_at := null;
    return new;
  end if;
  if new.tutor_id is distinct from old.tutor_id then
    raise exception 'A document can''t be moved to another tutor' using errcode = '42501';
  end if;
  if new.document_url is distinct from old.document_url then
    new.status := 'pending';
    new.admin_notes := null;
    new.reviewed_at := null;
    return new;
  end if;
  if (new.status, new.admin_notes, new.reviewed_at) is distinct from (old.status, old.admin_notes, old.reviewed_at) then
    raise exception 'Only Tutorlage can review documents' using errcode = '42501';
  end if;
  return new;
end;
$function$;

-- 3. tutor_verification_audits
drop policy "Verification staff add audits" on public.tutor_verification_audits;
