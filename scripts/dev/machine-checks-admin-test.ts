// The admin app's "Automatic checks" (CEO, 28 Nov 2026): the file facts worked out on the officer's PC, the words, the calls (a pretend client) and the
// card drawn to markup. The checks themselves are made and proved in the database (supabase/tests/machine_checks.sql).
// Run: npx tsx scripts/dev/machine-checks-admin-test.ts
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { greyFromRgba, laplacianVariance, sha256Hex } from '../../admin/src/lib/fileFacts';
import { checkTitle, fetchMachineChecks, recordDocumentFacts, recordIdentityCheck, scanProblemWords, type MachineChecks } from '../../admin/src/lib/machineChecks';
import type { KindClient } from '../../admin/src/lib/verificationKinds';
import { MachineChecksCard } from '../../admin/src/components/MachineChecksCard';

const adminRequire = createRequire(new URL('../../admin/package.json', import.meta.url));
const React = adminRequire('react') as typeof import('react');
const { renderToStaticMarkup } = adminRequire('react-dom/server') as typeof import('react-dom/server');
const html = (el: React.ReactElement) => renderToStaticMarkup(el);

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const client = (answer: { data?: unknown; error?: unknown }, calls: [string, unknown][] = []) =>
  ({ rpc: async (fn: string, args?: unknown) => { calls.push([fn, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } }) as unknown as KindClient;

async function main() {
  const abc = new TextEncoder().encode('abc');
  check('the SHA-256 is the standard one', (await sha256Hex(abc.buffer as ArrayBuffer)) === 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  const w = 40, h = 40;
  const flat = new Uint8Array(w * h).fill(200);
  const sharp = Uint8Array.from({ length: w * h }, (_, i) => (((i % w) + Math.floor(i / w)) % 2 ? 255 : 0));
  const soft = Uint8Array.from({ length: w * h }, (_, i) => 100 + Math.round(((i % w) / w) * 100)); // a smooth ramp: no edges
  check('a blank page scores 0, a smooth blur near 0, sharp detail far above the threshold of 15', laplacianVariance(flat, w, h) === 0 && laplacianVariance(soft, w, h) < 15 && laplacianVariance(sharp, w, h) > 1000, `${laplacianVariance(soft, w, h)} ${laplacianVariance(sharp, w, h)}`);
  check('too small to measure scores 0, and grey comes from colour', laplacianVariance([1, 2], 2, 1) === 0 && [...greyFromRgba([255, 255, 255, 255, 0, 0, 0, 255])].join(',') === '255,0');

  const raw = { checks: [
    { code: 'id_number', result: 'pass', document_id: null, document_type: 'identity_doc', detail: 'Check digit and date are right (typed)' },
    { code: 'file_unique', result: 'flag', document_id: 'd1', document_type: 'identity_doc', detail: 'The same file is on 1 other tutor account(s)' },
    { code: 'name_document', result: 'unknown', document_id: 'd2', document_type: 'police_clearance', detail: 'The name on the document has not been compared' },
    { code: 'face', result: 'odd', document_id: null, document_type: null, detail: '' }],
    scan_problems: ['switched_off', 'check:face:unknown', 'missing:subject_results'], scan_enabled: false, fingerprint_enabled: false };
  const calls: [string, unknown][] = [];
  const got = (await fetchMachineChecks(client({ data: raw }, calls), 't')) as MachineChecks;
  check('the checks are read from admin_machine_checks; an unknown result word counts as not checked', JSON.stringify(calls[0]) === '["admin_machine_checks",{"p_tutor":"t"}]' && got.checks.length === 4 && got.checks[3].result === 'unknown' && !got.scanEnabled);
  check('an older database or a refusal shows nothing', (await fetchMachineChecks(client({ error: { code: 'PGRST202' } }), 't')) === null);
  check('titles name the document where it matters', checkTitle(got.checks[1]) === 'File used once: ID' && checkTitle(got.checks[0]) === 'ID number' && checkTitle(got.checks[2]) === 'Name on the document: Police certificate');
  check('what stops the scan is said in words', scanProblemWords('switched_off') === 'Approval by scan is switched off.' && scanProblemWords('check:face:unknown') === 'Face matches the ID photo: not checked.' && scanProblemWords('missing:subject_results') === 'Missing: Subject results.');
  const sent: [string, unknown][] = [];
  await recordIdentityCheck(client({}, sent), 't', '8001015009087', null);
  await recordIdentityCheck(client({}, sent), 't', null, 'A Name');
  await recordDocumentFacts(client({}, sent), 'd', { source: 'officer', printed_name: 'A Name' });
  check('the calls use the database names', sent.map((c) => c[0]).join() === 'admin_record_identity_check,admin_record_identity_check,admin_record_document_facts' && JSON.stringify(sent[1][1]) === '{"p_tutor":"t","p_id_number":null,"p_printed_name":"A Name","p_source":"typed"}');
  check('a refused record is reported, never thrown', (await recordIdentityCheck(client({ error: { message: 'x' } }), 't', '1', null)) === false && (await recordDocumentFacts(client({ error: { message: 'No such document' } }), 'd', {})) === 'No such document');

  const card = html(React.createElement(MachineChecksCard, { data: got, verified: false, onRead: async () => null }));
  check('the card shows what needs a look first, folds what passed, offers a name box for the certificate with a date, and says why the scan waits', /1 passed, 3 to look at or not yet checked/.test(card) && /A check never rejects anyone/.test(card) && /Passed \(1\)/.test(card) && /Name as printed on: <!-- -->Police certificate|Name as printed on: Police certificate/.test(card) && /Issue date on the page/.test(card) && /Approval by scan \(switched off\)/.test(card) && /Duplicate ID numbers are not checked/.test(card));
  check('a verified tutor shows no scan list', !/data-scan-state/.test(html(React.createElement(MachineChecksCard, { data: got, verified: true, onRead: async () => null }))));
  const page = readFileSync('admin/src/pages/TutorVerificationDetail.tsx', 'utf8');
  check('opening a file records its facts, and the ID box records its answers', /fileFactsOf\(viewed\.blob, viewed\.kind\)/.test(page) && /recordDocumentFacts\(supabase, d\.id, \{ \.\.\.facts, source: 'admin_app' \}\)/.test(page) && /recordIdentityCheck\(supabase, tutorId, idRef\.current, null\)/.test(readFileSync('admin/src/components/IdNumberCheck.tsx', 'utf8')));

  if (failed > 0) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('all ok');
}
void main();
