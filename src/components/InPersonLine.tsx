import React from 'react';
import { MapPin } from 'lucide-react';
import { IN_PERSON_COPY } from '../lib/inPerson';

// Shown on a booked lesson in place of the video call and the meeting link: where it is held.
export const InPersonLine: React.FC<{ place: string }> = ({ place }) => (
  <div data-in-person className="flex items-start gap-2 bg-[#FAF7F2] border border-slate-200 rounded-lg px-3 py-2">
    <MapPin className="w-3.5 h-3.5 shrink-0 mt-0.5 text-[#15803D]" aria-hidden="true" />
    <div className="min-w-0">
      <p className="text-xs font-bold text-[#0F172A] break-words">{IN_PERSON_COPY.line(place)}</p>
      <p className="text-[11px] text-slate-600">{IN_PERSON_COPY.noCall}</p>
    </div>
  </div>
);
