// MONTHLY PLANS, VERSION 1 (PM line 91, 28 Nov 2026): the pure half (no browser, no Supabase), so scripts/dev/monthly-plan-test.ts runs it.
// A plan is 4, 8 or 12 one-hour lessons within 4 weeks, on the same weekly day or days and times. The database (confirm_lesson_plan) checks every date,
// price and the credit again and books all of the lessons or none.
import { longDate } from './pageConfirm';
import { southAfricanStartIso } from './requestSchedule';
import { rand0, shortfall } from './wallet';
import type { PromoQuote } from './promoCode';
import { bookingRefusalWords, type DayTimes } from './tutorBooking';
import { parsePlanSizes, sizesInWords } from './publicTutorPage';

export const PLAN_WEEKS = 4;
// How far ahead the open times are asked for: a plan starts within 8 days and ends within 4 weeks of its first lesson (the database's ceiling is 42 days).
export const PLAN_DAYS_AHEAD = 42;
// The version of the agreement below. The database holds the same value in the setting current_plan_agreement_version and refuses any other.
export const PLAN_AGREEMENT_VERSION = '2026-11-28';

export const WEEKDAY_NAMES = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'] as const;
const SHORT_DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'] as const;
const SHORT_MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'] as const;
// Monday first, as families read a week.
export const WEEKDAY_ORDER = [1, 2, 3, 4, 5, 6, 0] as const;

export const lessonsAWeek = (size: number): number => size / PLAN_WEEKS;

const utc = (iso: string): Date => {
  const [y, m, d] = iso.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d));
};
export const weekdayOf = (iso: string): number => utc(iso).getUTCDay();
export const addDays = (iso: string, n: number): string => new Date(utc(iso).getTime() + n * 86_400_000).toISOString().slice(0, 10);
// "Tue 1 Dec"
export function shortDate(iso: string): string {
  const d = utc(iso);
  return `${SHORT_DAYS[d.getUTCDay()]} ${d.getUTCDate()} ${SHORT_MONTHS[d.getUTCMonth()]}`;
}

export interface PlanSlot { weekday: number | null; time: string }
export const emptySlots = (size: number): PlanSlot[] => Array.from({ length: lessonsAWeek(size) }, () => ({ weekday: null, time: '' }));

// The four dates of one weekly day and time: the first such day whose time is at least 24 hours away (South African time), and the three weeks after it.
export function slotDates(weekday: number, time: string, now: Date): string[] {
  const earliest = now.getTime() + 24 * 3_600_000;
  const today = new Date(now.getTime() + 2 * 3_600_000).toISOString().slice(0, 10);
  let date = addDays(today, (weekday - weekdayOf(today) + 7) % 7);
  while (new Date(southAfricanStartIso(date, time)).getTime() < earliest) date = addDays(date, 7);
  return Array.from({ length: PLAN_WEEKS }, (_, i) => addDays(date, 7 * i));
}

// A time on a weekday, with the dates (of its four) on which the tutor is not open. An empty list means it can be chosen.
export interface SlotTime { time: string; closed: string[] }
export function slotTimes(days: DayTimes[], weekday: number, now: Date): SlotTime[] {
  const open = new Map(days.map((d) => [d.date, d.times]));
  const times = Array.from(new Set(days.filter((d) => weekdayOf(d.date) === weekday).flatMap((d) => d.times))).sort();
  return times.map((time) => ({ time, closed: slotDates(weekday, time, now).filter((date) => !open.get(date)?.includes(time)) }));
}

// The weekdays that have at least one time open all four weeks.
export function planWeekdays(days: DayTimes[], now: Date): number[] {
  return WEEKDAY_ORDER.filter((w) => slotTimes(days, w, now).some((t) => t.closed.length === 0));
}

// How many of the plan's first lessons a code still covers.
export const discountedLessons = (quote: PromoQuote | null): number => (quote ? Math.max(0, quote.lessons - quote.lessonNumber + 1) : 0);

export interface PlanLesson { date: string; time: string; iso: string; price: number }

// Every lesson of the plan in order of time, each with its price. null until every weekly day and time is chosen and open all four weeks.
export function planLessons(slots: PlanSlot[], size: number, days: DayTimes[], now: Date, listRand: number, quote: PromoQuote | null): PlanLesson[] | null {
  if (slots.length !== lessonsAWeek(size)) return null;
  if (new Set(slots.map((s) => s.weekday)).size !== slots.length) return null;
  const out: Omit<PlanLesson, 'price'>[] = [];
  for (const s of slots) {
    if (s.weekday === null || !s.time) return null;
    const found = slotTimes(days, s.weekday, now).find((t) => t.time === s.time);
    if (!found || found.closed.length > 0) return null;
    for (const date of slotDates(s.weekday, s.time, now)) out.push({ date, time: s.time, iso: southAfricanStartIso(date, s.time) });
  }
  const off = discountedLessons(quote);
  return out.sort((a, b) => a.iso.localeCompare(b.iso)).map((l, i) => ({ ...l, price: quote && i < off ? quote.payRand : listRand }));
}

