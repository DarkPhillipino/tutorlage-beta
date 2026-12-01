import React from 'react';
import { RECEIPT_COPY, type ReceiptDetails } from '../lib/lessonReceipts';

// The form itself: pure, so it can be checked without a database.
export interface ReceiptDetailsViewProps {
  saved: ReceiptDetails;
  name: string;
  address: string;
  busy: boolean;
  note: string | null;
  onName: (value: string) => void;
  onAddress: (value: string) => void;
  onSave: () => void;
}

const field = 'w-full bg-white border border-slate-300 rounded-xl px-3 py-2 text-base text-[#0F172A]';

export const ReceiptDetailsView: React.FC<ReceiptDetailsViewProps> = ({ saved, name, address, busy, note, onName, onAddress, onSave }) => {
  const stored = saved.name !== '' && saved.address !== '';
  const unchanged = stored && name === saved.name && address === saved.address;
  return (
    <section data-receipt-details aria-label={RECEIPT_COPY.detailsTitle} className="bg-white border border-slate-200 rounded-2xl px-4 py-3">
      <h3 className="text-sm font-bold text-[#0F172A]">{RECEIPT_COPY.detailsTitle}</h3>
      <p className="text-xs text-slate-600 leading-relaxed mt-1">{RECEIPT_COPY.detailsHelp}</p>
      {!stored && <p className="text-xs font-semibold text-slate-700 mt-2">{RECEIPT_COPY.missing}</p>}
      <form onSubmit={(e) => { e.preventDefault(); onSave(); }} className="space-y-2 mt-2">
        <label className="block text-xs font-bold text-slate-700">
          {RECEIPT_COPY.name}
          <input type="text" autoComplete="name" maxLength={120} required value={name} onChange={(e) => onName(e.target.value)} className={`${field} mt-1 min-h-11 font-normal`} />
        </label>
        <label className="block text-xs font-bold text-slate-700">
          {RECEIPT_COPY.address}
          <textarea autoComplete="street-address" maxLength={300} rows={3} required value={address} onChange={(e) => onAddress(e.target.value)} className={`${field} mt-1 font-normal`} />
        </label>
        <button type="submit" disabled={busy || unchanged || name.trim().length < 2 || address.trim().length < 10}
          className="min-h-11 bg-[#15803D] hover:bg-[#166534] disabled:opacity-50 text-white text-xs font-bold px-4 rounded-xl cursor-pointer">{RECEIPT_COPY.save}</button>
      </form>
      {note && <p role="status" className="text-xs font-semibold text-slate-700 mt-2">{note}</p>}
    </section>
  );
};
