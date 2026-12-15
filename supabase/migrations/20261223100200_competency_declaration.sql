-- 2026-12-09, Recruitment standards, stage 1, part 3 of 5 (PM line 169 (o), spec section 2): the competency declaration, with versions.
-- NOT applied until a PM publish line. Proof: supabase/tests/recruitment_declaration.sql.
--
-- The CEO's wording is stored word for word (version 1). A tutor on the qualification route can have a subject approved only if they
-- accepted the CURRENT version, and that acceptance covers the subject and the grades. Each acceptance is a history row (who, when, which
-- version, which subject and grade selections it covered); rows are never changed or deleted. A new version (a change of text) makes
-- every earlier acceptance stop counting until the tutor accepts again; adding a subject or widening grades needs a new acceptance too.

create table if not exists public.competency_declaration_versions (
  version integer primary key check (version > 0),
  title text not null,
  intro text not null,
  heading text not null,
  body text not null,
  acknowledgement text not null,
  is_current boolean not null default false,
  published_at timestamptz not null default now()
);
create unique index if not exists competency_declaration_one_current on public.competency_declaration_versions ((true)) where is_current;

insert into public.competency_declaration_versions (version, title, intro, heading, body, acknowledgement, is_current)
values (1,
  'Select the subjects you wish to teach',
  'Choose the subjects and grade levels in which you possess sufficient knowledge and confidence to deliver accurate, effective and high-quality lessons.',
  'Your subject choices affect your performance and earning potential',
  E'As a tertiary-qualified tutor, you may select subjects based on your academic knowledge, professional experience and independent learning.\nYou are responsible for ensuring that you possess sufficient competency to teach every selected subject and grade level.\nSelecting subjects outside your areas of competency may result in poor student ratings, failure to meet level maintenance requirements, demotion, reduced earning potential or restrictions on your teaching privileges.',
  'I confirm that I possess sufficient knowledge and competency to teach my selected subjects and grade levels. I understand that poor teaching performance may result in demotion, reduced earning potential or restrictions on my teaching privileges in accordance with Tutorlage''s performance standards.',
  true)
on conflict (version) do nothing;

create table if not exists public.tutor_competency_declarations (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete cascade,
  version integer not null references public.competency_declaration_versions(version),
  accepted_at timestamptz not null default now(),
  selections jsonb not null check (jsonb_typeof(selections) = 'array' and jsonb_array_length(selections) > 0)
);
create index if not exists tutor_competency_declarations_tutor on public.tutor_competency_declarations (tutor_id, version, accepted_at desc);

alter table public.competency_declaration_versions enable row level security;
alter table public.tutor_competency_declarations enable row level security;
revoke all on public.competency_declaration_versions, public.tutor_competency_declarations from anon, authenticated;
grant select on public.competency_declaration_versions, public.tutor_competency_declarations to authenticated;
drop policy if exists "Signed-in users read declaration versions" on public.competency_declaration_versions;
create policy "Signed-in users read declaration versions" on public.competency_declaration_versions for select to authenticated using (true);
drop policy if exists "Tutor or admin reads declarations" on public.tutor_competency_declarations;
create policy "Tutor or admin reads declarations" on public.tutor_competency_declarations for select to authenticated
  using (tutor_id = (select auth.uid()) or public.is_active_admin());

-- the text the screen shows (also readable straight from the table)
create or replace function public.current_competency_declaration()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select to_jsonb(v) - 'is_current' from public.competency_declaration_versions v where v.is_current limit 1;
$$;
revoke all on function public.current_competency_declaration() from public, anon;
grant execute on function public.current_competency_declaration() to authenticated;

-- grade order helper (Grade R lowest). Exact names from `grade_levels`; null when the grade is not on the list.
create or replace function public.grade_order(p_grade text)
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select g.sort_order from public.grade_levels g where g.name = p_grade;
$$;
revoke all on function public.grade_order(text) from public, anon, authenticated;

-- does an acceptance of the CURRENT version cover exactly this subject, curriculum and grade range?
create or replace function public.declaration_covers(p_tutor uuid, p_subject text, p_curriculum text, p_min text, p_max text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.tutor_competency_declarations d
    join public.competency_declaration_versions v on v.version = d.version and v.is_current,
    lateral jsonb_array_elements(d.selections) s
    where d.tutor_id = p_tutor
      and s ->> 'subject' = p_subject
      and s ->> 'curriculum' = p_curriculum
      and public.grade_order(s ->> 'min_grade') <= public.grade_order(p_min)
      and public.grade_order(s ->> 'max_grade') >= public.grade_order(p_max)
  );
$$;
revoke all on function public.declaration_covers(uuid, text, text, text, text) from public, anon, authenticated;

-- the tutor accepts (tick box); the backend refuses without it, for any other version, or for selections that are not real subjects and grades
create or replace function public.tutor_accept_declaration(p_version integer, p_accepted boolean, p_selections jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_sel jsonb;
  v_n integer := 0;
begin
  if auth.uid() is null or not exists (select 1 from public.tutor_profiles where id = auth.uid()) then
    raise exception 'Only tutor accounts can accept the declaration' using errcode = '42501';
  end if;
  if p_accepted is distinct from true then
    raise exception 'Tick the box to confirm the declaration';
  end if;
  if not exists (select 1 from public.competency_declaration_versions where version = p_version and is_current) then
    raise exception 'The declaration has changed; read it again and confirm the new wording';
  end if;
  if p_selections is null or jsonb_typeof(p_selections) <> 'array' or jsonb_array_length(p_selections) = 0 then
    raise exception 'Choose the subjects and grades the declaration is for';
  end if;
  for v_sel in select * from jsonb_array_elements(p_selections) loop
    v_n := v_n + 1;
    if not exists (select 1 from public.subjects s where s.name = v_sel ->> 'subject')
       or coalesce(v_sel ->> 'curriculum', '') not in (select e.enumlabel from pg_enum e where e.enumtypid = 'public.curriculum_type'::regtype)
       or public.grade_order(v_sel ->> 'min_grade') is null or public.grade_order(v_sel ->> 'max_grade') is null
       or public.grade_order(v_sel ->> 'min_grade') > public.grade_order(v_sel ->> 'max_grade') then
      raise exception 'Selection % is not a subject on the list with grades in order', v_n;
    end if;
  end loop;
  -- only what the tutor chose is stored (no extra keys)
  insert into public.tutor_competency_declarations (tutor_id, version, selections)
  select auth.uid(), p_version,
         (select jsonb_agg(jsonb_build_object('subject', x ->> 'subject', 'curriculum', x ->> 'curriculum', 'min_grade', x ->> 'min_grade', 'max_grade', x ->> 'max_grade'))
            from jsonb_array_elements(p_selections) x)
  returning id into v_id;
  -- subjects waiting for this acceptance are approved now (the gate still decides)
  perform public.approve_waiting_subjects(auth.uid(), null, 'Competency declaration accepted (version ' || p_version || ')');
  return v_id;
end;
$$;
revoke all on function public.tutor_accept_declaration(integer, boolean, jsonb) from public, anon;
grant execute on function public.tutor_accept_declaration(integer, boolean, jsonb) to authenticated;
