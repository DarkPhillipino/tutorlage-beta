import React, { useEffect, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import {
  PLAN_COPY, PLAN_SWITCH_COPY as COPY, answerPlanRequest, fetchMyPlanSettings, saParts, shortDate, type MyPlanSettings, type PlanClient,
} from '../lib/monthlyPlan';

const green = 'min-h-9 px-3 rounded-lg bg-[#15803D] hover:bg-[#166534] text-white text-xs font-bold cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed';
const plain = 'min-h-9 px-3 rounded-lg border border-slate-300 bg-white text-xs font-bold text-[#0F172A] cursor-pointer disabled:opacity-50';
const text = 'text-[11px] text-slate-700 leading-relaxed';
const when = (starts: string[]) => starts.map((s) => `${shortDate(saParts(s).date)} ${saParts(s).time}`).join(', ');

// CUSTOM PACKAGE REQUESTS waiting for this tutor's answer, among "Your bounties" (they were under "Your public page" until 30 Nov 2026). Anything that
// goes wrong on loading shows nothing. `onCount` tells the board how many are shown, so that it can say when there is nothing.
export const PackageRequests: React.FC<{ refreshKey?: number; onCount?: (n: number) => void; client?: PlanClient }> = ({ refreshKey = 0, onCount, client = supabase as unknown as PlanClient }) => {
  const [me, setMe] = useState<MyPlanSettings | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<{ id: string; text: string } | null>(null);

  useEffect(() => {
    let live = true;
    fetchMyPlanSettings(client).then((m) => { if (live && m) setMe(m); });
    return () => {
      live = false;
    };
  }, [client, refreshKey]);

  const count = me?.requests.length ?? 0;
  useEffect(() => { onCount?.(count); }, [count, onCount]);

  if (!me || me.requests.length === 0) return null;

  const answer = async (id: string, accept: boolean) => {
    setBusy(true);
    setProblem(null);
    const result = await answerPlanRequest(client, id, accept);
    if ('problem' in result) setProblem({ id, text: result.problem });
    else setMe(result.settings);
    setBusy(false);
  };

  return (
    <div className="bg-white border border-slate-300 rounded-xl px-3 py-3 space-y-2" data-tutor-requests>
      <p className="text-xs font-extrabold text-[#0F172A]">{COPY.requests}</p>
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
                <button type="button" disabled={busy} onClick={() => void answer(r.id, true)} className={green}>{COPY.accept}</button>
                <button type="button" disabled={busy} onClick={() => void answer(r.id, false)} className={plain}>{COPY.decline}</button>
              </div>
            ) : <p className="text-[11px] font-semibold text-[#15803D]">{COPY.waitingFamily}</p>}
            {problem && problem.id === r.id && <p className="text-[11px] font-bold text-rose-700" role="alert" data-request-problem>{problem.text}</p>}
          </li>
        ))}
      </ul>
    </div>
  );
};
