import React from 'react';
import { Info, Layers } from 'lucide-react';
import { PRICE_COPY, type PriceOptions, priceFromText, splitOf } from '../lib/priceSlider';
import { fillPercent } from '../lib/teachingPageFacts';
import { randExact } from '../lib/wallet';
import { TeachingDialog } from './TeachingDialog';

// The hourly rate card itself: pure, so it can be checked without a database.
export interface PriceSliderViewProps {
  options: PriceOptions;
  // The price in the box, as typed (whole rand; anything else shows the message and no figures).
  text: string;
  busy: boolean;
  note: string | null;
  // Typing in the box, and moving the slider (which writes the box).
  onText: (text: string) => void;
  onSlide: (price: number) => void;
  onSave: () => void;
  onLevel: () => void;
  // The confirmation before a change that starts the waiting days: 'price' (the typed one), 'level' (back to the level price), or none.
  confirming?: 'price' | 'level' | null;
  onConfirm?: () => void;
  onCancel?: () => void;
}

const OUTLINE = 'teaching-button min-h-11 inline-flex items-center justify-center bg-white hover:bg-slate-50 border border-[#008C32] disabled:opacity-50 text-[#006F29] text-sm font-semibold px-4 rounded-lg cursor-pointer';
const SOLID = 'teaching-button min-h-11 md:min-h-12 inline-flex items-center justify-center bg-[#00852E] hover:bg-[#006F29] disabled:opacity-50 text-white text-[15px] font-semibold px-5 rounded-lg cursor-pointer';

