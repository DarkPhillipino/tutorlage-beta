// MONTHLY PLANS, VERSION 1 (PM lines 91 to 94 and 96, 28 Nov 2026): the pure half (no browser, no Supabase), so scripts/dev/monthly-plan-test.ts runs it.
// A plan is one-hour lessons within 4 weeks, at most one a day: 4, 8 or 12 of them where the tutor has room, a package of exactly the room, or a custom
// number the tutor must accept. The database (confirm_lesson_plan) checks every date, price, week, choice and the credit again and books all or nothing.
import { longDate } from './pageConfirm';
import { southAfricanStartIso } from './requestSchedule';
import { rand0, shortfall } from './wallet';
import type { PromoQuote } from './promoCode';
import { bookingRefusalWords, type DayTimes } from './tutorBooking';

export const PLAN_WEEKS = 4;
// How far ahead the open times are asked for: the four weeks start two days ahead (the database's ceiling is 42 days).
export const PLAN_DAYS_AHEAD = 42;

export const WEEKDAY_NAMES = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'] as const;
const SHORT_DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'] as const;
const SHORT_MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'] as const;
// Monday first, as families read a week.
export const WEEKDAY_ORDER = [1, 2, 3, 4, 5, 6, 0] as const;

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
// The South African date and time of an ISO time.
export function saParts(iso: string): { date: string; time: string } {
  const sa = new Date(new Date(iso).getTime() + 2 * 3_600_000).toISOString();
  return { date: sa.slice(0, 10), time: sa.slice(11, 16) };
}
// "4", "4 or 8", "4, 8 or 10"; and with "and" for the weeks
export const listWords = (items: (string | number)[], last: 'or' | 'and'): string =>
  items.length <= 1 ? items.join('') : `${items.slice(0, -1).join(', ')} ${last} ${items[items.length - 1]}`;

// ---- what the database offers ------------------------------------------------------------------------------------------------------------------
export type PlanMode = 'online' | 'in_person';
export type ContactChoice = 'direct' | 'parent';
export interface PlanWeek { from: string; capacity: number }
export interface PlanRequestView {
  id: string; status: 'asked' | 'accepted' | 'declined' | 'expired'; studentId: string; learner: string; enrollmentId: string; subject: string; grade: string;
  levelId: string; from: string; starts: string[]; mode: PlanMode | null; place: string | null; priceRand: number; expiresAt: string;
  distanceKm: number | null; travelPerVisit: number; travelRand: number; // travel the family pays beyond the free distance (0: none)
}
// Travel charging (PM lines 95 and 98). null: the database charges none and asks no distance. limitKm is the tutor's own limit or the platform's.
export interface PlanTravel { rate: number; freeKm: number; maxKm: number; limitKm: number; tutorMaxKm: number | null }
export interface PlanView { id: string; learner: string; subject: string; upcoming: number; nextStart: string; mode: PlanMode | null; place: string | null; contact: ContactChoice | null; contactDetail: string | null }
export interface PlanOffer {
  on: boolean; from: string; weeks: PlanWeek[]; capacity: number; sizes: number[]; contactAllowed: boolean; agreementVersion: string;
  requests: PlanRequestView[]; plans: PlanView[]; travel: PlanTravel | null;
}

