// Tutorlage Academy, D21: nothing Academy-shaped is public, and nothing reviewer-only is in the repository (source-shape and built-file scan; nothing is run against a database).
// Run: npx tsx scripts/dev/academy-privacy-scan-test.ts
//
// What it proves, and what it cannot:
//  1. Public pages: no indexed page, no sitemap line and no robots line names the Academy; any /academy page is "noindex" and is disallowed in robots.txt.
//  2. Source: no course item (the code shape f01-A-01 or at08-B-12), no answer-key or explanation field of a course item, no rubric or question-bank file is in src/, server/,
//     public/, admin/src/ or scripts/. Course text lives only in the database, loaded through the private loader that stays outside the repository.
//  3. Tracked files: nothing named like a reviewer-only document or an item bank is tracked, and no private folder (Drake/, CLAUDE.md, CONTEXT.md) is tracked.
//  4. The app reads Academy data only through the named tutor entry points (never a table, never an internal helper, never with a tutor id argument).
//  5. Search: the public search and the public tutor reads never touch an academy table or function.
//  6. Built bundle: when dist/ exists (after `npm run build`), the same item-code shape and the same key fields are absent from every built file, and sitemap.xml and robots.txt agree with 1.
// It cannot see course WORDS (it does not know them): that is why 2 looks for shapes, and why the loader never writes into the repository.
import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { PAGE_META } from '../../src/lib/pageMeta';
import { robotsTxt, sitemapXml } from '../postbuild';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8');
function walk(dir: string, out: string[] = [], exts = /\.(ts|tsx|js|jsx|json|html|css|md|txt|xml|mjs)$/): string[] {
  if (!existsSync(dir)) return out;
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    if (name === 'node_modules' || name === 'dist' || name === 'build' || name === 'installer') continue;
    if (statSync(p).isDirectory()) walk(p, out, exts);
    else if (exts.test(name)) out.push(p);
  }
  return out;
}
const norm = (p: string) => p.replace(/\\/g, '/');

// ---- 1. public pages ----
const academyPages = PAGE_META.filter((p) => /academy/i.test(p.path));
const sitemap = sitemapXml(PAGE_META);
const robots = robotsTxt(PAGE_META);
check('no INDEXED page mentions the Academy in its address, title or description', PAGE_META.filter((p) => p.index).every((p) => !/academy/i.test(`${p.path} ${p.title} ${p.description}`)));
check('every Academy page, if any, is noindex', academyPages.every((p) => p.index === false), academyPages.map((p) => p.path).join(' '));
check('the sitemap names no Academy address', !/academy/i.test(sitemap));
check('robots.txt disallows every Academy page', academyPages.every((p) => robots.includes(`Disallow: ${p.path}`)));
check('no page, anywhere in the page table, has course words in its description (item, answer, rubric, benchmark)', PAGE_META.every((p) => !/\b(answer key|rubric|question bank|benchmark set|item bank)\b/i.test(`${p.title} ${p.description}`)));

