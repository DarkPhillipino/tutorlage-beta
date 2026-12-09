import React, { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { CalendarDays, CircleUserRound, GraduationCap, House, Layers, Menu, Settings, Target, Video, X } from 'lucide-react';
import { TutorGrowthCard } from './TutorGrowthCard';

export type TutorSection = 'dashboard' | 'teaching' | 'sessions' | 'wallet';

interface TutorShellProps {
  active: TutorSection;
  // The name under "Tutor Account" in the sidebar (the first name on the profile).
  name?: string;
  // The tutor's id, for the "Grow on Tutorlage" card (its ticks are read from the account). Without it the card is not shown.
  tutorId?: string;
  // The video room and the money are each behind a switch; a link to a place that is not open is not shown.
  showVideo: boolean;
  showEarnings: boolean;
  onDashboard: () => void;
  onTeaching: () => void;
  onSessions: () => void;
  onBounties: () => void;
  onEarnings: () => void;
  onSettings: () => void;
  children: React.ReactNode;
}

type Item = { id: string; label: string; icon: React.ComponentType<{ className?: string; strokeWidth?: number; 'aria-hidden'?: boolean | 'true' }>; to?: string; current: boolean; onClick?: () => void };

// THE TUTOR'S FRAME (PM, 9 Dec 2026, CEO's "Tutor dashboard redesign"): a 245px navy sidebar beside a cream workspace, on every tutor screen (the dashboard, the Teaching page,
// Sessions & history and the Wallet). Every link goes to a place that exists. "Reviews" is in the reference but the app has no page for a tutor's reviews, so it is not shown.
// Below the large breakpoint the sidebar is a drawer opened from a Menu button.
export const TutorShell: React.FC<TutorShellProps> = ({ active, name, tutorId, showVideo, showEarnings, onDashboard, onTeaching, onSessions, onBounties, onEarnings, onSettings, children }) => {
  const [open, setOpen] = useState(false);

  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') setOpen(false); };
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [open]);

  const items: Item[] = [
    { id: 'dashboard', label: 'Dashboard', icon: House, current: active === 'dashboard', onClick: onDashboard },
    { id: 'teaching', label: 'Teaching Page', icon: GraduationCap, current: active === 'teaching', onClick: onTeaching },
    { id: 'sessions', label: 'Sessions', icon: CalendarDays, current: active === 'sessions', onClick: onSessions },
    { id: 'bounties', label: 'Bounty Board', icon: Target, current: false, onClick: onBounties },
    ...(showVideo ? [{ id: 'video', label: 'Video Room', icon: Video, current: false, to: '/room' } as Item] : []),
    ...(showEarnings ? [{ id: 'earnings', label: 'Earnings', icon: Layers, current: active === 'wallet', onClick: onEarnings } as Item] : []),
    { id: 'settings', label: 'Settings', icon: Settings, current: false, onClick: onSettings },
  ];

  const nav = (close: boolean) => (
    <>
      <div className="flex items-center gap-3 px-5 pt-6 pb-5">
        <span className="w-11 h-11 rounded-full bg-[#0F5132] flex items-center justify-center shrink-0">
          <CircleUserRound className="w-6 h-6 text-[#22C55E]" strokeWidth={1.8} aria-hidden="true" />
        </span>
        <div className="min-w-0">
          <div className="text-[17px] font-bold text-white leading-tight">Tutor Account</div>
          {name && <div className="text-sm text-slate-300 truncate">{name}</div>}
        </div>
      </div>
      <nav aria-label="Tutor menu" className="px-3 pb-6 space-y-1.5">
        {items.map((it) => {
          const Icon = it.icon;
          const cls = `w-full flex items-center gap-3.5 h-12 px-4 rounded-xl text-[15px] font-semibold text-left transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#22C55E] ${
            it.current ? 'bg-[#08752D] text-white' : 'text-white hover:bg-white/10'
          }`;
          const inner = (
            <>
              <Icon className="w-5 h-5 shrink-0" strokeWidth={1.9} aria-hidden="true" />
              <span>{it.label}</span>
            </>
          );
          return it.to ? (
            <Link key={it.id} to={it.to} className={cls} onClick={() => close && setOpen(false)} data-tutor-nav={it.id}>{inner}</Link>
          ) : (
            <button key={it.id} type="button" aria-current={it.current ? 'page' : undefined} className={cls} data-tutor-nav={it.id} onClick={() => { if (close) setOpen(false); it.onClick?.(); }}>{inner}</button>
          );
        })}
      </nav>
      {tutorId && <TutorGrowthCard tutorId={tutorId} />}
    </>
  );

  return (
    <div className="flex-1 flex w-full bg-[#F8F6F1]" data-tutor-shell>
      {/* The sidebar: from beneath the header to the bottom of the page, the navy stays put while the page scrolls. */}
      <aside className="hidden lg:block w-[245px] shrink-0 bg-[#0D1728]" data-tutor-sidebar>
        <div className="sticky top-[70px] max-h-[calc(100vh-70px)] overflow-y-auto">{nav(false)}</div>
      </aside>

      {open && (
        <div className="lg:hidden fixed inset-0 z-50 flex" role="dialog" aria-modal="true" aria-label="Tutor menu">
          <div className="w-[272px] max-w-[85vw] bg-[#0D1728] overflow-y-auto relative">
            <button type="button" onClick={() => setOpen(false)} aria-label="Close menu" className="absolute top-3 right-3 w-11 h-11 flex items-center justify-center rounded-lg text-white hover:bg-white/10 cursor-pointer">
              <X className="w-5 h-5" aria-hidden="true" />
            </button>
            {nav(true)}
          </div>
          <button type="button" aria-label="Close menu" tabIndex={-1} className="flex-1 bg-black/50 cursor-default" onClick={() => setOpen(false)} />
        </div>
      )}

      <div className="flex-1 min-w-0 flex flex-col">
        <div className="lg:hidden px-4 sm:px-6 pt-4">
          <button type="button" onClick={() => setOpen(true)} aria-expanded={open} className="inline-flex items-center gap-2 min-h-11 px-4 rounded-xl bg-[#0D1728] text-white text-sm font-bold cursor-pointer">
            <Menu className="w-5 h-5" aria-hidden="true" /> Menu
          </button>
        </div>
        {children}
      </div>
    </div>
  );
};
