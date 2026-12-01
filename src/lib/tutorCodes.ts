// TUTORS' OWN DISCOUNT CODES (PM lines 123, 124 and 127; migrations 20261210100000 and 20261210150000): the pure half (no browser, no Supabase), so
// scripts/dev/own-discount-codes-test.ts runs it. A tutor chooses the size and the number of lessons and pays for the discount; Tutorlage's part is the
// same with or without it, and where the family pays less than that part the tutor pays the rest when the lesson is booked. Every rule and number is the
// database's: this file only shows what it answers.
import { rand0, randExact } from './wallet';
import { formatSaDate } from './saTime';

export interface TutorCodesClient {
  rpc: (fn: string, args?: Record<string, unknown>) => PromiseLike<{ data: unknown; error: { message?: string; code?: string } | null }>;
}

export interface CodePreview { percent: number; familyPays: number; discountRand: number; youReceive: number; youPay: number; youHold?: number }
export type CodeState = 'open' | 'closed' | 'off';
export interface OwnCode { id: string; code: string; percent: number; lessons: number; joinUntil: string; state: CodeState; families: number; lessonsUsed: number; discountRand: number }
export interface OwnCodes {
  canMake: boolean; percents: number[]; maxLessons: number; joinDays: number; useDays: number; maxOpen: number; priceRand: number; shareRand: number;
  preview: CodePreview[]; codes: OwnCode[];
  maxPercent: number;   // 0 where the database has no free choice of size (the capped version): the buttons are then the only sizes
  balanceRand: number;  // what the tutor holds and could pay our fee with
  termsOk: boolean;     // false: the current Terms must be accepted before a code is made or reopened (a database without the question: true)
}

const num = (v: unknown): number => (typeof v === 'number' && Number.isFinite(v) ? v : 0);
const str = (v: unknown): string => (typeof v === 'string' ? v : '');
const list = (v: unknown): Record<string, unknown>[] => (Array.isArray(v) ? (v as Record<string, unknown>[]).filter((x) => !!x && typeof x === 'object') : []);
const STATES: CodeState[] = ['open', 'closed', 'off'];

// null: not a tutor, the feature is switched off, or a database without it. The card then shows nothing.
export function parseOwnCodes(data: unknown): OwnCodes | null {
  const d = (data ?? {}) as Record<string, unknown>;
  if (d.is_tutor !== true || d.open !== true) return null;
  return {
    canMake: d.can_make === true,
    percents: Array.isArray(d.percents) ? (d.percents as unknown[]).filter((x): x is number => typeof x === 'number') : [],
    maxLessons: num(d.max_lessons), joinDays: num(d.join_days), useDays: num(d.use_days), maxOpen: num(d.max_open), priceRand: num(d.price_rand), shareRand: num(d.share_rand),
    preview: list(d.preview).map(parsePreview), maxPercent: num(d.max_percent), balanceRand: num(d.balance_rand), termsOk: d.terms_ok !== false,
    codes: list(d.codes).map((c) => ({
      id: str(c.id), code: str(c.code), percent: num(c.percent), lessons: num(c.lessons), joinUntil: str(c.join_until),
      state: (STATES.includes(c.state as CodeState) ? c.state : 'off') as CodeState, families: num(c.families), lessonsUsed: num(c.lessons_used), discountRand: num(c.discount_rand),
    })).filter((c) => c.id && c.code),
  };
}

const parsePreview = (p: Record<string, unknown>): CodePreview =>
  ({ percent: num(p.percent), familyPays: num(p.family_pays), discountRand: num(p.discount_rand), youReceive: num(p.you_receive), youPay: num(p.you_pay), ...(num(p.you_hold) > num(p.you_pay) ? { youHold: num(p.you_hold) } : {}) });

