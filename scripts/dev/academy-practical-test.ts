// Academy Part B (PM line 222): the tutor's practical task screen. Run: npx tsx scripts/dev/academy-practical-test.ts
// Proves, with a fake database client: the calls use the database's names and send no tutor id; the refusals read as plain sentences; which files and paths are accepted;
// the part states; the required sentence; consent boxes start unticked and A gates the upload; the bell notice for a call link opens /academy; no accreditation, licence,
// SACE or "expert" words. It does NOT prove the database and storage rules (supabase/tests/academy_practical_recordings.sql, rolled back), the screen in a browser
// (tests/browser/academy-practical.spec.ts) or a real upload to storage.
import { readFileSync } from 'node:fs';
import {
  BUCKET, PRACTICAL_COPY, REQUIRED_SENTENCE, bookPart, contentTypeFor, extensionOf, fileProblem, latestPart, partState, practicalError,
  registerDemonstration, uploadPath, type Practical,
} from '../../src/lib/academyPractical';
import { ACADEMY_COPY } from '../../src/lib/academy';
import { notificationTarget } from '../../src/lib/notificationTarget';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');
function fake(data: unknown = null, error: { message: string } | null = null) {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const db = { rpc: async (fn: string, args?: Record<string, unknown>) => { calls.push({ fn, args: args ?? {} }); return { data, error }; } };
  return { db, calls };
}
const part = (over: Partial<Practical>): Practical => ({
  id: 's', course_code: 'f01', kind: 'demonstration', status: 'ready', booked_for: null, created_at: '2026-12-19T08:00:00Z', outcome: null, weak_competencies: null,
  decided_at: null, meeting_link: null, has_recording: false, delete_requested: false, recording_deleted_at: null, training_agreed: false, can_appeal: false, appeal: null, ...over,
});

(async () => {
  const a = fake('id-1');
  await bookPart(a.db, { course: 'f01', kind: 'live_scenario', subject: 'mathematics', curriculum: 'caps', grade: 'Grade 9', when: '2027-01-12T13:30:00.000Z' });
  await registerDemonstration(a.db, 's1', 't/s1-abcd1234.mp4', 'v1', null);
  check('booking and registering use the database names', a.calls[0].fn === 'book_my_academy_practical' && a.calls[1].fn === 'register_my_academy_demonstration'
    && a.calls[1].args.p_training_version === null && a.calls[0].args.p_when === '2027-01-12T13:30:00.000Z');
  check('no call sends a tutor id', a.calls.every((c) => Object.keys(c.args).every((k) => !/tutor/i.test(k))));
  const migration = read('supabase/migrations/20261229100000_academy_practical_recordings.sql');
  const lib = read('src/lib/academyPractical.ts');
  const names = [...lib.matchAll(/call<[^>]*(?:\[\])?>\(client, '([a-z_]+)'/g)].map((m) => m[1]);
  const all = migration + read('supabase/migrations/20261228180000_academy_practical_scoring.sql');
  const missing = names.filter((n) => !all.includes(`function public.${n}(`));
  check('every function the screen calls exists in a migration', names.length >= 7 && missing.length === 0, missing.join(',') || `${names.length}`);
  check('a refusal reads as a sentence', practicalError({ message: 'consent_needed' }) === 'Tick the consent box before you upload.' && !practicalError({ message: 'weekly_booking_limit: x' }).includes('_'));

  const mb = 1024 * 1024;
  check('mp4, webm and mov are accepted', ['a.MP4', 'a.webm', 'a.b.mov'].every((n) => fileProblem({ name: n, size: mb }, 60, 250, 10) === null));
  check('other files are refused', ['a.pdf', 'a.avi', 'noending'].every((n) => fileProblem({ name: n, size: mb }, 60, 250, 10) !== null));
  check('an empty, too large or too long video is refused', fileProblem({ name: 'a.mp4', size: 0 }, 60, 250, 10) !== null && fileProblem({ name: 'a.mp4', size: 251 * mb }, 60, 250, 10) !== null
    && fileProblem({ name: 'a.mp4', size: mb }, 700, 250, 10) !== null && fileProblem({ name: 'a.mp4', size: mb }, null, 250, 10) === null);
  const path = uploadPath('11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222', 'My Lesson.MOV', () => 0.5);
  check('the upload path has the shape the storage rule asks for', /^[0-9a-f-]{36}\/[0-9a-f-]{36}-[a-z0-9]{8}\.mov$/.test(path), path);
  check('a file with no type still gets one', contentTypeFor('a.mov') === 'video/quicktime' && extensionOf('x') === '');
  check('the bucket is the one the migration makes private', migration.includes(`'${BUCKET}', '${BUCKET}', false`));

  check('part states', partState(true, null) === 'passed' && partState(false, null) === 'not_started' && partState(false, part({ status: 'awaiting_upload' })) === 'upload'
    && partState(false, part({ status: 'disagreement' })) === 'waiting' && partState(false, part({ status: 'decided', outcome: 'not_yet' })) === 'not_yet');
  check('a withdrawn attempt is not shown as the latest', latestPart([part({ id: 'w', status: 'withdrawn', created_at: '2026-12-20T00:00:00Z' }), part({ id: 'r' })], 'f01', 'demonstration')?.id === 'r');

  check('the required sentence is word for word', REQUIRED_SENTENCE === 'The recorded demonstration is a required part of the assessment.' && ACADEMY_COPY.practicalNext.includes(REQUIRED_SENTENCE));
  const page = read('src/pages/AcademyPractical.tsx');
  check('neither consent box starts ticked and A gates the upload', !/defaultChecked/.test(page) && /useState\(false\)/.test(page) && page.includes('data-required-sentence'));
  check('the call-link bell opens the practical task', notificationTarget('academy_live_link') === 'academy' && notificationTarget('academy_stage_changed') === 'stage');
  const words = `${page}${JSON.stringify(PRACTICAL_COPY)}${ACADEMY_COPY.practicalNext}`;
  check('no accreditation, licence, SACE or expert words', !/accredit|licen[cs]e|\bSACE\b|\bexpert/i.test(words));

  console.log(failed ? `${failed} FAIL` : 'all passed');
  process.exit(failed ? 1 : 0);
})();
