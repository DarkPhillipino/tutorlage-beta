// RECRUITMENT STANDARDS, STAGE 5 (PM line 174 (h)): what a tutor sees of their own standing, and what a visitor sees of a tutor's ratings.
// Pure code (no browser, no Supabase): the answers of the database functions in migration 20261223140000 are turned into plain words here, and
// scripts/dev/standing-screens-test.ts runs every function and every sentence directly. While the database switch `recruitment_screens_on` is OFF the
// functions answer null, every parser answers null, and no screen draws anything.
// Words: short, plain, no accusation, no legal language. Never a label that sounds like a verdict or a qualification the tutor does not have.

type Row = Record<string, unknown>;
const obj = (v: unknown): Row | null => (v && typeof v === 'object' && !Array.isArray(v) ? (v as Row) : null);
const str = (v: unknown): string => (typeof v === 'string' ? v : '');
const strOrNull = (v: unknown): string | null => (typeof v === 'string' && v !== '' ? v : null);
const num = (v: unknown): number => {
  const n = Number(v);
  return Number.isFinite(n) ? n : 0;
};
const arr = (v: unknown): Row[] => (Array.isArray(v) ? (v as unknown[]).map(obj).filter((x): x is Row => x !== null) : []);

// ---------------------------------------------------------------------------------------------------------------------------------- dates
// South African time, in words a person says: "14 Dec 2026".
export function formatDay(iso: string | null | undefined): string {
  if (!iso) return '';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  return new Intl.DateTimeFormat('en-ZA', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Africa/Johannesburg' }).format(d).replace(/\./g, '').replace(/ /g, ' ').replace(/^0/, '');
}

// ---------------------------------------------------------------------------------------------------------------------------------- the tutor's standing
export type OfferingStatus = 'active' | 'under_review' | 'restricted' | 'suspended' | 'removed';
const STATUSES: OfferingStatus[] = ['active', 'under_review', 'restricted', 'suspended', 'removed'];

export interface WindowView {
  number: number;
  status: 'open' | 'passed' | 'failed';
  rated: number;
  low: number;
  afterDemotion: boolean;
  levelWhenOpened: string;
  openedAt: string | null;
  countedFrom: string | null;
}
export interface ProgressView {
  level: string;
  completedLessons: number;
  ratedLessons: number;
  window: WindowView | null;
  ceiling: { level: string; setAt: string | null } | null;
  lastDrop: { from: string; to: string; at: string | null } | null;
  reviewCaseOpen: boolean;
}
export interface SubjectView {
  key: string;
  name: string;
  status: OfferingStatus;
  reason: string | null;
  minGrade: string | null;
  maxGrade: string | null;
  decidedAt: string | null;
  completed: number;
  rated: number;
  warningCase: string | null;
}
export interface StandingView {
  progress: ProgressView | null;
  subjects: SubjectView[];
  disputesOpen: boolean;
  reinstatementOpen: boolean;
}

export function parseStanding(data: unknown): StandingView | null {
  const d = obj(data);
  if (!d) return null;
  const p = obj(d.progress);
  let progress: ProgressView | null = null;
  if (p) {
    const w = obj(p.window);
    const ceil = obj(p.ceiling);
    const drop = obj(p.last_drop);
    progress = {
      level: str(p.level),
      completedLessons: num(p.completed_lessons),
      ratedLessons: num(p.rated_lessons),
      window: w
        ? {
            number: num(w.number),
            status: w.status === 'passed' || w.status === 'failed' ? w.status : 'open',
            rated: num(w.rated),
            low: num(w.low),
            afterDemotion: w.after_demotion === true,
            levelWhenOpened: str(w.level_when_opened),
            openedAt: strOrNull(w.opened_at),
            countedFrom: strOrNull(w.counted_from),
          }
        : null,
      ceiling: ceil && str(ceil.level) ? { level: str(ceil.level), setAt: strOrNull(ceil.set_at) } : null,
      lastDrop: drop && str(drop.from) && str(drop.to) ? { from: str(drop.from), to: str(drop.to), at: strOrNull(drop.at) } : null,
      reviewCaseOpen: p.review_case_open === true,
    };
  }
  const subjects = arr(d.subjects)
    .map((s): SubjectView | null => {
      const status = STATUSES.find((x) => x === s.status);
      if (!status || !str(s.key) || !str(s.name)) return null;
      return {
        key: str(s.key), name: str(s.name), status, reason: strOrNull(s.reason), minGrade: strOrNull(s.min_grade), maxGrade: strOrNull(s.max_grade),
        decidedAt: strOrNull(s.decided_at), completed: num(s.completed), rated: num(s.rated), warningCase: strOrNull(s.warning_case),
      };
    })
    .filter((s): s is SubjectView => s !== null);
  return { progress, subjects, disputesOpen: d.disputes_open === true, reinstatementOpen: d.reinstatement_open === true };
}

export interface ReinstatementRequestView {
  id: string; subject: string; kind: string; status: 'open' | 'approved' | 'rejected'; askedAt: string | null; decidedAt: string | null; answer: string | null;
  monitoring: string | null;
}
export interface DisputeRequestView {
  id: string; reviewId: string; rating: number; subject: string; ground: string; status: 'pending' | 'kept' | 'invalidated'; askedAt: string | null; decidedAt: string | null; answer: string | null;
}
export interface RequestsView { reinstatements: ReinstatementRequestView[]; disputes: DisputeRequestView[] }

export function parseRequests(data: unknown): RequestsView | null {
  const d = obj(data);
  if (!d) return null;
  return {
    reinstatements: arr(d.reinstatements).map((q) => ({
      id: str(q.id), subject: str(q.subject), kind: str(q.kind),
      status: q.status === 'approved' || q.status === 'rejected' ? q.status : 'open',
      askedAt: strOrNull(q.asked_at), decidedAt: strOrNull(q.decided_at), answer: strOrNull(q.answer), monitoring: strOrNull(q.monitoring),
    })),
    disputes: arr(d.disputes).map((q) => ({
      id: str(q.id), reviewId: str(q.review_id), rating: num(q.rating), subject: str(q.subject), ground: str(q.ground),
      status: q.status === 'kept' || q.status === 'invalidated' ? q.status : 'pending',
      askedAt: strOrNull(q.asked_at), decidedAt: strOrNull(q.decided_at), answer: strOrNull(q.answer),
    })),
  };
}

export interface WarningView {
  subject: string; status: 'open' | 'resolved'; openedAt: string | null; resolvedAt: string | null; low: number; of: number; ratedTotal: number; answer: string | null;
  latest: { rating: number; low: boolean; at: string | null; grade: string | null }[];
}
export function parseWarning(data: unknown): WarningView | null {
  const d = obj(data);
  if (!d || !str(d.subject)) return null;
  return {
    subject: str(d.subject), status: d.status === 'resolved' ? 'resolved' : 'open', openedAt: strOrNull(d.opened_at), resolvedAt: strOrNull(d.resolved_at),
    low: num(d.low), of: num(d.of), ratedTotal: num(d.rated_total), answer: strOrNull(d.answer),
    latest: arr(d.latest).map((r) => ({ rating: num(r.rating), low: r.low === true, at: strOrNull(r.at), grade: strOrNull(r.grade) })),
  };
}

export interface DisputableRating {
  reviewId: string; rating: number; comment: string | null; ratedAt: string | null; subject: string | null; grade: string | null;
  canDispute: boolean; seriousOnly: boolean; disputeUntil: string | null; disputeStatus: 'pending' | 'kept' | 'invalidated' | null; invalidated: boolean;
}
export function parseDisputable(rows: unknown): DisputableRating[] {
  return arr(rows).map((r): DisputableRating => ({
    reviewId: str(r.review_id), rating: num(r.rating), comment: strOrNull(r.comment), ratedAt: strOrNull(r.rated_at), subject: strOrNull(r.subject_name), grade: strOrNull(r.grade_level),
    canDispute: r.can_dispute === true, seriousOnly: r.serious_only === true, disputeUntil: strOrNull(r.dispute_until),
    disputeStatus: r.dispute_status === 'pending' ? 'pending' : r.dispute_status === 'kept' ? 'kept' : r.dispute_status === 'invalidated' ? 'invalidated' : null,
    invalidated: r.invalidated === true,
  })).filter((r) => r.reviewId !== '');
}

// ---------------------------------------------------------------------------------------------------------------------------------- the words
// A level is "Level 2B" everywhere on the public page and the price ladder.
export const levelWords = (id: string): string => (id ? `Level ${id}` : '');

export const STATUS_WORDS: Record<OfferingStatus, string> = {
  active: 'Open for bookings',
  under_review: 'Under review. Still open for bookings',
  restricted: 'Open for some grades only',
  suspended: 'Not open for new bookings',
  removed: 'No longer offered',
};

// One short line under the status: what it means for bookings, said to the tutor.
export function statusMeaning(s: Pick<SubjectView, 'status' | 'minGrade' | 'maxGrade'>): string {
  switch (s.status) {
    case 'active': return 'Families can book you for this subject.';
    case 'under_review': return 'An officer is looking at your recent ratings in this subject. Nothing changes for bookings while they do.';
    case 'restricted': return s.minGrade && s.maxGrade ? `Families can book you for ${s.minGrade === s.maxGrade ? s.minGrade : `${s.minGrade} to ${s.maxGrade}`} only.` : 'Families can book you for some grades only.';
    case 'suspended': return 'Families cannot book you for this subject for now. Lessons you have already given, and their ratings, stay as they are.';
    case 'removed': return 'This subject is no longer offered. Lessons you have already given, and their ratings, stay as they are.';
  }
}

export const WINDOW_SIZE = 10;

export function windowSentence(w: WindowView): string {
  return `A window is your first ${WINDOW_SIZE} rated lessons${w.afterDemotion ? ' after your level changed' : ''}. ${w.rated} of ${WINDOW_SIZE} rated so far.`;
}
export const NEUTRAL_SENTENCE = 'A lesson nobody has rated is neutral: it is not counted for you or against you.';

export function lowSentence(w: WindowView): string {
  if (w.status === 'passed') return `You finished it with ${w.low === 1 ? '1 low rating' : `${w.low} low ratings`}. A low rating is 3 stars or fewer.`;
  if (w.status === 'failed') return `It ended with 2 low ratings. A low rating is 3 stars or fewer.`;
  if (w.low === 0) return 'No low ratings so far. A low rating is 3 stars or fewer; a second one inside the window lowers your level by one step.';
  return `1 low rating so far. A low rating is 3 stars or fewer; another one inside this window lowers your level by one step.`;
}

export function dropSentence(p: ProgressView): string | null {
  if (!p.lastDrop || !p.window?.afterDemotion) return null;
  const when = formatDay(p.lastDrop.at);
  return `Your level changed from ${levelWords(p.lastDrop.from)} to ${levelWords(p.lastDrop.to)}${when ? ` on ${when}` : ''} because of two ratings of 3 stars or fewer in your first window. A new window began at ${levelWords(p.window.levelWhenOpened)}. It counts only lessons completed after that day, and the ratings of the old window are not counted again.`;
}
export function ceilingSentence(p: ProgressView): string | null {
  if (!p.ceiling) return null;
  return `Until you finish this window, ${levelWords(p.ceiling.level)} is the highest level you can hold. After it, your level follows the usual rules again.`;
}
export const REVIEW_CASE_SENTENCE = 'An officer will look at your account and may write to you. You will be told what they decide.';

export const KIND_WORDS: Record<string, string> = {
  training: 'A course or training', study: 'Study or reading', results: 'New results or marks', preparation: 'Better lesson preparation', demonstration: 'A demonstration lesson', other: 'Something else',
};
export const KIND_CHOICES = Object.keys(KIND_WORDS).map((value) => ({ value, label: KIND_WORDS[value] }));

export const GROUND_WORDS: Record<string, string> = {
  false_allegation: 'It says something that is not true',
  fraud: 'It looks fake or staged',
  lesson_not_held: 'The lesson never took place',
  extortion: 'I was pressured or threatened',
  abusive_content: 'It is abusive or discriminatory',
  platform_failure: 'A fault on Tutorlage spoiled the lesson',
  review_policy: 'It breaks the review rules',
  other_serious: 'Another serious matter',
};
export const SERIOUS_GROUNDS = ['fraud', 'extortion', 'abusive_content', 'other_serious'];
export const groundChoices = (serious: boolean) => Object.keys(GROUND_WORDS).filter((g) => !serious || SERIOUS_GROUNDS.includes(g)).map((value) => ({ value, label: GROUND_WORDS[value] }));

export const MIN_REASON = 20;
export function reasonProblem(text: string): string | null {
  const n = text.trim().length;
  return n >= MIN_REASON ? null : `Please write at least ${MIN_REASON} characters. ${n} so far.`;
}

export function disputeLine(r: Pick<DisputableRating, 'canDispute' | 'seriousOnly' | 'disputeUntil' | 'disputeStatus' | 'invalidated'>): string {
  if (r.invalidated) return 'This rating no longer counts.';
  if (r.disputeStatus === 'pending') return 'You disputed this rating. An officer will answer. Until then it still counts, as every rating does.';
  if (r.disputeStatus === 'kept') return 'You disputed this rating and an officer decided it stands.';
  if (r.disputeStatus === 'invalidated') return 'You disputed this rating and an officer decided it no longer counts.';
  if (!r.canDispute) return '';
  if (r.seriousOnly) return 'The 7 days are over. Only fraud, pressure, abusive content or another serious matter can still be raised.';
  const until = formatDay(r.disputeUntil);
  return until ? `Can be disputed until ${until}.` : 'Can be disputed for 7 days after the rating.';
}

export function requestLine(q: ReinstatementRequestView): string {
  const asked = formatDay(q.askedAt);
  if (q.status === 'open') return `You asked on ${asked}. An officer will read it and answer.`;
  if (q.status === 'approved') return `Approved on ${formatDay(q.decidedAt)}. Your next 5 lessons in this subject are looked at a little more closely. That is all it means.`;
  return `Not approved yet (${formatDay(q.decidedAt)}). You can ask again when you have more to show.`;
}
export function disputeAnswerLine(q: DisputeRequestView): string {
  if (q.status === 'pending') return `You asked on ${formatDay(q.askedAt)}. An officer will answer.`;
  if (q.status === 'kept') return `The rating stands (${formatDay(q.decidedAt)}).`;
  return `The rating no longer counts (${formatDay(q.decidedAt)}).`;
}

export function warningText(w: WarningView): string {
  return `Your recent ${w.subject} lessons have received two ratings of three stars or below. Please review your lesson preparation, subject knowledge and student feedback. Continued poor performance may result in administrative review and restrictions on your ability to offer this subject.`;
}

export const stars = (n: number): string => (n === 1 ? '1 star' : `${n} stars`);

// ---------------------------------------------------------------------------------------------------------------------------------- the public ratings
export interface PublicRatings {
  overall: { average: number; count: number } | null;
  subjects: { subject: string; average: number; count: number }[];
}
export function parsePublicRatings(data: unknown): PublicRatings | null {
  const d = obj(data);
  if (!d) return null;
  const o = obj(d.overall);
  const count = o ? num(o.count) : 0;
  const avg = o ? Number(o.average) : NaN;
  return {
    overall: o && count > 0 && Number.isFinite(avg) ? { average: avg, count } : null,
    subjects: arr(d.subjects)
      .map((s) => ({ subject: str(s.subject), average: Number(s.average), count: num(s.count) }))
      .filter((s) => s.subject !== '' && s.count > 0 && Number.isFinite(s.average)),
  };
}
// "4.8 stars from 3 ratings". Always the number and its count together, one decimal as the database rounds it, never an average alone.
export function ratingWords(average: number, count: number): string {
  return `${average.toFixed(1)} ${average === 1 ? 'star' : 'stars'} from ${count === 1 ? '1 rating' : `${count} ratings`}`;
}
export const NO_RATINGS_WORDS = 'New to teaching this subject on Tutorlage';
export function subjectRatingWords(r: PublicRatings | null, subject: string): string | null {
  if (!r) return null;
  const s = r.subjects.find((x) => x.subject === subject);
  return s ? ratingWords(s.average, s.count) : NO_RATINGS_WORDS;
}
export function overallRatingWords(r: PublicRatings | null): string | null {
  return r?.overall ? ratingWords(r.overall.average, r.overall.count) : null;
}

// Labels the spec forbids on a profile or a card: a qualification or a verdict the tutor has not earned.
export const BANNED_LABELS = /certified\s+\w+\s+expert|verified\s+\w+\s+specialist|professionally registered|top[- ]rated|best tutor|guaranteed|\bexpert\b|\bfailed\b|\bpenalt|\bpunish|\bfraud(ster)?\b.*\byou\b/i;

// ---------------------------------------------------------------------------------------------------------------------------------- the database calls
// What the screens call (the real one is realStandingApi in standingData.ts; the tests and the practice page hand in a pretend one).
export interface StandingApi {
  standing(): Promise<StandingView | null>;
  requests(): Promise<RequestsView | null>;
  warning(caseId: string): Promise<WarningView | null>;
  disputable(): Promise<DisputableRating[]>;
  dispute(reviewId: string, ground: string, reason: string): Promise<void>;
  reinstate(subjectKey: string, kind: string, note: string): Promise<void>;
}

// The public ratings of one tutor's page: null while the switch is off or when there is no page.
export async function fetchPublicRatings(client: { rpc(fn: string, args?: Record<string, unknown>): PromiseLike<{ data: unknown; error: unknown }> }, code: string): Promise<PublicRatings | null> {
  try {
    const { data, error } = await client.rpc('public_tutor_ratings', { p_code: code });
    if (error) return null;
    return parsePublicRatings(data);
  } catch {
    return null;
  }
}
