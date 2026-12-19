import React, { useCallback, useEffect, useState } from 'react';
import { Loader2 } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import {
  OUTCOME_WORDS, STAGE_PLAIN, STAGE_TITLE, STATEMENT_MAX, STATEMENT_MIN, appealView, loadStage, sendAppeal, statementLength, statementOk, type StageInfo,
} from '../lib/academyStage';

// ACADEMY D28 (PM line 219 (a)): /teaching/stage, shown inside the tutor's frame by App.tsx. Mobile first, plain words. While academy_enabled is OFF the database says
// {available:false} and the page tells App (onClosed), which shows "not found". It reads nothing but the tutor's own answer and sends one request; it decides nothing.
// The page never mentions booking, payment or lessons being cancelled.
const card = 'bg-white border border-[#E5E7EB] rounded-2xl shadow-[0_2px_6px_rgba(15,23,42,0.08)] p-4 sm:p-6';
const primary = 'min-h-[44px] px-5 rounded-xl bg-[#15803D] hover:bg-[#166534] text-white text-[15px] font-semibold disabled:opacity-50 focus:outline-none focus-visible:ring-2 focus-visible:ring-[#15803D]';
const secondary = 'min-h-[44px] px-4 rounded-xl border border-[#0F172A]/20 bg-white text-[#0F172A] text-[14px] font-semibold hover:bg-[#F8FAFC]';
const day = (iso: string | null) => (iso ? new Date(iso).toLocaleDateString('en-ZA', { day: 'numeric', month: 'long', year: 'numeric' }) : '');

type Client = Parameters<typeof loadStage>[0];
// `client` is only for the practice copy and the tests; the app passes nothing and the page uses the signed-in client.
export default function AcademyStage({ onBack, onClosed, client = supabase as unknown as Client }: { onBack: () => void; onClosed: () => void; client?: Client }) {
  const [info, setInfo] = useState<StageInfo | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [statement, setStatement] = useState('');
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);

  const reload = useCallback(async () => {
    try {
      const s = await loadStage(client);
      if (!s.available) { onClosed(); return; }
      setInfo(s);
      setLoadError(null);
    } catch (e) { setLoadError((e as Error).message); }
  }, [onClosed, client]);
  useEffect(() => { void reload(); }, [reload]);

  const send = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true); setProblem(null);
    try { await sendAppeal(client, statement); setStatement(''); await reload(); } catch (err) { setProblem((err as Error).message); }
    setBusy(false);
  };

  if (loadError) return <div className="max-w-[720px] mx-auto"><p role="alert" className="rounded-xl bg-[#FDECEC] px-4 py-3 text-[14px] text-[#B42318]">{loadError}</p></div>;
  if (!info || !info.available) return <div className="flex justify-center py-12"><Loader2 className="w-6 h-6 animate-spin text-[#64748B]" aria-label="Loading" /></div>;
  const view = appealView(info);
  const paused = info.stage === 'restricted' || info.stage === 'suspended';
  return (
    <div className="max-w-[720px] mx-auto space-y-4" data-stage-page>
      <button type="button" onClick={onBack} className="text-[14px] font-semibold text-[#15803D] hover:underline min-h-[44px]">← Back to teaching</button>
      <h1 className="text-[24px] font-extrabold text-[#0F172A]">Your teaching stage</h1>
      <section className={card} aria-labelledby="stage-now">
        <h2 id="stage-now" className="text-[18px] font-bold text-[#0F172A]" data-stage-title>{STAGE_TITLE[info.stage]}</h2>
        <p className="mt-1 text-[15px] leading-relaxed text-[#334155]">{STAGE_PLAIN[info.stage]}</p>
        {paused && (
          <div className="mt-4 rounded-xl bg-[#F1F5F9] px-4 py-3" data-reason>
            <p className="text-[13px] font-semibold text-[#475569]">The reason given{info.decided_on ? `, on ${day(info.decided_on)}` : ''}</p>
            <p className="mt-1 text-[15px] leading-relaxed text-[#0F172A] whitespace-pre-wrap">{info.reason?.trim() || 'No reason was written down.'}</p>
          </div>
        )}
      </section>

      {view.kind === 'can_ask' && (
        <section className={card} aria-labelledby="ask-again" data-can-ask>
          <h2 id="ask-again" className="text-[18px] font-bold text-[#0F172A]">Ask for this to be looked at again</h2>
          <p className="mt-1 text-[15px] leading-relaxed text-[#334155]">A reviewer who took no part in this decision will read what you write and look at it again. You can ask once for each decision{view.windowEnds ? `, until ${day(view.windowEnds)}` : ''}. You will get a message in your bell when it is decided.</p>
          <form onSubmit={send} className="mt-3 space-y-3">
            <label className="block text-[14px] font-semibold text-[#0F172A]" htmlFor="appeal-statement">What would you like the reviewer to know?</label>
            <textarea id="appeal-statement" rows={6} maxLength={STATEMENT_MAX} value={statement} onChange={(e) => setStatement(e.target.value)}
              className="w-full rounded-xl border border-[#CBD5E1] bg-white p-3 text-[15px] text-[#0F172A] focus:outline-none focus:ring-2 focus:ring-[#15803D]" />
            <p className="text-[13px] text-[#64748B]" data-count>{statementLength(statement)} of {STATEMENT_MAX} characters. At least {STATEMENT_MIN}.</p>
            {problem && <p role="alert" className="rounded-xl bg-[#FDECEC] px-4 py-3 text-[14px] text-[#B42318]">{problem}</p>}
            <button type="submit" className={primary} disabled={busy || !statementOk(statement)}>Send my request</button>
          </form>
        </section>
      )}
      {view.kind === 'waiting' && (
        <section className={card} data-waiting>
          <h2 className="text-[18px] font-bold text-[#0F172A]">We have your request</h2>
          <p className="mt-1 text-[15px] leading-relaxed text-[#334155]">{view.claimed ? 'A reviewer who took no part in the decision is looking at it now.' : 'It is waiting for a reviewer who took no part in the decision.'} You will get a message in your bell when it is decided. There is nothing more you need to do.</p>
        </section>
      )}
      {view.kind === 'decided' && (
        <section className={card} data-decided>
          <h2 className="text-[18px] font-bold text-[#0F172A]">Your request{view.decidedAt ? `, decided on ${day(view.decidedAt)}` : ''}</h2>
          <p className="mt-1 text-[15px] leading-relaxed text-[#334155]">{OUTCOME_WORDS[view.outcome]}</p>
        </section>
      )}
      {view.kind === 'window_closed' && (
        <section className={card} data-window-closed>
          <p className="text-[15px] leading-relaxed text-[#334155]">The time to ask for this decision to be looked at again{view.windowEnds ? ` ended on ${day(view.windowEnds)}` : ' has passed'}.</p>
        </section>
      )}
      <button type="button" onClick={onBack} className={secondary}>Back to teaching</button>
    </div>
  );
}
