// SAFEGUARDING PHASE 2 (PM line 187): the tutor's five-step safeguarding form. Wording, checks and the calls to the database and the upload route.
// The form shows only while the database's switch `safeguarding_form_open` is ON (OFF as shipped; turning it on needs the CEO's yes).
// Nothing sensitive is kept in the browser: localStorage holds the step number only (STEP_KEY); every answer is saved on the server (autosave).
// Wording rules: change order s24 to s31 and PM line 186 (c). No fee, no turnaround time, no claim that every station offers the procedure, nothing
// about Huru. There is NO identity number field: Tutorlage reads it from the certified copy later (phase 3).
import type { SupabaseClient } from '@supabase/supabase-js';
import { apiUrl } from './api';

type Db = Pick<SupabaseClient, 'rpc'>;

export const SAFEGUARDING_PATH = '/safeguarding';
export const STEP_KEY = 'tutorlage.safeguarding.step';
export const STEPS = ['Personal information', 'Particulars', 'Documents', 'Authorisation', 'Review and submit'] as const;
export const MAX_FILE_BYTES = 10 * 1024 * 1024;
export const MAX_FILES = 5;
export const TITLES = ['Mr', 'Mrs', 'Ms', 'Miss', 'Mx', 'Dr', 'Prof', 'Rev', 'Adv'] as const;
export const PROVINCES = ['Eastern Cape', 'Free State', 'Gauteng', 'KwaZulu-Natal', 'Limpopo', 'Mpumalanga', 'North West', 'Northern Cape', 'Western Cape'] as const;

export const NRSO_FORMS_URL = 'https://www.justice.gov.za/forms/form_nrso.html';
export const NRSO_INFO_URL = 'https://www.justice.gov.za/vg/nrso.html';

export type Address = Partial<Record<'street' | 'unit' | 'suburb' | 'city' | 'province' | 'postal_code' | 'country', string>>;
export type Particulars = {
  title?: string | null;
  occupation?: string | null;
  has_other_names?: boolean | null;
  other_surnames?: string[];
  aliases?: string[];
  no_drivers_licence?: boolean | null;
  drivers_licence_number?: string | null;
  cell_number?: string | null;
  telephone_number?: string | null;
  residential_address?: Address | null;
  postal_same_as_residential?: boolean;
  postal_address?: Address | null;
  last_step?: number | null;
  saved_at?: string | null;
  submitted_at?: string | null;
};
export type Role = 'CERTIFIED_IDENTITY_DOCUMENT' | 'SAPS_69I_REPORT' | 'NRSO_CLEARANCE' | 'NCPR_CLEARANCE';
export type FormDocument = { id: string; role: Role; status: string; file_name: string; bytes: number | null; mime: string | null; uploaded_at: string; reused: boolean; note?: string | null };
export type OnFile = { id: string; type: string; status: string; uploaded_at: string; in_use: boolean };
export type Correction = { id: string; direction: 'officer_to_tutor' | 'tutor_to_officer'; section: string; document_type: string | null; document_role?: Role | null; message: string; status: string; tutor_response: string | null; requested_at: string; responded_at?: string | null };
export type FormState = {
  open: boolean;
  case?: { reference: string; status: string; submitted_at: string | null } | null;
  account?: { full_name: string | null; email: string | null; phone_number: string | null; date_of_birth: string | null; age: number | null; identity_verified: boolean };
  particulars?: Particulars | null;
  fields?: { key: string; label: string; step: number; source: string; optional: boolean }[];
  pathways?: { type: string; status: string }[];
  documents?: FormDocument[];
  on_file?: OnFile[];
  authorisation_text?: { version: number; title: string; body: string; approved: boolean } | null;
  authorisation?: { version: number; accepted_at: string; typed_full_name: string } | null;
  corrections?: Correction[];
  missing?: string[];
};