export const planTotal = (lessons: Pick<PlanLesson, 'price'>[]): number => lessons.reduce((sum, l) => sum + l.price, 0);

// "15% code applied to your first 3 lessons: R238 each" (null when no code applies)
export function planPromoLine(quote: PromoQuote | null, size: number): string | null {
  const n = Math.min(discountedLessons(quote), size);
  if (!quote || n < 1) return null;
  return n === 1 ? `${quote.percent}% code applied to your first lesson: ${rand0(quote.payRand)}` : `${quote.percent}% code applied to your first ${n} lessons: ${rand0(quote.payRand)} each`;
}

export const planShortfallSentence = (size: number, total: number, available: number): string =>
  `Your credit has ${rand0(available)}. These ${size} lessons cost ${rand0(total)}. Add ${rand0(shortfall(total, available))} or more.`;

export interface PlanBooked { paidRand: number; availableRand: number | null; lessons: number }
// What confirm_lesson_plan answered. null = not a booking (never treated as one).
export function parsePlanBooked(data: unknown, size: number): PlanBooked | null {
  const d = (data ?? {}) as { booked?: unknown; paid_rand?: unknown; available_rand?: unknown; lessons?: unknown };
  if (d.booked !== true || !Array.isArray(d.lessons) || d.lessons.length !== size) return null;
  return { paidRand: Number(d.paid_rand) || 0, availableRand: typeof d.available_rand === 'number' ? d.available_rand : null, lessons: d.lessons.length };
}

// The words for a refusal. A refusal about one lesson's time names that date (the database sends it as the error's detail).
export function planRefusalWords(e: unknown, name: string): string {
  const err = (e ?? {}) as { message?: unknown; details?: unknown };
  const message = typeof err.message === 'string' && err.message ? err.message : 'The plan could not be booked.';
  const when = typeof err.details === 'string' ? /^lesson_plan_date:(\d{4}-\d\d-\d\d) (\d\d:\d\d)$/.exec(err.details) : null;
  if (!when) return bookingRefusalWords(message, name);
  const rest = message.replace(/^.*?\d\d:\d\d: /, '');
  return `${longDate(when[1])} at ${when[2]}: ${bookingRefusalWords(rest, name)}`;
}

// THE AGREEMENT the family accepts: the eight points of the manual agreement (28 Nov 2026), with the tutor's price in point 2.
// Change the words only together with PLAN_AGREEMENT_VERSION and the database setting.
export function planAgreement(listRand: number): { title: string; text: string }[] {
  return [
    { title: 'The plan.', text: 'The tutor keeps the usual times above for the learner and teaches one-hour online lessons. The parent intends to book the chosen number of lessons in each 4 weeks.' },
    { title: 'Booking and payment.', text: `Each lesson is booked on Tutorlage and paid from the parent's lesson credit at the price shown when booking (${rand0(listRand)} an hour on the date of this plan, less any code discount). The parent adds credit before booking. Nobody pays the tutor directly.` },
    { title: 'Cancelling.', text: "A lesson can be cancelled before it starts and the full price goes back to the parent's lesson credit. Both sides agree to give 24 hours' notice wherever they can." },
    { title: 'Missed lessons.', text: 'If the tutor cancels or does not turn up, the parent is refunded in full. Once a lesson has started, any refund is decided by Tutorlage, case by case, under its Refund Policy.' },
    { title: 'No tie-in.', text: "There is no minimum period and no penalty. Either side may end this plan at any time by telling the other. Booked lessons can be cancelled as in point 3. Unused lesson credit stays in the parent's account for at least three years, and is paid back to a bank account in the cases the Refund Policy sets out, including when the account is closed." },
    { title: 'Safety.', text: "Lessons are online only. A parent or guardian must be reachable during every lesson with a learner under 18, and is strongly advised to be within sight and hearing. In Tutorlage's video room a learner under 18 takes part with sound only. The tutor has no private contact with a learner under 18 except through the parent or guardian." },
    { title: 'Results.', text: 'The tutor prepares and teaches with care. No mark or result is promised.' },
    { title: "Tutorlage's rules.", text: "Tutorlage's Terms of Service, Privacy Policy and Refund Policy apply to every lesson. This plan does not replace or change them; where it says something different, they apply." },
  ];
}

