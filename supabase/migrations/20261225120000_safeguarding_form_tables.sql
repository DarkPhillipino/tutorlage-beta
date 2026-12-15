-- SAFEGUARDING PHASE 2 (PM line 187 (c)), migration 13: what the five-step form stores.
--
-- * tutor_safeguarding_particulars: one row per tutor, saved by the server as the tutor types (autosave). Residential and postal address
--   (with "same as residential"), other names, licence, title and occupation. NO identity number field (PM line 187 (c)).
-- * safeguarding_form_fields: which particulars each pathway needs, seeded from NRSO Form 8 (J739) part 2. A field is asked only when an
--   APPROVED pathway of the current policy needs it (change order s107 "irrelevant fields not requested"). Changed only by migration.
--   NCPR Form 29 has not been obtained, so no NCPR field is configured.
-- * safeguarding_authorisation_texts: versioned authorisation wording (change order s29, s46). Version 1 is the s29 proposal, stored as
--   NEEDS_REVIEW: s29 says it must be reviewed before production use, so no tutor can accept it until a migration marks it APPROVED.
--   Changed only by migration.
-- * safeguarding_authorisations: append-only. The tutor ticks and types their full name; the text version, the time and the account are
--   stored. Never an image of a signature (PM line 187 (c)). Any wet-ink signature is a manual step in phase 3.
-- * safeguarding_correction_requests: an officer asks the tutor to correct something, or the tutor asks Tutorlage to correct verified
--   information. The officer side is a database function only in phase 2 (screens in phase 4).
--
-- RLS: the tutor reads their own; verification officers and super admins read all; no API role writes (guards below). Everything is
-- written by the SECURITY DEFINER functions of migration 14. Additive only.

-- 1. Particulars ----------------------------------------------------------------------------------------------------------------------------
create table if not exists public.tutor_safeguarding_particulars (
  tutor_id uuid primary key references public.tutor_profiles(id) on delete restrict,
  case_id uuid not null references public.safeguarding_cases(id) on delete restrict,
  title text check (title is null or title in ('Mr', 'Mrs', 'Ms', 'Miss', 'Mx', 'Dr', 'Prof', 'Rev', 'Adv')),
  occupation text check (occupation is null or char_length(occupation) between 1 and 120),
  has_other_names boolean,
  other_surnames text[] not null default '{}' check (cardinality(other_surnames) <= 10),
  aliases text[] not null default '{}' check (cardinality(aliases) <= 10),
  no_drivers_licence boolean,
  drivers_licence_number text check (drivers_licence_number is null or drivers_licence_number ~ '^[A-Za-z0-9 -]{4,30}$'),
  cell_number text check (cell_number is null or cell_number ~ '^\+?[0-9 ()-]{9,20}$'),
  telephone_number text check (telephone_number is null or telephone_number ~ '^\+?[0-9 ()-]{9,20}$'),
  residential_address jsonb check (residential_address is null or jsonb_typeof(residential_address) = 'object'),
  postal_same_as_residential boolean not null default false,
  postal_address jsonb check (postal_address is null or jsonb_typeof(postal_address) = 'object'),
  last_step integer not null default 1 check (last_step between 1 and 5),
  saved_at timestamptz not null default now(),
  submitted_at timestamptz,
  created_at timestamptz not null default now(),
  constraint tsp_licence_or_none check (not (coalesce(no_drivers_licence, false) and drivers_licence_number is not null))
);
comment on table public.tutor_safeguarding_particulars is 'Safeguarding form particulars (phase 2, PM line 187). No identity number is ever stored here. Written only by save_my_safeguarding_particulars().';

