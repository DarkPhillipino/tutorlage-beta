-- 2026-12-09, Recruitment standards, stage 1, part 2 of 5 (PM line 169 (h), spec section 1.3 to 1.5 and 16.1):
-- the qualification record, the "Other qualification" form and the verified-qualification exemption.
-- NOT applied until a PM publish line. Proof: supabase/tests/recruitment_qualifications.sql.
--
-- `tutor_qualifications` holds the COMPLETED qualifications a tutor claims. Only a VERIFIED, COMPLETED qualification at NQF level 5
-- (Higher Certificate) or above, confirmed by an officer, exempts the tutor from the 70% mark rule; nothing a tutor types can do that.
-- Short courses, attendance certificates, honorary degrees and unverified papers never exempt (an officer rejects them or confirms an NQF level
-- below 5). Existing VERIFIED degree-type credentials are mapped onto this table (below) and every new one is mapped as it is verified.
-- Subjects a tutor already has approved are not touched here.

create table if not exists public.tutor_qualifications (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  name text not null,
  qualification_type text not null default 'other'
    check (qualification_type in ('higher_certificate', 'diploma', 'bachelors', 'honours', 'masters', 'doctorate', 'teaching_qualification', 'other')),
  awarding_institution text,
  country text,
  completed_year smallint check (completed_year between 1950 and 2100),
  is_completed boolean not null default true,
  claimed_nqf_level smallint check (claimed_nqf_level between 1 and 10),
  confirmed_nqf_level smallint check (confirmed_nqf_level between 1 and 10),
  document_id uuid references public.tutor_verification_documents(id) on delete set null,
  equivalency_document_id uuid references public.tutor_verification_documents(id) on delete set null,
  source_credential_id uuid unique references public.tutor_credentials(id) on delete set null,
  status text not null default 'pending' check (status in ('pending', 'verified', 'rejected', 'more_documents')),
  checked_by uuid references public.profiles(id) on delete set null,
  checked_at timestamptz,
  check_note text,
  created_at timestamptz not null default now()
);
create index if not exists tutor_qualifications_tutor on public.tutor_qualifications (tutor_id, status);
create index if not exists tutor_qualifications_document on public.tutor_qualifications (document_id);
create index if not exists tutor_qualifications_equivalency on public.tutor_qualifications (equivalency_document_id);
create index if not exists tutor_qualifications_checked_by on public.tutor_qualifications (checked_by);

alter table public.tutor_qualifications enable row level security;
revoke all on public.tutor_qualifications from anon, authenticated;
grant select on public.tutor_qualifications to authenticated;
drop policy if exists "Tutor or admin reads qualifications" on public.tutor_qualifications;
create policy "Tutor or admin reads qualifications" on public.tutor_qualifications for select to authenticated
  using (tutor_id = (select auth.uid()) or public.is_active_admin());

-- the exemption, read from stored data only: a verified, completed qualification an officer confirmed at NQF 5 or higher
create or replace function public.tutor_has_exempting_qualification(p_tutor uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.tutor_qualifications q
    where q.tutor_id = p_tutor and q.status = 'verified' and q.is_completed and coalesce(q.confirmed_nqf_level, 0) >= 5
  );
$$;
revoke all on function public.tutor_has_exempting_qualification(uuid) from public, anon, authenticated;

-- the "Other qualification" form (and the ordinary one): name, institution, country, year, documents, optional evaluation paper
create or replace function public.tutor_submit_qualification(p_name text, p_type text, p_institution text, p_country text, p_year integer,
                                                             p_nqf integer, p_document uuid, p_equivalency uuid default null)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := nullif(btrim(coalesce(p_name, '')), '');
  v_id uuid;
