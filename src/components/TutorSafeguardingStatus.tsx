import React from 'react';
import { Clock3, ShieldCheck } from 'lucide-react';
import { SAFEGUARDING_PUBLIC_COPY as C } from '../lib/publicTutorPage';

// The one line a phone's bottom bar says in place of the Book button.
export function TutorPendingBarNote() {
  return <p className="rounded-xl border border-amber-300 bg-amber-50 px-3 py-2 text-sm font-bold text-amber-950">{C.pendingShort}</p>;
}

// What a family is told about a tutor's safeguarding checks, on the public page and the booking page. The database answers nothing while enforcement is off,
// and never more than "complete" or "pending": no finding, date or reason reaches a visitor, and nothing here calls anyone safe or unsafe (CEO spec s8, s16).
export default function TutorSafeguardingStatus({ status, anchor }: { status: 'complete' | 'pending'; anchor?: React.Ref<HTMLDivElement> }) {
  const pending = status === 'pending';
  return (
    <div ref={anchor} data-safeguarding={status} role={pending ? 'status' : undefined} className={`rounded-xl border px-4 py-3 text-left ${pending ? 'border-amber-300 bg-amber-50 text-amber-950' : 'border-green-300 bg-green-50 text-green-950'}`}>
      <p className="flex items-start gap-2 text-base font-bold">
        {pending ? <Clock3 className="mt-0.5 h-5 w-5 shrink-0" aria-hidden="true" /> : <ShieldCheck className="mt-0.5 h-5 w-5 shrink-0 text-green-700" aria-hidden="true" />}
        <span>{pending ? C.pendingHeading : C.completeHeading}</span>
      </p>
      {pending ? (
        <p className="mt-1 text-sm leading-relaxed">{C.pending}</p>
      ) : (
        <details className="mt-1 text-sm">
          <summary className="cursor-pointer py-1 font-semibold underline underline-offset-2">{C.completeLabel}</summary>
          <p className="mt-1 leading-relaxed">{C.complete}</p>
          <p className="mt-1 leading-relaxed">{C.recipient}</p>
          <p className="mt-1 text-xs leading-relaxed">{C.limit}</p>
        </details>
      )}
    </div>
  );
}
