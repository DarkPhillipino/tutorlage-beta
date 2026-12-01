import React from 'react';
import { REQUEST_PRICE_COPY, type RequestPriceOptions, readNamedPrice } from '../lib/requestPrice';

// The box under the chosen price level.
export const RequestPriceBox: React.FC<{ options: RequestPriceOptions | null; text: string; tutorName?: string; onText: (value: string) => void }> = ({ options, text, tutorName, onText }) => {
  if (!options) return null;
  const named = readNamedPrice(text, options);
  return (
    <div data-request-price className="mb-6 px-4 py-3 rounded-xl bg-white border border-slate-200 space-y-2">
      {options.tutorPrice !== null && <p data-tutor-price className="text-xs font-bold text-[#0F172A]">{REQUEST_PRICE_COPY.tutorPrice(tutorName, options.tutorPrice)}</p>}
      {options.named && (
        <>
          <label className="block text-xs font-bold text-slate-700">
            {REQUEST_PRICE_COPY.label}
            <input type="text" inputMode="numeric" maxLength={6} value={text} onChange={(e) => onText(e.target.value)} aria-describedby="named-price-help" aria-invalid={named === 'wrong'}
              className="mt-1 block w-full min-h-11 bg-white border border-slate-300 rounded-xl px-3 py-2 text-base font-normal text-[#0F172A]" />
          </label>
          <p id="named-price-help" className="text-[11px] text-slate-600 leading-relaxed">{REQUEST_PRICE_COPY.help(options.min, options.max)}</p>
          <p aria-live="polite" className={`text-xs font-semibold ${named === 'wrong' ? 'text-rose-700' : 'text-[#15803D]'}`}>
            {named === 'wrong' ? REQUEST_PRICE_COPY.wrong(options.min, options.max) : named !== null ? REQUEST_PRICE_COPY.chosen(named) : ''}
          </p>
        </>
      )}
    </div>
  );
};
