import React, { useCallback, useEffect, useState } from 'react';
import {
  KIND_CHOICES, KIND_WORDS, MIN_REASON, NEUTRAL_SENTENCE, REVIEW_CASE_SENTENCE, STATUS_WORDS, WINDOW_SIZE,
  ceilingSentence, disputeAnswerLine, disputeLine, dropSentence, formatDay, groundChoices, levelWords, lowSentence, reasonProblem, requestLine, statusMeaning, stars, warningText, windowSentence,
  type DisputableRating, type ProgressView, type RequestsView, type StandingApi, type StandingView, type SubjectView, type WarningView,
} from '../lib/standing';

// RECRUITMENT STANDARDS, STAGE 5 (PM line 174 (h)): the tutor's own standing on the Teaching page. Four cards: the level progress, each subject with its status, the low
// ratings that can be disputed, and the requests with the officer's answers. While the database switch `recruitment_screens_on` is OFF the first read answers nothing and
// NOTHING is drawn (not an empty card, not a heading). Every number comes from the database; nothing here is an example.
// Colours: the cream and white of the page, navy for text, green only for the one button of a card (60/30/10).

const CARD = 'bg-[#FAF7F2] rounded-2xl p-4 border border-slate-200';
const TITLE = 'text-xs font-bold text-[#0F172A]';
const SMALL = 'text-[11px] text-slate-600 leading-relaxed';
const FIELD = 'w-full bg-white border border-slate-200 text-xs font-semibold text-[#0F172A] rounded-lg px-2.5 py-2 focus:outline-none focus:ring-2 focus:ring-[#15803D]/20';
const BUTTON = 'bg-[#15803D] hover:bg-[#166534] disabled:opacity-60 text-white text-xs font-bold px-3 min-h-11 rounded-lg transition-all cursor-pointer';
const LINK_BUTTON = 'min-h-11 inline-flex items-center text-[11px] font-bold text-[#15803D] hover:underline cursor-pointer';

// ---------------------------------------------------------------------------------------------------------------------------------- 1. level progress
export function ProgressCardView({ progress }: { progress: ProgressView }) {
  const w = progress.window;
  const drop = dropSentence(progress);
  const ceiling = ceilingSentence(progress);
  return (
    <section className={CARD} data-standing-progress aria-label="Your first ratings and your level">
      <div className="flex items-center justify-between mb-2">
        <h2 className={TITLE}>Your lessons and ratings</h2>
        <span className="text-[11px] font-bold text-slate-600">{levelWords(progress.level)}</span>
      </div>
      {/* two separate numbers, never added or mixed */}
      <div className="grid grid-cols-2 gap-2 mb-3">
        <div className="bg-white rounded-xl border border-slate-200 p-3" data-completed-lessons>
          <div className="text-xl font-black text-[#0F172A] leading-none">{progress.completedLessons}</div>
          <div className="text-[11px] font-bold text-slate-600 mt-1">Completed lessons</div>
        </div>
        <div className="bg-white rounded-xl border border-slate-200 p-3" data-rated-lessons>
          <div className="text-xl font-black text-[#0F172A] leading-none">{progress.ratedLessons}</div>
          <div className="text-[11px] font-bold text-slate-600 mt-1">Rated lessons</div>
        </div>
      </div>
      {w && (
        <div className="space-y-1.5" data-window={w.status}>
          <p className={SMALL}>{windowSentence(w)}</p>
          <div className="w-full h-2 rounded-full bg-slate-200 overflow-hidden" role="img" aria-label={`${w.rated} of ${WINDOW_SIZE} rated lessons`}>
            <div className="h-full bg-[#0F172A] rounded-full" style={{ width: `${Math.min(100, Math.round((w.rated / WINDOW_SIZE) * 100))}%` }} />
          </div>
          <p className={SMALL}>{lowSentence(w)}</p>
          <p className={SMALL}>{NEUTRAL_SENTENCE}</p>
        </div>
      )}
      {drop && <p className={`${SMALL} mt-2.5 pt-2.5 border-t border-slate-200`} data-level-change>{drop}</p>}
      {ceiling && <p className={`${SMALL} mt-1.5`} data-ceiling>{ceiling}</p>}
      {progress.reviewCaseOpen && <p className={`${SMALL} mt-1.5 font-semibold`} data-account-review>{REVIEW_CASE_SENTENCE}</p>}
    </section>
  );
}

