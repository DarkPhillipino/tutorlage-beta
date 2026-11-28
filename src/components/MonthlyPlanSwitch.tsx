import React, { useEffect, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import { PLAN_SWITCH_COPY as COPY, fetchMyPlanSettings, saveMyPlanSizes, type MyPlanSettings, type PlanClient } from '../lib/monthlyPlan';
import { PLAN_SIZES } from '../lib/publicTutorPage';

const green = 'min-h-9 px-3 rounded-lg bg-[#15803D] hover:bg-[#166534] text-white text-xs font-bold cursor-pointer disabled:opacity-50 disabled:cursor-not-allowed';
const plain = 'min-h-9 px-3 rounded-lg border border-slate-300 bg-white text-xs font-bold text-[#0F172A] cursor-pointer disabled:opacity-50';

// THE TUTOR'S SWITCH FOR MONTHLY PLANS (PM line 91, 28 Nov 2026), under "Your public page". Default off. The tutor switches plans on and ticks the sizes offered.
// Only a page where families book without asking can offer plans; any other tutor is told why. Anything that goes wrong on loading shows nothing.
export const MonthlyPlanSwitch: React.FC<{ client?: PlanClient }> = ({ client = supabase as unknown as PlanClient }) => {
  const [me, setMe] = useState<MyPlanSettings | null>(null);
  const [ticked, setTicked] = useState<number[]>([]);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);

  useEffect(() => {
    let live = true;
    fetchMyPlanSettings(client).then((m) => {
      if (!live) return;
      setMe(m);
      setTicked(m?.sizes ?? []);
    });
    return () => {
      live = false;
    };
  }, [client]);

  if (!me) return null;
  const on = me.sizes.length > 0;
  const unchanged = ticked.join() === me.sizes.join();

  const save = async (sizes: number[]) => {
    setBusy(true);
    setProblem(null);
    setSaved(false);
    const answer = await saveMyPlanSizes(client, sizes);
    if ('problem' in answer) setProblem(answer.problem);
    else {
      setMe(answer.settings);
      setTicked(answer.settings.sizes);
      setSaved(true);
    }
    setBusy(false);
  };

  return (
    <div className="bg-white border border-slate-300 rounded-xl px-3 py-3 space-y-2" data-testid="monthly-plan-switch">
      <p className="text-xs font-extrabold text-[#0F172A]">{COPY.title}</p>
      {!me.booksOnConfirm ? (
        <>
          <p className="text-[11px] text-slate-700 leading-relaxed" data-plans-need>{COPY.needs}</p>
          {on && <button type="button" disabled={busy} onClick={() => void save([])} className={plain}>{COPY.switchOff}</button>}
        </>
      ) : (
        <>
          <p className="text-[11px] font-semibold text-[#0F172A] leading-relaxed" data-plans-state={on ? 'on' : 'off'}>{on ? COPY.on(me.sizes) : COPY.off}</p>
          <p className="text-[11px] text-slate-600 leading-relaxed">{COPY.explain}</p>
          <fieldset className="space-y-1">
            <legend className="text-[11px] font-bold text-slate-600 mb-1">{COPY.choose}</legend>
            {PLAN_SIZES.map((n) => (
              <label key={n} className="flex items-center gap-2 min-h-9 text-xs font-semibold text-[#0F172A] cursor-pointer">
                <input
                  type="checkbox"
                  checked={ticked.includes(n)}
                  disabled={busy}
                  onChange={(e) => {
                    setSaved(false);
                    setTicked(PLAN_SIZES.filter((s) => (s === n ? e.target.checked : ticked.includes(s))));
                  }}
                  className="w-4 h-4 accent-[#15803D]"
                />
                {COPY.size(n)}
              </label>
            ))}
          </fieldset>
          {ticked.length === 0 && <p className="text-[11px] text-slate-600">{COPY.tickOne}</p>}
          <div className="flex flex-wrap items-center gap-2">
            <button type="button" disabled={busy || ticked.length === 0 || (on && unchanged)} onClick={() => void save(ticked)} className={green}>{on ? COPY.save : COPY.switchOn}</button>
            {on && <button type="button" disabled={busy} onClick={() => void save([])} className={plain}>{COPY.switchOff}</button>}
            {saved && <span role="status" className="text-[11px] font-bold text-[#15803D]">{COPY.saved}</span>}
          </div>
        </>
      )}
      {problem && <p className="text-[11px] font-bold text-rose-600" role="alert">{problem}</p>}
    </div>
  );
};
