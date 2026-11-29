import React, { useEffect, useMemo, useRef, useState } from 'react';
import { Link } from 'react-router-dom';
import { AlertTriangle, CheckCircle2, Loader2 } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { confirmLessonPlan, requestCustomPlan, requestVisitPlan } from '../lib/queries';
import { CONFIRM_COPY, lessonTimes, wasRefused } from '../lib/pageConfirm';
import {
  AGREEMENT_VERSIONS, NO_CHOICES, PLAN_COPY as WORDS, PLAN_DAYS_AHEAD, allocate, buildPicks, choicesPayload, choicesReady, emptySlots, fetchPlanOffer, lessonsAt,
  parsePlanBooked, planLessons, planPromoLine, planRefusalWords, planTotal, readKm, shortDate, totalFor, travelPerVisit, whereReady,
  type PlanBooked, type PlanChoices, type PlanClient, type PlanLesson, type PlanOffer, type PlanRequestView, type PlanSlot,
} from '../lib/monthlyPlan';
import { fetchTutorTimes, type BookingPage, type TutorTimes } from '../lib/tutorBooking';
import type { PublicPageClient } from '../lib/publicTutorPage';
import { rand0, shortfall, walletPrice } from '../lib/wallet';
import type { BalanceState } from '../lib/walletHooks';
import { usePromoQuote } from '../lib/promoHooks';
import { ONLINE_COPY } from '../lib/walletOnline';
import { AddMoneyModal } from './AddMoneyModal';
import { WalletPayBox } from './WalletPayBox';
import { CancelRuleBox, useCancelRule } from './CancelRuleBox';
import { OUTLINE_BUTTON, Rows } from './ConfirmBooking';
import { PackageList, PlanDates, type PlanPackage } from './PlanEditor';
import { PlanAgreementText, PlanWhere } from './PlanAgreement';
import { PlanMine } from './PlanMine';
import { LINK_BUTTON, LINK_CARD, LINK_INPUT, LINK_LABEL } from './LinkShell';

const client = supabase as unknown as PublicPageClient & PlanClient;
const smallButton = 'px-4 py-2.5 rounded-xl border border-slate-300 bg-white text-sm font-bold cursor-pointer';

interface Learner { id: string; name: string }
interface Args {
  enabled: boolean; // the page books on confirm and this person can book
  active: boolean; // the family chose "Monthly plan"
  code: string;
  page: BookingPage | null | undefined;
  learner: Learner | null; // null until the learner is known
  isGuardian: boolean;
  subject: string;
  grade: string;
  payerId: string | undefined;
  wallet: { state: BalanceState; reload: () => void };
  bankMain: boolean;
  refresh: number; // changes after every booking and refusal: ask the offer, the times and the code uses again
  onChanged: () => void;
}

interface Step {
  reference: string; lessons: PlanLesson[]; learner: Learner; subject: string; grade: string; from: string; total: number; promoLine: string | null;
  request: PlanRequestView | null; // a custom package the tutor accepted
}

