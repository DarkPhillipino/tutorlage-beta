import React from 'react';
import { Link } from 'react-router-dom';
import { ClipboardList } from 'lucide-react';
import { STATUS_COPY, type TutorStatus } from '../lib/tutorStatus';

// Where an application stands, on the Teach screen, until the tutor is approved. Shows nothing for an approved tutor or an older database.
export const TutorStatusView: React.FC<{ status: TutorStatus | null }> = ({ status }) => {
  if (!status || status.verified) return null;
  const group = (title: string, lines: string[], tone: string) =>
    lines.length === 0 ? null : (
      <div className="mt-2">
        <p className={`text-[11px] font-bold uppercase tracking-wider ${tone}`}>{title}</p>
        <ul className="mt-1 space-y-1">
          {lines.map((line) => (
            <li key={line} className="text-xs text-slate-700 leading-snug">{line}</li>
          ))}
        </ul>
      </div>
    );
  return (
    <section data-tutor-status aria-label={STATUS_COPY.title} className="bg-white border border-slate-200 rounded-2xl px-4 py-3 mb-4">
      <h3 className="text-sm font-bold text-[#0F172A] flex items-center gap-2">
        <ClipboardList className="w-4 h-4 text-[#15803D] shrink-0" /> {STATUS_COPY.title}
      </h3>
      {group(STATUS_COPY.todo, status.todo, 'text-amber-700')}
      {group(STATUS_COPY.waiting, status.waiting, 'text-slate-500')}
      {status.todo.length === 0 && status.waiting.length === 0 && <p className="text-xs text-slate-700 mt-2">{STATUS_COPY.nothing}</p>}
      {status.todo.length > 0 && (
        <Link to="/tutor-documents" className="inline-block mt-3 text-xs font-bold text-[#15803D] hover:underline py-1">
          {STATUS_COPY.documents}
        </Link>
      )}
    </section>
  );
};
