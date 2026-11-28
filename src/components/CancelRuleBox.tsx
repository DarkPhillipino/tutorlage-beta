import React, { useCallback, useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { supabase } from '../lib/supabaseClient';
import { acceptCurrentPolicies } from '../lib/queries';
import { CANCEL_RULE_SENTENCE, SAME_DAY_COPY, offersCancelRule } from '../lib/cancelRule';

// The cancelling rule beside a booking button (CEO, 28 Nov 2026), and the one-time tick by which a family that already has an account accepts the Terms
// that carry it. Until the family ticks, nothing is booked from that screen; the acceptance is saved before the booking is made, so the booking is
// covered. If the question cannot be asked, no tick is shown and the family stays under the earlier rule (a full refund until the lesson starts).
export function useCancelRule(userId: string | null | undefined) {
  const [needs, setNeeds] = useState(false);
  const [ticked, setTicked] = useState(false);
  const [asked, setAsked] = useState(false); // a booking was tried without the tick

  useEffect(() => {
    if (!userId) return;
    let alive = true;
    void (async () => {
      try {
        const pending = await supabase.rpc('my_pending_acceptances');
        if (alive) setNeeds(offersCancelRule(pending.data));
      } catch {
        if (alive) setNeeds(false);
      }
    })();
    return () => { alive = false; };
  }, [userId]);

  // true = go on and book. false = the box still has to be ticked. Throws if the acceptance could not be saved (the caller shows it; nothing is booked).
  const accept = useCallback(async (): Promise<boolean> => {
    if (!needs) return true;
    if (!ticked) {
      setAsked(true);
      return false;
    }
    await acceptCurrentPolicies();
    setNeeds(false);
    return true;
  }, [needs, ticked]);

  return { needs, ticked, setTicked, asked, accept };
}

export type CancelRule = ReturnType<typeof useCancelRule>;

export const CancelRuleBox: React.FC<{ rule: CancelRule; lessonToday?: boolean; showRule?: boolean }> = ({ rule, lessonToday = false, showRule = true }) => (
  <div className="space-y-2" data-cancel-rule-box>
    {showRule && <p className="text-xs text-slate-700">{CANCEL_RULE_SENTENCE}</p>}
    {lessonToday && <p data-cancel-today className="text-xs font-bold text-[#0F172A]">{SAME_DAY_COPY.today}</p>}
    {rule.needs && (
      <div className="bg-white border border-slate-300 rounded-xl px-3 py-2.5 space-y-1.5" data-accept-cancel-rule>
        <p className="text-xs font-extrabold text-[#0F172A]">{SAME_DAY_COPY.newRule}</p>
        <label className="flex items-start gap-2.5 text-xs text-slate-700 cursor-pointer min-h-11">
          <input type="checkbox" checked={rule.ticked} onChange={(e) => rule.setTicked(e.target.checked)} className="mt-0.5 w-4 h-4 accent-[#15803D] shrink-0" />
          <span className="font-bold">{SAME_DAY_COPY.accept}</span>
        </label>
        <p className="flex flex-wrap gap-x-4 text-xs">
          <Link to="/terms" target="_blank" className="inline-block py-2 font-bold text-[#15803D] underline">{SAME_DAY_COPY.terms}</Link>
          <Link to="/privacy" target="_blank" className="inline-block py-2 font-bold text-[#15803D] underline">{SAME_DAY_COPY.privacy}</Link>
        </p>
        {rule.asked && !rule.ticked && <p role="alert" className="text-xs font-semibold text-rose-700">{SAME_DAY_COPY.needAccept}</p>}
      </div>
    )}
  </div>
);
