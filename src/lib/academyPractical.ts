// ACADEMY, Part B (PM line 222): the tutor's side of the practical task. Two parts, both required: a recorded demonstration (uploaded here, straight to
// private storage) and a live scenario with a reviewer (booked here; the reviewer sends the call link). The server decides everything: who may upload,
// whether a part is open, what the consent texts say. Nothing here shows a reviewer's name, note or score.

import { academyError } from './academy';

export const BUCKET = 'academy-demonstrations';

export type ConsentText = {
  kind: 'demonstration' | 'reviewer_training';
  version: string; // already the word the server checks, e.g. "v1"
  required: boolean;
  heading: string;
  short: string;
  tick: string;
  details: { title: string; text: string }[];
  booking_notice: string | null;
};
export type PracticalSubject = { key: string; name: string; curriculum: string; grades: string[] };
export type PracticalCourse = { code: string; title: string; practical_passed: boolean; demonstration_passed: boolean; live_passed: boolean };
export type Practical = {
  id: string;
  course_code: string;
  kind: 'demonstration' | 'live_scenario';
  status: 'booked' | 'awaiting_upload' | 'ready' | 'in_review' | 'disagreement' | 'decided' | 'withdrawn';
  booked_for: string | null;
  created_at: string;
  outcome: 'passed' | 'not_yet' | null;
  weak_competencies: string[] | null;
  decided_at: string | null;
  meeting_link: string | null;
  has_recording: boolean;
  delete_requested: boolean;
  recording_deleted_at: string | null;
  training_agreed: boolean;
  can_appeal: boolean;
  appeal: { status: 'open' | 'claimed' | 'decided'; outcome: 'upheld' | 'dismissed' | null } | null;
};
export type PracticalScreen =
  | { available: false }
  | {
    available: true;
    upload_open: boolean;
    max_mb: number;
    max_minutes: number;
    consent: ConsentText[] | null;
    subjects: PracticalSubject[];
    courses: PracticalCourse[];
    practicals: Practical[];
  };

/** The CEO's sentence, shown before a tutor starts. The consent text carries it too; this is the fallback so it is never missing. */
export const REQUIRED_SENTENCE = 'The recorded demonstration is a required part of the assessment.';

export const PRACTICAL_PLAIN: [string, string][] = [
  ['course_not_completed', 'Pass the course’s knowledge check first.'],
  ['part_already_passed', 'You have already passed this part.'],
  ['already_passed', 'You have already passed this practical task.'],
  ['practical_already_open', 'This part is already open. Look at it below.'],
  ['weekly_booking_limit', 'You have booked as many as you can for this week. Please try again in a few days.'],
  ['booking_needs_a_future_time', 'Choose a date and time that is still to come.'],
  ['upload_not_open', 'Recorded demonstrations are not open yet.'],
  ['consent_needed', 'Tick the consent box before you upload.'],
  ['file_not_uploaded', 'The video did not finish uploading. Try again.'],
  ['not_awaiting_upload', 'This demonstration is no longer waiting for a video.'],
  ['bad_path', 'That did not work. Open the page again and retry.'],
  ['cannot_withdraw', 'This can no longer be withdrawn.'],
  ['recording_not_available', 'That video is no longer available.'],
  ['recording_deleted', 'The video was deleted, so this result cannot be looked at again.'],
  ['nothing_to_appeal', 'There is nothing to appeal here.'],
  ['appeal_window_closed', 'The time to appeal this result has passed.'],
  ['already_appealed', 'You have already appealed this result.'],
  ['reason_needed', 'Write at least 20 characters about why you want it looked at again.'],
];

export function practicalError(error: { message?: string } | null | undefined): string {
  const m = error?.message ?? '';
  return PRACTICAL_PLAIN.find(([code]) => m.includes(code))?.[1] ?? academyError(error);
}

export type Rpc = { rpc: (name: string, args?: Record<string, unknown>) => PromiseLike<{ data: unknown; error: { message?: string } | null }> };

async function call<T>(client: Rpc, name: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await client.rpc(name, args);
  if (error) throw new Error(practicalError(error));
  return data as T;
}

