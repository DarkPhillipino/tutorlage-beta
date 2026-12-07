import React from 'react';
import { BRAND_MARK_URL } from '../lib/brandMark';

// The round logo mark that sits beside the word "Tutorlage" (CEO, 7 Dec 2026). The word is next to it, so a screen reader hears nothing extra.
export const BrandMark: React.FC<{ className?: string }> = ({ className = 'w-8 h-8' }) => (
  <img src={BRAND_MARK_URL} alt="" width={32} height={32} className={`${className} rounded-full shrink-0`} data-brand-mark />
);
