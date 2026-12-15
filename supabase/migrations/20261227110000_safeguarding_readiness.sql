-- SAFEGUARDING PHASE 4 (CEO source s61 to s68; PM decisions D12, D13): one reading of where a tutor stands, used by the tutor's dashboard and by the
-- admin's cohort view and case screen; the officer's record of the two checks that had no door yet (criminal background and certified identity); and
-- bell notices. Everything is read from real rows: nothing is inferred and there is no "activate" button.
-- While both switches are OFF the tutor's dashboard function answers {show: false} and no notice is written, so no tutor sees any change.
-- Item statuses: done, review (with Tutorlage), authority (with a government office), action (with the tutor), not_open, not_required, problem.
-- Additive. UNDO: drop the two notice triggers and their functions, then the functions below.

create or replace function public.safeguarding_readiness(p_tutor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_caps jsonb := public.safeguarding_capabilities_for(p_tutor);
  v_form_open boolean := public.safeguarding_form_open();
  v_on boolean := public.safeguarding_enforcement_on();
  v_verified boolean;
  v_required text[];
  v_live integer := public.safeguarding_course_live();
  v_submitted boolean;
  v_bookable boolean;
  v_identity text; v_discipline text; v_training text; v_criminal text; v_nrso text; v_ncpr text;
  v_check text;
  v_decision text;
  v_app text;
  v_item text;
  v_status text;
  v_missing integer;
  v_form_total constant integer := 4;   -- personal details, addresses, documents, authorisation
  v_form_done integer := 0;
  v_missing_list text[];
  v_screen_total integer := 0;
  v_screen_done integer := 0;
  v_open_requests integer;
begin
  if v_caps is null then
    return null;
  end if;
  select coalesce(t.is_verified, false) into v_verified from public.tutor_profiles t where t.id = p_tutor;
  v_required := coalesce(array(select jsonb_array_elements_text(v_caps -> 'required_checks')), '{}');
  v_submitted := exists (select 1 from public.tutor_safeguarding_particulars p where p.tutor_id = p_tutor and p.submitted_at is not null);
  select count(*) into v_open_requests from public.safeguarding_correction_requests r
   where r.tutor_id = p_tutor and r.direction = 'officer_to_tutor' and r.status = 'OPEN';

  v_identity := case
    when v_verified then 'done'
    when exists (select 1 from public.tutor_verification_documents d where d.tutor_id = p_tutor and d.document_type::text = 'identity_doc' and d.status::text = 'verified') then 'done'
    when exists (select 1 from public.tutor_verification_documents d where d.tutor_id = p_tutor and d.document_type::text = 'identity_doc' and d.status::text = 'pending') then 'review'
    else 'action' end;
  v_discipline := case
    when exists (select 1 from public.tutor_subject_competencies s where s.tutor_id = p_tutor and s.verification_status::text = 'verified') then 'done'
    when exists (select 1 from public.tutor_subject_competencies s where s.tutor_id = p_tutor and s.verification_status::text = 'pending') then 'review'
    else 'action' end;
  v_training := case
    when v_live is null then 'not_open'
    when public.safeguarding_course_done(p_tutor) then 'done'
    else 'action' end;

  foreach v_check in array array['CRIMINAL_BACKGROUND', 'NRSO', 'NCPR'] loop
    select d.decision into v_decision from public.safeguarding_verification_decisions d
     where d.tutor_id = p_tutor and d.check_type = v_check order by d.seq desc limit 1;
    select a.status into v_app from public.safeguarding_applications a
     where a.tutor_id = p_tutor and a.register = v_check and a.status not in ('WITHDRAWN', 'REJECTED') order by a.created_at desc limit 1;
    v_item := case
      when coalesce((v_caps -> 'checks_counting' ->> v_check)::boolean, false) then 'done'
      when v_decision in ('RESTRICTED', 'INELIGIBLE') or v_app = 'CONFIDENTIAL_REVIEW' then 'problem'
      when not (v_check = any (v_required)) then 'not_required'
      when v_decision in ('ACTION_REQUIRED', 'ADDITIONAL_INFORMATION_REQUIRED', 'RENEWAL_REQUIRED') then 'action'
      when v_check = 'CRIMINAL_BACKGROUND' and exists (select 1 from public.tutor_verification_documents d
             where d.tutor_id = p_tutor and d.case_id is not null and d.superseded_at is null and d.status::text = 'pending'
               and d.document_type::text in ('saps_69i_report', 'saps_365_certificate', 'huru_criminal_report')) then 'review'
      when v_app in ('SUBMITTED', 'AWAITING_AUTHORITY') then 'authority'
      when v_app is not null or v_decision in ('DOCUMENT_SUBMITTED', 'UNDER_REVIEW') then 'review'
      when v_decision = 'AWAITING_EXTERNAL_AUTHORITY' then 'authority'
      when not v_form_open and not v_submitted then 'not_open'
      when v_check <> 'CRIMINAL_BACKGROUND' and v_submitted and v_open_requests = 0 then 'review'
      else 'action' end;
    if v_check = 'CRIMINAL_BACKGROUND' then v_criminal := v_item; elsif v_check = 'NRSO' then v_nrso := v_item; else v_ncpr := v_item; end if;
    if v_check = any (v_required) then
      v_screen_total := v_screen_total + 1;
      if v_item = 'done' then v_screen_done := v_screen_done + 1; end if;
    end if;
    v_app := null; v_decision := null;
  end loop;

  -- how far the tutor's own form is (four parts)
  v_missing_list := public.safeguarding_missing_for(p_tutor);
  v_form_done := case when not (v_missing_list && array['full_name', 'date_of_birth', 'title', 'cell_number', 'other_names', 'occupation', 'drivers_licence']) then 1 else 0 end
               + case when not (v_missing_list && array['residential_address', 'postal_address']) then 1 else 0 end
               + case when not (v_missing_list && array['certified_identity_document']) then 1 else 0 end
               + case when not (v_missing_list && array['authorisation']) then 1 else 0 end;

  v_bookable := v_verified and public.safeguarding_booking_problem(p_tutor) is null;
  v_status := case
    when v_caps ->> 'state' = 'F' then 'hold'
    when exists (select 1 from public.safeguarding_verification_decisions d
                  where d.tutor_id = p_tutor and (d.decision = 'RENEWAL_REQUIRED' or (d.decision = 'VERIFIED' and d.renewal_due_at <= now()))
                    and d.seq = (select max(x.seq) from public.safeguarding_verification_decisions x where x.tutor_id = p_tutor and x.check_type = d.check_type)) then 'renewal'
    when v_bookable then 'eligible'
    when v_caps ->> 'state' = 'C' then 'restricted'
    when not v_verified then 'preparing'
    else 'published_unavailable' end;

  return jsonb_build_object(
    'tutor_id', p_tutor,
    'enforcement_on', v_on,
    'form_open', v_form_open,
    'state', v_caps ->> 'state',
    'status', v_status,
    'bookable', v_bookable,
    'course_live', v_live is not null,
    'open_requests', v_open_requests,
    'form_submitted', v_submitted,
    'items', jsonb_build_array(
      jsonb_build_object('key', 'identity', 'status', v_identity),
      jsonb_build_object('key', 'discipline', 'status', v_discipline),
      jsonb_build_object('key', 'training', 'status', v_training),
      jsonb_build_object('key', 'criminal', 'status', v_criminal),
      jsonb_build_object('key', 'nrso', 'status', v_nrso),
      jsonb_build_object('key', 'ncpr', 'status', v_ncpr)),
    'form', jsonb_build_object('done', case when v_submitted then v_form_total else v_form_done end, 'total', v_form_total),
    'screening', jsonb_build_object('done', v_screen_done, 'total', v_screen_total));
end;
$$;
revoke all on function public.safeguarding_readiness(uuid) from public, anon, authenticated, service_role;

create or replace function public.my_safeguarding_dashboard()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null or not exists (select 1 from public.tutor_profiles t where t.id = v_me) or public.account_is_closed(v_me)
     or not (public.safeguarding_form_open() or public.safeguarding_enforcement_on() or public.safeguarding_course_live() is not null) then
    return jsonb_build_object('show', false);
  end if;
  return public.safeguarding_readiness(v_me) || jsonb_build_object('show', true);
end;
$$;
revoke all on function public.my_safeguarding_dashboard() from public, anon;
grant execute on function public.my_safeguarding_dashboard() to authenticated;

-- The cohort: one row per tutor who has a safeguarding case (test accounts have none), closed accounts left out.
create or replace function public.admin_safeguarding_cohort()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.safeguarding_require('read');
  return jsonb_build_object(
    'rows', coalesce((select jsonb_agg(public.safeguarding_readiness(c.tutor_id)
                 || jsonb_build_object('name', p.full_name, 'registered_at', p.created_at, 'case_reference', c.internal_case_reference, 'case_status', c.current_status)
                 order by p.created_at)
               from public.safeguarding_cases c join public.profiles p on p.id = c.tutor_id
              where not public.account_is_closed(c.tutor_id)), '[]'::jsonb),
    'without_case', (select count(*) from public.tutor_profiles t
                      where not public.account_is_closed(t.id) and not public.source_test_account(t.id)
                        and not exists (select 1 from public.safeguarding_cases c where c.tutor_id = t.id)));
end;
$$;
revoke all on function public.admin_safeguarding_cohort() from public, anon;
grant execute on function public.admin_safeguarding_cohort() to authenticated;

-- One tutor's case. Documents come with their storage path for the existing logged viewer; the storage rules still decide who may open each one.
create or replace function public.admin_safeguarding_case(p_tutor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_case public.safeguarding_cases%rowtype;
begin
  perform public.safeguarding_require('read');
  select * into v_case from public.safeguarding_cases c where c.tutor_id = p_tutor;
  if v_case.id is null then
    return null;
  end if;
  return jsonb_build_object(
    'readiness', public.safeguarding_readiness(p_tutor),
    'capabilities', public.safeguarding_capabilities_for(p_tutor),
    'case', jsonb_build_object('reference', v_case.internal_case_reference, 'status', v_case.current_status, 'created_at', v_case.created_at,
              'submitted_at', v_case.submitted_at, 'completed_at', v_case.completed_at),
    'tutor', (select jsonb_build_object('name', p.full_name, 'registered_at', p.created_at, 'date_of_birth', p.date_of_birth) from public.profiles p where p.id = p_tutor),
    'particulars', (select to_jsonb(x) - 'tutor_id' from public.tutor_safeguarding_particulars x where x.tutor_id = p_tutor),
    'documents', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'type', d.document_type::text, 'status', d.status::text, 'path', d.document_url, 'on_case', d.case_id is not null,
                    'superseded', d.superseded_at is not null, 'uploaded_at', to_jsonb(d) -> 'created_at') order by to_jsonb(d) ->> 'created_at' desc)
                  from public.tutor_verification_documents d
                 where d.tutor_id = p_tutor and (d.case_id is not null or d.document_type::text in ('identity_doc', 'police_clearance', 'nrso_clearance', 'child_protection_register_clearance'))), '[]'::jsonb),
    'applications', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'register', a.register, 'pathway', a.pathway_type, 'status', a.status, 'created_at', a.created_at) order by a.created_at desc)
                  from public.safeguarding_applications a where a.tutor_id = p_tutor), '[]'::jsonb),
    'decisions', coalesce((select jsonb_agg(jsonb_build_object('check', d.check_type, 'decision', d.decision, 'evidence', d.evidence_kind, 'method', d.verification_method,
                    'issuer', d.issuer, 'reason', d.reason_code, 'reviewer', (select ap.full_name from public.profiles ap where ap.id = d.reviewed_by),
                    'reviewed_at', d.reviewed_at, 'renewal_due_at', d.renewal_due_at) order by d.seq desc)
                  from public.safeguarding_verification_decisions d where d.tutor_id = p_tutor), '[]'::jsonb),
    'training', jsonb_build_object(
      'live_version', public.safeguarding_course_live(),
      'modules_done', (select count(*) from public.tutor_course_progress g join public.safeguarding_course_modules m on m.id = g.module_id
                        where g.tutor_id = p_tutor and m.course_version = public.safeguarding_course_live()),
      'modules_total', (select count(*) from public.safeguarding_course_modules m where m.course_version = public.safeguarding_course_live()),
      'attempts', coalesce((select jsonb_agg(jsonb_build_object('at', a.submitted_at, 'score', a.score, 'total', jsonb_array_length(a.items), 'passed', a.passed,
                      'critical_passed', a.critical_passed, 'version', a.course_version) order by a.submitted_at desc)
                    from public.safeguarding_assessment_attempts a where a.tutor_id = p_tutor and a.submitted_at is not null), '[]'::jsonb)),
    'history', coalesce((select jsonb_agg(h.x order by h.at desc) from (
        select r.requested_at as at, jsonb_build_object('at', r.requested_at, 'what', case when r.direction = 'officer_to_tutor' then 'Asked the tutor to check ' else 'Tutor asked for a correction to ' end
                 || replace(r.section, '_', ' '), 'status', r.status) as x
          from public.safeguarding_correction_requests r where r.tutor_id = p_tutor
        union all
        select e.at, jsonb_build_object('at', e.at, 'what', 'Application ' || replace(lower(e.action), '_', ' '), 'status', e.to_status)
          from public.safeguarding_application_events e join public.safeguarding_applications a on a.id = e.application_id where a.tutor_id = p_tutor
        union all
        select d.created_at, jsonb_build_object('at', d.created_at, 'what', 'Decision recorded: ' || replace(d.check_type, '_', ' '), 'status', d.decision)
          from public.safeguarding_verification_decisions d where d.tutor_id = p_tutor
      ) h), '[]'::jsonb));
