// The admin app's side of sign-up stage 1 (CEO, 28 Nov 2026): ready applicants first, approving several one logged call at a time, the student
// credential in one button, the identity confirmed by hand. The database rules are proved by supabase/tests/signup_stage1.sql.
// Run: npx tsx scripts/dev/signup-stage1-admin-test.ts
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { buildSections, nextToReview, sortQueue } from '../../admin/src/lib/verificationQueueOrder';
import { approveEach, confirmIdentity, fetchQueueFacts, recordStudentCredential, studentProof, type QueueFact } from '../../admin/src/lib/signupActions';
import { readinessSentence } from '../../admin/src/lib/approvalErrors';
import { SignupActionsCard, type SignupActionsProps } from '../../admin/src/components/SignupActionsCard';
import { ReadyBatchBar } from '../../admin/src/components/ReadyBatchBar';
import type { KindClient } from '../../admin/src/lib/verificationKinds';
import type { TutorForVerification } from '../../admin/src/types';

const adminRequire = createRequire(new URL('../../admin/package.json', import.meta.url));
const React = adminRequire('react') as typeof import('react');
const { renderToStaticMarkup } = adminRequire('react-dom/server') as typeof import('react-dom/server');

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');

const tutor = (id: string, pending: number, createdAt: string): TutorForVerification => ({ id, name: id, email: `${id}@x`, headline: '', onboardingStatus: 'pending_academic', pendingDocumentCount: pending, documentCount: 3, createdAt, tutorType: 'beginner' }) as unknown as TutorForVerification;