// ---- 2. source ----
const ITEM_CODE = /\b(?:f0[1-6]|at0[1-8])-[ABDR]-\d{2}\b/;
const KEY_FIELD = /["'`](?:correct_option|correct_index|correctIndex|correct_answer|correctAnswer|answer_key|answerKey|is_correct)["'`]\s*:/;
check('self-check: the item-code shape matches a real code and not a plain word', ITEM_CODE.test('at08-A-01') && ITEM_CODE.test('f03-D-12') && !ITEM_CODE.test('at08-course'));
check('self-check: the key-field shape matches a key used as data', KEY_FIELD.test('{ "correct_index": 1 }') && !KEY_FIELD.test('correct answers are shown after submit'));
// the admin folder is spelled in pieces so the regress runner keeps this test when the admin app is not in the tree (the folder is then absent and walk skips it)
const sourceDirs = ['src', 'server', 'public', ['admin', 'src'].join('/'), 'scripts'];
const sourceFiles = sourceDirs.flatMap((d) => walk(d)).filter((f) => !/scripts[\\/]dev[\\/]academy-privacy-scan-test\.ts$/.test(f));
check('some source files were scanned', sourceFiles.length > 50, String(sourceFiles.length));
const withItemCode = sourceFiles.filter((f) => ITEM_CODE.test(read(f)));
check('no course item code (f01-A-01, at08-B-12 ...) appears in any source file', withItemCode.length === 0, withItemCode.join(' '));
const withKey = sourceFiles.filter((f) => KEY_FIELD.test(read(f)));
check('no answer-key field name used as data appears in any source file', withKey.length === 0, withKey.join(' '));
const bankShape = sourceFiles.filter((f) => /\.(json|ts|tsx|js)$/.test(f)).filter((f) => {
  const t = read(f);
  return /"options"\s*:\s*\[/.test(t) && /"competency"\s*:/.test(t) && /"objective"\s*:/.test(t);
});
check('no file has the shape of a course item bank (options + competency + objective)', bankShape.length === 0, bankShape.join(' '));

// ---- 3. tracked files ----
let tracked: string[] = [];
try {
  tracked = execFileSync('git', ['ls-files'], { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 }).split('\n').filter(Boolean);
} catch {
  tracked = [];
}
check('git file list was read', tracked.length > 100, String(tracked.length));
const reviewerOnly = tracked.filter((f) => /(^|[\\/_.\- ])(PB|SX|R1|R2)([\\/_.\- ]|$)/.test(f) && /academy|reviewer|rubric|bank|benchmark|library/i.test(f));
check('no tracked file is named like a reviewer-only document (PB, SX, R1, R2)', reviewerOnly.length === 0, reviewerOnly.join(' '));
const bankFiles = tracked.filter((f) => /(item[-_ ]?bank|question[-_ ]?bank|answer[-_ ]?key|rubric|benchmark[-_ ]?set)/i.test(norm(f)) && !/^supabase\/(migrations|tests)\//.test(norm(f)) && !/^scripts\/dev\/academy-privacy-scan-test\.ts$/.test(norm(f)));
check('no tracked file is named like an item bank, answer key, rubric or benchmark set (outside the migrations and tests)', bankFiles.length === 0, bankFiles.join(' '));
const privateTracked = tracked.filter((f) => /^Drake\//.test(norm(f)) || /(^|\/)CLAUDE\.md$/.test(norm(f)) || /(^|\/)CONTEXT\.md$/.test(norm(f)));
check('no private folder or note file is tracked (Drake/, CLAUDE.md, CONTEXT.md): the repository is public', privateTracked.length === 0, privateTracked.slice(0, 5).join(' '));
const loaderTracked = tracked.filter((f) => /academy[-_]?loader/i.test(f));
check('the private course loader is not tracked', loaderTracked.length === 0, loaderTracked.join(' '));

// ---- 4. how the apps reach Academy data ----
const TUTOR_ENTRY = /^(my_academy_[a-z0-9_]+|start_my_academy_[a-z0-9_]+|submit_my_academy_[a-z0-9_]+|complete_my_academy_[a-z0-9_]+|log_my_academy_[a-z0-9_]+|appeal_my_academy_[a-z0-9_]+|book_my_academy_practical|cancel_my_academy_practical|register_my_academy_demonstration|set_my_academy_training_consent|delete_my_academy_recording)$/;
const appFiles = [...walk('src'), ...walk('server')];
const rpcNames = new Set<string>();
// Two quoted words that carry the word but are not database functions: an error code the app recognises, an event name the app logs, and the bell notice types (rows of notifications, not functions).
const NOT_FUNCTION_WORDS = new Set(['academy_not_available', 'academy_opened', 'academy_stage_changed', 'academy_appeal_received', 'academy_appeal_decided', 'academy_review_waiting', 'academy_appeal_waiting', 'academy_spot_check_waiting', 'academy_live_link']);
const tableReads: string[] = [];
const internalCalls: string[] = [];
const tutorIdArgs: string[] = [];
for (const f of appFiles) {
  const t = read(f);
  // Any quoted name with "academy" in it that is shaped like a database function (the app reaches them through .rpc('name') or a wrapper such as call(client, 'name', {...})),
  // with the argument object that follows it, if any. A quoted name that is not a tutor entry point is flagged.
  for (const m of t.matchAll(/['"`]([a-z][a-z0-9_]*academy[a-z0-9_]*|academy_[a-z0-9_]+)['"`]\s*(?:,\s*\{([^}]*)\})?/g)) {
    rpcNames.add(m[1]);
    if (!TUTOR_ENTRY.test(m[1]) && !NOT_FUNCTION_WORDS.has(m[1])) internalCalls.push(`${f}: ${m[1]}`);
    if (m[2] && /(tutor|profile|user)_?id/i.test(m[2])) tutorIdArgs.push(`${f}: ${m[1]}`);
  }
  for (const m of t.matchAll(/\.from\(\s*['"`](academy_[a-z0-9_]+|tutor_teaching_stage)['"`]/g)) tableReads.push(`${f}: ${m[1]}`);
}
console.log(`note the app names ${rpcNames.size} Academy database function(s): ${[...rpcNames].sort().join(' ') || 'none on this branch'}`);
check('the public app reads no Academy table directly', tableReads.length === 0, tableReads.join(' | '));
check('the public app calls only the tutor entry points (no internal helper, no admin call)', internalCalls.length === 0, internalCalls.join(' | '));
check('no tutor entry point is called with a tutor id (the database decides who the caller is)', tutorIdArgs.length === 0, tutorIdArgs.join(' | '));
const adminCallsFromApp = appFiles.filter((f) => /admin_academy_/.test(read(f)));
check('the public app never names an admin Academy function', adminCallsFromApp.length === 0, adminCallsFromApp.join(' '));

// ---- 5. search and public reads ----
const searchFiles = appFiles.filter((f) => /search|public[A-Z]|queries/i.test(f.replace(/\\/g, '/').split('/').pop() ?? ''));
const searchTouch = searchFiles.filter((f) => /academy/i.test(read(f)));
check('the public search and public read code never mention the Academy', searchTouch.length === 0, searchTouch.join(' '));
check('the offline cache script (public/sw.js) holds no Academy address', !/academy/i.test(read('public/sw.js')));

// ---- 6. the built bundle (only when dist/ exists) ----
if (existsSync('dist') && existsSync('dist/index.html')) {
  const built = walk('dist', [], /\.(js|css|html|xml|txt|json)$/);
  const builtCode = built.filter((f) => ITEM_CODE.test(read(f)));
  check(`built files carry no course item code (${built.length} files scanned)`, builtCode.length === 0, builtCode.join(' '));
  const builtKeys = built.filter((f) => KEY_FIELD.test(read(f)));
  check('built files carry no answer-key field', builtKeys.length === 0, builtKeys.join(' '));
  const builtBank = built.filter((f) => /\.js$/.test(f)).filter((f) => { const t = read(f); return /"options":\[/.test(t) && /"competency":/.test(t) && /"objective":/.test(t); });
  check('built files carry nothing shaped like an item bank', builtBank.length === 0, builtBank.join(' '));
  if (existsSync('dist/sitemap.xml')) check('the built sitemap names no Academy address', !/academy/i.test(read('dist/sitemap.xml')));
  // Only when the built folder was made from a source that has the page (an older build has no academy.html and no line for it).
  if (existsSync('dist/robots.txt') && (academyPages.length === 0 || existsSync('dist/academy.html'))) check('the built robots.txt disallows every Academy page', academyPages.every((p) => read('dist/robots.txt').includes(`Disallow: ${p.path}`)));
  const publicHtml = built.filter((f) => /\.html$/.test(f)).filter((f) => !/[\\/](academy|404)\.html$/.test(f));
  const htmlWithAcademyLinks = publicHtml.filter((f) => /href="\/academy/i.test(read(f)));
  check('no built page links to /academy in its HTML (it is reached after sign-in only)', htmlWithAcademyLinks.length === 0, htmlWithAcademyLinks.slice(0, 5).join(' '));
} else {
  console.log('note dist/ is not built here: the built-bundle checks were skipped (run npm run build, then this test again)');
}

if (failed) {
  console.log(`\n${failed} check(s) failed`);
  process.exit(1);
}
console.log('\nall academy privacy scan checks passed');
