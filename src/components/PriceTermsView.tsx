import React from 'react';
import { PRICE_TERMS_COPY as COPY } from '../lib/priceSlider';

// The accept line where the price slider would be (PM line 128 F3): on the Teaching page only, for a tutor who may set a price once they accept the Terms
// that carry it. Pure (the two addresses come in), so it can be checked without a database. Nothing like it is shown on a booking or payment screen.
export const PriceTermsView: React.FC<{ busy: boolean; note: string | null; termsHref: string; privacyHref: string; onAccept: () => void }> = ({ busy, note, termsHref, privacyHref, onAccept }) => (
  <section data-price-terms aria-label={COPY.title} className="bg-white border border-slate-200 rounded-2xl px-4 py-3 space-y-2">
    <h3 className="text-sm font-bold text-[#0F172A]">{COPY.title}</h3>
    <p className="text-xs text-slate-600 leading-relaxed">{COPY.line}</p>
    <p className="flex flex-wrap gap-x-3 text-xs">
      <a href={termsHref} target="_blank" rel="noopener noreferrer" className="inline-flex items-center min-h-11 font-bold text-[#15803D] underline">{COPY.terms}</a>
      <a href={privacyHref} target="_blank" rel="noopener noreferrer" className="inline-flex items-center min-h-11 font-bold text-[#15803D] underline">{COPY.privacy}</a>
    </p>
    <button type="button" disabled={busy} onClick={onAccept} className="w-full min-h-11 rounded-xl bg-[#15803D] hover:bg-[#166534] text-white text-sm font-bold cursor-pointer disabled:opacity-50">{busy ? COPY.saving : COPY.accept}</button>
    {note && <p role="alert" className="text-xs font-semibold text-rose-700">{note}</p>}
  </section>
);
