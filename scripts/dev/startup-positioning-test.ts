// Checks on the startup-positioning release 1 (PM line 184, plan 5.1, 5.2, 5.3, 5.5, 5.6 and stages A and B): the words, where they sit, and What's New's two
// rules (a draft never renders; newest first). The layout itself is checked in real browsers (tests/browser/startup-positioning.spec.ts).
// Run: npx tsx scripts/dev/startup-positioning-test.ts
import fs from 'node:fs';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { MemoryRouter } from 'react-router-dom';
import { publishedUpdates, updateDateLabel, type UpdateEntry } from '../../src/lib/updates';
import { UPDATES } from '../../src/content/updates';
import { UpdatesList } from '../../src/components/UpdatesList';
import { COMPANY_DESCRIPTION, STARTUP_LINE } from '../../src/lib/companyIdentity';
import { PAGE_META } from '../../src/lib/pageMeta';
import { RECOMMEND_A_TUTOR_ON, RECOMMEND_PATH, SUPPORT_COPY, shareAddress, supportCards, type ShareNavigator } from '../../src/lib/support';
import { SUGGESTION_COPY } from '../../src/lib/platformSuggestions';

let failures = 0;
const check = (name: string, ok: boolean, detail = '') => {
  if (!ok) failures += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${detail ? ` - ${detail}` : ''}`);
};
const root = new URL('../../', import.meta.url);
const read = (p: string) => fs.readFileSync(new URL(p, root), 'utf8').replace(/\r\n/g, '\n');
// Source without comments: what a person could see comes from the code, not from the notes beside it.
const code = (p: string) => read(p).replace(/\{\/\*[\s\S]*?\*\/\}/g, '').replace(/\/\*[\s\S]*?\*\//g, '').replace(/^\s*\/\/.*$/gm, '');

const landing = code('src/pages/Landing.tsx');
const footer = code('src/components/Footer.tsx');
const about = code('src/components/AboutPage.tsx');
const createAccount = code('src/pages/CreateAccount.tsx');
const mainTsx = code('src/main.tsx');

// ---- What's New: the two rules ----
const entry = (id: string, status: 'draft' | 'published', publishedDate: string): UpdateEntry => ({
  id, slug: id, title: `Title of ${id}`, summary: `Summary of ${id}`, category: 'Improvement', audience: 'Everyone', status, publishedDate, createdDate: publishedDate, updatedDate: publishedDate,
});
const fixtures = [entry('old', 'published', '2026-12-01'), entry('secret', 'draft', '2026-12-30'), entry('new', 'published', '2026-12-12'), entry('same-a', 'published', '2026-12-05'), entry('same-b', 'published', '2026-12-05')];
const before = JSON.stringify(fixtures);
check('publishedUpdates leaves out drafts and sorts newest first, keeping the file order within a day', publishedUpdates(fixtures).map((e) => e.id).join(' ') === 'new same-a same-b old', publishedUpdates(fixtures).map((e) => e.id).join(' '));
check('publishedUpdates does not change the list it is given', JSON.stringify(fixtures) === before);
const render = (entries: UpdateEntry[]) => renderToStaticMarkup(React.createElement(MemoryRouter, null, React.createElement(UpdatesList, { entries })));
const html = render(fixtures);
check('the page never draws a draft, its title or its summary', !/secret/.test(html));
check('the page draws the published entries newest first', ['new', 'same-a', 'same-b', 'old'].map((id) => html.indexOf(`Title of ${id}<`)).every((at, i, all) => at > 0 && (i === 0 || at > all[i - 1])));
check('with drafts only, the page says nothing is listed and shows no entry', /Nothing is listed here yet\./.test(render([entry('secret', 'draft', '2026-12-30')])) && !/data-update=/.test(render([entry('secret', 'draft', '2026-12-30')])));
check('an entry shows its date, category, audience, "See more" and link', (() => {
  const full = render([{ ...entry('full', 'published', '2026-12-09'), detail: 'The longer words', relatedRoute: '/about', relatedLabel: 'Open the About page' }]);
  return full.includes('9 December 2026') && full.includes('>Improvement<') && full.includes('For everyone') && /<details[^>]*><summary[^>]*>See more<\/summary>/.test(full) && full.includes('href="/about"') && full.includes('Open the About page');
})());
check('an entry for families says "For learners and parents" (PM line 193 a)', (() => {
  const one = render([{ ...entry('fam', 'published', '2026-12-09'), audience: 'Families' }]);
  return one.includes('>For learners and parents<') && !/For families/.test(one);
})());
check('the date is read from the text, so no time zone can move it', updateDateLabel('2026-12-01') === '1 December 2026' && updateDateLabel('2027-01-31') === '31 January 2027');
check("the title and intro are the plan's words", /What&#x27;s New<\/h1>/.test(html) && html.includes('The improvements we&#x27;ve made to Tutorlage, newest first. We only list changes that are live.'));

// ---- the entries in the content file ----
const DATE = /^2026-\d\d-\d\d$|^20[2-9]\d-\d\d-\d\d$/;
check('every entry has its own id and slug', new Set(UPDATES.map((e) => e.id)).size === UPDATES.length && new Set(UPDATES.map((e) => e.slug)).size === UPDATES.length);
check('every entry has a title, a summary and real dates', UPDATES.every((e) => e.title.trim() && e.summary.trim() && [e.publishedDate, e.createdDate, e.updatedDate].every((d) => DATE.test(d) && !Number.isNaN(Date.parse(d)))));
const badLinks = UPDATES.filter((e) => e.relatedRoute && (!e.relatedLabel || !mainTsx.includes(`path="${e.relatedRoute}"`))).map((e) => e.id);
check("every entry's link is a real route and has words", badLinks.length === 0, badLinks.join(', '));
const allWords = UPDATES.map((e) => `${e.title} ${e.summary} ${e.detail ?? ''}`).join(' ');
check('no entry repeats the police-clearance lines or claims "certified", "validated", "qualified" or a guarantee', !/police|clearance|certified|validated|qualified|guarantee/i.test(allWords));

// ---- /updates is a public page like the others ----
check('/updates is a route, and has its own title and description, listed for search', /path="\/updates" element=\{<Updates \/>\}/.test(mainTsx) && /lazyRoute\(\(\) => import\('\.\/pages\/Updates\.tsx'\)\)/.test(mainTsx) && PAGE_META.some((p) => p.path === '/updates' && p.index && p.title.startsWith("What's New")));
check('/updates has the public top bar and the site footer', /<AboutTopBar current=\{null\} \/>/.test(code('src/pages/Updates.tsx')) && /<Footer flush \/>/.test(code('src/pages/Updates.tsx')));

// ---- the words, and where they sit ----
check('the company words are the plan\'s', COMPANY_DESCRIPTION === 'Tutorlage is an independent South African tutoring platform, founded in 2026.' && STARTUP_LINE === 'An independent South African startup, built for South African learners.');
const at = (haystack: string, needle: string) => haystack.indexOf(needle);
check('the start page headline is unchanged', landing.includes('Send one request. A tutor who fits accepts it.'));
check('the start page order is: headline, the two buttons, the small startup line', at(landing, 'Send one request.') > 0 && at(landing, 'Send one request.') < landing.indexOf('Sign in or join', at(landing, 'Send one request.')) && at(landing, 'Send one request.') < at(landing, '<BecomeTutor className={`${linkButton}') && at(landing, '<BecomeTutor className={`${linkButton}') < at(landing, '{STARTUP_LINE}'));
check('the "Built in South Africa" band comes after "Who it is for", inside main, on navy', at(landing, 'id="who-heading"') < at(landing, 'id="built-heading"') && at(landing, 'id="built-heading"') < at(landing, '</main>') && /data-startup-section className="bg-\[#0F172A\] text-white"/.test(landing));
check('the band says the two sentences of the plan and links to "Our story"', landing.includes('Built in South Africa, growing with you') && landing.includes('Tutorlage was founded in 2026 by Pakiso Daniel Setunku and is run from Gauteng.') && landing.includes("We're a young company and we improve the platform all the time, guided by what families and tutors tell us.") && /to="\/about"[\s\S]{0,400}Our story/.test(landing));
check('both footers carry the company description and a "What\'s New" link', [landing, footer].every((s) => s.includes('{COMPANY_DESCRIPTION}') && /<Link to="\/updates"[^>]*>What's New<\/Link>/.test(s)));
// ---- release 2 (PM line 195): /support "Help shape Tutorlage" ----
check('/support is a route, listed for search under its own title', /path="\/support" element=\{<Support \/>\}/.test(mainTsx) && /lazyRoute\(\(\) => import\('\.\/pages\/Support\.tsx'\)\)/.test(mainTsx) && PAGE_META.some((p) => p.path === '/support' && p.index && p.title.startsWith('Help shape Tutorlage')));
check('the start page band, both footers and About link to /support as "Help shape Tutorlage"', [landing, footer, about].every((s) => /to="\/support"[^>]*>\s*Help shape Tutorlage\s*<\/Link>/.test(s)) && (landing.match(/to="\/support"/g) ?? []).length === 2);
check('About has the "Help shape Tutorlage" section before the closing call to action, with the plan\'s words', at(about, 'id="about-today-title"') < at(about, 'id="about-shape-title"') && at(about, 'id="about-shape-title"') < at(about, 'id="about-cta-title"') && about.includes("Tutorlage grows with the people who use it. Tell us what works and what doesn't, suggest a feature, or share Tutorlage with a family or tutor who could use it."));
check('"Recommend a tutor" is off while experiment E01 runs: five cards, none leading to /teach', RECOMMEND_A_TUTOR_ON === false && supportCards().map((c) => c.action).join(' ') === 'spread_word share_feedback learn_with_us suggest_feature follow_progress');
check('switched on, it is the fourth card and shares /teach?src=support', supportCards(true).map((c) => c.action).join(' ') === 'spread_word share_feedback learn_with_us recommend_tutor suggest_feature follow_progress' && RECOMMEND_PATH === '/teach?src=support');
check("the page's heading and intro are the plan's words", SUPPORT_COPY.heading === 'Help shape Tutorlage' && SUPPORT_COPY.intro === "Tutorlage is an independent South African startup. You never need to do anything extra to use it, but if you'd like to help it grow, here's how.");
check('the new page and its words claim nothing: no "certified", "guarantee", "free", "like Uber" or police lines', !/certified|validated|guarantee|\bfree\b|uber|police|clearance/i.test(JSON.stringify([SUPPORT_COPY, supportCards(true), SUGGESTION_COPY])));
const main = async () => {
  const sent: unknown[] = [];
  const nav = (over: Partial<ShareNavigator>): ShareNavigator => ({ clipboard: { writeText: async (s) => { sent.push(s); } }, ...over });
  check('sharing uses the device share sheet where there is one', await shareAddress('https://x/', 'Tutorlage', nav({ share: async (d) => { sent.push(d); } })) === 'shared' && sent.length === 1);
  check('closing the share sheet copies nothing', await shareAddress('https://x/', 'Tutorlage', nav({ share: async () => { throw Object.assign(new Error('no'), { name: 'AbortError' }); } })) === 'cancelled' && sent.length === 1);
  check('with no share sheet, or a failing one, the address is copied', await shareAddress('https://x/a', 'Tutorlage', nav({})) === 'copied' && await shareAddress('https://x/b', 'Tutorlage', nav({ share: async () => { throw new Error('no'); } })) === 'copied' && sent.slice(1).join(' ') === 'https://x/a https://x/b');
  check('"copied" is never claimed when the copy fails', await shareAddress('https://x/', 'Tutorlage', { clipboard: { writeText: async () => { throw new Error('denied'); } } }) === 'failed' && await shareAddress('https://x/', 'Tutorlage', {}) === 'failed');
  if (failures > 0) process.exitCode = 1;
};
void main();
check('About has "Where we are today" between the safety panel and the closing call to action', at(about, 'id="about-safety-title"') < at(about, 'id="about-today-title"') && at(about, 'id="about-today-title"') < at(about, 'id="about-cta-title"'));
check('About states the three dated lines, and nothing "subject by subject" among them', ['October 2026', 'Tutorlage (Pty) Ltd is registered in South Africa.', 'November 2026', "Our first tutors are approved, and families can book a tutor through the tutor's own public page.", 'December 2026', 'New home screens for learners and tutors, and prices grouped into four levels.'].every((s) => about.includes(s)) && !/subject by subject/.test(about.slice(at(about, 'const MILESTONES'), at(about, 'const SAFETY_POINTS'))));
check('About closes the list with a link to What\'s New', /We release improvements often\.[\s\S]{0,120}<Link to="\/updates"[^>]*>See what's new<\/Link>/.test(about));
check('the welcome line is for families and students only', /\{role !== 'tutor' && \(\s*<p data-welcome-line[^>]*>\s*Welcome to Tutorlage, a growing South African platform\. We'd love to hear how your first lesson goes\.\s*<\/p>\s*\)\}/.test(createAccount));
const newCopy = [COMPANY_DESCRIPTION, STARTUP_LINE, landing.slice(at(landing, 'data-startup-section'), at(landing, '</main>')), about.slice(at(about, 'const MILESTONES'), at(about, 'const SAFETY_POINTS'))].join(' ');
check('the new words do not repeat the police-clearance lines', !/police|clearance/i.test(newCopy));