export const loadScreen = (client: Rpc) => call<PracticalScreen>(client, 'my_academy_practical_screen');
export const bookPart = (client: Rpc, args: { course: string; kind: Practical['kind']; subject: string; curriculum: string; grade: string; when?: string }) =>
  call<string>(client, 'book_my_academy_practical', {
    p_course: args.course, p_kind: args.kind, p_subject_key: args.subject, p_curriculum: args.curriculum, p_grade: args.grade, p_when: args.when ?? null,
  });
export const withdrawPractical = (client: Rpc, id: string) => call<void>(client, 'cancel_my_academy_practical', { p_submission: id });
export const registerDemonstration = (client: Rpc, id: string, path: string, consentA: string, consentB: string | null) =>
  call<void>(client, 'register_my_academy_demonstration', { p_submission: id, p_path: path, p_consent_version: consentA, p_training_version: consentB });
export const setTrainingConsent = (client: Rpc, id: string, agree: boolean) => call<void>(client, 'set_my_academy_training_consent', { p_submission: id, p_agree: agree });
export const deleteRecording = (client: Rpc, id: string) => call<void>(client, 'delete_my_academy_recording', { p_submission: id });
export const loadViews = (client: Rpc, id: string) => call<{ at: string; who: 'reviewer' | 'super_admin' }[]>(client, 'my_academy_recording_views', { p_submission: id });
export const appealPractical = (client: Rpc, id: string, reason: string) => call<string>(client, 'appeal_my_academy_practical', { p_submission: id, p_reason: reason });

const TYPES: Record<string, string> = { mp4: 'video/mp4', webm: 'video/webm', mov: 'video/quicktime' };

export const extensionOf = (name: string): string => (name.includes('.') ? name.slice(name.lastIndexOf('.') + 1).toLowerCase() : '');

/** What is wrong with a chosen file, in words, or null. `seconds` is null when the browser could not read the length; the reviewer sees it then. */
export function fileProblem(file: { name: string; size: number }, seconds: number | null, maxMb: number, maxMinutes: number): string | null {
  if (!TYPES[extensionOf(file.name)]) return 'Choose an MP4, WebM or MOV video.';
  if (file.size === 0) return 'That file is empty.';
  if (file.size > maxMb * 1024 * 1024) return `That video is ${Math.ceil(file.size / 1024 / 1024)} MB. The most is ${maxMb} MB. Record at a lower quality (720p is enough) and try again.`;
  if (seconds !== null && seconds > maxMinutes * 60 + 5) return `That video is longer than ${maxMinutes} minutes. Trim it and try again.`;
  return null;
}

export const contentTypeFor = (name: string) => TYPES[extensionOf(name)] ?? 'application/octet-stream';

/** <tutor>/<submission>-<8 letters or digits>.<ext>: the only shape the storage rule accepts. */
export function uploadPath(tutorId: string, submissionId: string, fileName: string, random: () => number = Math.random): string {
  const alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789';
  const tag = Array.from({ length: 8 }, () => alphabet[Math.floor(random() * alphabet.length) % alphabet.length]).join('');
  return `${tutorId}/${submissionId}-${tag}.${extensionOf(fileName)}`;
}

/** The length of a video in seconds, or null when this browser cannot tell (some .mov files). */
export function videoSeconds(file: Blob): Promise<number | null> {
  return new Promise((resolve) => {
    if (typeof document === 'undefined') { resolve(null); return; }
    const video = document.createElement('video');
    const url = URL.createObjectURL(file);
    const finish = (v: number | null) => { clearTimeout(timer); URL.revokeObjectURL(url); resolve(v); };
    const timer = setTimeout(() => finish(null), 8000);
    video.preload = 'metadata';
    video.onloadedmetadata = () => finish(Number.isFinite(video.duration) ? video.duration : null);
    video.onerror = () => finish(null);
    video.src = url;
  });
}

export type Storage = {
  storage: { from: (bucket: string) => { createSignedUploadUrl: (path: string) => PromiseLike<{ data: { signedUrl: string } | null; error: { message?: string } | null }> } };
};

const UPLOAD_FAILED = 'The video did not finish uploading. Check your connection and try again. Nothing was sent for review.';

