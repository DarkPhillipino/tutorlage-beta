// How Tutorlage describes itself as a company (CEO directive "Corporate strategy, startup positioning and platform integration", 11 Dec 2026; PM lines 182 to 184,
// plan section 5). ONE place for the words, so the start page's footer and the site footer can never say different things.
//
// Every claim here must be provable from git or the database (PM line 182 (g)):
//  - "independent South African": the company is Tutorlage (Pty) Ltd, registered in South Africa (src/lib/businessInfo.ts);
//  - "founded in 2026": registration number 2026/791986/07, registered 2 Oct 2026 (src/lib/businessInfo.ts, in git since 3 Oct 2026).
// Tutoring stays first on every page: these lines sit under the main buttons or at the foot of a page, never above the service headline.

// The footer line (plan 5.2): in Footer.tsx under the logo and slogan, and in the start page's own footer above its links.
export const COMPANY_DESCRIPTION = 'Tutorlage is an independent South African tutoring platform, founded in 2026.';

// The small line under the start page's two main buttons (plan 5.1).
export const STARTUP_LINE = 'An independent South African startup, built for South African learners.';
