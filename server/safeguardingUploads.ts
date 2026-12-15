// SAFEGUARDING PHASE 2 (PM line 187 (c)): the server upload route for the tutor's safeguarding documents.
//
// The browser never writes a safeguarding file itself: the storage rules refuse every signed-in account in <tutor>/safeguarding/ (migration
// 20261225110000). The tutor's page sends the file's bytes here with their access token; this file
//   - takes the tutor from the token, never from the request;
//   - checks the file by its CONTENT (the first bytes say PDF, JPEG or PNG; the name's extension and the type the browser claims must agree);
//   - allows at most 10 MB a file (5 files a document is the database's count, safeguarding_upload_check);
//   - refuses a PDF with active content (scripts, launch or form-submit actions, an action that runs on opening, embedded files, rich media,
//     XFA forms) and a PDF it cannot fully read (encrypted, or a compressed part it cannot open);
//   - asks the database first (switch, tutor, safety hold, lock, count), stores the file under a new name with the server key, then records it;
//     if recording fails the stored file is deleted again.
// The record says scan_status = not_scanned: no virus scanner runs in phase 2. The old upload path in the browser (5 MB, other documents) is unchanged.
// Nothing here talks to Huru or any outside service (PM line 186 (a)).
import crypto from 'node:crypto';
import zlib from 'node:zlib';
import type { Application, Request, RequestHandler, Response } from 'express';

export const MAX_FILE_BYTES = 10 * 1024 * 1024;

// The four documents a tutor can add in phase 2 (their role names, as the form shows them) and the stored type of each.
export const ROLE_TYPES: Record<string, string> = {
  CERTIFIED_IDENTITY_DOCUMENT: 'certified_identity_document',
  SAPS_69I_REPORT: 'saps_69i_report',
  NRSO_CLEARANCE: 'nrso_clearance',
  NCPR_CLEARANCE: 'child_protection_register_clearance',
};

export type FileKind = { mime: 'application/pdf' | 'image/jpeg' | 'image/png'; ext: 'pdf' | 'jpg' | 'png' };