begin
  if auth.uid() is null or not exists (select 1 from public.tutor_profiles where id = auth.uid()) then
    raise exception 'Only tutor accounts can add a qualification' using errcode = '42501';
  end if;
  if v_name is null or char_length(v_name) > 200 then
    raise exception 'Enter the name of the qualification';
  end if;
  if coalesce(p_type, '') not in ('higher_certificate', 'diploma', 'bachelors', 'honours', 'masters', 'doctorate', 'teaching_qualification', 'other') then
    raise exception 'Choose the kind of qualification';
  end if;
  if nullif(btrim(coalesce(p_institution, '')), '') is null or nullif(btrim(coalesce(p_country, '')), '') is null then
    raise exception 'Enter the awarding institution and its country';
  end if;
  if p_year is null or p_year < 1950 or p_year > extract(year from current_date)::int then
    raise exception 'Enter the year you completed it (it must be finished)';
  end if;
  if p_nqf is not null and (p_nqf < 1 or p_nqf > 10) then
    raise exception 'The NQF level is a number from 1 to 10';
  end if;
  if not exists (select 1 from public.tutor_verification_documents d where d.id = p_document and d.tutor_id = auth.uid() and d.status::text <> 'rejected') then
    raise exception 'Upload the certificate first';
  end if;
  if p_equivalency is not null and not exists (select 1 from public.tutor_verification_documents d where d.id = p_equivalency and d.tutor_id = auth.uid() and d.status::text <> 'rejected') then
    raise exception 'That evaluation document is not one of yours';
  end if;
  if exists (select 1 from public.tutor_qualifications q where q.tutor_id = auth.uid() and q.document_id = p_document and q.status in ('pending', 'more_documents')) then
    raise exception 'That certificate is already waiting to be checked';
  end if;
  insert into public.tutor_qualifications (tutor_id, name, qualification_type, awarding_institution, country, completed_year, claimed_nqf_level, document_id, equivalency_document_id)
  values (auth.uid(), v_name, p_type, btrim(p_institution), btrim(p_country), p_year, p_nqf, p_document, p_equivalency)
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.tutor_submit_qualification(text, text, text, text, integer, integer, uuid, uuid) from public, anon;
grant execute on function public.tutor_submit_qualification(text, text, text, text, integer, integer, uuid, uuid) to authenticated;

-- the officer's verdict. Verifying needs the NQF level the officer confirms (5 or more exempts; less is recorded but exempts nothing).
-- A qualification that falls away takes with it the subjects that were approved ONLY because of it (they go back to waiting).
create or replace function public.admin_check_qualification(p_id uuid, p_verdict text, p_confirmed_nqf integer, p_note text)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  q public.tutor_qualifications%rowtype;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  n integer := 0;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can check a qualification' using errcode = '42501';
  end if;
  if p_verdict not in ('verified', 'rejected', 'more_documents') then
    raise exception 'Choose verified, rejected or more documents';
  end if;
  select * into q from public.tutor_qualifications where id = p_id for update;
  if not found then
    raise exception 'No such qualification';
  end if;
  if p_verdict = 'verified' then
    if p_confirmed_nqf is null or p_confirmed_nqf < 1 or p_confirmed_nqf > 10 then
      raise exception 'Confirm the NQF level (1 to 10) the certificate shows';
    end if;
    if q.document_id is null then
      raise exception 'The certificate is missing; ask for it first';
    end if;
    if not q.is_completed then
      raise exception 'Only a completed qualification can be verified';
    end if;
  elsif v_note is null then
    raise exception 'Say why (the tutor sees this)';
  end if;
  update public.tutor_qualifications
     set status = p_verdict, checked_by = auth.uid(), checked_at = now(), check_note = v_note,
         confirmed_nqf_level = case when p_verdict = 'verified' then p_confirmed_nqf else null end
   where id = p_id;
  perform public.log_admin_event(case when p_verdict = 'verified' then 'tutor_approved' else 'tutor_rejected' end,
    'tutor_qualifications', p_id,
    jsonb_build_object('kind', 'qualification_checked', 'verdict', p_verdict, 'tutor_id', q.tutor_id, 'name', q.name,
                       'confirmed_nqf', p_confirmed_nqf, 'was', q.status, 'note', v_note));
  if p_verdict = 'verified' then
    n := public.approve_waiting_subjects(q.tutor_id, null, 'Verified completed qualification: ' || q.name);
  else
    perform public.revert_subjects_without_route(q.tutor_id);
    if not public.profile_is_on_safety_hold(q.tutor_id) then
      insert into public.notifications (profile_id, type, title, body)
      values (q.tutor_id, 'qualification_checked',
              case p_verdict when 'rejected' then 'We could not accept your qualification' else 'We need more for your qualification' end,
              coalesce(v_note, '') || ' You can send other documents, ask for a review, or qualify subject by subject with your results.');
    end if;
  end if;
  return n;