-- 2. Which particulars each pathway needs (NRSO Form 8, J739 part 2) -----------------------------------------------------------------------
create table if not exists public.safeguarding_form_fields (
  field_key text primary key,
  label text not null,
  step integer not null check (step between 1 and 5),
  -- where the value comes from: the account (shown read-only), the particulars the tutor types, a document Tutorlage reads, or a manual step
  source text not null check (source in ('account', 'particulars', 'document', 'manual')),
  -- the pathways whose application asks for it; the field is asked only when one of them is APPROVED in the current policy
  required_for text[] not null default '{}',
  optional boolean not null default false,
  sort_order integer not null,
  note text
);
comment on table public.safeguarding_form_fields is 'Form field configuration (change order s107). Seeded from NRSO Form 8 (J739) part 2; NCPR Form 29 not yet obtained. Changed only by migration.';

insert into public.safeguarding_form_fields (field_key, label, step, source, required_for, optional, sort_order, note) values
  ('title',                  'Title',                                   2, 'particulars', '{NRSO_FORM_8_ORGANISATION}', false, 10, 'J739 part 2: Title'),
  ('full_name',              'Full names and surname',                  1, 'account',     '{NRSO_FORM_8_ORGANISATION}', false, 20, 'J739 part 2. From the account; a change is a correction request.'),
  ('cell_number',            'Cell number',                             2, 'particulars', '{NRSO_FORM_8_ORGANISATION}', false, 30, 'J739 part 2. Filled in from the account.'),
  ('other_surnames',         'Any other surnames',                      2, 'particulars', '{NRSO_FORM_8_ORGANISATION}', false, 40, 'J739 part 2. Asked as one yes/no question with repeatable names (s21).'),
  ('aliases',                'Any known alias or nickname',             2, 'particulars', '{NRSO_FORM_8_ORGANISATION}', false, 50, 'J739 part 2. Same question as other surnames.'),
  ('occupation',             'Profession or trade',                     2, 'particulars', '{NRSO_FORM_8_ORGANISATION}', false, 60, 'J739 part 2'),
  ('date_of_birth',          'Date of birth',                           1, 'account',     '{NRSO_FORM_8_ORGANISATION}', false, 70, 'J739 part 2. Age is worked out from it, never typed.'),
  ('identity_number',        'Identity number or passport number',      3, 'document',    '{NRSO_FORM_8_ORGANISATION}', false, 80, 'J739 part 2. NOT a form field (PM line 187 (c)): read from the certified ID copy by Tutorlage in phase 3, never stored as text.'),
  ('drivers_licence_number', 'Driver''s licence number',                2, 'particulars', '{NRSO_FORM_8_ORGANISATION}', true,  90, 'J739 part 2. "I do not have a driver''s licence" answers it (s23).'),
  ('residential_address',    'Home address',                            2, 'particulars', '{NRSO_FORM_8_ORGANISATION}', false, 100, 'J739 part 2: Home address / last known physical address'),
  ('postal_address',         'Postal address',                          2, 'particulars', '{NRSO_FORM_8_ORGANISATION}', false, 110, 'J739 part 2: any other contact details (including postal address). "Same as residential" answers it (s22).'),
  ('telephone_number',       'Telephone number',                        2, 'particulars', '{NRSO_FORM_8_ORGANISATION}', true,  120, 'J739 part 2'),
  ('applicant_signature',    'Signature of applicant',                  4, 'manual',      '{NRSO_FORM_8_ORGANISATION}', false, 130, 'J739 page 2. Never drawn, generated or stored as an image; any wet-ink signature is a manual step in phase 3.')
on conflict (field_key) do nothing;

-- 3. Authorisation wording (change order s29, s46) -------------------------------------------------------------------------------------------
create table if not exists public.safeguarding_authorisation_texts (
  version integer primary key check (version > 0),
  title text not null,
  body text not null,
  purposes text[] not null,
  authorities text[] not null,
  pathways text[] not null,
  status text not null check (status in ('NEEDS_REVIEW', 'APPROVED', 'RETIRED')),
  approved_by text,
  approved_at timestamptz,
  approval_reference text,
  created_at timestamptz not null default now(),
  constraint sat_approved_has_approval check (status <> 'APPROVED' or (approved_by is not null and approved_at is not null and approval_reference is not null))
);
comment on table public.safeguarding_authorisation_texts is 'Versioned authorisation wording (s29, s46). A tutor may accept only an APPROVED version. Changed only by migration; an old acceptance always keeps the version it accepted.';

