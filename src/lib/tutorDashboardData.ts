import { useEffect, useState } from 'react';
import { supabase } from './supabaseClient';
import { fetchAvailableRequests, fetchTutorAvailability, fetchUpcomingTutorSessions } from './queries';
import { useWalletVisible } from './walletHooks';
import { earningsThisMonth, saMonthStart, type EarningLine } from './tutorDashboard';

export interface DashboardFacts {
  // null while unknown (not loaded, or the database could not say): the card then shows a dash, never a made-up number.
  upcomingSessions: number | null;
  activeBounties: number | null;
  earningsRand: number | null;
  hasAvailability: boolean | null;
}

// The four figures on the tutor dashboard, read from the same functions the rest of the app uses. Refreshed every 30 seconds while the tab is open (like the bounty board)
// and whenever `refreshKey` changes (a request was accepted).
export function useDashboardFacts(tutorId: string, refreshKey: number): DashboardFacts & { walletOpen: boolean } {
  const [facts, setFacts] = useState<DashboardFacts>({ upcomingSessions: null, activeBounties: null, earningsRand: null, hasAvailability: null });
  const { visible: walletOpen } = useWalletVisible(tutorId, false);

  useEffect(() => {
    let cancelled = false;
    const load = () => {
      const keep = <K extends keyof DashboardFacts>(key: K) => (value: DashboardFacts[K]) => { if (!cancelled) setFacts((f) => ({ ...f, [key]: value })); };
      fetchUpcomingTutorSessions(tutorId).then((rows) => keep('upcomingSessions')(rows.length)).catch(() => undefined);
      fetchAvailableRequests(tutorId).then((rows) => keep('activeBounties')(rows.length)).catch(() => undefined);
      // If the times cannot be read the list is shown, and its button leads to the page that shows the truth.
      fetchTutorAvailability(tutorId).then((rows) => keep('hasAvailability')(rows.length > 0)).catch(() => keep('hasAvailability')(false));
      if (walletOpen) {
        supabase
          .from('wallet_ledger')
          .select('kind, available_delta, created_at')
          .eq('profile_id', tutorId)
          .in('kind', ['session_credit', 'refund_reversal'])
          .gte('created_at', saMonthStart())
          .then(({ data, error }) => {
            if (error || cancelled) return;
            const lines: EarningLine[] = (data ?? []).map((r) => ({ kind: String(r.kind), availableDelta: Number(r.available_delta) || 0, createdAt: String(r.created_at) }));
            keep('earningsRand')(earningsThisMonth(lines));
          });
      }
    };
    load();
    const timer = window.setInterval(() => { if (document.visibilityState === 'visible') load(); }, 30_000);
    return () => { cancelled = true; window.clearInterval(timer); };
  }, [tutorId, refreshKey, walletOpen]);

  return { ...facts, walletOpen };
}
