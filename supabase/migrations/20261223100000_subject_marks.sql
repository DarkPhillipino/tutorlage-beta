-- 2026-12-09, Recruitment standards, stage 1, part 1 of 5 (PM line 169 (b)): the per-subject mark and the 70% rule's data.
-- NOT applied: nothing is applied, committed or published until a PM publish line. Proof: supabase/tests/recruitment_marks.sql.
--
-- What this adds (all additive; Tier 1 (`tier1_academic_records`, `tier1_subjects`, Module 7) is untouched):
--   * the setting `recruitment_min_subject_pct` (70, inclusive: 70 passes, 69 fails);
--   * `tutor_subject_marks`: the mark a tutor says they got in ONE subject, the results document it rests on, and the
--     officer's verdict (pending / verified / rejected / more_documents). Several rows per tutor and subject are allowed (history);
--     the subject is the EXACT name in `subjects` (a foreign key), never a substring match;
--   * `tutor_submit_subject_mark()` (the tutor's only way in) and `admin_check_subject_mark()` (the officer's verdict, shown on the
--     admin screen beside the results document).
-- The 70% rule itself is enforced by the approval gate in 20261223100400 (a trigger on `tutor_subject_competencies`).

insert into public.system_settings (setting_key, setting_value, description) values
  ('recruitment_min_subject_pct', '70'::jsonb,
   'Minimum verified mark (%) in a subject for a tutor without a completed tertiary qualification to offer it (inclusive: 70 passes, 69 does not). Recruitment standards, 9 Dec 2026.')
on conflict (setting_key) do nothing;

create table if not exists public.tutor_subject_marks (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  subject_name text not null references public.subjects(name) on update cascade,
  mark_pct numeric(5, 2) not null check (mark_pct between 0 and 100),
  source text not null default 'matric' check (source in ('matric', 'university', 'other')),
  document_id uuid references public.tutor_verification_documents(id) on delete set null,
  status text not null default 'pending' check (status in ('pending', 'verified', 'rejected', 'more_documents')),
  checked_by uuid references public.profiles(id) on delete set null,
  checked_at timestamptz,
  check_note text,
  created_at timestamptz not null default now()
);
create index if not exists tutor_subject_marks_tutor on public.tutor_subject_marks (tutor_id, subject_name);
create index if not exists tutor_subject_marks_document on public.tutor_subject_marks (document_id);
create index if not exists tutor_subject_marks_checked_by on public.tutor_subject_marks (checked_by);
-- one open (not yet decided) mark per tutor and subject
create unique index if not exists tutor_subject_marks_one_open on public.tutor_subject_marks (tutor_id, subject_name)
  where status in ('pending', 'more_documents');

alter table public.tutor_subject_marks enable row level security;
revoke all on public.tutor_subject_marks from anon, authenticated;
grant select on public.tutor_subject_marks to authenticated;
drop policy if exists "Tutor or admin reads subject marks" on public.tutor_subject_marks;
create policy "Tutor or admin reads subject marks" on public.tutor_subject_marks for select to authenticated
  using (tutor_id = (select auth.uid()) or public.is_active_admin());

