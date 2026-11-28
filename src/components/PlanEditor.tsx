import React from 'react';
import {
  PLAN_COPY as WORDS, WEEKDAY_NAMES, allocate, planWeekdays, shortDate, slotTimes, spreadInWords, totalFor, weekOptions,
  type LessonPick, type PlanSlot, type PlanWeek,
} from '../lib/monthlyPlan';
import type { DayTimes } from '../lib/tutorBooking';
import type { PromoQuote } from '../lib/promoCode';
import { rand0 } from '../lib/wallet';
import { LINK_INPUT, LINK_LABEL } from './LinkShell';

export type PlanPackage = number | 'custom';

const row = (on: boolean) =>
  `w-full flex items-center justify-between gap-3 text-left px-4 py-3 rounded-xl border cursor-pointer ${on ? 'bg-[#0F172A] border-[#0F172A] text-white' : 'bg-white border-slate-300 text-[#0F172A] hover:border-[#0F172A]'}`;

// THE PACKAGES, one row each: 4, 8 and 12 where the tutor has room, a package of exactly the room, and last "Custom package".
export const PackageList: React.FC<{
  name: string; sizes: number[]; weeks: PlanWeek[]; chosen: PlanPackage | null; listRand: number; quote: PromoQuote | null; onChoose: (p: PlanPackage) => void;
}> = ({ name, sizes, weeks, chosen, listRand, quote, onChoose }) => (
  <fieldset className="space-y-2" data-plan-packages>
    <legend className={LINK_LABEL}>{WORDS.packages}</legend>
    {sizes.map((n) => (
      <button key={n} type="button" aria-pressed={chosen === n} onClick={() => onChoose(n)} className={row(chosen === n)} data-plan-package={n}>
        <span>
          <span className="block text-sm font-extrabold">{WORDS.packageRow(n)}</span>
          <span className={`block text-xs font-semibold ${chosen === n ? 'text-slate-200' : 'text-slate-600'}`}>{spreadInWords(allocate(n, weeks) ?? [])}</span>
        </span>
        <span className="text-sm font-extrabold whitespace-nowrap">{rand0(totalFor(n, listRand, quote))}</span>
      </button>
    ))}
    <button type="button" aria-pressed={chosen === 'custom'} onClick={() => onChoose('custom')} className={row(chosen === 'custom')} data-plan-package="custom">
      <span>
        <span className="block text-sm font-extrabold">{WORDS.custom}</span>
        <span className={`block text-xs font-semibold ${chosen === 'custom' ? 'text-slate-200' : 'text-slate-600'}`}>{WORDS.customMore(name)}</span>
      </span>
    </button>
  </fieldset>
);

// THE DATES: the weekly days and times fill the four weeks; any single lesson can then be changed. At most one lesson a day, and no week above its room.
export const PlanDates: React.FC<{
  counts: number[]; weeks: PlanWeek[]; days: DayTimes[]; slots: PlanSlot[]; picks: LessonPick[];
  onSlot: (index: number, slot: PlanSlot) => void; onLesson: (id: string, key: string) => void;
}> = ({ counts, weeks, days, slots, picks, onSlot, onLesson }) => {
  const weekdays = planWeekdays(days, weeks);
  const missing = picks.filter((p) => !p.key).length;
  const started = slots.some((s) => s.time) || picks.some((p) => p.key);
  return (
    <div className="space-y-4">
      <div className="space-y-2">
        <p className="text-sm font-extrabold">{WORDS.weekly}</p>
        <p className="text-xs text-slate-600">{WORDS.weeklyHelp}</p>
        {slots.map((slot, i) => (
          <fieldset key={i} data-plan-slot={i + 1}>
            <legend className="text-xs font-bold mb-1">{WORDS.slot(i + 1, slots.length)}</legend>
            <div className="grid grid-cols-2 gap-3">
              <div>
                <label className={LINK_LABEL} htmlFor={`planDay${i}`}>{WORDS.day}</label>
                <select id={`planDay${i}`} value={slot.weekday ?? ''} onChange={(e) => onSlot(i, { weekday: e.target.value === '' ? null : Number(e.target.value), time: '' })} className={LINK_INPUT}>
                  <option value="">{WORDS.chooseDay}</option>
                  {weekdays.map((w) => <option key={w} value={w} disabled={slots.some((s, j) => j !== i && s.weekday === w)}>{WEEKDAY_NAMES[w]}</option>)}
                </select>
              </div>
              <div>
                <label className={LINK_LABEL} htmlFor={`planTime${i}`}>{WORDS.time}</label>
                <select id={`planTime${i}`} value={slot.time} onChange={(e) => onSlot(i, { ...slot, time: e.target.value })} disabled={slot.weekday === null} className={`${LINK_INPUT} disabled:opacity-60`}>
                  <option value="">{WORDS.chooseTime}</option>
                  {(slot.weekday === null ? [] : slotTimes(days, weeks, slot.weekday)).map((t) => <option key={t.time} value={t.time}>{t.closed.length === 0 ? t.time : `${t.time}, ${WORDS.closed(t.closed)}`}</option>)}
                </select>
              </div>
            </div>
          </fieldset>
        ))}
      </div>
      <div className="space-y-3" data-plan-weeks>
        <p className="text-sm font-extrabold">{WORDS.dates}</p>
        {weeks.map((week, w) => (counts[w] ? (
          <fieldset key={week.from} className="space-y-1.5" data-plan-week={w + 1}>
            <legend className="text-xs font-bold text-slate-700 mb-1">{WORDS.week(w + 1, week.from)}</legend>
            {picks.filter((p) => p.week === w).map((p, i) => (
              <select key={p.id} aria-label={`${WORDS.week(w + 1, week.from)}, ${WORDS.lesson(i + 1)}`} value={p.key ?? ''} onChange={(e) => onLesson(p.id, e.target.value)}
                className={`${LINK_INPUT} py-2.5 ${!p.key && started ? 'border-amber-500 bg-amber-50' : ''}`}>
                <option value="">{WORDS.pickLesson}</option>
                {weekOptions(days, week, picks, p.id).map((o) => <option key={o.key} value={o.key} disabled={o.taken}>{`${shortDate(o.date)}, ${o.time}`}</option>)}
              </select>
            ))}
          </fieldset>
        ) : null))}
        {missing > 0 && started && <p className="text-xs font-semibold text-amber-800" data-plan-missing>{WORDS.missing(missing)}</p>}
      </div>
    </div>
  );
};
