import React, { useState } from 'react';
import { REQUEST_PRICE_COPY, type RequestPriceOptions, readNamedPrice } from '../lib/requestPrice';

// The box under the chosen price level. Short on purpose (PM line 151 follow-up): the price box, the chosen level and the chosen format all sit in the left panel of the
// request screen, and Search must still show without scrolling on a 1280 x 585 window. So: the tutor's price on one line, the naming field on the same line as its label,
// the hint on one line, and the rest of the hint behind "More" (all the words are there; the codes sentence is in it, and it is in the page text either way).
export const RequestPriceBox: React.FC<{ options: RequestPriceOptions | null; text: string; tutorName?: string; onText: (value: string) => void }> = ({ options, text, tutorName, onText }) => {
  const [more, setMore] = useState(false);
  if (!options) return null;
  const named = readNamedPrice(text, options);
  return (
    <div data-request-price className="mb-3 lg:mb-2 px-4 py-3 lg:py-1.5 rounded-xl bg-white border border-slate-200">
      {options.tutorPrice !== null && <p data-tutor-price className="text-xs font-bold text-[#0F172A]">{REQUEST_PRICE_COPY.tutorPrice(tutorName, options.tutorPrice)}</p>}
      {options.named && (
        <>
          <label className="mt-1 lg:mt-0.5 flex items-center justify-between gap-3 text-xs font-bold text-slate-700">
            <span>{REQUEST_PRICE_COPY.label}</span>
            <input type="text" inputMode="numeric" maxLength={6} value={text} onChange={(e) => onText(e.target.value)} aria-describedby="named-price-help" aria-invalid={named === 'wrong'}
              className="block w-24 shrink-0 min-h-11 lg:min-h-8 bg-white border border-slate-300 rounded-xl px-3 py-2 lg:py-0.5 text-base font-normal text-[#0F172A]" />
          </label>
          <p id="named-price-help" className="relative text-[11px] text-slate-600 leading-snug">
            {REQUEST_PRICE_COPY.helpShort(options.min, options.max)}
            {/* open, on a large screen it floats over what is below it, so opening "More" never pushes the Search button down */}
            <span data-price-more className={more ? 'block mt-1 lg:absolute lg:inset-x-0 lg:top-full lg:z-20 lg:mt-1 lg:bg-white lg:border lg:border-slate-200 lg:rounded-xl lg:shadow-lg lg:p-3' : 'hidden'}>{REQUEST_PRICE_COPY.helpMore(options.max)}</span>{' '}
            <button type="button" onClick={() => setMore((v) => !v)} aria-expanded={more} className="font-bold text-[#15803D] hover:underline cursor-pointer min-h-6">{more ? REQUEST_PRICE_COPY.less : REQUEST_PRICE_COPY.more}</button>
          </p>
          <p aria-live="polite" className={`text-xs font-semibold ${named === 'wrong' ? 'text-rose-700' : 'text-[#15803D]'}`}>
            {named === 'wrong' ? REQUEST_PRICE_COPY.wrong(options.min, options.max) : named !== null ? REQUEST_PRICE_COPY.chosen(named) : ''}
          </p>
        </>
      )}
    </div>
  );
};
