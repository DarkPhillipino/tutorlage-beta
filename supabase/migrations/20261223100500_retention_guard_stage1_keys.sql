-- 9 Dec 2026 (recruitment standards, stage 1 defect found by the old wallet_edges suite, PM line 171): the daily retention job's tutor_documents category
-- refuses to run once stage 1 is applied, because stage 1 added three foreign keys that point at tutor_verification_documents and the job's allow-list does
-- not know them: tutor_qualifications.document_id, tutor_qualifications.equivalency_document_id and tutor_subject_marks.document_id. All three are
-- "on delete set null", so the job deleting an old document only clears the link and never deletes a mark or a qualification.
-- Made on the LIVE text of retention_run_tutor_documents(uuid) (so nothing else in it can drift; the older migrations that added their own keys are kept),
-- checked to have really changed something. It still refuses any OTHER new key (a cascading one would silently delete more than we mean to).
-- Additive: no table, column or setting changes. Running it twice changes nothing.
-- UNDO: restore the allow-list text without the three keys named above.
do $retention$
declare
  v_def text := replace(pg_get_functiondef('public.retention_run_tutor_documents(uuid)'::regprocedure), E'\r\n', E'\n');
  v_old constant text := '''tutor_verification_audits.document_id:c''';
  v_new constant text := '''tutor_verification_audits.document_id:c'', ''tutor_qualifications.document_id:n'', ''tutor_qualifications.equivalency_document_id:n'', ''tutor_subject_marks.document_id:n''';
begin
  if position('tutor_subject_marks.document_id' in v_def) > 0 then
    return;  -- already patched
  end if;
  if (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old) <> 1 then
    raise exception 'retention_run_tutor_documents: expected the old link list once, nothing changed';
  end if;
  execute replace(v_def, v_old, v_new);
end
$retention$;
