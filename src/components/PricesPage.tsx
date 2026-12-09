import React, { useEffect, useMemo, useRef, useState } from 'react';
import { ArrowLeft, MapPin, Clock, ChevronDown, ShieldCheck, Search, Loader2, UserX, Tag, X, AlertTriangle, Users, CreditCard, GraduationCap, BookOpen } from 'lucide-react';
import { BookingFormState, PriceLevel, SchoolCurriculum, SuggestionItem } from '../types';
import { fetchTutors, createSessionRequest, fetchPriceLadder, fetchAvailablePriceLevels, fetchSchoolCurricula } from '../lib/queries';
import { fetchNoTutorReason } from '../lib/noTutorQuery';
import type { NoTutorReason } from '../lib/noTutorReason';
import { NoTutorMessage } from './NoTutorMessage';
import {
  CURRICULUM_QUESTION,
  CURRICULUM_REQUIRED,
  NO_TUTOR_FREE_HINT,
  NO_TUTOR_FREE_TITLE,
  curriculumQuestionNeeded,
  describeSchedule,
  requestStartIso,
} from '../lib/requestSchedule';
import { PriceTiers } from './PriceTiers';
import type { LadderRow } from '../lib/ladderCopy';
import { initializePayment } from '../lib/payments';
import { FREE_FOR_NOW_DETAIL, FREE_FOR_NOW_NOTICE } from '../lib/freeSessions';
import { sendMyRequestFree, useFreeSessionsOpen } from '../lib/freeSessionsHooks';
import { sendMyRequestWallet, useCardAllowed, useWalletBalance, useWalletOpenAnswer } from '../lib/walletHooks';
import { CARD_CLOSED_COPY } from '../lib/cardCheckout';
import { WalletRefusal, rand0, shortfall, walletPrice } from '../lib/wallet';
import { quoteForStart, promoQuoteLine, tutorNotCoveredLine } from '../lib/promoCode';
import { RequestPriceBox } from './RequestPriceBox';
import { useRequestPrice } from '../lib/useRequestPrice';
import { REQUEST_PRICE_COPY } from '../lib/requestPrice';
import { usePromoQuote } from '../lib/promoHooks';
import { AddMoneyModal } from './AddMoneyModal';
import { WalletPayBox } from './WalletPayBox';
import { CancelRuleBox, useCancelRule } from './CancelRuleBox';
import { saDay } from '../lib/cancelRule';
import { BankMainCheckout } from './BankMainCheckout';
import { useBankMainWay } from '../lib/walletOnlineHooks';
import { siteUrl } from '../lib/siteUrl';
import { getCurrencySymbol } from '../lib/currencies';
import { formatRate } from '../lib/format';
import { useAuth } from '../lib/AuthContext';
import { getErrorMessage } from '../lib/errors';
import { useAccountStatus } from './AccountGate';
import { COPY } from '../lib/accountRules';
import { KEEP_OR_SWAP_COPY, isAddressedRefusal, windowNote } from '../lib/keepOrSwap';
import { FEATURES, PAYMENTS_NOT_OPEN, PAYMENTS_NOT_OPEN_NOTICE } from '../lib/features';
import { WaitlistPrompt } from './WaitlistPrompt';

interface PricesPageProps {
  // Set when a parent/guardian is booking for one of their learners (7k).
  learner?: { id: string; firstName: string } | null;
  formState: BookingFormState;
  setFormState: React.Dispatch<React.SetStateAction<BookingFormState>>;
  gradeLevel: string; // account-level — see onChangeGradeLevel
  onChangeGradeLevel: () => void;
  // The words on the grade button when no grade is showing (a parent must choose a learner first); default "Set in account".
  gradeSetLabel?: string;
  onBack: () => void;
  onChangeInstitution: () => void;
  onOpenScheduleModal: () => void;
  // The learner chose one of the 16 levels on the ladder shown on the right (17 Oct 2026; it used to be a second page).
  onSelectLevel: (level: PriceLevel) => void;
  selectedLevel: PriceLevel | null;
  onClearLevel: () => void;
  selectedFormat: SuggestionItem | null;
  onClearFormat: () => void;
  // Keep or swap (master 7aa): set when the learner chose "Book {name} again". The request is then addressed to that tutor.
  bookAgain?: { tutorId: string; firstName: string; fromLink?: boolean; hours?: string | null } | null;
  onClearBookAgain?: () => void;
}

