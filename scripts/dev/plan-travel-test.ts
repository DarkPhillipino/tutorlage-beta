// Travel charging in monthly plans (PM lines 95 and 98): the app's side. The database rule and the money are proved by supabase/tests/plan_travel.sql.
// Run: npx tsx scripts/dev/plan-travel-test.ts
import { readFileSync } from 'node:fs';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import {
  NO_CHOICES, PLAN_COPY, PLAN_SWITCH_COPY, choicesPayload, choicesReady, kmProblem, parseMyPlanSettings, parsePlanBooked, parsePlanOffer, parseTravel, readKm,
  saveMyTravelLimit, travelPerVisit, whereReady, type PlanTravel,
} from '../../src/lib/monthlyPlan';
import { ledgerLineText } from '../../src/lib/wallet';
import { PlanWhere } from '../../src/components/PlanAgreement';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');
const t: PlanTravel = { rate: 4.95, freeKm: 10, maxKm: 25, limitKm: 20, tutorMaxKm: 20 };

async function main() {
  check('a distance: whole or one decimal, a comma too; anything else is not one', readKm(' 14 ') === 14 && readKm('14,5') === 14.5 && readKm('14.5') === 14.5 && [' ', '14 km', '14.25', '-3', '1234', 'x'].every((s) => readKm(s) === null));
  check('missing or too far is said', kmProblem('', t) === 'missing' && kmProblem('20', t) === null && kmProblem('20.1', t) === 'far');
  const got = ['0', '10', '10.5', '11', '14', '15', '19.5', '25'].map((k) => travelPerVisit(k, t)).join(' ');
  check('a visit costs what the database charges (10 free; 10.5 R5, 14 R40, 15 R50, 25 R149)', got === '0 0 5 10 40 50 94 149' && travelPerVisit('30', null) === 0, got);
  // every distance up to the platform limit, against the database's own sum (round of (km - free) * 2 * rate, half away from zero, in exact decimals)
  let off = '';
  for (let tenths = 0; tenths <= 250; tenths++) {
    const exact = Math.max(tenths - 100, 0) * 2 * 495; // in thousandths of a rand, whole numbers
    const db = Math.floor((exact + 500) / 1000);
    if (travelPerVisit((tenths / 10).toFixed(1), t) !== db) off += `${tenths / 10} `;
  }
  check('for every tenth of a km up to 25', off === '', off);
  const there = { ...NO_CHOICES, mode: 'in_person' as const, place: 'Test Library', contact: 'parent' as const, km: '14,5' };
  check('in person needs the place and a distance inside the limit; online does not', whereReady(there, t) && !whereReady({ ...there, km: '' }, t) && !whereReady({ ...there, km: '22' }, t)
    && whereReady({ ...NO_CHOICES, mode: 'online' }, t) && whereReady({ ...there, km: '' }) && !choicesReady({ ...there, km: '' }, true, true, t) && choicesReady(there, true, true, t));
  check('the distance is sent only in person and only while travel is charged', choicesPayload(there, true, true, t).distance_km === '14.5' && !('distance_km' in choicesPayload(there, true, true, null)) && !('distance_km' in choicesPayload({ ...there, mode: 'online' }, true, true, t)));
  const raw = { rate: 4.95, free_km: '10', max_km: 25, limit_km: 20, tutor_max_km: 20 };
  check('the terms are read; none, or no rate, is "no travel"', JSON.stringify(parseTravel(raw)) === JSON.stringify(t) && parseTravel(null) === null && parseTravel({ ...raw, rate: 0 }) === null && parseTravel({ ...raw, tutor_max_km: null })!.tutorMaxKm === null);
  const weeks = [0, 1, 2, 3].map((i) => ({ from: `2026-12-${String(1 + 7 * i).padStart(2, '0')}`, capacity: 3 }));
  const request = { id: 'r', status: 'accepted', starts: [], distance_km: '14.0', travel_per_visit: 40, travel_rand: 160, mode: 'in_person', place: 'X' };
  const offer = parsePlanOffer({ on: true, from: '2026-12-01', weeks, capacity: 12, sizes: [4], travel: raw, requests: [request] })!;
  const mine = parseMyPlanSettings({ is_tutor: true, travel: raw, requests: [request], weeks: [] })!;
  check("offer, requests and the tutor's settings carry the travel; older databases none", offer.travel!.limitKm === 20 && offer.requests[0].travelRand === 160 && offer.requests[0].distanceKm === 14 && mine.travel!.rate === 4.95 && parsePlanOffer({ on: false, from: '2026-12-01', weeks: [] })!.travel === null);
  check('a booking says its travel', parsePlanBooked({ booked: true, paid_rand: 1120, travel_rand: 160, lessons: [1, 2, 3, 4] }, 4)!.travelRand === 160 && parsePlanBooked({ booked: true, paid_rand: 1120, lessons: [1] }, 1)!.travelRand === 0);
  check('the credit history names travel', ledgerLineText({ kind: 'charge', note: 'Travel for a visit' }, null, false) === 'Travel for a visit' && ledgerLineText({ kind: 'session_credit', note: 'Travel for a visit' }, null, true) === 'Travel for a visit'
    && ledgerLineText({ kind: 'refund', note: 'Travel returned' }, null, false) === 'Travel back: the visit did not happen' && ledgerLineText({ kind: 'refund_reversal', note: 'Travel taken back: the visit did not happen' }, null, true) === 'Travel taken back: the visit did not happen'
    && ledgerLineText({ kind: 'refund', note: 'Session cancelled' }, null, false) === 'Refund: session cancelled');
  const calls: unknown[] = [];
  await saveMyTravelLimit({ rpc: async (fn, args) => { calls.push([fn, args]); return { data: { is_tutor: true, weeks: [] }, error: null }; } }, 15);
  check("the tutor's limit is saved by its own call", JSON.stringify(calls) === '[["set_my_travel_limit",{"p_km":15}]]');
  const html = (km: string, travel: PlanTravel | null) => renderToStaticMarkup(React.createElement(PlanWhere, { name: 'Tessa', choices: { ...there, km }, onChange: () => undefined, travel }));
  check('the screen asks the distance and says what a visit costs', /id="planKm"/.test(html('14', t)) && /Travel: R40 a visit\./.test(html('14', t)) && /No travel to pay/.test(html('8', t)) && /teaches in person up to 20 km each way by road\. Further away/.test(html('22', t)) && /Type the distance as a number/.test(html('abc', t)));
  check('while travel is not charged, no distance is asked', !/id="planKm"/.test(html('14', null)) && /by hand/.test(html('14', null)) && !/by hand/.test(html('14', t)));
  check('the tutor reads what accepting agrees', PLAN_SWITCH_COPY.travelRequest(14, 160, 40).includes('Travel: R160 (R40 a visit)') && PLAN_SWITCH_COPY.travelRequest(8, 0, 0).includes('No travel is paid') && PLAN_COPY.travelAgreed('Tessa', 0, 40) === 'No travel to pay.');
  const sql = read('supabase/migrations/20261201120000_plan_travel.sql');
  check("the app's calls exist in the database change", /function public\.request_visit_plan\(p_student uuid, p_enrollment uuid, p_tutor uuid, p_level text, p_from date, p_starts timestamptz\[\], p_price integer,\s*\n\s*p_reference text, p_place text, p_distance_km numeric\)/.test(sql)
    && /function public\.set_my_travel_limit\(p_km integer\)/.test(sql) && /'travel_rate_rand_per_km', '4\.95'/.test(sql));

  if (failed > 0) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('ALL PASS');
}
void main();
