import React, { useEffect, useMemo, useRef, useState } from 'react';
import { Link } from 'react-router-dom';
import { AlertTriangle, CheckCircle2, Loader2 } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { confirmLessonPlan } from '../lib/queries';
import { CONFIRM_COPY, lessonTimes, wasRefused } from '../lib/pageConfirm';
import {
  PLAN_AGREEMENT_VERSION, PLAN_COPY as WORDS, PLAN_DAYS_AHEAD, WEEKDAY_NAMES, discountedLessons, emptySlots, parsePlanBooked, planAgreement, planLessons,
  planPromoLine, planRefusalWords, planTotal, planWeekdays, shortDate, slotTimes, type PlanBooked, type PlanLesson, type PlanSlot,
} from '../lib/monthlyPlan';
import { fetchTutorTimes, type BookingPage, type TutorTimes } from '../lib/tutorBooking';
import type { PublicPageClient } from '../lib/publicTutorPage';
import { rand0, shortfall, walletPrice } from '../lib/wallet';
import type { BalanceState } from '../lib/walletHooks';
import { usePromoQuote } from '../lib/promoHooks';
import { ONLINE_COPY } from '../lib/walletOnline';
import { AddMoneyModal } from './AddMoneyModal';
import { WalletPayBox } from './WalletPayBox';
import { OUTLINE_BUTTON, Rows } from './ConfirmBooking';
import { LINK_BUTTON, LINK_CARD, LINK_INPUT, LINK_LABEL } from './LinkShell';

const client = supabase as unknown as PublicPageClient;
const choice = (on: boolean) =>
  `flex-1 min-w-[6.5rem] px-3 py-2 rounded-xl border text-sm font-bold cursor-pointer ${on ? 'bg-[#0F172A] border-[#0F172A] text-white' : 'bg-white border-slate-300 text-[#0F172A] hover:border-[#0F172A]'}`;

interface Args {
  active: boolean; // the family chose "Monthly plan"
  code: string;
  page: BookingPage | null | undefined;
  learner: { id: string; name: string } | null; // null until the learner is known
  viewOnly: boolean;
  isGuardian: boolean;
  subject: string;
  grade: string;
  payerId: string | undefined;
  wallet: { state: BalanceState; reload: () => void };
  bankMain: boolean;
  refresh: number; // changes after every booking and refusal: ask the times and the code uses again
  onChanged: () => void;
}

interface Step { reference: string; size: number; lessons: PlanLesson[]; learner: { id: string; name: string }; subject: string; grade: string; total: number; promoLine: string | null; left: number }

export interface MonthlyPlanParts {
  fields: React.ReactNode; // inside the lesson card
  pay: React.ReactNode; // the card under it
  screen: React.ReactNode | null; // the confirm step or "Booked": shown instead of the form
}

const DateList: React.FC<{ lessons: PlanLesson[] }> = ({ lessons }) => (
  <ol className="divide-y divide-slate-100 border-y border-slate-200 text-sm" data-plan-dates>
    {lessons.map((l) => (
      <li key={l.iso} className="flex items-baseline justify-between gap-3 py-1.5">
        <span className="font-bold">{shortDate(l.date)}</span>
        <span className="text-slate-600 flex-1 text-right">{lessonTimes(l.time, 1)}</span>
        <span className="font-bold w-14 text-right">{rand0(l.price)}</span>
      </li>
    ))}
  </ol>
);

