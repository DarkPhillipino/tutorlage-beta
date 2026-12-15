import React, { useEffect, useState } from 'react';
import { Inbox, Check, X, Loader2, AlertCircle, CheckCircle2, Clock, Heart, FileWarning } from 'lucide-react';
import { AvailableSessionRequest, PayoutAccount } from '../types';
import { declineSessionRequest, fetchAvailableRequests, fetchMyPayoutAccount } from '../lib/queries';
import { noteFirstRequestSeen } from '../lib/tutorFunnel';
import { acceptRequest } from '../lib/payments';
import { KEEP_OR_SWAP_COPY, describeKeepOrSwapError } from '../lib/keepOrSwap';
import { clearanceBanner, describeAcceptError, type ClearanceStatus } from '../lib/clearance';
import { fetchMyClearanceStatus } from '../lib/clearanceData';
import { supabase } from '../lib/supabaseClient';
import { type SafeguardingCapabilities, fetchMySafeguardingCapabilities, fetchSafeguardingOn, safeguardingBanner } from '../lib/safeguardingSwitch';
import { getCurrencySymbol } from '../lib/currencies';
import { formatRate } from '../lib/format';
import { formatSaDateTime } from '../lib/saTime';
import { PayoutAccountPanel } from './PayoutAccountPanel';
import { PackageRequests } from './PackageRequests';
import { BOUNTY_COPY, BOUNTY_REFRESH_MS, splitBounties } from '../lib/bounties';
import { PAYMENTS_NOT_OPEN } from '../lib/features';
import { FREE_SESSION_TUTOR_NOTICE } from '../lib/freeSessions';
import { useFreeIds, useFreeSessionsOpen } from '../lib/freeSessionsHooks';
import { useWalletIds } from '../lib/walletHooks';
import { WALLET_COPY, walletTutorShare } from '../lib/wallet';
import { REQUEST_PRICE_COPY } from '../lib/requestPrice';

interface AvailableRequestsQueueProps {
  tutorId: string;
  // Called after a request is accepted and the session is booked, so the page can show the new session straight away.
  onAccepted?: () => void;
}

