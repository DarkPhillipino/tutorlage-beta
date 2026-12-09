// THE TUTOR DASHBOARD's figures and checklist (PM, 9 Dec 2026, from the CEO's "Tutor dashboard redesign" specification). The pure half: no browser, no Supabase,
// so a script can run it. Every figure is read from the account; nothing here makes a number up.

export interface SetupStep {
  id: 'account' | 'teaching' | 'availability';
  title: string;
  detail: string;
  done: boolean;
  // The button on an unfinished step. The finished step has none.
  action: string | null;
}

export interface SetupFacts {
  // The tutor has at least one subject added on the Teaching page.
  hasSubjects: boolean;
  // The tutor has at least one weekly time on the Teaching page.
  hasAvailability: boolean;
}

// "Create your tutor account" is done the moment this screen shows (a tutor profile exists). The other two read the account.
export function setupSteps(f: SetupFacts): SetupStep[] {
  return [
    { id: 'account', title: 'Create your tutor account', detail: '', done: true, action: null },
    { id: 'teaching', title: 'Set up your teaching page', detail: 'Add your subjects, rates and bio so students can find you.', done: f.hasSubjects, action: f.hasSubjects ? null : 'Set Up' },
    { id: 'availability', title: 'List your availability', detail: "Set the times you're available for sessions.", done: f.hasAvailability, action: f.hasAvailability ? null : 'Add Availability' },
  ];
}

export function setupProgress(steps: SetupStep[]): { done: number; total: number; pct: number } {
  const done = steps.filter((s) => s.done).length;
  return { done, total: steps.length, pct: steps.length === 0 ? 0 : Math.round((done / steps.length) * 100) };
}

export const setupComplete = (steps: SetupStep[]): boolean => steps.every((s) => s.done);

// A tutor nobody has rated shows a dash, never a zero.
export function ratingText(rating: number, reviews: number): string {
  return reviews > 0 && Number.isFinite(rating) && rating > 0 ? rating.toFixed(1) : '—';
}

// South African time is UTC+2 all year. The first moment of this month there, as an ISO string, so "this month" means the month a tutor lives in.
export function saMonthStart(now: number = Date.now()): string {
  const shifted = new Date(now + 2 * 3_600_000);
  return new Date(Date.UTC(shifted.getUTCFullYear(), shifted.getUTCMonth(), 1) - 2 * 3_600_000).toISOString();
}

export interface EarningLine { kind: string; availableDelta: number; createdAt: string }

// What moved into the tutor's credit this month from lessons: the share of a lesson (and a bonus), less any that was taken back after a refund.
export function earningsThisMonth(lines: EarningLine[], now: number = Date.now()): number {
  const from = Date.parse(saMonthStart(now));
  return lines
    .filter((l) => (l.kind === 'session_credit' || l.kind === 'refund_reversal') && Date.parse(l.createdAt) >= from)
    .reduce((sum, l) => sum + l.availableDelta, 0);
}

export const DASH_COPY = {
  eyebrow: 'Tutor dashboard',
  welcome: 'Manage your teaching, sessions and opportunities on Tutorlage.',
  noSessions: 'You have no upcoming sessions',
  sessions: (n: number) => `You have ${n} upcoming session${n === 1 ? '' : 's'}`,
  getStarted: 'Get Started',
  getStartedLead: 'Complete these steps to start teaching and getting students.',
  upNext: 'Up next',
  upNextLead: 'The sessions you have coming up.',
  upNextEmpty: 'No sessions yet. Open the Bounty Board below to take a request, or share your booking page so families can book you.',
  video: 'Open a Video Room',
  videoLead: 'Open a room and share its link with adult learners or parents. They wait in a lobby until you let them in. A learner under 18 joins through their booked session instead.',
  videoButton: 'Open or find a video room',
} as const;