export interface MonthlyPlanParts {
  mine: React.ReactNode; // the family's requests and plans, above the form
  fields: React.ReactNode; // inside the lesson card
  pay: React.ReactNode; // the card under it
  screen: React.ReactNode | null; // the confirm step, "Request sent" or "Booked": shown instead of the form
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

const Refusal: React.FC<{ text: string }> = ({ text }) => (
  <div role="alert" data-booking-refusal className="w-full text-left bg-rose-50 border border-rose-200 rounded-xl px-3 py-2 text-xs font-semibold text-rose-700 flex items-start gap-2">
    <AlertTriangle className="w-4 h-4 shrink-0" aria-hidden="true" />
    <span>{text}</span>
  </div>
);

// MONTHLY PLANS ON ONE TUTOR'S BOOKING PAGE (PM lines 91 to 94 and 96, 28 Nov 2026). The packages the tutor has room for, a custom package the tutor must accept,
// every date, the agreement with its choices, and ONE confirm that books all of the lessons or none (confirm_lesson_plan). A hook, so that the booking page
// keeps its learner, subject and grade whichever way the family books.
export function useMonthlyPlan(a: Args): MonthlyPlanParts {
  const havePage = !!a.page;
  const [retry, setRetry] = useState(0);
  const [offer, setOffer] = useState<{ status: 'loading' } | { status: 'failed' } | { status: 'ok'; value: PlanOffer | null }>({ status: 'loading' });
  useEffect(() => {
    if (!a.enabled || !havePage) return;
    let cancelled = false;
    fetchPlanOffer(client, a.code)
      .then((value) => !cancelled && setOffer({ status: 'ok', value }))
      .catch((e) => {
        console.error('tutor_plan_offer failed:', e);
        if (!cancelled) setOffer({ status: 'failed' });
      });
    return () => {
      cancelled = true;
    };
  }, [a.enabled, havePage, a.code, a.refresh, retry]);
  const o = offer.status === 'ok' ? offer.value : null;

  const [times, setTimes] = useState<{ status: 'loading' } | { status: 'failed' } | { status: 'ok'; value: TutorTimes }>({ status: 'loading' });
  useEffect(() => {
    if (!a.active || !havePage) return;
    let cancelled = false;
    setTimes({ status: 'loading' });
    fetchTutorTimes(client, a.code, 1, PLAN_DAYS_AHEAD)
      .then((value) => !cancelled && setTimes({ status: 'ok', value }))
      .catch((e) => {
        console.error('tutor_page_times failed:', e);
        if (!cancelled) setTimes({ status: 'failed' });
      });
    return () => {
      cancelled = true;
    };
  }, [a.active, havePage, a.code, a.refresh, retry]);

  const listRand = a.page ? walletPrice(a.page.price) : 0;
  const quote = usePromoQuote(a.enabled, listRand, a.refresh);

  const [chosen, setChosen] = useState<PlanPackage | null>(null);
  const [customCount, setCustomCount] = useState(0);
  const [slots, setSlots] = useState<PlanSlot[]>([]);
  const [own, setOwn] = useState<Record<string, string>>({});
  const capacity = o?.capacity ?? 0;
  // The first package of the list is chosen to begin with; a choice that is no longer offered is dropped.
  const pack: PlanPackage | null = !o || capacity < 1 ? null : chosen === 'custom' || (chosen !== null && o.sizes.includes(chosen)) ? chosen : (o.sizes[0] ?? 'custom');
  const size = pack === null ? 0 : pack === 'custom' ? Math.min(Math.max(customCount || Math.min(capacity, 2), 1), capacity) : pack;
  const counts = useMemo(() => (o && size ? allocate(size, o.weeks) ?? [] : []), [o, size]);
  const slotCount = counts.length ? Math.max(...counts) : 0;
  const shownSlots = emptySlots(slotCount).map((empty, i) => slots[i] ?? empty);
  const days = times.status === 'ok' ? times.value.days : null;
  const picks = o && days && counts.length ? buildPicks(counts, o.weeks, shownSlots, own, days) : [];
  const lessons = picks.length ? planLessons(picks, listRand, quote) : null;
  const clearPicks = () => {
    setSlots([]);
    setOwn({});
  };

  const total = lessons ? planTotal(lessons) : totalFor(size, listRand, quote);
  const learnerReady = !!a.learner;
  const ready = learnerReady && !!a.subject && !!a.grade && !!lessons;
  const enough = (sum: number) => a.wallet.state.status === 'ready' && sum > 0 && a.wallet.state.available >= sum;

  const [choices, setChoices] = useState<PlanChoices>(NO_CHOICES);
  const visit = o?.contactAllowed === true;
  // Travel charging (PM lines 95 and 98): where and how far are chosen on the page, because beyond the free distance the tutor agrees the travel first.
  const travel = visit ? o?.travel ?? null : null;
  const whereOnPage = visit && (pack === 'custom' || travel !== null);
  const perVisit = travel && choices.mode === 'in_person' && whereReady(choices, travel) ? travelPerVisit(choices.km, travel) : 0;
  const travelTotal = perVisit * size; // a visit already paid for the same day and place is taken off by the database
  const needsAsk = pack === 'custom' || perVisit > 0;
  const [addOpen, setAddOpen] = useState<number | null>(null); // the total to add credit for
  const [step, setStep] = useState<Step | null>(null);
  const [accepted, setAccepted] = useState(false);
  // The cancelling rule (CEO, 28 Nov 2026): a family that has not yet accepted the Terms that carry it ticks once, beside the button that books.
  const cancelRule = useCancelRule(a.payerId);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const [error, setError] = useState<{ text: string; nothing: boolean } | null>(null);
  const [booked, setBooked] = useState<{ step: Step; result: PlanBooked } | null>(null);
  const [asked, setAsked] = useState(false);
  const askRef = useRef<{ key: string; reference: string }>({ key: '', reference: '' });
  useEffect(() => {
    if (step || booked || asked) window.scrollTo(0, 0);
  }, [step, booked, asked]);
  // What the family chose. A refusal belongs to it, and so does the reference of a custom request. (Not the dates worked out from it: they are asked again after
  // a refusal, and the refusal must stay on the screen.)
  const askKey = JSON.stringify([a.learner?.id, a.subject, a.grade, pack, size, slots, own, choices.mode, choices.place, choices.km]);
  useEffect(() => {
    if (!step) setError(null);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [askKey]);

  const review = () => {
    if (!o || !ready || !lessons || !a.learner || !enough(total) || (travel && !whereReady(choices, travel))) return;
    setError(null);
    setAccepted(false);
    setChoices(travel ? { ...choices, contact: null, detail: '' } : NO_CHOICES);
    setStep({ reference: crypto.randomUUID(), lessons, learner: a.learner, subject: a.subject, grade: a.grade, from: o.from, total, promoLine: planPromoLine(quote, lessons.length), request: null });
  };

  // A custom package the tutor accepted: the same confirm step, with the dates, the place and the learner as asked. Priced as of now.
  const checkRequest = (r: PlanRequestView) => {
    const priced = lessonsAt(r.starts, listRand, quote);
    setError(null);
    setAccepted(false);
    setChoices({ ...NO_CHOICES, mode: r.mode, place: r.place ?? '', km: r.distanceKm === null ? '' : String(r.distanceKm) });
    setStep({ reference: crypto.randomUUID(), lessons: priced, learner: { id: r.studentId, name: r.learner }, subject: r.subject, grade: r.grade, from: r.from, total: planTotal(priced), promoLine: planPromoLine(quote, priced.length), request: r });
  };

  // The step is re-priced if the code's answer arrives after it was opened.
  const stepLessons = step?.request ? lessonsAt(step.request.starts, listRand, quote) : step?.lessons ?? [];
  const stepTotal = step?.request ? planTotal(stepLessons) : step?.total ?? 0;
  const stepPromo = step?.request ? planPromoLine(quote, stepLessons.length) : step?.promoLine ?? null;
  const stepTravel = step?.request?.travelRand ?? 0;

  const version = visit ? AGREEMENT_VERSIONS.visit : AGREEMENT_VERSIONS.online;
  const chosenAll = !!step && choicesReady(choices, visit, a.isGuardian, travel);
  // The tutor's approval changed between asking and confirming: what was accepted can no longer be confirmed.
  const changedSince = !!step?.request && visit !== !!step.request.mode;
  const canConfirm = !!step && !changedSince && accepted && chosenAll && enough(stepTotal + stepTravel);

  const confirm = async () => {
    if (!a.page || !step || !canConfirm || busyRef.current) return;
    busyRef.current = true;
    setBusy(true);
    setError(null);
    const sent: Step = { ...step, lessons: stepLessons, total: stepTotal, promoLine: stepPromo };
    try {
      // Saved before the lessons exist, so every lesson of the plan is covered by the Terms just accepted.
      try {
        if (!(await cancelRule.accept())) return; // the finally below frees the button
      } catch (e) {
        console.error('accept_current_policies failed:', e);
        setError({ text: 'Your acceptance could not be saved. Please try again.', nothing: true });
        return;
      }
      const result = parsePlanBooked(await confirmLessonPlan({
        studentId: step.learner.id,
        subjectName: step.subject,
        gradeLevel: step.grade,
        tutorId: a.page.tutorId,
        levelId: a.page.levelId,
        from: step.from,
        starts: sent.lessons.map((l) => l.iso),
        prices: sent.lessons.map((l) => l.price),
        reference: step.reference,
        agreementVersion: version,
        choices: choicesPayload(choices, visit, a.isGuardian, travel),
        request: step.request ? { id: step.request.id, enrollmentId: step.request.enrollmentId } : undefined,
      }), sent.lessons.length);
      if (!result) throw new Error('no answer');
      setBooked({ step: sent, result });
      setStep(null);
      clearPicks();
      a.onChanged();
    } catch (e) {
      const refused = wasRefused(e);
      console.error('confirm_lesson_plan failed:', e);
      setError(refused ? { text: planRefusalWords(e, a.page.firstName), nothing: true } : { text: WORDS.unknown(sent.lessons.length), nothing: false });
      if (refused) a.onChanged();
    } finally {
      busyRef.current = false;
      setBusy(false);
    }
  };

  const canAsk = ready && enough(total + travelTotal) && (!visit || whereReady(choices, travel));
  const ask = async () => {
    if (!a.page || !o || !canAsk || !lessons || !a.learner || busyRef.current) return;
    busyRef.current = true;
    setBusy(true);
    setError(null);
    // the same reference while nothing changes, so a retry after a lost answer asks only once
    if (askRef.current.key !== askKey) askRef.current = { key: askKey, reference: crypto.randomUUID() };
    try {
      const asking = {
        studentId: a.learner.id, subjectName: a.subject, gradeLevel: a.grade, tutorId: a.page.tutorId, levelId: a.page.levelId, from: o.from,
        starts: lessons.map((l) => l.iso), price: total, reference: askRef.current.reference,
      };
      if (travel && choices.mode === 'in_person') await requestVisitPlan({ ...asking, place: choices.place.trim(), distanceKm: readKm(choices.km)! });
      else await requestCustomPlan({ ...asking, mode: visit ? choices.mode : null, place: visit && choices.mode === 'in_person' ? choices.place.trim() : null });
      setAsked(true);
      askRef.current = { key: '', reference: '' };
      clearPicks();
      setChoices(NO_CHOICES);
      a.onChanged();
    } catch (e) {
      const refused = wasRefused(e);
      console.error('request_custom_plan failed:', e);
      setError(refused ? { text: planRefusalWords(e, a.page.firstName), nothing: true } : { text: WORDS.askUnknown, nothing: false });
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
  const addCredit = a.payerId ? (
    <AddMoneyModal
      isOpen={addOpen !== null}
      onClose={() => {
        setAddOpen(null);
        a.wallet.reload();
      }}
      payerId={a.payerId}
      suggestedRand={a.wallet.state.status === 'ready' && addOpen !== null ? shortfall(addOpen, a.wallet.state.available) : null}
      onChanged={a.wallet.reload}
      preferOnline={a.bankMain}
    />
  ) : null;
  const creditBox = (sum: number, count: number, promoLine: string | null, withTravel = false) => (
    <WalletPayBox withTravel={withTravel} price={sum} promoLine={promoLine} state={a.wallet.state} onAddMoney={() => setAddOpen(sum)} onRetry={a.wallet.reload} addLabel={a.bankMain ? ONLINE_COPY.addByBank : undefined} heldNote={WORDS.creditNote} booking planLessons={count} />
  );

  let screen: React.ReactNode | null = null;
  if (booked) {
    const b = booked;
    screen = (
      <section className={`${LINK_CARD} space-y-3`} data-plan-booked role="status">
        <h2 className="text-xl font-extrabold flex items-center gap-2"><CheckCircle2 className="w-6 h-6 text-[#15803D]" aria-hidden="true" />{CONFIRM_COPY.booked}</h2>
        <p className="text-sm text-slate-700">{WORDS.bookedMore(name, b.step.lessons.length)}</p>
        <DateList lessons={b.step.lessons} />
        <Rows rows={[
          [CONFIRM_COPY.learner, b.step.learner.name], [CONFIRM_COPY.subject, b.step.subject], [CONFIRM_COPY.paid, rand0(b.result.paidRand + b.result.travelRand)],
          ...(b.result.travelRand > 0 ? [[WORDS.ofThatTravel, rand0(b.result.travelRand)] as [string, string]] : []),
          ...(b.result.availableRand === null ? [] : [[CONFIRM_COPY.creditNow, rand0(b.result.availableRand)] as [string, string]]),
        ]} />
        <p className="text-xs text-slate-600">{WORDS.renewal}</p>
        <Link to="/?view=sessions" className={LINK_BUTTON}>{CONFIRM_COPY.sessions}</Link>
        <button type="button" onClick={() => setBooked(null)} className={OUTLINE_BUTTON}>{WORDS.another}</button>
      </section>
    );
  } else if (asked) {
    screen = (
      <section className={`${LINK_CARD} space-y-3`} data-plan-asked role="status">
        <h2 className="text-xl font-extrabold flex items-center gap-2"><CheckCircle2 className="w-6 h-6 text-[#15803D]" aria-hidden="true" />{WORDS.asked}</h2>
        <p className="text-sm text-slate-700">{WORDS.askedMore(name)}</p>
        <button type="button" onClick={() => setAsked(false)} className={LINK_BUTTON}>{`Back to ${name}'s page`}</button>
      </section>
    );
  } else if (step) {
    const count = stepLessons.length;
    screen = (
      <>
        <section className={`${LINK_CARD} space-y-3`} data-plan-confirm>
          <h2 className="text-base font-extrabold">{WORDS.heading}</h2>
          <Rows rows={[
            [CONFIRM_COPY.tutor, name], [CONFIRM_COPY.learner, step.learner.name], [CONFIRM_COPY.subject, step.subject], [CONFIRM_COPY.grade, step.grade],
            [WORDS.lessons, String(count)],
          ]} />
          <h3 className="text-xs font-bold text-slate-600">{WORDS.datesInZone}</h3>
          <DateList lessons={stepLessons} />
          <Rows rows={[
            [stepTravel > 0 ? WORDS.lessonFees : WORDS.totalLabel, rand0(stepTotal)],
            ...(stepTravel > 0 ? [[WORDS.travelLabel, rand0(stepTravel)] as [string, string], [WORDS.withTravel, rand0(stepTotal + stepTravel)] as [string, string]] : []),
            ...(a.wallet.state.status === 'ready' && enough(stepTotal + stepTravel) ? [[WORDS.left, rand0(a.wallet.state.available - stepTotal - stepTravel)] as [string, string]] : []),
          ]} />
          {stepTravel > 0 && <p className="text-xs text-slate-700" data-plan-travel-back>{WORDS.travelBack}</p>}
          {stepPromo && <p data-promo-applied className="text-xs font-extrabold text-[#15803D]">{stepPromo}</p>}
          <div className="text-xs text-slate-700 border-t border-slate-200 pt-2" data-cancel-rule>
            <span className="font-bold">{CONFIRM_COPY.cancelHeading}: </span>{CONFIRM_COPY.cancelSelf} {CONFIRM_COPY.cancelTutor}
          </div>
        </section>
        <section className={`${LINK_CARD} space-y-3`} data-plan-agreement>
          <h2 className="text-base font-extrabold">{WORDS.agreement}</h2>
          <p className="text-xs text-slate-600">{WORDS.between(name)}{a.isGuardian ? '' : ` ${WORDS.forYourself}`}</p>
          {changedSince && <p role="alert" className="text-xs font-semibold text-rose-700" data-plan-changed>{WORDS.changedSince(name)}</p>}
          {visit && (step.request || travel
            ? (
              <div className="text-sm" data-plan-where-fixed>
                <p className="font-extrabold">{WORDS.where}</p>
                <p>{WORDS.planWhere(choices.mode, choices.place.trim())}</p>
                {choices.mode === 'in_person' && (
                  <p className="text-xs text-slate-700 mt-1">
                    {travel ? (step.request ? WORDS.travelAgreed(name, step.request.travelRand, step.request.travelPerVisit) : WORDS.noTravel) : WORDS.travel(name)} {WORDS.adultThere}
                  </p>
                )}
              </div>
            )
            : <PlanWhere name={name} choices={choices} onChange={setChoices} disabled={busy} />)}
          <PlanAgreementText listRand={listRand} visit={visit} guardian={a.isGuardian} choices={choices} onChange={setChoices} disabled={busy} />
          <label className="flex items-start gap-3 text-sm font-bold bg-[#FAF7F2] border border-slate-200 rounded-xl px-3 py-3 cursor-pointer">
            <input type="checkbox" checked={accepted} disabled={busy} onChange={(e) => setAccepted(e.target.checked)} className="mt-0.5 w-5 h-5 accent-[#15803D] shrink-0" />
            {WORDS.accept}
          </label>
          <CancelRuleBox rule={cancelRule} showRule={false} />
          {error && <Refusal text={`${error.text}${error.nothing ? ` ${CONFIRM_COPY.nothing}` : ''}`} />}
          {!enough(stepTotal + stepTravel) && <div className="flex flex-col items-center text-center">{creditBox(stepTotal + stepTravel, count, null, stepTravel > 0)}</div>}
          {(!accepted || !chosenAll) && <p className="text-xs font-semibold text-slate-700" data-tick-first>{visit ? WORDS.chooseAll : WORDS.tickFirst}</p>}
          <button type="button" onClick={() => void confirm()} disabled={busy || !canConfirm} className={LINK_BUTTON}>
            {busy ? <span className="inline-flex items-center gap-2"><Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />{CONFIRM_COPY.confirming}</span> : WORDS.confirm(count)}
          </button>
          <button type="button" onClick={change} disabled={busy} className={OUTLINE_BUTTON}>{CONFIRM_COPY.change}</button>
        </section>
        {addCredit}
      </>
    );
  }

  const loading = <p role="status" className="flex items-center gap-2 text-xs font-semibold text-slate-600"><Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />{WORDS.loading}</p>;
  const outOfDate = !!o && !!o.agreementVersion && o.agreementVersion !== version;
  const fields = !a.active || !a.page ? null : (
    <div className="space-y-4" data-plan-fields>
      <p className="text-sm text-slate-700">{WORDS.intro(name)}</p>
      {a.page.hours && <p data-tutor-hours className="text-xs font-semibold">{`${name}'s working hours (South African time): ${a.page.hours}.`}</p>}
      {offer.status === 'failed' || times.status === 'failed' ? (
        <div role="alert">
          <p className="text-xs font-semibold text-rose-700 mb-2">{WORDS.timesFailed}</p>
          <button type="button" onClick={() => setRetry((n) => n + 1)} className={smallButton}>Try again</button>
        </div>
      ) : offer.status === 'loading' || times.status === 'loading' ? loading : !o?.on ? (
        <p className="text-sm text-slate-700" data-plan-not-on>{WORDS.notOn(name)}</p>
      ) : capacity < 1 || pack === null ? (
        <p className="text-sm text-slate-700" data-plan-no-room>{WORDS.noRoom(name)}</p>
      ) : (
        <>
          <PackageList name={name} sizes={o.sizes} weeks={o.weeks} chosen={pack} listRand={listRand} quote={quote} onChoose={(p) => { setChosen(p); clearPicks(); }} />
          {pack === 'custom' && (
            <div>
              <label className={LINK_LABEL} htmlFor="planCount">{WORDS.count}</label>
              <select id="planCount" value={size} onChange={(e) => { setCustomCount(Number(e.target.value)); setOwn({}); }} className={LINK_INPUT}>
                {Array.from({ length: capacity }, (_, i) => i + 1).map((n) => <option key={n} value={n}>{WORDS.packageRow(n)}</option>)}
              </select>
            </div>
          )}
          {days && (
            <PlanDates counts={counts} weeks={o.weeks} days={days} slots={shownSlots} picks={picks}
              onSlot={(i, slot) => {
                setSlots(shownSlots.map((s, j) => (j === i ? slot : s)));
                // the weekly choice applies again to that lesson of every week
                setOwn(Object.fromEntries(Object.entries(own).filter(([id]) => !id.endsWith(`-${i}`))));
              }}
              onLesson={(id, key) => setOwn(key ? { ...own, [id]: key } : Object.fromEntries(Object.entries(own).filter(([k]) => k !== id)))} />
          )}
          {whereOnPage && <PlanWhere name={name} choices={choices} onChange={setChoices} disabled={busy} travel={travel} />}
          <p className="text-xs text-slate-600" data-wait-note>{pack === 'custom' ? WORDS.customNote(name) : needsAsk ? WORDS.travelAskNote(name) : WORDS.note(name)}</p>
        </>
      )}
    </div>
  );

  const pay = !a.active || !a.page || !o?.on || pack === null ? null : (
    <>
      <section className={`${LINK_CARD} flex flex-col items-center text-center`} data-pay-card data-plan-pay>
        <p className="text-sm font-bold mb-1" data-plan-total>{WORDS.total(size, name, total)}</p>
        <p className="text-xs text-slate-600 mb-4">{WORDS.each(listRand)}</p>
        {!learnerReady && <p className="text-xs font-semibold text-slate-700 mb-3" data-need-learner>{WORDS.chooseLearner}</p>}
        {learnerReady && !(a.subject && a.grade && lessons) && <p className="text-xs font-semibold text-slate-700 mb-3" data-need-lesson>{WORDS.chooseFirst}</p>}
        {whereOnPage && ready && !whereReady(choices, travel) && <p className="text-xs font-semibold text-slate-700 mb-3" data-need-where>{choices.mode === 'in_person' ? WORDS.finishWhere(!!travel) : WORDS.chooseWhere}</p>}
        {perVisit > 0 && <p className="text-xs font-bold text-slate-800 mb-3" data-plan-travel-total>{WORDS.travelEach(perVisit, size)}</p>}
        <div data-wallet-main className="w-full flex flex-col items-center">
          {creditBox(total + travelTotal, size, planPromoLine(quote, size), travelTotal > 0)}
          {error && <div className="mb-3 w-full"><Refusal text={`${error.text}${error.nothing ? ' Nothing was sent, booked or charged.' : ''}`} /></div>}
          {outOfDate && <p role="alert" className="text-xs font-semibold text-rose-700 mb-3">The plan agreement has changed. Reload this page.</p>}
          {enough(total + travelTotal) && !outOfDate && (needsAsk
            ? <button type="button" onClick={() => void ask()} disabled={busy || !canAsk} className={LINK_BUTTON}>{busy ? WORDS.asking : WORDS.ask(name)}</button>
            : <button type="button" onClick={review} disabled={!ready || (!!travel && !whereReady(choices, travel))} className={LINK_BUTTON}>{CONFIRM_COPY.next}</button>)}
        </div>
      </section>
      {addCredit}
    </>
  );

  const mine = a.enabled && o ? <PlanMine name={name} offer={o} onCheck={checkRequest} onChanged={a.onChanged} /> : null;

  return { mine, fields, pay, screen: a.enabled ? screen : null };
}