/** Sends one file to a signed address with progress (the same request supabase-js makes, through XHR so a phone can show how far it is). */
export function sendFile(
  signedUrl: string, file: File, headers: Record<string, string>, onProgress: (fraction: number) => void,
  make: () => XMLHttpRequest = () => new XMLHttpRequest(),
): { done: Promise<void>; cancel: () => void } {
  const xhr = make();
  const done = new Promise<void>((resolve, reject) => {
    xhr.open('PUT', signedUrl);
    for (const [k, v] of Object.entries(headers)) xhr.setRequestHeader(k, v);
    xhr.setRequestHeader('x-upsert', 'false');
    xhr.upload.onprogress = (e) => { if (e.lengthComputable) onProgress(e.loaded / e.total); };
    xhr.onload = () => (xhr.status >= 200 && xhr.status < 300 ? resolve() : reject(new Error(UPLOAD_FAILED)));
    xhr.onerror = () => reject(new Error(UPLOAD_FAILED));
    xhr.onabort = () => reject(new Error('Upload cancelled.'));
    const body = new FormData();
    body.append('cacheControl', '3600');
    // the bucket takes the three video types only, and some phones give a video no type at all
    body.append('', new Blob([file], { type: contentTypeFor(file.name) }), file.name);
    xhr.send(body);
  });
  return { done, cancel: () => xhr.abort() };
}

/** The part of one course that the screen shows: the newest attempt of that kind that was not withdrawn. */
export function latestPart(practicals: Practical[], course: string, kind: Practical['kind']): Practical | null {
  return practicals.filter((p) => p.course_code === course && p.kind === kind && p.status !== 'withdrawn')
    .sort((a, b) => b.created_at.localeCompare(a.created_at))[0] ?? null;
}

export type PartState = 'passed' | 'not_started' | 'upload' | 'booked' | 'waiting' | 'not_yet';

export function partState(passed: boolean, p: Practical | null): PartState {
  if (passed) return 'passed';
  if (!p) return 'not_started';
  if (p.status === 'awaiting_upload') return 'upload';
  if (p.status === 'booked') return 'booked';
  if (p.status === 'decided') return p.outcome === 'passed' ? 'passed' : 'not_yet';
  return 'waiting';
}

export const PART_WORDS: Record<PartState, string> = {
  passed: 'Passed',
  not_started: 'Not started',
  upload: 'Waiting for your video',
  booked: 'Booked',
  waiting: 'Waiting for review',
  not_yet: 'Not passed yet',
};

export const competencyWords = (c: string) => c.replace(/_/g, ' ');

const CURRICULA: Record<string, string> = { caps: 'CAPS', ieb: 'IEB', cambridge: 'Cambridge', tertiary: 'Tertiary', primary_caps: 'Primary CAPS', other: 'Other' };
export const curriculumWords = (c: string) => CURRICULA[c] ?? c;

export const PRACTICAL_COPY = {
  title: 'Practical task',
  intro: 'The practical task has two parts: a recorded demonstration (you teach for up to 10 minutes on video) and a live scenario with a reviewer. You pass it when both parts are passed.',
  demonstrationTitle: 'Part 1: Recorded demonstration',
  liveTitle: 'Part 2: Live scenario',
  // consent text A says "Use the practice learner we give you": this is that learner (a made-up one; wording is a draft for the CEO)
  practiceLearner: 'Your practice learner is made up. Teach as if to Sam, a learner in a grade you teach, who can follow a worked example step by step but cannot yet say why the steps work, and who says "yes, I understand" very quickly. Choose one small idea from your subject. There is no real learner: speak to Sam, pause where Sam would answer, and show how you check what Sam has understood.',
  liveIntro: 'A short online session in which a reviewer plays the learner. It is not recorded. Choose a time; a reviewer sends you the link.',
  noSubjects: 'Add a subject you teach first (open Teaching, then your subjects), so that a reviewer who knows it can be chosen.',
  dataWarning: 'Uploading uses your mobile data: a video can be up to 250 MB. Use Wi-Fi if you can, and keep this page open until it finishes.',
  deleteWarning: 'Your video will be deleted within a day or so (later only while an appeal or an investigation is open). A result that is already given stays, but you can no longer ask for it to be looked at again. An attempt that is still waiting for review is withdrawn.',
};
