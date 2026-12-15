// Checks on the safeguarding upload route (PM line 187 (c), (d); server/safeguardingUploads.ts). Run: npx tsx scripts/dev/safeguarding-uploads-test.ts
// Every file here is MADE UP in this script (a few hundred bytes of PDF, JPEG or PNG structure); no real tutor's file is ever used.
// Proves, with a fake database and fake storage (no network, no key): the file is judged by its content, not its name or claimed type;
// 10 MB is the limit; a PDF with active content is refused however it is hidden (plain, in a compressed object stream, behind #xx name
// escapes, as an action on opening), and a PDF that cannot be fully read is refused; the tutor comes from the token only; the database is
// asked before anything is stored; a failed record deletes the stored file; the stored path is <tutor>/safeguarding/<new id>.<ext>; a
// removal deletes only a file in the tutor's own safeguarding folder; and server/index.ts wires the routes, the CORS headers and the bucket.
// It does NOT prove the database functions (supabase/tests/safeguarding_phase2.sql) or Supabase Storage itself.
import { readFileSync } from 'node:fs';
import zlib from 'node:zlib';
import crypto from 'node:crypto';
import { MAX_FILE_BYTES, MSG, checkPdf, cleanFileName, createSafeguardingUploads, detectFileKind, refusal, sha256Hex, type SafeguardingUploadDeps } from '../../server/safeguardingUploads';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}

// ---- made-up files ----
const enc = (s: string) => new Uint8Array(Buffer.from(s, 'latin1'));
const join = (...parts: (string | Uint8Array)[]) => new Uint8Array(Buffer.concat(parts.map((p) => (typeof p === 'string' ? Buffer.from(p, 'latin1') : Buffer.from(p)))));
function pdf(body: string | Uint8Array): Uint8Array {
  return join('%PDF-1.7\n%\xe2\xe3\xcf\xd3\n', body, '\ntrailer\n<< /Root 1 0 R >>\n%%EOF\n');
}
const CATALOG = '1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R >>\nendobj\n';
const pageText = 'BT /F1 12 Tf 72 720 Td (Made-up test page, not a real document) Tj ET';
const flate = (s: string) => new Uint8Array(zlib.deflateSync(Buffer.from(s, 'latin1')));
const flateContents = flate(pageText);
const CLEAN_PDF = pdf(join(CATALOG, `4 0 obj\n<< /Length ${flateContents.length} /Filter /FlateDecode >>\nstream\n`, flateContents, '\nendstream\nendobj\n'));
const PLAIN_PDF = pdf(`${CATALOG}4 0 obj\n<< /Length ${pageText.length} >>\nstream\n${pageText}\nendstream\nendobj\n`);
const OPEN_TO_PAGE_PDF = pdf(CATALOG.replace('/Pages 2 0 R >>', '/Pages 2 0 R /OpenAction [3 0 R /Fit] >>') + `4 0 obj\n<< /Length ${pageText.length} >>\nstream\n${pageText}\nendstream\nendobj\n`);
const JS_PDF = pdf(CATALOG.replace('/Pages 2 0 R >>', '/Pages 2 0 R /OpenAction << /S /JavaScript /JS (app.alert\\(1\\)) >> >>'));
const ESCAPED_JS_PDF = pdf(CATALOG.replace('/Pages 2 0 R >>', '/Pages 2 0 R /Names << /J#61va#53cript 9 0 R >> >>'));
const objStm = flate('9 0 << /S /JavaScript /JS (this.print\\(\\)) >>');
const HIDDEN_JS_PDF = pdf(join(CATALOG, `8 0 obj\n<< /Type /ObjStm /N 1 /First 4 /Length ${objStm.length} /Filter /FlateDecode >>\nstream\n`, objStm, '\nendstream\nendobj\n'));
const OPEN_ACTION_REF_PDF = pdf(CATALOG.replace('/Pages 2 0 R >>', '/Pages 2 0 R /OpenAction 9 0 R >>'));
const LAUNCH_PDF = pdf(CATALOG + '9 0 obj\n<< /S /Launch /F (calc.exe) >>\nendobj\n');
const EMBEDDED_PDF = pdf(CATALOG + '9 0 obj\n<< /EmbeddedFiles << /Names [(a.exe) 10 0 R] >> >>\nendobj\n');
const AA_PDF = pdf(CATALOG.replace('/Contents 4 0 R >>', '/Contents 4 0 R /AA << /O << /S /SubmitForm >> >> >>'));
const ENCRYPTED_PDF = join(pdf(CATALOG), 'trailer\n<< /Root 1 0 R /Encrypt 11 0 R >>\n');
const A85_PDF = pdf(`${CATALOG}4 0 obj\n<< /Length 10 /Filter /ASCII85Decode >>\nstream\n87cURD]i,"~>\nendstream\nendobj\n`);
const BROKEN_FLATE_PDF = pdf(`${CATALOG}4 0 obj\n<< /Length 9 /Filter /FlateDecode >>\nstream\nnot zlib!\nendstream\nendobj\n`);
const IMAGE_PDF = pdf(join(CATALOG, '5 0 obj\n<< /Type /XObject /Subtype /Image /Width 1 /Height 1 /Filter /DCTDecode /Length 4 >>\nstream\n', new Uint8Array([0xff, 0xd8, 0xff, 0xd9]), '\nendstream\nendobj\n'));
const JPEG = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01, ...new Array(64).fill(0x20), 0xff, 0xd9]);
const PNG = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0, 0, 1, 0, 0, 0, 1, 8, 2, 0, 0, 0, 0x90, 0x77, 0x53, 0xde]);

