// ACADEMY PHASE 1B (PM line 210 (2)): the calls and wording of the Foundations page. Everything is marked and scored in the database; the browser never
// receives a correct answer before it has sent its own. Only the seven calls named in the PM's line (plus the one event call) are used here.
// The page is behind the database switch academy_enabled: with it off every call answers { available: false }, and nothing shows.

export const ACADEMY_PATH = '/academy';

export type CourseRow = {
  code: string;
  version: number;
  title: string;
  minutes: number;
  can_test_out: boolean;
  units_total: number;
  units_done: number;
  knowledge_passed: boolean;
  practical_passed: boolean;
  done: boolean;
  reviews_due: number;
};
export type CourseList = { available: false } | { available: true; foundations_done: boolean; courses: CourseRow[] };

export type Unit = { id: string; sequence: number; title: string; minutes: number; required: boolean; content: string; completed: boolean };
export type LastAttempt = { passed: boolean; score: number; total: number; critical_passed: boolean; route: string; submitted_at: string; failed_objectives: string[] };
export type Card = { objective: string; title: string; content: string };
export type DueReview = { id: string; day: number; due_at: string };
export type CourseDetail =
  | { available: false }
  | {
      available: true;
      code: string;
      version: number;
      title: string;
      minutes: number;
      can_test_out: boolean;
      pass_pct: number;
      requires_safeguarding: boolean;
      units: Unit[];
      knowledge_passed: boolean;
      practical_passed: boolean;
      done: boolean;
      last_attempt: LastAttempt | null;
      needs_readiness: boolean;
      remediation: Card[];
      reviews_due: DueReview[];
    };

export type Question = { n: number; question: string; options: string[] };
export type Attempt = { attempt_id: string; questions: Question[] };
export type Wrong = { n: number; question: string; explanation: string; critical: boolean; objective: string };
export type Result = {
  route: 'course' | 'test_out' | 'readiness' | 'review';
  passed: boolean;
  score: number;
  total: number;
  pass_pct: number;
  critical_passed: boolean;
  wrong: Wrong[];
  failed_objectives: string[];
  practical_next: boolean;
};

type Rpc = { rpc: (name: string, args?: Record<string, unknown>) => PromiseLike<{ data: unknown; error: { message?: string } | null }> };

const PLAIN: [string, string][] = [
  ['not_a_tutor', 'This is for tutor accounts.'],
  ['academy_not_available', 'This is not open yet.'],
  ['course_not_available', 'This course is not available at the moment. Please try again later.'],
  ['test_out_not_allowed', 'This course is compulsory, so it has no skip-ahead check.'],
  ['already_passed', 'You have already passed the knowledge check for this course.'],
  ['units_not_finished', 'Finish every part of the course before the knowledge check, or use the skip-ahead check.'],
  ['finish_open_attempt', 'You have a check that is still open. Finish it first.'],
  ['readiness_first', 'Read the cards for the topics to work on, then answer the short readiness questions. Then you can try the check again.'],
  ['daily_limit', 'You have used today’s attempts for this course. Please come back tomorrow.'],
  ['no_readiness_needed', 'You do not need a readiness check right now.'],
  ['readiness_not_available', 'The readiness questions are not available at the moment. Please try again later.'],
  ['review_not_due', 'This review is not due yet.'],
  ['review_not_available', 'This review is not available at the moment.'],
  ['attempt_already_submitted', 'These answers were already sent. Open the course again to see where you are.'],
  ['attempt_not_found', 'We could not find that check. Open the course again.'],
  ['answer_every_question', 'Answer every question before you send them.'],
];

export function academyError(error: { message?: string } | null | undefined): string {
  const m = error?.message ?? '';
  return PLAIN.find(([code]) => m.includes(code))?.[1] ?? 'That did not work. Check your connection and try again.';
}

async function call<T>(client: Rpc, name: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await client.rpc(name, args);
  if (error) throw new Error(academyError(error));
  return data as T;
}

export const loadCourses = (client: Rpc) => call<CourseList>(client, 'my_academy_courses');
export const loadCourse = (client: Rpc, code: string) => call<CourseDetail>(client, 'my_academy_course', { p_code: code });
export const completeUnit = (client: Rpc, unitId: string) => call<void>(client, 'complete_my_academy_unit', { p_unit: unitId });
export const startAssessment = (client: Rpc, code: string, route: 'course' | 'test_out') => call<Attempt>(client, 'start_my_academy_assessment', { p_code: code, p_route: route });
export const startReadiness = (client: Rpc, code: string) => call<Attempt>(client, 'start_my_academy_readiness', { p_code: code });
export const startReview = (client: Rpc, reviewId: string) => call<Attempt>(client, 'start_my_academy_review', { p_review: reviewId });
export const submitAssessment = (client: Rpc, attemptId: string, answers: number[]) => call<Result>(client, 'submit_my_academy_assessment', { p_attempt: attemptId, p_answers: answers });
/** A pilot event with fixed words (the database accepts three). A failed call is never shown to the tutor. */
export const logEvent = (client: Rpc, event: 'academy_opened' | 'foundations_started' | 'abandoned', course?: string) =>
  Promise.resolve(client.rpc('log_my_academy_event', { p_event: event, p_course: course ?? null })).then(() => undefined, () => undefined);

/** Foundations are the six courses whose code begins with "f"; the advanced training courses ("at...") are never required (PM line 213 (d)). */
export const isFoundations = (code: string) => /^f\d/.test(code);
export const isAdvanced = (code: string) => /^at\d/.test(code);

/** Where a course stands, in the words the page shows. */
export function courseState(c: CourseRow): 'done' | 'practical' | 'in_progress' | 'not_started' {
  if (c.done) return 'done';
  if (c.knowledge_passed) return 'practical';
  if (c.units_done > 0) return 'in_progress';
  return 'not_started';
}

/** How far through the course: its parts read, with the passed knowledge check as the last step. */
export function progressOfRow(c: Pick<CourseRow, 'units_total' | 'units_done' | 'knowledge_passed'>): { done: number; total: number } {
  return { done: c.units_done + (c.knowledge_passed ? 1 : 0), total: c.units_total + 1 };
}

/** The first part not yet read, or none when every part is read. */
export const nextUnit = (units: Unit[]) => units.find((u) => u.required && !u.completed) ?? null;

export const ACADEMY_COPY = {
  title: 'Foundations of teaching',
  intro: 'Six short courses on how to teach one learner well. They are free. Each ends with a knowledge check, and your progress is saved so you can carry on from any device.',
  advancedTitle: 'Advanced training',
  advancedIntro: 'Optional. You do not need these before your first lesson.',
  practicalNext: 'The practical task is the next step: a recorded demonstration and a live scenario with a reviewer. The recorded demonstration is a required part of the assessment.',
  reviewNote: 'A review is for practice. It never changes your result.',
};
