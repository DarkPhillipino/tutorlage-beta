import React from 'react';

// An 8px progress bar with its label and count.
export const ProgressBar: React.FC<{ label: string; done: number; total: number }> = ({ label, done, total }) => (
  <div>
    <div className="flex justify-between gap-3 text-[13px] text-[#475569] mb-1"><span>{label}</span><span className="font-semibold text-[#0D1728] whitespace-nowrap">{done} of {total}</span></div>
    <div className="h-2 rounded-full bg-[#E2E8F0] overflow-hidden" role="progressbar" aria-label={label} aria-valuemin={0} aria-valuemax={total} aria-valuenow={done}>
      <div className="h-full bg-[#00852E] rounded-full" style={{ width: `${total ? Math.min(100, (done / total) * 100) : 0}%` }} />
    </div>
  </div>
);