export const PricesPage: React.FC<PricesPageProps> = ({
  learner = null,
  formState,
  setFormState,
  gradeLevel,
  onChangeGradeLevel,
  gradeSetLabel = 'Set in account',
  onBack,
  onChangeInstitution,
  onOpenScheduleModal,
  onSelectLevel,
  selectedLevel,
  onClearLevel,
  selectedFormat,
  onClearFormat,
  bookAgain = null,
  onClearBookAgain,
}) => {
  const { user, profile } = useAuth();
  const addressed = !!bookAgain;
  const { isViewOnlyLearner } = useAccountStatus();
  const isGuardian = profile?.role === 'parent';
  // Who the "tell me when a tutor is available" prompt is for: null for a view-only learner, or a parent who has not picked a learner.
  const waitlistLearnerId = isViewOnlyLearner ? null : isGuardian ? (learner?.id ?? null) : (user?.id ?? null);
  const [isSending, setIsSending] = useState(false);
  // A second tap in the same instant (before the button has redrawn as disabled) must not send a second request: the state above is read
  // a render late, this flag is read at once. Cleared only when sending failed, so the person can try again.
  const sendingRef = useRef(false);
  const [sendError, setSendError] = useState<string | null>(null);
  // JOB FIT (25 Nov 2026): set when the database refused the request to the tutor asked for; remembers how the person was paying,
  // so "Send to any available tutor" is one tap.
  const [refused, setRefused] = useState<{ useWallet: boolean } | null>(null);
  const errorRef = useRef<HTMLDivElement>(null);
  useEffect(() => {
    // On a phone the send button is below the message: bring the message into view.
    if (sendError) errorRef.current?.scrollIntoView?.({ block: 'center', behavior: 'smooth' });
  }, [sendError]);
  const [retryCount, setRetryCount] = useState(0);
  const [gradeLevelUnrecognized, setGradeLevelUnrecognized] = useState(false);

  // What the search is actually run against — separate from formState so
  // editing the subject field below doesn't re-query on every keystroke.
  // Only updates when the student re-runs the search (button below), a
  // tier is picked/cleared, or their account-level grade level changes.
  const [appliedSubject, setAppliedSubject] = useState(formState.subject);

  // The curricula the learner's school follows. The question "Which curriculum are you following?" is asked only when there is
  // more than one (CEO, 19 Oct 2026); the answer lives in formState (App clears it when the school changes) and narrows the
  // tutors counted and, later, the tutors who may accept. A lookup that fails or is not there yet means no question.
  const [curricula, setCurricula] = useState<SchoolCurriculum[]>([]);
  useEffect(() => {
    let cancelled = false;
    setCurricula([]);
    fetchSchoolCurricula(formState.institutionId)
      .then((rows) => {
        if (!cancelled) setCurricula(rows);
      })
      .catch((err) => console.error('fetchSchoolCurricula failed:', err));
    return () => {
      cancelled = true;
    };
  }, [formState.institutionId]);
  const needsCurriculum = curriculumQuestionNeeded(curricula);
  const answeredCurriculumId =
    needsCurriculum && curricula.some((c) => c.id === formState.curriculumId) ? formState.curriculumId : null;
  const curriculumUnanswered = needsCurriculum && !answeredCurriculumId;

  // How many tutors can take this request. The database counts tutors approved for the subject, grade and curriculum who are
  // also free for the whole date and length chosen (an instant request counts from now). `noneAtThatTime` is set when nobody is
  // free but tutors do teach this: asked again without the time, so the page can say "no tutor is free at that time" instead of
  // offering the waiting list. If the counts cannot be read the plain tutor search below supplies the number.
  const [counts, setCounts] = useState<
    { status: 'loading' } | { status: 'failed' } | { status: 'ok'; levels: PriceLevel[]; noneAtThatTime: boolean; reason: NoTutorReason | null }
  >({ status: 'loading' });
  const timeKey = formState.scheduleType === 'now' ? 'now' : `${formState.scheduledDate}T${formState.scheduledTime}`;

  useEffect(() => {
    let cancelled = false;
    setCounts({ status: 'loading' });
    const search = { subject: appliedSubject, gradeLevel, institutionId: formState.institutionId, curriculumId: answeredCurriculumId };
    fetchAvailablePriceLevels({
      ...search,
      start: requestStartIso(formState.scheduleType, formState.scheduledDate, formState.scheduledTime),
      hours: formState.durationHours,
    })
      .then(async (levels) => {
        let noneAtThatTime = false;
        let reason: NoTutorReason | null = null;
        if (levels.length === 0) {
          // P5-b: ask the database WHY (no tutor for the subject, all booked, or open at other times). If it cannot answer (the function
          // is not there yet, or the call fails) the page behaves as before: it only tells "nobody at that time" from "nobody at all".
          try {
            reason = await fetchNoTutorReason({
              subject: appliedSubject,
              gradeLevel,
              start: requestStartIso(formState.scheduleType, formState.scheduledDate, formState.scheduledTime),
              hours: formState.durationHours,
            });
          } catch (err) {
            console.error('fetchNoTutorReason failed:', err);
          }
          if (reason) {
            noneAtThatTime = reason.kind === 'other_time' || reason.kind === 'fully_booked';
          } else {
            try {
              noneAtThatTime = (await fetchAvailablePriceLevels(search)).length > 0;
            } catch (err) {
              console.error('fetchAvailablePriceLevels (any time) failed:', err);
            }
          }
        }
        if (!cancelled) setCounts({ status: 'ok', levels, noneAtThatTime, reason });
      })
      .catch((err) => {
        console.error('fetchAvailablePriceLevels failed:', err);
        if (!cancelled) setCounts({ status: 'failed' });
      });
    return () => {
      cancelled = true;
    };
    // The schedule is read through timeKey (it is "now" for an instant request, which must not re-run on every render).
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [appliedSubject, gradeLevel, formState.institutionId, answeredCurriculumId, timeKey, formState.durationHours, retryCount]);

  // The plain tutor search: the unrecognised-grade note, and the number of tutors only if the counts above could not be read.
  const [fallbackCount, setFallbackCount] = useState(0);
  const [fallbackLoading, setFallbackLoading] = useState(true);
  const [fallbackFailed, setFallbackFailed] = useState(false);
  useEffect(() => {
    setFallbackLoading(true);
    setFallbackFailed(false);
    fetchTutors({
      subject: appliedSubject,
      gradeLevel,
      institutionId: formState.institutionId ?? undefined,
    })
      .then(({ tutors, gradeLevelRecognized }) => {
        setFallbackCount(tutors.length);
        setGradeLevelUnrecognized(!gradeLevelRecognized);
      })
      .catch((err) => {
        console.error('fetchTutors failed:', err);
        setFallbackCount(0);
        setFallbackFailed(true);
      })
      .finally(() => setFallbackLoading(false));
  }, [appliedSubject, gradeLevel, retryCount, formState.institutionId]);

  // Every tutor counted at the lowest level is also counted at the others, so the largest count is the number of tutors.
  const countedTutors = counts.status === 'ok' ? counts.levels.reduce((most, l) => Math.max(most, l.tutors), 0) : null;
  const tutorCount = countedTutors ?? fallbackCount;
  const isLoading = counts.status === 'loading' || (counts.status === 'failed' && fallbackLoading);
  const loadError = counts.status === 'failed' && fallbackFailed;
  const noTutorFreeAtThatTime = counts.status === 'ok' && counts.noneAtThatTime;
  const available = useMemo(
    () => (counts.status === 'ok' ? new Map(counts.levels.map((l) => [l.id, l.tutors])) : null),
    [counts],
  );

  // The whole ladder (the visible levels with their minimums, up to 16), read once. If the counts cannot be read the ladder still shows and
  // every level can still be chosen.
  const [ladder, setLadder] = useState<LadderRow[]>([]);
  const [ladderError, setLadderError] = useState(false);
  // The tier whose levels are open on the second price screen (null: the first screen, one card per tier). Kept here so the search and the
  // open tier survive choosing a level and clearing it again (CEO, 9 Dec 2026).
  const [openTierId, setOpenTierId] = useState<number | null>(null);

  useEffect(() => {
    let cancelled = false;
    fetchPriceLadder()
      .then((rows) => {
        if (!cancelled) {
          setLadder(rows);
          setLadderError(rows.length === 0);
        }
      })
      .catch((err) => {
        console.error('fetchPriceLadder failed:', err);
        if (!cancelled) setLadderError(true);
      });
    return () => {
      cancelled = true;
    };
  }, [retryCount]);

  const searchIsStale = formState.subject !== appliedSubject;

  const handleApplySearch = () => {
    setAppliedSubject(formState.subject);
    // A price level was worked out for the old subject (which tutors teach it); choose again for the new one.
    if (selectedLevel) onClearLevel();
  };

  // A pricing tier can't be reached before the search itself is filled out —
  // clicking Search with something missing jumps to the first unfilled
  // field (subject → grade level → institution → curriculum, when asked) instead of proceeding.
  const subjectInputRef = useRef<HTMLInputElement>(null);
  const [missingField, setMissingField] = useState<'subject' | 'gradeLevel' | 'institution' | 'curriculum' | null>(null);

  const handleSearchClick = () => {
    if (!formState.subject.trim()) {
      setMissingField('subject');
      subjectInputRef.current?.focus();
      return;
    }
    if (!gradeLevel.trim()) {
      setMissingField('gradeLevel');
      onChangeGradeLevel();
      return;
    }
    if (!formState.institution.trim()) {
      setMissingField('institution');
      onChangeInstitution();
      return;
    }
    if (curriculumUnanswered) {
      setMissingField('curriculum');
      return;
    }
    setMissingField(null);
    // Search now re-runs the search for what is typed; the ladder of prices is already on the right.
    handleApplySearch();
  };

  // Institution and grade level are both set elsewhere (a modal, and
  // account settings, respectively), not typed here directly — clear the
  // missing-field flag once either is filled, same as the subject input's
  // onChange does for itself above.
  useEffect(() => {
    if (missingField === 'institution' && formState.institution.trim()) {
      setMissingField(null);
    }
    if (missingField === 'gradeLevel' && gradeLevel.trim()) {
      setMissingField(null);
    }
    if (missingField === 'curriculum' && !curriculumUnanswered) {
      setMissingField(null);
    }
  }, [formState.institution, gradeLevel, missingField, curriculumUnanswered]);

  // A tier is required before Send Request can charge anything real. The
  // amount shown here is for display only — the database sets the real
  // price on insert (guard_session_request_insert: price x length), and the
  // payments server charges that stored amount, never a number sent from the browser.
  // FREE SESSIONS (CEO, 2 Nov 2026): when the database switch is on, a request is sent without a card check and nobody is charged.
  const freeOpen = useFreeSessionsOpen();
  const durationHours = formState.durationHours;
  // The tutor's own price on a request to them, and a price the family names (nothing while switched off: the level price). The database decides on insert.
  const priceChoice = useRequestPrice(selectedLevel?.id, bookAgain?.tutorId ?? null);
  const namedPrice = typeof priceChoice.named === 'number' ? priceChoice.named : null;
  const hourPrice = selectedLevel ? namedPrice ?? priceChoice.options?.tutorPrice ?? selectedLevel.price : 0;
  const chargedAmount = selectedLevel ? hourPrice * durationHours : null;

  // WALLET (CEO, 2 Nov 2026): when the database switch is on (free sessions win while they are on) and the request is in rand, the request is paid
  // from the learner's or parent's wallet instead of a card: enough money -> "Pay R180 from your wallet" (the price goes on hold); not enough ->
  // the balance, what is missing and "Add money". Every doubt (switch off, an error, an old database) means the wallet is closed and nothing here shows.
  const walletOpenAnswer = useWalletOpenAnswer();
  const walletOpen = walletOpenAnswer === true;
  // 10 Nov 2026 (CEO, Paystack demos): the CARD is the main payment again; the wallet sits behind a collapsed "See more" under it and opens only when pressed.
  const walletAvailable = walletOpen && !freeOpen && selectedLevel?.currencyCode.trim() === 'ZAR';
  const [showWallet, setShowWallet] = useState(false);
  // THE BANK AS THE MAIN WAY (CEO, 12 Nov 2026, Option A; rule: decideMainWay in src/lib/walletOnline.ts): when the wallet is available here, the database lets THIS
  // person use the bank choice (wallet_online_available(): mode `on`, or mode `staff` and they are listed) and the Worker says online payments are set up, the page
  // leads with the wallet and the bank (BankMainCheckout) and folds the card under "Pay with a card instead". Any doubt leaves the card as the main way, exactly as
  // before (the 10 Nov rule). The "Test mode" note for the bank follows the Worker's own `test` answer; the card's Paystack note stays with the card.
  const bank = useBankMainWay(walletAvailable);
  const bankMain = walletAvailable && bank.bankIsMain;
  // THE CARD ALLOWLIST (CEO, 16 Nov 2026): the Paystack TEST card is for the review accounts and the CEO's own sign-in only (database: card_checkout_available; the
  // Worker refuses everyone else too, so this only decides what is SHOWN). For everyone else the wallet and the bank transfer are the main way and no card, no
  // Paystack wording and no test-card note appears anywhere on this page. Until the database answers nothing of the card is shown; any doubt is "no".
  // A free request (switch on) involves no card at all, so it is never held back by this.
  const cardAnswer = useCardAllowed(!freeOpen);
  const cardClosed = !freeOpen && cardAnswer !== 'yes';
  const walletMode = walletAvailable && (showWallet || bankMain || cardClosed);
  const wallet = useWalletBalance(user?.id, walletMode);
  const [addMoneyOpen, setAddMoneyOpen] = useState(false);
  // The cancelling rule (CEO, 28 Nov 2026): shown beside the pay button; a family that has not yet accepted the Terms that carry it ticks once, here.
  const cancelRule = useCancelRule(freeOpen ? null : user?.id);
  const price = chargedAmount === null ? 0 : walletPrice(chargedAmount);
  // PROMO CODES (CEO, 5 Nov 2026): a parent whose account carries a code, with lessons left, pays 10 percent less on their first 3 lessons. The database
  // works the price out (my_promo_quote) with the same arithmetic it uses to put the money on hold; the tutor's pay does not change. Shown before sending:
  // "10% code applied: R252 (lesson 1 of 3)". Wallet payments only; every doubt (no code, an old database, an error) means the full price.
  const quoted = usePromoQuote(walletMode && namedPrice === null, price, 0, bookAgain?.tutorId); // no discount code comes off a named price
  const promo = quoteForStart(quoted, formState.scheduleType !== 'now' && formState.scheduledDate && formState.scheduledTime ? requestStartIso('scheduled', formState.scheduledDate, formState.scheduledTime) : null);
  const payPrice = promo ? promo.payRand : price;
  const blocked = promo?.tutorCovered === false ? tutorNotCoveredLine(bookAgain?.firstName) : null;
  const walletEnough = walletMode && wallet.state.status === 'ready' && !blocked && (payPrice > 0 || !!promo) && wallet.state.available >= payPrice;

  // Creates the request (payment_status 'initiated', invisible to tutors),
  // then hands off to Paystack's hosted checkout for the R1 card check that
  // saves the card (backlog 7a). The server, not this page, confirms it with
  // Paystack on /payment/callback and the database makes the request visible
  // to tutors. The price is charged only when a tutor accepts.
  // `toAnyone`: the one tap after a refusal. The same request, not addressed to anyone.
  const handleSendRequest = async (useWallet = false, toAnyone = false) => {
    if (PAYMENTS_NOT_OPEN && !freeOpen && !useWallet) return;
    if (useWallet && !(walletMode && walletEnough)) return;
    if (sendingRef.current) return;
    // The card allowlist: the screen shows no card to this person, and the handler refuses it too (the Worker is the real lock).
    if (!useWallet && cardClosed) return;
    if (!user?.email || !selectedLevel || chargedAmount === null) return;
    if (isGuardian && !learner) return;
    // Found 16 Oct 2026: the request used the subject last SEARCHED (appliedSubject), while the box on this page shows the
    // subject last TYPED. Typing a new subject after choosing a price and then sending sent the old one (a parent who typed
    // Life Sciences got English on the tutor's side). Never send while the two differ.
    if (searchIsStale) {
      setSendError(
        `The subject box says "${formState.subject.trim() || 'any subject'}" but this request is for "${appliedSubject.trim() || 'any subject'}". ` +
          `Press "Update results" on the left, choose a price again, then send.`,
      );
      return;
    }
    if (curriculumUnanswered) {
      setMissingField('curriculum');
      setSendError(CURRICULUM_REQUIRED);
      return;
    }
    // something typed in the price box that cannot be sent: never send the full price in its place
    if (priceChoice.named === 'wrong' && priceChoice.options) {
      setSendError(REQUEST_PRICE_COPY.wrong(priceChoice.options.min, priceChoice.options.max));
      return;
    }
    setSendError(null);
    setRefused(null);
    if (toAnyone) onClearBookAgain?.();
    sendingRef.current = true;
    setIsSending(true);
    try {
      const reference = crypto.randomUUID();

      const created = await createSessionRequest({
        // A guardian books for their learner and pays with their own email.
        studentId: learner?.id ?? user.id,
        requestedById: user.id,
        subjectName: appliedSubject,
        gradeLevel,
        minSubTierId: selectedLevel.id,
        institutionId: formState.institutionId,
        scheduleType: formState.scheduleType,
        scheduledDate: formState.scheduledDate,
        scheduledTime: formState.scheduledTime,
        durationHours,
        curriculumId: answeredCurriculumId,
        paystackReference: reference,
        // "Book again": addressed to a tutor the learner has had; the database checks it and says why if it refuses.
        requestedTutorId: toAnyone ? null : (bookAgain?.tutorId ?? null),
        familyPriceRand: namedPrice,
      });

      // `&request=<id>` in the confirmation address only says WHICH of the payer's own requests that page should watch (the database decides whether it is theirs).
      if (freeOpen) {
        // No card check: the database makes the request visible to tutors, and the confirmation page says so.
        await sendMyRequestFree(created.id);
        window.location.href = siteUrl(`/payment/callback?free=1&request=${created.id}`);
        return;
      }

      if (useWallet) {
        // The price goes on hold in the wallet and the request becomes visible to tutors; no card is involved.
        await sendMyRequestWallet(created.id);
        window.location.href = siteUrl(`/payment/callback?wallet=1&request=${created.id}`);
        return;
      }

      const { authorizationUrl } = await initializePayment(reference);

      window.location.href = authorizationUrl;
    } catch (e) {
      const message = getErrorMessage(e, useWallet ? 'Could not send your request from your credit.' : 'Could not start the card check.');
      setSendError(message);
      if (bookAgain && !toAnyone && isAddressedRefusal(message)) setRefused({ useWallet });
      // The wallet changed under us (money spent elsewhere): read it again so the page shows the real shortfall.
      if (e instanceof WalletRefusal) wallet.reload();
      sendingRef.current = false;
      setIsSending(false);
    }
  };

  // A refusal belongs to what was asked for: changing the time, length, subject, level or tutor clears it.
  useEffect(() => {
    setSendError(null);
    setRefused(null);
  }, [timeKey, formState.durationHours, appliedSubject, gradeLevel, formState.institutionId, answeredCurriculumId, selectedLevel?.id, bookAgain?.tutorId, priceChoice.text]);
  // Is there another tutor to send it to? Counted by the database for this subject, grade, time and level.
  const othersCanTake = !!selectedLevel && (available?.get(selectedLevel.id) ?? 0) > 0;

  // The pieces of the payment part that are used in BOTH layouts: the card as the main way (as before) and the card folded under the bank (BankMainCheckout).
  const cardNote = (
    <p data-test-mode className="text-[11px] font-bold text-amber-800 bg-amber-50 border border-amber-200 rounded-lg px-3 py-2 mb-4 max-w-sm">
      Test mode: use a Paystack test card. No real money is taken.
    </p>
  );
  const staleNote = searchIsStale ? (
    <p className="text-[11px] font-semibold text-amber-700 mb-3 max-w-sm">
      You changed the subject to "{formState.subject.trim() || 'any subject'}", but this request is for "{appliedSubject.trim() || 'any subject'}".
      Press "Update results" on the left, then choose a price again.
    </p>
  ) : null;
  const notOpenNotice = PAYMENTS_NOT_OPEN && !freeOpen && (
    <p role="status" data-payments-not-open className="text-xs font-bold text-amber-800 bg-amber-50 border border-amber-200 rounded-xl px-4 py-3 mb-3 max-w-sm">
      {PAYMENTS_NOT_OPEN_NOTICE}
    </p>
  );
  const cardButton = (
    <button
      onClick={() => handleSendRequest(false)}
      disabled={isSending || (PAYMENTS_NOT_OPEN && !freeOpen)}
      className="px-6 py-3 bg-[#15803D] hover:bg-[#166534] disabled:opacity-60 text-white text-sm font-bold rounded-xl transition-all shadow-xs cursor-pointer"
    >
      {isSending
        ? (freeOpen ? 'Sending your request…' : 'Redirecting to secure checkout…')
        : `${freeOpen ? 'Send request' : 'Save card & send request'}${bookAgain ? ` to ${bookAgain.firstName}` : ''}${learner ? ` for ${learner.firstName}` : ''}`}
    </button>
  );

  // What to tell the student when the search came back empty — distinguishes
  // "the platform genuinely has no approved tutors yet" from "your subject/grade
  // level/tier just didn't match anyone," which used to collapse into the
  // same misleading "no tutors have registered" message regardless of cause.
  // 17 Oct 2026 (CEO: "stop telling people they cant pick the tutors"): the lines about not picking the tutor and about the first
  // to accept being matched are gone from this page. "Approved" stays: a tutor who has signed up but not been approved is hidden.
  const hasSearchFilter = !!appliedSubject.trim() || !!gradeLevel.trim();
  const noTutorsMessage = hasSearchFilter
    ? `No approved tutor teaches "${appliedSubject || 'any subject'}" (${gradeLevel || 'any grade level'}) yet. Try a different subject or check back soon.`
    : 'No approved tutors are on Tutorlage yet — check back soon.';

  return (
    <div className="grid grid-cols-1 lg:grid-cols-12 gap-8 items-start">

      {/* Left Column: Search Card. P5-a (21 Nov 2026): sticky from lg up on a window tall enough to show all of it (src/index.css, sticky-when-tall). PM line 151, fault 2: no scroll box of its own, and the form is made short enough that Search shows on a 585 px high window; stacked below lg as before. */}
      <div className="lg:col-span-4 w-full lg:w-auto sticky-when-tall">
        <div className="bg-white rounded-2xl p-6 lg:p-4 shadow-sm border border-slate-200/80">

          {/* PM line 151 follow-up: from lg the heading and "Back to search" share one line (Back on the right; the markup order is unchanged). */}
          <div className="lg:flex lg:flex-row-reverse lg:items-center lg:justify-between lg:gap-2 lg:mb-2">
            <button
              onClick={onBack}
              className="inline-flex items-center space-x-1.5 text-sm lg:text-xs font-bold text-slate-600 hover:text-[#0F172A] py-2.5 lg:py-1 mb-4 lg:mb-0 cursor-pointer"
            >
              <ArrowLeft className="w-4 h-4" />
              <span>Back to search</span>
            </button>

            <h1 className="text-2xl sm:text-3xl lg:text-lg font-extrabold text-[#0F172A] tracking-tight mb-6 lg:mb-0">
              Send a tutoring request
            </h1>
          </div>

          {/* Keep or swap: this request goes to a tutor the learner has had, with up to 48 hours to accept. */}
          {bookAgain && (
            <div className="mb-6 lg:mb-2 px-4 py-3 lg:py-2 rounded-xl bg-emerald-50 border border-emerald-200 space-y-1.5 lg:space-y-0.5">
              <div className="text-xs font-bold text-[#15803D]">{bookAgain.fromLink ? KEEP_OR_SWAP_COPY.bannerFromLink(bookAgain.firstName) : KEEP_OR_SWAP_COPY.bannerBookAgain(bookAgain.firstName)}</div>
              {bookAgain.hours && (
                <p data-tutor-hours className="text-[11px] font-semibold text-[#0F172A]">{KEEP_OR_SWAP_COPY.bannerHours(bookAgain.firstName, bookAgain.hours)}</p>
              )}
              <p className="text-[11px] text-slate-600">{windowNote(bookAgain.firstName, formState.scheduleType)}</p>
              {onClearBookAgain && (
                <button type="button" onClick={onClearBookAgain} className="text-[11px] font-bold text-slate-600 hover:underline cursor-pointer">
                  {KEEP_OR_SWAP_COPY.bannerClear(bookAgain.firstName)}
                </button>
              )}
            </div>
          )}

          {/* The chosen level and the chosen format: two small pills on one line from lg (they were two boxes under each other). */}
          <div className="lg:flex lg:flex-wrap lg:gap-2 lg:mb-2">
            {selectedLevel && (
              <div className="mb-6 lg:mb-0 flex items-center justify-between gap-2 px-4 lg:px-3 py-3 lg:py-1 rounded-xl bg-[#0F172A] text-white lg:min-w-0">
                <div className="flex items-center space-x-2 min-w-0">
                  <Tag className="w-4 h-4 text-emerald-400 shrink-0 lg:hidden" aria-hidden="true" />
                  <div className="min-w-0">
                    <div className="text-xs font-bold truncate">
                      {getCurrencySymbol(selectedLevel.currencyCode)}{formatRate(hourPrice)} / hr · {selectedLevel.tierName}
                    </div>
                  </div>
                </div>
                <button
                  type="button"
                  onClick={onClearLevel}
                  className="p-1 rounded-full hover:bg-slate-800 text-slate-400 hover:text-white transition-colors cursor-pointer shrink-0"
                  aria-label="Clear price level"
                >
                  <X className="w-4 h-4" />
                </button>
              </div>
            )}

            {selectedFormat && (
              <div className="mb-6 lg:mb-0 flex items-center justify-between gap-2 px-4 lg:px-3 py-3 lg:py-1 rounded-xl bg-emerald-50 border border-emerald-200 lg:min-w-0">
                <div className="flex items-center space-x-2 min-w-0">
                  <Tag className="w-4 h-4 text-[#15803D] shrink-0 lg:hidden" aria-hidden="true" />
                  <div className="min-w-0">
                    <div className="text-xs font-bold text-[#0F172A] truncate" title="Preferred format — doesn't narrow results yet">{selectedFormat.title}</div>
                    <div className="text-[10px] text-slate-500 lg:sr-only">Preferred format — doesn't narrow results yet</div>
                  </div>
                </div>
                <button
                  type="button"
                  onClick={onClearFormat}
                  className="p-1 rounded-full hover:bg-emerald-100 text-slate-400 hover:text-[#15803D] transition-colors cursor-pointer shrink-0"
                  aria-label="Clear preferred format"
                >
                  <X className="w-4 h-4" />
                </button>
              </div>
            )}
          </div>

          {selectedLevel && <RequestPriceBox options={priceChoice.options} text={priceChoice.text} tutorName={bookAgain?.firstName} onText={priceChoice.setText} />}

          <div className="space-y-3 lg:space-y-2 mb-6 lg:mb-2">
            {/* Subject field */}
            <div className={`relative flex items-center bg-slate-100 rounded-xl px-4 py-3.5 lg:py-1.5 border transition-all focus-within:border-[#15803D] focus-within:bg-white focus-within:ring-2 focus-within:ring-[#15803D]/20 ${missingField === 'subject' ? 'border-rose-400 ring-2 ring-rose-200' : 'border-transparent'}`}>
              <div className="mr-3 w-2.5 h-2.5 rounded-full bg-[#0F172A] ring-4 ring-slate-200 shrink-0" />
              <input
                ref={subjectInputRef}
                type="text"
                value={formState.subject}
                onChange={(e) => {
                  setFormState(prev => ({ ...prev, subject: e.target.value }));
                  if (missingField === 'subject') setMissingField(null);
                }}
                placeholder="Subject or skill"
                className="w-full bg-transparent text-[#0F172A] placeholder-slate-500 text-sm font-semibold focus:outline-none"
              />
            </div>
            {missingField === 'subject' && (
              <p className="text-xs font-semibold text-rose-600 -mt-2">Enter a subject to start searching.</p>
            )}

            {/* Grade level — account-level info, not re-entered per search */}
            <div className={`flex items-center bg-slate-100 rounded-xl px-4 py-3.5 lg:py-1.5 border ${missingField === 'gradeLevel' ? 'border-rose-400 ring-2 ring-rose-200' : 'border-transparent'}`}>
              <GraduationCap className="w-4 h-4 mr-2 text-[#0F172A] shrink-0" />
              <span className="flex-1 text-[#0F172A] text-sm font-semibold truncate">
                {gradeLevel || 'Grade level not set'}
              </span>
              <button
                type="button"
                onClick={onChangeGradeLevel}
                className="py-2.5 -my-2.5 text-xs font-bold text-[#15803D] hover:underline shrink-0 ml-2 cursor-pointer"
              >
                {gradeLevel ? 'Change' : gradeSetLabel}
              </button>
            </div>
            {missingField === 'gradeLevel' && (
              <p className="text-xs font-semibold text-rose-600 -mt-2">Set the grade level to start searching.</p>
            )}

            {searchIsStale && (
              <button
                type="button"
                onClick={handleApplySearch}
                className="w-full flex items-center justify-center space-x-2 py-2.5 rounded-xl bg-[#0F172A] hover:bg-slate-800 text-white text-xs font-bold transition-all cursor-pointer"
              >
                <Search className="w-3.5 h-3.5" />
                <span>Update results for "{formState.subject || 'any subject'}"</span>
              </button>
            )}
          </div>

          {/* Institution row */}
          <div className={`flex items-center justify-between px-4 py-3.5 lg:py-1.5 rounded-xl bg-slate-100 mb-1 border ${missingField === 'institution' ? 'border-rose-400 ring-2 ring-rose-200' : 'border-transparent'}`}>
            <div className="flex items-center text-sm text-[#0F172A] font-semibold min-w-0">
              <MapPin className="w-4 h-4 mr-1.5 text-[#15803D] shrink-0" />
              <span className="break-words min-w-0">{formState.institution || 'Select your institution'}</span>
            </div>
            <button
              type="button"
              onClick={onChangeInstitution}
              className="py-2.5 -my-2.5 text-xs font-bold text-[#15803D] hover:underline shrink-0 ml-2 cursor-pointer"
            >
              Change
            </button>
          </div>
          {missingField === 'institution' && (
            <p className="text-xs font-semibold text-rose-600 mb-2">Select your institution to start searching.</p>
          )}

          {/* Only a learner whose school follows more than one curriculum is asked which one (CEO, 19 Oct 2026). */}
          {needsCurriculum && (
            <>
              <div className={`flex items-center px-4 py-3.5 rounded-xl bg-slate-100 mt-3 mb-1 border ${missingField === 'curriculum' ? 'border-rose-400 ring-2 ring-rose-200' : 'border-transparent'}`}>
                <BookOpen className="w-4 h-4 mr-1.5 text-[#15803D] shrink-0" />
                <select
                  value={answeredCurriculumId ?? ''}
                  onChange={(e) => setFormState((prev) => ({ ...prev, curriculumId: e.target.value || null }))}
                  aria-label={CURRICULUM_QUESTION}
                  className="w-full bg-transparent text-[#0F172A] text-sm font-semibold focus:outline-none cursor-pointer"
                >
                  <option value="">{CURRICULUM_QUESTION}</option>
                  {curricula.map((c) => (
                    <option key={c.id} value={c.id}>{c.name}</option>
                  ))}
                </select>
              </div>
              {missingField === 'curriculum' && (
                <p className="text-xs font-semibold text-rose-600 mb-2">{CURRICULUM_REQUIRED}</p>
              )}
            </>
          )}

          {/* Schedule button */}
          <button
            type="button"
            onClick={onOpenScheduleModal}
            className="w-full flex items-center justify-between px-4 py-3.5 lg:py-1.5 rounded-xl bg-slate-100 hover:bg-slate-200/80 mb-6 lg:mb-2 transition-colors cursor-pointer"
          >
            <span className="flex items-center space-x-2.5 text-sm font-semibold text-[#0F172A]">
              <Clock className="w-4 h-4 text-[#0F172A]" />
              <span>{describeSchedule(formState)}</span>
            </span>
            <ChevronDown className="w-4 h-4 text-slate-600" />
          </button>

          <button
            type="button"
            onClick={handleSearchClick}
            className="w-full bg-[#15803D] hover:bg-[#166534] text-white font-bold py-4 lg:py-2.5 px-6 rounded-xl transition-all shadow-md hover:shadow-lg active:scale-[0.99] flex items-center justify-center space-x-2 text-base cursor-pointer"
          >
            <Search className="w-4 h-4" />
            <span>Search</span>
          </button>

        </div>
      </div>

      {/* Right Column: Results */}
      <div className="lg:col-span-8 w-full">
        <div className="bg-white rounded-2xl border border-slate-200/80 shadow-sm overflow-hidden">

          <div className="px-6 py-4 border-b border-slate-200 flex items-center justify-between flex-wrap gap-2">
            <div>
              <h2 className="text-lg font-extrabold text-[#0F172A]">
                {bookAgain
                  ? (bookAgain.fromLink ? KEEP_OR_SWAP_COPY.bannerFromLink(bookAgain.firstName) : KEEP_OR_SWAP_COPY.bannerBookAgain(bookAgain.firstName))
                  : `${tutorCount} tutor${tutorCount === 1 ? '' : 's'} available`}
              </h2>
              <p className="text-xs text-slate-500 mt-0.5">
                Matching for <span className="font-semibold text-[#0F172A]">{appliedSubject || 'any subject'}</span> ({gradeLevel || 'any grade level'})
              </p>
              {gradeLevelUnrecognized && (
                <p className="text-xs text-amber-600 font-semibold mt-1">
                  We don't recognize "{gradeLevel}" as a grade level — showing results for any grade level instead.
                </p>
              )}
            </div>
          </div>

          <div className="p-6 space-y-4 bg-[#FAF7F2]">
            {sendError && (
              <div ref={errorRef} role="alert" className="bg-rose-50 border border-rose-200 rounded-xl px-4 py-3 text-xs font-semibold text-rose-700">
                <div className="flex items-start gap-2">
                  <AlertTriangle className="w-4 h-4 shrink-0 mt-0.5" />
                  <span>{sendError}</span>
                </div>
                {refused && bookAgain && (
                  <div data-addressed-refusal className="mt-2 pl-6">
                    <p className="text-slate-700">{KEEP_OR_SWAP_COPY.refusedNothingHeld}</p>
                    {bookAgain.hours && <p className="mt-1 text-slate-700">{KEEP_OR_SWAP_COPY.bannerHours(bookAgain.firstName, bookAgain.hours)}</p>}
                    {!othersCanTake && counts.status === 'ok' && <p className="mt-1 text-slate-700">{KEEP_OR_SWAP_COPY.refusedNobodyElse}</p>}
                    {/* the tutor's own price does not follow the request to others: say what it costs there before the tap */}
                    {othersCanTake && selectedLevel && namedPrice === null && hourPrice < selectedLevel.price && <p data-anyone-price className="mt-1 text-slate-700">{REQUEST_PRICE_COPY.anyone(selectedLevel.price)}</p>}
                    <div className="mt-3 flex flex-wrap gap-2">
                      <button type="button" onClick={onOpenScheduleModal} className="px-4 py-2.5 rounded-xl bg-[#0F172A] hover:bg-slate-800 text-white text-xs font-bold cursor-pointer">
                        {KEEP_OR_SWAP_COPY.refusedChangeTime}
                      </button>
                      {othersCanTake ? (
                        <button
                          type="button"
                          disabled={isSending}
                          onClick={() => handleSendRequest(refused.useWallet, true)}
                          className="px-4 py-2.5 rounded-xl bg-[#15803D] hover:bg-[#166534] disabled:opacity-60 text-white text-xs font-bold cursor-pointer"
                        >
                          {KEEP_OR_SWAP_COPY.refusedSendToAnyone}
                        </button>
                      ) : onClearBookAgain ? (
                        <button type="button" onClick={onClearBookAgain} className="px-4 py-2.5 rounded-xl bg-white border border-slate-300 text-[#0F172A] text-xs font-bold cursor-pointer">
                          {KEEP_OR_SWAP_COPY.refusedSeeOthers}
                        </button>
                      ) : null}
                    </div>
                  </div>
                )}
              </div>
            )}
            {isLoading && !addressed ? (
              <div className="flex items-center justify-center py-16 text-slate-400">
                <Loader2 className="w-5 h-5 animate-spin mr-2" />
                <span className="text-sm font-semibold">Loading tutors…</span>
              </div>
            ) : loadError && !addressed ? (
              <div className="text-center py-16 px-4">
                <AlertTriangle className="w-8 h-8 text-rose-400 mx-auto mb-2" />
                <p className="text-sm font-bold text-[#0F172A]">Couldn't load tutors</p>
                <p className="text-xs text-slate-500 mt-1">Check your connection and try again.</p>
                <button
                  type="button"
                  onClick={() => setRetryCount((c) => c + 1)}
                  className="mt-3 px-4 py-2 bg-slate-100 hover:bg-slate-200 text-[#0F172A] font-bold text-xs rounded-xl cursor-pointer"
                >
                  Retry
                </button>
              </div>
            ) : tutorCount === 0 && !addressed ? (
              <div className="text-center py-16 px-4">
                <UserX className="w-8 h-8 text-slate-300 mx-auto mb-2" />
                {counts.status === 'ok' && counts.reason && counts.reason.kind !== 'ok' && (counts.reason.kind !== 'other_time' || counts.reason.windows.length > 0) ? (
                  <NoTutorMessage reason={counts.reason} />
                ) : (
                  <>
                    <p className="text-sm font-bold text-[#0F172A]">
                      {noTutorFreeAtThatTime ? NO_TUTOR_FREE_TITLE : 'No tutor can take this request yet'}
                    </p>
                    <p className="text-xs text-slate-500 mt-1 max-w-sm mx-auto">
                      {noTutorFreeAtThatTime ? NO_TUTOR_FREE_HINT : noTutorsMessage}
                    </p>
                  </>
                )}
                {/* Tutors do teach this, they are just busy then: waiting for one to appear would be wrong, so no waiting-list offer. */}
                {!noTutorFreeAtThatTime && FEATURES.tutorWaitlist && waitlistLearnerId && appliedSubject.trim() !== '' && (
                  <WaitlistPrompt
                    learnerId={waitlistLearnerId}
                    subject={appliedSubject}
                    gradeLevel={gradeLevel.trim() === '' ? null : gradeLevel}
                    institutionId={formState.institutionId}
                  />
                )}
              </div>
            ) : !selectedLevel ? (
              <div className="space-y-4">
                {/* No heading and no explanatory line for an ordinary request (CEO, 17 Oct 2026: a consumer finds it obvious and it
                    lowers the chance of a purchase; 19 Oct 2026: the heading above the ladder goes too). Booking someone again
                    keeps its heading and line: they say who the request goes to. */}
                {bookAgain && (
                  <div className="text-left">
                    <h3 className="text-base font-extrabold text-[#0F172A]">{bookAgain.fromLink ? KEEP_OR_SWAP_COPY.bannerFromLink(bookAgain.firstName) : KEEP_OR_SWAP_COPY.bannerBookAgain(bookAgain.firstName)}</h3>
                    <p className="text-xs text-slate-600 mt-1 leading-relaxed">
                      {bookAgain.fromLink
                        ? `This request goes to ${bookAgain.firstName}. Choose the price level: ${bookAgain.firstName} can only take levels up to their own.`
                        : `This request goes to ${bookAgain.firstName}. Choose the price level (the same as last time, or lower, because ${bookAgain.firstName} can only take levels up to their own).`}
                    </p>
                  </div>
                )}
                {ladderError ? (
                  <div className="text-center py-10 px-4">
                    <AlertTriangle className="w-8 h-8 text-rose-400 mx-auto mb-2" />
                    <p className="text-sm font-bold text-[#0F172A]">Couldn't load the price levels</p>
                    <button
                      type="button"
                      onClick={() => {
                        setLadderError(false);
                        setRetryCount((c) => c + 1);
                      }}
                      className="mt-3 px-4 py-2 bg-slate-100 hover:bg-slate-200 text-[#0F172A] font-bold text-xs rounded-xl cursor-pointer"
                    >
                      Retry
                    </button>
                  </div>
                ) : ladder.length === 0 ? (
                  <div className="flex items-center justify-center py-10 text-slate-400">
                    <Loader2 className="w-5 h-5 animate-spin mr-2" />
                    <span className="text-sm font-semibold">Loading price levels…</span>
                  </div>
                ) : (
                  <PriceTiers rows={ladder} available={available} onSelect={onSelectLevel} currencySymbol={getCurrencySymbol} openTierId={openTierId} onOpenTier={setOpenTierId} />
                )}
              </div>
            ) : (
              <div className="bg-white rounded-2xl p-6 border border-slate-200/90 shadow-xs flex flex-col items-center text-center">
                <div className="w-14 h-14 rounded-2xl bg-emerald-50 border border-emerald-200 shadow-xs flex items-center justify-center text-[#15803D] mb-3">
                  <CreditCard className="w-7 h-7" />
                </div>
                <p className="text-sm font-bold text-[#0F172A] mb-1">
                  {bookAgain
                    ? `This request goes to ${bookAgain.firstName}`
                    : `${getCurrencySymbol(selectedLevel.currencyCode)}${formatRate(chargedAmount ?? 0)}`}
                </p>
                {isViewOnlyLearner ? (
                  <p className="text-xs text-slate-600 max-w-sm bg-emerald-50 border border-emerald-200 rounded-xl px-4 py-3">
                    {COPY.viewOnlyLearner}
                  </p>
                ) : isGuardian && !learner ? (
                  <>
                    <p className="text-xs text-slate-500 mb-5 max-w-sm">
                      Choose which of your learners this session is for on the home page, then come back to send the request.
                    </p>
                    <button
                      onClick={onBack}
                      className="px-6 py-3 bg-[#0F172A] hover:bg-slate-800 text-white text-sm font-bold rounded-xl transition-all shadow-xs cursor-pointer"
                    >
                      Choose a learner
                    </button>
                  </>
                ) : (
                  <>
                    {!freeOpen && (
                      <div className="mb-4 max-w-sm text-left">
                        <CancelRuleBox rule={cancelRule} lessonToday={formState.scheduleType === 'now' || formState.scheduledDate === saDay()} />
                      </div>
                    )}
                    {cardClosed ? (
                      cardAnswer === 'loading' || walletOpenAnswer === null ? (
                        <div role="status" data-card-closed-loading className="flex items-center justify-center mb-5 text-slate-400">
                          <Loader2 className="w-4 h-4 animate-spin mr-2" />
                          <span className="text-xs font-semibold">{CARD_CLOSED_COPY.loading}</span>
                        </div>
                      ) : !walletAvailable ? (
                        <p role="status" data-payments-not-open data-card-closed className="text-xs font-bold text-amber-800 bg-amber-50 border border-amber-200 rounded-xl px-4 py-3 mb-3 max-w-sm">
                          {CARD_CLOSED_COPY.nothingOpen}
                        </p>
                      ) : bankMain ? (
                        <BankMainCheckout
                          price={payPrice}
                          promoLine={promo ? promoQuoteLine(promo) : null}
                          state={wallet.state}
                          walletEnough={walletEnough}
                          isSending={isSending}
                          test={bank.test}
                          provider={bank.provider}
                          onAddMoney={() => setAddMoneyOpen(true)}
                          onRetry={wallet.reload}
                          onPayFromWallet={() => handleSendRequest(true)}
                          cardSection={null}
                        >
                          {staleNote}
                        </BankMainCheckout>
                      ) : (
                        <div data-card-closed data-wallet-main className="w-full flex flex-col items-center">
                          {staleNote}
                          <p className="text-sm font-extrabold text-[#0F172A] mb-1">{CARD_CLOSED_COPY.walletHeading}</p>
                          <p className="text-xs text-slate-500 mb-4 max-w-sm">{CARD_CLOSED_COPY.walletHow}</p>
                          <WalletPayBox
                            price={payPrice}
                            promoLine={promo ? promoQuoteLine(promo) : null}
                            state={wallet.state}
                            onAddMoney={() => setAddMoneyOpen(true)}
                            onRetry={wallet.reload}
                          />
                          {walletEnough && (
                            <button
                              onClick={() => handleSendRequest(true)}
                              disabled={isSending}
                              className="px-6 py-3 bg-[#15803D] hover:bg-[#166534] disabled:opacity-60 text-white text-sm font-bold rounded-xl transition-all shadow-xs cursor-pointer"
                            >
                              {isSending ? 'Sending your request…' : `Pay ${rand0(payPrice)} from your credit`}
                            </button>
                          )}
                        </div>
                      )
                    ) : bankMain ? (
                      <BankMainCheckout
                        blocked={blocked}
                        price={payPrice}
                        promoLine={promo ? promoQuoteLine(promo) : null}
                        state={wallet.state}
                        walletEnough={walletEnough}
                        isSending={isSending}
                        test={bank.test}
                        provider={bank.provider}
                        onAddMoney={() => setAddMoneyOpen(true)}
                        onRetry={wallet.reload}
                        onPayFromWallet={() => handleSendRequest(true)}
                        cardSection={<>{cardNote}{notOpenNotice}{cardButton}</>}
                      >
                        {staleNote}
                      </BankMainCheckout>
                    ) : (<>
                    {freeOpen ? (
                      <div role="status" data-free-sessions className="mb-5 max-w-sm">
                        <p className="text-sm font-extrabold text-[#15803D] mb-1">{FREE_FOR_NOW_NOTICE}</p>
                        <p className="text-xs text-slate-500">{FREE_FOR_NOW_DETAIL}</p>
                      </div>
                    ) : (<>{cardNote}</>)}
                    {staleNote}
                    {notOpenNotice}
                    {cardButton}
                    {walletAvailable && (
                      <div className="mt-4 max-w-sm">
                        <button
                          type="button"
                          data-wallet-toggle
                          aria-expanded={showWallet}
                          onClick={() => setShowWallet((v) => !v)}
                          className="text-xs font-bold text-slate-600 hover:text-[#0F172A] cursor-pointer inline-flex items-center gap-1"
                        >
                          See more
                          <svg width="12" height="12" viewBox="0 0 12 12" aria-hidden="true" className={showWallet ? 'rotate-180 transition-transform' : 'transition-transform'}>
                            <path d="M2 4l4 4 4-4" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
                          </svg>
                        </button>
                        {showWallet && (
                          <div className="mt-3">
                            <WalletPayBox
                              price={payPrice}
                              promoLine={promo ? promoQuoteLine(promo) : null}
                              state={wallet.state}
                              onAddMoney={() => setAddMoneyOpen(true)}
                              onRetry={wallet.reload}
                            />
                            {walletEnough && (
                              <button
                                onClick={() => handleSendRequest(true)}
                                disabled={isSending}
                                className="px-6 py-3 bg-[#15803D] hover:bg-[#166534] disabled:opacity-60 text-white text-sm font-bold rounded-xl transition-all shadow-xs cursor-pointer"
                              >
                                {isSending ? 'Sending your request…' : `Pay ${rand0(payPrice)} from your credit`}
                              </button>
                            )}
                          </div>
                        )}
                      </div>
                    )}
                    </>)}
                  </>
                )}
              </div>
            )}
          </div>

        </div>
      </div>

      {/* Add money by bank transfer, from the wallet box above; the box reads the balance again when this closes. */}
      {walletMode && user && (
        <AddMoneyModal
          isOpen={addMoneyOpen}
          onClose={() => {
            setAddMoneyOpen(false);
            wallet.reload();
          }}
          payerId={user.id}
          suggestedRand={wallet.state.status === 'ready' ? shortfall(payPrice, wallet.state.available) : null}
          onChanged={wallet.reload}
          preferOnline={bankMain}
        />
      )}

    </div>
  );
};