// ---- fake outside world ----
const TUTOR = '11111111-2222-4333-8444-555555555555';
const OTHER = '99999999-2222-4333-8444-555555555555';
function harness(over: Partial<{ token: string | null; checkError: string; recordError: string; storeError: string; removeData: unknown; removeError: string }> = {}) {
  const calls = { rpc: [] as { name: string; args: Record<string, unknown> }[], store: [] as { path: string; bytes: number; mime: string }[], del: [] as string[], logs: [] as string[] };
  const deps: SafeguardingUploadDeps = {
    userIdFromToken: async (token) => (token === 'good-token' ? (over.token === undefined ? TUTOR : over.token) : null),
    rpc: async (name, args) => {
      calls.rpc.push({ name, args });
      if (name === 'safeguarding_upload_check') return over.checkError ? { data: null, error: { message: over.checkError } } : { data: { ok: true }, error: null };
      if (name === 'safeguarding_record_upload') return over.recordError ? { data: null, error: { message: over.recordError } } : { data: { id: 'doc-1', role: 'X', status: 'pending' }, error: null };
      if (name === 'safeguarding_remove_upload') return over.removeError ? { data: null, error: { message: over.removeError } } : { data: over.removeData ?? { removed: true, delete_path: null }, error: null };
      return { data: null, error: { message: 'unknown' } };
    },
    storeFile: async (path, bytes, mime) => {
      calls.store.push({ path, bytes: bytes.length, mime });
      return { error: over.storeError ?? null };
    },
    deleteFile: async (path) => {
      calls.del.push(path);
      return { error: null };
    },
    newId: () => 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
    log: (l) => calls.logs.push(l),
  };
  return { su: createSafeguardingUploads(deps), calls };
}
const up = (bytes: Uint8Array, extra: Partial<{ authorization: string; role: string; fileName: string; claimedType: string; tooLarge: boolean }> = {}) => ({
  authorization: 'Bearer good-token', role: 'SAPS_69I_REPORT', fileName: 'made-up.pdf', claimedType: 'application/pdf', bytes, ...extra,
});

