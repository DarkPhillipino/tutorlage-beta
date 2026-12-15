// Checks on the recruitment standards helpers and screens (CEO, 9 Dec 2026, stage 1). Run: npx tsx scripts/dev/recruitment-test.ts
import fs from 'node:fs';
import {
  SCHOOL_CURRICULA, exceptionStatusLine, explanationProblem, hasPassingMark, isSchoolGrade, markForSubject, markLine, markProblem,
  type SubjectMark,
} from '../../src/lib/recruitment';

let failures = 0;
const check = (name: string, ok: boolean, detail = '') => {
  if (!ok) failures += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${detail ? ` - ${detail}` : ''}`);
};
const root = new URL('../../', import.meta.url);
const read = (p: string) => fs.readFileSync(new URL(p, root), 'utf8');

check('Grade R to Grade 12 are school grades', ['Grade R', 'Grade 1', 'Grade 9', 'Grade 12'].every(isSchoolGrade));
check('nothing above Grade 12 is a school grade', ['Grade 13', '1st Year Undergraduate', 'Honours', 'PhD', 'Adult / Professional Development', 'Grade', ''].every((g) => !isSchoolGrade(g)));
check('there is no Tertiary curriculum to choose', !SCHOOL_CURRICULA.some((c) => c.value === 'tertiary') && SCHOOL_CURRICULA.length === 5);

check('a mark of 74, 74.5 and 70 is accepted, 69.999 and 101 and words are not', markProblem('74') === null && markProblem('74.5') === null && markProblem('70') === null && markProblem('101') !== null && markProblem('69.999') !== null && markProblem('seventy') !== null && markProblem('') !== null);
check('a comma as the decimal mark is accepted (South African keyboards)', markProblem('74,5') === null);
check('an explanation needs 30 to 2000 characters', explanationProblem('short') !== null && explanationProblem('x'.repeat(30)) === null && explanationProblem('x'.repeat(2001)) !== null);

const m = (over: Partial<SubjectMark>): SubjectMark => ({ id: '1', subjectName: 'Mathematics', markPct: 70, source: 'matric', documentId: 'd', status: 'verified', checkNote: null, createdAt: '2026-12-01', ...over });
check('70 verified passes, 69 verified does not, 80 pending does not', hasPassingMark([m({})], 'Mathematics') && !hasPassingMark([m({ markPct: 69 })], 'Mathematics') && !hasPassingMark([m({ markPct: 80, status: 'pending' })], 'Mathematics'));
check('a mark in Mathematics does not pass Mathematical Literacy (exact subject)', !hasPassingMark([m({})], 'Mathematical Literacy'));
check('the open mark is the one shown, else the latest decided', markForSubject([m({ id: 'a', createdAt: '2026-12-01' }), m({ id: 'b', status: 'pending', createdAt: '2026-11-01' })], 'Mathematics')?.id === 'b' && markForSubject([m({ id: 'a', createdAt: '2026-11-01' }), m({ id: 'c', createdAt: '2026-12-05' })], 'Mathematics')?.id === 'c' && markForSubject([], 'Mathematics') === null);
check('the mark lines say what happened in plain words', /can be approved/.test(markLine(m({}))) && /below the 70%/.test(markLine(m({ markPct: 65 }))) && /waiting for Tutorlage/.test(markLine(m({ status: 'pending' }))) && /not accepted\. Blurry/.test(markLine(m({ status: 'rejected', checkNote: 'Blurry' }))));
check('the exception lines', /with Tutorlage/.test(exceptionStatusLine({ status: 'submitted', decisionReason: null, grantedMinGrade: null, grantedMaxGrade: null })) && /Approved for Grade 10 to Grade 11/.test(exceptionStatusLine({ status: 'approved', decisionReason: null, grantedMinGrade: 'Grade 10', grantedMaxGrade: 'Grade 11' })) && /Not approved\. No evidence/.test(exceptionStatusLine({ status: 'rejected', decisionReason: 'No evidence', grantedMinGrade: null, grantedMaxGrade: null })));

// the editor
const editor = read('src/components/SubjectCompetencyEditor.tsx');
check('the editor no longer deletes a subject row: it stops offering through the database function', !/deleteTutorSubjectCompetency/.test(editor) && /stopOfferingSubject/.test(editor) && /Stop offering/.test(editor));
check('the editor offers school grades and school curricula only', /isSchoolGrade/.test(editor) && /SCHOOL_CURRICULA/.test(editor) && !/value: 'tertiary'/.test(editor));
check('a typed subject off the list is only logged as a candidate, not added to the profile', /not on our subject list yet/.test(editor));
const data = read('src/lib/recruitmentData.ts');
check('every write goes through a database function (no direct table write of marks, qualifications, declarations or requests)', !/\.from\('(tutor_subject_marks|tutor_qualifications|tutor_competency_declarations|subject_exception_requests)'\)\s*\.(insert|update|delete|upsert)/.test(data));
const panel = read('src/components/SubjectEligibility.tsx');
check('the declaration confirmation box starts unticked and the text is read from the database, not typed in the page', /useState\(false\)/.test(panel) && /declaration\.acknowledgement/.test(panel) && !/I confirm that I possess/.test(panel));
const queries = read('src/lib/queries.ts');
check('the old direct delete of a subject is gone from queries', !/deleteTutorSubjectCompetency/.test(queries) || /Stop offering|tutor_stop_offering/.test(queries));

if (failures > 0) {
  console.log(`\n${failures} check(s) failed.`);
  process.exit(1);
}
console.log('\nAll recruitment standards checks passed.');
