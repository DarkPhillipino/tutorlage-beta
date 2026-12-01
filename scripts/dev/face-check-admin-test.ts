// The admin app's face check (CEO, 28 Nov 2026): the alignment and score maths, the calls, and the card drawn to markup. The comparison program itself is
// checked by face-engine-admin-test.ts. Run: npx tsx scripts/dev/face-check-admin-test.ts
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { FACE_TEMPLATE, applyTransform, cosineScore, fetchFaceInfo, loadFaceEngine, recordFaceCheck, similarityTransform, type FaceInfo, type Point } from '../../admin/src/lib/faceMatch';
import type { KindClient } from '../../admin/src/lib/verificationKinds';
import { FaceCheckCard } from '../../admin/src/components/FaceCheckCard';

const adminRequire = createRequire(new URL('../../admin/package.json', import.meta.url));
const React = adminRequire('react') as typeof import('react');
const { renderToStaticMarkup } = adminRequire('react-dom/server') as typeof import('react-dom/server');
const html = (el: React.ReactElement) => renderToStaticMarkup(el);

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}

async function main() {
  check('a window without the comparison program answers null (face-engine-admin-test.ts checks the program)', (await loadFaceEngine()) === null);
  // a face turned 20 degrees, 2.5 times larger and moved: the transform brings the five points back
  const turn = (20 * Math.PI) / 180;
  const moved = FACE_TEMPLATE.map(([x, y]) => [2.5 * (Math.cos(turn) * x - Math.sin(turn) * y) + 300, 2.5 * (Math.sin(turn) * x + Math.cos(turn) * y) + 120] as Point);
  const t = similarityTransform(moved, FACE_TEMPLATE)!;
  const worst = Math.max(...moved.map((p, i) => Math.hypot(applyTransform(t, p)[0] - FACE_TEMPLATE[i][0], applyTransform(t, p)[1] - FACE_TEMPLATE[i][1])));
  check('alignment undoes turn, size and shift', worst < 1e-9, String(worst));
  check('too few or coinciding points give no transform', similarityTransform([[1, 1]], [[2, 2]]) === null && similarityTransform([[1, 1], [1, 1]], [[2, 2], [3, 3]]) === null);
  check('the score: same direction 1, unrelated 0, opposite -1, nothing to compare null', Math.abs(cosineScore([1, 2, 3], [2, 4, 6])! - 1) < 1e-12 && cosineScore([1, 0], [0, 1]) === 0 && cosineScore([1, 0], [-1, 0]) === -1 && cosineScore([], []) === null && cosineScore([0, 0], [1, 1]) === null && cosineScore([1], [1, 2]) === null);

  const raw = { enabled: true, threshold: 0.363, photo: { path: 'u/face-1.jpg', consented_at: '2026-11-29T10:00:00Z', consent_version: '2026-11-30' }, id_document: { id: 'd', path: 'u/id.jpg' }, result: 'flag', check: { score: 0.12, found_on_id: true, found_on_photo: true, model: 'sface', checked_at: '2026-11-29T11:00:00Z' } };
  const client = (data: unknown, error: unknown = null, calls: [string, unknown][] = []) => ({ rpc: async (fn: string, args?: unknown) => { calls.push([fn, args]); return { data, error }; } }) as unknown as KindClient;
  const info = (await fetchFaceInfo(client(raw), 't')) as FaceInfo;
  check('the facts are read; an older database shows nothing', info.photo!.path === 'u/face-1.jpg' && info.check!.score === 0.12 && info.result === 'flag' && (await fetchFaceInfo(client(null, { code: 'PGRST202' }), 't')) === null);
  const sent: [string, unknown][] = [];
  const got = await recordFaceCheck(client('pass', null, sent), 't', 'd', 'sface', { foundOnId: true, foundOnPhoto: true, score: 0.5 });
  check('a result is recorded and the database says pass or flag', got === 'pass' && JSON.stringify(sent[0]) === '["admin_record_face_check",{"p_tutor":"t","p_id_document":"d","p_score":0.5,"p_found_on_id":true,"p_found_on_photo":true,"p_model":"sface"}]');

  const noop = () => undefined;
  const card = (over: Partial<FaceInfo>) => html(React.createElement(FaceCheckCard, { info: { ...info, ...over }, onOpen: noop, loadEngine: loadFaceEngine, onCompare: async () => null }));
  check('with a photo: both pictures can be opened, a flag is explained, nothing rejects', /Open the face photo/.test(card({})) && /Open the ID/.test(card({})) && /The machine does not decide/.test(card({})) && /Score 0\.120/.test(card({})) && !/Compare the faces/.test(card({})));
  check('switched off with no photo: no card', card({ enabled: false, photo: null }) === '');
  check('on without a photo: says a person checks', /A person checks this tutor/.test(card({ photo: null, check: null, result: 'unknown' })));
  const page = readFileSync('admin/src/pages/TutorVerificationDetail.tsx', 'utf8');
  check('the pictures are opened only through the logged viewer', (page.match(/viewStoredDocument\(supabase, 'tutor-documents', face/g) ?? []).length >= 4 && /<FaceCheckCard/.test(page));

  if (failed > 0) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('all ok');
}
void main();
