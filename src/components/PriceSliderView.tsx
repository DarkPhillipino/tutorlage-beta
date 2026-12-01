import React from 'react';
import { PRICE_COPY, type PriceOptions, splitOf } from '../lib/priceSlider';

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

const step = 'min-h-11 bg-slate-100 hover:bg-slate-200 disabled:opacity-50 text-[#0F172A] text-xs font-bold px-3 rounded-xl cursor-pointer';

export const PriceSliderView: React.FC<PriceSliderViewProps> = ({ options, value, busy, note, onChange, onSave, onLevel }) => {
  const split = splitOf(options.points, value);
  const current = options.chosen ?? options.max;
  const locked = options.changeFrom !== null; // changed within the limit: the figures stay to read, nothing can be moved
  const still = busy || locked;
  return (
    <section data-price-slider aria-label={PRICE_COPY.title} className="bg-white border border-slate-200 rounded-2xl px-4 py-3">
      <h3 className="text-sm font-bold text-[#0F172A]">{PRICE_COPY.title}</h3>
      <p className="text-xs text-slate-600 leading-relaxed mt-1">{PRICE_COPY.help(options.min, options.max)} {PRICE_COPY.onlyPage}</p>
      {options.changeDays > 0 && <p data-price-limit className="text-xs font-semibold text-slate-700 leading-relaxed mt-2">{locked ? PRICE_COPY.locked(options.changeFrom!) : PRICE_COPY.limit(options.changeDays)}</p>}
      <label htmlFor="my-price" className="block text-lg font-extrabold text-[#0F172A] mt-2">{PRICE_COPY.families(value)}</label>
      <input id="my-price" type="range" min={options.min} max={options.max} step={1} value={value} disabled={still} onChange={(e) => onChange(Number(e.target.value))}
        aria-valuetext={`R${value}`} className="w-full h-11 accent-[#15803D] cursor-pointer" />
      <div className="flex justify-between gap-2">
        <button type="button" onClick={() => onChange(value - 1)} disabled={still || value <= options.min} className={step}>{PRICE_COPY.less}</button>
        <button type="button" onClick={() => onChange(value + 1)} disabled={still || value >= options.max} className={step}>{PRICE_COPY.more}</button>
      </div>
      <p aria-live="polite" data-price-split className="text-xs font-semibold text-slate-700 mt-2">{split ? PRICE_COPY.split(split.ours, split.pct, split.yours) : ''}</p>
      <div className="flex flex-wrap gap-2 mt-3">
        <button type="button" onClick={onSave} disabled={still || value === current} className="min-h-11 bg-[#15803D] hover:bg-[#166534] disabled:opacity-50 text-white text-xs font-bold px-4 rounded-xl cursor-pointer">{PRICE_COPY.save}</button>
        {options.chosen !== null && (
          <button type="button" onClick={onLevel} disabled={still} className={step}>{PRICE_COPY.level}</button>
        )}
      </div>
      {note && <p role="status" className="text-xs font-semibold text-slate-700 mt-2">{note}</p>}
    </section>
  );
};
