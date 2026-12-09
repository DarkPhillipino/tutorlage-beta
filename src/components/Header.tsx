import React, { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Globe, ChevronDown, User } from 'lucide-react';
import { SUPPORTED_LANGUAGES } from '../lib/i18n';
import { HelpMenu } from './HelpMenu';
import { NotificationsBell } from './NotificationsBell';
import { WalletChip } from './WalletChip';
import type { AppNotification } from '../types';
import { BrandMark } from './BrandMark';

interface HeaderProps {
  onOpenManageAccount: () => void;
  activeNav: string;
  setActiveNav: (nav: string) => void;
  // Tapping a notification in the bell (16 Oct 2026): App.tsx opens "Sessions & history", or Teach for a tutor.
  onOpenNotification?: (notification: AppNotification) => void;
  // The wallet chip beside the bell (wallets, 2 Nov 2026): App.tsx opens the Wallet page. The chip shows only while the wallet is open.
  onOpenWallet?: () => void;
  // The Learn dashboard (redesign 9 Dec 2026): a taller bar on a wide page. Other screens keep the usual bar.
  dashboard?: boolean;
  // The tutor's screens (9 Dec 2026): a full-width white bar 70px high, to sit above the navy sidebar.
  tutorFrame?: boolean;
}

export const Header: React.FC<HeaderProps> = ({ onOpenManageAccount, activeNav, setActiveNav, onOpenNotification, onOpenWallet, dashboard = false, tutorFrame = false }) => {
  const { t, i18n } = useTranslation();
  const [showAboutDropdown, setShowAboutDropdown] = useState(false);
  const [showLangDropdown, setShowLangDropdown] = useState(false);

  // Schools and Resources are hidden until further notice — kept in the
  // data so they're one flag away from coming back, not deleted outright.
  const mainLinks = [
    { name: t('nav.learn'), id: 'learn', hidden: false },
    { name: t('nav.teach'), id: 'teach', hidden: false },
    { name: t('nav.schools'), id: 'schools', hidden: true },
    { name: t('nav.resources'), id: 'resources', hidden: true },
  ].filter((link) => !link.hidden);

  // Only entries with a real destination. "Verified Educators" (which claimed
  // certification that doesn't exist), "Careers" and "Press & Impact" had no
  // pages behind them and were removed (backlog item 3).
  const aboutLinks = [
    { id: 'about', title: t('about.aboutTutorlage'), desc: 'What we do and how matching works' },
  ];

  const currentLanguage = SUPPORTED_LANGUAGES.find((l) => l.code === i18n.language) ?? SUPPORTED_LANGUAGES[0];

  return (
    <header className="bg-white border-b border-slate-200 sticky top-0 z-40 shadow-xs">
      <div className={`${tutorFrame ? 'lg:px-6' : dashboard ? 'max-w-[1680px] lg:px-10 xl:px-12' : 'max-w-7xl lg:px-8'} mx-auto px-4 sm:px-6`}>
        <div className={`flex items-center justify-between h-16 ${tutorFrame ? 'lg:h-[69px]' : dashboard ? 'lg:h-[84px] dash-nav' : ''}`}>

          {/* Left Side: Brand Logo & Navigation Links. (Phone fix, 18 Nov 2026, 375 px audit: the 32 px gap after the logo belongs to the desktop
              nav only, and the name is a size smaller on a phone, so the wallet chip, bell and account button fit beside it.) */}
          <div className="flex items-center md:space-x-4 lg:space-x-8">
            {/* Logo */}
            <a
              href="#"
              onClick={(e) => { e.preventDefault(); setActiveNav('learn'); }}
              className="inline-flex items-center gap-1.5 sm:gap-2 text-xl sm:text-3xl font-extrabold tracking-tight text-[#0F172A] hover:text-[#15803D] transition-colors"
            >
              <BrandMark className="w-6 h-6 sm:w-9 sm:h-9" />
              Tutorlage
            </a>

            {/* Desktop Left Nav Items */}
            <nav className="hidden md:flex items-center space-x-1">
              {mainLinks.map((link) => (
                <button
                  key={link.id}
                  onClick={() => setActiveNav(link.id)}
                  className={`${dashboard || tutorFrame ? 'px-3 py-2 text-sm lg:px-4 lg:py-2.5 lg:text-base' : 'px-3 py-2 text-sm'} rounded-full font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#147B32] ${
                    activeNav === link.id
                      ? `${dashboard || tutorFrame ? 'bg-[#0B172B]' : 'bg-[#0F172A]'} text-white`
                      : 'text-[#0B172B] hover:bg-slate-100'
                  }`}
                >
                  {link.name}
                </button>
              ))}

              {/* About with Dropdown Arrow */}
              <div className="relative">
                <button
                  onClick={() => setShowAboutDropdown(!showAboutDropdown)}
                  onBlur={() => setTimeout(() => setShowAboutDropdown(false), 200)}
                  className={`${dashboard || tutorFrame ? 'px-3 py-2 text-sm lg:px-4 lg:py-2.5 lg:text-base' : 'px-3 py-2 text-sm'} rounded-full font-semibold text-[#0B172B] hover:bg-slate-100 flex items-center space-x-1.5 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#147B32]`}
                >
                  <span>{t('nav.about')}</span>
                  <ChevronDown className={`w-4 h-4 transition-transform duration-200 ${showAboutDropdown ? 'rotate-180' : ''}`} />
                </button>

                {/* About Dropdown Menu */}
                {showAboutDropdown && (
                  <div className="absolute left-0 mt-2 w-72 bg-white rounded-xl shadow-xl border border-slate-200 py-2 z-50 animate-in fade-in slide-in-from-top-2 duration-150">
                    {aboutLinks.map((item) => (
                      <a
                        key={item.id}
                        href="#"
                        onClick={(e) => {
                          e.preventDefault();
                          setShowAboutDropdown(false);
                          if (item.id === 'about') setActiveNav('about');
                        }}
                        className="block px-4 py-2.5 hover:bg-slate-50 transition-colors"
                      >
                        <div className="text-sm font-bold text-[#0F172A]">{item.title}</div>
                        <div className="text-xs text-slate-500 mt-0.5">{item.desc}</div>
                      </a>
                    ))}
                  </div>
                )}
              </div>
            </nav>
          </div>

          {/* Right Side: Utility Navigation */}
          <div className="flex items-center space-x-0.5 sm:space-x-3">

            {/* Language Selector — hidden 2026-09-09 per CEO request (not deleted; a
                reinstatement suggestion was logged to the PM's game plan under app
                features). Restore by uncommenting this block. */}
            {false && (
            <div className="relative">
              <button
                onClick={() => setShowLangDropdown(!showLangDropdown)}
                onBlur={() => setTimeout(() => setShowLangDropdown(false), 200)}
                className="px-2.5 py-1.5 rounded-full text-sm font-semibold text-[#0F172A] hover:bg-slate-100 flex items-center space-x-1.5 transition-colors"
                aria-label="Select Language"
              >
                <Globe className="w-4 h-4 text-[#0F172A]" />
                <span className="hidden sm:inline">{currentLanguage.code.toUpperCase()}</span>
              </button>

              {showLangDropdown && (
                <div className="absolute right-0 mt-2 w-40 bg-white rounded-xl shadow-lg border border-slate-200 py-1 z-50">
                  {SUPPORTED_LANGUAGES.map((lang) => (
                    <button
                      key={lang.code}
                      onClick={() => { i18n.changeLanguage(lang.code); setShowLangDropdown(false); }}
                      className={`w-full text-left px-4 py-2 text-xs font-semibold hover:bg-slate-100 ${
                        lang.code === i18n.language ? 'text-[#15803D]' : 'text-[#0F172A]'
                      }`}
                    >
                      {lang.label}
                    </button>
                  ))}
                </div>
              )}
            </div>
            )}

            {/* Help Button — hidden 2026-09-09 per CEO request until a real
                support address existed (it was a dead-end alert()). Restored
                2026-10-03 as an email link now that support@ forwards (7v). PM line 151 (2 Dec 2026): it now opens a box with the address and phone
                number written out, because a bare mail link shows nothing on a computer with no mail program. */}
            <HelpMenu label={t('help')} />

            <WalletChip onOpen={onOpenWallet} />

            <NotificationsBell onOpenNotification={onOpenNotification} />

            {/* Manage Account Dropdown Pill Button */}
            <button
              onClick={onOpenManageAccount}
              aria-label={t('manageAccount')}
              className={`${dashboard || tutorFrame ? 'bg-[#0B172B] lg:px-5 lg:py-3 lg:text-base' : 'bg-[#0F172A]'} px-2.5 sm:px-4 py-2 rounded-full text-sm font-bold text-white hover:bg-slate-800 transition-all flex items-center space-x-2 shadow-xs cursor-pointer shrink-0 whitespace-nowrap focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#22C55E] focus-visible:ring-offset-2`}
            >
              <User className={`w-4 h-4 ${dashboard && !tutorFrame ? 'text-white' : 'text-emerald-400'}`} />
              <span className="hidden sm:inline">{t('manageAccount')}</span>
              <ChevronDown className="w-3.5 h-3.5 text-slate-300" />
            </button>

          </div>
        </div>

        {/* Mobile Navigation bar below header for small screens */}
        <div className="flex md:hidden items-center justify-around border-t border-slate-100 py-1.5 text-sm font-semibold text-[#0F172A]">
          {/* PM line 151, fault 17: About is in the phone bar too (on a computer it is the drop-down under About). */}
          {[...mainLinks, { name: t('nav.about'), id: 'about' }].map((link) => (
            <button
              key={link.id}
              onClick={() => setActiveNav(link.id)}
              className={`px-5 py-2 rounded-full ${activeNav === link.id ? 'bg-[#0F172A] text-white' : 'text-slate-700'}`}
            >
              {link.name}
            </button>
          ))}
        </div>

      </div>
    </header>
  );
};