// The tutor-facing side of anonymous matching: a browsable list of
// unclaimed requests (no student identity shown — that's the whole point,
// see AvailableSessionRequest in types.ts), filtered to ones this tutor is
// actually positioned to take. Accepting one is the only real action here;
// "Not for me" is a local-only dismiss (no DB write) so a tutor isn't
// stuck looking at a request they can't help with for the rest of this
// session — it stays visible to every other tutor and reappears for this
// one on next reload.
//
// Accepting charges the learner's saved card (backlog 7a). The money settles to Tutorlage and the tutor's
// share is credited to their wallet at completion (CEO, 15 Nov 2026), so no bank account is needed to accept.
export const AvailableRequestsQueue: React.FC<AvailableRequestsQueueProps> = ({ tutorId, onAccepted }) => {
  const [requests, setRequests] = useState<AvailableSessionRequest[]>([]);
  const [dismissedIds, setDismissedIds] = useState<Set<string>>(new Set());
  const [isLoading, setIsLoading] = useState(true);
  const [loadError, setLoadError] = useState(false);
  const [retryCount, setRetryCount] = useState(0);
  const [acceptingId, setAcceptingId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<{ kind: 'booked' | 'confirming'; text: string } | null>(null);
  const [payoutAccount, setPayoutAccount] = useState<PayoutAccount | null | undefined>(undefined);
  // Police clearance (migration 20261020180000): null until the database can say, and stays null while that migration is not applied.
  const [clearance, setClearance] = useState<ClearanceStatus | null>(null);
  // Safeguarding switch (PM line 181): ON, the notice comes from the tutor's safeguarding capabilities instead of the police certificate.
  const [safeguarding, setSafeguarding] = useState<{ on: boolean; caps: SafeguardingCapabilities | null }>({ on: false, caps: null });
  // Keep or swap: a request addressed to this tutor is declined (the learner is told; nothing is charged), after a confirm.
  const [confirmDeclineId, setConfirmDeclineId] = useState<string | null>(null);
  // FREE SESSIONS (CEO, 2 Nov 2026): which of these requests are free, so the tutor is told before accepting.
  const freeIds = useFreeIds('request', requests.map((r) => r.id));
  // In free mode Accept works (nothing is charged), so the "payments are not open yet" notice must not show (found 2 Nov 2026).
  const freeOpen = useFreeSessionsOpen();
  // WALLETS (2 Nov 2026): which requests are paid from a wallet (the share is credited to the tutor's wallet when the session is complete).
  const walletIds = useWalletIds('request', requests.map((r) => r.id));
  const [decliningId, setDecliningId] = useState<string | null>(null);
  // The board refreshes while it is open (and the page is in front); the package requests refresh with it.
  const [packages, setPackages] = useState(0);
  const [refreshed, setRefreshed] = useState(0);

  useEffect(() => {
    setIsLoading(true);
    setLoadError(false);
    fetchAvailableRequests(tutorId)
      .then((rows) => {
        if (rows.length > 0) noteFirstRequestSeen();
        setRequests(rows);
      })
      .catch((err) => {
        console.error('fetchAvailableRequests failed:', err);
        setRequests([]);
        setLoadError(true);
      })
      .finally(() => setIsLoading(false));
  }, [tutorId, retryCount]);

  useEffect(() => {
    let live = true;
    const refresh = () => {
      if (document.visibilityState !== 'visible') return;
      fetchAvailableRequests(tutorId)
        .then((rows) => {
          if (!live) return;
          if (rows.length > 0) noteFirstRequestSeen();
          setRequests(rows);
          setLoadError(false);
          setRefreshed((n) => n + 1);
        })
        .catch(() => undefined);   // what is on the screen stays; the next turn tries again
    };
    const timer = window.setInterval(refresh, BOUNTY_REFRESH_MS);
    document.addEventListener('visibilitychange', refresh);
    return () => {
      live = false;
      window.clearInterval(timer);
      document.removeEventListener('visibilitychange', refresh);
    };
  }, [tutorId]);

  // Read again after every refused accept (retryCount), so a certificate added in the meantime lifts the notice.
  useEffect(() => {
    fetchMyClearanceStatus().then(setClearance);
    fetchSafeguardingOn(supabase).then(async (on) => setSafeguarding({ on, caps: on ? await fetchMySafeguardingCapabilities(supabase) : null }));
  }, [tutorId, retryCount]);

  useEffect(() => {
    fetchMyPayoutAccount(tutorId)
      .then(setPayoutAccount)
      .catch((err) => {
        console.error('fetchMyPayoutAccount failed:', err);
        setPayoutAccount(null);
      });
  }, [tutorId]);

  const visibleRequests = requests.filter((r) => !dismissedIds.has(r.id));
  const { yours, board } = splitBounties(visibleRequests);
  // The bank-details box is hidden while payments are not open (CEO, 1 Nov 2026); it returns with payments.
  const needsPayoutAccount = false; // card per booking: a bank account is only needed to withdraw, not to accept (CEO, 15 Nov 2026)
  const banner = safeguarding.on ? safeguardingBanner(safeguarding.caps) : clearanceBanner(clearance);

  const handleAccept = async (request: AvailableSessionRequest) => {
    setError(null);
    setNotice(null);
    setAcceptingId(request.id);
    try {
      const result = await acceptRequest(request.id);
      setRequests((prev) => prev.filter((r) => r.id !== request.id));
      setNotice(
        result.status === 'booked'
          ? { kind: 'booked', text: 'Booked. It is under "Your upcoming sessions" on this page: start the video call from there when it is time.' }
          : { kind: 'confirming', text: result.message },
      );
      if (result.status === 'booked') onAccepted?.();
    } catch (e) {
      // Someone else may have just claimed it — refresh so this tutor
      // isn't left staring at a request that's no longer really available.
      setError(describeAcceptError(e, 'Could not accept that request.'));
      setRetryCount((c) => c + 1);
    } finally {
      setAcceptingId(null);
    }
  };

  const handleDecline = async (request: AvailableSessionRequest) => {
    setError(null);
    setNotice(null);
    setDecliningId(request.id);
    try {
      await declineSessionRequest(request.id);
      setRequests((prev) => prev.filter((r) => r.id !== request.id));
      setConfirmDeclineId(null);
      setNotice({ kind: 'confirming', text: 'Done. The learner has been told, and was not charged.' });
    } catch (e) {
      setError(describeKeepOrSwapError(e));
      setRetryCount((c) => c + 1);
    } finally {
      setDecliningId(null);
    }
  };

  // What the wallet will book for the tutor on this request: the database's exact figure where it gives one, else the whole-rand share as before.
  const walletShare = (r: AvailableSessionRequest) => r.exactShare ?? walletTutorShare(r.chargedAmount, r.tutorPayout ?? 0, r.commissionPct);
  const cents = (n: number) => Math.round(n * 100) / 100;

  const card = (r: AvailableSessionRequest) => {
        const isAccepting = acceptingId === r.id;
        const requestedDate = new Date(r.requestedStart);
        return (
          <div key={r.id} className="bg-white rounded-xl p-3 border border-slate-200">
            <div className="flex items-center justify-between gap-2">
              <div className="min-w-0">
                {r.sentToYou && (
                  <div className="mb-1 inline-flex items-center gap-1 text-[10px] font-bold text-[#15803D] bg-emerald-50 border border-emerald-200 rounded-full px-2 py-0.5">
                    <Heart className="w-3 h-3" /> {KEEP_OR_SWAP_COPY.tutorSentToYou}
                    {r.expiresAt ? ` · open until ${formatSaDateTime(r.expiresAt)}` : ''}
                  </div>
                )}
                <div className="text-xs font-bold text-[#0F172A] truncate">
                  {r.subjectName ?? 'Any subject'}{r.gradeLevel ? ` · ${r.gradeLevel}` : ''}
                </div>
                <div className="text-[10px] text-slate-500 mt-0.5">
                  {formatSaDateTime(requestedDate)} · {r.durationHours}h
                  {r.levelId ? ` · Level ${r.levelId}` : r.tierName ? ` · ${r.tierName}` : ''}
                </div>
                {freeIds.has(r.id) ? (
                  <div data-free-session className="text-[10px] font-bold text-amber-800 bg-amber-50 border border-amber-200 rounded-lg px-2 py-1 mt-1">
                    {FREE_SESSION_TUTOR_NOTICE}
                  </div>
                ) : r.tutorPayout != null && (
                  <div className="text-[10px] font-bold text-[#15803D] mt-0.5">
                    {/* a request carrying the tutor's own discount is always paid from credit: the whole-rand share, less the discount */}
                    You earn {getCurrencySymbol(r.currencyCode)}{formatRate(r.ownDiscountRand ? Math.max(cents(walletShare(r)) - r.ownDiscountRand, 0) : walletIds.has(r.id) ? walletShare(r) : r.tutorPayout)}
                    {!!r.ownDiscountRand && r.ownDiscountRand > walletShare(r) && (
                      <span className="font-semibold text-amber-800" data-own-discount-owed> · {getCurrencySymbol(r.currencyCode)}{formatRate(r.ownDiscountRand - walletShare(r))} of our fee is held from your balance</span>
                    )}
                    {!!r.ownDiscountRand && <span className="font-semibold text-slate-600" data-own-discount> · your code took {getCurrencySymbol(r.currencyCode)}{formatRate(r.ownDiscountRand)} off</span>}
                  </div>
                )}
                {r.familyPriceRand !== undefined && !freeIds.has(r.id) && (
                  <div data-family-price className="text-[10px] font-bold text-[#0F172A] mt-0.5">{REQUEST_PRICE_COPY.tutorSees(r.familyPriceRand)}</div>
                )}
                {walletIds.has(r.id) && !freeIds.has(r.id) && (
                  <div data-wallet-session className="text-[10px] text-slate-500 mt-0.5">{WALLET_COPY.tutorQueueNote}</div>
                )}
              </div>
              <div className="flex items-center gap-1.5 shrink-0">
                <button
                  onClick={() => handleAccept(r)}
                  disabled={isAccepting}
                  className="p-1.5 rounded-full bg-emerald-100 hover:bg-emerald-200 text-[#15803D] transition-colors cursor-pointer disabled:opacity-50"
                  aria-label={`Accept ${r.subjectName ?? 'this'} request`}
                >
                  {isAccepting ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Check className="w-3.5 h-3.5" />}
                </button>
                <button
                  onClick={() => (r.sentToYou ? setConfirmDeclineId(r.id) : setDismissedIds((prev) => new Set(prev).add(r.id)))}
                  disabled={isAccepting || decliningId === r.id}
                  className="p-1.5 rounded-full bg-slate-100 hover:bg-slate-200 text-slate-500 transition-colors cursor-pointer disabled:opacity-50"
                  aria-label={r.sentToYou ? `${KEEP_OR_SWAP_COPY.tutorDecline} — ${r.subjectName ?? 'this'} request` : `Not for me — hide ${r.subjectName ?? 'this'} request`}
                >
                  <X className="w-3.5 h-3.5" />
                </button>
              </div>
            </div>
            {r.sentToYou && confirmDeclineId === r.id && (
              <div className="mt-2 flex flex-wrap items-center gap-2">
                <span className="text-[11px] text-slate-600">{KEEP_OR_SWAP_COPY.tutorDeclineConfirm}</span>
                <button
                  onClick={() => handleDecline(r)}
                  disabled={decliningId === r.id}
                  className="text-[11px] font-bold text-white bg-rose-600 hover:bg-rose-700 disabled:opacity-60 px-2.5 py-1 rounded-lg cursor-pointer"
                >
                  {decliningId === r.id ? 'Saving…' : KEEP_OR_SWAP_COPY.tutorDecline}
                </button>
                <button onClick={() => setConfirmDeclineId(null)} className="text-[11px] font-bold text-slate-600 cursor-pointer">
                  Keep it
                </button>
              </div>
            )}
          </div>
        );
  };

  const heading = (title: string, count: number) => (
    <div className="flex items-center justify-between mb-2">
      <div className="flex items-center gap-1.5">
        <Inbox className="w-3.5 h-3.5 text-[#15803D]" />
        <h2 className="text-[11px] font-bold text-slate-500 uppercase tracking-wider">{title}</h2>
      </div>
      {count > 0 && <span className="text-[10px] font-bold bg-[#15803D] text-white px-2 py-0.5 rounded-full">{count}</span>}
    </div>
  );
  const section = 'bg-[#FAF7F2] rounded-2xl p-4 border border-slate-200';

  return (
    <div className="space-y-4" data-bounty-board>
      {banner && (
        <div
          role="status"
          data-clearance-banner={banner.tone}
          className={`flex items-start gap-1.5 mb-2 text-[11px] font-semibold rounded-lg px-2.5 py-2 ${
            banner.tone === 'stop' ? 'bg-rose-50 border border-rose-200 text-rose-700' : 'bg-amber-50 border border-amber-200 text-amber-800'
          }`}
        >
          <FileWarning className="w-3.5 h-3.5 shrink-0 mt-0.5" />
          <span>{banner.text}</span>
        </div>
      )}

      {needsPayoutAccount && visibleRequests.length > 0 && (
        <div className="mb-2">
          <PayoutAccountPanel tutorId={tutorId} onSaved={setPayoutAccount} />
        </div>
      )}

      {/* Accepting charges the learner's saved card and pays the tutor's share into the bank account, so while payments are
          not open there is nothing a tutor can add here; say so once instead of showing a bank box that is hidden. */}
      {PAYMENTS_NOT_OPEN && !freeOpen && visibleRequests.length > 0 && !visibleRequests.every((r) => walletIds.has(r.id) || freeIds.has(r.id)) && (
        <p role="status" data-payments-not-open-tutor className="mb-2 text-[11px] font-semibold rounded-lg px-2.5 py-2 bg-amber-50 border border-amber-200 text-amber-800">
          Payments are not open yet, so requests cannot be accepted yet. This opens with payments.
        </p>
      )}

      {isLoading ? (
        <div className={`${section} flex items-center justify-center py-8 text-slate-400`}>
          <Loader2 className="w-4 h-4 animate-spin mr-2" />
          <span className="text-xs font-semibold">Loading…</span>
        </div>
      ) : loadError ? (
        <div className={`${section} text-center`}>
          <p className="text-xs font-semibold text-rose-600">Couldn't load available requests.</p>
          <button
            onClick={() => setRetryCount((c) => c + 1)}
            className="mt-2 px-3 py-1.5 bg-slate-100 hover:bg-slate-200 text-[#0F172A] font-bold text-[11px] rounded-lg cursor-pointer"
          >
            Retry
          </button>
        </div>
      ) : (
        <>
          <section className={section} data-your-bounties aria-label={BOUNTY_COPY.yours}>
            {heading(BOUNTY_COPY.yours, yours.length + packages)}
            <div className="space-y-2">
              {yours.map(card)}
              <PackageRequests refreshKey={refreshed + retryCount} onCount={setPackages} />
              {yours.length + packages === 0 && <p className="text-xs text-slate-500 py-1">{BOUNTY_COPY.noneForYou}</p>}
            </div>
          </section>
          <section className={section} data-bounty-open aria-label={BOUNTY_COPY.board}>
            {heading(BOUNTY_COPY.board, board.length)}
            <div className="space-y-2">
              {board.map(card)}
              {board.length === 0 && <p className="text-xs text-slate-500 py-1">{BOUNTY_COPY.noneOpen}</p>}
            </div>
          </section>
        </>
      )}

      {notice && (
        <div className={`flex items-start gap-1.5 mt-2 text-[11px] font-semibold ${notice.kind === 'booked' ? 'text-[#15803D]' : 'text-amber-700'}`}>
          {notice.kind === 'booked' ? <CheckCircle2 className="w-3.5 h-3.5 shrink-0 mt-0.5" /> : <Clock className="w-3.5 h-3.5 shrink-0 mt-0.5" />}
          <span>{notice.text}</span>
        </div>
      )}
      {error && (
        <div className="flex items-start gap-1.5 mt-2 text-[11px] text-rose-600 font-semibold">
          <AlertCircle className="w-3.5 h-3.5 shrink-0 mt-0.5" />
          <span>{error}</span>
        </div>
      )}
    </div>
  );
};
