import React, { useEffect, useRef, useState } from 'react';
import { Check, Copy, HelpCircle, Mail, MessageSquare, Phone } from 'lucide-react';
import { Link } from 'react-router-dom';
import { BUSINESS_INFO, SUPPORT_EMAIL } from '../lib/businessInfo';

// THE HELP BUTTON IN THE TOP BAR (PM line 151, fault 11). It was a bare e-mail link: on a computer with no mail program set up, pressing it showed nothing at all.
// Now it opens a small box with the address and the phone number written out, an e-mail link for those who do have a mail program, and a button that copies the address.
// `tone="dark"`: white words for a navy bar (the public About page, 10 Dec 2026); the box that opens is the same.
export const HelpMenu: React.FC<{ label: string; tone?: 'light' | 'dark' }> = ({ label, tone = 'light' }) => {
  const dark = tone === 'dark';
  const [open, setOpen] = useState(false);
  const [copied, setCopied] = useState(false);
  const box = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!open) return;
    const away = (e: MouseEvent | TouchEvent) => {
      if (box.current && !box.current.contains(e.target as Node)) setOpen(false);
    };
    const escape = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setOpen(false);
    };
    document.addEventListener('mousedown', away);
    document.addEventListener('touchstart', away);
    document.addEventListener('keydown', escape);
    return () => {
      document.removeEventListener('mousedown', away);
      document.removeEventListener('touchstart', away);
      document.removeEventListener('keydown', escape);
    };
  }, [open]);

  const copy = async () => {
    try {
      await navigator.clipboard.writeText(SUPPORT_EMAIL);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 2500);
    } catch {
      // no clipboard here: the address is written out above, to select by hand
    }
  };

  return (
    <div ref={box} className="sm:relative shrink-0">
      <button
        type="button"
        onClick={() => setOpen((v) => !v)}
        aria-label={label}
        aria-expanded={open}
        aria-haspopup="true"
        className={dark
          ? 'help-dark min-h-11 min-w-11 justify-center px-2.5 sm:px-3 rounded-lg text-[15px] font-medium text-white hover:bg-white/10 flex items-center space-x-1.5 transition-colors cursor-pointer'
          : 'px-2.5 sm:px-3 py-2 sm:py-1.5 rounded-full text-sm font-semibold text-[#0F172A] hover:bg-slate-100 flex items-center space-x-1.5 transition-colors cursor-pointer'}
      >
        <HelpCircle className={`sm:hidden ${dark ? "w-6 h-6 text-white" : "w-4 h-4 text-[#0F172A]"}`} />
        <span className="hidden sm:inline">{label}</span>
      </button>
      {open && (
        <div
          data-help-box
          className="absolute left-4 right-4 top-full mt-1 sm:left-auto sm:right-0 sm:top-auto sm:mt-2 sm:w-80 bg-white rounded-xl shadow-xl border border-slate-200 p-4 z-50 text-left"
        >
          <p className="text-sm font-extrabold text-[#0F172A]">Need help?</p>
          <p className="text-xs text-slate-600 mt-1 leading-relaxed">Write to us or phone us. We read every message.</p>
          <a href={`mailto:${SUPPORT_EMAIL}`} className="mt-3 flex items-center gap-2 min-h-11 text-sm font-bold text-[#15803D] hover:underline break-all">
            <Mail className="w-4 h-4 shrink-0" aria-hidden="true" /> {SUPPORT_EMAIL}
          </a>
          <button
            type="button"
            onClick={copy}
            className="inline-flex items-center gap-1.5 min-h-11 px-3 rounded-lg border border-slate-300 text-xs font-bold text-[#0F172A] hover:bg-slate-50 cursor-pointer"
          >
            {copied ? <Check className="w-4 h-4 text-[#15803D]" aria-hidden="true" /> : <Copy className="w-4 h-4" aria-hidden="true" />}
            {copied ? 'Address copied' : 'Copy the address'}
          </button>
          {BUSINESS_INFO.phone && (
            <a href={`tel:${BUSINESS_INFO.phone.replace(/\s+/g, '')}`} className="mt-1 flex items-center gap-2 min-h-11 text-sm font-bold text-[#0F172A] hover:underline">
              <Phone className="w-4 h-4 shrink-0 text-[#15803D]" aria-hidden="true" /> {BUSINESS_INFO.phone}
            </a>
          )}
          <Link
            to="/support"
            state={{ category: 'general', page: typeof window === 'undefined' ? undefined : window.location.pathname }}
            onClick={() => setOpen(false)}
            className="mt-2 pt-2 border-t border-slate-200 flex items-center gap-2 min-h-11 text-sm font-bold text-[#15803D] hover:underline"
          >
            <MessageSquare className="w-4 h-4 shrink-0" aria-hidden="true" /> Share feedback or report a website problem
          </Link>
        </div>
      )}
    </div>
  );
};