// A MONTHLY PLAN ON ONE TUTOR'S BOOKING PAGE (PM line 91, 28 Nov 2026): 4, 8 or 12 one-hour lessons within 4 weeks. The family picks the weekly day or days and
// time, sees every date and the total, accepts the agreement, and ONE confirm books all of the lessons or none (confirm_lesson_plan). A hook, so that the
// booking page keeps its learner, subject and grade whichever way the family books.
export function useMonthlyPlan(a: Args): MonthlyPlanParts {
  const sizes = a.page?.planSizes ?? [];
  const [size, setSize] = useState(0);
  const [slots, setSlots] = useState<PlanSlot[]>([]);
  const sizesKey = sizes.join(',');
  useEffect(() => {
    if (sizes.length === 0 || sizes.includes(size)) return;
    setSize(sizes[0]);
    setSlots(emptySlots(sizes[0]));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [sizesKey, size]);
  const chooseSize = (n: number) => {
    setSize(n);
    setSlots((old) => emptySlots(n).map((empty, i) => old[i] ?? empty));
  };

  const [times, setTimes] = useState<{ status: 'loading' } | { status: 'failed' } | { status: 'ok'; value: TutorTimes; at: Date }>({ status: 'loading' });
  const [retry, setRetry] = useState(0);
  const havePage = !!a.page;
  useEffect(() => {
    if (!a.active || !havePage) return;
    let cancelled = false;
    setTimes({ status: 'loading' });
    fetchTutorTimes(client, a.code, 1, PLAN_DAYS_AHEAD)
      .then((value) => !cancelled && setTimes({ status: 'ok', value, at: new Date() }))
      .catch((e) => {
        console.error('tutor_page_times failed:', e);
        if (!cancelled) setTimes({ status: 'failed' });
      });
    return () => {
      cancelled = true;
    };
  }, [a.active, havePage, a.code, a.refresh, retry]);

  const listRand = a.page ? walletPrice(a.page.price) : 0;
  const quote = usePromoQuote(a.active, listRand, a.refresh);
  const days = times.status === 'ok' ? times.value.days : null;
  const at = times.status === 'ok' ? times.at : null;
  const weekdays = useMemo(() => (days && at ? planWeekdays(days, at) : []), [days, at]);
  const lessons = days && at && size ? planLessons(slots, size, days, at, listRand, quote) : null;

  // Never keep a time that is no longer open all four weeks.
  const [gone, setGone] = useState(false);
  useEffect(() => {
    if (!days || !at) return;
    const stale = (s: PlanSlot) => s.weekday !== null && !!s.time && !slotTimes(days, s.weekday, at).some((t) => t.time === s.time && t.closed.length === 0);
    if (!slots.some(stale)) return;
    setSlots(slots.map((s) => (stale(s) ? { ...s, time: '' } : s)));
    setGone(true);
  }, [days, at, slots]);

  const off = Math.min(discountedLessons(quote), size);
  const total = lessons ? planTotal(lessons) : size * listRand - (quote ? off * (listRand - quote.payRand) : 0);
  const promoLine = planPromoLine(quote, size);
  const learnerReady = !a.viewOnly && (!a.isGuardian || !!a.learner);
  const ready = learnerReady && !!a.learner && !!a.subject && !!a.grade && !!lessons;
  const enough = a.wallet.state.status === 'ready' && total > 0 && a.wallet.state.available >= total;

  const [addOpen, setAddOpen] = useState(false);
  const [step, setStep] = useState<Step | null>(null);
  const [accepted, setAccepted] = useState(false);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const [error, setError] = useState<{ text: string; nothing: boolean } | null>(null);
  const [booked, setBooked] = useState<{ step: Step; result: PlanBooked } | null>(null);
  useEffect(() => {
    if (step || booked) window.scrollTo(0, 0);
  }, [step, booked]);

  const review = () => {
    if (!ready || !enough || !lessons || !a.learner || a.wallet.state.status !== 'ready') return;
    setError(null);
    setAccepted(false);
    setStep({ reference: crypto.randomUUID(), size, lessons, learner: a.learner, subject: a.subject, grade: a.grade, total, promoLine, left: a.wallet.state.available - total });
  };

  const confirm = async () => {
    if (!a.page || !step || !accepted || busyRef.current) return;
    busyRef.current = true;
    setBusy(true);
    setError(null);
    try {
      const result = parsePlanBooked(await confirmLessonPlan({
        studentId: step.learner.id,
        subjectName: step.subject,
        gradeLevel: step.grade,
        tutorId: a.page.tutorId,
        levelId: a.page.levelId,
        starts: step.lessons.map((l) => l.iso),
        prices: step.lessons.map((l) => l.price),
        reference: step.reference,
        agreementVersion: PLAN_AGREEMENT_VERSION,
      }), step.size);
      if (!result) throw new Error('no answer');
      setBooked({ step, result });
      setStep(null);
      setSlots(emptySlots(step.size));
      setGone(false);
      a.onChanged();
    } catch (e) {
      const refused = wasRefused(e);
      console.error('confirm_lesson_plan failed:', e);
      setError(refused ? { text: planRefusalWords(e, a.page.firstName), nothing: true } : { text: WORDS.unknown(step.size), nothing: false });
      if (refused) a.onChanged();
    } finally {
      busyRef.current = false;
      setBusy(false);
    }
  };

  const change = () => {
    // After a lost answer the plan may have been made: ask everything again before another choice.
    if (error && !error.nothing) a.onChanged();
    setStep(null);
    setError(null);
  };

  const name = a.page?.firstName ?? '';
  let screen: React.ReactNode | null = null;
  if (a.active && booked) {
    const b = booked;
    screen = (
      <section className={`${LINK_CARD} space-y-3`} data-plan-booked role="status">
        <h2 className="text-xl font-extrabold flex items-center gap-2"><CheckCircle2 className="w-6 h-6 text-[#15803D]" aria-hidden="true" />{CONFIRM_COPY.booked}</h2>
        <p className="text-sm text-slate-700">{WORDS.bookedMore(name, b.step.size)}</p>
        <DateList lessons={b.step.lessons} />
        <Rows rows={[
          [CONFIRM_COPY.learner, b.step.learner.name], [CONFIRM_COPY.subject, b.step.subject], [CONFIRM_COPY.paid, rand0(b.result.paidRand)],
          ...(b.result.availableRand === null ? [] : [[CONFIRM_COPY.creditNow, rand0(b.result.availableRand)] as [string, string]]),
        ]} />
        <p className="text-xs text-slate-600">{WORDS.renewal}</p>
        <Link to="/?view=sessions" className={LINK_BUTTON}>{CONFIRM_COPY.sessions}</Link>
        <button type="button" onClick={() => setBooked(null)} className={OUTLINE_BUTTON}>{WORDS.another}</button>
      </section>
    );
  } else if (a.active && step) {
    screen = (
      <>
        <section className={`${LINK_CARD} space-y-3`} data-plan-confirm>
          <h2 className="text-base font-extrabold">{WORDS.heading}</h2>
          <Rows rows={[
            [CONFIRM_COPY.tutor, name], [CONFIRM_COPY.learner, step.learner.name], [CONFIRM_COPY.subject, step.subject], [CONFIRM_COPY.grade, step.grade],
            [WORDS.lessons, String(step.size)],
          ]} />
          <h3 className="text-xs font-bold text-slate-600">{WORDS.datesInZone}</h3>
          <DateList lessons={step.lessons} />
          <Rows rows={[[WORDS.totalLabel, rand0(step.total)], [WORDS.left, rand0(step.left)]]} />
          {step.promoLine && <p data-promo-applied className="text-xs font-extrabold text-[#15803D]">{step.promoLine}</p>}
          <div className="text-xs text-slate-700 border-t border-slate-200 pt-2" data-cancel-rule>
            <span className="font-bold">{CONFIRM_COPY.cancelHeading}: </span>{CONFIRM_COPY.cancelSelf} {CONFIRM_COPY.cancelTutor}
          </div>
        </section>
        <section className={`${LINK_CARD} space-y-3`} data-plan-agreement>
          <h2 className="text-base font-extrabold">{WORDS.agreement}</h2>
          <p className="text-xs text-slate-600">{WORDS.between(name)}{a.isGuardian ? '' : ` ${WORDS.forYourself}`}</p>
          <ol className="list-decimal pl-5 space-y-2 text-xs leading-relaxed text-slate-800">
            {planAgreement(listRand).map((p) => (
              <li key={p.title}><span className="font-bold">{p.title}</span> {p.text}</li>
            ))}
          </ol>
          <label className="flex items-start gap-3 text-sm font-bold bg-[#FAF7F2] border border-slate-200 rounded-xl px-3 py-3 cursor-pointer">
            <input type="checkbox" checked={accepted} disabled={busy} onChange={(e) => setAccepted(e.target.checked)} className="mt-0.5 w-5 h-5 accent-[#15803D] shrink-0" />
            {WORDS.accept}
          </label>
          {error && (
            <div role="alert" data-booking-refusal className="bg-rose-50 border border-rose-200 rounded-xl px-3 py-2 text-xs font-semibold text-rose-700 flex items-start gap-2">
              <AlertTriangle className="w-4 h-4 shrink-0" aria-hidden="true" />
              <span>{error.text}{error.nothing ? ` ${CONFIRM_COPY.nothing}` : ''}</span>
            </div>
          )}
          {!accepted && <p className="text-xs font-semibold text-slate-700" data-tick-first>{WORDS.tickFirst}</p>}
          <button type="button" onClick={() => void confirm()} disabled={busy || !accepted} className={LINK_BUTTON}>
            {busy ? <span className="inline-flex items-center gap-2"><Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />{CONFIRM_COPY.confirming}</span> : WORDS.confirm(step.size)}
          </button>
          <button type="button" onClick={change} disabled={busy} className={OUTLINE_BUTTON}>{CONFIRM_COPY.change}</button>
        </section>
      </>
    );
  }

  const fields = !a.active || !a.page ? null : (
    <div className="space-y-4" data-plan-fields>
      <p className="text-sm text-slate-700">{WORDS.intro(name)}</p>
      <fieldset>
        <legend className={LINK_LABEL}>{WORDS.size}</legend>
        <div className="flex flex-wrap gap-2">
          {sizes.map((n) => (
            <button key={n} type="button" aria-pressed={size === n} onClick={() => chooseSize(n)} className={choice(size === n)}>
              <span className="block">{WORDS.sizeButton(n)}</span>
              <span className={`block text-xs font-semibold ${size === n ? 'text-slate-200' : 'text-slate-600'}`}>{WORDS.perWeek(n)}</span>
            </button>
          ))}
        </div>
      </fieldset>
      {a.page.hours && <p data-tutor-hours className="text-xs font-semibold">{`${name}'s working hours (South African time): ${a.page.hours}.`}</p>}
      {times.status === 'loading' ? (
        <p role="status" className="flex items-center gap-2 text-xs font-semibold text-slate-600"><Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />{WORDS.loading}</p>
      ) : times.status === 'failed' ? (
        <div role="alert">
          <p className="text-xs font-semibold text-rose-700 mb-2">{WORDS.timesFailed}</p>
          <button type="button" onClick={() => setRetry((n) => n + 1)} className={choice(false)}>Try again</button>
        </div>
      ) : weekdays.length < slots.length ? (
        <p className="text-sm text-slate-700" data-plan-no-days>{weekdays.length === 0 ? WORDS.noDays(name) : WORDS.tooFewDays(name, weekdays.length)}</p>
      ) : (
        slots.map((slot, i) => {
          const options = slot.weekday === null || !days || !at ? [] : slotTimes(days, slot.weekday, at);
          const set = (next: PlanSlot) => {
            setGone(false);
            setSlots(slots.map((s, j) => (j === i ? next : s)));
          };
          return (
            <fieldset key={i} data-plan-slot={i + 1}>
              <legend className="text-sm font-extrabold mb-1.5">{WORDS.slot(i + 1, slots.length)}</legend>
              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className={LINK_LABEL} htmlFor={`planDay${i}`}>{WORDS.day}</label>
                  <select id={`planDay${i}`} value={slot.weekday ?? ''} onChange={(e) => set({ weekday: e.target.value === '' ? null : Number(e.target.value), time: '' })} className={LINK_INPUT}>
                    <option value="">{WORDS.chooseDay}</option>
                    {weekdays.map((w) => <option key={w} value={w} disabled={slots.some((s, j) => j !== i && s.weekday === w)}>{WEEKDAY_NAMES[w]}</option>)}
                  </select>
                </div>
                <div>
                  <label className={LINK_LABEL} htmlFor={`planTime${i}`}>{WORDS.time}</label>
                  <select id={`planTime${i}`} value={slot.time} onChange={(e) => set({ ...slot, time: e.target.value })} disabled={slot.weekday === null} className={`${LINK_INPUT} disabled:opacity-60`}>
                    <option value="">{WORDS.chooseTime}</option>
                    {options.map((t) => <option key={t.time} value={t.time} disabled={t.closed.length > 0}>{t.closed.length === 0 ? t.time : `${t.time}, ${WORDS.closed(t.closed)}`}</option>)}
                  </select>
                </div>
              </div>
            </fieldset>
          );
        })
      )}
      {gone && <p role="alert" className="text-xs font-semibold text-rose-700" data-plan-gone>{WORDS.gone}</p>}
      {lessons && (
        <div>
          <h3 className="text-sm font-extrabold mb-1.5">{WORDS.dates}</h3>
          <DateList lessons={lessons} />
        </div>
      )}
      <p className="text-xs text-slate-600" data-wait-note>{WORDS.note(name)}</p>
    </div>
  );

  const pay = !a.active || !a.page ? null : (
    <>
      <section className={`${LINK_CARD} flex flex-col items-center text-center`} data-pay-card data-plan-pay>
        <p className="text-sm font-bold mb-1" data-plan-total>{WORDS.total(size, name, total)}</p>
        <p className="text-xs text-slate-600 mb-4">{WORDS.each(listRand)}</p>
        {!learnerReady && !a.viewOnly && <p className="text-xs font-semibold text-slate-700 mb-3" data-need-learner>{WORDS.chooseLearner}</p>}
        {learnerReady && !(a.subject && a.grade && lessons) && <p className="text-xs font-semibold text-slate-700 mb-3" data-need-lesson>{WORDS.chooseFirst}</p>}
        {!a.viewOnly && size > 0 && (
          <div data-wallet-main className="w-full flex flex-col items-center">
            <WalletPayBox price={total} promoLine={promoLine} state={a.wallet.state} onAddMoney={() => setAddOpen(true)} onRetry={a.wallet.reload} addLabel={a.bankMain ? ONLINE_COPY.addByBank : undefined} heldNote={WORDS.creditNote} booking planLessons={size} />
            {enough && <button type="button" onClick={review} disabled={!ready} className={LINK_BUTTON}>{CONFIRM_COPY.next}</button>}
          </div>
        )}
      </section>
      {a.payerId && (
        <AddMoneyModal
          isOpen={addOpen}
          onClose={() => {
            setAddOpen(false);
            a.wallet.reload();
          }}
          payerId={a.payerId}
          suggestedRand={a.wallet.state.status === 'ready' ? shortfall(total, a.wallet.state.available) : null}
          onChanged={a.wallet.reload}
          preferOnline={a.bankMain}
        />
      )}
    </>
  );

  return { fields, pay, screen };
}
