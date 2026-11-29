// Checks on monthly plans, version 1 (PM lines 91 to 96, 28 Nov 2026). Run: npx tsx scripts/dev/monthly-plan-test.ts
// The pure half (src/lib/monthlyPlan.ts): how the lessons spread over the weeks, which days and times can be chosen, the prices with a code, the refusal words,
// the choices, the agreement and the words customers read. The database half is supabase/tests/monthly_plans.sql; the screens in a browser are
// tests/browser/monthly-plan.spec.ts.
import { readFileSync } from 'node:fs';
import {
  AGREEMENT_VERSIONS, BOOKED_WHEN, CONTACT_OPTIONS, NO_CHOICES, PLAN_COPY, PLAN_DAYS_AHEAD, PLAN_SWITCH_COPY, allocate, answerPlanRequest, buildPicks, choicesPayload,
  choicesReady, discountedLessons, emptySlots, fetchMyPlanSettings, fetchPlanOffer, lessonsAt, listWords, parseMyPlanSettings, parsePlanBooked, parsePlanOffer,
  planAgreement, planCall, planLessons, planPromoLine, planRefusalWords, planShortfallSentence, planTotal, planWeekdays, saParts, saveMyPlanSettings, slotTimes,
  spreadInWords, totalFor, weekOptions, weekdayOf, type PlanWeek,
} from '../../src/lib/monthlyPlan';
import { parsePublicPage, PUBLIC_PAGE_COPY } from '../../src/lib/publicTutorPage';
import { notificationTarget } from '../../src/lib/notificationTarget';
import type { DayTimes } from '../../src/lib/tutorBooking';

