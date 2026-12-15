// SAFEGUARDING PHASE 4 (CEO source s61 to s64): what the tutor's checklist says. The database (my_safeguarding_dashboard) decides every status; this file only
// words it. While safeguarding is switched off the database answers {show: false} and the tutor sees the page exactly as before.

export type ItemKey = 'identity' | 'discipline' | 'training' | 'criminal' | 'nrso' | 'ncpr';
export type ItemStatus = 'done' | 'review' | 'authority' | 'action' | 'not_open' | 'not_required' | 'problem';
export type OverallStatus = 'preparing' | 'published_unavailable' | 'restricted' | 'eligible' | 'renewal' | 'hold';

export type Dashboard = {
  show: true;
  status: OverallStatus;
  bookable: boolean;
  course_live: boolean;
  open_requests: number;
  form_submitted: boolean;
  form_open: boolean;
  items: { key: ItemKey; status: ItemStatus }[];
  form: { done: number; total: number };
  screening: { done: number; total: number };
};

type Rpc = { rpc: (name: string, args?: Record<string, unknown>) => PromiseLike<{ data: unknown; error: unknown }> };

/** null when there is nothing to show (switched off, not a tutor, or any doubt). */
export async function fetchDashboard(client: Rpc): Promise<Dashboard | null> {
  try {
    const { data, error } = await client.rpc('my_safeguarding_dashboard');
    const d = data as Partial<Dashboard> | null;
    return !error && d?.show === true && Array.isArray(d.items) ? (d as Dashboard) : null;
  } catch {
    return null;
  }
}

// s62, word for word.
export const STATUS_MESSAGE: Record<OverallStatus, string> = {
  preparing: 'Your tutor profile is being prepared. Complete the required onboarding steps to publish your profile.',
  published_unavailable: 'Your profile is published. Complete the outstanding verification requirements to start accepting eligible bookings.',
  restricted: 'You are currently eligible to teach approved recipients only. Complete the remaining safeguarding screening to expand your teaching eligibility.',
  eligible: 'You are ready to accept eligible bookings on Tutorlage.',
  renewal: 'One or more verification requirements need renewal. Review your outstanding tasks to maintain your teaching eligibility.',
  hold: 'Your account is on hold. Tutorlage will contact you.',
};

// s61: "Can I currently teach? Which recipients can I teach?"
export const CAN_TEACH: Record<OverallStatus, string> = {
  preparing: 'You cannot take bookings yet.',
  published_unavailable: 'You cannot take bookings yet.',
  restricted: 'You can teach approved adult learners only.',
  eligible: 'You can take bookings.',
  renewal: 'A renewal is due.',
  hold: 'You cannot take bookings at the moment.',
};

export const STATUS_WORD: Record<ItemStatus, string> = {
  done: 'Verified',
  review: 'With Tutorlage',
  authority: 'With the department',
  action: 'Action required',
  not_open: 'Not open yet',
  not_required: 'Not needed',
  problem: 'Needs attention',
};

export type ItemAction = { label: string; to: 'documents' | 'subjects' | 'course' | 'form' };
export type ChecklistRow = { key: ItemKey; title: string; status: ItemStatus; word: string; text: string; action: ItemAction | null };

const TITLE: Record<ItemKey, string> = {
  identity: 'Identity verification',
  discipline: 'Subjects you may teach',
  training: 'Safeguarding training',
  criminal: 'Criminal background screening',
  nrso: 'Sex offender register (NRSO)',
  ncpr: 'Child protection register (NCPR)',
};

const ASKS: Record<ItemKey, string> = {
  identity: 'Upload your ID document so Tutorlage can check it.',
  discipline: 'Add a subject with the result or qualification that shows you may teach it.',
  training: 'Complete our free online course on professional conduct and safeguarding.',
  criminal: 'Add your SAPS certificate or police report in the safeguarding form.',
  nrso: 'Complete the safeguarding form so Tutorlage can send your enquiry.',
  ncpr: 'Complete the safeguarding form so Tutorlage can send your enquiry.',
};

function textFor(key: ItemKey, status: ItemStatus): string {
  if (status === 'done') return key === 'training' ? 'You have completed the course.' : 'Checked and recorded.';
  if (status === 'review') return 'Tutorlage is working on this. You do not need to do anything now.';
  if (status === 'authority') return 'Sent to the government office. We cannot say how long it will take.';
  if (status === 'not_open') return 'Tutorlage has not opened this step yet.';
  if (status === 'not_required') return 'Not required for you at present.';
  if (status === 'problem') return 'Tutorlage will contact you about this.';
  return ASKS[key];
}

function actionFor(key: ItemKey, status: ItemStatus): ItemAction | null {
  if (status === 'not_open' || status === 'not_required' || status === 'problem') return null;
  if (key === 'identity') return status === 'done' ? null : { label: status === 'action' ? 'Upload ID' : 'View documents', to: 'documents' };
  if (key === 'discipline') return { label: status === 'action' ? 'Add a subject' : 'View subjects', to: 'subjects' };
  if (key === 'training') return { label: status === 'done' ? 'View course' : 'Open course', to: 'course' };
  if (status === 'done') return null;
  return { label: status === 'action' ? 'Continue the form' : 'View status', to: 'form' };
}

export function checklist(d: Dashboard): ChecklistRow[] {
  return d.items.map(({ key, status }) => ({ key, title: TITLE[key], status, word: STATUS_WORD[status], text: textFor(key, status), action: actionFor(key, status) }));
}

/** Who each unfinished item waits on (s61 "What is preventing me" and "What must I do next"). Empty groups are left out. */
export function waitingOn(d: Dashboard): { heading: string; titles: string[] }[] {
  const of = (s: ItemStatus) => d.items.filter((i) => i.status === s).map((i) => TITLE[i.key]);
  return [
    { heading: 'Awaiting you', titles: of('action') },
    { heading: 'Awaiting Tutorlage', titles: [...of('review'), ...of('not_open'), ...of('problem')] },
    { heading: 'Awaiting the authority', titles: of('authority') },
  ].filter((g) => g.titles.length > 0);
}
