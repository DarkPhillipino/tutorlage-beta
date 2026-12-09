import React from 'react';
import { Layers } from 'lucide-react';
import { PRICE_COPY, type PriceOptions, splitOf } from '../lib/priceSlider';
import { fillPercent } from '../lib/teachingPageFacts';

// The slider itself: pure, so it can be checked without a database.
export interface PriceSliderViewProps {
  options: PriceOptions;
  value: number;
  busy: boolean;
  note: string | null;
  onChange: (price: number) => void;
  onSave: () => void;
  onLevel: () => void;
}

const step = 'teaching-button min-h-11 md:min-h-9 bg-[#F5F7F9] hover:bg-slate-200 border border-[#E0E6ED] disabled:opacity-50 text-[#0D1728] text-sm font-semibold px-3.5 rounded-lg cursor-pointer';

// THE PRICE CARD on the Teaching page (the CEO's Teaching Page Redesign, section 12): what a family pays for an hour, large, with what Tutorlage keeps and what the tutor receives beside it. Every figure is the
// live one (the level's price points, the real commission); the filled part of the track is the real price between the real bounds.
export const PriceSliderView: React.FC<PriceSliderViewProps> = ({ options, value, busy, note, onChange, onSave, onLevel }) => {
  const split = splitOf(options.points, value);
  const current = options.chosen ?? options.max;
  const locked = options.changeFrom !== null; // changed within the limit: the figures stay to read, nothing can be moved
  const still = busy || locked;
  return (
    <section data-price-slider aria-label={PRICE_COPY.title} className="bg-white border border-[#E0E6ED] rounded-xl md:rounded-2xl p-3.5 md:p-4 shadow-[0_2px_5px_rgba(15,23,42,0.03),0_6px_16px_rgba(15,23,42,0.025)] min-w-0">
      <div className="flex items-center gap-2.5">
        <Layers className="w-[22px] h-[22px] md:w-6 md:h-6 text-[#008C32] shrink-0" strokeWidth={2} aria-hidden="true" />
        <h3 className="text-lg md:text-xl font-bold text-[#0D1728] leading-tight">{PRICE_COPY.title}</h3>
      </div>
      <p className="text-[13px] text-slate-600 leading-relaxed mt-1.5">{PRICE_COPY.help(options.min, options.max)} {PRICE_COPY.onlyPage}</p>
      {options.changeDays > 0 && <p data-price-limit className="text-[13px] font-semibold text-slate-700 leading-relaxed mt-2">{locked ? PRICE_COPY.locked(options.changeFrom!) : PRICE_COPY.limit(options.changeDays)}</p>}
      <div className="mt-3 rounded-xl bg-[#F5F7F9] border border-[#E0E6ED] p-3 md:p-3.5">
        <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
          <label htmlFor="my-price" className="block text-[22px] md:text-[26px] font-extrabold text-[#0D1728] leading-tight">{PRICE_COPY.families(value)}</label>
          <p aria-live="polite" data-price-split className="text-xs md:text-[13px] font-semibold text-[#08752F] bg-[#D1FAE5] rounded-lg px-3 py-2 max-w-[17rem] leading-snug">{split ? PRICE_COPY.split(split.ours, split.pct, split.yours) : ''}</p>
        </div>
        <input id="my-price" type="range" min={options.min} max={options.max} step={1} value={value} disabled={still} onChange={(e) => onChange(Number(e.target.value))}
          aria-valuetext={`R${value}`} style={{ ['--fill-percent' as string]: `${fillPercent(value, options.min, options.max)}%` }} className="price-slider block mt-3 mb-1 cursor-pointer" />
        <div className="flex justify-between text-xs text-slate-600" aria-hidden="true"><span>R{options.min}</span><span>R{options.max}</span></div>
      </div>
      <div className="flex justify-between gap-2 mt-3">
        <button type="button" onClick={() => onChange(value - 1)} disabled={still || value <= options.min} className={step}>{PRICE_COPY.less}</button>
        <button type="button" onClick={() => onChange(value + 1)} disabled={still || value >= options.max} className={step}>{PRICE_COPY.more}</button>
      </div>
      <div className="flex flex-wrap gap-2 mt-3">
        <button type="button" onClick={onSave} disabled={still || value === current} className="teaching-button min-h-11 md:min-h-10 bg-[#00852E] hover:bg-[#006F29] disabled:opacity-50 text-white text-sm font-semibold px-4 rounded-lg cursor-pointer">{PRICE_COPY.save}</button>
        {options.chosen !== null && (
          <button type="button" onClick={onLevel} disabled={still} className={step}>{PRICE_COPY.level}</button>
        )}
      </div>
      {note && <p role="status" className="text-[13px] font-semibold text-slate-700 mt-2">{note}</p>}
    </section>
  );
};
