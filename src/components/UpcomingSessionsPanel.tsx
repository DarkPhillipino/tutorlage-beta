import React, { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { Calendar, Loader2, AlertTriangle, Video, Star, Check, AlertCircle } from 'lucide-react';
import { StudentSessionDetail, ProblemReason, WaitingRequest } from '../types';
import { fetchStudentSessionDetails, fetchLearnerSessionDetails, fetchMyWaitingRequests, submitReview, cancelWaitingRequest, reportSessionProblem, acknowledgeEarlyEnd } from '../lib/queries';
import { SAME_DAY_COPY } from '../lib/cancelRule';
import { LateCancelQuestion, useLateCancel } from './LateCancel';
import { getCurrencySymbol } from '../lib/currencies';
import { formatRate } from '../lib/format';
import { fetchMyLearners, type LinkedLearner } from '../lib/guardian';
import { getErrorMessage } from '../lib/errors';
import { FEATURES } from '../lib/features';
import { openSessionRoom, sessionRoomWindow } from '../lib/videoRooms';
import { useInPersonLessons } from '../lib/inPersonHooks';
import { InPersonLine } from './InPersonLine';
import { roomOpensAt } from '../lib/sessionTiming';
import { showEarlyEndCheckIn, EARLY_END_QUESTION, EARLY_END_BODY } from '../lib/earlyEnd';
import { formatSaDate, formatSaDateTime } from '../lib/saTime';
import { FREE_CANCEL_NOTE, FREE_SESSION_LEARNER_BADGE, FREE_WAITING_NOTE } from '../lib/freeSessions';
import { useFreeIds } from '../lib/freeSessionsHooks';
import { useWalletIds } from '../lib/walletHooks';
import { WALLET_COPY } from '../lib/wallet';
import type { MyTutor } from '../lib/keepOrSwap';
import { KeepOrSwapChoice } from './KeepOrSwapChoice';
import { AddToCalendarButton } from './AddToCalendarButton';
import { MyTutorsPanel, type BookAgainLearner } from './MyTutorsPanel';
import { LessonReceiptLine, useReceiptLines } from './LessonReceipts';
import { cancelledWords, fetchNotRefunded } from '../lib/cancelRule';
import { supabase } from '../lib/supabaseClient';

interface UpcomingSessionsPanelProps {
  // The signed-in user's id: the learner's own, or the guardian's.
  studentId: string;
  // A parent or guardian sees their learners' sessions instead (backlog 7k).
  isGuardian?: boolean;
  // Keep or swap (master 7aa): "Book again" from My tutors. App.tsx fills in the request page and opens it.
  onBookAgain?: (tutor: MyTutor, learner: BookAgainLearner) => void;
  // The "Sessions & history" page (16 Oct 2026) instead of the account tab: also shows the requests still waiting for a
  // tutor, every completed session (not only the last 30 days) and the cancelled ones.
  page?: boolean;
}

// The "Sessions & History" tab body in ManageAccountModal.tsx: the learner's
// upcoming sessions (with the link to join, once the tutor adds it — backlog
// 7m) and sessions completed in the last 30 days (rate them — item 10: a
// review is what moves the tutor's rating and level). For a guardian, the
// same list across all their learners, each labelled with who it's for; they
// can cancel what they booked, and rating stays with the learner.
export const UpcomingSessionsPanel: React.FC<UpcomingSessionsPanelProps> = ({ studentId, isGuardian = false, onBookAgain, page = false }) => {
  const [sessions, setSessions] = useState<StudentSessionDetail[]>([]);
  const [waiting, setWaiting] = useState<WaitingRequest[]>([]);
  const [learners, setLearners] = useState<LinkedLearner[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [loadError, setLoadError] = useState(false);
  const [retryCount, setRetryCount] = useState(0);
  // FREE SESSIONS (CEO, 2 Nov 2026): which waiting requests and sessions are free, so the screen says so instead of naming a price.
  const freeRequestIds = useFreeIds('request', waiting.map((r) => r.id));
  const freeSessionIds = useFreeIds('session', sessions.map((s) => s.id));
  // WALLETS (2 Nov 2026): which of them were paid from a wallet, so the screen says the price is on hold / that a cancel is refunded as credit.
  const walletRequestIds = useWalletIds('request', waiting.map((r) => r.id));
  const walletSessionIds = useWalletIds('session', sessions.map((s) => s.id));
  // In-person lessons of a monthly plan: the place, and no video call or meeting link.
  const inPerson = useInPersonLessons(sessions.map((s) => s.id));
  // Early end (15 Nov 2026): every 30 seconds the clock moves on and the sessions are read again quietly, so the check-in appears (and goes away
  // if the tutor comes back) without a reload.
  const [clock, setClock] = useState(() => Date.now());

  useEffect(() => {
    const id = window.setInterval(() => {
      if (document.visibilityState === 'hidden') return;
      setClock(Date.now());
      const reload = isGuardian
        ? fetchMyLearners(studentId).then((found) => fetchLearnerSessionDetails(found.map((l) => ({ id: l.id, name: l.firstName })), page))
        : fetchStudentSessionDetails(studentId, page);
      reload.then(setSessions).catch(() => undefined);
    }, 30_000);
    return () => window.clearInterval(id);
  }, [studentId, isGuardian, page]);

  useEffect(() => {
    setIsLoading(true);
    setLoadError(false);
    let learnerNames = new Map<string, string>();
    const load = isGuardian
      ? fetchMyLearners(studentId).then((found) => {
          setLearners(found);
          learnerNames = new Map(found.map((l) => [l.id, l.firstName]));
          return fetchLearnerSessionDetails(found.map((l) => ({ id: l.id, name: l.firstName })), page);
        })
      : fetchStudentSessionDetails(studentId, page);
    load
      .then(async (rows) => {
        // The waiting requests are an extra on the page: if they cannot be read, the sessions still show.
        if (page) {
          try {
            setWaiting(await fetchMyWaitingRequests(studentId, learnerNames));
          } catch (err) {
            console.error('fetchMyWaitingRequests failed:', err);
            setWaiting([]);
          }
        }
        setSessions(rows);
      })
      .catch((err) => {
        console.error('fetchStudentSessionDetails failed:', err);
        setSessions([]);
        setLoadError(true);
      })
      .finally(() => setIsLoading(false));
  }, [studentId, isGuardian, page, retryCount]);

  // Which cancelled lessons kept the money (the history page only).
  const [notRefunded, setNotRefunded] = useState<Set<string>>(new Set());
  const cancelledIds = page ? sessions.filter((s) => s.status === 'cancelled_by_student').map((s) => s.id).join(',') : '';
  useEffect(() => {
    let live = true;
    fetchNotRefunded(supabase, cancelledIds ? cancelledIds.split(',') : []).then((set) => { if (live) setNotRefunded(set); });
    return () => { live = false; };
  }, [cancelledIds]);
  // Who taught, who collected and our fee, per lesson (empty while receipts are off).
  const receipts = useReceiptLines(sessions.map((s) => s.id));

  if (isLoading) {
    return (
      <div className="flex items-center justify-center py-10 text-slate-400">
        <Loader2 className="w-5 h-5 animate-spin mr-2" />
        <span className="text-sm font-semibold">Loading sessions…</span>
      </div>
    );
  }

  if (loadError) {
    return (
      <div className="bg-white rounded-2xl p-6 border border-slate-200 text-center space-y-2">
        <AlertTriangle className="w-8 h-8 text-rose-400 mx-auto" />
        <h4 className="text-sm font-bold text-[#0F172A]">Couldn't load your sessions</h4>
        <p className="text-xs text-slate-500 max-w-xs mx-auto">Check your connection and try again.</p>
        <button
          onClick={() => setRetryCount((c) => c + 1)}
          className="px-4 py-2 bg-slate-100 hover:bg-slate-200 text-[#0F172A] font-bold text-xs rounded-xl cursor-pointer"
        >
          Retry
        </button>
      </div>
    );
  }

  const now = Math.max(Date.now(), clock);
  const upcoming = sessions
    .filter((s) => s.status === 'scheduled' && new Date(s.scheduledStart).getTime() + s.durationHours * 3600_000 > now)
    .sort((a, b) => a.scheduledStart.localeCompare(b.scheduledStart));
  const completed = sessions.filter((s) => s.status === 'completed');
  const cancelled = page ? sessions.filter((s) => s.status === 'cancelled_by_tutor' || s.status === 'cancelled_by_student') : [];
  // A session whose time is over but which the tutor has not marked complete yet (completing it is what opens the rating).
  const finished = page
    ? sessions.filter((s) => s.status === 'scheduled' && new Date(s.scheduledStart).getTime() + s.durationHours * 3600_000 <= now)
    : [];

  // Keep or swap (master 7aa + 7da): the tutors this learner (or each learner of a parent) has had, whatever the date of the
  // last session. Off until FEATURES.keepOrSwap; shows nothing at all if there is nobody yet.
  const myTutorsSection =
    FEATURES.keepOrSwap && onBookAgain ? (
      <div className="space-y-4">
        {isGuardian ? (
          learners
            .filter((l) => l.canBook)
            .map((l) => (
              <MyTutorsPanel
                key={l.id}
                learner={{ id: l.id, firstName: l.firstName, gradeLevel: l.gradeLevel }}
                showLearnerName={learners.length > 1}
                onBookAgain={onBookAgain}
              />
            ))
        ) : (
          <MyTutorsPanel learner={{ id: studentId, firstName: 'You' }} onBookAgain={onBookAgain} />
        )}
      </div>
    ) : null;

  if (upcoming.length === 0 && completed.length === 0 && waiting.length === 0 && cancelled.length === 0 && finished.length === 0) {
    return (
      <div className="space-y-4">
        {myTutorsSection}
        <div className="bg-white rounded-2xl p-6 border border-slate-200 text-center space-y-2">
          <Calendar className="w-8 h-8 text-slate-400 mx-auto" />
          <h4 className="text-sm font-bold text-[#0F172A]">No sessions yet</h4>
          <p className="text-xs text-slate-500 max-w-xs mx-auto">
            {isGuardian
              ? 'When a tutor accepts a request you made for one of your learners, the session and the link to join will appear here.'
              : 'When a tutor accepts your request, the session and the link to join will appear here.'}
          </p>
        </div>
      </div>
    );
  }

  return (
    <div className="space-y-4">
      {myTutorsSection}
      {waiting.length > 0 && (
        <div className="space-y-2">
          <h4 className="text-[11px] font-bold text-slate-500 uppercase tracking-wider">Waiting for a tutor</h4>
          {waiting.map((r) => {
            const start = new Date(r.requestedStart);
            return (
              <div key={r.id} className="bg-white rounded-2xl p-4 border border-amber-200 space-y-1">
                <div className="text-sm font-bold text-[#0F172A]">
                  {r.subjectName ?? 'Tutoring session'}
                  {r.learnerName && <span className="font-semibold text-slate-500"> · for {r.learnerName}</span>}
                </div>
                <div className="text-xs text-slate-500">
                  {formatSaDateTime(start)} · {r.durationHours}h ·{' '}
                  {freeRequestIds.has(r.id) ? FREE_SESSION_LEARNER_BADGE : `${getCurrencySymbol(r.currencyCode)}${formatRate(r.amount)}`}
                </div>
                <p className="text-[11px] text-slate-600">
                  {freeRequestIds.has(r.id)
                    ? FREE_WAITING_NOTE
                    : walletRequestIds.has(r.id)
                    ? WALLET_COPY.waitingNote
                    : "Your request is waiting for a tutor to accept it."}
                </p>
                <CancelSessionControl
                  kind="request"
                  sessionId={r.id}
                  walletNote={
                    freeRequestIds.has(r.id)
                      ? 'Cancel this request? It is a free session, so nothing is charged.'
                      : walletRequestIds.has(r.id)
                      ? WALLET_COPY.cancelRequestNote
                      : 'Cancel this request? You have not been charged.'
                  }
                  onCancelled={() => setRetryCount((c) => c + 1)}
                />
              </div>
            );
          })}
        </div>
      )}
      {upcoming.length > 0 && (
        <div className="space-y-2">
          <h4 className="text-[11px] font-bold text-slate-500 uppercase tracking-wider">Upcoming</h4>
          {upcoming.map((s) => {
            const start = new Date(s.scheduledStart);
            return (
              <div key={s.id} className="bg-white rounded-2xl p-4 border border-slate-200 space-y-2">
                <div className="text-sm font-bold text-[#0F172A]">
                  {s.subjectName ?? 'Tutoring session'} with {s.tutorName}
                  {s.learnerName && <span className="font-semibold text-slate-500"> · for {s.learnerName}</span>}
                </div>
                <div className="text-xs text-slate-500">
                  {formatSaDateTime(start)} · {s.durationHours}h
                  {freeSessionIds.has(s.id) && <span data-free-session className="ml-2 text-[10px] font-bold text-[#15803D] bg-emerald-50 border border-emerald-200 rounded-full px-2 py-0.5">{FREE_SESSION_LEARNER_BADGE}: you won't be charged</span>}
                  {walletSessionIds.has(s.id) && <span data-wallet-session className="ml-2 text-[10px] font-bold text-[#15803D] bg-emerald-50 border border-emerald-200 rounded-full px-2 py-0.5">{WALLET_COPY.sessionBadge}</span>}
                </div>
                <AddToCalendarButton lesson={{ id: s.id, subjectName: s.subjectName, otherName: s.tutorName, scheduledStart: s.scheduledStart, durationHours: s.durationHours, inPerson: inPerson.has(s.id) }} />
                {inPerson.has(s.id) ? <InPersonLine place={inPerson.get(s.id)!} /> : s.meetingUrl ? (
                  <div className="space-y-1">
                    <a
                      href={s.meetingUrl}
                      target="_blank"
                      rel="noopener noreferrer"
                      className="inline-flex items-center gap-1.5 bg-[#15803D] hover:bg-[#166534] text-white text-xs font-bold px-3 py-2 rounded-lg"
                    >
                      <Video className="w-3.5 h-3.5" />
                      Join session
                    </a>
                    {/* Found 16 Oct 2026: a visitor who is not signed in to Google is refused by Google Meet ("You can't join this
                        video call"); the host also has to let a guest in. Say so, so nobody thinks the page is broken. */}
                    {/meet\.google\.com/i.test(s.meetingUrl) && (
                      <p className="text-[11px] text-slate-500">
                        This opens your tutor's Google Meet. Google only lets in people who are signed in to Google, and your tutor may
                        need to let you in once you ask to join.
                      </p>
                    )}
                  </div>
                ) : (
                  <p className="text-[11px] text-slate-500">Your tutor will add the link to join before the session starts.</p>
                )}
                {/* Tutorlage's own video room for this session (master 7bm); off until FEATURES.videoRooms is switched on. */}
                {FEATURES.videoRooms && !inPerson.has(s.id) && (
                  <SessionRoomControl sessionId={s.id} scheduledStart={s.scheduledStart} durationHours={s.durationHours} />
                )}
                {showEarlyEndCheckIn(s, now) && <EarlyEndCheckIn sessionId={s.id} onAnswered={() => setRetryCount((c) => c + 1)} />}
                <div className="flex flex-wrap items-start gap-x-4 gap-y-1">
                  <CancelSessionControl sessionId={s.id} walletNote={walletSessionIds.has(s.id) ? WALLET_COPY.cancelNote : undefined} freeNote={freeSessionIds.has(s.id) ? FREE_CANCEL_NOTE : undefined} onCancelled={() => setRetryCount((c) => c + 1)} />
                  <ReportProblemControl sessionId={s.id} />
                </div>
                <LessonReceiptLine line={receipts.get(s.id)} />
              </div>
            );
          })}
        </div>
      )}

      {completed.length > 0 && (
        <div className="space-y-2">
          <h4 className="text-[11px] font-bold text-slate-500 uppercase tracking-wider">{page ? 'Completed' : 'Recently completed'}</h4>
          {completed.map((s) =>
            isGuardian ? (
              <div key={s.id} className="bg-white rounded-2xl p-4 border border-slate-200 space-y-1">
                <div className="text-sm font-bold text-[#0F172A]">
                  {s.subjectName ?? 'Tutoring session'} with {s.tutorName}
                  {s.learnerName && <span className="font-semibold text-slate-500"> · for {s.learnerName}</span>}
                </div>
                <div className="text-xs text-slate-500">{formatSaDate(s.scheduledStart)}</div>
                <p className="text-[11px] text-slate-500">
                  {s.learnerName ?? 'Your learner'} can rate this session when they sign in.
                </p>
                {FEATURES.keepOrSwap && <KeepOrSwapChoice learnerId={s.learnerId} tutorId={s.tutorId} tutorName={s.tutorName} />}
                <ReportProblemControl sessionId={s.id} />
                <LessonReceiptLine line={receipts.get(s.id)} />
              </div>
            ) : (
              <CompletedSessionCard
                key={s.id}
                session={s}
                receipt={<LessonReceiptLine line={receipts.get(s.id)} />}
                studentId={studentId}
                onReviewed={() => setRetryCount((c) => c + 1)}
              />
            ),
          )}
        </div>
      )}

      {finished.length > 0 && (
        <div className="space-y-2">
          <h4 className="text-[11px] font-bold text-slate-500 uppercase tracking-wider">Finished, not yet marked complete</h4>
          {finished.map((s) => (
            <div key={s.id} className="bg-white rounded-2xl p-4 border border-slate-200 space-y-1">
              <div className="text-sm font-bold text-[#0F172A]">
                {s.subjectName ?? 'Tutoring session'} with {s.tutorName}
                {s.learnerName && <span className="font-semibold text-slate-500"> · for {s.learnerName}</span>}
              </div>
              <div className="text-xs text-slate-500">{formatSaDate(s.scheduledStart)}</div>
              <p className="text-[11px] text-slate-500">When your tutor marks it complete, it moves to Completed and can be rated.</p>
              <ReportProblemControl sessionId={s.id} />
              <LessonReceiptLine line={receipts.get(s.id)} />
            </div>
          ))}
        </div>
      )}

      {cancelled.length > 0 && (
        <div className="space-y-2">
          <h4 className="text-[11px] font-bold text-slate-500 uppercase tracking-wider">Cancelled</h4>
          {cancelled.map((s) => (
            <div key={s.id} className="bg-white rounded-2xl p-4 border border-slate-200 space-y-1">
              <div className="text-sm font-bold text-slate-600">
                {s.subjectName ?? 'Tutoring session'} with {s.tutorName}
                {s.learnerName && <span className="font-semibold text-slate-500"> · for {s.learnerName}</span>}
              </div>
              <div className="text-xs text-slate-500">
                {formatSaDate(s.scheduledStart)} · {cancelledWords(s.status, notRefunded.has(s.id))}
              </div>
              <LessonReceiptLine line={receipts.get(s.id)} />
            </div>
          ))}
        </div>
      )}
    </div>
  );
};

// "Join video room" on a booked session (master 7bm), for the session's learner, the learner's guardian and its tutor
// (also used by TutorSessionsPanel). Only rendered when FEATURES.videoRooms is on. The button appears 15 minutes before
// the start and stays until an hour after the session should have ended; the server applies the same rule and also
// decides who may enter (the session's tutor, its learner and the learner's linked guardian; nobody waits in a lobby).
// It asks the server to find or make the session's room, then goes to /room/<code>, which joins it.
export const SessionRoomControl: React.FC<{ sessionId: string; scheduledStart: string; durationHours: number; isTutor?: boolean }> = ({
  sessionId,
  scheduledStart,
  durationHours,
  isTutor = false,
}) => {
  const navigate = useNavigate();
  const [now, setNow] = useState(() => Date.now());
  const [isOpening, setIsOpening] = useState(false);
  const [error, setError] = useState<string | null>(null);

  // Look again every 30 seconds, so the button appears by itself when the room opens.
  useEffect(() => {
    const id = window.setInterval(() => setNow(Date.now()), 30_000);
    return () => window.clearInterval(id);
  }, []);

  const roomTiming = sessionRoomWindow(scheduledStart, durationHours, now);
  if (roomTiming === 'over') return null;
  if (roomTiming === 'early') {
    return <p className="text-[11px] text-slate-500">The video call opens at {roomOpensAt(scheduledStart)}, 15 minutes before the session starts.</p>;
  }

  const handleOpen = async () => {
    setIsOpening(true);
    setError(null);
    try {
      const { code } = await openSessionRoom(sessionId);
      navigate(`/room/${code}`);
    } catch (e) {
      setError(getErrorMessage(e, 'Could not open the video room.'));
      setIsOpening(false);
    }
  };

  return (
    <div className="space-y-1">
      <button
        onClick={handleOpen}
        disabled={isOpening}
        className="inline-flex items-center gap-1.5 bg-[#15803D] hover:bg-[#166534] disabled:opacity-60 text-white text-xs font-bold px-3 py-2 rounded-lg cursor-pointer"
      >
        {isOpening ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Video className="w-3.5 h-3.5" />}
        {isTutor ? 'Start video call' : 'Join video call'}
      </button>
      {error && (
        <div className="flex items-center gap-1.5 text-[11px] text-rose-600 font-semibold">
          <AlertCircle className="w-3.5 h-3.5 shrink-0" />
          <span>{error}</span>
        </div>
      )}
    </div>
  );
};

// A two-step cancel: first click asks for confirmation, so a stray tap can't
// cancel a booking. The database decides what comes back. For the family (not byTutor) the confirm step asks it first: on the day of the lesson the
// words say that nothing is refunded, and only that confirmation lets the database keep the money (CEO, 28 Nov 2026).
// Also used for a request still waiting for a tutor (kind="request": the id is the request's, the words say request, and
// cancel_waiting_request does the work; a price held in a wallet goes straight back).
export const CancelSessionControl: React.FC<{ sessionId: string; onCancelled: () => void; walletNote?: string; freeNote?: string; kind?: 'session' | 'request'; byTutor?: boolean }> = ({
  sessionId,
  onCancelled,
  walletNote,
  freeNote,
  kind = 'session',
  byTutor = false,
}) => {
  const [isConfirming, setIsConfirming] = useState(false);
  const [isCancelling, setIsCancelling] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const late = useLateCancel(sessionId, kind === 'session' && !byTutor);

  const open = () => {
    setIsConfirming(true);
    setError(null);
    late.ask();
  };

  const handleCancel = async () => {
    setIsCancelling(true);
    setError(null);
    try {
      if (kind === 'request') await cancelWaitingRequest(sessionId);
      else await late.cancel();
      onCancelled();
    } catch (e) {
      setError(getErrorMessage(e, kind === 'request' ? 'Could not cancel this request.' : 'Could not cancel this session.'));
      setIsCancelling(false);
    }
  };
  const note = walletNote ?? freeNote ?? 'Cancel this session? The payment is refunded in full to the card — once Paystack has processed it, it can take up to 10 business days to reach the account.';

  return (
    <div>
      {isConfirming ? (
        <div className="flex flex-wrap items-center gap-2">
          <LateCancelQuestion late={late} note={note} />
          <button
            onClick={handleCancel}
            disabled={isCancelling || late.asking}
            className="text-[11px] font-bold text-white bg-rose-600 hover:bg-rose-700 disabled:opacity-60 px-2.5 py-1 rounded-lg cursor-pointer"
          >
            {isCancelling ? 'Cancelling…' : late.noRefund ? SAME_DAY_COPY.lateYes : 'Yes, cancel'}
          </button>
          <button
            onClick={() => setIsConfirming(false)}
            disabled={isCancelling}
            className="text-[11px] font-bold text-slate-600 px-2.5 py-1 cursor-pointer"
          >
            Keep it
          </button>
        </div>
      ) : (
        <button onClick={open} className="py-2.5 -my-2.5 text-[11px] font-bold text-rose-600 hover:underline cursor-pointer">
          {kind === 'request' ? 'Cancel request' : 'Cancel session'}
        </button>
      )}
      {error && (
        <div className="flex items-center gap-1.5 text-[11px] text-rose-600 font-semibold mt-1">
          <AlertCircle className="w-3.5 h-3.5 shrink-0" />
          <span>{error}</span>
        </div>
      )}
    </div>
  );
};

const PROBLEM_REASONS: { value: ProblemReason; label: string }[] = [
  { value: 'no_show', label: "The other person didn't show up" },
  { value: 'late_arrival', label: 'Started very late' },
  { value: 'technical_issue', label: 'The call or link didn’t work' },
  { value: 'poor_quality', label: 'The session wasn’t what was promised' },
  { value: 'billing_error', label: 'A problem with the payment' },
  { value: 'other', label: 'Something else' },
];

// "Is everything alright?" (CEO, 15 Nov 2026): shown to the learner / parent when the tutor left the call before the session's scheduled end.
// "No, report a problem" opens the existing Report a problem form (an open report stops auto-complete and the tutor's credit).
export const EarlyEndCheckIn: React.FC<{ sessionId: string; onAnswered: () => void }> = ({ sessionId, onAnswered }) => {
  const [answer, setAnswer] = useState<'idle' | 'saving' | 'problem'>('idle');
  const [error, setError] = useState<string | null>(null);
  const allFine = async () => {
    setAnswer('saving');
    setError(null);
    try {
      await acknowledgeEarlyEnd(sessionId);
      onAnswered();
    } catch (e) {
      setError(getErrorMessage(e, 'Could not save your answer. Try again.'));
      setAnswer('idle');
    }
  };
  return (
    <div data-early-end-check-in role="region" aria-label="Is everything alright?" className="space-y-2 bg-amber-50 rounded-xl p-3 border border-amber-200">
      <p className="text-sm font-bold text-[#0F172A]">{EARLY_END_QUESTION}</p>
      <p className="text-xs text-slate-700">{EARLY_END_BODY}</p>
      {answer === 'problem' ? (
        <ReportProblemControl sessionId={sessionId} startOpen />
      ) : (
        <div className="flex flex-wrap gap-2">
          <button onClick={allFine} disabled={answer === 'saving'} className="bg-[#15803D] hover:bg-[#166534] disabled:opacity-60 text-white text-xs font-bold px-3 py-2 rounded-lg cursor-pointer">
            Yes, all fine
          </button>
          <button onClick={() => setAnswer('problem')} className="bg-white border border-slate-300 text-[#0F172A] text-xs font-bold px-3 py-2 rounded-lg cursor-pointer">
            No, report a problem
          </button>
        </div>
      )}
      {error && <p role="alert" className="text-[11px] text-rose-700 font-semibold">{error}</p>}
    </div>
  );
};

// "Report a problem" for the session's learner, the person who booked it, or
// its tutor (backlog 7u). An open report stops the session from completing
// automatically until an admin has looked at it. For anything about a child's
// safety, the safeguarding procedure applies instead of this form.
export const ReportProblemControl: React.FC<{ sessionId: string; startOpen?: boolean }> = ({ sessionId, startOpen = false }) => {
  const [isOpen, setIsOpen] = useState(startOpen);
  const [reason, setReason] = useState<ProblemReason>('no_show');
  const [description, setDescription] = useState('');
  const [isSending, setIsSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [isSent, setIsSent] = useState(false);

  const handleSend = async () => {
    setIsSending(true);
    setError(null);
    try {
      await reportSessionProblem(sessionId, reason, description);
      setIsSent(true);
      setIsOpen(false);
    } catch (e) {
      setError(getErrorMessage(e, 'Could not send your report.'));
    } finally {
      setIsSending(false);
    }
  };

  if (isSent) {
    return (
      <p className="text-[11px] font-semibold text-[#15803D] flex items-center gap-1">
        <Check className="w-3.5 h-3.5" /> Thanks — your report was sent. Tutorlage will be in touch.
      </p>
    );
  }
  if (!isOpen) {
    return (
      <button onClick={() => setIsOpen(true)} className="py-2.5 -my-2.5 text-[11px] font-bold text-slate-500 hover:underline cursor-pointer">
        Report a problem
      </button>
    );
  }
  return (
    <div className="space-y-2 bg-slate-50 rounded-xl p-3 border border-slate-200">
      <select
        value={reason}
        onChange={(e) => setReason(e.target.value as ProblemReason)}
        aria-label="What went wrong"
        className="w-full bg-white rounded-lg px-2.5 py-2 text-xs font-semibold text-[#0F172A] border border-slate-200 focus:outline-none"
      >
        {PROBLEM_REASONS.map((r) => (
          <option key={r.value} value={r.value}>
            {r.label}
          </option>
        ))}
      </select>
      <textarea
        value={description}
        onChange={(e) => setDescription(e.target.value)}
        placeholder="What happened? A sentence or two is enough."
        rows={3}
        maxLength={2000}
        className="w-full bg-white rounded-lg px-2.5 py-2 text-xs text-[#0F172A] border border-slate-200 focus:outline-none"
      />
      {error && (
        <div className="flex items-start gap-1.5 text-[11px] text-rose-600 font-semibold">
          <AlertCircle className="w-3.5 h-3.5 shrink-0 mt-0.5" />
          <span>{error}</span>
        </div>
      )}
      <div className="flex items-center gap-2">
        <button
          onClick={handleSend}
          disabled={isSending || description.trim().length < 10}
          className="bg-[#0F172A] hover:bg-slate-800 disabled:opacity-50 text-white text-[11px] font-bold px-3 py-1.5 rounded-lg cursor-pointer"
        >
          {isSending ? 'Sending…' : 'Send report'}
        </button>
        <button onClick={() => setIsOpen(false)} disabled={isSending} className="text-[11px] font-bold text-slate-600 cursor-pointer">
          Cancel
        </button>
      </div>
    </div>
  );
};

const CompletedSessionCard: React.FC<{
  session: StudentSessionDetail;
  studentId: string;
  onReviewed: () => void;
  receipt?: React.ReactNode;
}> = ({ session, studentId, onReviewed, receipt }) => {
  const [rating, setRating] = useState(0);
  const [comment, setComment] = useState('');
  const [isSaving, setIsSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const handleSubmit = async () => {
    if (rating < 1) {
      setError('Choose a rating from 1 to 5 stars.');
      return;
    }
    setIsSaving(true);
    setError(null);
    try {
      await submitReview({ sessionId: session.id, tutorId: session.tutorId, studentId, rating, comment });
      onReviewed();
    } catch (e) {
      setError(getErrorMessage(e, 'Could not save your rating.'));
      setIsSaving(false);
    }
  };

  const start = new Date(session.scheduledStart);
  return (
    <div className="bg-white rounded-2xl p-4 border border-slate-200 space-y-2">
      <div className="text-sm font-bold text-[#0F172A]">
        {session.subjectName ?? 'Tutoring session'} with {session.tutorName}
      </div>
      <div className="text-xs text-slate-500">{formatSaDate(start)}</div>

      {session.hasReview ? (
        <div className="flex items-center gap-1.5 text-xs font-bold text-[#15803D]">
          <Check className="w-3.5 h-3.5" /> Thanks — you rated this session.
        </div>
      ) : (
        <div className="space-y-2">
          <div className="flex items-center gap-1" role="radiogroup" aria-label="Rating">
            {[1, 2, 3, 4, 5].map((n) => (
              <button
                key={n}
                type="button"
                role="radio"
                aria-checked={rating === n}
                aria-label={`${n} star${n === 1 ? '' : 's'}`}
                onClick={() => setRating(n)}
                className="p-0.5 cursor-pointer"
              >
                <Star className={`w-5 h-5 ${n <= rating ? 'text-amber-500 fill-current' : 'text-slate-300'}`} />
              </button>
            ))}
          </div>
          <textarea
            value={comment}
            onChange={(e) => setComment(e.target.value)}
            placeholder="What went well? (optional)"
            rows={2}
            maxLength={1000}
            className="w-full bg-slate-100 rounded-lg px-2.5 py-2 text-xs text-[#0F172A] focus:outline-none focus:ring-2 focus:ring-[#15803D]/20"
          />
          {error && (
            <div className="flex items-center gap-1.5 text-[11px] text-rose-600 font-semibold">
              <AlertCircle className="w-3.5 h-3.5 shrink-0" />
              <span>{error}</span>
            </div>
          )}
          <button
            onClick={handleSubmit}
            disabled={isSaving}
            className="bg-[#0F172A] hover:bg-slate-800 disabled:opacity-60 text-white text-xs font-bold px-3 py-2 rounded-lg cursor-pointer"
          >
            {isSaving ? 'Saving…' : 'Submit rating'}
          </button>
        </div>
      )}
      {FEATURES.keepOrSwap && <KeepOrSwapChoice learnerId={session.learnerId} tutorId={session.tutorId} tutorName={session.tutorName} />}
      <ReportProblemControl sessionId={session.id} />
      {receipt}
    </div>
  );
};