let failed = 0;
const check = (label: string, ok: boolean, detail = '') => {
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${label}${ok ? '' : ` ${detail}`}`);
  if (!ok) failed += 1;
};
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');
const weeksOf = (caps: number[]): PlanWeek[] => ['2026-11-30', '2026-12-07', '2026-12-14', '2026-12-21'].map((from, i) => ({ from, capacity: caps[i] }));

async function main() {
  // room 3, 3, 2, 2: ten lessons
  check('the weekdays', weekdayOf('2026-11-30') === 1 && weekdayOf('2026-12-06') === 0);
  check("the CEO's example: room 3, 3, 2, 2 gives ten lessons as 3, 3, 2, 2", allocate(10, weeksOf([3, 3, 2, 2]))!.join() === '3,3,2,2');
  check('four and eight spread evenly', allocate(4, weeksOf([3, 3, 2, 2]))!.join() === '1,1,1,1' && allocate(8, weeksOf([3, 3, 2, 2]))!.join() === '2,2,2,2');
  check('a week with no room is passed over', allocate(4, weeksOf([3, 3, 0, 3]))!.join() === '2,1,0,1' && allocate(5, weeksOf([1, 4, 0, 0]))!.join() === '1,4,0,0');
  check('nothing above the room', allocate(11, weeksOf([3, 3, 2, 2])) === null && allocate(1, weeksOf([0, 0, 0, 0])) === null);
  check('the spread in words', spreadInWords([2, 2, 2, 2]) === '2 a week' && spreadInWords([3, 3, 2, 2]) === '3, 3, 2 and 2 in the four weeks' && listWords([4, 8, 10], 'or') === '4, 8 or 10');

  // Open: Mondays 16:00 and 17:00 and Wednesdays 10:00 in four weeks, except Monday 17:00 on 14 Dec; one Friday only.
  const days: DayTimes[] = [];
  for (const [i, monday] of ['2026-11-30', '2026-12-07', '2026-12-14', '2026-12-21'].entries()) days.push({ date: monday, times: i === 2 ? ['16:00'] : ['16:00', '17:00'] });
  for (const wednesday of ['2026-12-02', '2026-12-09', '2026-12-16', '2026-12-23']) days.push({ date: wednesday, times: ['10:00'] });
  days.push({ date: '2026-12-04', times: ['11:00'] }, { date: '2026-12-28', times: ['16:00'] });
  days.sort((x, y) => x.date.localeCompare(y.date));
  const weeks = weeksOf([7, 7, 7, 7]);
  check('the weekdays with an open time in the plan, Monday first (a date after the four weeks is left out)', planWeekdays(days, weeks).join() === '1,3,5');
  const monday = slotTimes(days, weeks, 1);
  check('a weekly time says which of its dates is not open', monday.length === 2 && monday[0].closed.length === 0 && monday[1].closed.join() === '2026-12-14', JSON.stringify(monday));
  check('one weekly slot per lesson of the fullest week', emptySlots(3).length === 3);

  const one = [{ weekday: 1, time: '17:00' }];
  const picks = buildPicks([1, 1, 1, 1], weeks, one, {}, days);
  check('the weekly day fills the weeks; the taken one waits for a choice', picks.map((p) => p.key).join('|') === '2026-11-30 17:00|2026-12-07 17:00||2026-12-21 17:00', JSON.stringify(picks));
  check('no lessons until every one has a time', planLessons(picks, 280, null) === null);
  const fixed = buildPicks([1, 1, 1, 1], weeks, one, { '2-0': '2026-12-16 10:00' }, days);
  check('one lesson changed by hand', planLessons(fixed, 280, null)!.map((l) => l.date).join() === '2026-11-30,2026-12-07,2026-12-16,2026-12-21');
  check('a hand choice from another week or a closed time is not kept', buildPicks([1], weeks, one, { '0-0': '2026-12-07 17:00' }, days)[0].key === null && buildPicks([1], weeks, [], { '0-0': '2026-11-30 03:00' }, days)[0].key === null);
  const two = buildPicks([2, 0, 0, 0], weeks, [{ weekday: 1, time: '16:00' }, { weekday: 3, time: '10:00' }], { '0-1': '2026-11-30 17:00' }, days);
  check('one lesson a day: a hand choice keeps its date and the weekly day gives way', two.map((p) => p.key ?? '-').join('|') === '-|2026-11-30 17:00', JSON.stringify(two));
  const options = weekOptions(days, weeks[0], two, '0-0');
  check('a lesson offers its own week, with days already used greyed', options.map((x) => `${x.date} ${x.time} ${x.taken}`).join('|') === '2026-11-30 16:00 true|2026-11-30 17:00 true|2026-12-02 10:00 false|2026-12-04 11:00 false', JSON.stringify(options));

  const quote = { percent: 15, listRand: 280, discountRand: 42, payRand: 238, lessonNumber: 1, lessons: 3 };
  const four = planLessons(fixed, 280, quote)!;
  check('prices: a code covers the first three lessons in date order', four.map((l) => l.price).join() === '238,238,238,280' && planTotal(four) === 994 && four[0].iso === '2026-11-30T15:00:00.000Z');
  check('the total of a package before its dates', totalFor(8, 280, quote) === 2114 && totalFor(2, 280, quote) === 476 && totalFor(4, 280, null) === 1120 && discountedLessons({ ...quote, lessonNumber: 3 }) === 1);
  check("an accepted package's dates are priced as of now, in order", lessonsAt(['2026-12-02T08:00:00+00:00', '2026-11-30T15:00:00Z'], 280, quote).map((l) => `${l.date} ${l.time} ${l.price}`).join('|') === '2026-11-30 17:00 238|2026-12-02 10:00 238' && saParts('2026-12-01T22:30:00Z').date === '2026-12-02');
  check('the code line', planPromoLine(quote, 8) === '15% code applied to your first 3 lessons: R238 each' && planPromoLine({ ...quote, lessonNumber: 3 }, 8) === '15% code applied to your first lesson: R238' && planPromoLine(null, 8) === null);
  const sql = read('supabase/migrations/20261128190000_monthly_plans.sql');
  check("the shortfall sentence is the database's", planShortfallSentence(4, 1120, 100) === 'Your credit has R100. These 4 lessons cost R1120. Add R1020 or more.' && sql.includes("'Your credit has R%. These % lessons cost R%. Add R% or more.'"));
  check('the times are asked far enough ahead', PLAN_DAYS_AHEAD === 42);
  check('an answer is a booking only with every lesson', parsePlanBooked({ booked: true, paid_rand: 1120, lessons: [1, 2, 3, 4] }, 4)!.paidRand === 1120
    && parsePlanBooked({ booked: true, lessons: [1, 2, 3] }, 4) === null && parsePlanBooked(null, 4) === null && parsePlanBooked({ booked: false, lessons: [1, 2, 3, 4] }, 4) === null);
  const clash = planRefusalWords({ code: 'P0001', message: "Monday 14 December, 16:00: This tutor isn't available at that time. Choose another time, or send the request to any available tutor.", details: 'lesson_plan_date:2026-12-14 16:00' }, 'Tessa');
  check('a clash names the date and offers no other tutor', clash === "Monday 14 December 2026 at 16:00: Tessa isn't available at that time. Choose another time.", clash);

  // where and contact
  const visit = { mode: 'in_person' as const, place: ' Test Library ', contact: 'direct' as const, detail: ' WhatsApp 082 000 0000 ', km: '' };
  check('nothing is pre-ticked', NO_CHOICES.mode === null && NO_CHOICES.contact === null);
  check('a tutor not approved: nothing to choose, nothing sent', choicesReady(NO_CHOICES, false, true) && JSON.stringify(choicesPayload(visit, false, true)) === '{}');
  check('an approved tutor: where, and for a parent the contact', !choicesReady(NO_CHOICES, true, true) && !choicesReady({ ...NO_CHOICES, mode: 'online' }, true, true)
    && choicesReady({ ...NO_CHOICES, mode: 'online' }, true, false) && !choicesReady({ ...visit, place: ' ' }, true, true) && !choicesReady({ ...visit, detail: '' }, true, true) && choicesReady(visit, true, true));
  check('what is sent', JSON.stringify(choicesPayload(visit, true, true)) === '{"mode":"in_person","place":"Test Library","contact":"direct","contact_detail":"WhatsApp 082 000 0000"}'
    && JSON.stringify(choicesPayload({ ...visit, mode: 'online', contact: 'parent' }, true, true)) === '{"mode":"online","contact":"parent"}'
    && JSON.stringify(choicesPayload(visit, true, false)) === '{"mode":"in_person","place":"Test Library"}');

  // the agreement (compared sentence by sentence with the approved page 2 outside the repository; see the report)
  const nine = planAgreement(280, true);
  const eight = planAgreement(280, false);
  check('nine points for an approved tutor, eight online-only for any other', nine.length === 9 && eight.length === 8 && !eight.some((p) => p.contact) && nine[6].contact === true);
  check("with the tutor's price", nine[1].text.includes('(R280 an hour on the date of this plan, less any code discount)') && planAgreement(150, false)[1].text.includes('R150 an hour'));
  check('the one change for the app: booked when confirmed', nine[0].text.includes(BOOKED_WHEN) && !nine[0].text.includes('intends to book'));
  check('the contact choices', CONTACT_OPTIONS.direct.startsWith('The tutor may contact the learner directly') && CONTACT_OPTIONS.parent === 'The tutor contacts the learner only through the parent or guardian.');
  check('online only wording for others', eight[0].text.includes('one-hour online lessons') && eight[5].text.startsWith('Lessons are online only.') && eight[5].text.includes('no private contact') && !JSON.stringify(eight).includes('R4.95'));
  check('the app and the database hold the same agreement versions', sql.includes(`'current_plan_agreement_version', '"${AGREEMENT_VERSIONS.online}"'::jsonb`) && sql.includes(`'current_plan_agreement_version_visit', '"${AGREEMENT_VERSIONS.visit}"'::jsonb`));

  const words = (o: object) => Object.entries(o).map(([k, v]) => {
    if (typeof v !== 'function') return v;
    if (k === 'closed') return (v as (d: string[]) => string)(['2026-12-14', '2026-12-21', '2026-12-28']);
    if (k === 'offers') return (v as (s: number[]) => string)([4]);
    if (k === 'requestState') return ['asked', 'accepted', 'declined', 'expired'].map((s) => (v as (a: string, b: string) => string)(s, 'Tessa')).join(' ');
    if (k === 'planNext') return (v as (n: number, d: string) => string)(2, '2026-12-01T14:00:00Z');
    if (k === 'week' || k === 'weekLabel') return (v as (n: number, d: string) => string)(1, '2026-11-30');
    const travel = { rate: 4.95, freeKm: 10, maxKm: 25, limitKm: 25, tutorMaxKm: null };
    if (k === 'travelCharged') return (v as (n: string, t: unknown) => string)('Tessa', travel);
    if (k === 'travelLimitHelp') return (v as (t: unknown) => string)(travel);
    return String((v as (...x: unknown[]) => unknown)('Tessa', 3, 5));
  });
  const customer = [...words(PLAN_COPY), ...words(PLAN_SWITCH_COPY), ...nine.map((p) => `${p.title} ${p.text} ${p.after ?? ''}`), ...eight.map((p) => `${p.title} ${p.text}`), PUBLIC_PAGE_COPY.plans('Tessa')].join(' | ');
  check('no word a customer must never read', !/\b(free|instant|wallet|vetted|certified|background-checked)\b/i.test(customer.replace(/free times/g, 'open times')), customer.match(/.{30}\b(free|instant|wallet|vetted|certified|background-checked)\b.{30}/i)?.[0]);

  const base = { code: 'TESSA', first_name: 'Tessa', price: 280, plans: true };
  check('a page offers plans only where it books on confirm; a database without plans offers none', parsePublicPage({ ...base, books_on_confirm: true })!.plans && !parsePublicPage({ ...base, books_on_confirm: false })!.plans && !parsePublicPage({ ...base, books_on_confirm: true, plans: undefined })!.plans);
  const offer = parsePlanOffer({ on: true, from: '2026-11-30', weeks: weeksOf([3, 3, 2, 2]), capacity: 10, sizes: [4, 8, 10], contact_allowed: false, agreement_version: '2026-11-28-online',
    requests: [{ id: 'r1', status: 'accepted', student_id: 'c', starts: ['2026-12-01T14:00:00Z'], enrollment_id: 'e', from: '2026-11-30' }, { id: 'r2', status: 'odd' }], plans: [{ id: 'p1', learner: 'Cy', contact: 'direct', contact_detail: 'x' }, {}] });
  check("the family's offer", !!offer && offer.sizes.join() === '4,8,10' && offer.requests.length === 1 && offer.requests[0].enrollmentId === 'e' && offer.plans.length === 1);
  check('switched off: no sizes whatever is sent', parsePlanOffer({ on: false, from: '2026-11-30', weeks: [], capacity: 10, sizes: [4] })!.sizes.length === 0 && parsePlanOffer(null) === null);
  check('a database without monthly plans: no offer', (await fetchPlanOffer({ rpc: async () => ({ data: null, error: { code: 'PGRST202', message: 'not found' } }) }, 'X')) === null);
  let threw = false;
  await fetchPlanOffer({ rpc: async () => ({ data: null, error: { message: 'down' } }) }, 'X').catch(() => { threw = true; });
  check('a failed question is an error to retry', threw);
  check("a refusal's own words, or try again", (await planCall({ rpc: async () => ({ data: null, error: { code: 'P0001', message: 'Direct contact is not offered with this tutor now.' } }) }, 'set_plan_contact', {})) === 'Direct contact is not offered with this tutor now.'
    && (await planCall({ rpc: async () => { throw new Error('offline'); } }, 'cancel_plan_request', {})) === PLAN_COPY.saveFailed);

  const mine = { is_tutor: true, books_on_confirm: true, on: true, week_limits: [3, 3, 2, 2], weeks: weeksOf([3, 3, 2, 2]).map((w) => ({ ...w, booked: 0, limit: w.capacity })), sizes: [4, 8, 10] };
  check("the tutor's settings", parseMyPlanSettings(mine)!.weekLimits.join() === '3,3,2,2' && parseMyPlanSettings({ is_tutor: false }) === null);
  check('a database without monthly plans shows the tutor nothing', (await fetchMyPlanSettings({ rpc: async () => ({ data: null, error: { message: 'function does not exist' } }) })) === null);
  const refused = await saveMyPlanSettings({ rpc: async () => ({ data: null, error: { code: 'P0001', message: 'Monthly plans need a page where families book without asking you first. Switch…' } }) }, true, [3, 3, 3, 3]);
  const down = await saveMyPlanSettings({ rpc: async () => { throw new Error('offline'); } }, true, [3, 3, 3, 3]);
  const no = await answerPlanRequest({ rpc: async () => ({ data: null, error: { code: 'P0001', message: 'You cannot accept: Tue 1 Dec 16:00 is no longer open. Decline, so the family can choose again.' } }) }, 'r', true);
  check('saving: the reason, or try again', 'problem' in refused && refused.problem === PLAN_SWITCH_COPY.needs && 'problem' in down && down.problem === PLAN_SWITCH_COPY.failed && 'problem' in no && no.problem.startsWith('You cannot accept'));
  check('a request notice opens the Teach screen', notificationTarget('plan_request') === 'teach' && notificationTarget('plan_request_answered') === 'sessions' && notificationTarget('lesson_plan_renewal') === 'sessions');

  console.log(failed === 0 ? '\nALL PASS' : `\n${failed} FAILED`);
  process.exit(failed === 0 ? 0 : 1);
}
void main();
