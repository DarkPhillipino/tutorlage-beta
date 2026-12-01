import React, { useCallback, useEffect, useState } from 'react';
import { BookOpen, CheckCircle2 } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { type Tier1Module, fetchTier1Modules } from '../lib/tier1';
import { SAFEGUARDING_COPY, fetchSafeguardingDone } from '../lib/safeguarding';
import { ModuleCheck } from './ModuleCheck';
import { fetchModule7Offered } from '../lib/module7';

// Module 7 and the code of conduct, inside tutor sign-up (sign-up automation, stage 0). No subject can be approved without them, and they sat
// inside the "70% route" panel on the Teach screen, where tutors did not find them. It does not hold up sending the documents. A database
// or a tutor it cannot be read for shows nothing.
export const SafeguardingCard: React.FC<{ tutorId: string }> = ({ tutorId }) => {
  const [module7, setModule7] = useState<Tier1Module | null>(null);
  const [done, setDone] = useState<boolean | null>(null);
  const [open, setOpen] = useState(false);

  const load = useCallback(() => {
    // Only where the database offers Module 7 to this tutor (off by the CEO, 29 Nov 2026, and never for a qualified teacher).
    Promise.all([fetchTier1Modules(), fetchSafeguardingDone(supabase, tutorId), fetchModule7Offered(supabase)])
      .then(([modules, finished, offered]) => {
        setModule7(offered ? modules.find((m) => m.module === 7) ?? null : null);
        setDone(finished);
      })
      .catch(() => setDone(null));
  }, [tutorId]);
  useEffect(load, [load]);

  if (!module7 || done === null) return null;
  return (
    <section aria-label={SAFEGUARDING_COPY.title} data-safeguarding className={`mt-4 rounded-2xl border p-4 ${done ? 'border-emerald-200 bg-emerald-50/40' : 'border-slate-200 bg-white'}`}>
      <div className="flex items-start gap-2.5">
        {done ? <CheckCircle2 className="w-5 h-5 text-[#15803D] shrink-0 mt-0.5" /> : <BookOpen className="w-5 h-5 text-slate-400 shrink-0 mt-0.5" />}
        <div className="min-w-0">
          <h3 className="text-sm font-bold text-[#0F172A] leading-snug">{SAFEGUARDING_COPY.title}</h3>
          <p className="text-xs text-slate-500 leading-relaxed mt-1">{done ? SAFEGUARDING_COPY.done : SAFEGUARDING_COPY.help}</p>
        </div>
      </div>
      {!done && (
        <div className="mt-3 ml-7">
          <button type="button" onClick={() => setOpen(!open)} aria-expanded={open} className="text-xs font-bold px-4 py-3 rounded-xl bg-slate-100 hover:bg-slate-200 text-[#0F172A] cursor-pointer">
            {open ? SAFEGUARDING_COPY.close : SAFEGUARDING_COPY.open}
          </button>
          {open && (
            <div className="mt-3 text-xs text-slate-700 space-y-2">
              <p className="font-semibold">{module7.summary}</p>
              <div className="whitespace-pre-line">{module7.content}</div>
              <ModuleCheck onPassed={load} />
            </div>
          )}
        </div>
      )}
    </section>
  );
};