insert into public.safeguarding_authorisation_texts (version, title, body, purposes, authorities, pathways, status, approved_by, approved_at, approval_reference) values (1,
  'Tutorlage Safeguarding Screening Authorisation',
  -- PM line 199: the revised wording (section 2 of Tutorlage_Safeguarding_Authorisation.pdf) with the company named, and section 9 of
  -- Tutorlage_Consent_Withdrawal_Implementation.pdf in place of its consent paragraph. Approved by the CEO; it replaced the s29 draft,
  -- which was never accepted and never applied.
  E'Tutorlage is committed to maintaining a responsible and trusted learning environment for tutors, students and their families.\n\n'
  || E'Depending on the tutoring or coaching services I intend to provide and the recipients I intend to teach, I understand that additional safeguarding verification may be required.\n\n'
  || E'Authorisation for screening\nI authorise Tutorlage (Pty) Ltd (registration number 2026/791986/07) ("Tutorlage") and its authorised representatives, where permitted by law, to:\n\n'
  || E'• Collect, verify and process the personal information and supporting documentation necessary for applicable safeguarding enquiries.\n• Prepare and submit applications concerning my particulars to the Department of Justice and Constitutional Development, the Department of Social Development and other lawfully authorised screening bodies.\n• Conduct or facilitate applicable enquiries relating to the National Register for Sex Offenders (NRSO), Part B of the National Child Protection Register (NCPR) and relevant criminal background verification.\n• Receive and assess screening results where disclosure to Tutorlage is legally permitted.\n• Use the relevant verification outcomes to determine and maintain my eligibility to provide tutoring and coaching services through Tutorlage.\n\n'
  || E'Accuracy and disclosure\nI confirm that the information and documentation I provide are accurate, complete and truthful to the best of my knowledge.\n\n'
  || E'I agree to notify Tutorlage of any material changes that may affect my safeguarding status or eligibility to provide services.\n\n'
  || E'Tutoring eligibility\nI understand that incomplete safeguarding verification, failure to provide required documentation or relevant screening outcomes may result in restrictions on my teaching permissions, including restrictions on providing services to minors and other legally protected recipients.\n\n'
  || E'Privacy and confidentiality\nMy personal information and screening results will be handled confidentially, subject to lawful disclosure requirements, and processed in accordance with Tutorlage’s Privacy Policy, the Protection of Personal Information Act (POPIA) and other applicable South African legislation.\n\n'
  || E'This authorisation does not grant Tutorlage access to confidential government registers beyond what is permitted by applicable law.\n\n'
  || E'Withdrawal of consent\nWhere Tutorlage relies on my consent to process personal information for safeguarding purposes, I may withdraw that consent at any time through my account settings or by contacting Tutorlage.\n\n'
  || E'Withdrawal does not invalidate processing lawfully undertaken before withdrawal or prevent processing that remains necessary or permitted under applicable law.\n\n'
  || E'I understand that if withdrawal prevents Tutorlage from completing, renewing or lawfully relying upon required safeguarding verification, my eligibility to provide certain tutoring or coaching services may be restricted until the applicable requirements are satisfied.\n\n'
  || E'Withdrawal of screening consent does not, by itself, terminate my Tutorlage account or affect my entitlement to legitimately earned payments.\n\n'
  || E'By accepting this authorisation, I confirm that I have read and understood its contents.',
  array['NRSO_ENQUIRY', 'NCPR_ENQUIRY', 'TUTORING_ELIGIBILITY', 'CRIMINAL_BACKGROUND_VERIFICATION'],
  array['Department of Justice and Constitutional Development: National Register for Sex Offenders', 'Department of Social Development: National Child Protection Register'],
  array['NRSO_FORM_8_ORGANISATION', 'NCPR_FORM_29_ORGANISATION'],
  'APPROVED', 'CEO', timestamptz '2026-12-14 00:00:00+02', 'PM line 199, CEO 14 Dec 2026')