end;
$$;
revoke all on function public.admin_safeguarding_case(uuid) from public, anon;
grant execute on function public.admin_safeguarding_case(uuid) to authenticated;

-- The officer records the two checks that have no application: criminal background and certified identity. A decision is a new row, never an edit.
create or replace function public.admin_record_safeguarding_check(p_tutor uuid, p_check text, p_outcome text, p_data jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  d jsonb := coalesce(p_data, '{}'::jsonb);
  v_case uuid;
  v_doc uuid;
  v_doc_type text;
  v_kind text;
  v_method text;
  v_issuer text;
  v_reason text;
  v_issued date;
  v_renewal timestamptz;
  v_policy integer;
begin
  perform public.safeguarding_require('decide');
  if p_check not in ('CRIMINAL_BACKGROUND', 'CERTIFIED_IDENTITY') then
    raise exception 'invalid_field: register results are recorded on their application' using errcode = '22023';
  end if;
  if p_outcome not in ('VERIFIED', 'ADDITIONAL_INFORMATION_REQUIRED', 'INELIGIBLE') then
    raise exception 'invalid_field: outcome' using errcode = '22023';
  end if;
  select c.id into v_case from public.safeguarding_cases c where c.tutor_id = p_tutor;
  if v_case is null then
    raise exception 'no_case: this tutor has no safeguarding case' using errcode = '22023';
  end if;
  if p_outcome = 'VERIFIED' and public.safeguarding_consent_blocks(p_tutor) then
    raise exception 'consent_withdrawn: this result cannot be used to approve anyone while consent is withdrawn' using errcode = '42501';
  end if;
  v_reason := public.safeguarding_field(d, 'reason', true, 120);
  v_method := public.safeguarding_field(d, 'method', p_outcome = 'VERIFIED', 500);
  v_issuer := public.safeguarding_field(d, 'issuer', p_outcome = 'VERIFIED', 120);
  v_doc := nullif(public.safeguarding_field(d, 'document_id', p_outcome = 'VERIFIED', 40), '')::uuid;
  if v_doc is not null then
    select x.document_type::text into v_doc_type from public.tutor_verification_documents x where x.id = v_doc and x.tutor_id = p_tutor and x.status::text <> 'rejected';
    if v_doc_type is null then
      raise exception 'invalid_field: document_id (not a usable document of this tutor)' using errcode = '22023';
    end if;
  end if;
  if p_outcome = 'VERIFIED' then
    if char_length(v_method) < 10 then
      raise exception 'invalid_field: method (say how you checked that it is genuine)' using errcode = '22023';
    end if;
    if p_check = 'CERTIFIED_IDENTITY' then
      if v_doc_type <> 'certified_identity_document' then
        raise exception 'invalid_field: document_id (this check needs the certified identity copy)' using errcode = '22023';
      end if;
      v_kind := 'CERTIFIED_IDENTITY_DOCUMENT';
    else
      v_kind := public.safeguarding_field(d, 'evidence_kind', true, 40);
      if v_kind not in ('SAPS_365_CERTIFICATE', 'SAPS_69I_REPORT', 'HURU_CRIMINAL_REPORT') then
        raise exception 'invalid_field: evidence_kind' using errcode = '22023';
      end if;
      -- the older police clearance file may be the certificate (PM decision D3); every other document must be of the kind named
      if not (v_doc_type = lower(v_kind) or (v_doc_type = 'police_clearance' and v_kind in ('SAPS_365_CERTIFICATE', 'SAPS_69I_REPORT'))) then
        raise exception 'invalid_field: document_id (the document is not of the kind chosen)' using errcode = '22023';
      end if;
      if v_kind = 'SAPS_365_CERTIFICATE' then
        v_issued := public.safeguarding_date_field(d, 'issued_on');
        if v_issued is null or v_issued > current_date or v_issued < current_date - interval '10 months' then
          raise exception 'invalid_field: issued_on (the certificate must be no more than 10 months old at this first review)' using errcode = '22023';
        end if;
      end if;
    end if;
    -- optional, and a date still to come (safeguarding_date_field is for dates already past)
    if coalesce(d ->> 'renewal_due_on', '') <> '' then
      begin
        v_renewal := (public.safeguarding_field(d, 'renewal_due_on', true, 10))::date::timestamptz;
      exception when others then
        raise exception 'invalid_field: renewal_due_on' using errcode = '22023';
      end;
      if v_renewal <= now() then
        raise exception 'invalid_field: renewal_due_on (must be in the future)' using errcode = '22023';
      end if;
    end if;
  end if;
  select v.version into v_policy from public.safeguarding_current_policy() v;
  insert into public.safeguarding_verification_decisions (tutor_id, case_id, check_type, decision, evidence_kind, verification_method, issuer,
      supporting_evidence_reference, reviewed_by, reviewed_at, reason_code, applicable_policy_version, renewal_due_at, supersedes_id)
  values (p_tutor, v_case, p_check, p_outcome, v_kind, v_method, v_issuer, v_doc::text, auth.uid(), now(), v_reason, v_policy, v_renewal,
      (select x.id from public.safeguarding_verification_decisions x where x.tutor_id = p_tutor and x.check_type = p_check order by x.seq desc limit 1));
end;
$$;
revoke all on function public.admin_record_safeguarding_check(uuid, text, text, jsonb) from public, anon;
grant execute on function public.admin_record_safeguarding_check(uuid, text, text, jsonb) to authenticated;

-- Bell notices (no e-mail). Written only while a safeguarding switch is on. A restriction or refusal is never described in a notice.
create or replace function public.safeguarding_notify(p_tutor uuid, p_title text, p_body text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not (public.safeguarding_form_open() or public.safeguarding_enforcement_on()) or public.account_is_closed(p_tutor) then
    return;
  end if;
  perform public.tutor_notice(p_tutor, 'safeguarding', p_title, p_body);   -- skips a tutor on a safety hold, as every tutor notice does
end;
$$;
revoke all on function public.safeguarding_notify(uuid, text, text) from public, anon, authenticated, service_role;

-- (An officer's request to check the form already writes its own notice: phase 2.)
create or replace function public.safeguarding_notify_decision()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_name text := case new.check_type when 'CRIMINAL_BACKGROUND' then 'criminal background check' when 'NRSO' then 'sex offender register check'
                      when 'NCPR' then 'child protection register check' else 'certified identity check' end;
begin
  if new.decision = 'VERIFIED' then
    perform public.safeguarding_notify(new.tutor_id, 'Safeguarding check recorded', 'Your ' || v_name || ' has been recorded.');
  elsif new.decision in ('ACTION_REQUIRED', 'ADDITIONAL_INFORMATION_REQUIRED', 'RENEWAL_REQUIRED') then
    perform public.safeguarding_notify(new.tutor_id, 'A safeguarding check needs you', 'Your ' || v_name || ' needs something more from you. Open your Teaching page, under Profile & verification.');
  else
    perform public.safeguarding_notify(new.tutor_id, 'An update on your safeguarding checks', 'There is an update on your safeguarding checks. Tutorlage will contact you.');
  end if;
  return new;
end;
$$;
create or replace function public.safeguarding_notify_application()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'SUBMITTED' and old.status is distinct from 'SUBMITTED' then
    perform public.safeguarding_notify(new.tutor_id, 'Your register enquiry was sent',
      'Tutorlage sent your ' || case new.register when 'NRSO' then 'sex offender register' else 'child protection register' end || ' enquiry. It is now with the department.');
  end if;
  return new;
end;
$$;
revoke all on function public.safeguarding_notify_decision(), public.safeguarding_notify_application() from public, anon, authenticated, service_role;
drop trigger if exists safeguarding_decision_notice on public.safeguarding_verification_decisions;
create trigger safeguarding_decision_notice after insert on public.safeguarding_verification_decisions for each row execute function public.safeguarding_notify_decision();
drop trigger if exists safeguarding_application_notice on public.safeguarding_applications;
create trigger safeguarding_application_notice after update of status on public.safeguarding_applications for each row execute function public.safeguarding_notify_application();