// What one lesson would come to at any size (null: outside the limits, or the question could not be asked).
export async function fetchCodePreview(client: TutorCodesClient, percent: number): Promise<CodePreview | null> {
  try {
    const { data, error } = await client.rpc('tutor_code_preview', { p_percent: percent });
    return !error && data && typeof data === 'object' ? parsePreview(data as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

export async function fetchOwnCodes(client: TutorCodesClient): Promise<OwnCodes | null> {
  try {
    const { data, error } = await client.rpc('my_discount_codes');
    return error ? null : parseOwnCodes(data);
  } catch {
    return null;
  }
}

type Changed = { codes: OwnCodes | null } | { problem: string };
async function change(client: TutorCodesClient, fn: string, args: Record<string, unknown>): Promise<Changed> {
  try {
    const { data, error } = await client.rpc(fn, args);
    // The database's refusals are plain sentences written for the tutor.
    if (error) return { problem: error.message && ['22023', '23505', '55000', '42501'].includes(error.code ?? '') ? error.message : OWN_CODES_COPY.failed };
    return { codes: parseOwnCodes(data) };
  } catch {
    return { problem: OWN_CODES_COPY.failed };
  }
}
export const createOwnCode = (client: TutorCodesClient, code: string, percent: number, lessons: number): Promise<Changed> =>
  change(client, 'create_discount_code', { p_code: code.trim(), p_percent: percent, p_lessons: lessons });
// The tutor's own tap on the accept line: the database records the acceptance, as every other one is, and the codes are asked again.
export async function acceptTermsForCodes(client: TutorCodesClient): Promise<Changed> {
  try {
    const { error } = await client.rpc('accept_current_policies');
    return error ? { problem: OWN_CODES_COPY.acceptFailed } : { codes: await fetchOwnCodes(client) };
  } catch {
    return { problem: OWN_CODES_COPY.acceptFailed };
  }
}
export const changeOwnCode = (client: TutorCodesClient, id: string, action: 'off' | 'renew'): Promise<Changed> => change(client, 'change_discount_code', { p_id: id, p_action: action });

// The shape the database accepts (3 to 32 letters, numbers, - or _).
export const OWN_CODE_PATTERN = /^[A-Za-z0-9][A-Za-z0-9_-]{2,31}$/;

// The tutor's link to share: the page, with the code in ?discount= (?code= already means a Tutorlage sign-up code, and is what signing in with Google returns).
export const ownCodeLink = (pageAddress: string, code: string): string => `https://tutorlage.com/t/${encodeURIComponent(pageAddress)}?discount=${encodeURIComponent(code)}`;

// The word from such a link is kept on the device for 30 days, for that tutor's page only: "Book a lesson" and signing up drop the query string. It only fills
// the box in; nothing is joined until the family taps Apply. Any storage problem: nothing kept.
export const TUTOR_CODE_STORAGE_KEY = 'tutorlage.tutor-code';
export const TUTOR_CODE_REMEMBER_DAYS = 30;
type Store = Pick<Storage, 'getItem' | 'setItem'>;
const deviceStore = (): Store | null => {
  try {
    return typeof window === 'undefined' ? null : window.localStorage;
  } catch {
    return null;
  }
};
export function rememberTutorCodeFromUrl(location: { pathname: string; search: string } | null = typeof window === 'undefined' ? null : window.location,
  now: number = Date.now(), store: Store | null = deviceStore()): void {
  try {
    const page = location && /^\/t\/([A-Za-z0-9_-]{3,32})(\/|$)/.exec(location.pathname)?.[1];
    const word = location && new URLSearchParams(location.search).get('discount')?.trim();
    if (!page || !word || !OWN_CODE_PATTERN.test(word)) return;
    store?.setItem(TUTOR_CODE_STORAGE_KEY, JSON.stringify({ page: page.toUpperCase(), code: word.toUpperCase(), at: now }));
  } catch {
    // a blocked or full store: the family can still type the code
  }
}
export function recallTutorCode(pageAddress: string, now: number = Date.now(), store: Store | null = deviceStore()): string | null {
  try {
    const kept = JSON.parse(store?.getItem(TUTOR_CODE_STORAGE_KEY) ?? 'null') as { page?: unknown; code?: unknown; at?: unknown } | null;
    if (!kept || kept.page !== pageAddress.toUpperCase() || typeof kept.code !== 'string' || !OWN_CODE_PATTERN.test(kept.code)) return null;
    return typeof kept.at === 'number' && now - kept.at < TUTOR_CODE_REMEMBER_DAYS * 86_400_000 ? kept.code : null;
  } catch {
    return null;
  }
}
export const ownCodeShareText = (c: Pick<OwnCode, 'code' | 'percent' | 'lessons'>, link: string): string =>
  `New to my lessons? Get ${c.percent}% off your first ${c.lessons === 1 ? 'lesson' : `${c.lessons} lessons`} with me on Tutorlage with the code ${c.code}: ${link}`;

const lessonsWord = (n: number): string => `${n} ${n === 1 ? 'lesson' : 'lessons'}`;
const familiesWord = (n: number): string => `${n} ${n === 1 ? 'family' : 'families'}`;

export const OWN_CODES_COPY = {
  title: 'Your discount codes',
  what: 'Offer a discount to families new to you. You choose it, and it comes out of your share: Tutorlage’s part stays the same.',
  whatOpen: 'Offer a discount to families new to you, up to nothing to pay. You pay for it: Tutorlage’s part stays the same in rand.',
  otherSize: 'Or type your own (percent)',
  sizeRange: (max: number) => `Choose a whole number from 1 to ${max}.`,
  youPay: (owed: number, balance: number, hold?: number) =>
    `When each such lesson is booked, ${rand0(hold ?? owed)} is taken from your earnings or money you have added. ${hold ? `Our fee is ${randExact(owed)}; the rest comes back to you with your carried cents. ` : ''}You have ${rand0(balance)} now. Without enough, the booking does not go through. It is not returned if the family cancels on the day and is not refunded.`,
  acceptFirst: 'Before you make or reopen a code, accept the current Terms of Service. They say who pays for a discount.',
  acceptTerms: 'Read the Terms of Service',
  acceptPrivacy: 'Read the Privacy Policy',
  accept: 'I accept the new Terms and Privacy Policy',
  accepting: 'Saving…',
  acceptFailed: 'We could not save that. Check your connection and try again.',
  notCounted: 'A lesson the family pays nothing for does not count towards your level or your rating.',
  addMoney: 'Add money',
  where: 'It works on lessons with you only: bookings from your page, monthly plans, and requests sent to you.',
  none: 'You have no code. Nothing is discounted until you make one.',
  pageOff: 'Your public page is off. New families join a code on your page, so switch it on to use one.',
  notYet: 'You can make a code once you are approved.',
  code: 'Your word for the code',
  codeHint: '3 to 32 letters or numbers, no spaces',
  size: 'Discount',
  lessons: 'Lessons per family',
  sum: (p: CodePreview, price: number, share: number) =>
    `For a ${rand0(price)} lesson the family pays ${p.familyPays === 0 ? 'nothing' : rand0(p.familyPays)} and you receive ${p.youReceive === 0 ? 'nothing' : randExact(p.youReceive)} (${randExact(share)} without a code)${p.youPay > 0 ? `, and you pay ${randExact(p.youPay)}` : ''}.`,
  terms: (join: number, use: number) => `Families can join for ${join} days, and use it on lessons in the ${use} days after they join. A family who joined keeps the discount even if you switch the code off.`,
  create: 'Create code',
  creating: 'Saving…',
  failed: 'That could not be saved. Please try again.',
  badCode: 'Use 3 to 32 letters or numbers, with no spaces.',
  line: (c: OwnCode) => `${c.percent}% off, ${lessonsWord(c.lessons)} per family`,
  state: (c: OwnCode) => (c.state === 'open' ? `Open to new families until ${formatSaDate(c.joinUntil)}` : c.state === 'closed' ? 'Closed to new families' : 'Switched off for new families'),
  use: (c: OwnCode) => `${familiesWord(c.families)} joined · ${lessonsWord(c.lessonsUsed)} used · cost you ${rand0(c.discountRand)}`,
  off: 'Switch off',
  renew: (days: number) => `Open for ${days} more days`,
  copy: 'Copy link',
  copied: 'Link copied',
  whatsapp: 'Share on WhatsApp',
} as const;

// ---- the family's side: a code typed on the tutor's page ------------------------------------------------------------------------------------------
type Refusal = 'invalid' | 'other_tutor' | 'closed' | 'not_new' | 'has_discount' | 'not_eligible' | 'self' | 'limited' | 'failed';
interface JoinRefused { joined: false; reason: Refusal; name: string }
export type JoinResult = { joined: true; already: boolean; percent: number; left: number; until: string; name: string } | JoinRefused;
const REASONS = ['invalid', 'other_tutor', 'closed', 'not_new', 'has_discount', 'not_eligible', 'self', 'limited'] as const;

export async function joinTutorCode(client: TutorCodesClient, code: string, tutorId: string): Promise<JoinResult> {
  try {
    const { data, error } = await client.rpc('join_tutor_code', { p_code: code.trim(), p_tutor: tutorId });
    const d = (data ?? {}) as Record<string, unknown>;
    if (error) return { joined: false, reason: 'failed', name: '' };
    const name = str(d.first_name);
    if (d.joined === true) return { joined: true, already: d.already === true, percent: num(d.percent), left: num(d.left), until: str(d.until), name };
    return { joined: false, reason: REASONS.find((r) => r === d.reason) ?? 'failed', name };
  } catch {
    return { joined: false, reason: 'failed', name: '' };
  }
}

export const JOIN_COPY = {
  open: (name: string) => `Have a discount code from ${name}?`,
  label: 'Discount code',
  apply: 'Apply',
  applying: 'Checking…',
} as const;

export function joinMessage(r: JoinResult, name: string): { tone: 'good' | 'note'; text: string } {
  if (r.joined) {
    if (r.left < 1) return { tone: 'note', text: Date.parse(r.until) < Date.now() ? `Your discount with ${name} has ended.` : `You have already used your discount with ${name}.` };
    return { tone: 'good', text: `${r.already ? 'You already have' : 'Code accepted:'} ${r.percent}% off ${r.left === 1 ? 'one lesson' : `${r.left} lessons`} with ${name}, for lessons up to ${formatSaDate(r.until)}.` };
  }
  const text: Record<Refusal, string> = {
    invalid: 'We don’t recognise that code.',
    other_tutor: 'That code belongs to another tutor.',
    closed: 'That code is not open to new families any more.',
    not_new: `Tutor codes are for families new to ${name}.`,
    has_discount: 'You already have a discount on your next lessons. Only one discount applies to a lesson.',
    not_eligible: 'Codes are used from a parent or learner account.',
    self: 'You cannot use your own code.',
    limited: 'Too many tries just now. Please try again later.',
    failed: 'The code could not be checked. Please try again.',
  };
  return { tone: 'note', text: text[(r as JoinRefused).reason] };
}