on conflict (version) do nothing;

-- 4. Authorisation records (append-only, s46) ---------------------------------------------------------------------------------------------
create table if not exists public.safeguarding_authorisations (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete restrict,
  case_id uuid not null references public.safeguarding_cases(id) on delete restrict,
  authorisation_version integer not null references public.safeguarding_authorisation_texts(version) on delete restrict,
  authorisation_type text not null default 'SAFEGUARDING_SCREENING' check (authorisation_type = 'SAFEGUARDING_SCREENING'),
  applicable_purposes text[] not null,
  applicable_pathways text[] not null,
  accepted_at timestamptz not null default now(),
  -- the signed-in account that accepted (the same person as tutor_id; kept apart so a later officer-assisted path cannot blur it)
  accepted_by uuid not null,
  typed_full_name text not null check (char_length(btrim(typed_full_name)) between 2 and 200),
  typed_name_matches_account boolean not null,
  signature_method text not null default 'TICKBOX_AND_TYPED_NAME' check (signature_method = 'TICKBOX_AND_TYPED_NAME'),
  signature_evidence_reference text not null,
  confirmed_read boolean not null check (confirmed_read),
  confirmed_authorise boolean not null check (confirmed_authorise),
  withdrawn_at timestamptz,
  policy_version integer not null references public.safeguarding_policy_versions(version) on delete restrict
);
comment on table public.safeguarding_authorisations is 'Append-only authorisation acceptances (s30, s46): ticks plus a typed name. Never a signature image (PM line 187 (c)).';
create index if not exists safeguarding_authorisations_tutor_idx on public.safeguarding_authorisations (tutor_id, accepted_at desc);

-- 5. Correction requests -----------------------------------------------------------------------------------------------------------------
create table if not exists public.safeguarding_correction_requests (
  id uuid primary key default gen_random_uuid(),
  tutor_id uuid not null references public.tutor_profiles(id) on delete restrict,
  case_id uuid not null references public.safeguarding_cases(id) on delete restrict,
  direction text not null check (direction in ('officer_to_tutor', 'tutor_to_officer')),
  section text not null check (section in ('personal_information', 'particulars', 'documents', 'authorisation')),
  document_type text check (document_type is null or char_length(document_type) <= 60),   -- one of the four form document types (checked by the functions)
  message text not null check (char_length(btrim(message)) between 3 and 1000),
  status text not null default 'OPEN' check (status in ('OPEN', 'ANSWERED', 'CLOSED', 'WITHDRAWN')),
  requested_by uuid not null,
  requested_at timestamptz not null default now(),
  tutor_response text check (tutor_response is null or char_length(tutor_response) <= 1000),
  responded_at timestamptz,
  closed_by uuid,
  closed_at timestamptz,
  close_note text check (close_note is null or char_length(close_note) <= 1000)
);
comment on table public.safeguarding_correction_requests is 'Correction requests between a verification officer and a tutor (phase 2: officer side is a database function only). The row is its own audit record.';
create index if not exists safeguarding_corrections_tutor_idx on public.safeguarding_correction_requests (tutor_id, status);

