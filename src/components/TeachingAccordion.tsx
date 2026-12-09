import React, { useEffect, useId, useState } from 'react';
import { ChevronDown } from 'lucide-react';

interface TeachingAccordionProps {
  title: string;
  icon: React.ComponentType<{ className?: string; strokeWidth?: number; 'aria-hidden'?: boolean | 'true' }>;
  children: React.ReactNode;
  // Opens by itself when the page is opened at this part (/teaching#public-page).
  openOnHash?: string;
  defaultOpen?: boolean;
  testId?: string;
}

// A panel that opens and closes (the Teaching page's way of keeping every working feature on the page without a wall of cards). The content is always drawn, only hidden while closed, so a
// form half filled in is not lost when it is closed. A panel whose content has nothing to show (a feature that is switched off draws nothing) hides itself altogether, header and all.
export const TeachingAccordion: React.FC<TeachingAccordionProps> = ({ title, icon: Icon, children, openOnHash, defaultOpen = false, testId }) => {
  const [open, setOpen] = useState(defaultOpen);
  const id = useId();
  useEffect(() => {
    if (!openOnHash) return;
    const check = () => { if (window.location.hash === openOnHash) setOpen(true); };
    check();
    window.addEventListener('hashchange', check);
    return () => window.removeEventListener('hashchange', check);
  }, [openOnHash]);
  return (
    <section className="teaching-accordion bg-white border border-[#E0E6ED] rounded-xl" data-teaching-accordion={testId}>
      <h3>
        <button
          type="button"
          aria-expanded={open}
          aria-controls={`${id}-body`}
          onClick={() => setOpen((o) => !o)}
          className="teaching-button w-full min-h-12 flex items-center gap-2.5 px-3.5 text-left rounded-xl cursor-pointer hover:bg-slate-50"
        >
          <Icon className="w-5 h-5 text-[#008C32] shrink-0" strokeWidth={2} aria-hidden="true" />
          <span className="flex-1 min-w-0 text-base font-bold text-[#0D1728]">{title}</span>
          <ChevronDown className={`w-[18px] h-[18px] text-slate-500 shrink-0 transition-transform duration-200 ${open ? 'rotate-180' : ''}`} strokeWidth={2} aria-hidden="true" />
        </button>
      </h3>
      <div id={`${id}-body`} hidden={!open} className="teaching-accordion-body px-3.5 pb-3.5 pt-0.5 min-w-0">{children}</div>
    </section>
  );
};