// ---- wording ----------------------------------------------------------------------------------------------------------------------------------
export const COPY = {
  title: 'Safeguarding verification',
  intro: 'Tutorlage checks every tutor against the official child-protection registers before they can teach children. Give us the details and documents below. Your answers save as you go.',
  dashboardCard: 'Complete your safeguarding information so Tutorlage can arrange your screening.',
  identityVerified: 'Your identity has already been verified. The relevant screening authority also requires an acceptable certified identity document.',
  identityNotVerified: 'Upload a certified copy of your ID or passport. Tutorlage reads the details it needs from the copy, so you do not type your identity number here.',
  saps69iHeading: 'SAPS fingerprint clearance report',
  saps69iText: "The Department of Justice's published NRSO process requires the SAPS 69(i) fingerprint clearance documentation. This is different from the standard SAPS 365 Police Clearance Certificate.",
  saps69iSteps: [
    'Review the official NRSO instructions.',
    'Contact or visit an appropriate SAPS service point or Local Criminal Record Centre according to the current process.',
    'Explain that the documentation is required for an NRSO application.',
    'Request the SAPS 69(i) report rather than the SAPS 365 certificate.',
    'Complete the required fingerprint procedure.',
    'Submit the resulting report through Tutorlage.',
  ],
  saps69iOfficial: 'Get your SAPS 69(i) through the official SAPS procedure.',
  // PM line 186 (c): said once, in the documents step, beside an in-date SAPS 365 already on file.
  saps365Note: 'A tutor whose SAPS 365 is in date has met the criminal background check, but still needs a SAPS 69(i) for the NRSO Form 8 application.',
  nrsoCard: 'If you already have an NRSO clearance letter, add it here. You do not need to apply for one yourself.',
  ncprCard: 'If you already have a Child Protection Register clearance, add it here. You do not need to apply for one yourself.',
  noIdNumber: 'There is no identity number field: Tutorlage reads it from your certified copy.',
  submitted: 'Your information has been received. Tutorlage will review your submission and coordinate applicable screening enquiries. You can complete your safeguarding training while this process is underway.',
  pending: 'Receiving your information does not mean an application has been sent. Tutorlage will tell you when each screening enquiry has been made.',
  signatureNote: 'You accept by ticking both boxes and typing your full name. Tutorlage never draws or stores a picture of your signature.',
  privacy: 'Read how Tutorlage handles your information in the Privacy Policy.',
};

export const ROLE_LABEL: Record<Role, string> = {
  CERTIFIED_IDENTITY_DOCUMENT: 'Certified identity document',
  SAPS_69I_REPORT: 'SAPS 69(i) fingerprint clearance report',
  NRSO_CLEARANCE: 'NRSO clearance (if you have one)',
  NCPR_CLEARANCE: 'Child Protection Register clearance (if you have one)',
};
export const ROLE_REQUIRED: Record<Role, boolean> = { CERTIFIED_IDENTITY_DOCUMENT: true, SAPS_69I_REPORT: true, NRSO_CLEARANCE: false, NCPR_CLEARANCE: false };
// Which old sign-up document may be used again for which card (the database checks it too).
export const REUSE_FROM: Partial<Record<Role, string>> = { CERTIFIED_IDENTITY_DOCUMENT: 'identity_doc', NRSO_CLEARANCE: 'nrso_clearance', NCPR_CLEARANCE: 'child_protection_register_clearance' };

export const MISSING_LABEL: Record<string, string> = {
  full_name: 'Your full name on your account',
  date_of_birth: 'Your date of birth on your account',
  title: 'Your title',
  cell_number: 'Your cell number',
  other_names: 'Your other surnames or names (or "no")',
  occupation: 'Your profession or trade',
  drivers_licence: 'Your driver\'s licence number (or "I do not have one")',
  residential_address: 'Your residential address',
  postal_address: 'Your postal address (or "same as residential")',
  certified_identity_document: 'A certified identity document',
  authorisation: 'Your screening authorisation',
};

