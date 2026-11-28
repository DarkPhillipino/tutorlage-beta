// Checks on monthly plans, version 1 (PM line 91, 28 Nov 2026). Run: npx tsx scripts/dev/monthly-plan-test.ts
// The pure half (src/lib/monthlyPlan.ts): the dates of a weekly day and time, which times can be chosen, the prices with a code, the refusal words, the agreement,
// and the words customers read. The database half is supabase/tests/monthly_plans.sql; the screens in a browser are tests/browser/monthly-plan.spec.ts.
import { readFileSync } from 'node:fs';
import {
  PLAN_AGREEMENT_VERSION, PLAN_COPY, PLAN_DAYS_AHEAD, PLAN_SWITCH_COPY, discountedLessons, emptySlots, fetchMyPlanSettings, parseMyPlanSettings, parsePlanBooked,
  planAgreement, planLessons, planPromoLine, planRefusalWords, planShortfallSentence, planTotal, planWeekdays, saveMyPlanSizes, slotDates, slotTimes, weekdayOf,
} from '../../src/lib/monthlyPlan';
import { parsePlanSizes, parsePublicPage, sizesInWords, PUBLIC_PAGE_COPY } from '../../src/lib/publicTutorPage';
import type { DayTimes } from '../../src/lib/tutorBooking';

