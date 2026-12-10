import React from 'react';
import { Check, ChevronDown } from 'lucide-react';
import { getCurrencySymbol } from '../lib/currencies';
import { formatRate } from '../lib/format';
import { PUBLIC_PAGE_COPY as COPY, type PublicTutorPage } from '../lib/publicTutorPage';
import { PROFILE_CARD } from './TutorProfile';

// ONE level card for one tutor (PM line 79 B, 25 Nov 2026; restyled to the CEO's profile redesign, 10 Dec 2026): a navy price panel with the price per hour, then beside it, past a thin line, the
// level's name, what it rests on and the level code; what THIS tutor's level rests on, with green ticks, and the tier's line. Every value is the database's (public_tutor_page): the
// price, the level and tier, and the basis (the tutor's own recorded credential, or the tutor's own record where it meets the level's minimums). The list of what COULD reach a level never appears.
// What is passed inside (the Book button and its notes) is drawn at the foot of the same card.
export const moneyFor = (page: Pick<PublicTutorPage, 'currency'>) => (amount: number) => `${page.currency === 'ZAR' ? 'R' : getCurrencySymbol(page.currency)}${formatRate(amount)}`;

// While the tutor's code gives a discount, the price with the discount (rounded as the database does, promo_paid_rand: the nearest whole rand, halves up).
export const offerPrice = (page: Pick<PublicTutorPage, 'price' | 'discount'>) => (page.discount ? Math.round((page.price * (100 - page.discount.percent)) / 100) : page.price);

export function TutorLevelCard({ page, children }: { page: PublicTutorPage; children?: React.ReactNode }) {
  const basis = page.basis;
  const money = moneyFor(page);
  const offer = offerPrice(page);
  return (
    // Laptops and larger (CEO's fidelity correction, 10 Dec 2026): the navy panel is the top of the card itself, edge to edge with the card's rounded corners, as in the reference. Phones keep the
    // approved inset panel.
    <section className={`${PROFILE_CARD} lg:p-0 lg:overflow-hidden`} data-level-card={page.levelId} aria-label="Level and price per hour">
      {/* The panel's two halves sit side by side with a thin line between them, sized exactly as the approved phone layout. A level name such as "Established" never breaks inside the word:
          the level half is as narrow as its longest word allows (several words wrap as before), and only when even that does not fit beside the price (a 320 px phone, a long
          price) does the level half move under the price. The line is the level half's left border, pulled 1 px
          outside the panel's edge when it wraps, where the panel's overflow hides it, so a stacked panel shows no stray line. */}
      <div className="rounded-2xl lg:rounded-none bg-[#142238] text-white py-4 sm:py-5 xl:py-6 2xl:py-7 flex flex-wrap items-center gap-y-3 overflow-hidden" data-price-panel>
        <div className="shrink-0 pl-4 pr-4 sm:pl-6 sm:pr-5 lg:pl-5 lg:pr-5 xl:pl-7 xl:pr-7 lg:text-center" data-price>
          {/* The usual price crossed out while the code's discount runs (CEO, 26 Nov 2026). The line is drawn, lighter than the number, so a crossed-out 8 does not read as a 0. */}
          {offer < page.price && (
            <s className="relative block w-fit lg:mx-auto no-underline text-base font-bold text-slate-300 after:absolute after:inset-x-0 after:top-[55%] after:h-0.5 after:bg-slate-400" data-price-was>
              <span className="sr-only">Usually </span>{money(page.price)}
            </s>
          )}
          <span className="block text-[40px] sm:text-[46px] xl:text-[50px] 2xl:text-[58px] font-extrabold leading-none tracking-tight whitespace-nowrap" data-price-now>
            {offer < page.price && <span className="sr-only">with the offer </span>}{money(offer)}
          </span>
          <span className="block text-base lg:text-lg 2xl:text-xl text-slate-300 mt-1.5">per hour</span>
        </div>
        <div className="flex-1 min-w-min -ml-px border-l border-white/20 pl-4 pr-4 sm:pl-5 lg:pl-5 lg:pr-4 xl:pl-7 xl:pr-6" data-level-side>
          <h2 className="flex items-center gap-2 lg:gap-2.5 text-lg sm:text-xl lg:text-[22px] 2xl:text-2xl font-bold leading-snug [overflow-wrap:normal] [word-break:keep-all] hyphens-none">
            {basis && (
              <span className="w-6 h-6 2xl:w-7 2xl:h-7 rounded-full bg-[#15803D] flex items-center justify-center shrink-0" aria-hidden="true" data-basis-tick>
                <Check className="w-4 h-4 2xl:w-[18px] 2xl:h-[18px] text-white" strokeWidth={3} />
              </span>
            )}
            <span data-level-name>{page.levelName}</span>
          </h2>
          {basis?.kind === 'credential' && <p className="text-sm lg:text-base 2xl:text-[17px] text-slate-300 mt-0.5">{COPY.credentialHeading}</p>}
          <span className="mt-2 inline-block rounded-full bg-white/10 border border-white/15 px-3 py-0.5 text-sm lg:text-[15px] 2xl:text-base font-bold whitespace-nowrap">Level {page.levelId}</span>
        </div>
      </div>

      {/* The tutor's own credential is one short line: it stands under the panel, above the button (as in the CEO's reference). The tier's line and a record (several lines) are behind
          "See more" under the button and its notes (CEO's style: short first, detail behind See more), so the card stays short enough for the price and the whole Book button to be on the first
          screen and to stay in view while a long page scrolls (tests/browser/tutor-layout.spec.ts). */}
      <div className="lg:px-6 lg:pb-6 2xl:px-7">
      {basis?.kind === 'credential' && <BasisList page={page} lines={[basis.label]} kind="credential" />}
      {children}
      {(page.tierLine || basis?.kind === 'record') && (
        <details className="group mt-4 pt-3 border-t border-[#E2E8F0]" data-level-more>
          <summary className="cursor-pointer list-none flex items-center justify-center gap-1.5 text-sm font-semibold text-[#101828] py-1.5 [&::-webkit-details-marker]:hidden">
            {basis?.kind === 'record' ? `See how ${page.firstName} reached Level ${page.levelId}` : `See more about Level ${page.levelId}`}
            <ChevronDown className="w-4 h-4 transition-transform group-open:rotate-180" aria-hidden="true" />
          </summary>
          <div className="pt-2">
            {page.tierLine && <p className="text-sm text-[#475569] leading-relaxed" data-tier-line>{page.tierLine}</p>}
            {basis?.kind === 'record' && <BasisList page={page} lines={basis.lines} kind="record" />}
          </div>
        </details>
      )}
      </div>
    </section>
  );
}

function BasisList({ page, lines, kind }: { page: PublicTutorPage; lines: string[]; kind: 'credential' | 'record' }) {
  return (
    <div className={kind === 'credential' ? 'mt-4 lg:mt-5' : 'mt-3 first:mt-0'} data-level-basis={kind}>
      {kind === 'record' && <p className="text-sm font-semibold text-[#101828] mb-1.5">{COPY.recordHeading(page.firstName)}</p>}
      <ul className="space-y-1.5">
        {lines.map((line) => (
          <li key={line} className="flex gap-2.5 lg:gap-3 text-base 2xl:text-lg text-[#101828] leading-snug">
            <Check className="w-5 h-5 2xl:w-6 2xl:h-6 text-[#15803D] shrink-0 mt-0.5" strokeWidth={3} aria-hidden="true" />
            <span>{line}</span>
          </li>
        ))}
      </ul>
    </div>
  );
}
