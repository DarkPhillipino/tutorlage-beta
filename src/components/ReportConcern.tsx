import React, { useCallback, useEffect, useRef, useState } from 'react';
import { ShieldAlert } from 'lucide-react';
import { CONCERN_TYPES, CONCERN_WORDS as W, reportRecipientConcern, type ConcernType } from '../lib/lessonConcern';

// The tutor's control in a booked lesson's room: a small "Report an issue" menu, and the concern dialog behind it (CEO spec s44, s45).
export default function ReportConcern({ sessionId, onSent }: { sessionId: string; onSent: () => void }) {
  const [menu, setMenu] = useState(false);
  const [open, setOpen] = useState(false);
  const [type, setType] = useState<ConcernType | null>(null);
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const button = useRef<HTMLButtonElement>(null);
  const panel = useRef<HTMLDivElement>(null);

  const close = useCallback(() => {
    setOpen(false);
    setError(null);
    button.current?.focus();
  }, []);

  useEffect(() => {
    if (!open) return;
    panel.current?.querySelector<HTMLElement>('input')?.focus();
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') { close(); return; }
      if (e.key !== 'Tab' || !panel.current) return;
      const items = Array.from(panel.current.querySelectorAll<HTMLElement>('input, textarea, button:not([disabled])'));
      if (!items.length) return;
      const first = items[0];
      const last = items[items.length - 1];
      if (e.shiftKey && document.activeElement === first) { e.preventDefault(); last.focus(); }
      else if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first.focus(); }
    };
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [open, close]);

  const send = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!type || busy) return;
    setBusy(true);
    setError(null);
    try {
      await reportRecipientConcern(sessionId, type, text);
      setOpen(false);
      onSent();
    } catch (err) {
      setError(err instanceof Error ? err.message : W.failed);
      setBusy(false);
    }
  };

  return (
    <div className="relative">
      <button ref={button} type="button" aria-expanded={menu} onClick={() => setMenu((v) => !v)} className="flex min-h-[44px] items-center gap-2 rounded-full bg-slate-700 px-4 py-3 text-sm font-semibold" data-report-issue>
        <ShieldAlert className="h-5 w-5" aria-hidden="true" />
        {W.menuButton}
      </button>
      {menu && (
        <div className="fixed inset-x-4 bottom-4 z-30 rounded-xl sm:absolute sm:inset-x-auto sm:bottom-full sm:left-1/2 sm:mb-2 sm:w-72 sm:-translate-x-1/2 bg-white p-2 text-left text-[#0F172A] shadow-xl" data-report-menu>
          <button type="button" onClick={() => { setMenu(false); setOpen(true); }} className="block min-h-[44px] w-full rounded-lg px-3 py-2 text-left text-sm font-semibold hover:bg-slate-100">
            {W.menuItem}
          </button>
          <a href="mailto:support@tutorlage.com" className="block min-h-[44px] rounded-lg px-3 py-2 text-sm text-slate-600 hover:bg-slate-100">{W.menuOther}</a>
        </div>
      )}
      {open && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/70 p-4" data-concern-dialog>
          <div ref={panel} role="dialog" aria-modal="true" aria-labelledby="concern-heading" className="max-h-[calc(100dvh-2rem)] w-full max-w-[520px] overflow-y-auto rounded-xl bg-white p-4 text-left text-[#0F172A] shadow-2xl sm:p-6">
            <h2 id="concern-heading" className="text-xl font-bold leading-tight">{W.heading}</h2>
            <p className="mt-2 text-sm leading-relaxed text-slate-700">{W.lead}</p>
            <form onSubmit={send}>
              <fieldset className="mt-4">
                <legend className="text-sm font-semibold">{W.choose}</legend>
                {CONCERN_TYPES.map((t) => (
                  <label key={t.value} className="mt-1 flex min-h-[44px] cursor-pointer items-center gap-3 rounded-lg border border-slate-200 px-3 py-2 text-sm has-[:checked]:border-[#0F172A] has-[:checked]:bg-slate-50">
                    <input type="radio" name="concern" value={t.value} checked={type === t.value} onChange={() => setType(t.value)} className="h-4 w-4 shrink-0 accent-[#0F172A]" />
                    <span>{t.label}</span>
                  </label>
                ))}
              </fieldset>
              <label className="mt-4 block text-sm font-semibold" htmlFor="concern-text">{W.explain}</label>
              <textarea id="concern-text" value={text} onChange={(e) => setText(e.target.value)} maxLength={2000} rows={3} className="mt-1 w-full rounded-lg border border-slate-300 px-3 py-2 text-sm" />
              <p className="mt-1 text-xs text-slate-500">{W.explainHint}</p>
              {error && <p role="alert" className="mt-3 rounded-lg bg-red-50 px-3 py-2 text-sm text-red-800">{error}</p>}
              {/* Stays at the foot of the dialog, so the two choices are on screen on a short laptop too. */}
              <div className="sticky -bottom-4 -mx-4 -mb-4 mt-4 flex flex-col-reverse gap-2 border-t border-slate-200 bg-white px-4 py-3 sm:-bottom-6 sm:-mx-6 sm:-mb-6 sm:flex-row sm:justify-end sm:px-6">
                <button type="button" onClick={close} className="min-h-[48px] rounded-xl border border-slate-300 px-4 text-sm font-semibold">{W.cancel}</button>
                <button type="submit" disabled={!type || busy} className="min-h-[48px] rounded-xl bg-red-700 px-4 text-sm font-semibold text-white disabled:opacity-50">{busy ? W.sending : W.send}</button>
              </div>
            </form>
          </div>
        </div>
      )}
    </div>
  );
}