// ---------------------------------------------------------------------------------------------------------------------------------- 2. subjects
function WarningDetail({ api, caseId }: { api: StandingApi; caseId: string }) {
  const [w, setW] = useState<WarningView | null | undefined>(undefined);
  useEffect(() => {
    let live = true;
    api.warning(caseId).then((x) => { if (live) setW(x); }).catch(() => { if (live) setW(null); });
    return () => { live = false; };
  }, [api, caseId]);
  if (w === undefined) return <p className={SMALL}>Loading…</p>;
  if (!w) return <p className={SMALL}>This notice could not be read. Please try again later.</p>;
  return (
    <div className="bg-white rounded-xl border border-slate-200 p-3 space-y-2" data-warning-detail>
      <p className="text-xs font-bold text-[#0F172A]">{w.subject} notice</p>
      <p className={SMALL}>{warningText(w)}</p>
      <p className={SMALL}>
        {w.low} of your latest {w.of} {w.subject} ratings are 3 stars or fewer ({w.ratedTotal} rated {w.ratedTotal === 1 ? 'lesson' : 'lessons'} in this subject). {w.status === 'resolved' ? `Closed on ${formatDay(w.resolvedAt)}.` : `Opened on ${formatDay(w.openedAt)}.`}
      </p>
      {w.answer && <p className={SMALL}>An officer wrote: “{w.answer}”</p>}
      {w.latest.length > 0 && (
        <ul className="flex flex-wrap gap-1.5" aria-label={`Your latest ${w.subject} ratings, newest first`}>
          {w.latest.map((r, i) => (
            <li key={i} className={`text-[11px] font-bold rounded-md px-1.5 py-0.5 border ${r.low ? 'bg-white border-[#0F172A] text-[#0F172A]' : 'bg-slate-100 border-slate-200 text-slate-600'}`}>{stars(r.rating)}</li>
          ))}
        </ul>
      )}
    </div>
  );
}

function ReinstateForm({ api, subject, onDone }: { api: StandingApi; subject: SubjectView; onDone: () => void }) {
  const [kind, setKind] = useState(KIND_CHOICES[0].value);
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const hint = reasonProblem(note);
  const send = async () => {
    setBusy(true);
    setProblem(null);
    try {
      await api.reinstate(subject.key, kind, note.trim());
      onDone();
    } catch (e) {
      setProblem(e instanceof Error ? e.message : 'Something went wrong. Please try again.');
    }
    setBusy(false);
  };
  return (
    <form className="bg-white rounded-xl border border-slate-200 p-3 space-y-2" onSubmit={(e) => { e.preventDefault(); if (!hint) void send(); }} data-reinstate-form>
      <p className="text-xs font-bold text-[#0F172A]">Ask for {subject.name} to be reopened</p>
      <p className={SMALL}>Tell us what has changed since. An officer reads it and answers. There is no set method; show us what you did.</p>
      <label className="block">
        <span className="text-[11px] font-bold text-slate-600">What you did</span>
        <select className={FIELD} value={kind} onChange={(e) => setKind(e.target.value)}>
          {KIND_CHOICES.map((k) => <option key={k.value} value={k.value}>{k.label}</option>)}
        </select>
      </label>
      <label className="block">
        <span className="text-[11px] font-bold text-slate-600">Tell us about it (at least {MIN_REASON} characters)</span>
        <textarea className={`${FIELD} min-h-20`} value={note} onChange={(e) => setNote(e.target.value)} maxLength={2000} />
      </label>
      {note.length > 0 && hint && <p className={SMALL}>{hint}</p>}
      {problem && <p className="text-[11px] font-semibold text-[#0F172A]" role="alert">{problem}</p>}
      <button type="submit" disabled={busy || !!hint} className={BUTTON}>{busy ? 'Sending…' : 'Send my request'}</button>
    </form>
  );
}

