-- SAFEGUARDING: CLOSING AN ACCOUNT (PM line 198 (b), PM decision of 14 Dec 2026).
--   At once, when the account is closed: the saved particulars (both addresses, phone numbers, licence number, occupation, other names) and the
--     correction requests are deleted.
--   Kept for 3 years after closing: the authorisation records and the case outcome (the case and its decisions). They are then deleted by the same
--     daily retention step that deletes the tutor's documents (retention_run_tutor_documents, behind the retention_jobs_enabled switch).
--   While a safety hold, an open problem report, an undelivered hand-over or an admin deferral involves the tutor (retention_person_blocked), nothing
--     is deleted. What waited at closing is deleted by a daily job once the matter is over.
-- Sits on the safeguarding migrations (20261224*, 20261225*), close_account (20261021140000) and retention_jobs (20261021150000).
-- Additive: no table or column changes. New functions, one trigger on account_closures, one pg_cron job; the three safeguarding guards gain a narrow
-- exception for DELETE; two retention functions are patched on their LIVE text (each replacement is checked to have matched exactly once).
-- UNDO: drop trigger account_closures_safeguarding; unschedule 'safeguarding-closed-accounts'; put the three guards back from their migrations;
-- remove the added lines from retention_run_tutor_documents(uuid) and retention_has_kept_records(uuid).

-- 1. The two questions ----------------------------------------------------------------------------------------------------------------------
create or replace function public.safeguarding_account_closed(p_tutor uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.account_closures c where c.profile_id = p_tutor and c.status <> 'undone')
      or exists (select 1 from public.account_tombstones t where t.profile_id = p_tutor);
$$;