async function main() {
  const list = [tutor('slow', 2, '2026-11-01'), tutor('clean', 2, '2026-11-20'), tutor('ready', 0, '2026-11-25'), tutor('empty', 0, '2026-11-02')];
  const since = new Map([['slow', '2026-11-01T00:00:00Z'], ['clean', '2026-11-20T00:00:00Z']]);
  const facts = new Map<string, QueueFact>([['ready', { bucket: 1, reasons: [], faults: 0 }], ['clean', { bucket: 2, reasons: ['police_not_verified'], faults: 0 }], ['slow', { bucket: 3, reasons: [], faults: 1 }]]);
  const sections = buildSections(list, since, { buckets: facts });
  check('ready to approve comes first, then complete and clean files, then the longest waiting', sections.map((s) => `${s.group}:${s.tutors.map((t) => t.id)}`).join(' ') === 'ready:ready to_review:clean,slow nothing_yet:empty', JSON.stringify(sections.map((s) => [s.group, s.tutors.map((t) => t.id)])));
  check('on an older database the queue is as before', buildSections(list, since).map((s) => `${s.group}:${s.tutors.map((t) => t.id)}`).join(' ') === 'to_review:slow,clean nothing_yet:empty,ready' && sortQueue(list, since)[0].id === 'slow');
  check('the next tutor to open is a ready one, never the one just decided', nextToReview(list, since, 'slow', facts)!.id === 'ready' && nextToReview(list, since, 'ready', facts)!.id === 'clean');

  const calls: [string, unknown][] = [];
  const client = (answer: (fn: string, args: Record<string, unknown>) => { data?: unknown; error?: unknown }) => ({ rpc: async (fn: string, args?: Record<string, unknown>) => { calls.push([fn, args]); return { data: null, error: null, ...answer(fn, args ?? {}) }; } }) as unknown as KindClient;
  const got = await fetchQueueFacts(client(() => ({ data: [{ tutor_id: 'a', bucket: 1, reasons: [], faults: 0 }, { tutor_id: 'b', bucket: 9 }, { bucket: 1 }] })));
  check('the queue facts are read; odd rows and an older database give nothing', got.size === 1 && got.get('a')!.bucket === 1 && (await fetchQueueFacts(client(() => ({ error: { message: 'no function' } })))).size === 0);
  calls.length = 0;
  const done: string[] = [];
  const results = await approveEach(client((_fn, a) => (a.p_tutor === 'b' ? { error: { message: 'approval_not_ready:identity_not_matched' } } : {})), ['a', 'b', 'c'], (r) => done.push(r.tutorId));
  check('several approvals: one database call each, in order; a refusal is explained and the rest go on', calls.map((c) => `${c[0]} ${JSON.stringify(c[1])}`).join('|') === 'admin_approve_tutor {"p_tutor":"a"}|admin_approve_tutor {"p_tutor":"b"}|admin_approve_tutor {"p_tutor":"c"}' && done.join() === 'a,b,c' && results[0].ok && !results[1].ok && /ID is not matched/.test(results[1].message) && results[2].ok, JSON.stringify(results));
  calls.length = 0;
  await recordStudentCredential(client(() => ({})), 't', 'd');
  await confirmIdentity(client(() => ({})), 't', 'Passport checked by eye');
  check('the student credential and the by-hand identity call the database functions', calls[0][0] === 'admin_record_credential' && (calls[0][1] as Record<string, unknown>).p_code === 'student_teacher_enrolled' && (calls[0][1] as Record<string, unknown>).p_document === 'd' && JSON.stringify(calls[1]) === '["admin_confirm_identity",{"p_tutor":"t","p_reason":"Passport checked by eye"}]');
  check('only an accepted proof of study can carry the student credential', studentProof([{ id: '1', documentType: 'identity_doc', status: 'verified' }, { id: '2', documentType: 'teaching_qualification', status: 'pending' }]) === null && studentProof([{ id: '3', documentType: 'university_transcript', status: 'verified' }])!.id === '3');
  check('the new reasons read as sentences', ['study_proof_missing', 'study_proof_not_verified', 'identity_not_matched'].every((c) => readinessSentence(c) !== c && readinessSentence(c).endsWith('.')));

  const card = (over: Partial<SignupActionsProps>) => renderToStaticMarkup(React.createElement(SignupActionsCard, { name: 'Odi', proofId: 'd', canRecord: true, canConfirmIdentity: false, onRecordStudent: async () => null, onConfirmIdentity: async () => null, ...over }));
  check('the card: the student button when there is a proof and the officer may; identity by hand only when asked for; otherwise nothing', /Record: enrolled student teacher/.test(card({})) && !/by hand/.test(card({})) && card({ proofId: null }) === '' && card({ canRecord: false }) === '' && /Confirm identity by hand/.test(card({ proofId: null, canConfirmIdentity: true })));
  const bar = (selected: { id: string; name: string }[]) => renderToStaticMarkup(React.createElement(ReadyBatchBar, { selected, results: [], busy: false, onApprove: () => undefined }));
  check('the batch button does nothing until someone is ticked, and asks before approving', /disabled=""[^>]*>Approve the ticked \(0\)/.test(bar([])) && !/disabled=""/.test(bar([{ id: 'a', name: 'A' }])) && /Yes, approve \{noun\}/.test(read('admin/src/components/ReadyBatchBar.tsx')));
  const queue = read('admin/src/pages/TutorVerificationQueue.tsx');
  check('ticks appear only on ready tutors, only for those who may approve, and only those on screen are approved', /section\.group === 'ready' && mayApprove && \(/.test(queue) && /const selected = \(sections\.find\(\(s\) => s\.group === 'ready'\)\?\.tutors \?\? \[\]\)\.filter/.test(queue));
  const detail = read('admin/src/pages/TutorVerificationDetail.tsx');
  check('identity by hand is offered to a super admin only, while the database says it is not matched', /canConfirmIdentity=\{adminProfile\?\.adminRole === 'super_admin' && !!readiness\?\.reasons\.includes\('identity_not_matched'\)\}/.test(detail));
  check('the ID box records its answers again after saving the birth date', /await saveDateOfBirthFromId\(tutorId, idRef\.current, checked\.dob\);\s*wipe\(\);[\s\S]{0,300}await recordIdentityCheck\(supabase, tutorId, number, null\)/.test(read('admin/src/components/IdNumberCheck.tsx')));
  check('the admin app\'s copy of the sign-up rules matches the site\'s', read('src/lib/tutorOnboarding.ts') === read('admin/src/lib/tutorOnboarding.ts'));

  if (failed > 0) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('all ok');
}
void main();
