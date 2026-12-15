// SAFEGUARDING PHASE 5a: the calls and wording of the safeguarding course. Scoring happens in the database; the browser never receives a correct answer before submitting.

export const COURSE_PATH = '/safeguarding/course';

export type CourseModule = { id: string; sequence: number; title: string; minutes: number; required: boolean; content: string; completed: boolean };
export type Completion = { completed_at: string; renewal_due_at: string; current: boolean; score: number; total: number };
export type Course =
  | { available: false }
  | {
      available: true;
      version: number;
      title: string;
      questions_per_attempt: number;
      pass_mark: number;
      modules: CourseModule[];
      completion: Completion | null;
      last_attempt: { passed: boolean; score: number; total: number; submitted_at: string } | null;
    };
export type Question = { n: number; question: string; options: string[] };
export type Attempt = { attempt_id: string; questions: Question[] };
export type Result = { passed: boolean; score: number; total: number; pass_mark: number; critical_passed: boolean; wrong: { n: number; question: string; explanation: string; critical: boolean }[] };

type Rpc = { rpc: (name: string, args?: Record<string, unknown>) => PromiseLike<{ data: unknown; error: { message?: string } | null }> };

const PLAIN: [string, string][] = [
  ['not_a_tutor', 'The course is for tutor accounts.'],
  ['account_closed', 'This account is closed.'],
  ['course_not_available', 'The course is not available at the moment. Please try again later.'],
  ['modules_not_finished', 'Finish every module before the assessment.'],
  ['attempt_already_submitted', 'These answers were already sent. Open the course again to see the result.'],
  ['answer_every_question', 'Answer every question before you send them.'],
];
export function courseError(error: { message?: string } | null | undefined): string {
  const m = error?.message ?? '';
  return PLAIN.find(([code]) => m.includes(code))?.[1] ?? 'That did not work. Check your connection and try again.';
}

async function call<T>(client: Rpc, name: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await client.rpc(name, args);
  if (error) throw new Error(courseError(error));
  return data as T;
}

export const loadCourse = (client: Rpc) => call<Course>(client, 'my_safeguarding_course');
export const completeModule = (client: Rpc, moduleId: string) => call<void>(client, 'complete_my_course_module', { p_module: moduleId });
export const startAssessment = (client: Rpc) => call<Attempt>(client, 'start_my_course_assessment');
export const submitAssessment = (client: Rpc, attemptId: string, answers: number[]) => call<Result>(client, 'submit_my_course_assessment', { p_attempt: attemptId, p_answers: answers });

/** How far through: modules read, with the passed assessment as the last step. */
export function progressOf(course: Extract<Course, { available: true }>): { done: number; total: number; percent: number } {
  const total = course.modules.length + 1;
  const done = course.modules.filter((m) => m.completed).length + (course.completion?.current ? 1 : 0);
  return { done, total, percent: Math.round((done / total) * 100) };
}

/** The module to open first: the first unread one, or none (the assessment) when all are read. */
export const nextModule = (modules: CourseModule[]) => modules.find((m) => !m.completed) ?? null;
