// The face photo at tutor sign-up (CEO, 28 Nov 2026): the app's calls with a fake database and the wiring of the card. The database rules are proved by
// supabase/tests/face_check.sql. Run: npx tsx scripts/dev/face-photo-test.ts
import { readFileSync } from 'node:fs';
import { FACE_CONSENT_VERSION, FACE_COPY, deleteFacePhoto, fetchFacePhoto, parseFacePhoto, saveFacePhoto, type FaceDb } from '../../src/lib/facePhoto';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');

type Log = string[];
const fake = (log: Log, answers: Record<string, { data?: unknown; error?: { message: string } | null }>, uploadError: { message: string } | null = null): FaceDb => ({
  rpc: async (fn, args) => { log.push(`rpc ${fn}${args ? ' ' + JSON.stringify(args) : ''}`); return { data: answers[fn]?.data ?? null, error: answers[fn]?.error ?? null }; },
  storage: { from: (b) => ({ upload: async (p, _body, o) => { log.push(`upload ${b} ${p} ${o.contentType} ${o.upsert}`); return { error: uploadError }; }, remove: async (ps) => { log.push(`remove ${ps.join()}`); return {}; } }) },
});
const jpg = new Blob(['x'], { type: 'image/jpeg' });

async function main() {
  check('nothing shows on a database without the face check, or an odd answer', JSON.stringify(await fetchFacePhoto(fake([], { my_face_photo: { error: { message: 'no function' } } }))) === '{"open":false,"path":null,"consentVersion":null}' && !parseFacePhoto(null).open && !parseFacePhoto({ open: 'true' }).open);
  const log: Log = [];
  await saveFacePhoto(fake(log, { record_my_face_photo: { data: { previous_path: 'u/face-old.jpg' } } }), 'u', jpg, () => 'new');
  check('a photo goes to the tutor\'s own folder, is recorded with the consent version, and the earlier one is removed', log[0] === 'upload tutor-documents u/face-new.jpg image/jpeg false' && log[1] === `rpc record_my_face_photo {"p_path":"u/face-new.jpg","p_consent_version":"${FACE_CONSENT_VERSION}"}` && log[2] === 'remove u/face-old.jpg', log.join(' | '));
  const refused: Log = [];
  let said = '';
  try { await saveFacePhoto(fake(refused, { record_my_face_photo: { error: { message: 'The consent wording has changed. Reload this page and read it again.' } } }), 'u', jpg, () => 'n'); } catch (e) { said = (e as Error).message; }
  check('a photo the database will not record is removed again, and its reason is shown', refused.includes('remove u/face-n.jpg') && /consent wording has changed/.test(said));
  const noUp: Log = [];
  let bad = 0;
  try { await saveFacePhoto(fake(noUp, {}, { message: 'x' }), 'u', jpg); } catch { bad += 1; }
  try { await saveFacePhoto(fake(noUp, {}), 'u', new Blob(['x'], { type: 'application/pdf' })); } catch { bad += 1; }
  check('a failed upload or a PDF records nothing', bad === 2 && !noUp.some((l) => l.startsWith('rpc')));
  const del: Log = [];
  await deleteFacePhoto(fake(del, { withdraw_my_face_photo: { data: { path: 'u/face-new.jpg' } } }));
  check('deleting withdraws first, then removes the file', del[0] === 'rpc withdraw_my_face_photo' && del[1] === 'remove u/face-new.jpg');

  const mig = read('supabase/migrations/20261129120000_face_check.sql');
  check('the app and the database hold the same consent version, and the switch starts off', mig.includes(`'"${FACE_CONSENT_VERSION}"'::jsonb`) && /'face_check_enabled', 'false'::jsonb/.test(mig));
  check('the consent says what is kept, that software compares, that it never rejects by itself, who sees it and how to delete it', /one photo of my face/.test(FACE_COPY.consent) && /software/.test(FACE_COPY.consent) && /never turns an application down by itself/.test(FACE_COPY.consent) && /Only Tutorlage’s verification staff/.test(FACE_COPY.consent) && /delete it before I am approved/.test(FACE_COPY.consent));
  const card = read('src/components/FacePhotoCard.tsx');
  check('the box starts empty, the camera button waits for it, the front camera is asked for, and the photo is drawn again first', /useState\(false\);\n  const \[busy/.test(card) && /disabled=\{!agreed \|\| busy\}/.test(card) && /capture="user"/.test(card) && /prepareFileForUpload\(file, \{ reencode: true \}\)/.test(card) && /if \(!state \|\| \(!state\.open && !state\.path\)\) return null;/.test(card));
  check('the documents page shows it only after the documents consent', /\{consented && <FacePhotoCard tutorId=\{tutorId\} \/>\}/.test(read('src/components/TutorDocumentsPage.tsx')));

  if (failed > 0) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('all ok');
}
void main();
