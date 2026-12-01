import React from 'react';
import { Loader2, AlertTriangle, Wallet } from 'lucide-react';
import { WALLET_COPY, rand0, shortfallSentence } from '../lib/wallet';
import { planShortfallSentence } from '../lib/monthlyPlan';
import type { BalanceState } from '../lib/walletHooks';

interface WalletPayBoxProps {
  // The price of this request in whole rands (what the database will put on hold; with a promo code, the price after the discount).
  price: number;
  // PROMO CODES (CEO, 5 Nov 2026): "10% code applied: R252 (lesson 1 of 3)", shown above the price when a code applies. null = no code applies.
  promoLine?: string | null;
  state: BalanceState;
  onAddMoney: () => void;
  onRetry: () => void;
  // The words on the button that adds money. "Add money" unless the bank is the main way to pay (BankMainCheckout), which says "Add money by bank".
  addLabel?: string;
  // What happens to the held price. On one tutor's booking page it names that tutor.
  heldNote?: string;
  // A booking that is confirmed at once (a tutor's own page): the words speak of a lesson and a booking, not a request.
  booking?: boolean;
  // A monthly plan: the number of lessons the price covers. The words speak of those lessons.
  planLessons?: number;
  withTravel?: boolean; // the price includes the travel of an in-person plan
  blocked?: string | null; // why this cannot be booked whatever the credit (a tutor's discount the tutor cannot cover yet)
}

// The wallet's part of the booking page (CEO, 2 Nov 2026): enough money -> what will happen to it (the button under it says "Pay R180 from
// your wallet"); not enough, or empty -> the balance, how much is missing and the "Add money" button. The request is not created while short.
export const WalletPayBox: React.FC<WalletPayBoxProps> = ({ price, promoLine = null, state, onAddMoney, onRetry, addLabel = 'Add credit', heldNote = WALLET_COPY.heldOnRequest, booking = false, planLessons, withTravel = false, blocked = null }) => {
  if (state.status === 'loading' || state.status === 'closed') {
    return (
      <div role="status" data-wallet-pay className="flex items-center justify-center mb-5 text-slate-400">
        <Loader2 className="w-4 h-4 animate-spin mr-2" />
        <span className="text-xs font-semibold">Checking your credit…</span>
      </div>
    );
  }
  if (state.status === 'error') {
    return (
      <div role="alert" data-wallet-pay className="mb-5 max-w-sm text-center">
        <AlertTriangle className="w-6 h-6 text-rose-400 mx-auto mb-1" />
        <p className="text-xs font-bold text-[#0F172A]">Couldn't check your credit</p>
        <p className="text-[11px] text-slate-500">Check your connection and try again.</p>
        <button type="button" onClick={onRetry} className="mt-2 px-3 py-1.5 bg-slate-100 hover:bg-slate-200 text-[#0F172A] font-bold text-[11px] rounded-lg cursor-pointer">
          Try again
        </button>
      </div>
    );
  }
  const enough = state.available >= price;
  return (
    <div role="status" data-wallet-pay data-wallet-enough={enough ? 'yes' : 'no'} className="mb-5 max-w-sm space-y-2">
      <div className="inline-flex items-center gap-1.5 text-sm font-extrabold text-[#0F172A]">
        <Wallet className="w-4 h-4 text-[#15803D]" />
        Your credit: {rand0(state.available)}
      </div>
      {state.held > 0 && <p className="text-[11px] text-slate-500">{rand0(state.held)} is on hold for your other requests.</p>}
      {promoLine && <p data-promo-applied className="text-xs font-extrabold text-[#15803D]">{promoLine}</p>}
      {blocked ? (
        <p data-discount-blocked className="text-xs font-semibold text-amber-800 bg-amber-50 border border-amber-200 rounded-xl px-3 py-2">{blocked}</p>
      ) : enough && price === 0 ? (
        <p className="text-xs text-slate-600" data-nothing-to-pay>Nothing is taken from your credit for {planLessons ? `these ${planLessons} lessons` : booking ? 'this lesson' : 'this session'}.</p>
      ) : enough ? (
        <>
          <p className="text-xs text-slate-600">
            {planLessons ? `These ${planLessons} lessons${withTravel ? ' and the travel' : ''} are` : booking ? 'This lesson is' : 'This session is'} <span className="font-bold text-[#0F172A]">{rand0(price)}</span>. {planLessons ? 'After booking them' : booking ? 'After booking it' : 'After this request'} you will have {rand0(state.available - price)} available.
          </p>
          <p className="text-[11px] text-slate-500">{heldNote}</p>
        </>
      ) : (
        <>
          <p className="text-xs font-semibold text-amber-800 bg-amber-50 border border-amber-200 rounded-xl px-3 py-2">{planLessons ? planShortfallSentence(planLessons, price, state.available, withTravel) : shortfallSentence(price, state.available)}</p>
          <button
            type="button"
            onClick={onAddMoney}
            className="px-6 py-3 bg-[#0F172A] hover:bg-slate-800 text-white text-sm font-bold rounded-xl transition-all shadow-xs cursor-pointer"
          >
            {addLabel}
          </button>
        </>
      )}
    </div>
  );
};
