import React, { useEffect, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import {
  PLAN_COPY, PLAN_SWITCH_COPY as COPY, answerPlanRequest, fetchMyPlanSettings, planAgreement, saParts, saveMyPlanSettings, saveMyTravelLimit, shortDate,
  type MyPlanSettings, type PlanClient, type TutorAnswer,
} from '../lib/monthlyPlan';

const green = 'min-h-9 px-3 rounded-lg bg-[#15803D] hover:bg-[#166534] text-white text-xs font-bold cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed';
const plain = 'min-h-9 px-3 rounded-lg border border-slate-300 bg-white text-xs font-bold text-[#0F172A] cursor-pointer disabled:opacity-50';
const box = 'bg-white border border-slate-300 rounded-xl px-3 py-3 space-y-2';
const title = 'text-xs font-extrabold text-[#0F172A]';
const text = 'text-[11px] text-slate-700 leading-relaxed';
const when = (starts: string[]) => starts.map((s) => `${shortDate(saParts(s).date)} ${saParts(s).time}`).join(', ');

// THE TUTOR'S MONTHLY PLANS (PM lines 91 to 96, 28 Nov 2026), under "Your public page". Default off. The tutor switches plans on and says the most lessons a week
// for each of the four weeks; the packages families see follow from that and the free times. Custom package requests are accepted or declined here, and each
// running plan shows where it is taught and how the parent allows contact. Only a page where families book without asking can offer plans. Anything that goes
// wrong on loading shows nothing.
export const MonthlyPlanSwitch: React.FC<{ client?: PlanClient }> = ({ client = supabase as unknown as PlanClient }) => {
  const [me, setMe] = useState<MyPlanSettings | null>(null);
  const [limits, setLimits] = useState<number[]>([]);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [problemAt, setProblemAt] = useState<string | null>(null); // the request whose answer was refused: said beside its buttons
  const [saved, setSaved] = useState(false);
  const [km, setKm] = useState<string | null>(null); // null: as saved

  useEffect(() => {
    let live = true;
    fetchMyPlanSettings(client).then((m) => {
      if (!live) return;
      setMe(m);
      setLimits(m?.weekLimits ?? []);
    });
    return () => {
      live = false;
    };
  }, [client]);

  if (!me) return null;
  const unchanged = limits.join() === me.weekLimits.join();

  const run = async (call: Promise<TutorAnswer>, showSaved: boolean, requestId: string | null = null) => {
    setBusy(true);
    setProblem(null);
    setProblemAt(requestId);
    setSaved(false);
    const answer = await call;
    if ('problem' in answer) setProblem(answer.problem);
    else {
      setMe(answer.settings);
      setLimits(answer.settings.weekLimits);
      setSaved(showSaved);
    }
    setBusy(false);
  };

  const requests = me.requests.length > 0 && (
    <div className={box} data-tutor-requests>
      <p className={title}>{COPY.requests}</p>
      <ul className="space-y-2">
        {me.requests.map((r) => (
          <li key={r.id} className="border border-slate-200 rounded-lg px-3 py-2 space-y-1" data-tutor-request={r.status}>
            <p className="text-xs font-bold text-[#0F172A]">{COPY.requestLine(r.learner, r.subject, r.grade)}</p>
            <p className={text}>{COPY.requestCount(r.starts.length, r.priceRand)}</p>
            <p className={text}>{when(r.starts)} (SAST)</p>
            {r.mode && <p className={`${text} font-semibold`}>{PLAN_COPY.planWhere(r.mode, r.place)}</p>}
            {r.mode === 'in_person' && <p className={text} data-request-travel>{me.travel && r.distanceKm !== null ? COPY.travelRequest(r.distanceKm, r.travelRand, r.travelPerVisit) : COPY.inPersonRule}</p>}
            {r.status === 'asked' ? (
              <div className="flex gap-2 pt-1">
                <button type="button" disabled={busy} onClick={() => void run(answerPlanRequest(client, r.id, true), false, r.id)} className={green}>{COPY.accept}</button>
                <button type="button" disabled={busy} onClick={() => void run(answerPlanRequest(client, r.id, false), false, r.id)} className={plain}>{COPY.decline}</button>
              </div>
            ) : <p className="text-[11px] font-semibold text-[#15803D]">{COPY.waitingFamily}</p>}
            {problem && problemAt === r.id && <p className="text-[11px] font-bold text-rose-700" role="alert" data-request-problem>{problem}</p>}
          </li>
        ))}
      </ul>
    </div>
  );

  const plans = me.plans.length > 0 && (
    <div className={box} data-tutor-plans>
      <p className={title}>{COPY.plans}</p>
      <ul className="space-y-2">
        {me.plans.map((p) => (
          <li key={p.id} className="border border-slate-200 rounded-lg px-3 py-2 space-y-1" data-tutor-plan>
            <p className="text-xs font-bold text-[#0F172A]">{PLAN_COPY.planTitle(p.learner, p.subject)}</p>
            <p className={text}>{PLAN_COPY.planNext(p.upcoming, p.nextStart)}</p>
            {p.mode && <p className={`${text} font-semibold`}>{PLAN_COPY.planWhere(p.mode, p.place)}</p>}
            {p.contact && <p className={`${text} font-semibold`}>{PLAN_COPY.planContact(p.contact, p.contactDetail)}</p>}
          </li>
        ))}
      </ul>
    </div>
  );

  return (
    <div className="space-y-2" data-testid="monthly-plan-switch">
      {requests}
      <div className={box}>
        <p className={title}>{COPY.title}</p>
        {!me.booksOnConfirm ? (
          <>
            <p className={text} data-plans-need>{COPY.needs}</p>
            {me.on && <button type="button" disabled={busy} onClick={() => void run(saveMyPlanSettings(client, false, me.weekLimits), true)} className={plain}>{COPY.switchOff}</button>}
          </>
        ) : (
          <>
            <p className="text-[11px] font-semibold text-[#0F172A] leading-relaxed" data-plans-state={me.on ? 'on' : 'off'}>{me.on ? COPY.on : COPY.off}</p>
            <p className="text-[11px] text-slate-600 leading-relaxed">{COPY.explain}</p>
            {me.contactAllowed && <p className={`${text} font-semibold`} data-plans-approved>{COPY.approved}</p>}
            {me.contactAllowed && me.travel && (
              <div className="space-y-1" data-travel-limit>
                <label className="flex items-center justify-between gap-3 min-h-9">
                  <span className="text-xs font-semibold text-[#0F172A]">{COPY.travelLimit}</span>
                  <input type="number" min={0} max={me.travel.maxKm} step={1} aria-label={COPY.travelLimit} disabled={busy} value={km ?? String(me.travel.tutorMaxKm ?? me.travel.maxKm)}
                    onChange={(e) => { setSaved(false); setKm(e.target.value); }} className="min-h-9 w-20 rounded-lg border border-slate-300 bg-slate-100 text-sm font-bold text-center" />
                </label>
                <p className="text-[11px] text-slate-600">{COPY.travelLimitHelp(me.travel)}</p>
                <button type="button" disabled={busy || km === null || !/^\d{1,3}$/.test(km)} onClick={() => void run(saveMyTravelLimit(client, Number(km)), true).then(() => setKm(null))} className={plain}>{COPY.travelLimitSave}</button>
              </div>
            )}
            <fieldset className="space-y-1">
              <legend className="text-[11px] font-bold text-slate-600 mb-1">{COPY.limits}</legend>
              <p className="text-[11px] text-slate-600">{COPY.limitsHelp}</p>
              {me.weeks.map((w, i) => (
                <label key={w.from} className="flex items-center justify-between gap-3 min-h-9">
                  <span>
                    <span className="block text-xs font-semibold text-[#0F172A]">{COPY.weekLabel(i + 1, w.from)}</span>
                    <span className="block text-[11px] text-slate-600" data-week-room>{COPY.weekRoom(w.booked, w.capacity)}</span>
                  </span>
                  <select aria-label={COPY.weekLabel(i + 1, w.from)} value={limits[i] ?? 3} disabled={busy}
                    onChange={(e) => { setSaved(false); setLimits(limits.map((n, j) => (j === i ? Number(e.target.value) : n))); }}
                    className="min-h-9 w-16 rounded-lg border border-slate-300 bg-slate-100 text-sm font-bold text-center">
                    {[0, 1, 2, 3, 4, 5, 6, 7].map((n) => <option key={n} value={n}>{n}</option>)}
                  </select>
                </label>
              ))}
            </fieldset>
            <p className={`${text} font-semibold`} data-plans-offers>{unchanged ? COPY.offers(me.sizes) : ''}</p>
            {me.agreementVersion && me.priceRand > 0 && (
              <div className="space-y-1" data-tutor-agreement>
                <details className="border border-slate-200 rounded-lg px-3 py-2">
                  <summary className="text-xs font-bold text-[#0F172A] cursor-pointer min-h-6">{COPY.agreementRead}</summary>
                  <ol className="list-decimal pl-5 pt-2 space-y-2 text-[11px] leading-relaxed text-slate-800">
                    {planAgreement(me.priceRand, me.contactAllowed).map((p) => (
                      <li key={p.title}><span className="font-bold">{p.title}</span> {p.contact ? PLAN_COPY.contactForTutor : p.text}{p.after && <span className="block">{p.after}</span>}</li>
                    ))}
                  </ol>
                </details>
                {me.on && me.agreedVersion !== me.agreementVersion ? (
                  <>
                    <p className="text-[11px] font-bold text-amber-800" data-agreement-changed>{COPY.agreementChanged}</p>
                    <button type="button" disabled={busy} onClick={() => void run(saveMyPlanSettings(client, true, me.weekLimits), true)} className={green}>{COPY.agreementAgain}</button>
                  </>
                ) : <p className="text-[11px] text-slate-600" data-agreement-accept>{COPY.agreementAccept}</p>}
              </div>
            )}
            <div className="flex flex-wrap items-center gap-2">
              {me.on ? (
                <>
                  <button type="button" disabled={busy || unchanged} onClick={() => void run(saveMyPlanSettings(client, true, limits), true)} className={green}>{COPY.save}</button>
                  <button type="button" disabled={busy} onClick={() => void run(saveMyPlanSettings(client, false, limits), true)} className={plain}>{COPY.switchOff}</button>
                </>
              ) : (
                <button type="button" disabled={busy} onClick={() => void run(saveMyPlanSettings(client, true, limits), true)} className={green}>{COPY.switchOn}</button>
              )}
              {saved && <span role="status" className="text-[11px] font-bold text-[#15803D]">{COPY.saved}</span>}
            </div>
          </>
        )}
        {problem && !me.requests.some((r) => r.id === problemAt) && <p className="text-[11px] font-bold text-rose-600" role="alert">{problem}</p>}
      </div>
      {plans}
    </div>
  );
};
