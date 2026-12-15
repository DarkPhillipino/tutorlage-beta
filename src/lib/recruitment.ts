// Recruitment standards, stage 1 (CEO, 9 Dec 2026): a tutor's subject is approved by a verified mark of 70% or more in that exact subject,
// by a verified completed tertiary qualification plus the competency declaration, or by an exception request an officer approves.
// The database enforces all of it (migrations 20261223100000 to 20261223100400); this file only talks to it and words what it says.
// The pure helpers at the top use no browser or Supabase code, so scripts/dev/recruitment-test.ts runs them directly.

// Tutorlage offers lessons for Grade R to Grade 12 only: the grade boxes and the curriculum box show nothing else.
export function isSchoolGrade(name: string): boolean {
  const m = /^Grade (R|\d{1,2})$/.exec(name.trim());
  if (!m) return false;
  return m[1] === 'R' || Number(m[1]) <= 12;
}

export const SCHOOL_CURRICULA: { value: string; label: string }[] = [
  { value: 'caps', label: 'CAPS' },
  { value: 'ieb', label: 'IEB' },
  { value: 'cambridge', label: 'Cambridge' },
  { value: 'primary_caps', label: 'Primary CAPS' },
  { value: 'other', label: 'Other' },
];

export type CheckStatus = 'pending' | 'verified' | 'rejected' | 'more_documents';

export interface SubjectMark {
  id: string;
  subjectName: string;
  markPct: number;
  source: 'matric' | 'university' | 'other';
  documentId: string | null;
  status: CheckStatus;
  checkNote: string | null;
  createdAt: string;
}

export interface TutorQualification {
  id: string;
  name: string;
  qualificationType: string;
  awardingInstitution: string | null;
  country: string | null;
  completedYear: number | null;
  claimedNqfLevel: number | null;
  confirmedNqfLevel: number | null;
  status: CheckStatus;
  checkNote: string | null;
}

export interface ExceptionRequest {
  id: string;
  subjectName: string;
  curriculum: string;
  minGradeLevel: string;
  maxGradeLevel: string;
  explanation: string;
  status: 'submitted' | 'more_info_requested' | 'approved' | 'rejected' | 'withdrawn';
  decisionReason: string | null;
  grantedMinGrade: string | null;
  grantedMaxGrade: string | null;
}

export interface DeclarationVersion {
  version: number;
  title: string;
  intro: string;
  heading: string;
  body: string;
  acknowledgement: string;
}

export interface ResultsDocument {
  id: string;
  documentType: string;
  uploadedAt: string;
  status: string;
}

export const MIN_MARK_PCT = 70;

// What the tutor is told about a verified mark.
export function markLine(m: Pick<SubjectMark, 'markPct' | 'status' | 'checkNote'>, minPct = MIN_MARK_PCT): string {
  const pct = `${Number(m.markPct)}%`;
  if (m.status === 'verified') return m.markPct >= minPct ? `${pct} checked: this subject can be approved.` : `${pct} checked: below the ${minPct}% needed.`;
  if (m.status === 'rejected') return `${pct} was not accepted.${m.checkNote ? ` ${m.checkNote}` : ''}`;
  if (m.status === 'more_documents') return `${pct}: Tutorlage needs more from you.${m.checkNote ? ` ${m.checkNote}` : ''}`;
  return `${pct} is waiting for Tutorlage to check it against your results document.`;
}

// The mark to show for a subject: the open entry if there is one, else the latest decided one.
export function markForSubject(marks: SubjectMark[], subject: string): SubjectMark | null {
  const mine = marks.filter((m) => m.subjectName === subject);
  if (mine.length === 0) return null;
  const open = mine.find((m) => m.status === 'pending' || m.status === 'more_documents');
  if (open) return open;
  return [...mine].sort((a, b) => b.createdAt.localeCompare(a.createdAt))[0];
}

export function hasPassingMark(marks: SubjectMark[], subject: string, minPct = MIN_MARK_PCT): boolean {
  return marks.some((m) => m.subjectName === subject && m.status === 'verified' && m.markPct >= minPct);
}

// Marks are percentages: whole numbers or up to two decimals, 0 to 100.
export function markProblem(text: string): string | null {
  const t = text.trim().replace(',', '.');
  if (!t) return 'Enter the mark your results document shows.';
  if (!/^\d{1,3}(\.\d{1,2})?$/.test(t)) return 'Enter your mark as a percentage, for example 74 or 74.5.';
  const n = Number(t);
  if (n < 0 || n > 100) return 'Enter your mark as a percentage from 0 to 100.';
  return null;
}

export function explanationProblem(text: string): string | null {
  const n = text.trim().length;
  if (n < 30) return 'Tell us a little more: 30 characters or more.';
  if (n > 2000) return 'Keep it to 2000 characters.';
  return null;
}

export function exceptionStatusLine(r: Pick<ExceptionRequest, 'status' | 'decisionReason' | 'grantedMinGrade' | 'grantedMaxGrade'>): string {
  switch (r.status) {
    case 'submitted':
      return 'Your request is with Tutorlage. We will reply here.';
    case 'more_info_requested':
      return `Tutorlage needs more from you.${r.decisionReason ? ` ${r.decisionReason}` : ''}`;
    case 'approved':
      return `Approved for ${r.grantedMinGrade} to ${r.grantedMaxGrade}.`;
    case 'rejected':
      return `Not approved.${r.decisionReason ? ` ${r.decisionReason}` : ''}`;
    default:
      return 'You withdrew this request.';
  }
}