create or replace function public.recruitment_min_pct()
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select (setting_value #>> '{}')::numeric from public.system_settings where setting_key = 'recruitment_min_subject_pct'), 70);
$$;
revoke all on function public.recruitment_min_pct() from public, anon, authenticated;

-- the one place that says "this tutor has a VERIFIED mark of 70 or more in exactly this subject"
create or replace function public.subject_mark_ok(p_tutor uuid, p_subject text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.tutor_subject_marks m
    where m.tutor_id = p_tutor and m.subject_name = p_subject and m.status = 'verified'
      and m.mark_pct >= public.recruitment_min_pct()
  );
$$;
revoke all on function public.subject_mark_ok(uuid, text) from public, anon, authenticated;

-- the tutor enters a mark, with the results document it rests on (sign-up and the Teaching profile both call this)
create or replace function public.tutor_submit_subject_mark(p_subject text, p_mark_pct numeric, p_source text, p_document uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_subject text;
  v_doc_type text;
  v_id uuid;
begin
  if auth.uid() is null or not exists (select 1 from public.tutor_profiles where id = auth.uid()) then
    raise exception 'Only tutor accounts can enter a subject mark' using errcode = '42501';
  end if;
  select s.name into v_subject from public.subjects s where s.name = btrim(coalesce(p_subject, ''));
  if v_subject is null then
    raise exception 'Choose the subject from the list';
  end if;
  if p_mark_pct is null or p_mark_pct < 0 or p_mark_pct > 100 then
    raise exception 'Enter your mark as a percentage from 0 to 100';
  end if;
  if coalesce(p_source, '') not in ('matric', 'university', 'other') then
    raise exception 'Say where the mark comes from';
  end if;
  select d.document_type::text into v_doc_type from public.tutor_verification_documents d
   where d.id = p_document and d.tutor_id = auth.uid() and d.status::text <> 'rejected';
  if v_doc_type is null or v_doc_type not in ('subject_results', 'matric_certificate', 'university_transcript') then
    raise exception 'Upload your results document first, then enter the mark it shows';
  end if;
  if exists (select 1 from public.tutor_subject_marks m where m.tutor_id = auth.uid() and m.subject_name = v_subject and m.status = 'verified'
             and m.mark_pct >= public.recruitment_min_pct()) then
    raise exception 'Your % mark is already verified', v_subject;
  end if;
  -- a new entry replaces the one still waiting (the history of decided entries stays)
  delete from public.tutor_subject_marks where tutor_id = auth.uid() and subject_name = v_subject and status in ('pending', 'more_documents');
  insert into public.tutor_subject_marks (tutor_id, subject_name, mark_pct, source, document_id)
  values (auth.uid(), v_subject, round(p_mark_pct, 2), p_source, p_document)
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.tutor_submit_subject_mark(text, numeric, text, uuid) from public, anon;
grant execute on function public.tutor_submit_subject_mark(text, numeric, text, uuid) to authenticated;

-- the officer's verdict. "verified" also approves the subject the mark is for (through the approval gate) when it is 70 or more.
create or replace function public.admin_check_subject_mark(p_id uuid, p_verdict text, p_note text)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  m public.tutor_subject_marks%rowtype;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_approved integer := 0;
begin
  if not public.is_active_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.admin_role_in(array['verification_officer', 'super_admin']) then
    raise exception 'Only a verification officer or a super admin can check a mark' using errcode = '42501';
  end if;
  if p_verdict not in ('verified', 'rejected', 'more_documents') then
    raise exception 'Choose verified, rejected or more documents';
  end if;
  if p_verdict <> 'verified' and v_note is null then
    raise exception 'Say why (the tutor sees this)';
  end if;
  select * into m from public.tutor_subject_marks where id = p_id for update;
  if not found then
    raise exception 'No such mark';
  end if;
  if m.status in ('verified', 'rejected') then
    raise exception 'This mark has already been decided';
  end if;
  if p_verdict = 'verified' and m.document_id is null then
    raise exception 'The results document is missing; ask for it first';
  end if;
  update public.tutor_subject_marks
     set status = p_verdict, checked_by = auth.uid(), checked_at = now(), check_note = v_note
   where id = p_id;
  perform public.log_admin_event(case when p_verdict = 'verified' then 'tutor_approved' else 'tutor_rejected' end,
    'tutor_subject_marks', p_id,
    jsonb_build_object('kind', 'subject_mark_checked', 'verdict', p_verdict, 'tutor_id', m.tutor_id, 'subject', m.subject_name,
                       'mark_pct', m.mark_pct, 'document_id', m.document_id, 'note', v_note));
  if p_verdict = 'verified' then
    -- the subject waits in the tutor's profile; approve it now if every other rule allows (it goes through the same gate as any approval)
    v_approved := public.approve_waiting_subjects(m.tutor_id, m.subject_name,
      'Verified mark of ' || trim(to_char(m.mark_pct, 'FM990.99')) || '% in ' || m.subject_name || ' (results document checked)');
  elsif not public.profile_is_on_safety_hold(m.tutor_id) then
    insert into public.notifications (profile_id, type, title, body)
    values (m.tutor_id, 'subject_mark_checked',
            case p_verdict when 'rejected' then 'We could not accept your ' || m.subject_name || ' mark' else 'We need more for your ' || m.subject_name || ' mark' end,
            v_note || ' You can enter the mark again with the right document, or ask for an exception on your Teaching page.');
  end if;
  return v_approved;
end;
$$;
revoke all on function public.admin_check_subject_mark(uuid, text, text) from public, anon;
grant execute on function public.admin_check_subject_mark(uuid, text, text) to authenticated;