let failed = 0;
const check = (label: string, ok: boolean, detail = '') => {
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${label}${ok ? '' : ` ${detail}`}`);
  if (!ok) failed += 1;
};
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');

async function main() {
  // Saturday 28 November 2026, 15:00 in South Africa.
  const now = new Date('2026-11-28T13:00:00Z');
  check('the weekdays', weekdayOf('2026-11-28') === 6 && weekdayOf('2026-11-29') === 0);
  check("today's weekday starts next week, four weeks running", slotDates(6, '09:00', now).join() === '2026-12-05,2026-12-12,2026-12-19,2026-12-26');
  check('tomorrow under 24 hours away starts the week after', slotDates(0, '14:30', now)[0] === '2026-12-06');
  check('tomorrow exactly 24 hours away or later starts tomorrow', slotDates(0, '15:00', now)[0] === '2026-11-29' && slotDates(0, '18:00', now)[0] === '2026-11-29');
  check('every first date is within 8 days', [0, 1, 2, 3, 4, 5, 6].every((w) => ['00:00', '12:00', '23:30'].every((t) => {
    const first = slotDates(w, t, now)[0];
    return first >= '2026-11-29' && first <= '2026-12-06';
  })));
  check('just after midnight the South African date is used', slotDates(1, '10:00', new Date('2026-11-29T22:30:00Z'))[0] === '2026-12-07');
  check('the year turns', slotDates(2, '10:00', new Date('2026-12-26T10:00:00Z')).join() === '2026-12-29,2027-01-05,2027-01-12,2027-01-19');

  // Open: Mondays 16:00 and 17:00 for five weeks, except 17:00 on 14 Dec; Wednesdays 10:00 for five weeks.
  const days: DayTimes[] = [];
  for (const [i, monday] of ['2026-11-30', '2026-12-07', '2026-12-14', '2026-12-21', '2026-12-28'].entries()) {
    days.push({ date: monday, times: i === 2 ? ['16:00'] : ['16:00', '17:00'] });
  }
  for (const wednesday of ['2026-12-02', '2026-12-09', '2026-12-16', '2026-12-23', '2026-12-30']) days.push({ date: wednesday, times: ['10:00'] });
  days.push({ date: '2026-12-04', times: ['11:00'] }); // one Friday only
  const monday = slotTimes(days, 1, now);
  check('a time open all four weeks can be chosen; one with a taken week says which date', monday.length === 2 && monday[0].time === '16:00' && monday[0].closed.length === 0 && monday[1].closed.join() === '2026-12-14', JSON.stringify(monday));
  check('only weekdays with a time open all four weeks are offered, Monday first', planWeekdays(days, now).join() === '1,3');
  check('one slot a week for 4, two for 8, three for 12', [4, 8, 12].map((n) => emptySlots(n).length).join() === '1,2,3');

  const four = planLessons([{ weekday: 1, time: '16:00' }], 4, days, now, 280, null)!;
  check('four lessons, in order, South African time', four.map((l) => l.iso).join() === '2026-11-30T14:00:00.000Z,2026-12-07T14:00:00.000Z,2026-12-14T14:00:00.000Z,2026-12-21T14:00:00.000Z' && planTotal(four) === 1120);
  const quote = { percent: 15, listRand: 280, discountRand: 42, payRand: 238, lessonNumber: 1, lessons: 3 };
  const eight = planLessons([{ weekday: 3, time: '10:00' }, { weekday: 1, time: '16:00' }], 8, days, now, 280, quote)!;
  check('eight lessons from two days, sorted together', eight.map((l) => l.date).join() === '2026-11-30,2026-12-02,2026-12-07,2026-12-09,2026-12-14,2026-12-16,2026-12-21,2026-12-23');
  check('a code covers the first three lessons of the plan', eight.map((l) => l.price).join() === '238,238,238,280,280,280,280,280' && planTotal(eight) === 2114);
  check('with one use left, only the first lesson', planLessons([{ weekday: 1, time: '16:00' }], 4, days, now, 280, { ...quote, lessonNumber: 3 })!.map((l) => l.price).join() === '238,280,280,280');
  check('no dates until every slot is chosen, open all weeks and on its own day',
    planLessons([{ weekday: 1, time: '' }], 4, days, now, 280, null) === null
    && planLessons([{ weekday: 1, time: '17:00' }], 4, days, now, 280, null) === null
    && planLessons([{ weekday: 1, time: '16:00' }], 8, days, now, 280, null) === null
    && planLessons([{ weekday: 1, time: '16:00' }, { weekday: 1, time: '16:00' }], 8, days, now, 280, null) === null
    && planLessons([{ weekday: 5, time: '11:00' }], 4, days, now, 280, null) === null);
  check('how many lessons a code still covers', discountedLessons(null) === 0 && discountedLessons(quote) === 3 && discountedLessons({ ...quote, lessonNumber: 3 }) === 1);
  check('the code line', planPromoLine(quote, 8) === '15% code applied to your first 3 lessons: R238 each' && planPromoLine({ ...quote, lessonNumber: 3 }, 8) === '15% code applied to your first lesson: R238' && planPromoLine(null, 8) === null);
  check('the shortfall sentence is the database\'s', planShortfallSentence(4, 1120, 100) === 'Your credit has R100. These 4 lessons cost R1120. Add R1020 or more.' && read('supabase/migrations/20261128190000_monthly_plans.sql').includes("'Your credit has R%. These % lessons cost R%. Add R% or more.'"));
  check('the times are asked far enough ahead', PLAN_DAYS_AHEAD === 42);

  check('an answer is a booking only with every lesson', parsePlanBooked({ booked: true, paid_rand: 1120, available_rand: 5, lessons: [1, 2, 3, 4] }, 4)!.paidRand === 1120
    && parsePlanBooked({ booked: true, lessons: [1, 2, 3] }, 4) === null && parsePlanBooked(null, 4) === null && parsePlanBooked({ booked: false, lessons: [1, 2, 3, 4] }, 4) === null);

  const clash = planRefusalWords({ code: 'P0001', message: "Monday 14 December, 16:00: This tutor isn't available at that time. Choose another time, or send the request to any available tutor.", details: 'lesson_plan_date:2026-12-14 16:00' }, 'Tessa');
  check('a clash names the date and offers no other tutor', clash === "Monday 14 December 2026 at 16:00: Tessa isn't available at that time. Choose another time.", clash);
  check('another refusal is passed on', planRefusalWords({ code: 'P0001', message: 'The price has changed. Reload this page and check it before you confirm.' }, 'Tessa') === 'The price has changed. Reload this page and check it before you confirm.');

  const agreement = planAgreement(280);
  const manual = read('supabase/migrations/20261128190000_monthly_plans.sql');
  check('eight points, with the tutor\'s price', agreement.length === 8 && agreement[1].text.includes('(R280 an hour on the date of this plan, less any code discount)') && planAgreement(150)[1].text.includes('R150 an hour'));
  check('the app and the database hold the same agreement version', manual.includes(`'current_plan_agreement_version', '"${PLAN_AGREEMENT_VERSION}"'::jsonb`));
  const customer = [
    ...Object.entries(PLAN_COPY).filter(([k]) => k !== 'closed').map(([, v]) => (typeof v === 'function' ? String((v as (...x: unknown[]) => string)('Tessa', 3)) : v)),
    PLAN_COPY.closed(['2026-12-14', '2026-12-21', '2026-12-28']),
    ...Object.values(PLAN_SWITCH_COPY).map((v) => (typeof v === 'function' ? String((v as (x: unknown) => string)([4])) : v)),
    ...agreement.map((p) => `${p.title} ${p.text}`), PUBLIC_PAGE_COPY.plans('Tessa', [4, 8]),
  ].join(' | ');
  check('no word a customer must never read', !/\b(free|instant|wallet|vetted|certified|background-checked)\b/i.test(customer), customer.match(/.{30}\b(free|instant|wallet|vetted|certified|background-checked)\b.{30}/i)?.[0]);

  check('sizes: only 4, 8 and 12, in order', parsePlanSizes([12, 5, 4, 4]).join() === '4,12' && parsePlanSizes(null).length === 0 && sizesInWords([4]) === '4' && sizesInWords([4, 8]) === '4 or 8' && sizesInWords([4, 8, 12]) === '4, 8 or 12');
  const base = { code: 'TESSA', first_name: 'Tessa', price: 280, plan_sizes: [4, 8] };
  check('a page offers plans only where it books on confirm; a database without plans offers none', parsePublicPage({ ...base, books_on_confirm: true })!.planSizes.join() === '4,8'
    && parsePublicPage({ ...base, books_on_confirm: false })!.planSizes.length === 0 && parsePublicPage({ ...base, books_on_confirm: true, plan_sizes: undefined })!.planSizes.length === 0);

  check("the tutor's settings", parseMyPlanSettings({ is_tutor: true, page_on: true, books_on_confirm: true, sizes: [8] })!.sizes.join() === '8' && parseMyPlanSettings({ is_tutor: false }) === null);
  check('a database without monthly plans shows the tutor nothing', (await fetchMyPlanSettings({ rpc: async () => ({ data: null, error: { message: 'function does not exist' } }) })) === null);
  const refused = await saveMyPlanSizes({ rpc: async () => ({ data: null, error: { message: 'Monthly plans need a page where families book without asking you first. Switch…' } }) }, [4]);
  const down = await saveMyPlanSizes({ rpc: async () => { throw new Error('offline'); } }, [4]);
  check('saving: the reason, or try again', 'problem' in refused && refused.problem === PLAN_SWITCH_COPY.needs && 'problem' in down && down.problem === PLAN_SWITCH_COPY.failed);

  console.log(failed === 0 ? '\nALL PASS' : `\n${failed} FAILED`);
  process.exit(failed === 0 ? 0 : 1);
}
void main();
