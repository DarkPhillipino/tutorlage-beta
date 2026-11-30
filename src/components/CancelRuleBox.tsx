import React, { useEffect, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import { SAME_DAY_COPY, SAME_DAY_TERMS_VERSION, cancelSentence, coveredByRule, offersCancelRule } from '../lib/cancelRule';

// The cancelling rule beside a booking button (CEO, 28 Nov 2026). A change of the Terms is told in the notification bell only: nothing about it, and no
// tick, is shown where a family books or pays (CEO, 30 Nov 2026). The database applies the rule only to an account that has recorded the Terms which
// carry it, so any other account is shown the earlier words. If the questions cannot be asked, the current rule is shown: no money is ever kept without
// the family confirming it at the moment of cancelling.
export function useCancelRule(userId: string | null | undefined) {
  const [earlier, setEarlier] = useState(false);

  useEffect(() => {
    setEarlier(false);
    if (!userId) return;
    let alive = true;
    void (async () => {
      try {
        const pending = await supabase.rpc('my_pending_acceptances');
        if (!offersCancelRule(pending.data)) return;
        // A newer version may be waiting from an account that already accepted one carrying the rule: that account stays covered.
        const accepted = await supabase.from('policy_acceptances').select('version').eq('profile_id', userId).eq('document', 'terms').gte('version', SAME_DAY_TERMS_VERSION).limit(1);
        if (alive && !accepted.error) setEarlier(!coveredByRule(accepted.data));
      } catch {
        // keep the current rule's words
      }
    })();
    return () => { alive = false; };
  }, [userId]);

  return { earlier, sentence: cancelSentence(earlier) };
}

export type CancelRule = ReturnType<typeof useCancelRule>;

export const CancelRuleBox: React.FC<{ rule: CancelRule; lessonToday?: boolean }> = ({ rule, lessonToday = false }) => (
  <div className="space-y-2" data-cancel-rule-box>
    <p className="text-xs text-slate-700">{rule.sentence}</p>
    {lessonToday && !rule.earlier && <p data-cancel-today className="text-xs font-bold text-[#0F172A]">{SAME_DAY_COPY.today}</p>}
  </div>
);
