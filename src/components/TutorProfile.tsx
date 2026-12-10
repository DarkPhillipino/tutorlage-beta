import React, { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import {
  BookOpen, Calculator, CalendarCheck, CalendarDays, Clock, FlaskConical, Globe, GraduationCap, Info, Leaf, Menu, MessageCircle, Users, X, type LucideIcon,
} from 'lucide-react';
import { BrandMark, BrandWords } from './BrandMark';
import { gradesInWords, hoursBlocks, type PublicPageSubject } from '../lib/publicTutorPage';

// THE PUBLIC TUTOR PAGE'S OWN PARTS (CEO's "Public tutor profile redesign" specification, 10 Dec 2026): the public top bar, the photographic banner with the tutor over it, the subject tiles, the
// schedule tiles and the phone booking bar. Everything a visitor reads about the tutor comes from the page's database answer (public_tutor_page); nothing about any one tutor is written here.
// Colours are the specification's: navy #101828 (bar and banner), #142238 (price panel), cream #F8F6F0 page, white cards with #E2E8F0 borders, slate #F1F5F9 tiles, green #15803D only on the Book
// button and real credential ticks. No purple anywhere.

export const PROFILE_CARD = 'bg-white border border-[#E2E8F0] rounded-2xl sm:rounded-[20px] p-4 sm:p-6 shadow-[0_4px_6px_rgba(16,24,40,0.04),0_12px_24px_rgba(16,24,40,0.04)]';
export const PROFILE_HEADING = 'flex items-center gap-2.5 lg:gap-3 text-xl sm:text-[22px] lg:text-2xl 2xl:text-[26px] font-bold text-[#101828] mb-4';
// Laptops and larger (CEO's fidelity correction, 10 Dec 2026): a taller button with a larger label and calendar, in the reference's proportions. Phones keep 60 px and 18 px.
export const BOOK_BUTTON =
  'w-full min-h-[60px] lg:min-h-[62px] 2xl:min-h-[66px] flex items-center justify-center gap-3 bg-[#15803D] hover:bg-[#166534] hover:shadow-[0_4px_12px_rgba(21,128,61,0.15)] text-white rounded-xl text-lg lg:text-xl 2xl:text-[26px] font-bold cursor-pointer transition-[background-color,box-shadow] duration-150 focus-visible:outline-[3px] focus-visible:outline-solid focus-visible:outline-[#15803D] focus-visible:outline-offset-4';

// The page's outer edges from 1280 px: about 6 percent of the width on each side (the CEO's reference), the top bar's logo and buttons at about 4 percent. Between 1024 and 1279 px, 4 percent,
// so the two columns keep room for the price panel and the Book button stays on the first screen of a short laptop window.
export const PROFILE_WIDTH = 'mx-auto w-full max-w-[1320px] lg:max-w-[2000px] px-4 sm:px-6 lg:px-[4vw] xl:px-[6vw]';

const BASE = import.meta.env?.BASE_URL ?? '/';
// Phones (under 768 px): the navy-and-photo banner the CEO approved on 10 Dec. Tablets and computers: the CEO's own library photograph across the whole banner (supplied 10 Dec, stored unchanged).
const HERO_URL = `${BASE}images/tutor-profile-hero.webp`;
const HERO_WIDE_URL = `${BASE}images/tutor-profile-hero-desktop.webp`;

// The top bar of the public page. Signed out: About, Sign in and Create account, and both account buttons keep the visitor on THIS tutor's path (/t/CODE/book shows sign-in and then the booking
// page; /t/CODE/signup makes the account and then opens the same booking page). Signed in: the logo and About only, never the app's own menu. Under 768 px the links fold into a menu.
export function ProfileTopBar({ signInTo, signUpTo, signedOut }: { signInTo: string; signUpTo: string; signedOut: boolean }) {
  const [open, setOpen] = useState(false);
  const linkClass = 'text-[15px] font-medium text-slate-200 hover:text-white px-3 py-2 rounded-lg';
  return (
    <header className="bg-[#101828] text-white relative z-30" data-profile-bar>
      <div className="mx-auto max-w-[1320px] lg:max-w-[2000px] px-4 sm:px-6 lg:px-[4vw] h-16 md:h-[72px] flex items-center justify-between gap-3">
        <Link to="/" className="inline-flex items-center gap-2 text-2xl font-extrabold tracking-tight text-white py-2">
          <BrandMark className="w-10 h-10" />
          <BrandWords sloganClassName="text-[11px] text-slate-300" />
        </Link>
        <nav aria-label="Tutorlage" className="hidden md:flex items-center gap-2">
          <Link to="/about" className={linkClass}>About Tutorlage</Link>
          {signedOut && (
            <>
              <Link to={signInTo} className="ml-2 text-[15px] font-semibold text-white border border-slate-400/70 hover:border-white rounded-xl px-5 py-2.5">Sign in</Link>
              <Link to={signUpTo} className="text-[15px] font-semibold text-[#101828] bg-white hover:bg-slate-100 rounded-xl px-5 py-2.5">Create account</Link>
            </>
          )}
        </nav>
        <button
          type="button"
          className="md:hidden inline-flex items-center justify-center w-11 h-11 rounded-lg text-white hover:bg-white/10"
          aria-expanded={open}
          aria-controls="profile-menu"
          aria-label={open ? 'Close menu' : 'Open menu'}
          onClick={() => setOpen((o) => !o)}
        >
          {open ? <X className="w-6 h-6" aria-hidden="true" /> : <Menu className="w-6 h-6" aria-hidden="true" />}
        </button>
      </div>
      {open && (
        <nav id="profile-menu" aria-label="Tutorlage" className="md:hidden absolute inset-x-0 top-full bg-[#101828] border-t border-white/10 px-4 pb-4 pt-2 flex flex-col gap-2 shadow-lg">
          <Link to="/about" className="text-base font-medium text-slate-200 py-2.5">About Tutorlage</Link>
          {signedOut && (
            <>
              <Link to={signInTo} className="text-center text-base font-semibold text-white border border-slate-400/70 rounded-xl px-5 py-3">Sign in</Link>
              <Link to={signUpTo} className="text-center text-base font-semibold text-[#101828] bg-white rounded-xl px-5 py-3">Create account</Link>
            </>
          )}
        </nav>
      )}
    </header>
  );
}

// The banner: on phones one photograph (public/images/tutor-profile-hero.webp, cap, books and globe on its right) with solid navy behind the tutor; from 768 px the CEO's library photograph
// (tutor-profile-hero-desktop.webp) across the whole width under a navy gradient that clears to the right. The photo, name and grade line are ordinary page elements over it. Without an
// approved photo, a plain circle with the first letter of the name (nothing made up).
export function ProfileHero({ name, photo, subtitle }: { name: string; photo: string | null; subtitle: string }) {
  return (
    <div className="tutor-profile-hero text-white" style={{ '--tutor-hero-photo': `url('${HERO_URL}')`, '--tutor-hero-photo-wide': `url('${HERO_WIDE_URL}')` } as React.CSSProperties} data-hero>
      <div className="mx-auto max-w-[1320px] lg:max-w-[2000px] px-4 sm:px-6 lg:px-[calc(4vw+16px)] xl:px-[calc(6vw+16px)] pt-5 pb-10 sm:pb-12 flex items-center gap-4 sm:gap-6 lg:gap-7 min-h-[inherit]">
        {photo ? (
          <img
            src={photo}
            alt={`${name}, tutor on Tutorlage`}
            width={156}
            height={156}
            className="tutor-profile-photo rounded-full object-cover shrink-0 border-[5px] border-white shadow-lg"
            data-testid="tutor-photo"
          />
        ) : (
          <span
            aria-hidden="true"
            className="tutor-profile-photo rounded-full shrink-0 border-[5px] border-white bg-slate-200 text-[#101828] font-serif text-4xl sm:text-5xl lg:text-6xl flex items-center justify-center shadow-lg"
            data-initials
          >
            {name.slice(0, 1).toLocaleUpperCase('en-ZA')}
          </span>
        )}
        <div className="min-w-0 [text-shadow:0_1px_12px_rgba(16,24,40,0.55)]">
          <h1 className="font-serif text-[32px] sm:text-[40px] lg:text-[46px] 2xl:text-[54px] leading-tight break-words">{name}</h1>
          <p className="text-[17px] lg:text-[19px] 2xl:text-[22px] text-slate-200 mt-1">{subtitle}</p>
        </div>
      </div>
    </div>
  );
}

// The Lucide picture for a subject, by its name. A subject not listed here gets the graduation cap.
const ICONS: [RegExp, LucideIcon][] = [
  [/first additional|second additional/i, MessageCircle],
  [/home language/i, BookOpen],
  [/geograph/i, Globe],
  [/life science|biolog/i, Leaf],
  [/math|accounting/i, Calculator],
  [/natural science|physical science/i, FlaskConical],
  [/social science|history/i, Users],
];
export const subjectIcon = (subject: string): LucideIcon => ICONS.find(([re]) => re.test(subject))?.[1] ?? GraduationCap;

// The subjects as tiles: information, not buttons. Long names wrap; nothing is cut off. Phones keep the approved 76 px tiles; laptops and larger have the reference's compact tiles (about
// 64 px, 8 px between rows) with bolder subject names.
const HEADING_ICON = 'w-6 h-6 lg:w-7 lg:h-7 2xl:w-8 2xl:h-8 shrink-0';
const TILE_GRID = 'grid grid-cols-1 sm:grid-cols-2 gap-3 lg:gap-x-3 lg:gap-y-2';
const TILE = 'flex items-center gap-3.5 lg:gap-4 min-h-[76px] lg:min-h-[64px] rounded-xl bg-[#F1F5F9] p-4 lg:py-2.5 lg:px-5 2xl:py-2';
const TILE_ICON = 'w-7 h-7 2xl:w-8 2xl:h-8 shrink-0 text-[#101828]';
const TILE_NAME = 'block text-base lg:text-[17px] 2xl:text-lg font-semibold lg:font-bold text-[#101828] leading-snug break-words';
const TILE_LINE = 'block text-sm lg:text-[15px] 2xl:text-base text-[#475569] mt-0.5 lg:mt-0';
export function SubjectTiles({ heading, subjects }: { heading: string; subjects: PublicPageSubject[] }) {
  return (
    <section className={PROFILE_CARD} data-subjects>
      <h2 className={PROFILE_HEADING}><BookOpen className={HEADING_ICON} aria-hidden="true" />{heading}</h2>
      <ul className={TILE_GRID}>
        {subjects.map((s) => {
          const Icon = subjectIcon(s.subject);
          return (
            <li key={`${s.subject}/${s.minGrade}/${s.maxGrade}`} className={TILE} data-subject-tile>
              <Icon className={TILE_ICON} aria-hidden="true" />
              <span className="min-w-0">
                <span className={TILE_NAME}>{s.subject}</span>
                <span className={TILE_LINE}>{gradesInWords(s.minGrade, s.maxGrade)}</span>
              </span>
            </li>
          );
        })}
      </ul>
    </section>
  );
}

// The weekly hours as schedule blocks, one per group of days with the same hours (the database's own grouping), and the note on how a time is chosen.
export function HoursTiles({ heading, hours, note }: { heading: string; hours: string; note: string }) {
  const blocks = hoursBlocks(hours);
  return (
    <section className={PROFILE_CARD} data-hours>
      <h2 className={PROFILE_HEADING}><Clock className={HEADING_ICON} aria-hidden="true" />{heading}</h2>
      <ul className={TILE_GRID}>
        {blocks.map((b) => (
          <li key={`${b.days}/${b.times}`} className={TILE} data-hours-block>
            <CalendarDays className={TILE_ICON} aria-hidden="true" />
            <span className="min-w-0">
              <span className={TILE_NAME}>{b.days}</span>
              {b.times && <span className={TILE_LINE}>{b.times}</span>}
            </span>
          </li>
        ))}
      </ul>
      {/* Laptops and larger: the reference's compact notice, a light grey strip like the tiles. Phones keep the approved outlined box. */}
      <p className="mt-3 lg:mt-2 flex items-start lg:items-center gap-2.5 lg:gap-3 rounded-xl border border-[#E2E8F0] lg:border-transparent lg:bg-[#F1F5F9] px-4 py-3 lg:px-5 lg:py-2.5 text-sm lg:text-[15px] text-[#475569]" data-hours-note>
        <Info className="w-5 h-5 shrink-0 mt-px lg:mt-0 text-[#475569]" aria-hidden="true" />
        <span>{note}</span>
      </p>
    </section>
  );
}

// The words and picture inside every Book button on this page.
export function BookLabel({ label, children }: { label: string; children?: React.ReactNode }) {
  return (
    <>
      <CalendarCheck className="w-6 h-6 lg:w-7 lg:h-7 2xl:w-8 2xl:h-8 shrink-0" aria-hidden="true" />
      <span>{label}</span>
      {children}
    </>
  );
}

// Phones and tablets (under 1024 px, one column): once the card's own Book button has scrolled off the top of the screen, a bar with the price and the same button stays at the bottom.
// It is not drawn at all while the card's button is in view, so there is only ever one Book button on the screen.
export function useScrolledPast(target: React.RefObject<HTMLElement | null>, enabled: boolean): boolean {
  const [past, setPast] = useState(false);
  useEffect(() => {
    const el = target.current;
    if (!enabled || !el || typeof IntersectionObserver === 'undefined') return undefined;
    const watch = new IntersectionObserver(([entry]) => setPast(!entry.isIntersecting && entry.boundingClientRect.top < 0));
    watch.observe(el);
    return () => watch.disconnect();
  }, [target, enabled]);
  return enabled && past;
}

export function MobileBookBar({ price, children }: { price: React.ReactNode; children: React.ReactNode }) {
  return (
    <div className="lg:hidden fixed inset-x-0 bottom-0 z-40 bg-white border-t border-[#E2E8F0] px-4 pt-3 pb-[calc(12px+env(safe-area-inset-bottom))] shadow-[0_-4px_16px_rgba(16,24,40,0.08)]" data-book-bar>
      <div className="mx-auto max-w-xl flex items-center gap-3">
        <div className="shrink-0 leading-tight">{price}</div>
        <div className="flex-1 min-w-0">{children}</div>
      </div>
    </div>
  );
}