export const STATUS_LABEL: Record<string, string> = {
  NOT_STARTED: 'Not started',
  AWAITING_TUTOR_INFORMATION: 'Waiting for your information',
  AWAITING_FINGERPRINT_REPORT: 'Waiting for your SAPS 69(i) report',
  INFORMATION_RECEIVED: 'Information received',
};
export const DOC_STATUS_LABEL: Record<string, string> = { pending: 'Received, not yet checked', verified: 'Accepted', rejected: 'Not accepted' };

// ---- checks (the database checks the same and has the last word) --------------------------------------------------------------------------
const PHONE = /^\+?[0-9 ()-]{9,20}$/;
const LICENCE = /^[A-Za-z0-9 -]{4,30}$/;
const POSTAL_CODE = /^[A-Za-z0-9 -]{3,10}$/;
export function phoneProblem(v: string | null | undefined): string | null {
  const t = (v ?? '').trim();
  return !t || PHONE.test(t) ? null : 'Enter a phone number with 9 to 20 digits.';
}
export function licenceProblem(v: string | null | undefined): string | null {
  const t = (v ?? '').trim();
  return !t || LICENCE.test(t) ? null : 'Enter the number as it is printed on your licence (letters and numbers).';
}
export function postalCodeProblem(v: string | null | undefined): string | null {
  const t = (v ?? '').trim();
  return !t || POSTAL_CODE.test(t) ? null : 'Enter a postal code of 3 to 10 characters.';
}
export function cleanNames(list: string[] | undefined): string[] {
  const seen = new Set<string>();
  const out: string[] = [];
  for (const raw of list ?? []) {
    const n = raw.replace(/\s+/g, ' ').trim();
    if (n && !seen.has(n.toLowerCase())) {
      seen.add(n.toLowerCase());
      out.push(n);
    }
  }
  return out.slice(0, 10);
}
// The step the page opens on: the saved one, else 1. Only a number between 1 and 5 is ever read or written.
export function readStep(): number {
  try {
    const n = Number(window.localStorage.getItem(STEP_KEY));
    return Number.isInteger(n) && n >= 1 && n <= 5 ? n : 1;
  } catch {
    return 1;
  }
}
export function writeStep(step: number): void {
  try {
    if (Number.isInteger(step) && step >= 1 && step <= 5) window.localStorage.setItem(STEP_KEY, String(step));
  } catch {
    // private browsing: the server's last_step is used instead
  }
}
export function formatBytes(n: number | null | undefined): string {
  if (!n) return '';
  return n >= 1024 * 1024 ? `${(n / 1024 / 1024).toFixed(1)} MB` : `${Math.max(1, Math.round(n / 1024))} KB`;
}
// A file the browser can tell is wrong before it is sent (the server checks the content again).
export function fileProblem(file: { size: number; type: string; name: string }): string | null {
  if (file.size === 0) return 'This file is empty. Choose the file again.';
  if (file.size > MAX_FILE_BYTES) return 'This file is larger than 10 MB. Upload a smaller copy, or take a photo of each page.';
  const ext = /\.([a-z0-9]+)$/i.exec(file.name)?.[1]?.toLowerCase() ?? '';
  const okType = ['application/pdf', 'image/jpeg', 'image/png'].includes(file.type) || (!file.type && ['pdf', 'jpg', 'jpeg', 'png'].includes(ext));
  return okType ? null : 'Upload a PDF, JPG or PNG file.';
}

// The database's refusals start with a code; the words after it are written for the tutor.
export function plainError(message: string | undefined | null): string {
  const m = /^[a-z_]+: (.*)$/.exec(message ?? '');
  if (m) return m[1].charAt(0).toUpperCase() + m[1].slice(1) + (m[1].endsWith('.') ? '' : '.');
  return 'Something went wrong. Try again.';
}