export function SubjectsCardView({ api, standing, requests, reload }: { api: StandingApi; standing: StandingView; requests: RequestsView | null; reload: () => void }) {
  const [open, setOpen] = useState<string | null>(null);   // "warning:<key>" or "ask:<key>"
  if (standing.subjects.length === 0) return null;
  return (
    <section className={CARD} data-standing-subjects aria-label="Your subjects">
      <h2 className={`${TITLE} mb-2`}>Your subjects</h2>
      <ul className="space-y-3">
        {standing.subjects.map((s) => {
          const latest = requests?.reinstatements.find((q) => q.subject.toLowerCase() === s.name.toLowerCase()) ?? null;
          const canAsk = standing.reinstatementOpen && (s.status === 'restricted' || s.status === 'suspended') && latest?.status !== 'open';
          return (
            <li key={s.key} className="bg-white rounded-xl border border-slate-200 p-3 space-y-1.5" data-subject={s.key} data-status={s.status}>
              <div className="flex items-start justify-between gap-2">
                <span className="text-xs font-bold text-[#0F172A]">{s.name}</span>
                <span className="text-[11px] font-bold text-slate-600 text-right" data-status-words>{STATUS_WORDS[s.status]}</span>
              </div>
              <p className={SMALL}>{statusMeaning(s)}</p>
              {s.reason && s.status !== 'active' && <p className={SMALL} data-officer-reason>An officer wrote: “{s.reason}”</p>}
              <p className={SMALL}>{s.completed} completed {s.completed === 1 ? 'lesson' : 'lessons'}, {s.rated} rated.</p>
              {s.warningCase && (
                <button type="button" className={LINK_BUTTON} aria-expanded={open === `warning:${s.key}`} onClick={() => setOpen(open === `warning:${s.key}` ? null : `warning:${s.key}`)}>
                  {open === `warning:${s.key}` ? 'Hide the notice' : 'Read the notice'}
                </button>
              )}
              {s.warningCase && open === `warning:${s.key}` && <WarningDetail api={api} caseId={s.warningCase} />}
              {latest && (s.status === 'restricted' || s.status === 'suspended' || latest.status === 'open') && (
                <p className={SMALL} data-request-line>
                  {KIND_WORDS[latest.kind] ? `${KIND_WORDS[latest.kind]}. ` : ''}{requestLine(latest)}
                  {latest.answer && latest.status !== 'open' ? <> An officer wrote: “{latest.answer}”</> : null}
                </p>
              )}
              {canAsk && (
                <button type="button" className={LINK_BUTTON} aria-expanded={open === `ask:${s.key}`} onClick={() => setOpen(open === `ask:${s.key}` ? null : `ask:${s.key}`)}>
                  Ask for this to be reopened
                </button>
              )}
              {canAsk && open === `ask:${s.key}` && <ReinstateForm api={api} subject={s} onDone={() => { setOpen(null); reload(); }} />}
            </li>
          );
        })}
      </ul>
    </section>
  );
}

// ---------------------------------------------------------------------------------------------------------------------------------- 3. low ratings and disputes
function DisputeForm({ api, rating, onDone }: { api: StandingApi; rating: DisputableRating; onDone: () => void }) {
  const choices = groundChoices(rating.seriousOnly);
  const [ground, setGround] = useState(choices[0].value);
  const [reason, setReason] = useState('');
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const hint = reasonProblem(reason);
  const send = async () => {
    setBusy(true);
    setProblem(null);
    try {
      await api.dispute(rating.reviewId, ground, reason.trim());
      onDone();
    } catch (e) {
      setProblem(e instanceof Error ? e.message : 'Something went wrong. Please try again.');
    }
    setBusy(false);
  };
  return (
    <form className="bg-[#FAF7F2] rounded-xl border border-slate-200 p-3 space-y-2" onSubmit={(e) => { e.preventDefault(); if (!hint) void send(); }} data-dispute-form>
      <p className={SMALL}>Disagreeing with a rating is not a reason. Tell us what is wrong with it. Until an officer answers, the rating still counts, as every rating does.</p>
      <label className="block">
        <span className="text-[11px] font-bold text-slate-600">What is wrong with it</span>
        <select className={FIELD} value={ground} onChange={(e) => setGround(e.target.value)}>
          {choices.map((g) => <option key={g.value} value={g.value}>{g.label}</option>)}
        </select>
      </label>
      <label className="block">
        <span className="text-[11px] font-bold text-slate-600">Tell us what happened (at least {MIN_REASON} characters)</span>
        <textarea className={`${FIELD} min-h-20`} value={reason} onChange={(e) => setReason(e.target.value)} maxLength={2000} />
      </label>
      {reason.length > 0 && hint && <p className={SMALL}>{hint}</p>}
      {problem && <p className="text-[11px] font-semibold text-[#0F172A]" role="alert">{problem}</p>}
      <button type="submit" disabled={busy || !!hint} className={BUTTON}>{busy ? 'Sending…' : 'Send my dispute'}</button>
    </form>
  );
}