// What the first bytes say the file is, or null.
export function detectFileKind(bytes: Uint8Array): FileKind | null {
  const b = bytes;
  if (b.length >= 5 && b[0] === 0x25 && b[1] === 0x50 && b[2] === 0x44 && b[3] === 0x46 && b[4] === 0x2d) return { mime: 'application/pdf', ext: 'pdf' };
  if (b.length >= 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return { mime: 'image/jpeg', ext: 'jpg' };
  if (b.length >= 8 && b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47 && b[4] === 0x0d && b[5] === 0x0a && b[6] === 0x1a && b[7] === 0x0a) {
    return { mime: 'image/png', ext: 'png' };
  }
  return null;
}

const EXTENSIONS: Record<FileKind['mime'], string[]> = {
  'application/pdf': ['pdf'],
  'image/jpeg': ['jpg', 'jpeg'],
  'image/png': ['png'],
};
const CLAIMED_TYPES: Record<FileKind['mime'], string[]> = {
  'application/pdf': ['application/pdf'],
  'image/jpeg': ['image/jpeg', 'image/jpg', 'image/pjpeg'],
  'image/png': ['image/png'],
};

// The name as it is shown back to the tutor: no folders, no control characters, at most 120 characters.
export function cleanFileName(raw: string | undefined | null): string {
  let name = String(raw ?? '');
  try {
    name = decodeURIComponent(name);
  } catch {
    // keep it as sent
  }
  name = name.split(/[\\/]/).pop() ?? '';
  // eslint-disable-next-line no-control-regex
  name = name.replace(/[\u0000-\u001f\u007f]/g, '').replace(/\s+/g, ' ').trim();
  return name.slice(-120);
}

export function sha256Hex(bytes: Uint8Array): string {
  return crypto.createHash('sha256').update(bytes).digest('hex');
}

// ---- PDF: active content ----------------------------------------------------------------------------------------------------------------------
// Names in a PDF may hide letters as #xx (/J#61vaScript is /JavaScript). They are decoded before looking.
function decodePdfNames(text: string): string {
  return text.replace(/\/[^\s/<>[\]()%{}]+/g, (name) => name.replace(/#([0-9A-Fa-f]{2})/g, (_m, hex: string) => String.fromCharCode(parseInt(hex, 16))));
}

const ACTIVE_KEYS: { pattern: RegExp; what: string }[] = [
  { pattern: /\/JavaScript\b/, what: 'a script' },
  { pattern: /\/JS\b/, what: 'a script' },
  { pattern: /\/Launch\b/, what: 'an action that starts a program' },
  { pattern: /\/EmbeddedFiles?\b/, what: 'an attached file' },
  { pattern: /\/RichMedia\b/, what: 'rich media' },
  { pattern: /\/SubmitForm\b/, what: 'a form that sends data' },
  { pattern: /\/ImportData\b/, what: 'a form that loads data' },
  { pattern: /\/GoToE\b/, what: 'a link into an attached file' },
  { pattern: /\/XFA\b/, what: 'an XFA form' },
  { pattern: /\/AA\s*<</, what: 'an action that runs by itself' },
  { pattern: /\/AA\s+\d+\s+\d+\s+R\b/, what: 'an action that runs by itself' },
  // An /OpenAction that is a page to show ([3 0 R /Fit]) is harmless; one that is an action dictionary, or points at one, is not.
  { pattern: /\/OpenAction\s*<</, what: 'an action that runs on opening' },
  { pattern: /\/OpenAction\s+\d+\s+\d+\s+R\b/, what: 'an action that runs on opening' },
];
const IMAGE_FILTERS = new Set(['DCTDecode', 'JPXDecode', 'CCITTFaxDecode', 'JBIG2Decode']);
const MAX_INFLATED_BYTES = 40 * 1024 * 1024;
const MAX_STREAMS = 5000;

export type PdfVerdict = { ok: true } | { ok: false; reason: 'active_content'; what: string } | { ok: false; reason: 'unreadable'; what: string };

function findActive(text: string): string | null {
  const t = decodePdfNames(text);
  for (const k of ACTIVE_KEYS) if (k.pattern.test(t)) return k.what;
  return null;
}

// Reads the whole file as Latin-1 text (one character a byte), looks at every object outside streams, and opens every compressed stream
// (FlateDecode) to look inside it too (object streams hide whole objects there). A stream with any other text filter cannot be read and
// is refused; image streams (JPEG and the scanner formats) are left as they are.
export function checkPdf(bytes: Uint8Array): PdfVerdict {
  const text = Buffer.from(bytes.buffer, bytes.byteOffset, bytes.byteLength).toString('latin1');
  if (/\/Encrypt\b/.test(decodePdfNames(text))) return { ok: false, reason: 'unreadable', what: 'it is protected with a password or encryption' };
  let outside = '';
  let cursor = 0;
  let inflated = 0;
  let streams = 0;
  const streamStart = /stream\r?\n/g;
  let m: RegExpExecArray | null;
  while ((m = streamStart.exec(text)) !== null) {
    // the dictionary of this stream: the text since the last "obj" (or "endstream") before it
    const before = text.slice(cursor, m.index);
    const dictStart = Math.max(before.lastIndexOf('obj'), 0);
    const dict = before.slice(dictStart);
    if (!/<<[\s\S]*>>\s*$/.test(dict)) continue; // "stream" inside something that is not a stream dictionary
    outside += before;
    const dataStart = m.index + m[0].length;
    const end = text.indexOf('endstream', dataStart);
    if (end < 0) return { ok: false, reason: 'unreadable', what: 'a part of it is cut off' };
    streams += 1;
    if (streams > MAX_STREAMS) return { ok: false, reason: 'unreadable', what: 'it has too many parts' };
    let data = bytes.subarray(dataStart, end);
    // drop the end-of-line before "endstream"
    if (data.length && data[data.length - 1] === 0x0a) data = data.subarray(0, data.length - 1);
    if (data.length && data[data.length - 1] === 0x0d) data = data.subarray(0, data.length - 1);
    const d = decodePdfNames(dict);
    const filterMatch = d.match(/\/Filter\s*(\[[^\]]*\]|\/[A-Za-z0-9]+)/);
    const filters = filterMatch ? (filterMatch[1].match(/\/[A-Za-z0-9]+/g) ?? []).map((f) => f.slice(1)) : [];
    if (/\/Subtype\s*\/Image\b/.test(d)) {
      // a picture holds no actions; a scanned page can be tens of MB once opened, so it is not opened
    } else if (filters.length === 0) {
      const found = findActive(Buffer.from(data).toString('latin1'));
      if (found) return { ok: false, reason: 'active_content', what: found };
    } else if (filters.length === 1 && filters[0] === 'FlateDecode') {
      let out: Buffer;
      try {
        out = zlib.inflateSync(data, { maxOutputLength: Math.max(MAX_INFLATED_BYTES - inflated, 1) });
      } catch {
        return { ok: false, reason: 'unreadable', what: 'a compressed part cannot be opened' };
      }
      inflated += out.length;
      const found = findActive(out.toString('latin1'));
      if (found) return { ok: false, reason: 'active_content', what: found };
    } else if (!filters.every((f) => IMAGE_FILTERS.has(f))) {
      return { ok: false, reason: 'unreadable', what: 'a part of it uses a format that cannot be checked' };
    }
    cursor = end + 'endstream'.length;
    streamStart.lastIndex = cursor;
  }
  outside += text.slice(cursor);
  const found = findActive(outside);
  if (found) return { ok: false, reason: 'active_content', what: found };
  return { ok: true };
}

// ---- the routes' logic, with its outside world passed in (so it is tested without a network) ----------------------------------------------
export type DbError = { message: string; code?: string } | null;
export type SafeguardingUploadDeps = {
  userIdFromToken: (token: string) => Promise<string | null>;
  rpc: (name: string, args: Record<string, unknown>) => Promise<{ data: unknown; error: DbError }>;
  storeFile: (path: string, bytes: Uint8Array, mime: string) => Promise<{ error: string | null }>;
  deleteFile: (path: string) => Promise<{ error: string | null }>;
  newId?: () => string;
  log?: (line: string) => void;
};
export type Reply = { status: number; body: Record<string, unknown> };

export const MSG = {
  signIn: 'Sign in first.',
  expired: 'Your sign-in has expired. Sign in again.',
  whichDocument: 'Choose which document this file is for.',
  empty: 'This file is empty. Choose the file again.',
  tooLarge: 'This file is larger than 10 MB. Upload a smaller copy, or take a photo of each page.',
  wrongType: 'Upload a PDF, JPG or PNG file.',
  nameMismatch: 'The file name does not match what is inside the file. Save it again as a PDF, JPG or PNG and upload that.',
  active: (what: string) => `This PDF contains ${what}, so it cannot be accepted. Print it to PDF again, or upload a photo or scan of the page.`,
  unreadable: (what: string) => `This PDF cannot be checked because ${what}. Save it again as an ordinary PDF, or upload a photo or scan of the page.`,
  storeFailed: 'The file could not be saved. Try again.',
  notFound: 'That file is not there any more.',
  failed: 'Something went wrong. Try again.',
};

// The database's refusals start with a code ("too_many_files: ..."); the part after it is written for the tutor.
const CODE_STATUS: Record<string, number> = {
  safeguarding_form_closed: 404,
  not_a_tutor: 403,
  type_not_allowed: 400,
  documents_kept: 403,
  already_accepted: 409,
  submitted_locked: 409,
  too_many_files: 409,
  too_large: 413,
  duplicate_file: 409,
  invalid_field: 400,
  not_found: 404,
};
const TUTOR_WORDS: Record<string, string> = {
  safeguarding_form_closed: 'The safeguarding form is not open.',
  not_a_tutor: 'Only a tutor can add these documents.',
  type_not_allowed: 'This document cannot be added here.',
  documents_kept: 'Your documents cannot be changed right now.',
  already_accepted: 'This document was already accepted.',
  submitted_locked: 'Your information was submitted. Ask for a correction to change it.',
  too_many_files: 'You can add at most 5 files for one document.',
  too_large: MSG.tooLarge,
  duplicate_file: 'This file is already uploaded.',
  not_found: MSG.notFound,
};
export function refusal(error: DbError): Reply {
  const code = /^([a-z_]+):/.exec(error?.message ?? '')?.[1] ?? '';
  const status = CODE_STATUS[code];
  if (!status) return { status: 500, body: { error: MSG.failed } };
  return { status, body: { error: TUTOR_WORDS[code] ?? MSG.failed, code } };
}

export function createSafeguardingUploads(deps: SafeguardingUploadDeps) {
  const newId = deps.newId ?? (() => crypto.randomUUID());
  const log = deps.log ?? ((line: string) => console.error(line));

  async function tutorFrom(authorization: string | undefined): Promise<string | Reply> {
    const token = authorization?.replace(/^Bearer\s+/i, '').trim();
    if (!token) return { status: 401, body: { error: MSG.signIn } };
    const id = await deps.userIdFromToken(token).catch(() => null);
    return id ?? { status: 401, body: { error: MSG.expired } };
  }

  async function upload(input: { authorization?: string; role?: string; fileName?: string; claimedType?: string; bytes: Uint8Array; tooLarge?: boolean }): Promise<Reply> {
    const tutor = await tutorFrom(input.authorization);
    if (typeof tutor !== 'string') return tutor;
    const role = String(input.role ?? '').trim().toUpperCase();
    const type = ROLE_TYPES[role];
    if (!type) return { status: 400, body: { error: MSG.whichDocument } };
    if (input.tooLarge || input.bytes.length > MAX_FILE_BYTES) return { status: 413, body: { error: MSG.tooLarge } };
    if (input.bytes.length === 0) return { status: 400, body: { error: MSG.empty } };
    const kind = detectFileKind(input.bytes);
    if (!kind) return { status: 415, body: { error: MSG.wrongType } };
    const fileName = cleanFileName(input.fileName) || `document.${kind.ext}`;
    const ext = /\.([A-Za-z0-9]{1,5})$/.exec(fileName)?.[1]?.toLowerCase();
    if (ext && !EXTENSIONS[kind.mime].includes(ext)) return { status: 415, body: { error: MSG.nameMismatch } };
    const claimed = String(input.claimedType ?? '').trim().toLowerCase();
    if (claimed && claimed !== 'application/octet-stream' && !CLAIMED_TYPES[kind.mime].includes(claimed)) return { status: 415, body: { error: MSG.nameMismatch } };
    if (kind.mime === 'application/pdf') {
      const verdict = checkPdf(input.bytes);
      if ('reason' in verdict) return { status: 422, body: { error: verdict.reason === 'active_content' ? MSG.active(verdict.what) : MSG.unreadable(verdict.what), code: verdict.reason } };
    }
    const check = await deps.rpc('safeguarding_upload_check', { p_tutor: tutor, p_type: type });
    if (check.error) return refusal(check.error);
    const sha = sha256Hex(input.bytes);
    const path = `${tutor}/safeguarding/${newId()}.${kind.ext}`;
    const stored = await deps.storeFile(path, input.bytes, kind.mime);
    if (stored.error) {
      log(`safeguarding upload: storing failed (${stored.error})`);
      return { status: 502, body: { error: MSG.storeFailed } };
    }
    const recorded = await deps.rpc('safeguarding_record_upload', {
      p_tutor: tutor, p_type: type, p_path: path, p_original_filename: fileName, p_detected_mime: kind.mime, p_bytes: input.bytes.length, p_sha256: sha,
    });
    if (recorded.error) {
      const undo = await deps.deleteFile(path).catch((e: unknown) => ({ error: String(e) }));
      if (undo.error) log(`safeguarding upload: recording failed and the stored file could not be deleted (${undo.error})`);
      return refusal(recorded.error);
    }
    return { status: 200, body: { document: recorded.data } };
  }

  async function remove(input: { authorization?: string; documentId?: string }): Promise<Reply> {
    const tutor = await tutorFrom(input.authorization);
    if (typeof tutor !== 'string') return tutor;
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(input.documentId ?? '')) return { status: 404, body: { error: MSG.notFound } };
    const result = await deps.rpc('safeguarding_remove_upload', { p_tutor: tutor, p_document: input.documentId });
    if (result.error) return refusal(result.error);
    const deletePath = (result.data as { delete_path?: string | null } | null)?.delete_path ?? null;
    // Only a file in this tutor's own safeguarding folder is ever deleted here (a reused file stays with the document it came from).
    if (deletePath && deletePath.startsWith(`${tutor}/safeguarding/`)) {
      const gone = await deps.deleteFile(deletePath).catch((e: unknown) => ({ error: String(e) }));
      if (gone.error) log(`safeguarding remove: the stored file could not be deleted (${gone.error})`);
    }
    return { status: 200, body: { removed: true } };
  }

  return { upload, remove };
}
export type SafeguardingUploads = ReturnType<typeof createSafeguardingUploads>;

// Reads the raw request body up to the limit (the generic JSON reader in index.ts leaves non-JSON bodies alone).
function readBody(req: Request, limit: number): Promise<{ bytes: Uint8Array; tooLarge: boolean }> {
  return new Promise((resolve, reject) => {
    const chunks: Buffer[] = [];
    let size = 0;
    let tooLarge = false;
    req.on('data', (chunk: Buffer) => {
      size += chunk.length;
      if (size > limit) tooLarge = true;
      else chunks.push(chunk);
    });
    req.on('error', reject);
    req.on('end', () => resolve({ bytes: tooLarge ? new Uint8Array(0) : new Uint8Array(Buffer.concat(chunks)), tooLarge }));
  });
}

type RateLimit = (maxRequests: number, windowMs: number) => RequestHandler;
export function mountSafeguardingUploadRoutes(app: Application, su: SafeguardingUploads, opts: { rateLimit: RateLimit }): void {
  app.post('/api/safeguarding/documents', opts.rateLimit(20, 60_000), async (req: Request, res: Response) => {
    try {
      const body = await readBody(req, MAX_FILE_BYTES);
      const reply = await su.upload({
        authorization: req.headers.authorization,
        role: req.header('x-document-type'),
        fileName: req.header('x-file-name'),
        claimedType: req.header('x-file-type'),
        bytes: body.bytes,
        tooLarge: body.tooLarge,
      });
      res.set('Cache-Control', 'no-store').status(reply.status).json(reply.body);
    } catch {
      res.status(500).json({ error: MSG.failed });
    }
  });
  app.post('/api/safeguarding/documents/:id/remove', opts.rateLimit(30, 60_000), async (req: Request, res: Response) => {
    try {
      const reply = await su.remove({ authorization: req.headers.authorization, documentId: req.params.id });
      res.set('Cache-Control', 'no-store').status(reply.status).json(reply.body);
    } catch {
      res.status(500).json({ error: MSG.failed });
    }
  });
}
