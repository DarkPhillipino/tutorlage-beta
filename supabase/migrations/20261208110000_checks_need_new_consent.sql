-- SOFTWARE CHECKS RUN ONLY FOR A TUTOR WHO ACCEPTED THE CONSENT THAT DESCRIBES THEM (PM line 126 and the PM's wording decision of 30 Nov 2026:
-- "Tutors who agreed to the earlier consent: software checks run only after a tutor accepts the new consent"). Needs 20261129100000 to 20261208100000.
-- NOT APPLIED to production.
--
-- A tutor who has not accepted it is dealt with as before, by a person:
--   * no ID number check and no name comparison is recorded, and no fact about a file (size, sharpness, hash, name or date read);
--   * the admin's check list says in one line that the checks are not run, and approval by scan never approves them;
--   * the rule "identity must be matched" does not stand in the way of a person's approval, and an officer records the birth date as before.
-- The consent is recorded by record_my_documents_consent() with the version the app shows; a version at or after the setting below counts.
-- Undo: Drake/programmer/rollbacks/20261208110000_checks_need_new_consent_ROLLBACK.sql

insert into public.system_settings (setting_key, setting_value, description) values
  ('software_checks_consent_version', '"2026-11-30"'::jsonb,
   'The first version of the tutor document consent that describes the software checks. Checks run only for a tutor who agreed to this version or a later one. Change it only with the wording.')
on conflict (setting_key) do nothing;

create or replace function public.software_checks_allowed(p_tutor uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select exists (select 1 from public.tutor_onboarding o
                  where o.tutor_id = p_tutor and o.consented_at is not null
                    and o.consent_version >= coalesce((select nullif(s.setting_value #>> '{}', '') from public.system_settings s where s.setting_key = 'software_checks_consent_version'), '2026-11-30'));
$f$;
revoke all on function public.software_checks_allowed(uuid) from public, anon, authenticated, service_role;

-- PATCHES, each in place: the old words must occur exactly once (spacing aside) or the file stops and changes nothing; a re-run is a no-op.
create or replace function public.checks_consent_patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql set search_path = public as $$
declare
  v_def text := replace(pg_get_functiondef(p_fn), E'\r\n', E'\n');
  v_new text := btrim(replace(p_new, E'\r\n', E'\n'), E' \n');
  v_find text := regexp_replace(regexp_replace(btrim(replace(p_old, E'\r\n', E'\n'), E' \n'), '([].^$*+?(){}|\\[])', '\\\1', 'g'), '\s+', '\\s+', 'g');
  v_n integer;
begin
  if position(v_new in v_def) > 0 then
    return;
  end if;
  select count(*)::integer into v_n from regexp_matches(v_def, v_find, 'g');
  if v_n <> 1 then
    raise exception 'checks consent: % : expected once, found % : %', p_fn, v_n, p_old;
  end if;
  execute regexp_replace(v_def, v_find, replace(v_new, '\', '\\'));
end;
$$;
revoke all on function public.checks_consent_patch(regprocedure, text, text) from public, anon, authenticated, service_role;

select public.checks_consent_patch('public.admin_record_identity_check(uuid,text,text,text)',
$o$  if p_source is null or p_source not in ('typed', 'barcode', 'mrz') then$o$,
$n$  if not public.software_checks_allowed(p_tutor) then  -- NEW CONSENT
    raise exception 'This tutor has not agreed to the software checks, so they are not run. A person checks the documents.' using errcode = '55000';
  end if;
  if p_source is null or p_source not in ('typed', 'barcode', 'mrz') then$n$);

select public.checks_consent_patch('public.admin_record_document_facts(uuid,jsonb)',
$o$  select o.metadata ->> 'eTag' into v_etag from storage.objects o where o.bucket_id = 'tutor-documents' and o.name = d.document_url;$o$,
$n$  if not public.software_checks_allowed(d.tutor_id) then  -- NEW CONSENT: nothing is worked out or kept about the file
    return;
  end if;
  select o.metadata ->> 'eTag' into v_etag from storage.objects o where o.bucket_id = 'tutor-documents' and o.name = d.document_url;$n$);

select public.checks_consent_patch('public.tutor_machine_check_rows(uuid)',
$o$  select * into i from public.tutor_identity_checks c where c.tutor_id = p_tutor;$o$,
$n$  if not public.software_checks_allowed(p_tutor) then  -- NEW CONSENT
    code := 'software_checks'; result := 'unknown'; document_id := null; document_type := null;
    detail := 'Not run: this tutor has not agreed to the new consent. A person checks the documents.';
    return next;
    return;
  end if;
  select * into i from public.tutor_identity_checks c where c.tutor_id = p_tutor;$n$);

select public.checks_consent_patch('public.tutor_signup_reasons(uuid,boolean,boolean)',
$o$     and not public.tutor_identity_matched(p_tutor) then$o$,
$n$     and public.software_checks_allowed(p_tutor)  -- NEW CONSENT: without it a person's check of the ID file stands, as before
     and not public.tutor_identity_matched(p_tutor) then$n$);

select public.checks_consent_patch('public.admin_set_date_of_birth(uuid,date)',
$o$if exists (select 1 from public.tutor_profiles t where t.id = p_profile) and not public.admin_role_in(array['super_admin']) then$o$,
$n$if exists (select 1 from public.tutor_profiles t where t.id = p_profile) and public.software_checks_allowed(p_profile) /* NEW CONSENT */ and not public.admin_role_in(array['super_admin']) then$n$);

drop function public.checks_consent_patch(regprocedure, text, text);