-- 6. Guards: no API role writes any of these; the configuration tables change only by migration ---------------------------------------------
create or replace function public.safeguarding_form_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  -- SECURITY INVOKER on purpose: current_user is then whoever runs the write. The form functions run as the owner and pass.
  if current_user in ('authenticated', 'anon', 'service_role') then
    raise exception '% is changed only through the safeguarding form functions', tg_table_name using errcode = '42501';
  end if;
  if tg_op = 'DELETE' and tg_table_name in ('safeguarding_authorisations', 'safeguarding_correction_requests', 'safeguarding_authorisation_texts', 'safeguarding_form_fields') then
    raise exception '% rows are never deleted', tg_table_name using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' and tg_table_name = 'safeguarding_authorisations' then
    -- append-only: only withdrawn_at may be set, once (the withdrawal function comes later)
    if (to_jsonb(new) - 'withdrawn_at') <> (to_jsonb(old) - 'withdrawn_at') or old.withdrawn_at is not null then
      raise exception 'an authorisation is never changed; a withdrawal only sets withdrawn_at once' using errcode = '42501';
    end if;
  end if;
  if tg_op = 'UPDATE' and tg_table_name = 'safeguarding_authorisation_texts' then
    if (new.version, new.title, new.body, new.purposes, new.authorities, new.pathways) is distinct from (old.version, old.title, old.body, old.purposes, old.authorities, old.pathways) then
      raise exception 'authorisation wording is never edited; add a new version' using errcode = '42501';
    end if;
  end if;
  if tg_op = 'UPDATE' and tg_table_name = 'safeguarding_correction_requests' then
    if (new.tutor_id, new.case_id, new.direction, new.section, new.document_type, new.message, new.requested_by, new.requested_at)
       is distinct from (old.tutor_id, old.case_id, old.direction, old.section, old.document_type, old.message, old.requested_by, old.requested_at) then
      raise exception 'a correction request keeps what was asked, by whom and when' using errcode = '42501';
    end if;
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;
revoke all on function public.safeguarding_form_guard() from public, anon, authenticated;

do $guards$
declare
  t text;
begin
  foreach t in array array['tutor_safeguarding_particulars', 'safeguarding_form_fields', 'safeguarding_authorisation_texts', 'safeguarding_authorisations', 'safeguarding_correction_requests'] loop
    execute format('drop trigger if exists %I on public.%I', t || '_guard', t);
    execute format('create trigger %I before insert or update or delete on public.%I for each row execute function public.safeguarding_form_guard()', t || '_guard', t);
    execute format('drop trigger if exists %I on public.%I', t || '_no_truncate', t);
    execute format('create trigger %I before truncate on public.%I for each statement execute function public.safeguarding_policy_events_append_only()', t || '_no_truncate', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated, service_role', t);
  end loop;
end
$guards$;

-- 7. Who reads them -------------------------------------------------------------------------------------------------------------------------
grant select on public.tutor_safeguarding_particulars, public.safeguarding_authorisations, public.safeguarding_correction_requests,
                public.safeguarding_form_fields, public.safeguarding_authorisation_texts to authenticated;

drop policy if exists "Tutor or safeguarding staff read particulars" on public.tutor_safeguarding_particulars;
create policy "Tutor or safeguarding staff read particulars" on public.tutor_safeguarding_particulars for select to authenticated
  using (tutor_id = (select auth.uid()) or public.admin_role_in(array['super_admin', 'verification_officer']));

drop policy if exists "Tutor or safeguarding staff read authorisations" on public.safeguarding_authorisations;
create policy "Tutor or safeguarding staff read authorisations" on public.safeguarding_authorisations for select to authenticated
  using (tutor_id = (select auth.uid()) or public.admin_role_in(array['super_admin', 'verification_officer']));

drop policy if exists "Tutor or safeguarding staff read corrections" on public.safeguarding_correction_requests;
create policy "Tutor or safeguarding staff read corrections" on public.safeguarding_correction_requests for select to authenticated
  using (tutor_id = (select auth.uid()) or public.admin_role_in(array['super_admin', 'verification_officer']));

-- The field list and the wording are not private: any signed-in account may read them (the form reads them through my_safeguarding_form()).
drop policy if exists "Signed-in accounts read the form fields" on public.safeguarding_form_fields;
create policy "Signed-in accounts read the form fields" on public.safeguarding_form_fields for select to authenticated using (true);
drop policy if exists "Signed-in accounts read the authorisation wording" on public.safeguarding_authorisation_texts;
create policy "Signed-in accounts read the authorisation wording" on public.safeguarding_authorisation_texts for select to authenticated using (true);