async function main() {
  // ---- what a file is: by its first bytes ----
  check('a PDF, a JPEG and a PNG are known by their first bytes', detectFileKind(CLEAN_PDF)?.ext === 'pdf' && detectFileKind(JPEG)?.ext === 'jpg' && detectFileKind(PNG)?.ext === 'png');
  check('a text file, a program, a GIF, a Word file and nothing at all are not', [enc('hello'), enc('MZ\x90\x00'), enc('GIF89a'), new Uint8Array([0x50, 0x4b, 0x03, 0x04]), new Uint8Array(0)].every((b) => detectFileKind(b) === null));
  check('"%PDF" without the dash is not a PDF', detectFileKind(enc('%PDF1.7')) === null);

  // ---- PDFs: active content ----
  check('a clean PDF with a compressed page passes', checkPdf(CLEAN_PDF).ok === true, JSON.stringify(checkPdf(CLEAN_PDF)));
  check('a clean PDF with a plain page passes', checkPdf(PLAIN_PDF).ok === true, JSON.stringify(checkPdf(PLAIN_PDF)));
  check('a PDF that opens at a page ([3 0 R /Fit]) passes', checkPdf(OPEN_TO_PAGE_PDF).ok === true, JSON.stringify(checkPdf(OPEN_TO_PAGE_PDF)));
  check('a PDF with a picture (JPEG inside) passes', checkPdf(IMAGE_PDF).ok === true, JSON.stringify(checkPdf(IMAGE_PDF)));
  for (const [name, file] of [['a script run on opening', JS_PDF], ['a script name hidden as /J#61va#53cript', ESCAPED_JS_PDF], ['a script hidden in a compressed object stream', HIDDEN_JS_PDF],
    ['an action on opening given by reference', OPEN_ACTION_REF_PDF], ['a launch action', LAUNCH_PDF], ['an embedded file', EMBEDDED_PDF], ['a page action that submits a form', AA_PDF]] as const) {
    const v = checkPdf(file);
    check(`refused: ${name}`, 'reason' in v && v.reason === 'active_content', JSON.stringify(v));
  }
  for (const [name, file] of [['an encrypted PDF', ENCRYPTED_PDF], ['a part in a format that cannot be checked (ASCII85)', A85_PDF], ['a compressed part that does not open', BROKEN_FLATE_PDF]] as const) {
    const v = checkPdf(file);
    check(`refused as unreadable: ${name}`, 'reason' in v && v.reason === 'unreadable', JSON.stringify(v));
  }

  // ---- names and checksums ----
  check('a file name loses its folders and control characters', cleanFileName('..%2F..%2Fsecret%0A.pdf') === 'secret.pdf' && cleanFileName('C:\\Users\\x\\scan 1.jpg') === 'scan 1.jpg', cleanFileName('..%2F..%2Fsecret%0A.pdf'));
  check('a long name keeps its end (the extension) and at most 120 characters', cleanFileName('a'.repeat(300) + '.pdf').length === 120 && cleanFileName('a'.repeat(300) + '.pdf').endsWith('.pdf'));
  check('the checksum is sha256 of the bytes', sha256Hex(CLEAN_PDF) === crypto.createHash('sha256').update(CLEAN_PDF).digest('hex') && /^[0-9a-f]{64}$/.test(sha256Hex(PNG)));

  // ---- the upload route ----
  {
    const h = harness();
    const r = await h.su.upload(up(CLEAN_PDF));
    const rec = h.calls.rpc.find((c) => c.name === 'safeguarding_record_upload');
    check('a clean PDF: 200, checked with the database first, then stored, then recorded', r.status === 200 && h.calls.rpc.map((c) => c.name).join(',') === 'safeguarding_upload_check,safeguarding_record_upload' && h.calls.store.length === 1, JSON.stringify(r));
    check('it is stored at <tutor>/safeguarding/<new id>.pdf as application/pdf', h.calls.store[0]?.path === `${TUTOR}/safeguarding/aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee.pdf` && h.calls.store[0]?.mime === 'application/pdf');
    check('the record gets the tutor from the token, the real type, the path, name, type, size and checksum', rec?.args.p_tutor === TUTOR && rec?.args.p_type === 'saps_69i_report' && rec?.args.p_path === h.calls.store[0]?.path
      && rec?.args.p_original_filename === 'made-up.pdf' && rec?.args.p_detected_mime === 'application/pdf' && rec?.args.p_bytes === CLEAN_PDF.length && rec?.args.p_sha256 === sha256Hex(CLEAN_PDF), JSON.stringify(rec));
  }
  for (const [role, type] of [['CERTIFIED_IDENTITY_DOCUMENT', 'certified_identity_document'], ['NRSO_CLEARANCE', 'nrso_clearance'], ['NCPR_CLEARANCE', 'child_protection_register_clearance']]) {
    const h = harness();
    await h.su.upload(up(JPEG, { role, fileName: 'photo.jpeg', claimedType: 'image/jpeg' }));
    check(`${role} is stored as ${type} (a JPEG as .jpg)`, h.calls.rpc[0]?.args.p_type === type && h.calls.store[0]?.path.endsWith('.jpg') && h.calls.store[0]?.mime === 'image/jpeg');
  }
  {
    const h = harness();
    const r = await h.su.upload(up(PNG, { role: 'saps_69i_report', fileName: 'scan.PNG', claimedType: 'image/png' }));
    check('a PNG with a capital extension and a lower-case role is accepted', r.status === 200 && h.calls.store[0]?.path.endsWith('.png'), JSON.stringify(r));
  }
  for (const [name, input, status, msg] of [
    ['no token', up(CLEAN_PDF, { authorization: '' }), 401, MSG.signIn],
    ['an expired token', up(CLEAN_PDF, { authorization: 'Bearer old-token' }), 401, MSG.expired],
    ['no document type', up(CLEAN_PDF, { role: '' }), 400, MSG.whichDocument],
    ['a SAPS 365 certificate (not a form upload; line 186)', up(CLEAN_PDF, { role: 'SAPS_365_CERTIFICATE' }), 400, MSG.whichDocument],
    ['a Huru report (an admin classification only; line 186 (b))', up(CLEAN_PDF, { role: 'HURU_CRIMINAL_REPORT' }), 400, MSG.whichDocument],
    ['the old ID type', up(CLEAN_PDF, { role: 'identity_doc' }), 400, MSG.whichDocument],
    ['a file over 10 MB (stopped while reading)', up(CLEAN_PDF, { tooLarge: true }), 413, MSG.tooLarge],
    ['a file of 10 MB and one byte', up(join(CLEAN_PDF, new Uint8Array(MAX_FILE_BYTES + 1 - CLEAN_PDF.length))), 413, MSG.tooLarge],
    ['an empty file', up(new Uint8Array(0)), 400, MSG.empty],
    ['a Word file named .pdf', up(new Uint8Array([0x50, 0x4b, 0x03, 0x04, 1, 2, 3]), { fileName: 'cv.pdf' }), 415, MSG.wrongType],
    ['a PDF named .png', up(CLEAN_PDF, { fileName: 'scan.png' }), 415, MSG.nameMismatch],
    ['a PDF said by the browser to be a PNG', up(CLEAN_PDF, { claimedType: 'image/png' }), 415, MSG.nameMismatch],
    ['a PNG named .exe', up(PNG, { fileName: 'scan.exe', claimedType: 'image/png' }), 415, MSG.nameMismatch],
  ] as const) {
    const h = harness();
    const r = await h.su.upload(input);
    check(`refused, nothing asked or stored: ${name} (${status})`, r.status === status && r.body.error === msg && h.calls.rpc.length === 0 && h.calls.store.length === 0, JSON.stringify(r));
  }
  {
    const h = harness();
    const r = await h.su.upload(up(HIDDEN_JS_PDF));
    check('a PDF with a hidden script: 422 with words for the tutor, nothing asked or stored', r.status === 422 && String(r.body.error).startsWith('This PDF contains a script') && r.body.code === 'active_content' && h.calls.rpc.length === 0 && h.calls.store.length === 0, JSON.stringify(r));
    const r2 = await harness().su.upload(up(ENCRYPTED_PDF));
    check('an encrypted PDF: 422 "cannot be checked"', r2.status === 422 && r2.body.code === 'unreadable' && String(r2.body.error).includes('cannot be checked'), JSON.stringify(r2));
  }
  {
    const h = harness();
    const r = await h.su.upload(up(join(CLEAN_PDF, new Uint8Array(MAX_FILE_BYTES - CLEAN_PDF.length))));
    check('exactly 10 MB is allowed', r.status === 200, JSON.stringify(r));
  }
  for (const [code, status] of [['safeguarding_form_closed: the safeguarding form is not open', 404], ['too_many_files: at most 5 files for one document', 409], ['submitted_locked: x', 409], ['documents_kept: x', 403], ['not_a_tutor: x', 403]] as const) {
    const h = harness({ checkError: code });
    const r = await h.su.upload(up(CLEAN_PDF));
    check(`the database says ${code.split(':')[0]}: ${status}, nothing stored`, r.status === status && r.body.code === code.split(':')[0] && h.calls.store.length === 0, JSON.stringify(r));
  }
  {
    const h = harness({ storeError: 'The resource already exists' });
    const r = await h.su.upload(up(CLEAN_PDF));
    check('storage fails: 502, nothing recorded, the reason logged without the file', r.status === 502 && !h.calls.rpc.some((c) => c.name === 'safeguarding_record_upload') && h.calls.logs.length === 1, JSON.stringify(r));
  }
  {
    const h = harness({ recordError: 'duplicate_file: this file is already uploaded (SAPS_69I_REPORT)' });
    const r = await h.su.upload(up(CLEAN_PDF));
    check('the record is refused (same file twice): 409 and the stored file is deleted again', r.status === 409 && r.body.code === 'duplicate_file' && h.calls.del[0] === h.calls.store[0]?.path, JSON.stringify({ r, del: h.calls.del }));
  }
  {
    const r = refusal({ message: 'permission denied for function safeguarding_record_upload' });
    check('an unexpected database error is a plain 500 (no database words reach the tutor)', r.status === 500 && r.body.error === MSG.failed);
  }

  // ---- removing a file ----
  {
    const h = harness({ removeData: { removed: true, delete_path: `${TUTOR}/safeguarding/x.pdf` } });
    const r = await h.su.remove({ authorization: 'Bearer good-token', documentId: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee' });
    check('removed before submission: the stored file is deleted', r.status === 200 && h.calls.rpc[0]?.args.p_tutor === TUTOR && h.calls.del.join() === `${TUTOR}/safeguarding/x.pdf`, JSON.stringify(r));
  }
  {
    const h = harness({ removeData: { removed: true, delete_path: null } });
    await h.su.remove({ authorization: 'Bearer good-token', documentId: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee' });
    check('a reused file, or one replaced after submission: no stored file is deleted', h.calls.del.length === 0);
  }
  {
    const h = harness({ removeData: { removed: true, delete_path: `${OTHER}/safeguarding/x.pdf` } });
    await h.su.remove({ authorization: 'Bearer good-token', documentId: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee' });
    const h2 = harness({ removeData: { removed: true, delete_path: `${TUTOR}/id.pdf` } });
    await h2.su.remove({ authorization: 'Bearer good-token', documentId: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee' });
    check('a path outside the tutor\'s own safeguarding folder is never deleted', h.calls.del.length === 0 && h2.calls.del.length === 0);
  }
  {
    const h = harness();
    const r = await h.su.remove({ authorization: 'Bearer good-token', documentId: '../x' });
    const h2 = harness({ removeError: 'submitted_locked: your information was submitted; ask for a correction to change it' });
    const r2 = await h2.su.remove({ authorization: 'Bearer good-token', documentId: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee' });
    const r3 = await harness().su.remove({ documentId: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee' });
    check('removal: a bad id is 404 without asking; a locked file is 409; no token is 401', r.status === 404 && h.calls.rpc.length === 0 && r2.status === 409 && h2.calls.del.length === 0 && r3.status === 401);
  }

  // ---- wiring ----
  const index = readFileSync(new URL('../../server/index.ts', import.meta.url), 'utf8');
  const mod = readFileSync(new URL('../../server/safeguardingUploads.ts', import.meta.url), 'utf8');
  check('server/index.ts mounts the routes with the rate limiter', /mountSafeguardingUploadRoutes\(app, createSafeguardingUploads\(/.test(index) && /\}\), \{ rateLimit \}\);/.test(index));
  check('the browser may send the three file headers (CORS)', /Access-Control-Allow-Headers', 'Content-Type, Authorization, X-Document-Type, X-File-Name, X-File-Type'/.test(index));
  check('files go to the private tutor-documents bucket and never overwrite', /storage\.from\('tutor-documents'\)\.upload\(path, bytes, \{ contentType: mime, upsert: false \}\)/.test(index));
  check('the module calls no outside service (no fetch, no address; nothing talks to Huru)', !/fetch\(|https?:\/\//.test(mod));
  check('the route reads at most 10 MB and the routes are the two of the spec', /readBody\(req, MAX_FILE_BYTES\)/.test(mod) && /'\/api\/safeguarding\/documents'/.test(mod) && /'\/api\/safeguarding\/documents\/:id\/remove'/.test(mod));

  console.log(failed === 0 ? '\nPASS safeguarding uploads' : `\nFAIL safeguarding uploads: ${failed}`);
  process.exit(failed === 0 ? 0 : 1);
}
main();
