// Sign-up automation, stage 0 (CEO, 28 Nov 2026): errors brought into view, photos shrunk everywhere, "Are you studying to teach?" with proof,
// the safeguarding module inside sign-up, and where an application stands. The database rules are proved by supabase/tests/signup_stage0.sql.
// Run: npx tsx scripts/dev/signup-stage0-test.ts
import { readFileSync } from 'node:fs';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { MemoryRouter } from 'react-router-dom';
import { STUDY_QUESTION, isOnboardingComplete, requirementStatuses, requirementsFor } from '../../src/lib/tutorOnboarding';
import { fetchOnboarding, setStudyingToTeach } from '../../src/lib/tutorOnboardingData';
import { safeguardingDone } from '../../src/lib/safeguarding';
import { parseTutorStatus, statusFrom } from '../../src/lib/tutorStatus';
import { revealElement } from '../../src/lib/useShownError';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');

async function main() {
  const today = '2026-11-29';
  const required = (s: boolean | null) => requirementsFor('experienced', s).filter((r) => r.required).map((r) => r.key).join();
  check('proof of study is required only of a tutor who says they are studying to teach', required(true) === 'identity,police,experience,qualification' && required(false) === 'identity,police,experience' && required(null) === 'identity,police,experience');
  check('and is asked in its own words', requirementsFor('beginner', true).find((r) => r.key === 'qualification')!.title === 'Proof that you are studying to teach');
  const base = [{ documentType: 'identity_doc', issuedOn: null }, { documentType: 'police_clearance', issuedOn: today }, { documentType: 'subject_results', issuedOn: null }];
  check('without it the documents are not complete', isOnboardingComplete('beginner', base, true, today, false) && !isOnboardingComplete('beginner', base, true, today, true));
  const transcript = [...base, { documentType: 'university_transcript', issuedOn: null }];
  check('a university record counts as proof; a rejected one does not', isOnboardingComplete('beginner', transcript, true, today, true)
    && !isOnboardingComplete('beginner', [...base, { documentType: 'teaching_qualification', issuedOn: null, status: 'rejected' }], true, today, true)
    && /not accepted/.test(requirementStatuses('beginner', [...base, { documentType: 'teaching_qualification', issuedOn: null, status: 'rejected' }], today, true).find((s) => s.requirement.key === 'qualification')!.problem ?? ''));

  // the app against a database with and without the new column
  const db = (hasColumn: boolean, log: string[]) => ({
    from: () => ({ select: (columns: string) => ({ eq: () => ({ maybeSingle: async () => { log.push(columns); return !hasColumn && columns.includes('studying_to_teach') ? { data: null, error: { code: '42703', message: 'column tutor_onboarding.studying_to_teach does not exist' } } : { data: { track: 'beginner', grandfathered: false, consented_at: 'x', consent_version: 'v', ...(hasColumn ? { studying_to_teach: true } : {}) }, error: null }; } }) }) }),
    rpc: async (fn: string, args: unknown) => { log.push(`${fn} ${JSON.stringify(args)}`); return { data: null, error: null }; },
  }) as unknown as Parameters<typeof fetchOnboarding>[0];
  const newer: string[] = [];
  const older: string[] = [];
  const a = await fetchOnboarding(db(true, newer), 't');
  const b = await fetchOnboarding(db(false, older), 't');
  check('the answer is read; an older database is read as before and the question is not asked', a!.studyingToTeach === true && a!.studyQuestionOpen === true && newer.length === 2 && newer[1].startsWith('signup_one_upload_open') && b!.studyingToTeach === null && b!.studyQuestionOpen === false && b!.track === 'beginner' && older.length === 2);
  await setStudyingToTeach(db(true, newer), false);
  check('the answer is saved through the database function', newer.at(-1) === 'set_my_studying_to_teach {"p_studying":false}');

  const s = statusFrom(['police_missing', 'identity_not_verified', 'third_doc_missing', 'study_proof_missing', 'document_pending:sace_certificate', 'study_proof_not_verified', 'something_new'], 'experienced');
  check('where an application stands: what the tutor must do, and what Tutorlage is doing', s.todo.length === 3 && s.todo.some((t) => /proof of your experience/.test(t)) && s.waiting.some((t) => /SACE certificate/.test(t)) && s.waiting.some((t) => /One more check/.test(t)), JSON.stringify(s));
  const reasonCodes = [...read('supabase/migrations/20261130110000_signup_stage0.sql').matchAll(/array_append\(v_reasons, '([a-z_]+)'\)/g)].map((m) => m[1]);
  check('every reason this stage adds has its own words', reasonCodes.length === 2 && reasonCodes.every((c) => !statusFrom([c], 'beginner').waiting.some((t) => /One more check/.test(t))));
  check('an odd or missing answer shows nothing', parseTutorStatus(null) === null && parseTutorStatus({}) === null && parseTutorStatus({ verified: false, reasons: 'x' }) === null && parseTutorStatus({ verified: true, reasons: [], track: null })!.verified);

  const { TutorStatusView } = await import('../../src/components/TutorStatusView');
  const html = (status: Parameters<typeof TutorStatusView>[0]['status']) => renderToStaticMarkup(React.createElement(MemoryRouter, null, React.createElement(TutorStatusView, { status })));
  check('the card: to do with a way to the documents; nothing for an approved tutor', /For you to do/.test(html({ verified: false, todo: ['Upload your ID or passport.'], waiting: [] })) && /href="\/tutor-documents"/.test(html({ verified: false, todo: ['x'], waiting: [] })) && html({ verified: true, todo: [], waiting: [] }) === '' && html(null) === '' && /Everything is in/.test(html({ verified: false, todo: [], waiting: [] })));

  check('safeguarding is done only with the check passed and the code agreed', safeguardingDone([{ module: 7, result: 'pass', conduct_accepted_at: 'x' }]) && !safeguardingDone([{ module: 7, result: 'pass', conduct_accepted_at: null }]) && !safeguardingDone([{ module: 6, result: 'pass', conduct_accepted_at: 'x' }]) && !safeguardingDone([{ module: 7, result: 'not_yet', conduct_accepted_at: 'x' }]));

  const calls: string[] = [];
  const element = { scrollIntoView: (o?: ScrollIntoViewOptions) => calls.push(`scroll ${o?.block} ${o?.behavior}`), focus: (o?: FocusOptions) => calls.push(`focus ${o?.preventScroll}`) };
  revealElement(element, false); revealElement(element, true); revealElement(null, false);
  check('an error is scrolled to the middle of the screen and focused, without motion for those who ask', calls.join('|') === 'scroll center smooth|focus true|scroll center auto|focus true');
  for (const file of ['src/pages/CreateAccount.tsx', 'src/components/LinkSignupForm.tsx', 'src/components/AccountGate.tsx', 'src/components/TutorDocumentsPage.tsx', 'src/components/VerificationDocumentsPanel.tsx']) {
    const text = read(file);
    check(`${file.split('/').pop()}: its error is brought into view and announced`, /useShownError\(\)/.test(text) && /ref=\{\w*[eE]rrorRef\} role="alert" tabIndex=\{-1\}/.test(text) || (file.includes('VerificationDocumentsPanel') && /useShownError\(\)/.test(text) && /ref=\{errorRef\}/.test(text)));
  }

  check('every photo of a document is made to fit before it is sent', /prepareFileForUpload\(file, \{ reencode: true \}\)/.test(read('src/components/TutorDocumentsPage.tsx')) && /await prepareFileForUpload\(chosen, \{ reencode: true \}\)/.test(read('src/components/VerificationDocumentsPanel.tsx')) && /await prepareFileForUpload\(file\)\);/.test(read('src/components/Tier1Panel.tsx')));
  const page = read('src/components/TutorDocumentsPage.tsx');
  check('the documents page asks the question and holds the safeguarding module', page.includes('data-study-question') && /\{consented && <SafeguardingCard tutorId=\{tutorId\} \/>\}/.test(page) && STUDY_QUESTION.title === 'Are you studying to teach?' && /&& !unanswered;/.test(page));
  check('the Teach screen shows where the application stands', /<TutorStatusCard \/>/.test(read('src/components/TeachGoScreen.tsx')));

  if (failed > 0) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('all ok');
}
void main();