// ---- calls --------------------------------------------------------------------------------------------------------------------------------------
export async function loadForm(db: Db): Promise<FormState> {
  const { data, error } = await db.rpc('my_safeguarding_form' as never);
  if (error) throw new Error(plainError(error.message));
  return (data as unknown as FormState) ?? { open: false };
}
export async function saveParticulars(db: Db, changes: Partial<Particulars>, step: number): Promise<{ saved_at: string; last_step: number }> {
  const { data, error } = await db.rpc('save_my_safeguarding_particulars' as never, { p_particulars: changes, p_step: step } as never);
  if (error) throw new Error(plainError(error.message));
  return data as unknown as { saved_at: string; last_step: number };
}
export async function reuseDocument(db: Db, documentId: string, role: Role): Promise<FormDocument> {
  const { data, error } = await db.rpc('reuse_my_document_for_safeguarding' as never, { p_document: documentId, p_as: role } as never);
  if (error) throw new Error(plainError(error.message));
  return data as unknown as FormDocument;
}
export async function acceptAuthorisation(db: Db, version: number, typedName: string, accurate: boolean, authorise: boolean): Promise<void> {
  const { error } = await db.rpc('accept_my_safeguarding_authorisation' as never,
    { p_version: version, p_typed_full_name: typedName, p_confirm_accurate: accurate, p_accept_authorisation: authorise } as never);
  if (error) throw new Error(plainError(error.message));
}
export async function submitForm(db: Db): Promise<{ submitted: boolean; missing?: string[] }> {
  const { data, error } = await db.rpc('submit_my_safeguarding_information' as never);
  if (error) throw new Error(plainError(error.message));
  return data as unknown as { submitted: boolean; missing?: string[] };
}
export async function requestCorrection(db: Db, section: 'personal_information' | 'particulars', message: string): Promise<void> {
  const { error } = await db.rpc('request_my_safeguarding_correction' as never, { p_section: section, p_message: message } as never);
  if (error) throw new Error(plainError(error.message));
}
export async function respondCorrection(db: Db, id: string, response: string): Promise<void> {
  const { error } = await db.rpc('respond_my_safeguarding_correction' as never, { p_request: id, p_response: response } as never);
  if (error) throw new Error(plainError(error.message));
}

// Sends one file to the server route with progress. The token comes from the caller (the signed-in session).
export function uploadDocument(token: string, role: Role, file: File, onProgress: (fraction: number) => void): { done: Promise<FormDocument>; cancel: () => void } {
  const xhr = new XMLHttpRequest();
  const done = new Promise<FormDocument>((resolve, reject) => {
    xhr.open('POST', apiUrl('/api/safeguarding/documents'));
    xhr.setRequestHeader('Authorization', `Bearer ${token}`);
    xhr.setRequestHeader('Content-Type', 'application/octet-stream');
    xhr.setRequestHeader('X-Document-Type', role);
    xhr.setRequestHeader('X-File-Name', encodeURIComponent(file.name));
    if (file.type) xhr.setRequestHeader('X-File-Type', file.type);
    xhr.upload.onprogress = (e) => {
      if (e.lengthComputable) onProgress(e.loaded / e.total);
    };
    xhr.onload = () => {
      let body: { document?: FormDocument; error?: string } = {};
      try {
        body = JSON.parse(xhr.responseText);
      } catch {
        // not JSON: a proxy page
      }
      if (xhr.status === 200 && body.document) resolve(body.document);
      else reject(new Error(body.error ?? 'The file could not be uploaded. Check your connection and try again.'));
    };
    xhr.onerror = () => reject(new Error('The file could not be uploaded. Check your connection and try again.'));
    xhr.onabort = () => reject(new Error('Upload cancelled.'));
    xhr.send(file);
  });
  return { done, cancel: () => xhr.abort() };
}
export async function removeDocument(token: string, id: string): Promise<void> {
  const res = await fetch(apiUrl(`/api/safeguarding/documents/${encodeURIComponent(id)}/remove`), { method: 'POST', headers: { Authorization: `Bearer ${token}` } });
  if (!res.ok) {
    const body = (await res.json().catch(() => ({}))) as { error?: string };
    throw new Error(body.error ?? 'The file could not be removed. Try again.');
  }
}