// THE HOURLY RATE on the Teaching page's Subjects & pricing tab (CEO's specification, 11 Dec 2026, section 9): a box to type the exact price in, the slider kept in step with it, and what the
// learner pays, what Tutorlage keeps and what the tutor receives in rows. Every figure is the live one: the level's price points and the commission the database charges (splitOf), never a
// figure of its own.
export const PriceSliderView: React.FC<PriceSliderViewProps> = ({ options, text, busy, note, onText, onSlide, onSave, onLevel, confirming = null, onConfirm, onCancel }) => {
  const price = priceFromText(text, options.min, options.max);
  const split = price === null ? null : splitOf(options.points, price);
  const current = options.chosen ?? options.max;
  const locked = options.changeFrom !== null; // changed within the limit: the figures stay to read, nothing can be changed
  const still = busy || locked;
  const sliderValue = price ?? current;
  const asked = confirming === 'level' ? options.max : price;
  const askedSplit = asked === null ? null : splitOf(options.points, asked);
  const row = 'flex items-baseline justify-between gap-4 min-h-8';
  return (
    <section data-price-slider aria-label={PRICE_COPY.title} className="bg-white border border-[#E0E6ED] rounded-2xl p-5 md:p-6 shadow-[0_2px_8px_rgba(15,23,42,0.04)] min-w-0">
      <div className="flex items-center gap-2.5">
        <Layers className="w-[22px] h-[22px] md:w-6 md:h-6 text-[#008C32] shrink-0" strokeWidth={2} aria-hidden="true" />
        <h3 className="text-lg md:text-xl font-bold text-[#0D1728] leading-tight">{PRICE_COPY.title}</h3>
      </div>
      <p className="text-sm text-slate-600 leading-relaxed mt-1.5">{PRICE_COPY.help}</p>

      <label htmlFor="my-price-amount" className="block text-sm font-semibold text-[#0D1728] mt-4 mb-1.5">{PRICE_COPY.field}</label>
      <div className="relative max-w-[16rem]">
        <span className="absolute left-3.5 top-1/2 -translate-y-1/2 text-2xl font-bold text-slate-500 pointer-events-none" aria-hidden="true">R</span>
        <input
          id="my-price-amount"
          type="text"
          inputMode="numeric"
          autoComplete="off"
          value={text}
          disabled={still}
          onChange={(e) => onText(e.target.value)}
          aria-invalid={price === null}
          aria-describedby={price === null ? 'my-price-invalid' : undefined}
          className={`teaching-input w-full h-[54px] pl-9 pr-3 rounded-xl border bg-white text-[26px] font-bold text-[#0D1728] disabled:bg-[#F5F7F9] disabled:text-slate-500 ${price === null ? 'border-rose-500' : 'border-[#CBD5E1]'}`}
          data-price-input
        />
      </div>
      {price === null && <p id="my-price-invalid" role="alert" className="text-[13px] font-semibold text-rose-700 mt-1.5" data-price-invalid>{PRICE_COPY.invalid(options.min, options.max)}</p>}

      <div className="mt-4 min-h-11 flex items-center">
        <input id="my-price" type="range" min={options.min} max={options.max} step={1} value={sliderValue} disabled={still} onChange={(e) => onSlide(Number(e.target.value))}
          aria-label={PRICE_COPY.field} aria-valuetext={`R${sliderValue}`} style={{ ['--fill-percent' as string]: `${fillPercent(sliderValue, options.min, options.max)}%` }} className="price-slider block cursor-pointer" />
      </div>
      <div className="flex justify-between gap-3 text-[13px] text-slate-600"><span>{PRICE_COPY.min(options.min)}</span><span className="text-right">{PRICE_COPY.max(options.max)}</span></div>

      <dl className="mt-4 border-t border-[#E0E6ED] pt-3 space-y-1" aria-live="polite" data-price-split>
        {split && price !== null ? (
          <>
            <div className={row}><dt className="text-sm text-slate-700">{PRICE_COPY.pays}</dt><dd className="text-[15px] font-semibold text-[#0D1728]">{randExact(price)}</dd></div>
            <div className={row}><dt className="text-sm text-slate-700">{PRICE_COPY.commission(split.pct)}</dt><dd className="text-[15px] font-semibold text-[#0D1728]">{randExact(split.ours)}</dd></div>
            <div className={`${row} border-t border-[#E0E6ED] pt-2 mt-1`}>
              <dt><span className="block text-[15px] font-bold text-[#0D1728]">{PRICE_COPY.receive}</span><span className="block text-xs text-slate-600">{PRICE_COPY.perLesson}</span></dt>
              <dd className="text-[24px] md:text-[26px] font-extrabold text-[#006F29] leading-tight">{randExact(split.yours)}</dd>
            </div>
          </>
        ) : null}
      </dl>

      <div className="mt-4 rounded-xl bg-[#F5F7F9] border border-[#E0E6ED] p-4 flex gap-3" data-price-policy>
        <Info className="w-5 h-5 text-[#0D1728] shrink-0 mt-0.5" aria-hidden="true" />
        <div className="min-w-0">
          <div className="text-sm font-bold text-[#0D1728]">{PRICE_COPY.policyTitle}</div>
          {options.changeDays > 0 && <p data-price-limit className="text-[13px] text-slate-700 leading-relaxed mt-0.5">{locked ? PRICE_COPY.locked(options.changeFrom!) : PRICE_COPY.limit(options.changeDays)}</p>}
          <p className="text-[13px] text-slate-700 leading-relaxed mt-0.5">{PRICE_COPY.keep}</p>
        </div>
      </div>

      <div className="flex flex-wrap gap-2.5 mt-4">
        <button type="button" onClick={onSave} disabled={still || price === null || price === current} className={SOLID}>{PRICE_COPY.save}</button>
        {options.chosen !== null && (
          <button type="button" onClick={onLevel} disabled={still} className={OUTLINE}>{PRICE_COPY.level}</button>
        )}
      </div>
      {note && <p role="status" className="text-[13px] font-semibold text-slate-700 mt-2">{note}</p>}

      <TeachingDialog open={confirming !== null && asked !== null} onClose={() => onCancel?.()} title={PRICE_COPY.confirmTitle} lead={PRICE_COPY.confirmLead}>
        <dl className="space-y-1" data-price-confirm>
          <div className={row}><dt className="text-sm text-slate-700">{PRICE_COPY.current}</dt><dd className="text-[15px] font-semibold text-[#0D1728]">{randExact(current)}</dd></div>
          <div className={row}><dt className="text-sm font-bold text-[#0D1728]">{PRICE_COPY.next}</dt><dd className="text-[22px] font-extrabold text-[#0D1728]">{asked === null ? '' : randExact(asked)}</dd></div>
          {askedSplit && (
            <>
              <div className={row}><dt className="text-sm text-slate-700">{PRICE_COPY.confirmCommission}</dt><dd className="text-[15px] font-semibold text-[#0D1728]">{randExact(askedSplit.ours)}</dd></div>
              <div className={row}><dt className="text-sm text-slate-700">{PRICE_COPY.confirmReceive}</dt><dd className="text-[15px] font-bold text-[#006F29]">{randExact(askedSplit.yours)}</dd></div>
            </>
          )}
        </dl>
        {options.changeDays > 0 && <p className="text-[13px] font-semibold text-[#0D1728] rounded-xl bg-[#F5F7F9] border border-[#E0E6ED] p-3">{PRICE_COPY.confirmLimit(options.changeDays)}</p>}
        <div className="flex flex-wrap justify-end gap-2.5">
          <button type="button" onClick={() => onCancel?.()} disabled={busy} className={OUTLINE}>{PRICE_COPY.cancel}</button>
          <button type="button" onClick={() => onConfirm?.()} disabled={busy} className={SOLID} data-price-confirm-button>{PRICE_COPY.confirm}</button>
        </div>
      </TeachingDialog>
    </section>
  );
};