end;
$$;
revoke all on function public.admin_check_qualification(uuid, text, integer, text) from public, anon;
grant execute on function public.admin_check_qualification(uuid, text, integer, text) to authenticated;

-- ---------------------------------------------------------------------------------------------------------
-- Mapping of existing VERIFIED degree-type credentials (and, from now on, every credential as it is verified).
-- A credential counts as a completed qualification only if it is one of these codes AND its document is verified.
-- NOT mapped: student_teacher_enrolled and practicum_complete (not completed), subject_leader, exam_marker, exam_moderator_examiner
-- (not qualifications), admin_assigned (no document).
create or replace function public.map_credential_to_qualification(p_credential uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  c record;
  v_type text;
  v_nqf smallint;
  v_id uuid;
begin
  select tc.id, tc.tutor_id, tc.credential_code, tc.obtained_on, tc.verified_by, tc.verified_at, tc.document_id, d.label into c
    from public.tutor_credentials tc
    join public.credential_definitions d on d.code = tc.credential_code
    join public.tutor_verification_documents doc on doc.id = tc.document_id and doc.tutor_id = tc.tutor_id and doc.status::text = 'verified'
   where tc.id = p_credential and tc.status = 'verified'
     and tc.credential_code in ('teaching_degree', 'teaching_degree_2y', 'teaching_degree_3y', 'teaching_degree_4y',
                                'sace_registered_teacher', 'sace_fet_subject_teacher', 'higher_certificate_education');
  if not found then
    return null;
  end if;
  v_type := case when c.credential_code = 'higher_certificate_education' then 'higher_certificate' else 'teaching_qualification' end;
  v_nqf := case when c.credential_code = 'higher_certificate_education' then 5 else 7 end;
  insert into public.tutor_qualifications (tutor_id, name, qualification_type, completed_year, is_completed, claimed_nqf_level, confirmed_nqf_level,
                                           document_id, source_credential_id, status, checked_by, checked_at, check_note)
  values (c.tutor_id, c.label, v_type, extract(year from c.obtained_on)::smallint, true, v_nqf, v_nqf,
          c.document_id, c.id, 'verified', c.verified_by, coalesce(c.verified_at, now()),
          'Mapped from the verified credential "' || c.label || '" and its verified document (recruitment standards, stage 1).')
  on conflict (source_credential_id) do nothing
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.map_credential_to_qualification(uuid) from public, anon, authenticated;

create or replace function public.tutor_credential_maps_to_qualification()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status = 'verified' then
    perform public.map_credential_to_qualification(new.id);
  end if;
  return null;
exception when others then
  raise warning 'mapping credential % to a qualification failed: %', new.id, sqlerrm;   -- never stops the credential being recorded
  return null;
end;
$$;
revoke all on function public.tutor_credential_maps_to_qualification() from public, anon, authenticated;
drop trigger if exists trg_credential_maps_to_qualification on public.tutor_credentials;
create trigger trg_credential_maps_to_qualification after insert or update of status, document_id on public.tutor_credentials
  for each row execute function public.tutor_credential_maps_to_qualification();

-- the one-off mapping of what exists today
select public.map_credential_to_qualification(tc.id) from public.tutor_credentials tc where tc.status = 'verified';
