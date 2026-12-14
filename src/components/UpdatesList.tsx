import React from 'react';
import { Link } from 'react-router-dom';
import { publishedUpdates, updateDateLabel, type UpdateAudience, type UpdateEntry } from '../lib/updates';

// Students are not "families" (PM line 193 a).
const AUDIENCE_LABEL: Record<UpdateAudience, string> = { Everyone: 'For everyone', Families: 'For learners and parents', Tutors: 'For tutors' };

// What's New, the body of /updates (plan 5.6). Given every entry, it shows the published ones only, newest first, so a draft can never reach the screen from
// here. Cream page, white cards, green only for the category mark and the links; the navy is the top bar and the footer around it.
export const UpdatesList: React.FC<{ entries: readonly UpdateEntry[]; onOpened?: (id: string) => void }> = ({ entries, onOpened }) => {
  const shown = publishedUpdates(entries);
  return (
    <div className="max-w-3xl mx-auto px-5 sm:px-6 py-10 sm:py-14">
      <h1 className="font-serif text-3xl sm:text-4xl text-[#0F172A] mb-3">What's New</h1>
      <p className="text-base text-slate-700 leading-relaxed mb-8">The improvements we've made to Tutorlage, newest first. We only list changes that are live.</p>

      {shown.length === 0 ? (
        <p data-updates-empty className="bg-white border border-slate-200 rounded-2xl p-6 text-sm text-slate-700">
          Nothing is listed here yet.
        </p>
      ) : (
        <ol className="space-y-4">
          {shown.map((e) => (
            <li key={e.id}>
              <article id={e.slug} data-update={e.id} className="bg-white border border-slate-200 rounded-2xl p-5 sm:p-6 scroll-mt-24">
                <p className="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-slate-600 mb-2">
                  <time dateTime={e.publishedDate}>{updateDateLabel(e.publishedDate)}</time>
                  <span className="rounded-full border border-emerald-200 bg-emerald-50 px-2 py-0.5 font-bold text-[#166534]">{e.category}</span>
                  <span>{AUDIENCE_LABEL[e.audience]}</span>
                </p>
                <h2 className="text-lg font-bold text-[#0F172A] mb-2">{e.title}</h2>
                <p className="text-sm text-slate-700 leading-relaxed">{e.summary}</p>
                {e.detail && (
                  <details className="mt-2" onToggle={(event) => { if (event.currentTarget.open) onOpened?.(e.id); }}>
                    <summary className="inline-block cursor-pointer py-1 text-sm font-bold text-[#15803D]">See more</summary>
                    <p className="mt-1 text-sm text-slate-700 leading-relaxed">{e.detail}</p>
                  </details>
                )}
                {e.relatedRoute && (
                  <p className="mt-2">
                    <Link to={e.relatedRoute} className="inline-block py-1 text-sm font-bold text-[#15803D] underline underline-offset-4">
                      {e.relatedLabel}
                    </Link>
                  </p>
                )}
              </article>
            </li>
          ))}
        </ol>
      )}
    </div>
  );
};
