// Academy phase 1B (PM line 210 (2)): the Foundations page's side. The marking, the stages and the courses are the database's (proved by
// supabase/tests/academy_course_engine.sql); this checks what the browser does: only the named calls, plain errors, the Foundations/advanced split, and that
// nothing shows (and nothing breaks) while the switch is OFF or a call fails.
// Run: npx tsx scripts/dev/academy-page-test.ts
import { readFileSync } from 'node:fs';
import {
  ACADEMY_PATH, academyError, completeUnit, courseState, isAdvanced, isFoundations, loadCourse, loadCourses, logEvent, nextUnit, progressOfRow,
  startAssessment, startReadiness, startReview, submitAssessment, type CourseRow, type Unit,
} from '../../src/lib/academy';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');

const row = (o: Partial<CourseRow>): CourseRow => ({ code: 'f01', version: 1, title: 'T', minutes: 30, can_test_out: true, units_total: 4, units_done: 0, knowledge_passed: false, practical_passed: false, done: false, reviews_due: 0, ...o });
const unit = (o: Partial<Unit>): Unit => ({ id: 'u', sequence: 1, title: 'U', minutes: 5, required: true, content: 'c', completed: false, ...o });

async function main() {
  // the calls: exactly the seven named in the PM's line, with the argument names the database has
  const calls: { name: string; args?: Record<string, unknown> }[] = [];
  const client = { rpc: (name: string, args?: Record<string, unknown>) => { calls.push({ name, args }); return Promise.resolve({ data: { ok: true }, error: null }); } };
  await loadCourses(client); await loadCourse(client, 'f01'); await completeUnit(client, 'u1'); await startAssessment(client, 'f01', 'test_out');
  await startReadiness(client, 'f01'); await startReview(client, 'r1'); await submitAssessment(client, 'a1', [0, 1]); await logEvent(client, 'academy_opened');
  check('the page calls exactly the seven named functions and the event call',
    calls.map((c) => c.name).join() === 'my_academy_courses,my_academy_course,complete_my_academy_unit,start_my_academy_assessment,start_my_academy_readiness,start_my_academy_review,submit_my_academy_assessment,log_my_academy_event');
  check('the argument names match the database', JSON.stringify(calls[1].args) === '{"p_code":"f01"}' && JSON.stringify(calls[3].args) === '{"p_code":"f01","p_route":"test_out"}'
    && JSON.stringify(calls[5].args) === '{"p_review":"r1"}' && JSON.stringify(calls[6].args) === '{"p_attempt":"a1","p_answers":[0,1]}');

  // plain errors: the database's words never reach the tutor
  for (const code of ['not_a_tutor', 'academy_not_available', 'course_not_available', 'test_out_not_allowed', 'already_passed', 'units_not_finished', 'finish_open_attempt', 'readiness_first', 'daily_limit',
    'no_readiness_needed', 'readiness_not_available', 'review_not_due', 'review_not_available', 'attempt_already_submitted', 'attempt_not_found', 'answer_every_question']) {
    const text = academyError({ message: `${code}: something` });
    check(`error ${code} is a plain sentence`, text.length > 10 && !text.includes(code) && !text.includes('_'));
  }
  check('an unknown error is the safe sentence', academyError({ message: 'permission denied for table x' }) === 'That did not work. Check your connection and try again.');
  let thrown = '';
  try { await loadCourses({ rpc: () => Promise.resolve({ data: null, error: { message: 'daily_limit' } }) }); } catch (e) { thrown = (e as Error).message; }
  check('a failed call throws the plain sentence', thrown.startsWith('You have used today'));
  check('a failed event call never throws', await logEvent({ rpc: () => Promise.reject(new Error('boom')) }, 'academy_opened') === undefined);

  // the split: f01 to f06 are Foundations, at01 to at08 are advanced and never required (line 213 (d))
  check('f01 to f06 are Foundations and at01 to at08 are advanced', ['f01', 'f06'].every(isFoundations) && !['at01', 'at08'].some(isFoundations) && ['at01', 'at08'].every(isAdvanced) && !isAdvanced('f03'));

  // states and progress
  check('state: not started', courseState(row({})) === 'not_started');
  check('state: in progress', courseState(row({ units_done: 1 })) === 'in_progress');
  check('state: knowledge passed, practical to come', courseState(row({ knowledge_passed: true, units_done: 4 })) === 'practical');
  check('state: done wins', courseState(row({ done: true, knowledge_passed: true })) === 'done');
  const p = progressOfRow(row({ units_done: 4, knowledge_passed: true }));
  check('progress counts the knowledge check as the last step', p.done === 5 && p.total === 5);
  check('the next part is the first required part not read', nextUnit([unit({ id: 'a', completed: true }), unit({ id: 'b', sequence: 2 }), unit({ id: 'c', sequence: 3 })])?.id === 'b');
  check('no next part when every required part is read', nextUnit([unit({ completed: true }), unit({ id: 'x', sequence: 2, required: false })]) === null);

  // source checks
  const page = read('src/pages/AcademyFoundations.tsx');
  check('the page has no answer key: it never reads a correct-answer field', !/correct_option|right_answer|\.right\b|is_correct/.test(page));
  check('the page never writes a stage or evidence itself', !/from\('(tutor_teaching_stage|academy_)/.test(page) && !page.includes('.from('));
  check('no accreditation, licence or expert wording', !/accredit|licen[cs]e|SACE|expert|qualified teacher/i.test(page + read('src/lib/academy.ts') + read('src/components/AcademyCard.tsx')));
  check('the page does not announce itself to the public: no pageMeta description names the content', read('src/lib/pageMeta.ts').includes("path: '/academy', title: 'Tutor training | Tutorlage'") && read('src/lib/pageMeta.ts').includes("Training for Tutorlage tutors. Sign in to open it.', index: false"));
  check('the address is the tutor frame, signed-out visitors go to tutor sign-in, and the route exists',
    read('src/main.tsx').includes("pathname === '/academy' ? <Navigate to=\"/signin/tutor\"") && read('src/main.tsx').includes('<Route path="/academy" element={<HomeRoute />} />') && ACADEMY_PATH === '/academy');
  const app = read('src/App.tsx');
  check('App: the academy page shares the course page frame logic and is shown only to a tutor', app.includes('const onCoursePage = location.pathname === COURSE_PATH || onAcademyPage;') && app.includes("onAcademyPage && role === 'tutor' ? ("));
  check('the dashboard shows the card after the status card', /<TutorStatusCard \/>\s*<AcademyCard \/>/.test(read('src/components/TeachGoScreen.tsx')));
  check('the card is hidden unless courses exist and the switch is on', /if \(!list \|\| !list\.available\) return null;/.test(read('src/components/AcademyCard.tsx')) && read('src/components/AcademyCard.tsx').includes('if (foundations.length === 0) return null;'));

  console.log(failed ? `\n${failed} FAILED` : '\nall passed');
  process.exit(failed ? 1 : 0);
}
main();
