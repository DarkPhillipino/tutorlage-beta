-- SAFEGUARDING PHASE 2 (PM line 187 (c)): rolled-back proof of the ten enum migrations 20261225100100 to 20261225101000.
-- scripts/run-rolled-back-test.mjs refuses enum migrations, so this file holds their statements itself (one each, copied word for word).
-- Run it as it is on dev: it always ends in an exception, so nothing is kept. A new enum value cannot be USED in the transaction that
-- adds it, so this proof only adds and reads labels; safeguarding_phase2.sql tests the behaviour with stand-in types.
do $enum$
declare
  v_before text[]; v_after text[]; v_new text[]; r text;
begin
  select array_agg(enumlabel::text order by enumsortorder) into v_before from pg_enum where enumtypid = 'public.doc_type'::regtype;
  -- 20261225100100_doc_type_certified_identity_document.sql
  execute $q$alter type public.doc_type add value if not exists 'certified_identity_document'$q$;
  -- 20261225100200_doc_type_saps_69i_report.sql
  execute $q$alter type public.doc_type add value if not exists 'saps_69i_report'$q$;
  -- 20261225100300_doc_type_saps_365_certificate.sql
  execute $q$alter type public.doc_type add value if not exists 'saps_365_certificate'$q$;
  -- 20261225100400_doc_type_huru_criminal_report.sql
  execute $q$alter type public.doc_type add value if not exists 'huru_criminal_report'$q$;
  -- 20261225100500_doc_type_government_application.sql
  execute $q$alter type public.doc_type add value if not exists 'government_application'$q$;
  -- 20261225100600_doc_type_signed_application.sql
  execute $q$alter type public.doc_type add value if not exists 'signed_application'$q$;
  -- 20261225100700_doc_type_submission_evidence.sql
  execute $q$alter type public.doc_type add value if not exists 'submission_evidence'$q$;
  -- 20261225100800_doc_type_authority_response.sql
  execute $q$alter type public.doc_type add value if not exists 'authority_response'$q$;
  -- 20261225100900_doc_type_organisation_letterhead.sql
  execute $q$alter type public.doc_type add value if not exists 'organisation_letterhead'$q$;
  -- 20261225101000_doc_type_representative_certified_id.sql
  execute $q$alter type public.doc_type add value if not exists 'representative_certified_id'$q$;
  select array_agg(enumlabel::text order by enumsortorder) into v_after from pg_enum where enumtypid = 'public.doc_type'::regtype;
  v_new := v_after[array_length(v_before, 1) + 1 :];
  r := 'SAFEGUARDING PHASE 2 ENUM PROOF (rolled back)' || E'\n'
    || 'E1 the existing ' || array_length(v_before, 1) || ' values are unchanged and first: '
    || case when v_after[1 : array_length(v_before, 1)] = v_before then 'true ok' else 'false FAIL' end || E'\n'
    || 'E2 ten values were added, in this order: ' || array_to_string(v_new, ',')
    || case when v_new = array['certified_identity_document', 'saps_69i_report', 'saps_365_certificate', 'huru_criminal_report', 'government_application',
         'signed_application', 'submission_evidence', 'authority_response', 'organisation_letterhead', 'representative_certified_id'] then ' ok' else ' FAIL' end || E'\n'
    || 'E3 proof_of_address is still a value (kept, unused): ' || case when 'proof_of_address' = any(v_after) then 'true ok' else 'false FAIL' end;
  -- running every statement a second time changes nothing ("if not exists")
  execute $q$alter type public.doc_type add value if not exists 'certified_identity_document'$q$;
  execute $q$alter type public.doc_type add value if not exists 'saps_69i_report'$q$;
  execute $q$alter type public.doc_type add value if not exists 'saps_365_certificate'$q$;
  execute $q$alter type public.doc_type add value if not exists 'huru_criminal_report'$q$;
  execute $q$alter type public.doc_type add value if not exists 'government_application'$q$;
  execute $q$alter type public.doc_type add value if not exists 'signed_application'$q$;
  execute $q$alter type public.doc_type add value if not exists 'submission_evidence'$q$;
  execute $q$alter type public.doc_type add value if not exists 'authority_response'$q$;
  execute $q$alter type public.doc_type add value if not exists 'organisation_letterhead'$q$;
  execute $q$alter type public.doc_type add value if not exists 'representative_certified_id'$q$;
  r := r || E'\n' || 'E4 running them again adds nothing: '
    || case when (select count(*) from pg_enum where enumtypid = 'public.doc_type'::regtype) = array_length(v_after, 1) then 'true ok' else 'false FAIL' end;
  raise exception '%', r;
end
$enum$;
