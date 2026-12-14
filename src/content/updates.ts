import type { UpdateEntry } from '../lib/updates';

// THE ENTRIES OF "WHAT'S NEW" (/updates).
//
// HOW TO ADD AN ENTRY
//  1. Ask whether it is warranted: a feature, an improvement or an important fix that the people who use Tutorlage will notice. Leave out styling-only changes,
//     refactoring and database changes.
//  2. Check it is live. Never announce something before it is.
//  3. Add an object below with status 'draft': a new id and slug, a title, one or two plain sentences on what changed and why it helps, the category, who it is
//     for, and the day it went live (publishedDate). Put longer explanation in `detail` (shown behind "See more"). If it is about one page, give relatedRoute
//     and relatedLabel.
//  4. Check the words are accurate and give nothing away: never secrets, weaknesses, internal money figures or plans that are not released.
//  5. The PM approves the wording and sets status 'published'. It goes live with the next release, on the CEO's yes. Nothing here is published by a commit alone.
//
// A DRAFT IS NOT SHOWN, BUT ITS WORDS ARE ALREADY IN THE PUBLIC JAVASCRIPT AND THE PUBLIC REPOSITORY. Write nothing here that could not be read by anyone.
//
// The drafts below were written from the commits published since 1 December 2026; the commit beside each proves it. Not drafted: the 1 and 2 December changes
// that sit behind database switches (tutors' own codes and prices, lesson receipts), because the code alone cannot show which switches are on.
export const UPDATES: UpdateEntry[] = [
  // 6a0a97b, live 11 Dec 2026.
  {
    id: 'teaching-tabs-2026-12',
    slug: 'teaching-page-tabs',
    title: 'The Teaching page has four tabs',
    summary: 'Tutors now find everything in four tabs: Overview, Subjects & pricing, Availability, and Profile & verification.',
    category: 'Improvement',
    audience: 'Tutors',
    status: 'draft',
    publishedDate: '2026-12-11',
    relatedRoute: '/teaching',
    relatedLabel: 'Open the Teaching page',
    createdDate: '2026-12-14',
    updatedDate: '2026-12-14',
  },
  // e135775, live 11 Dec 2026.
  {
    id: 'status-advert-2026-12',
    slug: 'whatsapp-status-picture',
    title: 'A WhatsApp Status picture for tutors',
    summary: 'Tutors with a public page can now make a picture from it to share on their WhatsApp Status.',
    detail: "You'll find it on the Teaching page, under Profile & verification. It is made on your own phone from what your public page already shows.",
    category: 'New feature',
    audience: 'Tutors',
    status: 'draft',
    publishedDate: '2026-12-11',
    relatedRoute: '/teaching',
    relatedLabel: 'Open the Teaching page',
    createdDate: '2026-12-14',
    updatedDate: '2026-12-14',
  },
  // 98c0122 (parents and students, 10 Dec 2026) and 35e84bd (tutors, 9 Dec 2026).
  {
    id: 'sign-up-design-2026-12',
    slug: 'new-sign-up-pages',
    title: 'New sign-up pages',
    summary: 'Creating a tutor, parent or student account has a new design.',
    category: 'Improvement',
    audience: 'Everyone',
    status: 'draft',
    publishedDate: '2026-12-10',
    createdDate: '2026-12-14',
    updatedDate: '2026-12-14',
  },
  // a316f5d and 8160b01, live 10 Dec 2026.
  {
    id: 'tutor-page-design-2026-12',
    slug: 'new-tutor-pages',
    title: "Tutors' public pages have a new design",
    summary: "A tutor's own page now shows their subjects, hours and price more clearly, with a Book button.",
    detail: 'On a phone, a booking bar stays at the bottom of the screen.',
    category: 'Improvement',
    audience: 'Everyone',
    status: 'draft',
    publishedDate: '2026-12-10',
    createdDate: '2026-12-14',
    updatedDate: '2026-12-14',
  },
  // 2f0eba3, live 10 Dec 2026.
  {
    id: 'about-design-2026-12',
    slug: 'new-about-page',
    title: 'A redesigned About page',
    summary: 'The About page now sets out who Tutorlage serves, how a booking works and how to reach us.',
    category: 'Improvement',
    audience: 'Everyone',
    status: 'draft',
    publishedDate: '2026-12-10',
    relatedRoute: '/about',
    relatedLabel: 'Open the About page',
    createdDate: '2026-12-14',
    updatedDate: '2026-12-14',
  },
  // 4b2b26e (learners and parents) and abf6ff0 (tutors), live 9 Dec 2026.
  {
    id: 'home-screens-2026-12',
    slug: 'new-home-screens',
    title: 'New home screens',
    summary: 'The first screen after you sign in has a new design for learners, parents and tutors.',
    detail: 'Learners and parents start from one booking panel. Tutors see their figures, their next steps and quick actions in one place.',
    category: 'Improvement',
    audience: 'Everyone',
    status: 'draft',
    publishedDate: '2026-12-09',
    createdDate: '2026-12-14',
    updatedDate: '2026-12-14',
  },
  // ac05a87 (and PM line 160), live 9 Dec 2026.
  {
    id: 'price-levels-2026-12',
    slug: 'four-price-levels',
    title: 'Prices grouped into four levels',
    summary: 'When you choose a price you now see four groups, from Associate to Expert. Open one to see its levels and how a tutor reaches each.',
    category: 'Improvement',
    audience: 'Families',
    status: 'draft',
    publishedDate: '2026-12-09',
    createdDate: '2026-12-14',
    updatedDate: '2026-12-14',
  },
  // cfde151 (and 015fd76 the next day), live 7 Dec 2026.
  {
    id: 'logo-slogan-2026-12',
    slug: 'new-logo-and-slogan',
    title: 'A new logo and slogan',
    summary: 'Tutorlage has a new logo, and a slogan: Learning without limits.',
    category: 'Improvement',
    audience: 'Everyone',
    status: 'draft',
    publishedDate: '2026-12-07',
    createdDate: '2026-12-14',
    updatedDate: '2026-12-14',
  },
  // 173c1fb, live 7 Dec 2026: the clause is section 5A of src/content/legal/refunds.md.
  {
    id: 'cooling-off-2026-12',
    slug: 'seven-day-cooling-off',
    title: 'Your seven-day cooling-off right is in our Terms',
    summary: 'The Terms of Service and Refund Policy now set out the seven-day right to cancel a payment or booking under section 44 of the ECT Act.',
    detail: 'It does not apply to a lesson that began with your agreement before the seven days ended, or to credit used on it.',
    category: 'Improvement',
    audience: 'Families',
    status: 'draft',
    publishedDate: '2026-12-07',
    relatedRoute: '/refunds',
    relatedLabel: 'Read the Refund Policy',
    createdDate: '2026-12-14',
    updatedDate: '2026-12-14',
  },
  // 173c1fb, live 7 Dec 2026.
  {
    id: 'paia-manual-2026-12',
    slug: 'paia-manual',
    title: 'Our PAIA manual is on the site',
    summary: 'The manual that explains how to ask for records we hold now has its own page.',
    category: 'Improvement',
    audience: 'Everyone',
    status: 'draft',
    publishedDate: '2026-12-07',
    relatedRoute: '/paia',
    relatedLabel: 'Read the PAIA manual',
    createdDate: '2026-12-14',
    updatedDate: '2026-12-14',
  },
];
