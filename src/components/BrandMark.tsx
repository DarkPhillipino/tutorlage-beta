import React from 'react';
import { BRAND_MARK_URL, SLOGAN } from '../lib/brandMark';

// The round logo mark that sits beside the word "Tutorlage" (CEO, 7 Dec 2026). The word is next to it, so a screen reader hears nothing extra.
export const BrandMark: React.FC<{ className?: string }> = ({ className = 'w-8 h-8' }) => (
  <img src={BRAND_MARK_URL} alt="" width={32} height={32} className={`${className} rounded-full shrink-0`} data-brand-mark />
);

// The name with the slogan under it (CEO, 7 Dec 2026): used beside the mark where there is room. The compact signed-in header keeps the name alone.
export const BrandWords: React.FC<{ sloganClassName?: string }> = ({ sloganClassName = 'text-[11px] text-slate-600' }) => (
  <span className="flex flex-col gap-1 leading-none text-left">
    <span>Tutorlage</span>{' '}
    <span className={`${sloganClassName} font-semibold tracking-normal whitespace-nowrap`} data-slogan>{SLOGAN}</span>
  </span>
);