const obj = (v: unknown): Record<string, unknown> => (v && typeof v === 'object' ? (v as Record<string, unknown>) : {});
const list = (v: unknown): Record<string, unknown>[] => (Array.isArray(v) ? v.map(obj) : []);
const str = (v: unknown): string => (typeof v === 'string' ? v : '');
const num = (v: unknown): number => (Number.isFinite(Number(v)) ? Number(v) : 0);
const isoDay = (v: unknown): string => (/^\d{4}-\d\d-\d\d/.test(str(v)) ? str(v).slice(0, 10) : '');
const mode = (v: unknown): PlanMode | null => (v === 'online' || v === 'in_person' ? v : null);
const contact = (v: unknown): ContactChoice | null => (v === 'direct' || v === 'parent' ? v : null);
const strings = (v: unknown): string[] => (Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string') : []);
export function parseTravel(v: unknown): PlanTravel | null {
  const t = obj(v);
  if (!(num(t.rate) > 0)) return null;
  return { rate: num(t.rate), freeKm: num(t.free_km), maxKm: num(t.max_km), limitKm: num(t.limit_km), tutorMaxKm: t.tutor_max_km === null || t.tutor_max_km === undefined ? null : num(t.tutor_max_km) };
}

function parseRequest(r: Record<string, unknown>): PlanRequestView | null {
  const status = str(r.status);
  if (!str(r.id) || !['asked', 'accepted', 'declined', 'expired'].includes(status)) return null;
  return {
    id: str(r.id), status: status as PlanRequestView['status'], studentId: str(r.student_id), learner: str(r.learner), enrollmentId: str(r.enrollment_id), subject: str(r.subject),
    grade: str(r.grade), levelId: str(r.level_id), from: isoDay(r.from), starts: strings(r.starts), mode: mode(r.mode), place: str(r.place) || null, priceRand: num(r.price_rand), expiresAt: str(r.expires_at),
    distanceKm: r.distance_km === null || r.distance_km === undefined ? null : num(r.distance_km), travelPerVisit: num(r.travel_per_visit), travelRand: num(r.travel_rand),
  };
}
const parseRequests = (v: unknown): PlanRequestView[] => list(v).map(parseRequest).filter((r): r is PlanRequestView => r !== null);
const parsePlan = (p: Record<string, unknown>): PlanView => ({
  id: str(p.id), learner: str(p.learner), subject: str(p.subject), upcoming: num(p.upcoming), nextStart: str(p.next_start), mode: mode(p.mode), place: str(p.place) || null,
  contact: contact(p.contact), contactDetail: str(p.contact_detail) || null,
});
const parsePlans = (v: unknown): PlanView[] => list(v).map(parsePlan).filter((p) => p.id);
const sizesOf = (v: unknown): number[] => (Array.isArray(v) ? v.map(Number).filter((n) => Number.isInteger(n) && n >= 1 && n <= 28) : []);

// null: not an answer (a database without monthly plans, or no page).
export function parsePlanOffer(data: unknown): PlanOffer | null {
  const d = obj(data);
  if (typeof d.on !== 'boolean' || !isoDay(d.from)) return null;
  const weeks = list(d.weeks).map((w) => ({ from: isoDay(w.from), capacity: num(w.capacity) })).filter((w) => w.from);
  const on = d.on && weeks.length === PLAN_WEEKS;
  return {
    on, from: isoDay(d.from), weeks, capacity: on ? num(d.capacity) : 0, sizes: on ? sizesOf(d.sizes) : [], contactAllowed: d.contact_allowed === true,
    agreementVersion: str(d.agreement_version), requests: parseRequests(d.requests), plans: parsePlans(d.plans), travel: parseTravel(d.travel),
  };
}

// ---- spreading the lessons over the four weeks -----------------------------------------------------------------------------------------------
// As evenly as the room allows, earlier weeks first: 10 lessons with room 3, 3, 2, 2 gives 3, 3, 2, 2. null: there is not room for so many.
export function allocate(size: number, weeks: Pick<PlanWeek, 'capacity'>[]): number[] | null {
  const out = weeks.map(() => 0);
  for (let i = 0; i < size; i++) {
    let best = -1;
    for (let w = 0; w < weeks.length; w++) if (out[w] < weeks[w].capacity && (best < 0 || out[w] < out[best])) best = w;
    if (best < 0) return null;
    out[best] += 1;
  }
  return out;
}

// "1 a week", or "3, 3, 2 and 2 in the four weeks"
export function spreadInWords(counts: number[]): string {
  return new Set(counts).size === 1 ? `${counts[0]} a week` : `${listWords(counts, 'and')} in the four weeks`;
}

export const weekDates = (from: string): string[] => Array.from({ length: 7 }, (_, i) => addDays(from, i));

// The weekdays that have any open time in the four weeks.
export function planWeekdays(days: DayTimes[], weeks: PlanWeek[]): number[] {
  const inPlan = new Set(weeks.flatMap((w) => weekDates(w.from)));
  return WEEKDAY_ORDER.filter((d) => days.some((x) => inPlan.has(x.date) && weekdayOf(x.date) === d && x.times.length > 0));
}

// A time on a weekday, with the dates (of the four weeks) on which the tutor is not open. Those lessons are then chosen one by one.
export interface SlotTime { time: string; closed: string[] }
export function slotTimes(days: DayTimes[], weeks: PlanWeek[], weekday: number): SlotTime[] {
  const open = new Map(days.map((d) => [d.date, d.times]));
  const dates = weeks.map((w) => weekDates(w.from).find((d) => weekdayOf(d) === weekday)!);
  const times = Array.from(new Set(dates.flatMap((d) => open.get(d) ?? []))).sort();
  return times.map((time) => ({ time, closed: dates.filter((d) => !open.get(d)?.includes(time)) }));
}

export interface PlanSlot { weekday: number | null; time: string }
export const emptySlots = (n: number): PlanSlot[] => Array.from({ length: n }, () => ({ weekday: null, time: '' }));

// One lesson of the plan: "2-1" is the second lesson of the third week. `key` is "YYYY-MM-DD HH:MM", or null while it needs a time.
export interface LessonPick { id: string; week: number; key: string | null }
export const keyOf = (date: string, time: string): string => `${date} ${time}`;

// What every lesson of the plan is: what the family chose for it by hand, otherwise the weekly day and time of the same place in its week, if open. One a day.
export function buildPicks(counts: number[], weeks: PlanWeek[], slots: PlanSlot[], own: Record<string, string>, days: DayTimes[]): LessonPick[] {
  const open = new Map(days.map((d) => [d.date, d.times]));
  const isOpen = (key: string, w: number) => {
    const [date, time] = key.split(' ');
    return weekDates(weeks[w].from).includes(date) && !!open.get(date)?.includes(time);
  };
  const out: LessonPick[] = [];
  counts.forEach((n, w) => {
    const used = new Set<string>();
    const mine: (string | null)[] = Array.from({ length: n }, () => null);
    // the family's own choices first, so that a weekly day never takes their date
    for (let i = 0; i < n; i++) {
      const key = own[`${w}-${i}`];
      if (key && isOpen(key, w) && !used.has(key.slice(0, 10))) {
        mine[i] = key;
        used.add(key.slice(0, 10));
      }
    }
    for (let i = 0; i < n; i++) {
      const s = slots[i];
      if (mine[i] || own[`${w}-${i}`] || !s || s.weekday === null || !s.time) continue;
      const date = weekDates(weeks[w].from).find((d) => weekdayOf(d) === s.weekday)!;
      if (isOpen(keyOf(date, s.time), w) && !used.has(date)) {
        mine[i] = keyOf(date, s.time);
        used.add(date);
      }
    }
    mine.forEach((key, i) => out.push({ id: `${w}-${i}`, week: w, key }));
  });
  return out;
}

// Every open day and time of one lesson's week. A day another lesson of the plan already has cannot be chosen.
export function weekOptions(days: DayTimes[], week: PlanWeek, picks: LessonPick[], id: string): { key: string; date: string; time: string; taken: boolean }[] {
  const used = new Set(picks.filter((p) => p.id !== id && p.key).map((p) => p.key!.slice(0, 10)));
  const dates = new Set(weekDates(week.from));
  return days.filter((d) => dates.has(d.date)).flatMap((d) => d.times.map((time) => ({ key: keyOf(d.date, time), date: d.date, time, taken: used.has(d.date) })));
}

// ---- prices ------------------------------------------------------------------------------------------------------------------------------------
// How many of the plan's first lessons a code still covers.
export const discountedLessons = (quote: PromoQuote | null): number => (quote ? Math.max(0, quote.lessons - quote.lessonNumber + 1) : 0);

export interface PlanLesson { date: string; time: string; iso: string; price: number }
// The lessons in order of time, each with its price (a code covers the first ones).
export function pricedLessons(times: { date: string; time: string }[], listRand: number, quote: PromoQuote | null): PlanLesson[] {
  const off = discountedLessons(quote);
  return times.map((t) => ({ date: t.date, time: t.time, iso: southAfricanStartIso(t.date, t.time) }))
    .sort((a, b) => a.iso.localeCompare(b.iso))
    // a tutor's own code also ends on a day: a lesson starting after it is full price, as the database holds it
    .map((l, i) => ({ ...l, price: quote && i < off && !(quote.until && Date.parse(l.iso) > Date.parse(quote.until)) ? quote.payRand : listRand }));
}
// How many of these lessons are priced below the list price.
export const coveredCount = (lessons: Pick<PlanLesson, 'price'>[], listRand: number): number => lessons.filter((l) => l.price < listRand).length;
// null until every lesson has its day and time.
export function planLessons(picks: LessonPick[], listRand: number, quote: PromoQuote | null): PlanLesson[] | null {
  if (picks.length === 0 || picks.some((p) => !p.key)) return null;
  return pricedLessons(picks.map((p) => ({ date: p.key!.slice(0, 10), time: p.key!.slice(11) })), listRand, quote);
}
export const lessonsAt = (starts: string[], listRand: number, quote: PromoQuote | null): PlanLesson[] => pricedLessons(starts.map(saParts), listRand, quote);
export const planTotal = (lessons: Pick<PlanLesson, 'price'>[]): number => lessons.reduce((sum, l) => sum + l.price, 0);
export const totalFor = (size: number, listRand: number, quote: PromoQuote | null): number =>
  size * listRand - (quote ? Math.min(discountedLessons(quote), size) * (listRand - quote.payRand) : 0);

// "15% code applied to your first 3 lessons: R238 each" (null when no code applies)
export function planPromoLine(quote: PromoQuote | null, size: number): string | null {
  const n = Math.min(discountedLessons(quote), size);
  if (!quote || n < 1) return null;
  if (quote.tutorCode) {
    const pay = quote.payRand === 0 ? 'nothing to pay' : rand0(quote.payRand);
    return n === 1 ? `${quote.percent}% off with this tutor on your first lesson: ${pay}` : `${quote.percent}% off with this tutor on your first ${n} lessons: ${pay}${quote.payRand === 0 ? '' : ' each'}`;
  }
  return n === 1 ? `${quote.percent}% code applied to your first lesson: ${rand0(quote.payRand)}` : `${quote.percent}% code applied to your first ${n} lessons: ${rand0(quote.payRand)} each`;
}

export const planShortfallSentence = (size: number, total: number, available: number, withTravel = false): string =>
  `Your credit has ${rand0(available)}. These ${size} lessons${withTravel ? ' and the travel' : ''} cost ${rand0(total)}. Add ${rand0(shortfall(total, available))} or more.`;

export interface PlanBooked { paidRand: number; travelRand: number; availableRand: number | null; lessons: number }
// What confirm_lesson_plan answered. null = not a booking (never treated as one).
export function parsePlanBooked(data: unknown, size: number): PlanBooked | null {
  const d = obj(data);
  if (d.booked !== true || !Array.isArray(d.lessons) || d.lessons.length !== size) return null;
  return { paidRand: num(d.paid_rand), travelRand: num(d.travel_rand), availableRand: typeof d.available_rand === 'number' ? d.available_rand : null, lessons: d.lessons.length };
}

// The words for a refusal. A refusal about one lesson's time names that date (the database sends it as the error's detail).
export function planRefusalWords(e: unknown, name: string): string {
  const err = obj(e);
  const message = str(err.message) || 'The plan could not be booked.';
  const when = typeof err.details === 'string' ? /^lesson_plan_date:(\d{4}-\d\d-\d\d) (\d\d:\d\d)$/.exec(err.details) : null;
  if (!when) return bookingRefusalWords(message, name);
  const rest = message.replace(/^.*?\d\d:\d\d: /, '');
  return `${longDate(when[1])} at ${when[2]}: ${bookingRefusalWords(rest, name)}`;
}

// ---- where, and contact (an approved tutor only) ------------------------------------------------------------------------------------------------
export interface PlanChoices { mode: PlanMode | null; place: string; contact: ContactChoice | null; detail: string; km: string }
export const NO_CHOICES: PlanChoices = { mode: null, place: '', contact: null, detail: '', km: '' };
// The distance as typed, "14", "14.5" or "14,5" (one decimal at most). null: not a distance.
export function readKm(typed: string): number | null {
  const s = typed.trim().replace(',', '.');
  return /^\d{1,3}(\.\d)?$/.test(s) ? Number(s) : null;
}
export type KmProblem = 'missing' | 'far' | null;
export function kmProblem(typed: string, travel: PlanTravel): KmProblem {
  const km = readKm(typed);
  return km === null ? 'missing' : km > travel.limitKm ? 'far' : null;
}
// What one visit costs in travel, in whole rands as the database rounds it: each km beyond the free ones, there and back. Whole tenths and cents, no float drift.
export function travelPerVisit(typed: string, travel: PlanTravel | null): number {
  const km = readKm(typed);
  if (!travel || km === null) return 0;
  const tenths = Math.round(km * 10) - Math.round(travel.freeKm * 10);
  return tenths > 0 ? Math.round((tenths * 2 * Math.round(travel.rate * 100)) / 1000) : 0;
}
export const whereReady = (c: PlanChoices, travel: PlanTravel | null = null): boolean =>
  c.mode === 'online' || (c.mode === 'in_person' && c.place.trim().length >= 3 && (!travel || kmProblem(c.km, travel) === null));
export const contactReady = (c: PlanChoices): boolean => c.contact === 'parent' || (c.contact === 'direct' && c.detail.trim().length >= 3);
// The contact choice belongs to a parent or guardian: an adult learner booking for themself has none to make.
export const choicesReady = (c: PlanChoices, allowed: boolean, guardian: boolean, travel: PlanTravel | null = null): boolean => !allowed || (whereReady(c, travel) && (!guardian || contactReady(c)));
export function choicesPayload(c: PlanChoices, allowed: boolean, guardian: boolean, travel: PlanTravel | null = null): Record<string, string> {
  if (!allowed || !c.mode) return {};
  return {
    mode: c.mode,
    ...(c.mode === 'in_person' ? { place: c.place.trim() } : {}),
    ...(c.mode === 'in_person' && travel && readKm(c.km) !== null ? { distance_km: String(readKm(c.km)) } : {}),
    ...(guardian && c.contact ? { contact: c.contact, ...(c.contact === 'direct' ? { contact_detail: c.detail.trim() } : {}) } : {}),
  };
}

// ---- the agreement -------------------------------------------------------------------------------------------------------------------------------
// The wording of page 2 of the manual agreement (CEO, 28 Nov 2026). One change for the app: the second sentence of point 1 says the lessons are booked when
// confirmed. A tutor who is not approved gets the earlier eight points (online only, contact through the parent). Change the words only together with the
// database settings current_plan_agreement_version and current_plan_agreement_version_visit. Points 3 and 5 carry the rule of 28 Nov 2026: no refund
// for a family cancelling on the day of the lesson, except a serious event it proves. Publish only together with that rule (branch same-day-cancel).
// The versions of the words below. The app sends the one it showed; the database refuses any other.
export const AGREEMENT_VERSIONS = { online: '2026-11-28-online', visit: '2026-11-28b' } as const;
export interface AgreementPoint { title: string; text: string; after?: string; contact?: boolean }
export const BOOKED_WHEN = 'The lessons listed above are booked when the parent confirms.';
const payment = (listRand: number): AgreementPoint => ({ title: 'Booking and payment.', text: `Each lesson is booked on Tutorlage and paid from the parent's lesson credit at the price shown when booking (${rand0(listRand)} an hour on the date of this plan, less any code discount). The parent adds credit before booking. Nobody pays the tutor directly.` });
const MISSED: AgreementPoint = { title: 'Missed lessons.', text: 'If the tutor cancels or does not turn up, the parent is refunded in full. Once a lesson has started, any refund is decided by Tutorlage, case by case, under its Refund Policy.' };
const NO_TIE: AgreementPoint = { title: 'No tie-in.', text: "There is no minimum period and no fee for ending the plan. Either side may end this plan at any time by telling the other. Booked lessons stay booked until cancelled as in point 3. Unused lesson credit stays in the parent's account for at least three years, and is paid back to a bank account in the cases the Refund Policy sets out, including when the account is closed." };
const RESULTS: AgreementPoint = { title: 'Results.', text: 'The tutor prepares and teaches with care. No mark or result is promised.' };
const RULES: AgreementPoint = { title: "Tutorlage's rules.", text: "Tutorlage's Terms of Service, Privacy Policy and Refund Policy apply to every lesson. This plan does not replace or change them; where it says something different, they apply." };
export const CONTACT_OPTIONS = {
  direct: 'The tutor may contact the learner directly about lessons and school work, using:',
  parent: 'The tutor contacts the learner only through the parent or guardian.',
} as const;

export function planAgreement(listRand: number, visit: boolean): AgreementPoint[] {
  if (!visit) {
    return [
      { title: 'The plan.', text: `The tutor keeps the usual times above for the learner and teaches one-hour online lessons. ${BOOKED_WHEN}` },
      payment(listRand),
      { title: 'Cancelling.', text: "Before the day of the lesson (before midnight, South African time) the full price goes back to the parent's lesson credit. On the day there is no refund, also if the learner does not come: the tutor is paid. Something serious that the parent proves to support@tutorlage.com, such as a death or a stay in hospital, is refunded in full; a death or hospital stay of the learner or booker always is. Both sides agree to give 24 hours' notice wherever they can." },
      MISSED, NO_TIE,
      { title: 'Safety.', text: "Lessons are online only. A parent or guardian must be reachable during every lesson with a learner under 18, and is strongly advised to be within sight and hearing. In Tutorlage's video room a learner under 18 takes part with sound only. The tutor has no private contact with a learner under 18 except through the parent or guardian." },
      RESULTS, RULES,
    ];
  }
  return [
    { title: 'The plan.', text: `The tutor keeps the usual times above for the learner and teaches one-hour lessons, online or in person as ticked above. ${BOOKED_WHEN} In-person lessons are normally up to 25 km each way by road; further away, lessons are online. The tutor may set a shorter limit or refuse a place. Up to 10 km each way, the tutor pays their own travel. Further away, at the parent's request, the parent also pays travel: R4.95 for each km beyond those 10, there and back, agreed before the lesson and charged once a visit (lessons that follow one another at one place on one day).` },
    payment(listRand),
    { title: 'Cancelling.', text: "Before the day of the lesson (before midnight, South African time) the full price and any travel go back to the parent's lesson credit. On the day there is no refund, whether or not the tutor has set out, also if the learner does not come: the tutor is paid and keeps any travel. Something serious that the parent proves to support@tutorlage.com, such as a death or a stay in hospital, is refunded in full; a death or hospital stay of the learner or booker always is. Both sides agree to give 24 hours' notice wherever they can." },
    MISSED, NO_TIE,
    { title: 'Safety.', text: "A parent or guardian must be reachable during every lesson with a learner under 18, and is strongly advised to be within sight and hearing. Online, a learner under 18 takes part in Tutorlage's video room with sound only. In person, the parent chooses the place, the parent or an adult they choose is there for the whole lesson, and the tutor does not transport the learner." },
    { title: 'Contact with the learner: the parent or guardian decides.', text: 'Tick one.', contact: true, after: 'Where direct contact is allowed, the parent or guardian may ask to see the messages or be added to them, and may change this choice at any time by telling the tutor. The tutor never asks the learner to keep anything secret, offers no gifts or money and does not arrange to meet outside a booked lesson.' },
    RESULTS, RULES,
  ];
}

export const PLAN_COPY = {
  choose: 'How to book',
  one: 'One lesson',
  plan: 'Monthly plan',
  intro: (name: string) => `One-hour lessons with ${name} over 4 weeks, at most one a day, all booked in one step.`,
  packages: 'Packages',
  packageRow: (n: number) => `${n} ${n === 1 ? 'lesson' : 'lessons'}`,
  custom: 'Custom package',
  customMore: (name: string) => `Choose your own number and days. ${name} says yes or no first.`,
  count: 'Number of lessons',
  weekly: 'Your weekly days and times',
  weeklyHelp: 'These fill in your 4 weeks. You can change any single lesson below.',
  slot: (i: number, of: number) => (of === 1 ? 'Your weekly day and time' : `Weekly lesson ${i} of ${of}`),
  day: 'Day of the week',
  chooseDay: 'Choose a day',
  time: 'Time (South African time)',
  chooseTime: 'Choose a time',
  closed: (dates: string[]) => `not open ${dates.slice(0, 2).map(shortDate).join(', ')}${dates.length > 2 ? ` and ${dates.length - 2} more` : ''}`,
  week: (i: number, from: string) => `Week ${i}: ${shortDate(from)} to ${shortDate(addDays(from, 6))}`,
  lesson: (n: number) => `Lesson ${n}`,
  pickLesson: 'Choose a day and time',
  missing: (n: number) => `${n} ${n === 1 ? 'lesson still needs' : 'lessons still need'} a day and time.`,
  loading: 'Loading the times…',
  noRoom: (name: string) => `${name} has no room for a plan in the next 4 weeks. Book single lessons, or come back later.`,
  notOn: (name: string) => `${name} does not offer monthly plans at the moment.`,
  timesFailed: 'We could not load the plan times. Check your connection and try again.',
  note: (name: string) => `Plan times start two days from today. Your lessons are booked when you confirm them; ${name} does not need to accept them.`,
  customNote: (name: string) => `Nothing is booked or charged until ${name} accepts and you confirm.`,
  chooseLearner: 'Add or choose the learner these lessons are for.',
  dates: 'Your lesson dates',
  total: (n: number, name: string, total: number) => `${n} ${n === 1 ? 'lesson' : 'lessons'} with ${name}: ${rand0(total)}`,
  each: (listRand: number) => `${rand0(listRand)} a lesson. No extra fee for a plan.`,
  chooseFirst: 'Choose the subject, grade, days and times to continue.',
  chooseWhere: 'Choose online or in person to continue.',
  finishWhere: (travel: boolean) => (travel ? 'Say where the lessons will be and how far it is to continue.' : 'Say where the lessons will be to continue.'),
  lessonFees: 'Lessons',
  ofThatTravel: 'Of that, travel',
  creditNote: 'You check every date before anything is booked.',
  next: 'Continue',
  ask: (name: string) => `Ask ${name}`,
  asking: 'Sending…',
  askUnknown: 'We did not hear back, so we cannot say yet whether your request was sent. Press the button again: it is sent only once.',
  asked: 'Request sent',
  askedMore: (name: string) => `${name} has up to 48 hours to answer. Nothing is booked or charged. The answer shows in your notices and on this page.`,
  heading: 'Check your plan',
  lessons: 'Lessons',
  totalLabel: 'Total',
  datesInZone: 'Your lesson dates (South African time)',
  left: 'Credit left afterwards',
  agreement: 'Monthly plan agreement',
  between: (name: string) => `Between you and ${name}, for the lessons listed above.`,
  forYourself: 'You are booking for yourself, so "the parent" below means you.',
  contactForYourself: 'This choice is made by a parent or guardian, so there is none for you to make.',
  contactForTutor: 'The parent or guardian ticks one for each plan: direct contact about lessons and school work, or contact only through the parent or guardian.',
  where: 'Where',
  online: 'Online',
  inPerson: 'In person',
  place: 'Where will the lessons be?',
  placeHint: 'Street address or name of the place',
  travel: (name: string) => `Up to 10 km each way by road the lesson price is all, and ${name} pays their own travel. Further away, at your request, you also pay travel: R4.95 for each km beyond those 10, there and back, agreed before the lesson. For now Tutorlage takes it from your lesson credit by hand. ${name} may refuse a place.`,
  travelCharged: (name: string, t: PlanTravel) => `Up to ${t.freeKm} km each way by road the lesson price is all, and ${name} pays their own travel. Further away, at your request, you also pay travel: R${t.rate.toFixed(2)} for each km beyond those ${t.freeKm}, there and back, charged once a visit from your lesson credit and paid to ${name} in full. ${name} agrees it first. ${name} teaches in person up to ${t.limitKm} km each way.`,
  km: 'Distance each way by road, in km',
  kmHint: 'For example 14',
  kmMissing: 'Type the distance as a number, for example 14 or 14.5.',
  kmFar: (name: string, limit: number) => `${name} teaches in person up to ${limit} km each way by road. Further away, choose online.`,
  noTravel: 'No travel to pay at this distance.',
  travelEach: (perVisit: number, visits: number) => `Travel: ${rand0(perVisit)} a visit, ${rand0(perVisit * visits)} for ${visits} ${visits === 1 ? 'visit' : 'visits'}.`,
  travelAgreed: (name: string, total: number, perVisit: number) => (total > 0 ? `Travel agreed by ${name}: ${rand0(total)} (${rand0(perVisit)} a visit).` : 'No travel to pay.'),
  travelAsked: (total: number, perVisit: number) => `Travel asked: ${rand0(total)} (${rand0(perVisit)} a visit).`,
  travelLabel: 'Travel',
  withTravel: 'Lessons and travel',
  travelAskNote: (name: string) => `${name} agrees the travel first. Nothing is booked or charged until ${name} accepts and you confirm.`,
  travelBack: 'Travel goes back to your credit whenever the lesson price does. A lesson you cancel on the day keeps both.',
  adultThere: 'For a learner under 18, you or an adult you choose is there for the whole lesson, and the tutor gives no transport.',
  detail: 'Number or app the tutor may use',
  accept: 'I accept the monthly plan agreement',
  tickFirst: 'Tick the box to accept the agreement.',
  changedSince: (name: string) => `The choices for ${name} have changed since you asked. Cancel this request and ask again. Nothing was booked.`,
  chooseAll: 'Make your choices in the agreement, then tick the box.',
  confirm: (n: number) => `Confirm ${n} ${n === 1 ? 'lesson' : 'lessons'}`,
  unknown: (n: number) => `We did not hear back, so we cannot say yet whether your lessons were booked. Press Confirm ${n} ${n === 1 ? 'lesson' : 'lessons'} again: you will not be charged twice.`,
  bookedMore: (name: string, n: number) => `${name} has been told. Your ${n} ${n === 1 ? 'lesson is' : 'lessons are'} in your sessions list.`,
  renewal: 'A plan does not renew by itself. We remind you in the app a week before the last lesson.',
  another: 'Book something else',
  // the family's own requests and plans with this tutor
  mine: (name: string) => `Your plans with ${name}`,
  requestTitle: (n: number, learner: string, withTravel = false) => `${withTravel ? 'Package with travel' : 'Custom package'}: ${n} ${n === 1 ? 'lesson' : 'lessons'} for ${learner}`,
  requestState: (status: PlanRequestView['status'], name: string) =>
    ({ asked: `Waiting for ${name} to answer. Nothing is booked or charged.`, accepted: `${name} accepted. Check and confirm to book. Nothing is booked yet.`, declined: `${name} cannot take it. Nothing was booked or charged.`, expired: 'It ran out. Nothing was booked or charged.' })[status],
  check: 'Check and confirm',
  cancelRequest: 'Cancel request',
  planTitle: (learner: string, subject: string) => `${learner}: ${subject}`,
  planNext: (n: number, next: string) => `${n} ${n === 1 ? 'lesson' : 'lessons'} to come. Next: ${shortDate(saParts(next).date)} at ${saParts(next).time}.`,
  planWhere: (where: PlanMode | null, place: string | null) => (where === 'in_person' ? `In person: ${place ?? ''}` : 'Online'),
  planContact: (c: ContactChoice, detail: string | null) => (c === 'direct' ? `Direct contact allowed${detail ? `, using ${detail}` : ''}.` : 'Contact only through the parent or guardian.'),
  changeContact: 'Change contact choice',
  saveContact: 'Save choice',
  keep: 'Cancel',
  saveFailed: 'We could not save that. Check your connection and try again.',
} as const;

// ---- the database calls of the lists -------------------------------------------------------------------------------------------------------------
interface DbResult { data: unknown; error: { message?: string; code?: string } | null }
export interface PlanClient { rpc(fn: string, args?: Record<string, unknown>): PromiseLike<DbResult> }

// null: nothing to show (a database without monthly plans, or no page). Throws when the question could not be asked.
export async function fetchPlanOffer(client: PlanClient, code: string): Promise<PlanOffer | null> {
  const { data, error } = await client.rpc('tutor_plan_offer', { p_code: code });
  if (error) {
    if (error.code === 'PGRST202') return null;
    throw new Error(error.message || 'Could not load the plans.');
  }
  return parsePlanOffer(data);
}
// null when it worked, otherwise the words to show.
export async function planCall(client: PlanClient, fn: 'cancel_plan_request' | 'set_plan_contact', args: Record<string, unknown>): Promise<string | null> {
  try {
    const { error } = await client.rpc(fn, args);
    return error ? (error.code && error.message ? error.message : PLAN_COPY.saveFailed) : null;
  } catch {
    return PLAN_COPY.saveFailed;
  }
}

// ---- the tutor ---------------------------------------------------------------------------------------------------------------------------------
export interface TutorWeek extends PlanWeek { booked: number; limit: number }
export interface MyPlanSettings {
  booksOnConfirm: boolean; on: boolean; weekLimits: number[]; weeks: TutorWeek[]; sizes: number[]; contactAllowed: boolean; requests: PlanRequestView[]; plans: PlanView[]; travel: PlanTravel | null;
  // The tutor's acceptance of the plan agreement: the version that applies, the one recorded at the last save, and the price the agreement names.
  agreementVersion: string; agreedVersion: string; priceRand: number;
}

export function parseMyPlanSettings(data: unknown): MyPlanSettings | null {
  const d = obj(data);
  if (d.is_tutor !== true) return null;
  const limits = Array.isArray(d.week_limits) ? d.week_limits.map(Number) : [];
  return {
    booksOnConfirm: d.books_on_confirm === true, on: d.on === true, weekLimits: limits.length === PLAN_WEEKS ? limits : [3, 3, 3, 3],
    weeks: list(d.weeks).map((w) => ({ from: isoDay(w.from), capacity: num(w.capacity), booked: num(w.booked), limit: num(w.limit) })),
    sizes: sizesOf(d.sizes), contactAllowed: d.contact_allowed === true, requests: parseRequests(d.requests), plans: parsePlans(d.plans), travel: parseTravel(d.travel),
    agreementVersion: str(d.agreement_version), agreedVersion: str(d.agreed_version), priceRand: num(d.price_rand),
  };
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

export type TutorAnswer = { settings: MyPlanSettings } | { problem: string };
async function tutorCall(client: PlanClient, fn: string, args: Record<string, unknown>): Promise<TutorAnswer> {
  try {
    const { data, error } = await client.rpc(fn, args);
    const settings = error ? null : parseMyPlanSettings(data);
    if (settings) return { settings };
    // A refusal from the database carries a code and its own plain sentence; anything else is a lost connection.
    const said = error?.code && error.message ? error.message : '';
    if (/Monthly plans need a page/.test(said)) return { problem: PLAN_SWITCH_COPY.needs };
    return { problem: said || PLAN_SWITCH_COPY.failed };
  } catch {
    return { problem: PLAN_SWITCH_COPY.failed };
  }
}
export const saveMyPlanSettings = (client: PlanClient, on: boolean, limits: number[]): Promise<TutorAnswer> => tutorCall(client, 'set_my_plan_settings', { p_on: on, p_week_limits: limits });
// null: the platform's own limit
export const saveMyTravelLimit = (client: PlanClient, km: number | null): Promise<TutorAnswer> => tutorCall(client, 'set_my_travel_limit', { p_km: km });
export const answerPlanRequest = (client: PlanClient, id: string, accept: boolean): Promise<TutorAnswer> => tutorCall(client, 'answer_plan_request', { p_request: id, p_accept: accept });

export const PLAN_SWITCH_COPY = {
  title: 'Monthly plans',
  off: 'Switched off. Switch this on to let families book 4 weeks of lessons at once from your page.',
  on: 'Switched on.',
  explain: 'A family books all its lessons in one step, at your usual price, paid from their lesson credit. You do not need to accept a package from the list; a custom package waits for your yes. If you cannot teach a booked lesson, cancel it under Sessions.',
  limits: 'Most lessons you take in each week',
  limitsHelp: 'Lessons already booked in a week count. A plan has at most one lesson a day, inside your working hours.',
  weekLabel: (i: number, from: string) => `Week ${i}, from ${shortDate(from)}`,
  weekRoom: (booked: number, room: number) => `${booked} booked, room for ${room} more`,
  offers: (sizes: number[]) => (sizes.length === 0 ? 'No room now, so families cannot book a plan. Raise a weekly maximum or add working hours.' : `Families can book ${listWords(sizes, 'or')} ${sizes.length === 1 && sizes[0] === 1 ? 'lesson' : 'lessons'}, or ask for a custom package.`),
  approved: 'You are approved for direct contact and in-person lessons. Each parent chooses for their own plan.',
  switchOn: 'Switch on monthly plans',
  save: 'Save weekly maximums',
  switchOff: 'Switch off monthly plans',
  needs: 'Monthly plans need a page where families book without asking you first: a request that waits for your answer cannot hold your times for 4 weeks. Switch your page on and accept the current Terms of Service to offer plans.',
  saved: 'Saved',
  failed: 'We could not save that. Check your connection and try again.',
  requests: 'Package requests',
  agreementRead: 'Read the monthly plan agreement',
  agreementAccept: 'Switching plans on, or saving them, accepts this agreement for every plan families book from your page.',
  agreementChanged: 'The agreement has changed since you last saved. Read it, then accept it to keep offering plans on its terms.',
  agreementAgain: 'Accept the new agreement',
  requestLine: (learner: string, subject: string, grade: string) => `${learner}: ${subject}, ${grade}`,
  requestCount: (n: number, price: number) => `${n} ${n === 1 ? 'lesson' : 'lessons'}, ${rand0(price)} from the family's lesson credit`,
  accept: 'Accept',
  decline: 'Decline',
  waitingFamily: 'You accepted. Waiting for the family to confirm: nothing is booked yet.',
  inPersonRule: 'Up to 10 km each way by road you pay your own travel. To refuse a place, decline.',
  travelRequest: (km: number, total: number, perVisit: number) => (total > 0
    ? `${km} km each way. Travel: ${rand0(total)} (${rand0(perVisit)} a visit), added to your earnings in full, visit by visit. Accepting agrees it.`
    : `${km} km each way. No travel is paid. To refuse a place, decline.`),
  travelLimit: 'Furthest in-person lesson, km each way by road',
  travelLimitHelp: (t: PlanTravel) => `Up to ${t.freeKm} km you pay your own travel. Further, the family pays R${t.rate.toFixed(2)} a km beyond those ${t.freeKm}, there and back. At most ${t.maxKm} km.`,
  travelLimitSave: 'Save distance',
  plans: 'Your monthly plans',
} as const;
