// THE FACE PHOTO A TUTOR GIVES AT SIGN-UP (CEO, 28 Nov 2026; database: 20261129120000_face_check.sql). Switched off in the database until the CEO says
// yes: while it is off, nothing of this shows. The words below are a DRAFT for the CEO and legal; the version string is stored with each consent.
// The database client is handed in, so a test can hand in a fake. No browser code here.
export const FACE_CONSENT_VERSION = '2026-11-30';

export const FACE_COPY = {
  title: 'Face check',
  why: 'One photo of your face, compared with the photo on your ID, to check that the person signing up is the person on the document.',
  consent:
    'I agree that Tutorlage may take and keep one photo of my face and compare it with the photo on my identity document, to check that I am the person on it. The comparison is made by software on Tutorlage’s own computer and a person looks whenever it is unsure; it never turns an application down by itself. Only Tutorlage’s verification staff can see the photo. I can delete it before I am approved, and a person then checks my identity instead.',
  take: 'Take a photo of my face',
  retake: 'Take it again',
  tips: 'Look straight at the camera, in good light, with no hat or dark glasses.',
  given: 'Photo received.',
  remove: 'Delete my photo',
  changed: 'The wording above has changed. Reload this page and read it again.',
  failed: 'The photo did not upload. Please try again.',
} as const;

export interface FacePhotoState { open: boolean; path: string | null; consentVersion: string | null }

export function parseFacePhoto(data: unknown): FacePhotoState {
  const d = (data ?? {}) as { open?: unknown; path?: unknown; consent_version?: unknown };
  return { open: d.open === true, path: typeof d.path === 'string' ? d.path : null, consentVersion: typeof d.consent_version === 'string' ? d.consent_version : null };
}

interface Result { data: unknown; error: { message?: string } | null }
export interface FaceDb {
  rpc(fn: string, args?: Record<string, unknown>): PromiseLike<Result>;
  storage: { from(bucket: string): { upload(path: string, body: Blob, options: { contentType: string; upsert: boolean }): PromiseLike<{ error: { message?: string } | null }>; remove(paths: string[]): PromiseLike<unknown> } };
}

// A database without the face check answers with an error: then nothing shows.
export async function fetchFacePhoto(db: FaceDb): Promise<FacePhotoState> {
  try {
    const { data, error } = await db.rpc('my_face_photo');
    return error ? { open: false, path: null, consentVersion: null } : parseFacePhoto(data);
  } catch {
    return { open: false, path: null, consentVersion: null };
  }
}

// Uploads into the tutor's own folder, records it with the consent, and removes the earlier photo. A photo that cannot be recorded is removed again.
export async function saveFacePhoto(db: FaceDb, tutorId: string, photo: Blob, newId: () => string = () => crypto.randomUUID()): Promise<void> {
  if (photo.type !== 'image/jpeg' && photo.type !== 'image/png') throw new Error('Take the photo as a JPG or PNG picture.');
  const bucket = db.storage.from('tutor-documents');
  const path = `${tutorId}/face-${newId()}.${photo.type === 'image/png' ? 'png' : 'jpg'}`;
  const up = await bucket.upload(path, photo, { contentType: photo.type, upsert: false });
  if (up.error) throw new Error(FACE_COPY.failed);
  const { data, error } = await db.rpc('record_my_face_photo', { p_path: path, p_consent_version: FACE_CONSENT_VERSION });
  if (error) {
    await bucket.remove([path]);
    throw new Error(error.message || FACE_COPY.failed);
  }
  const previous = (data as { previous_path?: unknown } | null)?.previous_path;
  if (typeof previous === 'string') await bucket.remove([previous]);
}

export async function deleteFacePhoto(db: FaceDb): Promise<void> {
  const { data, error } = await db.rpc('withdraw_my_face_photo');
  if (error) throw new Error(error.message || 'The photo could not be deleted. Please try again.');
  const path = (data as { path?: unknown } | null)?.path;
  if (typeof path === 'string') await db.storage.from('tutor-documents').remove([path]);
}
