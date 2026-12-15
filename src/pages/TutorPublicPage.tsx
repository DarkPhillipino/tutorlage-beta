import React, { useEffect, useRef, useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { Link2, Loader2 } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { useAuth } from '../lib/AuthContext';
import { PUBLIC_PAGE_COPY as COPY, bookPath, countPageEvent, profileLink, signUpPath, tutorSubtitle, type PublicPageClient } from '../lib/publicTutorPage';
import { useNoIndex, usePublicTutor } from '../lib/publicTutorHooks';
import { fetchPublicRatings, overallRatingWords, subjectRatingWords, type PublicRatings } from '../lib/standing';
import { BASE_PATH } from '../lib/siteUrl';
import { TutorLevelCard, moneyFor, offerPrice } from '../components/TutorLevelCard';
import { BOOK_BUTTON, BookLabel, HoursTiles, MobileBookBar, PROFILE_WIDTH, ProfileHero, ProfileTopBar, SubjectTiles, useScrolledPast } from '../components/TutorProfile';
import { TutorPageMissing } from '../components/TutorPageMissing';
import TutorSafeguardingStatus, { TutorPendingBarNote } from '../components/TutorSafeguardingStatus';

// A tutor's own public page, /t/CODE (CEO, 24 Nov 2026; job P slice 1; reworked 25 Nov 2026, PM line 79; redesigned to the CEO's "Public tutor profile" specification, 10 Dec 2026). Public: no sign-in.
// It is NEVER indexed by search engines: this page says noindex, nofollow itself, the static 404 page the host serves for this address says noindex, robots.txt disallows /t/ and the sitemap has no /t/
// entry. The same plain page answers "no" for an unknown code, a tutor who has not made the page public and a tutor who switched it off (the database gives one empty answer for all three).
// The Book button goes to booking THIS tutor (/t/CODE/book: sign-in there, then the booking page in the same place), never to the start page; "Create account" in the top bar goes to /t/CODE/signup,
// which also ends on this tutor's booking page. Only what the database answers is shown: no biography, ratings, reviews, lesson counts or badges (the database does not give any for this page).
// Layout: the navy top bar and the photo banner; white cards on cream overlapping the banner's foot. From 1024 px two columns, subjects and hours on the left, the price and Book card on the right
// staying in view while the page scrolls; under 1024 px the card comes first, then subjects, then hours, and a bar with the price and Book button stays at the bottom once the card's own button has
// scrolled away. The price and the whole Book button are on the first screen from 360x640 phones to a 1280x585 laptop (tests/browser/tutor-layout.spec.ts).
export default function TutorPublicPage({ client = supabase as unknown as PublicPageClient }: { client?: PublicPageClient }) {
  const { code = '' } = useParams();
  const navigate = useNavigate();
  const { session, loading } = useAuth();
  const page = usePublicTutor(client, code);
  const bookRef = useRef<HTMLAnchorElement>(null);
  const noticeRef = useRef<HTMLDivElement>(null);
  const [copied, setCopied] = useState(false);
  useNoIndex();

  const shown = page?.code ?? null;
  // Stage 5 (PM line 174 (h) 3): valid ratings with their counts. null while the database switch is off: then nothing about ratings is drawn.
  const [ratings, setRatings] = useState<PublicRatings | null>(null);
  useEffect(() => {
    let live = true;
    if (!shown) return undefined;
    void fetchPublicRatings(client, code).then((r) => { if (live) setRatings(r); });
    return () => { live = false; };
  }, [client, code, shown]);
  useEffect(() => {
    if (shown) void countPageEvent(client, code, 'page_open');
  }, [client, code, shown]);

  useEffect(() => {
    if (page === undefined) return;
    document.title = page ? `${page.firstName} | Tutor on Tutorlage` : 'Page not available | Tutorlage';
  }, [page]);

  // A tutor whose safeguarding checks are not complete has no Book action at all (the database refuses the booking too).
  const pending = page?.safeguarding === 'pending';
  const canBook = !!page && page.takingRequests && !pending;
  const barShown = useScrolledPast(pending ? noticeRef : bookRef, canBook || pending);

  if (page === undefined) {
    return (
      <main className="min-h-screen flex items-center justify-center bg-[#F8F6F0] px-6" aria-busy="true">
        <Loader2 className="w-5 h-5 animate-spin text-slate-400" aria-label="Loading" />
      </main>
    );
  }

  if (page === null) return <TutorPageMissing />;

  // PM line 151, fault 4: say at the top, in words a parent understands, what is missing; the Book button is greyed and cannot be pressed while a lesson cannot be
  // booked; a card with nothing in it is not drawn (and with no card on the left the Book card stands alone, centred).
  const hasSubjects = page.subjects.length > 0;
  const hasLeft = hasSubjects || !!page.hours;
  const missing = [canBook || pending ? null : COPY.notTaking(page.firstName, page.booksOnConfirm), hasSubjects ? null : COPY.subjectsPending(page.firstName)].filter(Boolean).join(' ');
  const money = moneyFor(page);

  // Count the tap, then go on (at most 0.7 seconds is spent waiting for the count).
  const book = (e: React.MouseEvent) => {
    e.preventDefault();
    const go = bookPath(page.code);
    void Promise.race([countPageEvent(client, page.code, 'book_tap'), new Promise((r) => setTimeout(r, 700))]).then(() => navigate(go));
  };

  // The visitor can copy the address of this page to send it on (the page is already public to anyone with the link).
  const canCopy = typeof navigator !== 'undefined' && !!navigator.clipboard;
  const copyLink = async () => {
    try {
      await navigator.clipboard.writeText(profileLink(page.code, `${window.location.origin}${BASE_PATH}`));
      setCopied(true);
      window.setTimeout(() => setCopied(false), 2500);
    } catch {
      /* nothing to say: the button simply did not copy */
    }
  };

  return (
    <div data-testid="tutor-public-page" className="min-h-screen flex flex-col bg-[#F8F6F0] text-[#101828]">
      <ProfileTopBar signInTo={bookPath(page.code)} signUpTo={signUpPath(page.code)} signedOut={!loading && !session} />
      <ProfileHero name={page.firstName} photo={page.photo} subtitle={tutorSubtitle(page.subjects)} />

      <main className={`relative z-10 ${PROFILE_WIDTH} -mt-5 sm:-mt-8 pb-[110px] lg:pb-12 flex-1`}>
        {missing && (
          <p role="status" data-page-missing className="mb-4 rounded-xl border border-[#E2E8F0] bg-white px-4 py-3 text-sm font-semibold text-[#101828] shadow-sm">{missing}</p>
        )}
        <div className={`grid gap-4 lg:gap-6 xl:gap-7 items-start ${hasLeft ? 'lg:grid-cols-[minmax(0,1.4fr)_minmax(0,1fr)] xl:grid-cols-[minmax(0,1.6fr)_minmax(0,1fr)]' : 'lg:grid-cols-[minmax(0,32rem)] lg:justify-center'}`}>
          <div className={`${hasLeft ? 'lg:col-start-2' : 'lg:col-start-1'} lg:row-start-1 lg:sticky lg:top-4 min-w-0`} data-book-column>
            <TutorLevelCard page={page}>
              <div className="mt-5 xl:mt-6 space-y-3">
                {page.safeguarding && <TutorSafeguardingStatus status={page.safeguarding} anchor={noticeRef} />}
                {pending ? null : canBook ? (
                  <Link ref={bookRef} to={bookPath(page.code)} onClick={book} className={BOOK_BUTTON} data-book>
                    <BookLabel label={COPY.book}>
                      {page.discount && (
                        <span className="rounded-full bg-[#0F172A] text-white px-2.5 text-xs leading-5 font-extrabold whitespace-nowrap" data-book-off>{COPY.bookOff(page.discount.percent)}</span>
                      )}
                    </BookLabel>
                  </Link>
                ) : (
                  <button type="button" disabled aria-disabled="true" data-book className="w-full min-h-[60px] lg:min-h-[62px] 2xl:min-h-[66px] flex items-center justify-center gap-3 bg-slate-200 text-slate-700 text-lg lg:text-xl 2xl:text-[26px] font-bold rounded-xl cursor-not-allowed">
                    <BookLabel label={COPY.book} />
                  </button>
                )}
                {canBook && <p className="text-[15px] 2xl:text-[17px] text-[#475569] text-center leading-relaxed">{COPY.bookNote(page.firstName, page.booksOnConfirm)}</p>}
                {page.discount && <p className="text-sm text-[#475569] text-center" data-discount>{COPY.discountNote(page.discount.percent, page.discount.lessons)}</p>}
                {page.takingRequests && page.plans && <p className="text-sm font-semibold text-[#101828] text-center" data-plans-offered>{COPY.plans(page.firstName)}</p>}
                {canCopy && (
                  <div className="pt-1 text-center">
                    <button type="button" onClick={copyLink} className="inline-flex items-center gap-1.5 text-sm font-semibold text-[#475569] hover:text-[#101828] py-1.5" data-copy-link>
                      <Link2 className="w-4 h-4" aria-hidden="true" />
                      <span aria-live="polite">{copied ? COPY.copied : 'Copy the link to this page'}</span>
                    </button>
                  </div>
                )}
              </div>
            </TutorLevelCard>
          </div>

          {hasLeft && (
            <div className="space-y-4 lg:space-y-6 min-w-0 lg:col-start-1 lg:row-start-1">
              {hasSubjects && <SubjectTiles heading={COPY.subjectsHeading(page.firstName)} subjects={page.subjects} overall={overallRatingWords(ratings)} ratingFor={(subject) => subjectRatingWords(ratings, subject)} />}
              {page.hours && <HoursTiles heading={COPY.hoursHeading(page.firstName)} hours={page.hours} note={pending ? '' : COPY.hoursNote(page.firstName, page.booksOnConfirm)} />}
            </div>
          )}
        </div>
      </main>

      {barShown && (
        <MobileBookBar
          price={
            <>
              <span className="block text-2xl font-extrabold text-[#101828]">{money(offerPrice(page))}</span>
              <span className="block text-xs text-[#475569]">per hour</span>
            </>
          }
        >
          {pending ? (
            <TutorPendingBarNote />
          ) : (
            <Link to={bookPath(page.code)} onClick={book} className={BOOK_BUTTON.replace('min-h-[60px]', 'min-h-[52px]').replace('text-lg', 'text-base').replace('gap-3', 'gap-2')} data-book-bar-button>
              <BookLabel label={COPY.book} />
            </Link>
          )}
        </MobileBookBar>
      )}
    </div>
  );
}
