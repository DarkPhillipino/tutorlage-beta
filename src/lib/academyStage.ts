// ACADEMY D28 (PM line 219 (a)): the tutor's own teaching-stage page and the request to have a restriction or a suspension looked at again.
// Two database calls only: my_academy_stage_appeal() (what the tutor may see) and appeal_my_academy_stage(statement) (the request). The database decides who the caller is and
// whether the Academy is on: while academy_enabled is OFF the first answers {available:false} and the page does not exist ("not found"). Nothing here decides anything.
// The tutor sees the stated reason of the decision and the outcome of their request, never a reviewer's name or private notes (the database does not send them).

export const STAGE_PATH = '/teaching/stage';
export const STATEMENT_MIN = 20;
export const STATEMENT_MAX = 2000;

export type TutorStage = 'not_started' | 'in_training' | 'foundations_completed' | 'competency_assessed' | 'provisional' | 'established' | 'restricted' | 'suspended' | 'legacy';
export type AppealInfo = { status: 'open' | 'claimed' | 'decided'; outcome: 'upheld' | 'dismissed' | 'moot' | null; asked_at: string; decided_at: string | null };
export type StageInfo =
  | { available: false }
  | { available: true; stage: TutorStage; can_appeal: boolean; window_ends: string | null; decided_on: string | null; reason: string | null; appeal: AppealInfo | null };

type Rpc = { rpc: (name: string, args?: Record<string, unknown>) => PromiseLike<{ data: unknown; error: { message?: string } | null }> };

const PLAIN: [string, string][] = [
  ['academy_not_available', 'This is not available at the moment.'],
  ['not_a_tutor', 'This page is for tutor accounts.'],
  ['nothing_to_appeal', 'There is nothing to ask about at the moment.'],
  ['appeal_window_closed', 'The time to ask for this to be looked at again has passed.'],
  ['already_appealed', 'You have already asked for this decision to be looked at again.'],
  ['statement_needed', `Please write between ${STATEMENT_MIN} and ${STATEMENT_MAX} characters.`],
];
export function stageError(error: { message?: string } | null | undefined): string {
  const m = error?.message ?? '';
  return PLAIN.find(([code]) => m.includes(code))?.[1] ?? 'That did not work. Check your connection and try again.';
}

export const STAGE_TITLE: Record<TutorStage, string> = {
  not_started: 'You have not started yet',
  in_training: 'You are working through Foundations',
  foundations_completed: 'Foundations are done',
  competency_assessed: 'Your practical is passed',
  provisional: 'You are approved to teach',
  established: 'You are Established',
  restricted: 'Your teaching scope has been narrowed',
  suspended: 'Your teaching permission is paused',
  legacy: 'You keep the permissions you already had',
};
export const STAGE_PLAIN: Record<TutorStage, string> = {
  not_started: 'An account alone gives no teaching permission. Open the Academy when you are ready.',
  in_training: 'Finish Foundations, then arrange your practical.',
  foundations_completed: 'Arrange your practical assessment when you are ready.',
  competency_assessed: 'A reviewer decides your first teaching scope.',
  provisional: 'You teach inside the subjects and grades you were approved for. A reviewer looks at how your first lessons go.',
  established: 'You teach inside the subjects and grades you were approved for.',
  restricted: 'You can still teach what is left of your scope. A reviewer decides when it can be widened again.',
  suspended: 'New lessons cannot be arranged with you while this lasts.',
  legacy: 'Nothing changes for you now.',
};

/** What the page shows about the request, from the database's answer. */
export type AppealView =
  | { kind: 'none' }                                   // nothing to ask about (not restricted or suspended, and no request to report)
  | { kind: 'can_ask'; windowEnds: string | null }
  | { kind: 'waiting'; claimed: boolean }
  | { kind: 'decided'; outcome: 'upheld' | 'dismissed' | 'moot'; decidedAt: string | null }
  | { kind: 'window_closed'; windowEnds: string | null };

export function appealView(info: StageInfo): AppealView {
  if (!info.available) return { kind: 'none' };
  const paused = info.stage === 'restricted' || info.stage === 'suspended';
  if (paused && info.can_appeal) return { kind: 'can_ask', windowEnds: info.window_ends };
  const a = info.appeal;
  if (paused && a && (a.status === 'open' || a.status === 'claimed')) return { kind: 'waiting', claimed: a.status === 'claimed' };
  if (a && a.status === 'decided' && a.outcome) return { kind: 'decided', outcome: a.outcome, decidedAt: a.decided_at };
  if (paused) return { kind: 'window_closed', windowEnds: info.window_ends };
  return { kind: 'none' };
}

export const OUTCOME_WORDS: Record<'upheld' | 'dismissed' | 'moot', string> = {
  upheld: 'A reviewer who took no part in the first decision looked at it again and changed it. Your stage and your subjects and grades are back as they were.',
  dismissed: 'A reviewer who took no part in the first decision looked at it again. The decision stands.',
  moot: 'The decision was changed before your request was looked at, so the request was closed.',
};

export const statementLength = (s: string) => s.trim().length;
export const statementOk = (s: string) => statementLength(s) >= STATEMENT_MIN && statementLength(s) <= STATEMENT_MAX;

async function call<T>(client: Rpc, name: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await client.rpc(name, args);
  if (error) throw new Error(stageError(error));
  return data as T;
}
export const loadStage = (client: Rpc) => call<StageInfo>(client, 'my_academy_stage_appeal');
export const sendAppeal = (client: Rpc, statement: string) => call<string>(client, 'appeal_my_academy_stage', { p_statement: statement.trim() });

/** Only a tutor whose stage is restricted or suspended is pointed to the page from the Teaching page. */
export const needsStageNotice = (info: StageInfo): boolean => info.available && (info.stage === 'restricted' || info.stage === 'suspended');
