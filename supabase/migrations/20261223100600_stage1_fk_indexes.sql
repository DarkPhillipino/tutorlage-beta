-- Three foreign keys of stage 1 had no index that starts with their column (the fk_indexes test, PM line 174 (d)). Additive only: three indexes, nothing else.
-- tutor_subject_marks.subject_name and subject_exception_requests.subject_name point at subjects(name) (an update there cascades, so the lookup must be cheap);
-- tutor_competency_declarations.version points at competency_declaration_versions(version).
create index if not exists tutor_subject_marks_subject on public.tutor_subject_marks (subject_name);
create index if not exists subject_exception_requests_subject on public.subject_exception_requests (subject_name);
create index if not exists tutor_competency_declarations_version on public.tutor_competency_declarations (version);
