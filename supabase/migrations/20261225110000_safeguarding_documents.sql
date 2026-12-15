-- SAFEGUARDING PHASE 2 (PM line 187 (c)), migration 12: safeguarding documents in the ONE document table (plan section 5.1, change order s6
-- "no third architecture"), the 10 MB bucket, and the rules that keep these documents out of everything that exists today.
--
-- 1. The s45 columns on tutor_verification_documents. A safeguarding document is a row WITH a case_id; every row today has none, and the
--    old sign-up path can never set one. (s45 names that already exist: storage_object_key = document_url, file_size = file_bytes,
--    review_status = status, issue_date = issued_on, uploaded_at.)
-- 2. Rows with a case are invisible to every direct read and write through the API (a RESTRICTIVE rule), so no existing list, count, screen
--    or admin page sees them; the tutor sees their own through my_safeguarding_form() and officers get theirs in phase 4. A guard trigger
--    refuses any API role (service_role too) that tries to write one, or to use a type that only exists for safeguarding.
-- 3. The onboarding stamp does not run for safeguarding rows (it only ever looks at ID, police and the third document).
-- 4. The tutor-documents bucket is raised from 5 MB to 10 MB (PM line 187 (c)). The old client path keeps its own 5 MB check.
-- 5. Files under <tutor>/safeguarding/ in that bucket: read only by the owner or a verification officer or super admin (a support agent
--    who logs an access still cannot open one); written, changed and deleted only by the server (service role), never through the API.
--
-- No foreign key points AT tutor_verification_documents (the retention job refuses any key it does not know): reused_from_document_id is
-- a plain uuid, checked by the function that sets it.
-- New enum values are compared as text only, so this file works in the transaction that added them.

-- 1. Columns (change order s45) ----------------------------------------------------------------------------------------------------------
alter table public.tutor_verification_documents
  add column if not exists case_id uuid references public.safeguarding_cases(id) on delete restrict,
  add column if not exists application_id uuid,                      -- the government application (phase 3 adds the table and the key)
  add column if not exists original_filename text,
  add column if not exists detected_mime_type text,                  -- read from the file's first bytes by the server, never from the browser
  add column if not exists sha256_checksum text,
  add column if not exists security_scan_status text,                -- 'not_scanned' until a scanner exists (plan D20)
  add column if not exists uploaded_by uuid references public.profiles(id) on delete set null,
  add column if not exists superseded_at timestamptz,
  add column if not exists retention_review_at timestamptz,
  add column if not exists reused_from_document_id uuid;             -- a file already on the account, used again (s24); no key on purpose

comment on column public.tutor_verification_documents.case_id is 'Safeguarding case (phase 2). Set only by the safeguarding functions; a row with a case is never read or written through the API.';
comment on column public.tutor_verification_documents.security_scan_status is 'not_scanned, clean, infected or failed. Phase 2 stores not_scanned (no scanner yet, plan D20).';
comment on column public.tutor_verification_documents.reused_from_document_id is 'The earlier document on this account whose file this row reuses (s24). No foreign key: the retention job refuses unknown keys.';

