import React, { useState } from 'react';
import { cancelSession, fetchCancelTerms } from '../lib/queries';
import { SAME_DAY_COPY, isLateRefusal, type CancelTerms } from '../lib/cancelRule';

// The confirm step of a family's "Cancel session" (CEO, 28 Nov 2026), shared by the Sessions page and the request watch card. It asks the database what
// cancelling would return; on the day of the lesson the question says that nothing is refunded, and only that confirmation lets the database keep the
// money. If the question cannot be asked, or the day begins while it is open, the database refuses and cancels nothing, and the no-refund question shows.
// asks = false (the tutor cancelling, who always causes a full refund): nothing is asked.
export function useLateCancel(sessionId: string, asks: boolean) {
  // undefined = still asking; null = the database did not say (ordinary words).
  const [terms, setTerms] = useState<CancelTerms | null | undefined>(null);
  const noRefund = terms?.noRefundNow === true;

  const ask = () => {
    if (!asks) return;
    setTerms(undefined);
    void fetchCancelTerms(sessionId).then(setTerms);
  };

  // Cancels. Throws the database's own sentence when it refuses.
  const cancel = async (): Promise<void> => {
    try {
      if (noRefund) await cancelSession(sessionId, undefined, true);
      else await cancelSession(sessionId);
    } catch (e) {
      if (isLateRefusal(e)) {
        const fresh = await fetchCancelTerms(sessionId);
        setTerms(fresh?.noRefundNow ? fresh : { ruleApplies: true, noRefundNow: true, priceRand: fresh?.priceRand ?? 0 });
      }
      throw e;
    }
  };

  return { terms, noRefund, asking: terms === undefined, ask, cancel };
}

export type LateCancel = ReturnType<typeof useLateCancel>;

// The words above the two buttons. `note` is the screen's ordinary question (what comes back to credit, a free session, a card).
export const LateCancelQuestion: React.FC<{ late: LateCancel; note: string; noteClass?: string }> = ({ late, note, noteClass = 'text-[11px] text-slate-600' }) => {
  if (late.asking) return <span role="status" className={noteClass}>Checking what comes back…</span>;
  if (late.noRefund) {
    return (
      <span role="alert" data-late-cancel className="block basis-full w-full text-xs font-bold text-[#0F172A] bg-rose-50 border border-rose-200 rounded-lg px-2.5 py-2">
        {SAME_DAY_COPY.lateQuestion(late.terms!.priceRand)}
      </span>
    );
  }
  return <span className={noteClass}>{note}{late.terms?.ruleApplies ? ` ${SAME_DAY_COPY.beforeDay}` : ''}</span>;
};
