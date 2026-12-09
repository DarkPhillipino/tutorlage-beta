import React, { useEffect, useRef } from 'react';
import { X } from 'lucide-react';

interface TeachingDialogProps {
  open: boolean;
  title: string;
  onClose: () => void;
  children: React.ReactNode;
  // Said under the title (optional).
  lead?: string;
}

// A panel for the parts of the Teaching page that open on a button (Set Hours, Edit Profile, Manage Documents, Change Bank Details). A modal up to 560px wide on a desktop and a sheet over the
// whole screen on a phone. Escape closes it, focus goes into it when it opens and back to the button that opened it when it closes, and Tab stays inside it. It changes no data: what is
// inside it is the page's existing, working component.
export const TeachingDialog: React.FC<TeachingDialogProps> = ({ open, title, onClose, children, lead }) => {
  const panel = useRef<HTMLDivElement>(null);
  const opener = useRef<HTMLElement | null>(null);

  useEffect(() => {
    if (!open) return;
    opener.current = document.activeElement as HTMLElement | null;
    const first = panel.current?.querySelector<HTMLElement>('[data-dialog-close]');
    first?.focus();
    const scrollY = window.scrollY;
    const prevOverflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') { e.stopPropagation(); onClose(); return; }
      if (e.key !== 'Tab' || !panel.current) return;
      const items = Array.from(panel.current.querySelectorAll<HTMLElement>('a[href], button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])')).filter((el) => el.offsetParent !== null);
      if (items.length === 0) return;
      const a = items[0];
      const z = items[items.length - 1];
      if (e.shiftKey && document.activeElement === a) { e.preventDefault(); z.focus(); }
      else if (!e.shiftKey && document.activeElement === z) { e.preventDefault(); a.focus(); }
    };
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('keydown', onKey);
      document.body.style.overflow = prevOverflow;
      window.scrollTo({ top: scrollY });
      opener.current?.focus?.();
    };
  }, [open, onClose]);

  if (!open) return null;
  return (
    <div className="fixed inset-0 z-50 flex items-stretch md:items-center justify-center md:p-6" data-teaching-dialog>
      <button type="button" aria-label="Close" tabIndex={-1} onClick={onClose} className="teaching-fade absolute inset-0 bg-slate-900/50 cursor-default" />
      <div ref={panel} role="dialog" aria-modal="true" aria-label={title} className="teaching-rise relative bg-white w-full md:max-w-[560px] md:max-h-[calc(100dvh-3rem)] md:rounded-2xl shadow-2xl flex flex-col overflow-hidden">
        <div className="flex items-start justify-between gap-3 px-4 md:px-5 pt-4 pb-3 border-b border-[#E0E6ED] shrink-0">
          <div className="min-w-0">
            <h2 className="text-lg md:text-xl font-bold text-[#0D1728] leading-tight">{title}</h2>
            {lead && <p className="text-[13px] text-slate-600 mt-0.5">{lead}</p>}
          </div>
          <button type="button" data-dialog-close onClick={onClose} aria-label={`Close ${title}`} className="teaching-icon-button shrink-0 -mr-1 text-slate-600 hover:bg-slate-100">
            <X className="w-5 h-5" aria-hidden="true" />
          </button>
        </div>
        <div className="overflow-y-auto overscroll-contain px-4 md:px-5 py-4 space-y-4 min-w-0">{children}</div>
      </div>
    </div>
  );
};
