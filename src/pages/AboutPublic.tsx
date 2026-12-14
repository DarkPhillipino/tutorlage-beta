import React, { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { Menu, X } from 'lucide-react';
import { AboutPage } from '../components/AboutPage';
import { HelpMenu } from '../components/HelpMenu';
import { Footer } from '../components/Footer';
import { useAuth } from '../lib/AuthContext';
import { useFoundingGateOn } from '../lib/foundingGatePublic';
import { BrandMark, BrandWords } from '../components/BrandMark';

// The public /about address (so a visitor, a parent or a payment provider's reviewer can read it without signing in). The same page
// also sits in the signed-in app's menu. PM line 151, fault 12: it has the same kind of top bar as the rest of the site (the name, Help, and a way in).
// 10 Dec 2026 (About page redesign): the bar is navy with a green line under About; below 1024 px the links fold into a menu button. The destinations
// are the ones the site already has: the start page, the tutor sign-up (or the founding list while its gate is on), this page, Help, and sign in.
// There is no public prices page, so there is no Pricing link. The site footer closes the page.
// 11 Dec 2026: /updates (pages/Updates.tsx) uses the same bar, with no link marked as the current page.
export const AboutTopBar: React.FC<{ current?: 'about' | null }> = ({ current = 'about' }) => {
  const { user } = useAuth();
  const gateOn = useFoundingGateOn();
  const [open, setOpen] = useState(false);

  useEffect(() => {
    if (!open) return;
    const escape = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setOpen(false);
    };
    document.addEventListener('keydown', escape);
    return () => document.removeEventListener('keydown', escape);
  }, [open]);

  const links = [
    { to: '/', label: 'Find a Tutor' },
    ...(user ? [] : [{ to: gateOn ? '/teach' : '/signup/tutor', label: 'Become a Tutor' }]),
    { to: '/about', label: 'About', current: current === 'about' },
  ];
  const buttons = user ? (
    <Link to="/" className="ab-btn ab-btn--solid">Open Tutorlage</Link>
  ) : (
    <>
      <Link to="/login" className="ab-btn ab-btn--outline">Sign in</Link>
      <Link to="/login" className="ab-btn ab-btn--solid">Get Started</Link>
    </>
  );

  return (
    <header className="ab-nav">
      <div className="ab-nav__inner">
        <Link to="/" className="ab-nav__logo">
          <BrandMark className="w-9 h-9 sm:w-10 sm:h-10" />
          <BrandWords sloganClassName="text-[10px] sm:text-[11px] text-slate-300" />
        </Link>

        <nav aria-label="Main" className="ab-nav__links">
          {links.map((l) => (
            <Link key={l.label} to={l.to} aria-current={l.current ? 'page' : undefined} className={l.current ? 'is-current' : undefined}>
              {l.label}
            </Link>
          ))}
        </nav>

        <div className="ab-nav__help">
          <HelpMenu label="Help" tone="dark" />
        </div>

        <div className="ab-nav__buttons">{buttons}</div>

        <button
          type="button"
          className="ab-nav__burger"
          aria-label={open ? 'Close menu' : 'Open menu'}
          aria-expanded={open}
          aria-controls="ab-mobile-menu"
          onClick={() => setOpen((v) => !v)}
        >
          {open ? <X className="ab-nav__burger-icon" aria-hidden="true" /> : <Menu className="ab-nav__burger-icon" aria-hidden="true" />}
        </button>
      </div>

      {open && (
        <nav id="ab-mobile-menu" aria-label="Main (menu)" className="ab-nav__menu">
          {links.map((l) => (
            <Link key={l.label} to={l.to} aria-current={l.current ? 'page' : undefined} className={l.current ? 'is-current' : undefined} onClick={() => setOpen(false)}>
              {l.label}
            </Link>
          ))}
          <div className="ab-nav__menu-buttons">{buttons}</div>
        </nav>
      )}
    </header>
  );
};

export default function AboutPublic() {
  return (
    <div className="min-h-screen bg-[#FAF7F2] flex flex-col">
      <AboutTopBar />
      <main className="flex-1">
        <AboutPage />
      </main>
      <Footer flush />
    </div>
  );
}
