import React from 'react';
import type { CENTS_COPY, TutorCents } from '../lib/tutorCents';

// The card itself: pure, so it can be checked without a database.
export const TutorCentsView: React.FC<{ data: TutorCents; copy: typeof CENTS_COPY; formatDay: (iso: string) => string }> = ({ data, copy, formatDay }) => (
  <section data-tutor-cents aria-label={copy.title} className="bg-white rounded-2xl p-4 border border-slate-200 space-y-2">
    <h4 className="text-[11px] font-bold text-slate-500 uppercase tracking-wider">{copy.title}</h4>
    <p className="text-sm font-bold text-[#0F172A]" data-tutor-cents-carry>{copy.carried(data.carryCents)}</p>
    <p className="text-xs text-slate-600">{copy.what}</p>
    <ul className="space-y-2">
      {data.lines.map((l, i) => (
        <li key={`${l.at}-${i}`} data-tutor-cents-line={l.kind} className="border-t border-slate-100 pt-2">
          <div className="flex items-center justify-between gap-3">
            <span className="text-xs font-bold text-[#0F172A] min-w-0">{copy.lineTitle(l.kind)}</span>
            <span className="text-sm font-extrabold text-[#0F172A] shrink-0">{copy.amount(l)}</span>
          </div>
          <p className="text-[11px] text-slate-600">{l.lessonStart ? `Lesson on ${formatDay(l.lessonStart)}. ` : ''}{copy.line(l)}</p>
        </li>
      ))}
    </ul>
  </section>
);
