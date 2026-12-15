import React, { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { Baby, BadgeCheck, BookOpenCheck, CircleCheck, FileSearch, GraduationCap, ShieldCheck, TriangleAlert, UserRoundSearch } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { SafeguardingFormCard } from './SafeguardingFormCard';
import { CARD, HeadingRow, SECONDARY_BUTTON, type IconType } from './TeachingSummaryCards';
import { ProgressBar } from './ProgressBar';
import { CAN_TEACH, STATUS_MESSAGE, checklist, fetchDashboard, waitingOn, type Dashboard, type ItemAction, type ItemKey } from '../lib/safeguardingReadiness';
import { COURSE_PATH } from '../lib/safeguardingCourse';
import { SAFEGUARDING_PATH } from '../lib/safeguardingForm';

// SAFEGUARDING PHASE 4 (CEO source s61 to s64): one checklist on the Teaching page's Profile & verification tab. While safeguarding is switched off it draws
// what was there before (the form card, itself empty when the form is closed).

const ICON: Record<ItemKey, IconType> = { identity: BadgeCheck, discipline: GraduationCap, training: BookOpenCheck, criminal: FileSearch, nrso: UserRoundSearch, ncpr: Baby };

export const ChecklistView: React.FC<{ data: Dashboard; onAction: (to: ItemAction['to']) => void }> = ({ data, onAction }) => {
  const groups = waitingOn(data);
  const amber = data.status === 'hold' || data.status === 'renewal';
  return (
    <section data-safeguarding-checklist className={`${CARD} !rounded-xl`} aria-label="Your verification checklist">
      <HeadingRow icon={ShieldCheck} title="Your verification checklist" />
      <div role="status" data-teaching-status={data.status} className={`rounded-xl px-4 py-3 mb-4 flex gap-3 ${amber ? 'bg-[#FEF3C7] text-[#78350F]' : data.status === 'eligible' ? 'bg-[#D1FAE5] text-[#064E2B]' : 'bg-[#EEF2F6] text-[#1E293B]'}`}>
        {amber ? <TriangleAlert className="w-[22px] h-[22px] shrink-0 mt-0.5" aria-hidden="true" /> : data.status === 'eligible' ? <CircleCheck className="w-[22px] h-[22px] shrink-0 mt-0.5" aria-hidden="true" /> : <ShieldCheck className="w-[22px] h-[22px] shrink-0 mt-0.5" aria-hidden="true" />}
        <div className="min-w-0">
          <p className="text-[15px] font-bold">{CAN_TEACH[data.status]}</p>
          <p className="text-[14px] leading-snug mt-0.5">{STATUS_MESSAGE[data.status]}</p>
        </div>
      </div>

      {(data.form_open || data.screening.total > 0) && (
        <div className="grid gap-3 sm:grid-cols-2 mb-4">
          <ProgressBar label="Your form" done={data.form.done} total={data.form.total} />
          <ProgressBar label="Official checks" done={data.screening.done} total={data.screening.total} />
        </div>
      )}
      {data.open_requests > 0 && (
        <p className="rounded-lg bg-[#FEF3C7] text-[#78350F] text-[14px] px-3 py-2 mb-3">Tutorlage asked you to check part of your safeguarding information. Open the form to see what to change.</p>
      )}

      <ul className="divide-y divide-[#E0E6ED] border-y border-[#E0E6ED]">
        {checklist(data).map((row) => {
          const Icon = ICON[row.key];
          const done = row.status === 'done';
          return (
            <li key={row.key} data-item={row.key} data-item-status={row.status} className="flex flex-wrap items-center gap-x-3 gap-y-2 min-h-[72px] py-3">
              <span className={`w-10 h-10 rounded-full flex items-center justify-center shrink-0 ${done ? 'bg-[#D1FAE5] text-[#075D30]' : row.status === 'problem' ? 'bg-[#FEF3C7] text-[#92400E]' : 'bg-[#EEF2F6] text-[#475569]'}`}>
                {done ? <CircleCheck className="w-[22px] h-[22px]" aria-hidden="true" /> : <Icon className="w-[22px] h-[22px]" aria-hidden="true" />}
              </span>
              <div className="flex-1 min-w-[11rem]">
                <p className="text-[15px] font-semibold text-[#0D1728] leading-snug">
                  {row.title} <span className={`ml-1 text-[12px] font-bold whitespace-nowrap ${done ? 'text-[#075D30]' : row.status === 'action' || row.status === 'problem' ? 'text-[#92400E]' : 'text-[#475569]'}`}>· {row.word}</span>
                </p>
                <p className="text-[13px] text-[#475569] leading-snug mt-0.5">{row.text}</p>
              </div>
              {row.action && <button type="button" onClick={() => onAction(row.action!.to)} className={`${SECONDARY_BUTTON} w-full sm:w-auto`}>{row.action.label}</button>}
            </li>
          );
        })}
      </ul>

      {groups.length > 0 && (
        <dl className="mt-3 space-y-1.5" data-waiting-on>
          {groups.map((g) => (
            <div key={g.heading} className="text-[13px] leading-snug"><dt className="inline font-bold text-[#0D1728]">{g.heading}: </dt><dd className="inline text-[#475569]">{g.titles.join(', ')}</dd></div>
          ))}
        </dl>
      )}
    </section>
  );
};

export const SafeguardingChecklist: React.FC<{ onDocuments: () => void; onSubjects: () => void }> = ({ onDocuments, onSubjects }) => {
  const navigate = useNavigate();
  const [data, setData] = useState<Dashboard | null | undefined>(undefined);
  useEffect(() => {
    let live = true;
    fetchDashboard(supabase).then((d) => live && setData(d));
    return () => { live = false; };
  }, []);
  if (data === undefined) return null;
  if (!data) return <SafeguardingFormCard />;
  const go = (to: ItemAction['to']) => {
    if (to === 'documents') onDocuments();
    else if (to === 'subjects') onSubjects();
    else { navigate(to === 'course' ? COURSE_PATH : SAFEGUARDING_PATH); window.scrollTo({ top: 0 }); }
  };
  return <ChecklistView data={data} onAction={go} />;
};