-- True when the authorisation records and the case outcome may go: closed for the documents' period (3 years, never less) and nothing open.
create or replace function public.safeguarding_records_due(p_tutor uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.retention_closed_before(p_tutor, public.retention_years('retention_documents_years', 3))
     and not public.retention_person_blocked(p_tutor);
$$;

-- 2. At closing ------------------------------------------------------------------------------------------------------------------------------
create or replace function public.safeguarding_clear_closed_tutor(p_tutor uuid)
returns integer
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  n integer;
  n_all integer := 0;
begin
  if not public.safeguarding_account_closed(p_tutor) then
    return 0;
  end if;
  -- also takes the safety-hold lock, so a hold being placed at this moment is seen
  if public.retention_person_protected(p_tutor) then
    return 0;
  end if;
  delete from public.safeguarding_correction_requests where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  delete from public.tutor_safeguarding_particulars where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  return n_all;
end;
$$;

create or replace function public.safeguarding_on_account_closure()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    begin
      perform public.safeguarding_clear_closed_tutor(new.profile_id);
    exception when others then
      -- closing an account is never stopped by this; the daily job below tries again
      raise warning 'safeguarding clean-up at closing failed: %', sqlerrm;
    end;
  elsif new.status = 'undone' and old.status is distinct from 'undone' then
    -- The particulars do not come back with the account, so a case that said "information received" would no longer be true.
    update public.safeguarding_cases c set current_status = 'AWAITING_TUTOR_INFORMATION'
     where c.tutor_id = new.profile_id and c.current_status in ('INFORMATION_RECEIVED', 'AWAITING_FINGERPRINT_REPORT')
       and not exists (select 1 from public.tutor_safeguarding_particulars p where p.tutor_id = c.tutor_id);
  end if;
  return new;
end;
$$;

drop trigger if exists account_closures_safeguarding on public.account_closures;
create trigger account_closures_safeguarding after insert or update of status on public.account_closures
  for each row execute function public.safeguarding_on_account_closure();

-- 3. What had to wait at closing --------------------------------------------------------------------------------------------------------------
create or replace function public.safeguarding_clear_closed_accounts()
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  t record;
  n integer;
  n_tutors integer := 0;
  n_rows integer := 0;
  n_err integer := 0;
begin
  for t in
    select x.id from (
      select p.tutor_id as id from public.tutor_safeguarding_particulars p
      union
      select c.tutor_id from public.safeguarding_correction_requests c
    ) x
    where public.safeguarding_account_closed(x.id)
    order by x.id
  loop
    begin
      n := public.safeguarding_clear_closed_tutor(t.id);
      if n > 0 then
        n_tutors := n_tutors + 1;
        n_rows := n_rows + n;
      end if;
    exception when others then
      n_err := n_err + 1;
    end;
  end loop;
  if n_err > 0 then
    begin
      perform public.notify_active_admins('retention_error', 'Safeguarding records of closed accounts were not deleted',
        n_err || ' closed account(s) failed in safeguarding_clear_closed_accounts. It tries again tomorrow.');
    exception when others then
      null;
    end;
  end if;
  return jsonb_build_object('tutors', n_tutors, 'rows', n_rows, 'errors', n_err);
end;
$$;

-- 4. Three years after closing -------------------------------------------------------------------------------------------------------------------
-- Called for one tutor by retention_run_tutor_documents, after that tutor's documents have been deleted.
create or replace function public.safeguarding_delete_records_if_due(p_tutor uuid)
returns integer
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  n integer;
  n_all integer := 0;
begin
  if not public.safeguarding_records_due(p_tutor) then
    return 0;
  end if;
  if exists (select 1 from public.tutor_verification_documents d where d.tutor_id = p_tutor and d.case_id is not null) then
    return 0;  -- the files of a case go before the case
  end if;
  delete from public.safeguarding_correction_requests where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  delete from public.tutor_safeguarding_particulars where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  delete from public.safeguarding_authorisations where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  delete from public.safeguarding_verification_decisions where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  delete from public.safeguarding_cases where tutor_id = p_tutor;
  get diagnostics n = row_count; n_all := n_all + n;
  return n_all;
end;
$$;

-- 5. The guards: DELETE only when the facts above hold; everything else exactly as before -------------------------------------------------------
create or replace function public.safeguarding_decision_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_policy public.safeguarding_policy_versions;
begin
  -- the retention clean-up: owner code only, and only once the 3 years after closing have passed with nothing open
  if tg_op = 'DELETE' and current_user not in ('authenticated', 'anon', 'service_role') then
    if public.safeguarding_records_due(old.tutor_id) then
      return old;
    end if;
  end if;
  if tg_op <> 'INSERT' then
    raise exception 'safeguarding decisions are append-only: record a new decision that supersedes this one' using errcode = '42501';
  end if;
  -- Only SECURITY DEFINER code (running as the owner) or a migration may record a decision; never an API role directly.
  -- SECURITY INVOKER on purpose: current_user is then whoever runs the write.
  if current_user in ('authenticated', 'anon', 'service_role') then
    raise exception 'safeguarding decisions are recorded only through the case screens' using errcode = '42501';
  end if;
  if new.supersedes_id is not null and not exists (
       select 1 from public.safeguarding_verification_decisions d
        where d.id = new.supersedes_id and d.tutor_id = new.tutor_id and d.check_type = new.check_type) then
    raise exception 'a correction must supersede a decision for the same tutor and check' using errcode = '23514';
  end if;
  if new.case_id is not null and not exists (select 1 from public.safeguarding_cases c where c.id = new.case_id and c.tutor_id = new.tutor_id) then
    raise exception 'the case belongs to another tutor' using errcode = '23514';
  end if;
  if new.decision = 'VERIFIED' then
    if not exists (select 1 from public.admin_profiles a
                    where a.id = new.reviewed_by and a.is_active and a.admin_role::text in ('verification_officer', 'super_admin')) then
      raise exception 'a VERIFIED decision needs an active verification officer or super admin as reviewer' using errcode = '42501';
    end if;
    select * into v_policy from public.safeguarding_policy_versions where version = new.applicable_policy_version;
    if v_policy.status is distinct from 'APPROVED' then
      raise exception 'a VERIFIED decision must rest on an approved policy version' using errcode = '23514';
    end if;
    if new.check_type = 'CRIMINAL_BACKGROUND'
       and not (v_policy.applicable_screening_requirements #> '{CRIMINAL_BACKGROUND,accepted_evidence}') ? new.evidence_kind then
      raise exception 'policy version % does not accept % for the criminal background check', v_policy.version, new.evidence_kind using errcode = '23514';
    end if;
    if new.check_type in ('NRSO', 'NCPR') then
      if not exists (select 1 from public.safeguarding_pathways p
                      where p.policy_version_id = v_policy.id and p.pathway_type = new.pathway_type and p.status = 'APPROVED'
                        and p.register in (new.check_type, 'NRSO_AND_NCPR')) then
        raise exception 'pathway % is not approved for % under policy version %', new.pathway_type, new.check_type, v_policy.version using errcode = '23514';
      end if;
    end if;
  end if;
  return new;
end;
$$;

create or replace function public.safeguarding_case_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if current_user in ('authenticated', 'anon', 'service_role') then
    raise exception 'safeguarding cases are changed only through the case screens' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    if public.safeguarding_records_due(old.tutor_id) then
      return old;
    end if;
    raise exception 'safeguarding cases are never deleted; close them' using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' then
    if new.tutor_id <> old.tutor_id or new.internal_case_reference <> old.internal_case_reference or new.created_at <> old.created_at then
      raise exception 'a case keeps its tutor, reference and creation time' using errcode = '42501';
    end if;
    new.updated_at := now();
  end if;
  return new;
end;
$$;

create or replace function public.safeguarding_form_guard()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_may_delete boolean := true;
begin
  -- SECURITY INVOKER on purpose: current_user is then whoever runs the write. The form functions run as the owner and pass.
  if current_user in ('authenticated', 'anon', 'service_role') then
    raise exception '% is changed only through the safeguarding form functions', tg_table_name using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    -- nested on purpose: the two configuration tables have no tutor_id column
    if tg_table_name = 'safeguarding_correction_requests' then
      v_may_delete := public.safeguarding_account_closed(old.tutor_id) and not public.retention_person_blocked(old.tutor_id);
    elsif tg_table_name = 'safeguarding_authorisations' then
      v_may_delete := public.safeguarding_records_due(old.tutor_id);
    elsif tg_table_name in ('safeguarding_authorisation_texts', 'safeguarding_form_fields') then
      v_may_delete := false;
    end if;
    if not v_may_delete then
      raise exception '% rows are never deleted', tg_table_name using errcode = '42501';
    end if;
    return old;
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
  return new;
end;
$$;

-- 6. The daily retention step, patched on its live text ----------------------------------------------------------------------------------------
do $retention$
declare
  v_def text := replace(pg_get_functiondef('public.retention_run_tutor_documents(uuid)'::regprocedure), E'\r\n', E'\n');
  v_old text;
  v_new text;
  i integer;
  v_pairs text[] := array[
    'n_t1 integer := 0;',
    E'n_t1 integer := 0;\n  n_sg integer := 0;',
    'select a.tutor_id from public.tier1_academic_records a',
    E'select a.tutor_id from public.tier1_academic_records a\n      union\n      select sc.tutor_id from public.safeguarding_cases sc where public.retention_closed_before(sc.tutor_id, v_years)\n      union\n      select sd.tutor_id from public.safeguarding_verification_decisions sd where public.retention_closed_before(sd.tutor_id, v_years)',
    'get diagnostics n = row_count; n_t1 := n_t1 + n;',
    E'get diagnostics n = row_count; n_t1 := n_t1 + n;\n    -- safeguarding authorisations and case outcome: 3 years after CLOSING only, never because a tutor went quiet (PM line 198 (b))\n    n_sg := n_sg + public.safeguarding_delete_records_if_due(t.id);',
    '''tier1_academic_records'', n_t1)',
    '''tier1_academic_records'', n_t1) || case when n_sg > 0 then jsonb_build_object(''safeguarding_records'', n_sg) else ''{}''::jsonb end'
  ];
begin
  if position('safeguarding_delete_records_if_due' in v_def) > 0 then
    return;  -- already patched
  end if;
  for i in 1 .. array_length(v_pairs, 1) / 2 loop
    v_old := v_pairs[2 * i - 1];
    v_new := v_pairs[2 * i];
    if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
      raise exception 'safeguarding closing: retention_run_tutor_documents: expected % once, nothing changed', v_old;
    end if;
    v_def := replace(v_def, v_old, v_new);
  end loop;
  execute v_def;
end
$retention$;

-- The tombstone (it holds the closing date the 3 years are counted from) stays while a case or a decision exists.
do $kept$
declare
  v_def text := replace(pg_get_functiondef('public.retention_has_kept_records(uuid)'::regprocedure), E'\r\n', E'\n');
  v_old constant text := 'or exists (select 1 from public.account_closure_tasks k where k.profile_id = p_profile';
  v_new constant text := E'or exists (select 1 from public.safeguarding_cases sc where sc.tutor_id = p_profile)\n      or exists (select 1 from public.safeguarding_verification_decisions sd where sd.tutor_id = p_profile)\n      or exists (select 1 from public.account_closure_tasks k where k.profile_id = p_profile';
begin
  if position('safeguarding_cases' in v_def) > 0 then
    return;  -- already patched
  end if;
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'safeguarding closing: retention_has_kept_records: expected the closure-task line once, nothing changed';
  end if;
  execute replace(v_def, v_old, v_new);
end
$kept$;

-- 7. Rights and the daily job --------------------------------------------------------------------------------------------------------------------
revoke all on function public.safeguarding_account_closed(uuid) from public, anon, authenticated, service_role;
revoke all on function public.safeguarding_records_due(uuid) from public, anon, authenticated, service_role;
revoke all on function public.safeguarding_clear_closed_tutor(uuid) from public, anon, authenticated, service_role;
revoke all on function public.safeguarding_on_account_closure() from public, anon, authenticated, service_role;
revoke all on function public.safeguarding_clear_closed_accounts() from public, anon, authenticated, service_role;
revoke all on function public.safeguarding_delete_records_if_due(uuid) from public, anon, authenticated, service_role;
revoke all on function public.safeguarding_decision_guard() from public, anon, authenticated;
revoke all on function public.safeguarding_case_guard() from public, anon, authenticated;
revoke all on function public.safeguarding_form_guard() from public, anon, authenticated;

-- 03:20, after the 03:10 closing job and before the 03:40 retention job. Fails loudly without pg_cron, like the retention job.
do $cron$
begin
  perform cron.unschedule('safeguarding-closed-accounts') where exists (select 1 from cron.job where jobname = 'safeguarding-closed-accounts');
  perform cron.schedule('safeguarding-closed-accounts', '20 3 * * *', 'select public.safeguarding_clear_closed_accounts();');
end
$cron$;