export const PLAN_COPY = {
  choose: 'How to book',
  one: 'One lesson',
  plan: 'Monthly plan',
  intro: (name: string) => `One-hour lessons with ${name} on the same days and times for 4 weeks, all booked in one step.`,
  size: 'Lessons over 4 weeks',
  sizeButton: (n: number) => `${n} lessons`,
  perWeek: (n: number) => `${lessonsAWeek(n)} a week`,
  slot: (i: number, of: number) => (of === 1 ? 'Your weekly day and time' : `Weekly lesson ${i} of ${of}`),
  day: 'Day of the week',
  chooseDay: 'Choose a day',
  time: 'Time (South African time)',
  chooseTime: 'Choose a time',
  closed: (dates: string[]) => `not open ${dates.slice(0, 2).map(shortDate).join(', ')}${dates.length > 2 ? ` and ${dates.length - 2} more` : ''}`,
  loading: 'Loading the times…',
  noDays: (name: string) => `${name} has no weekly time that is open for all 4 weeks. Book single lessons, or come back later.`,
  tooFewDays: (name: string, days: number) => `${name} has a time open for all 4 weeks on only ${days} ${days === 1 ? 'day' : 'days'} of the week. Choose fewer lessons, or book single lessons.`,
  timesFailed: 'We could not load the times. Check your connection and try again.',
  note: (name: string) => `Open times start 24 hours from now. Your lessons are booked when you confirm them; ${name} does not need to accept them.`,
  chooseLearner: 'Add or choose the learner these lessons are for.',
  gone: 'A time you chose is no longer open for all 4 weeks. Choose it again.',
  dates: 'Your lesson dates',
  total: (n: number, name: string, total: number) => `${n} lessons with ${name}: ${rand0(total)}`,
  each: (listRand: number) => `${rand0(listRand)} a lesson. No extra fee for a plan.`,
  chooseFirst: 'Choose the subject, grade, days and times to continue.',
  creditNote: 'You check every date before anything is booked.',
  next: 'Continue',
  heading: 'Check your plan',
  lessons: 'Lessons',
  totalLabel: 'Total',
  datesInZone: 'Your lesson dates (South African time)',
  left: 'Credit left afterwards',
  agreement: 'Monthly plan agreement',
  between: (name: string) => `Between you and ${name}, for the lessons listed above.`,
  forYourself: 'You are booking for yourself, so "the parent" below means you.',
  accept: 'I accept the monthly plan agreement',
  tickFirst: 'Tick the box to accept the agreement.',
  confirm: (n: number) => `Confirm ${n} lessons`,
  unknown: (n: number) => `We did not hear back, so we cannot say yet whether your lessons were booked. Press Confirm ${n} lessons again: you will not be charged twice.`,
  bookedMore: (name: string, n: number) => `${name} has been told. Your ${n} lessons are in your sessions list.`,
  renewal: 'A plan does not renew by itself. We remind you in the app a week before the last lesson.',
  another: 'Book something else',
} as const;

// ---- the tutor's own switch ------------------------------------------------------------------------------------------------------------------
export interface MyPlanSettings { pageOn: boolean; booksOnConfirm: boolean; sizes: number[] }
interface DbResult { data: unknown; error: { message?: string } | null }
export interface PlanClient { rpc(fn: string, args?: Record<string, unknown>): PromiseLike<DbResult> }

export function parseMyPlanSettings(data: unknown): MyPlanSettings | null {
  const d = (data ?? {}) as { is_tutor?: unknown; page_on?: unknown; books_on_confirm?: unknown; sizes?: unknown };
  return d.is_tutor === true ? { pageOn: d.page_on === true, booksOnConfirm: d.books_on_confirm === true, sizes: parsePlanSizes(d.sizes) } : null;
}

// null: nothing to show (not a tutor, a database without monthly plans, or any error).
export async function fetchMyPlanSettings(client: PlanClient): Promise<MyPlanSettings | null> {
  try {
    const { data, error } = await client.rpc('my_plan_settings');
    return error ? null : parseMyPlanSettings(data);
  } catch {
    return null;
  }
}

export async function saveMyPlanSizes(client: PlanClient, sizes: number[]): Promise<{ settings: MyPlanSettings } | { problem: string }> {
  try {
    const { data, error } = await client.rpc('set_my_plan_sizes', { p_sizes: sizes });
    const settings = error ? null : parseMyPlanSettings(data);
    if (settings) return { settings };
    return { problem: error?.message && /Monthly plans need a page/.test(error.message) ? PLAN_SWITCH_COPY.needs : PLAN_SWITCH_COPY.failed };
  } catch {
    return { problem: PLAN_SWITCH_COPY.failed };
  }
}

export const PLAN_SWITCH_COPY = {
  title: 'Monthly plans',
  off: 'Switched off. Switch this on to let families book 4 weeks of lessons at once from your page.',
  on: (sizes: number[]) => `Switched on: families can book ${sizesInWords(sizes)} lessons over 4 weeks from your page.`,
  explain: 'A family chooses the same days and times for 4 weeks and books them all in one step, at your usual price, paid from their lesson credit. You do not need to accept them. If you cannot teach a booked lesson, cancel it under Sessions.',
  choose: 'Sizes you offer',
  size: (n: number) => `${n} lessons (${lessonsAWeek(n)} a week)`,
  switchOn: 'Switch on monthly plans',
  save: 'Save sizes',
  switchOff: 'Switch off monthly plans',
  tickOne: 'Tick at least one size.',
  needs: 'Monthly plans need a page where families book without asking you first: a request that waits for your answer cannot hold your times for 4 weeks. Switch your page on and accept the current Terms of Service to offer plans.',
  saved: 'Saved',
  failed: 'We could not save that. Check your connection and try again.',
} as const;
