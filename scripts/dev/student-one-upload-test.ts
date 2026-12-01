// Checks on ONE UPLOAD FOR EDUCATION STUDENTS (PM line 125, plan item D3). Run: npx tsx scripts/dev/student-one-upload-test.ts
// The database rule is proven by supabase/tests/student_one_upload.sql (rolled back).
import { readFileSync } from 'node:fs';
import { isOnboardingComplete, lastYearStillCounts, requirementsFor } from '../../src/lib/tutorOnboarding';
import { fetchOnboarding } from '../../src/lib/tutorOnboardingData';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}

async function main(): Promise<void> {
  const keys = (r: ReturnType<typeof requirementsFor>) => r.filter((x) => x.required).map((x) => x.documentType).join();
  check('switched off: a student is asked for results and proof of study, as today', keys(requirementsFor('beginner', true)) === 'identity_doc,subject_results,police_clearance,teaching_qualification');
  check('switched on: ID, proof of study and police only', keys(requirementsFor('beginner', true, true, '2026-12-01')) === 'identity_doc,teaching_qualification,police_clearance', keys(requirementsFor('beginner', true, true, '2026-12-01')));
  check('only for a beginner who is studying', keys(requirementsFor('beginner', false, true)) === keys(requirementsFor('beginner', false)) && keys(requirementsFor('beginner', null, true)) === keys(requirementsFor('beginner', null))
    && keys(requirementsFor('experienced', true, true)) === keys(requirementsFor('experienced', true)));
  const study = (today: string) => requirementsFor('beginner', true, true, today).find((x) => x.documentType === 'teaching_qualification')!.help;
  check('it says the one upload stands for the results', /counts as your results record, so this one upload is enough/.test(study('2026-12-01')));
  check("last year's proof is offered from 1 January to 31 March, not after", lastYearStillCounts('2027-01-02') && lastYearStillCounts('2027-03-31') && !lastYearStillCounts('2027-04-01') && !lastYearStillCounts('2026-11-30'));
  check('and the words follow', /Until 31 March, last year’s is accepted too/.test(study('2027-03-31')) && !/last year/.test(study('2027-04-01')) && !/last year/.test(study('2026-11-30')));
  const docs = [{ documentType: 'identity_doc', issuedOn: null }, { documentType: 'police_clearance', issuedOn: '2026-11-30' }, { documentType: 'university_transcript', issuedOn: null }];
  check('switched on, the three documents complete the sign-up; switched off they do not', isOnboardingComplete('beginner', docs, true, '2026-11-30', true, true) && !isOnboardingComplete('beginner', docs, true, '2026-11-30', true, false));

  const db = (data: Record<string, unknown>, answer: unknown, calls: string[]) => ({
    from: () => ({ select: () => ({ eq: () => ({ maybeSingle: async () => ({ data, error: null }) }) }) }),
    rpc: async (fn: string) => { calls.push(fn); if (answer === 'throw') throw new Error('offline'); return answer === 'missing' ? { data: null, error: { code: 'PGRST202' } } : { data: answer, error: null }; },
  }) as unknown as Parameters<typeof fetchOnboarding>[0];
  const row = { track: 'beginner', grandfathered: false, consented_at: 'x', consent_version: 'v', studying_to_teach: true };
  const calls: string[] = [];
  check('the switch is the database\'s answer', (await fetchOnboarding(db(row, true, calls), 't'))!.oneStudentUpload === true && calls.join() === 'signup_one_upload_open');
  check('an older database or no connection: off', (await fetchOnboarding(db(row, 'missing', []), 't'))!.oneStudentUpload === false && (await fetchOnboarding(db(row, 'throw', []), 't'))!.oneStudentUpload === false);
  const other: string[] = [];
  await fetchOnboarding(db({ ...row, studying_to_teach: false }, true, other), 't');
  await fetchOnboarding(db({ ...row, track: 'experienced' }, true, other), 't');
  check('nobody else is asked about it', other.length === 0);
  const sql = readFileSync('supabase/migrations/20261208100000_student_one_upload.sql', 'utf8');
  check('the database file ships switched off', /\('signup_study_proof_counts_as_results', 'false'::jsonb/.test(sql));

  console.log(failed === 0 ? '\nAll single-upload checks passed.' : `\n${failed} check(s) failed.`);
  process.exit(failed === 0 ? 0 : 1);
}
void main();
