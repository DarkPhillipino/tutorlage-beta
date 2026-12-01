-- SIGN-UP AUTOMATION, STAGE 2 (CEO, 28 Nov 2026; plan 00: better files). NOT APPLIED to production.
--   1. Each document keeps the storage service's own fingerprint of its file, taken when the document is added (never the browser's word).
--   2. The same file on another tutor's account is reported to the officers at once.
--   3. A file cannot be swapped: a tutor cannot point a document at another file, cannot delete a file any record uses, and a file that
--      changed since it was added cannot be accepted.
-- Apply after 20261130120000. Undo: Drake/programmer/rollbacks/20261130130000_signup_stage2_ROLLBACK.sql. Test: supabase/tests/signup_stage2.sql.

alter table public.tutor_verification_documents add column if not exists file_etag text;
alter table public.tutor_verification_documents add column if not exists file_bytes bigint;

create or replace function public.tutor_document_fingerprint()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- whatever the caller sent for these two is ignored
  if tg_op = 'UPDATE' and new.document_url is not distinct from old.document_url then
    new.file_etag := old.file_etag;
    new.file_bytes := old.file_bytes;
    return new;
  end if;
  new.file_etag := null;
  new.file_bytes := null;
  if new.document_url !~* '^https?://' then
    select o.metadata ->> 'eTag', (o.metadata ->> 'size')::bigint into new.file_etag, new.file_bytes
      from storage.objects o where o.bucket_id = 'tutor-documents' and o.name = new.document_url;
  end if;
  return new;
end;
$$;
revoke all on function public.tutor_document_fingerprint() from public, anon, authenticated;

drop trigger if exists trg_zz_tutor_document_fingerprint on public.tutor_verification_documents;
-- named to run after guard_verification_documents, which decides whether the change is allowed at all
create trigger trg_zz_tutor_document_fingerprint before insert or update on public.tutor_verification_documents
  for each row execute function public.tutor_document_fingerprint();

-- The documents already on file get theirs once (with the trigger off: it keeps the values of an unchanged address as they were).
alter table public.tutor_verification_documents disable trigger trg_zz_tutor_document_fingerprint;
update public.tutor_verification_documents d
   set file_etag = o.metadata ->> 'eTag', file_bytes = (o.metadata ->> 'size')::bigint
  from storage.objects o
 where o.bucket_id = 'tutor-documents' and o.name = d.document_url and d.file_etag is null;
alter table public.tutor_verification_documents enable trigger trg_zz_tutor_document_fingerprint;

create index if not exists tutor_verification_documents_etag_idx on public.tutor_verification_documents (file_etag) where file_etag is not null;

-- ---- 2. the same file on two accounts ------------------------------------------------------------------------------------------------------
create or replace function public.tutor_document_duplicate_alert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.file_etag is not null and exists (select 1 from public.tutor_verification_documents x
       where x.file_etag = new.file_etag and x.file_bytes = new.file_bytes and x.tutor_id <> new.tutor_id) then
    perform public.notify_active_admins('tutor_duplicate_file', 'The same file is on two tutor accounts',
      'A document just added is the same file as one on another tutor account. Open both tutors and compare before accepting either.', null);
  end if;
  return null;
exception when others then
  return null;   -- an alert must never stop an upload; the automatic checks show the same flag
end;
$$;
revoke all on function public.tutor_document_duplicate_alert() from public, anon, authenticated;

drop trigger if exists trg_tutor_document_duplicate_alert on public.tutor_verification_documents;
create trigger trg_tutor_document_duplicate_alert after insert on public.tutor_verification_documents
  for each row execute function public.tutor_document_duplicate_alert();

-- ---- 3. no swapping ----------------------------------------------------------------------------------------------------------------------
create or replace function public.tutor_document_file_lock()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user in ('authenticated', 'anon') and new.document_url is distinct from old.document_url then
    raise exception 'Add a new document instead of replacing the file of this one.' using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke all on function public.tutor_document_file_lock() from public, anon, authenticated;

drop trigger if exists trg_tutor_document_file_lock on public.tutor_verification_documents;
create trigger trg_tutor_document_file_lock before update of document_url on public.tutor_verification_documents
  for each row execute function public.tutor_document_file_lock();

-- A file that changed in storage after it was added cannot be accepted.
create or replace function public.tutor_document_unchanged_to_accept()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status::text = 'verified' and old.status::text is distinct from 'verified' and new.file_etag is not null
     and not exists (select 1 from storage.objects o where o.bucket_id = 'tutor-documents' and o.name = new.document_url and o.metadata ->> 'eTag' = new.file_etag) then
    raise exception 'file_changed: this file is not the one that was added. Reject it and ask the tutor to add the document again.';
  end if;
  return new;
end;
$$;
revoke all on function public.tutor_document_unchanged_to_accept() from public, anon, authenticated;

drop trigger if exists trg_tutor_document_unchanged_to_accept on public.tutor_verification_documents;
create trigger trg_tutor_document_unchanged_to_accept before update of status on public.tutor_verification_documents
  for each row execute function public.tutor_document_unchanged_to_accept();

-- A tutor deletes only files that no record points at (the app removes the record first, then the file).
create or replace function public.my_file_is_in_use(p_name text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select auth.uid() is not null and split_part(p_name, '/', 1) = auth.uid()::text
     and (exists (select 1 from public.tutor_verification_documents d where d.tutor_id = auth.uid() and d.document_url = p_name)
          or exists (select 1 from public.tier1_academic_records r where r.tutor_id = auth.uid() and r.document_path = p_name)
          or exists (select 1 from public.tutor_face_photos f where f.tutor_id = auth.uid() and f.path = p_name));
$$;
revoke all on function public.my_file_is_in_use(text) from public, anon, authenticated;
grant execute on function public.my_file_is_in_use(text) to authenticated;

drop policy if exists "Tutors delete own documents" on storage.objects;
create policy "Tutors delete own documents" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'tutor-documents'
    and (storage.foldername(name))[1] = (auth.uid())::text
    and not public.my_file_is_in_use(name)
    and not public.my_documents_are_kept()
  );
