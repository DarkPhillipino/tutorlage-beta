// The browser side of the recruitment standards: reads the tutor's own records and calls the database functions that write them.
// Every rule is enforced in the database; a refusal comes back as the error message and is shown as it is.
import { supabase } from './supabaseClient';
import type { DeclarationVersion, ExceptionRequest, ResultsDocument, SubjectMark, TutorQualification } from './recruitment';

type Row = Record<string, unknown>;

export async function fetchMyMarks(): Promise<SubjectMark[]> {
  const { data, error } = await supabase
    .from('tutor_subject_marks')
    .select('id, subject_name, mark_pct, source, document_id, status, check_note, created_at')
    .order('created_at', { ascending: false });
  if (error) throw error;
  return ((data ?? []) as Row[]).map((r) => ({
    id: r.id as string,
    subjectName: r.subject_name as string,
    markPct: Number(r.mark_pct),
    source: r.source as SubjectMark['source'],
    documentId: (r.document_id as string | null) ?? null,
    status: r.status as SubjectMark['status'],
    checkNote: (r.check_note as string | null) ?? null,
    createdAt: r.created_at as string,
  }));
}

export async function fetchMyQualifications(): Promise<TutorQualification[]> {
  const { data, error } = await supabase
    .from('tutor_qualifications')
    .select('id, name, qualification_type, awarding_institution, country, completed_year, claimed_nqf_level, confirmed_nqf_level, status, check_note')
    .order('created_at', { ascending: false });
  if (error) throw error;
  return ((data ?? []) as Row[]).map((r) => ({
    id: r.id as string,
    name: r.name as string,
    qualificationType: r.qualification_type as string,
    awardingInstitution: (r.awarding_institution as string | null) ?? null,
    country: (r.country as string | null) ?? null,
    completedYear: (r.completed_year as number | null) ?? null,
    claimedNqfLevel: (r.claimed_nqf_level as number | null) ?? null,
    confirmedNqfLevel: (r.confirmed_nqf_level as number | null) ?? null,
    status: r.status as TutorQualification['status'],
    checkNote: (r.check_note as string | null) ?? null,
  }));
}

export async function fetchMyExceptionRequests(): Promise<ExceptionRequest[]> {
  const { data, error } = await supabase
    .from('subject_exception_requests')
    .select('id, subject_name, curriculum, min_grade_level, max_grade_level, explanation, status, decision_reason, granted_min_grade, granted_max_grade')
    .order('submitted_at', { ascending: false });
  if (error) throw error;
  return ((data ?? []) as Row[]).map((r) => ({
    id: r.id as string,
    subjectName: r.subject_name as string,
    curriculum: r.curriculum as string,
    minGradeLevel: r.min_grade_level as string,
    maxGradeLevel: r.max_grade_level as string,
    explanation: r.explanation as string,
    status: r.status as ExceptionRequest['status'],
    decisionReason: (r.decision_reason as string | null) ?? null,
    grantedMinGrade: (r.granted_min_grade as string | null) ?? null,
    grantedMaxGrade: (r.granted_max_grade as string | null) ?? null,
  }));
}

// The tutor's own documents that can carry a mark or a qualification (results, certificates, transcripts, letters).
export async function fetchMyEvidenceDocuments(tutorId: string): Promise<ResultsDocument[]> {
  const { data, error } = await supabase
    .from('tutor_verification_documents')
    .select('id, document_type, uploaded_at, status')
    .eq('tutor_id', tutorId)
    .order('uploaded_at', { ascending: false });
  if (error) throw error;
  return ((data ?? []) as Row[]).map((r) => ({
    id: r.id as string,
    documentType: r.document_type as string,
    uploadedAt: r.uploaded_at as string,
    status: r.status as string,
  }));
}

export async function fetchCurrentDeclaration(): Promise<DeclarationVersion | null> {
  const { data, error } = await supabase.rpc('current_competency_declaration');
  if (error) throw error;
  const r = (Array.isArray(data) ? data[0] : data) as Row | null | undefined;
  if (!r) return null;
  return {
    version: Number(r.version),
    title: r.title as string,
    intro: r.intro as string,
    heading: r.heading as string,
    body: r.body as string,
    acknowledgement: r.acknowledgement as string,
  };
}

export async function submitSubjectMark(subject: string, markPct: number, source: string, documentId: string): Promise<void> {
  const { error } = await supabase.rpc('tutor_submit_subject_mark', { p_subject: subject, p_mark_pct: markPct, p_source: source, p_document: documentId });
  if (error) throw error;
}

export async function submitQualification(q: {
  name: string;
  type: string;
  institution: string;
  country: string;
  year: number;
  nqf: number | null;
  documentId: string;
  equivalencyDocumentId: string | null;
}): Promise<void> {
  const { error } = await supabase.rpc('tutor_submit_qualification', {
    p_name: q.name,
    p_type: q.type,
    p_institution: q.institution,
    p_country: q.country,
    p_year: q.year,
    p_nqf: q.nqf,
    p_document: q.documentId,
    p_equivalency: q.equivalencyDocumentId,
  });
  if (error) throw error;
}

export async function acceptDeclaration(
  version: number,
  selections: { subject: string; curriculum: string; min_grade: string; max_grade: string }[]
): Promise<void> {
  const { error } = await supabase.rpc('tutor_accept_declaration', { p_version: version, p_accepted: true, p_selections: selections });
  if (error) throw error;
}

export async function submitSubjectException(r: {
  subject: string;
  curriculum: string;
  minGrade: string;
  maxGrade: string;
  explanation: string;
  documentIds: string[];
}): Promise<void> {
  const { error } = await supabase.rpc('tutor_submit_subject_exception', {
    p_subject: r.subject,
    p_curriculum: r.curriculum,
    p_min_grade: r.minGrade,
    p_max_grade: r.maxGrade,
    p_explanation: r.explanation,
    p_documents: r.documentIds,
  });
  if (error) throw error;
}

export async function stopOfferingSubject(competencyId: string): Promise<void> {
  const { error } = await supabase.rpc('tutor_stop_offering', { p_competency: competencyId });
  if (error) throw error;
}
