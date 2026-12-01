import React, { useEffect, useState } from 'react';
import { supabase } from '../lib/supabaseClient';
import { formatSaDate } from '../lib/saTime';
import { RECEIPT_COPY, type Receipt, type ReceiptLine, fetchReceipt, fetchReceiptDetails, fetchReceiptLines, forTutor, receiptRows } from '../lib/lessonReceipts';

// The receipt lines for the lessons on screen, asked for once per set of lessons. Empty while receipts are switched off.
export function useReceiptLines(ids: string[]): Map<string, ReceiptLine> {
  const [lines, setLines] = useState<Map<string, ReceiptLine>>(new Map());
  const key = [...ids].sort().join(',');
  useEffect(() => {
    let live = true;
    fetchReceiptLines(supabase, key ? key.split(',') : []).then((found) => { if (live) setLines(found); });
    return () => { live = false; };
  }, [key]);
  return lines;
}

const small = 'min-h-11 text-xs font-bold text-[#0F172A] underline underline-offset-2 cursor-pointer';

// One receipt, opened under its lesson. Printing shows only the receipt (see index.css).
export const ReceiptSheet: React.FC<{ receipt: Receipt; asTutor?: boolean }> = ({ receipt, asTutor }) => {
  const rows = asTutor ? forTutor(receiptRows(receipt)) : receiptRows(receipt);
  return (
    <div data-receipt className="bg-white border border-slate-300 rounded-xl p-3">
      <p className="text-sm font-extrabold text-[#0F172A] mb-2">Tutorlage · {RECEIPT_COPY.title}</p>
      <dl className="space-y-1">
        {rows.map(([label, value]) => (
          <div key={label} className="flex justify-between gap-3 text-xs">
            <dt className="text-slate-600 min-w-0">{label}</dt>
            {/* an amount never breaks over two lines; a long name or subject wraps */}
            <dd className={`font-semibold text-[#0F172A] text-right ${/^-?R[\d.]+$/.test(value) ? 'whitespace-nowrap shrink-0' : 'break-words min-w-0'}`}>{value}</dd>
          </div>
        ))}
      </dl>
    </div>
  );
};

const print = (from: HTMLElement) => {
  const sheet = from.closest('[data-receipt-line]')?.querySelector('[data-receipt]');
  const done = () => { document.body.classList.remove('printing-receipt'); sheet?.removeAttribute('data-printing'); window.removeEventListener('afterprint', done); };
  document.body.classList.add('printing-receipt');
  sheet?.setAttribute('data-printing', '');
  window.addEventListener('afterprint', done);
  window.print();
};

// "Taught by .., collected by Tutorlage, our fee R.." on a lesson, with its receipt. Nothing at all for a lesson without one.
export const LessonReceiptLine: React.FC<{ line: ReceiptLine | undefined; asTutor?: boolean }> = ({ line, asTutor }) => {
  const [receipt, setReceipt] = useState<Receipt | null>(null);
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState<string | null>(null);
  // a lesson cancelled or refunded while open: the sheet is read again rather than left showing the old figures
  useEffect(() => { setReceipt(null); setNote(null); }, [line?.sessionId, line?.fee, line?.feeGivenUp]);
  if (!line) return null;
  const toggle = async () => {
    if (receipt) { setReceipt(null); return; }
    setBusy(true);
    setNote(null);
    try {
      const found = await fetchReceipt(supabase, line.sessionId);
      if (found) setReceipt(found); else setNote(RECEIPT_COPY.gone);
    } catch {
      setNote(RECEIPT_COPY.failed);
    } finally {
      setBusy(false);
    }
  };
  return (
    <div data-receipt-line className="space-y-1">
      <p className="text-[11px] text-slate-600">{RECEIPT_COPY.line(line)}</p>
      {receipt && <ReceiptSheet receipt={receipt} asTutor={asTutor} />}
      <div className="flex flex-wrap gap-x-4">
        <button type="button" onClick={toggle} disabled={busy} aria-expanded={receipt !== null} className={small}>{receipt ? RECEIPT_COPY.close : RECEIPT_COPY.open}</button>
        {receipt && <button type="button" onClick={(e) => print(e.currentTarget)} className={small}>{RECEIPT_COPY.print}</button>}
      </div>
      {note && <p role="status" className="text-xs font-semibold text-slate-700">{note}</p>}
    </div>
  );
};

// A tutor's finished and cancelled lessons are not in their list any more: their receipts are listed here, newest first. Nothing while switched off.
export const PastReceipts: React.FC<{ tutorId: string }> = ({ tutorId }) => {
  const [past, setPast] = useState<{ id: string; start: string }[]>([]);
  useEffect(() => {
    let live = true;
    (async () => {
      if (!(await fetchReceiptDetails(supabase))) return;
      const { data } = await supabase.from('sessions').select('id, scheduled_start').eq('tutor_id', tutorId).neq('status', 'scheduled')
        .order('scheduled_start', { ascending: false }).limit(50);
      if (live) setPast((data ?? []).map((s) => ({ id: s.id as string, start: s.scheduled_start as string })));
    })().catch(() => undefined);
    return () => { live = false; };
  }, [tutorId]);
  const lines = useReceiptLines(past.map((s) => s.id));
  const shown = past.filter((s) => lines.has(s.id));
  if (shown.length === 0) return null;
  return (
    <details data-past-receipts className="mt-3 bg-white rounded-2xl p-4 border border-slate-200">
      <summary className="min-h-11 flex items-center text-xs font-bold text-[#0F172A] cursor-pointer">{RECEIPT_COPY.past} ({shown.length})</summary>
      <ul className="space-y-3 mt-2">
        {shown.map((s) => (
          <li key={s.id}>
            <p className="text-xs font-semibold text-slate-700">{formatSaDate(s.start)}</p>
            <LessonReceiptLine line={lines.get(s.id)} asTutor />
          </li>
        ))}
      </ul>
    </details>
  );
};