do $cols$
begin
  if not exists (select 1 from pg_constraint where conname = 'tvd_safeguarding_types_need_a_case') then
    alter table public.tutor_verification_documents add constraint tvd_safeguarding_types_need_a_case check (
      case_id is not null or document_type::text not in ('certified_identity_document', 'saps_69i_report', 'saps_365_certificate', 'huru_criminal_report',
        'government_application', 'signed_application', 'submission_evidence', 'authority_response', 'organisation_letterhead', 'representative_certified_id'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'tvd_safeguarding_file_facts') then
    alter table public.tutor_verification_documents add constraint tvd_safeguarding_file_facts check (
      case_id is null or reused_from_document_id is not null
      or (sha256_checksum is not null and detected_mime_type is not null and security_scan_status is not null and original_filename is not null));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'tvd_detected_mime_type') then
    alter table public.tutor_verification_documents add constraint tvd_detected_mime_type
      check (detected_mime_type is null or detected_mime_type in ('application/pdf', 'image/jpeg', 'image/png'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'tvd_sha256_shape') then
    alter table public.tutor_verification_documents add constraint tvd_sha256_shape check (sha256_checksum is null or sha256_checksum ~ '^[0-9a-f]{64}$');
  end if;
  if not exists (select 1 from pg_constraint where conname = 'tvd_scan_status') then
    alter table public.tutor_verification_documents add constraint tvd_scan_status
      check (security_scan_status is null or security_scan_status in ('not_scanned', 'clean', 'infected', 'failed'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'tvd_original_filename') then
    alter table public.tutor_verification_documents add constraint tvd_original_filename
      check (original_filename is null or (char_length(original_filename) between 1 and 255 and original_filename !~ '[/\\[:cntrl:]]'));
  end if;
end
$cols$;

create index if not exists tvd_case_idx on public.tutor_verification_documents (case_id) where case_id is not null;
create index if not exists tvd_safeguarding_active_idx on public.tutor_verification_documents (tutor_id, document_type)
  where case_id is not null and superseded_at is null;

-- The types that exist only for safeguarding (the guard below refuses them on any API write). The four a tutor may add through the form
-- are named in safeguarding_document_role() (migration 14).
create or replace function public.safeguarding_only_document_types()
returns text[]
language sql
stable
set search_path = public
as $$
  select array['certified_identity_document', 'saps_69i_report', 'saps_365_certificate', 'huru_criminal_report', 'government_application',
               'signed_application', 'submission_evidence', 'authority_response', 'organisation_letterhead', 'representative_certified_id'];
$$;
revoke all on function public.safeguarding_only_document_types() from public, anon;
grant execute on function public.safeguarding_only_document_types() to authenticated, service_role;

-- 2. Out of sight of every existing read and write -----------------------------------------------------------------------------------------
drop policy if exists "Safeguarding rows only through the safeguarding functions" on public.tutor_verification_documents;
create policy "Safeguarding rows only through the safeguarding functions" on public.tutor_verification_documents
  as restrictive for all to anon, authenticated
  using (case_id is null)
  with check (case_id is null);

create or replace function public.safeguarding_document_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  -- SECURITY INVOKER on purpose: current_user is then whoever runs the write. The safeguarding functions run as the owner and pass.
  if current_user in ('authenticated', 'anon', 'service_role') then
    if tg_op in ('UPDATE', 'DELETE') and old.case_id is not null then
      raise exception 'safeguarding documents are changed only through the safeguarding form' using errcode = '42501';
    end if;
    if tg_op in ('INSERT', 'UPDATE')
       and (new.case_id is not null or new.document_type::text = any (public.safeguarding_only_document_types())) then
      raise exception 'safeguarding documents are added only through the safeguarding form' using errcode = '42501';
    end if;
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;
revoke all on function public.safeguarding_document_guard() from public, anon, authenticated;

drop trigger if exists safeguarding_document_guard on public.tutor_verification_documents;
create trigger safeguarding_document_guard before insert or update or delete on public.tutor_verification_documents
  for each row execute function public.safeguarding_document_guard();

-- 3. The onboarding stamp: same trigger, not for safeguarding rows -----------------------------------------------------------------------
drop trigger if exists tutor_onboarding_stamp_on_document on public.tutor_verification_documents;
create trigger tutor_onboarding_stamp_on_document after insert or update on public.tutor_verification_documents
  for each row when (new.case_id is null) execute function public.tutor_onboarding_stamp_completed();

-- 4. The bucket: 10 MB a file (PM line 187 (c)) -------------------------------------------------------------------------------------------
update storage.buckets set file_size_limit = 10485760 where id = 'tutor-documents';

-- 5. Safeguarding files in storage -------------------------------------------------------------------------------------------------------
drop policy if exists "Safeguarding files: owner or safeguarding staff read" on storage.objects;
create policy "Safeguarding files: owner or safeguarding staff read" on storage.objects
  as restrictive for select to anon, authenticated
  using (bucket_id <> 'tutor-documents' or coalesce((storage.foldername(name))[2], '') <> 'safeguarding'
         or (storage.foldername(name))[1] = (select auth.uid())::text
         or public.admin_role_in(array['verification_officer', 'super_admin']));

drop policy if exists "Safeguarding files: only the server adds" on storage.objects;
create policy "Safeguarding files: only the server adds" on storage.objects
  as restrictive for insert to anon, authenticated
  with check (bucket_id <> 'tutor-documents' or coalesce((storage.foldername(name))[2], '') <> 'safeguarding');

drop policy if exists "Safeguarding files: only the server changes" on storage.objects;
create policy "Safeguarding files: only the server changes" on storage.objects
  as restrictive for update to anon, authenticated
  using (bucket_id <> 'tutor-documents' or coalesce((storage.foldername(name))[2], '') <> 'safeguarding');

drop policy if exists "Safeguarding files: only the server removes" on storage.objects;
create policy "Safeguarding files: only the server removes" on storage.objects
  as restrictive for delete to anon, authenticated
  using (bucket_id <> 'tutor-documents' or coalesce((storage.foldername(name))[2], '') <> 'safeguarding');
