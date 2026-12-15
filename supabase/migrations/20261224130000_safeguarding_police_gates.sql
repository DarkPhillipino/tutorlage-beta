-- SAFEGUARDING PHASE 1 (PM lines 177 to 181), migration 4 of 5: the server police gates behind the switch (PM line 181 (c), plan D6).
--
-- With `safeguarding_enforcement_on` OFF every function below behaves exactly as today (the proof compares outputs before and after).
-- With it ON:
--   * police clearance leaves the sign-up and approval lists: police_clearance_problem answers null (so the approval trigger
--     enforce_tutor_documents_on_verify, my_police_clearance_status and admin_founding_entries stop asking for it), tutor_readiness
--     and tutor_onboarding_finished skip the police slot, scan_approval_problems no longer requires a police file or a police read;
--   * accepting or claiming a request, and the first-offer promo, ask safeguarding_booking_problem instead: State D or no request.
-- Nothing is removed: the police document type, its uploads, the 10-month rule at review (admin_review_document, which equals policy v1's
-- SAPS 365 rule) and the consent text stay. Each piece is replaced only where it occurs exactly as expected (else the migration fails).
-- tutor_checked_lines (the public "Police clearance checked" line) is replaced in phase 5b, not here (PM line 181 (g)).

create or replace function public.patch_function_text(p_sig regprocedure, p_marker text, p_old text[], p_new text[], p_count integer[])
returns void
language plpgsql
set search_path = public
as $$
declare
  v_def text := pg_get_functiondef(p_sig);
  i integer;
  v_found integer;
begin
  if position(p_marker in v_def) > 0 then
    return;   -- already changed
  end if;
  for i in 1 .. array_length(p_old, 1) loop
    v_found := (length(v_def) - length(replace(v_def, p_old[i], ''))) / length(p_old[i]);
    if v_found <> p_count[i] then
      raise exception 'patch of % piece %: expected % place(s), found %', p_sig::text, i, p_count[i], v_found;
    end if;
    v_def := replace(v_def, p_old[i], p_new[i]);
  end loop;
  execute v_def;
end;
$$;

-- 1. police_clearance_problem: ON, no police problem anywhere (sign-up, approval trigger, founding list, the request banner)
select public.patch_function_text('public.police_clearance_problem(uuid)'::regprocedure, 'safeguarding_enforcement_on',
  array[$p$begin
  select count(*) > 0,$p$],
  array[$p$begin
  if public.safeguarding_enforcement_on() then
    return null;   -- safeguarding ON (PM line 181): police clearance left the lists; requests ask safeguarding_booking_problem
  end if;
  select count(*) > 0,$p$],
  array[1]);

-- 2. claim_session_request and accept_session_request: the request gate
select public.patch_function_text('public.claim_session_request(uuid, uuid)'::regprocedure, 'safeguarding_booking_problem',
  array[$p$v_problem := public.police_clearance_problem(p_tutor_id);$p$],
  array[$p$v_problem := public.safeguarding_booking_problem(p_tutor_id);   -- OFF: the police check as before$p$],
  array[1]);

select public.patch_function_text('public.accept_session_request(uuid)'::regprocedure, 'safeguarding_booking_problem',
  array[$p$v_problem := public.police_clearance_problem(v_uid);$p$],
  array[$p$v_problem := public.safeguarding_booking_problem(v_uid);   -- OFF: the police check as before$p$],
  array[1]);

-- 3. promo_first_offer_ready: the first-offer promo goes only to a tutor who may take the request
select public.patch_function_text('public.promo_first_offer_ready(uuid, uuid)'::regprocedure, 'safeguarding_booking_problem',
  array[$p$and public.police_clearance_problem(p_tutor) is null$p$],
  array[$p$and public.safeguarding_booking_problem(p_tutor) is null$p$],
  array[1]);

-- 4. tutor_readiness (what admin_approve_tutor and the tutor's checklist obey): ON, no police reason. The police slot stays in v_slots,
--    so a police file still waiting is not reported as "another document" either.
select public.patch_function_text('public.tutor_readiness(uuid)'::regprocedure, 'safeguarding_enforcement_on',
  array[$p$    if not exists (select 1 from public.tutor_verification_documents x
                   where x.tutor_id = p_tutor and x.document_type::text = 'police_clearance' and x.status::text = 'verified'$p$],
  array[$p$    if not public.safeguarding_enforcement_on() and not exists (select 1 from public.tutor_verification_documents x
                   where x.tutor_id = p_tutor and x.document_type::text = 'police_clearance' and x.status::text = 'verified'$p$],
  array[1]);

-- 5. tutor_onboarding_finished: ON, sign-up is finished without a police certificate
select public.patch_function_text('public.tutor_onboarding_finished(uuid)'::regprocedure, 'safeguarding_enforcement_on',
  array[$p$      and exists (select 1 from public.tutor_verification_documents d
                  where d.tutor_id = p_tutor and d.document_type::text = 'police_clearance'$p$,
        $p$- interval '10 months')::date))$p$],
  array[$p$      and (public.safeguarding_enforcement_on() or exists (select 1 from public.tutor_verification_documents d
                  where d.tutor_id = p_tutor and d.document_type::text = 'police_clearance'$p$,
        $p$- interval '10 months')::date)))$p$],
  array[1, 1]);

-- 6. scan_approval_problems (scan approval, itself behind scan_approval_enabled): ON, no police file and no police read are required
select public.patch_function_text('public.scan_approval_problems(uuid)'::regprocedure, 'safeguarding_enforcement_on',
  array[$p$  if not exists (select 1 from public.tutor_verification_documents x
                  join public.tutor_verification_audits a$p$,
        $p$array_remove(array['identity_doc', 'police_clearance', v_third], null)$p$,
        $p$r.document_type in ('identity_doc', 'police_clearance', coalesce(v_third, ''))$p$],
  array[$p$  if not public.safeguarding_enforcement_on() and not exists (select 1 from public.tutor_verification_documents x
                  join public.tutor_verification_audits a$p$,
        $p$array_remove(array['identity_doc', case when public.safeguarding_enforcement_on() then null else 'police_clearance' end, v_third], null)$p$,
        $p$r.document_type in ('identity_doc', case when public.safeguarding_enforcement_on() then '' else 'police_clearance' end, coalesce(v_third, ''))$p$],
  array[1, 1, 1]);

drop function public.patch_function_text(regprocedure, text, text[], text[], integer[]);
