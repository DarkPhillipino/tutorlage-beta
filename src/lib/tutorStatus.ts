import type { SupabaseClient } from '@supabase/supabase-js';

// What the database says is still between a tutor and approval (my_verification_checklist, the same list the officer's Approve button obeys),
// in plain words, split into what the tutor must do and what Tutorlage is doing. No screen showed it before (sign-up check of 28 Nov 2026).
export interface TutorStatus {
  verified: boolean;
  todo: string[];
  waiting: string[];
}

const LABELS: Record<string, string> = {
  identity_doc: 'ID or passport',
  police_clearance: 'police clearance certificate',
  subject_results: 'proof of results',
  proof_of_experience: 'proof of experience',
  teaching_qualification: 'teaching qualification or proof of study',
  university_transcript: 'university transcript',
  matric_certificate: 'matric certificate',
  practicum_letter: 'practicum letter',
  sace_certificate: 'SACE certificate',
  marking_appointment_letter: 'marking letter',
};

export function statusFrom(reasons: string[], track: string | null): { todo: string[]; waiting: string[] } {
  const third = track === 'experienced' ? 'proof of your experience' : 'proof of your results';
  const todo: string[] = [];
  const waiting: string[] = [];
  for (const reason of reasons) {
    const [code, detail] = reason.split(':');
    if (code === 'dob_missing') todo.push('Add your date of birth.');
    else if (code === 'under_18') todo.push('Tutors must be 18 or older. Write to support@tutorlage.com if your date of birth is wrong.');
    else if (code === 'no_track') todo.push('Choose beginner or experienced tutor.');
    else if (code === 'no_consent') todo.push('Agree to the document consent.');
    else if (code === 'identity_missing') todo.push('Upload your ID or passport.');
    else if (code === 'police_missing') todo.push('Upload your police check document (SAPS 69(i) fingerprint report or police clearance certificate).');
    else if (code === 'police_expired') todo.push('Your police check document (SAPS 69(i) fingerprint report or police clearance certificate) is too old. Upload a newer one.');
    else if (code === 'third_doc_missing') todo.push(`Upload ${third}.`);
    else if (code === 'study_proof_missing') todo.push('Upload proof that you are studying to teach.');
    else if (code === 'identity_not_verified') waiting.push('Your ID or passport is waiting to be checked.');
    else if (code === 'police_not_verified') waiting.push('Your police clearance certificate is waiting to be checked.');
    else if (code === 'third_doc_not_verified') waiting.push(`Your ${third.replace('proof of your', 'proof of')} is waiting to be checked.`);
    else if (code === 'study_proof_not_verified') waiting.push('Your proof of study is waiting to be checked.');
    else if (code === 'identity_not_matched') waiting.push('We are checking the details on your ID.');
    else if (code === 'document_pending') waiting.push(`Your ${LABELS[detail] ?? 'document'} is waiting to be checked.`);
    else waiting.push('One more check is being done by Tutorlage.');
  }
  return { todo, waiting: [...new Set(waiting)] };
}

// null: nothing to show (an older database, not a tutor, or an answer that makes no sense).
export function parseTutorStatus(raw: unknown): TutorStatus | null {
  const d = raw as { verified?: unknown; reasons?: unknown; track?: unknown } | null;
  if (!d || typeof d !== 'object' || typeof d.verified !== 'boolean' || !Array.isArray(d.reasons)) return null;
  const reasons = d.reasons.filter((r): r is string => typeof r === 'string');
  return { verified: d.verified, ...statusFrom(reasons, typeof d.track === 'string' ? d.track : null) };
}

export async function fetchTutorStatus(db: Pick<SupabaseClient, 'rpc'>): Promise<TutorStatus | null> {
  const { data, error } = await db.rpc('my_verification_checklist');
  return error ? null : parseTutorStatus(data);
}

export const STATUS_COPY = {
  title: 'Your application',
  todo: 'For you to do',
  waiting: 'With Tutorlage',
  nothing: 'Everything is in. Tutorlage makes the final check and you will be told here.',
  documents: 'Open your documents',
} as const;