export function LowRatingsCardView({ api, ratings, requests, reload }: { api: StandingApi; ratings: DisputableRating[]; requests: RequestsView | null; reload: () => void }) {
  const [open, setOpen] = useState<string | null>(null);
  if (ratings.length === 0 && !(requests && requests.disputes.length > 0)) return null;
  return (
    <section className={CARD} data-standing-ratings aria-label="Your low ratings">
      <h2 className={`${TITLE} mb-1`}>Low ratings</h2>
      <p className={`${SMALL} mb-2`}>Ratings of 3 stars or fewer. You can dispute one for 7 days after it was given.</p>
      <ul className="space-y-2">
        {ratings.map((r) => {
          const line = disputeLine(r);
          const answer = requests?.disputes.find((d) => d.reviewId === r.reviewId) ?? null;
          return (
            <li key={r.reviewId} className="bg-white rounded-xl border border-slate-200 p-3 space-y-1.5" data-rating={r.reviewId}>
              <div className="flex items-start justify-between gap-2">
                <span className="text-xs font-bold text-[#0F172A]">{stars(r.rating)}{r.subject ? `, ${r.subject}` : ''}{r.grade ? `, ${r.grade}` : ''}</span>
                <span className="text-[11px] text-slate-600 shrink-0">{formatDay(r.ratedAt)}</span>
              </div>
              {r.comment && <p className={SMALL}>“{r.comment}”</p>}
              {line && <p className={SMALL} data-dispute-line>{line}</p>}
              {answer && answer.answer && answer.status !== 'pending' && <p className={SMALL} data-dispute-answer>An officer wrote: “{answer.answer}”</p>}
              {r.canDispute && (
                <button type="button" className={LINK_BUTTON} aria-expanded={open === r.reviewId} onClick={() => setOpen(open === r.reviewId ? null : r.reviewId)}>
                  {open === r.reviewId ? 'Close' : 'Dispute this rating'}
                </button>
              )}
              {r.canDispute && open === r.reviewId && <DisputeForm api={api} rating={r} onDone={() => { setOpen(null); reload(); }} />}
            </li>
          );
        })}
      </ul>
    </section>
  );
}

// ---------------------------------------------------------------------------------------------------------------------------------- the loader
// Placed once on the Teaching page. Draws nothing at all while the switch is off, while it loads and if anything cannot be read.
export const StandingCards: React.FC<{ api: StandingApi }> = ({ api }) => {
  const [standing, setStanding] = useState<StandingView | null>(null);
  const [requests, setRequests] = useState<RequestsView | null>(null);
  const [ratings, setRatings] = useState<DisputableRating[]>([]);
  const [tick, setTick] = useState(0);
  const reload = useCallback(() => setTick((n) => n + 1), []);

  useEffect(() => {
    let live = true;
    (async () => {
      const s = await api.standing();
      if (!live) return;
      if (!s) { setStanding(null); return; }
      const [q, r] = await Promise.all([api.requests(), s.disputesOpen ? api.disputable() : Promise.resolve([])]);
      if (!live) return;
      setStanding(s);
      setRequests(q);
      setRatings(r);
    })().catch(() => { if (live) setStanding(null); });
    return () => { live = false; };
  }, [api, tick]);

  if (!standing) return null;
  return (
    <div className="teaching-flat" data-standing-cards>
      {standing.progress && <ProgressCardView progress={standing.progress} />}
      <SubjectsCardView api={api} standing={standing} requests={requests} reload={reload} />
      <LowRatingsCardView api={api} ratings={ratings} requests={requests} reload={reload} />
    </div>
  );
};
