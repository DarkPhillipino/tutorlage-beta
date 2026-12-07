import React, { useEffect } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { Clock, GraduationCap, Loader2 } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { PUBLIC_PAGE_COPY as COPY, bookPath, countPageEvent, gradesInWords, tutorSubtitle, type PublicPageClient } from '../lib/publicTutorPage';
import { useNoIndex, usePublicTutor } from '../lib/publicTutorHooks';
import { LINK_BUTTON, LINK_CARD, LINK_HEADING, LinkShell, TutorHero } from '../components/LinkShell';
import { TutorLevelCard } from '../components/TutorLevelCard';
import { TutorPageMissing } from '../components/TutorPageMissing';

// A tutor's own public page, /t/CODE (CEO, 24 Nov 2026; job P slice 1; reworked 25 Nov 2026, PM line 79). Public: no sign-in. It is NEVER indexed by search engines: this page says noindex, nofollow itself, the
// static 404 page the host serves for this address says noindex, robots.txt disallows /t/ and the sitemap has no /t/ entry. The same plain page answers "no" for an unknown code, a tutor who has not made the
// page public and a tutor who switched it off (the database gives one empty answer for all three). The Book button goes to booking THIS tutor (/t/CODE/book), never to the start page.
// Layout (PM line 80, 25 Nov 2026): the price and the Book button are in one card that is on the first screen at phone and laptop sizes (tests/browser/tutor-layout.spec.ts).
export default function TutorPublicPage({ client = supabase as unknown as PublicPageClient }: { client?: PublicPageClient }) {
  const { code = '' } = useParams();
  const navigate = useNavigate();
  const page = usePublicTutor(client, code);
  useNoIndex();

  const shown = page?.code ?? null;
  useEffect(() => {
    if (shown) void countPageEvent(client, code, 'page_open');
  }, [client, code, shown]);

  useEffect(() => {
    if (page === undefined) return;
    document.title = page ? `${page.firstName} | Tutor on Tutorlage` : 'Page not available | Tutorlage';
  }, [page]);

  if (page === undefined) {
    return (
      <main className="min-h-screen flex items-center justify-center bg-[#FAF7F2] px-6" aria-busy="true">
        <Loader2 className="w-5 h-5 animate-spin text-slate-400" aria-label="Loading" />
      </main>
    );
  }

  if (page === null) return <TutorPageMissing />;

  // PM line 151, fault 4: say at the top, in words a parent understands, what is missing; the Book button is greyed and cannot be pressed while a lesson cannot be
  // booked; a card with nothing in it is not drawn (and with no card on the left the Book card stands alone, centred).
  const canBook = page.takingRequests;
  const hasSubjects = page.subjects.length > 0;
  const hasLeft = hasSubjects || !!page.hours;
  const missing = [canBook ? null : COPY.notTaking(page.firstName, page.booksOnConfirm), hasSubjects ? null : COPY.subjectsPending(page.firstName)].filter(Boolean).join(' ');

  return (
    <div data-testid="tutor-public-page">
      <LinkShell wide homeTo="/" hero={<TutorHero name={page.firstName} photo={page.photo} title={page.firstName} subtitle={tutorSubtitle(page.subjects)} />}>
        {missing && (
          <p role="status" data-page-missing className="mb-4 rounded-xl border border-slate-300 bg-white px-4 py-3 text-sm font-semibold text-[#0F172A]">{missing}</p>
        )}
        {/* Phones: the price and Book card first, then subjects, then hours. From 1024 px: subjects and hours on the left, the card on the right, staying in view while the page scrolls. */}
        <div className={`space-y-4 lg:space-y-0 lg:grid lg:gap-5 lg:items-start ${hasLeft ? 'lg:grid-cols-[minmax(0,1fr)_23rem]' : 'lg:grid-cols-[23rem] lg:justify-center'}`}>
          <div className={`${hasLeft ? 'lg:col-start-2' : 'lg:col-start-1'} lg:row-start-1 lg:sticky lg:top-4`} data-book-column>
            <TutorLevelCard page={page}>
              <div className="mt-4 space-y-2">
                {canBook ? (
                  <Link
                    to={bookPath(page.code)}
                    onClick={(e) => {
                      // count the tap, then go on (at most 0.7 seconds is spent waiting for the count)
                      e.preventDefault();
                      const go = bookPath(page.code);
                      void Promise.race([countPageEvent(client, page.code, 'book_tap'), new Promise((r) => setTimeout(r, 700))]).then(() => navigate(go));
                    }}
                    className={LINK_BUTTON}
                    data-book
                  >
                    {COPY.book}
                    {page.discount && (
                      <>
                        {' '}
                        <span className="ml-1.5 inline-block align-middle rounded-full bg-[#0F172A] px-2.5 text-xs leading-5 font-extrabold text-white whitespace-nowrap" data-book-off>{COPY.bookOff(page.discount.percent)}</span>
                      </>
                    )}
                  </Link>
                ) : (
                  <button type="button" disabled aria-disabled="true" data-book className="block w-full text-center bg-slate-200 text-slate-700 font-bold text-sm px-5 py-3.5 rounded-xl cursor-not-allowed">
                    {COPY.book}
                  </button>
                )}
                {canBook && <p className="text-xs text-slate-600">{COPY.bookNote(page.firstName, page.booksOnConfirm)}</p>}
                {page.discount && <p className="text-xs text-slate-600" data-discount>{COPY.discountNote(page.discount.percent, page.discount.lessons)}</p>}
                {page.takingRequests && page.plans && <p className="text-xs font-semibold text-[#0F172A]" data-plans-offered>{COPY.plans(page.firstName)}</p>}
              </div>
            </TutorLevelCard>
          </div>

          {hasLeft && <div className="space-y-4 min-w-0 lg:col-start-1 lg:row-start-1">
            {hasSubjects && <section className={LINK_CARD} data-subjects>
              <h2 className={LINK_HEADING}><GraduationCap className="w-3.5 h-3.5" aria-hidden="true" />{COPY.subjectsHeading(page.firstName)}</h2>
              {page.subjects.length > 0 ? (
                <ul className="grid grid-cols-1 sm:grid-cols-2 gap-x-4 gap-y-1.5">
                  {page.subjects.map((s) => (
                    <li key={`${s.subject}/${s.minGrade}/${s.maxGrade}`} className="text-sm leading-snug">
                      <span className="font-bold">{s.subject}</span>
                      <span className="sm:hidden">, </span>
                      <span className="sm:block sm:text-xs sm:text-slate-600">{gradesInWords(s.minGrade, s.maxGrade)}</span>
                    </li>
                  ))}
                </ul>
              ) : null}
            </section>}

            {page.hours && (
              <section className={LINK_CARD} data-hours>
                <h2 className={LINK_HEADING}><Clock className="w-3.5 h-3.5" aria-hidden="true" />{COPY.hoursHeading(page.firstName)}</h2>
                <p className="text-sm">{page.hours}</p>
                <p className="text-xs text-slate-600 mt-1">{COPY.hoursNote(page.firstName, page.booksOnConfirm)}</p>
              </section>
            )}
          </div>}
        </div>
      </LinkShell>
    </div>
  );
}
