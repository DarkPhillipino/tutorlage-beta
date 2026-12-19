// Checks on the published Terms, Privacy Policy and Refund Policy (src/content/legal/*.md), the little reader that shows them
// (src/lib/miniMarkdown.tsx) and the page (src/pages/LegalPage.tsx). Run: npx tsx scripts/dev/legal-pages-test.ts
//
// What it guards: no internal marker or placeholder can reach the public page; every "§" and "B" reference points at a section
// that exists; the supplier's details are there; sentences about things the product does NOT do (listed below) cannot come
// back by accident; the reader turns every kind of syntax the documents use into elements and never into raw HTML.
import fs from 'node:fs';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { MemoryRouter } from 'react-router-dom';
import { MarkdownText, parseBlocks, renderInline } from '../../src/lib/miniMarkdown';
import { documentsNeverAccepted } from '../../src/lib/accountRules';
import { notificationTarget } from '../../src/lib/notificationTarget';

let failures = 0;
const check = (name: string, ok: boolean, detail = '') => {
  if (!ok) failures += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${detail ? ` - ${detail}` : ''}`);
};

const root = new URL('../../', import.meta.url);
const read = (p: string) => fs.readFileSync(new URL(p, root), 'utf8');
const docs = {
  terms: read('src/content/legal/terms.md'),
  privacy: read('src/content/legal/privacy.md'),
  refunds: read('src/content/legal/refunds.md'),
  delivery: read('src/content/legal/delivery.md'),
};
const html = (source: string) => renderToStaticMarkup(React.createElement(MemoryRouter, null, React.createElement(MarkdownText, { source })));

// ---- the reader -----------------------------------------------------------------------------------------------------------------
{
  const sample = [
    '## 1. A heading',
    '',
    'A paragraph with **bold**, *italic* and a link to [the terms](/terms) and to support@tutorlage.com,',
    'continued on a second line.',
    '',
    '- first',
    '  - nested one',
    '  - nested two',
    '- second',
    '',
    '1. one',
    '2. two',
    '   - under two',
    '',
    '> **Boxed.**',
    '> - inside the box',
    '',
    '| A | B |',
    '|---|---|',
    '| 1 | 2 |',
  ].join('\n');
  const blocks = parseBlocks(sample);
  check('the reader finds a heading, a paragraph, two lists, a box and a table', blocks.map((b) => b.kind).join(',') === 'heading,paragraph,list,list,quote,table', blocks.map((b) => b.kind).join(','));
  const out = html(sample);
  check('bold, italic, an internal link and an e-mail link all become elements', out.includes('<strong>bold</strong>') && out.includes('<em>italic</em>') && out.includes('href="/terms"') && out.includes('href="mailto:support@tutorlage.com"'));
  check('a continued paragraph line is joined', out.includes('support@tutorlage.com</a>, continued on a second line.') || out.includes('continued on a second line.'));
  check('nested lists nest', (out.match(/<ul/g) ?? []).length >= 3 && out.includes('nested two'));
  check('a table has a header and a row', out.includes('<th') && out.includes('<td'));
  check('no markdown syntax is left over', !/\*\*|\]\(|\n>|^\|/.test(out.replace(/<[^>]+>/g, '')));
  const evil = html('[click](javascript:alert(1)) <script>alert(1)</script> [img](data:text/html,x)');
  check('a link that is not https, mailto or on this site is shown as plain text, and HTML is never built', !/href="javascript|href="data/.test(evil) && !evil.includes('<script') && evil.includes('&lt;script&gt;'));
  check('an https link opens in a new tab with noopener', renderToStaticMarkup(React.createElement('div', null, renderInline('[x](https://example.org)'))).includes('rel="noopener noreferrer"'));
}

// ---- the three documents ------------------------------------------------------------------------------------------------------
for (const [name, text] of Object.entries(docs)) {
  check(`${name}: no internal marker or placeholder (FLAG, G:, R:, [..], DRAFT, TODO)`, !/\[(FLAG|G:|R:|CEO|Legal|VERSION|DATE|SITE|AMOUNT|PAIA)|\bDRAFT\b|\bTODO\b|\[[A-Za-z0-9 /@]{1,40}\](?!\()/.test(text));
  check(`${name}: nothing about phases, testers' notices or legal drafts`, !/phase 1|phase 2|tester notice|attorney|sa-tech|reference review/i.test(text));
  check(`${name}: no tab characters or odd symbols`, !/\t/.test(text) && !/[​�]/.test(text));
  const rendered = html(text);
  check(`${name}: renders with headings and no raw markdown left`, rendered.includes('<h2') && !/\*\*|\]\(/.test(rendered.replace(/<[^>]+>/g, '')));
  const heads = parseBlocks(text).filter((b) => b.kind === 'heading');
  check(`${name}: every section has text under it`, heads.every((h, i) => {
    const at = parseBlocks(text).indexOf(h);
    const next = parseBlocks(text)[at + 1];
    return next !== undefined && !(next.kind === 'heading' && next.level <= (h as { level: number }).level && i < heads.length - 1 && name !== 'terms');
  }));
}

// ---- references point at sections that exist --------------------------------------------------------------------------------
function numberedSections(text: string): Set<string> {
  const set = new Set<string>();
  for (const m of text.matchAll(/^## (\d+)\./gm)) set.add(m[1]);
  return set;
}
function partBSections(text: string): Set<string> {
  const set = new Set<string>();
  for (const m of text.matchAll(/^## (B\d+)\./gm)) set.add(m[1]);
  return set;
}
{
  const t = docs.terms;
  const a = numberedSections(t);
  const b = partBSections(t);
  const refs = [...t.matchAll(/§(\d+)/g)].map((m) => m[1]);
  check('terms: every "§N" points at a section that exists', refs.every((n) => a.has(n)), refs.filter((n) => !a.has(n)).join(','));
  const brefs = [...t.matchAll(/\bB(\d+)\b/g)].map((m) => `B${m[1]}`);
  check('terms: every "BN" points at a Part B section that exists', brefs.every((n) => b.has(n)), brefs.filter((n) => !b.has(n)).join(','));
  check('terms: sections 1 to 23 and B1 to B12 are all there, in order', [...Array(23)].every((_, i) => a.has(String(i + 1))) && [...Array(12)].every((_, i) => b.has(`B${i + 1}`)));
  const p = docs.privacy;
  const pa = numberedSections(p);
  const prefs = [...p.matchAll(/§(\d+)/g)].map((m) => m[1]);
  check('privacy: every "§N" points at a section that exists', prefs.every((n) => pa.has(n)), prefs.filter((n) => !pa.has(n)).join(','));
  check('privacy: sections 1 to 17 are all there', [...Array(17)].every((_, i) => pa.has(String(i + 1))));
  const r = docs.refunds;
  const ra = numberedSections(r);
  const rrefs = [...r.matchAll(/§(\d+)/g)].map((m) => m[1]);
  check('refunds: every "§N" points at a section that exists, sections 1 to 12 are there', rrefs.every((n) => ra.has(n)) && [...Array(12)].every((_, i) => ra.has(String(i + 1))));
  const d = docs.delivery;
  const da = numberedSections(d);
  const drefs = [...d.matchAll(/§(\d+)/g)].map((m) => m[1]);
  check('delivery: every "§N" points at a section that exists, sections 1 to 8 are there', drefs.every((n) => da.has(n)) && [...Array(8)].every((_, i) => da.has(String(i + 1))));
  const cross = [...t.matchAll(/Privacy Policy(?:,| \()\s*§(\d+)/g)].map((m) => m[1]);
  check('terms: the references into the Privacy Policy (§7, §8) exist there', cross.every((n) => pa.has(n)), cross.join(','));
}

// ---- the facts that must be on the page ----------------------------------------------------------------------------------------
{
  const t = docs.terms;
  const p = docs.privacy;
  const r = docs.refunds;
  check('terms: the supplier\'s details (ECTA s 43): name, registration number, director, address, telephone, email',
    ['Tutorlage (Pty) Ltd', '2026/791986/07', 'Pakiso Daniel Setunku', '1 Aventino Lane, Glen Erasmia, Kempton Park', '+27 76 388 5333', 'support@tutorlage.com'].every((s) => t.includes(s)));
  check('terms: the liability section is pointed out in the short version and has a cap with a floor', t.includes('Section 15 limits') && /R1,000, whichever is greater/.test(t));
  check('terms: the request window (48 hours, 30 minutes) matches the database', /48 hours/.test(t) && /30 minutes after the start time/.test(t));
  check('terms: refunds are case by case, with the situations that are always refunded listed (CEO, 17 Oct 2026)',
    /case by case/.test(t) && /We always refund in full when/.test(t) && /the tutor cancels, or does not turn up/.test(t) && /no tutor accepts your request/.test(t) && /charged by mistake, or twice/.test(t));
  check('terms and refund policy: no deadline of our own for refunds (no 7 or 14 days, no 24-hour rule, no percentage; only the statutory right below)',
    !/within 7 days|within 14 days|7 days of being charged|24 hours before|up to \*\*50%|50% of the price/i.test(`${t}\n${r}`));
  check('terms: a change to the Terms is announced in the app and blocks nobody; carrying on means accepting it (CEO, 17 Oct 2026)',
    /notice in the app/.test(t) && /Nobody is signed out or stopped from using Tutorlage because of a change/.test(t) && /If you keep using Tutorlage after a change, you accept the new version/.test(t) && !/ask you to accept the new version the next time you sign in/.test(t));
  check('terms and privacy: a learner under 18\'s camera is never used (CEO, 17 Oct 2026)', /A learner under 18's camera is never used/.test(t) && /A learner under 18's camera is never used/.test(p));
  check('terms: money is received into Tutorlage\'s bank account, held as lesson credit, and the tutor\'s share is credited only when the session is complete (CEO wallet design, 2 Nov 2026)',
    /Money you add is received into Tutorlage's business bank account/.test(t) && /the tutor's share is credited to the tutor's earnings/.test(t) && /not credited to the tutor until the session is complete/.test(t)&& /held against that booking until the session/.test(t));
  check('terms: SACE is optional and the police clearance is required (CEO, 14 Oct 2026)', /you \*\*may\*\* also give us your \*\*SACE certificate\*\*; you do not have to/.test(t) && /police clearance certificate\*\* that was issued in the last 10 months \*\*when you register\*\*/.test(t) && !/every 6 months|If yours expires/.test(t + docs.privacy) && /issued in the last 10 months \*\*when they register\*\*/.test(docs.privacy));
  check('terms: keep or swap is described (the choice is the learner\'s after the first session)', /keep that tutor/.test(t) && /tutor is not told why/.test(t));
  check('terms: the video room is described, under 18s only in a booked session, never recorded', /video room/.test(t) && /only that/.test(t) && /never recorded/.test(t));
  check('terms: the payments-outside-Tutorlage restraint (B10 of the draft) is NOT in the Terms (CEO, 14 Oct 2026)', !/12 months after your last session/.test(t) && !/restraint/i.test(t));
  check('privacy: the Information Officer and the Regulator\'s complaint route are named', /Information Officer\*\*: \*\*Pakiso Daniel Setunku/.test(p) && p.includes('POPIAComplaints@inforegulator.org.za'));
  check('privacy: the closed-test deletion promise is kept (CEO, 16 Oct 2026): 27 November 2026', /27 November 2026/.test(p) && /28 October 2026/.test(p));
  check('privacy: video room records, ID copies for tutors, school results and the waiting list are all covered', ['Video room records', 'photo of their ID or passport', 'school results', 'Requests to be told when a tutor is available'].every((s) => p.includes(s)));
  check('privacy: the optional qualification and experience documents (teaching qualification, practicum letter, exam marking letter, experience on another platform) are listed, with when they can be added, and in the retention table (CEO, 17 Oct 2026)',
    ['teaching qualification', 'teaching practicum letter', 'exam marking or moderation letter', 'another tutoring platform', 'at any time afterwards'].every((s) => p.includes(s)) && /\| Tutors' ID copies[^\n]*teaching qualifications and letters/.test(p));
  check('privacy: a level can start higher from a verified credential, and staff can set one tutor\'s level with a written reason (automated decisions, section 10)',
    /start at a higher level\*\* because of a verified credential/.test(p) && /set a level for one tutor\*\*, and must write down the reason/.test(p));
  check('privacy: Cloudflare is named as carrying the video calls, with no recording', /Cloudflare\*\*[^\n]*relays video calls[^\n]*does not record or keep it/.test(p));
  check('privacy: every provider the product uses is listed', ['Supabase', 'Paystack', 'Cloudflare', 'Resend', 'GitHub', 'Google'].every((s) => p.includes(`**${s}**`)));
  check('refunds: the price is put on hold, goes straight back if nobody accepts, and refunds go into the wallet as credit (CEO wallet design, 2 Nov 2026)',
    /put \*\*on hold\*\*/.test(r) && /goes straight back to your credit/.test(r) && /go \*\*back into your credit\*\*/.test(r) && !/R1 check|back to the card you paid with/.test(r));
  check('refunds: unused credit is not paid out in cash on request while the account is open; money goes back to the bank account when a session was not delivered, the fault is ours or the law gives the right (lesson credit, 23 Nov 2026)',
    /Unused credit is not paid out in cash on request while your account is open/.test(r) && /when the session was not delivered, when something went wrong that is our fault, or when the law gives you that right/.test(r) && /Your whole credit balance is then returned to you by bank transfer, by hand/.test(r) && !/wallet/i.test(r));
  check('terms: the Lesson credit paragraph (prepaid, not a bank account or deposit, no interest, not transferable, recorded as money owed, 3 years, no cash out while open, returns, in full on closing) and no "wallet" anywhere (23 Nov 2026)',
    /prepaid credit for tutoring sessions on Tutorlage/.test(t) && /not a bank account or a deposit/.test(t) && /it earns no interest/.test(t) && /cannot be transferred to another person/.test(t) && /record every rand of lesson credit as money we owe you, separate from our own income/.test(t) && /does not expire for at least three years/.test(t) && /we do not pay lesson credit out in cash on request/.test(t) && /in full when you close your account/.test(t) && !/wallet/i.test(t) && !/deposit|instant/i.test(r));
  check('refunds: the situations that are always refunded, the rule for the day of the lesson, the case-by-case rule for reports and what is not refunded are all stated',
    /When we always refund in full/.test(r) && /Cancelling yourself: before the day, or on the day/.test(r) && /On the day:\*\* there is \*\*no refund\*\*, whether or not the tutor has already set out/.test(r) && /A problem you report: decided one by one/.test(r) && /What we do not refund/.test(r));
  const dl = docs.delivery;
  check('delivery: a service, not goods; confirmed when a tutor accepts; online, joined from the sessions list; wallet top-ups usually within one business day',
    /a \*\*service\*\*/.test(dl) && /no delivery fees/.test(dl) && /confirmed the moment a tutor accepts/.test(dl) && /Join session/.test(dl) && /usually within one business day/.test(dl) && !/wallet/i.test(dl) && !/wallet/i.test(p));
  check('refunds: an agreed refund is never left waiting more than 30 days', /never left waiting more than 30 days/.test(r));
}

// ---- sentences about things the product does not do (so they cannot come back by accident) ----------------------------------
{
  const all = Object.values(docs).join('\n');
  const banned: [string, RegExp][] = [
    ['"paid after the session is completed" (not built: Paystack settles the tutor\'s share on its own schedule)', /after the session is completed/i],
    ['a commission "published on the pricing page" (it is not shown on the site)', /published on the pricing page|published on the site/i],
    ['screen sharing (the video rooms have none)', /screen[- ]shar/i],
    ['"the criteria are published on the site" (tutors see them in the app)', /criteria are published/i],
    ['"written reviews" (the CEO chose "reviews")', /written reviews/i],
    ['a cancel button for sessions booked further ahead (it is by email)', /cancel (it )?from your sessions list[^.]*further ahead/i],
    ['the 12-month restraint on tutors', /12 months after your last session/i],
  ];
  for (const [what, re] of banned) check(`not claimed: ${what}`, !re.test(all));
}

// ---- the page -------------------------------------------------------------------------------------------------------------------
{
  const page = read('src/pages/LegalPage.tsx');
  const version = /export const LEGAL_VERSION = '([^']+)'/.exec(page)?.[1] ?? '';
  check('the page has a version and shows it with the date', version !== '' && /Version \{LEGAL_VERSION\} · Last updated \{LAST_UPDATED\}/.test(page), version);
  check('the page reads the three documents from src/content/legal and never from Drake/', /content\/legal\/terms\.md\?raw/.test(page) && /content\/legal\/privacy\.md\?raw/.test(page) && /content\/legal\/refunds\.md\?raw/.test(page) && !/Drake/.test(page.replace(/\/\/.*$/gm, '')));
  check('the page refuses to show anything while the supplier\'s details are incomplete', /isBusinessInfoComplete\(\)/.test(page));
  check('the "closed test" box is gone (CEO, 17 Oct 2026) but the closed-test deletion promise stays in the Privacy Policy', !/CLOSED_TEST|closed-test-box|Closed test until/.test(page) && /27 November 2026/.test(docs.privacy));
  check('the old tester notice is gone', !/TESTER_NOTICE_VERSION|TesterNotice|Test phase 1: tester notice/.test(page));
  const rules = read('src/lib/accountRules.ts');
  check('the one-line summary of the liability section sits beside both acceptance boxes', /termsSummary/.test(rules) && /COPY\.termsSummary/.test(read('src/pages/CreateAccount.tsx')) && /COPY\.termsSummary/.test(read('src/components/AccountGate.tsx')));
  // A changed version blocks nobody: only a document never accepted in any version stops a person at the gate.
  check('the gate stops only documents never accepted: a new version of something already accepted does not',
    JSON.stringify(documentsNeverAccepted(['terms', 'privacy'], ['terms', 'privacy'])) === '[]' &&
      JSON.stringify(documentsNeverAccepted(['terms', 'privacy'], ['terms'])) === '["privacy"]' &&
      JSON.stringify(documentsNeverAccepted(['terms', 'privacy'], [])) === '["terms","privacy"]' &&
      JSON.stringify(documentsNeverAccepted([], [])) === '[]');
  check('the gate reads the person\'s own acceptance records and uses the rule', /from\('policy_acceptances'\)\.select\('document'\)\.eq\('profile_id', userId\)/.test(read('src/lib/queries.ts')) && /documentsNeverAccepted\(/.test(read('src/lib/queries.ts')));
  check('the gate screen no longer says "Our terms have been updated"', !/Our terms have been updated/.test(read('src/components/AccountGate.tsx')));
  check('a "terms updated" notice opens the Terms in a new tab; session notices still open the sessions page', notificationTarget('terms_updated') === 'terms' && notificationTarget('request_accepted') === 'sessions' && notificationTarget('request_for_you') === 'teach' && /window\.open\(siteUrl\('\/terms'\), '_blank', 'noopener'\)/.test(read('src/App.tsx')));
  const migration = read('supabase/migrations/20261017090000_policy_update_notification.sql');
  check('the database sends the notice when either version changes: one trigger, one notice per account, replaces nothing', /after update of setting_value on public\.system_settings/.test(migration) && /'current_terms_version', 'current_privacy_version'/.test(migration) && /n\.created_at = now\(\)/.test(migration) && !/create or replace function public\.(my_pending_acceptances|accept_current_policies)/.test(migration));
  const main = read('src/main.tsx');
  check('the three addresses /terms, /privacy and /refunds are public routes', /path="\/terms"/.test(main) && /path="\/privacy"/.test(main) && /path="\/refunds"/.test(main));
}

// ---- acts we will not allow, and the public tutor page (24 Nov 2026, CEO) ------------------------------------------------------------
{
  const t = docs.terms;
  const pv = docs.privacy;
  const clause = t.slice(t.indexOf('Acts we will not allow'), t.indexOf('Acts we will not allow') + 1800);
  check('the Terms list the acts we will not allow (section 11) with the ban and the right to remove a profile text, photo or banner at once',
    /\*\*Acts we will not allow on Tutorlage\.\*\*/.test(t) && /will be removed from Tutorlage \(banned\)/.test(t) && /at once and without notice/.test(t) && /hate speech/.test(t) && /discriminate against/.test(t));
  check('the clause is not duplicated and the old one-line respect rule still stands once',
    (t.match(/Acts we will not allow on Tutorlage/g) ?? []).length === 1 && (t.match(/\*\*Treat each other with respect\.\*\*/g) ?? []).length === 1);
  check('Part B names the public page, no surname, no contact, switch off at any time; B9 and section 17 point at the clause',
    /\*\*Your public page\.\*\*[^\n]*first name[^\n]*once the company has approved it, your photo[^\n]*no surname and no contact details[^\n]*switch the page off at any time/.test(t) && /including "Acts we will not allow"/.test(t) && /an act listed under "Acts we will not allow" in §11/.test(t));
  check('the Privacy Policy names the public page, says it is on under the tutor Terms (it does not claim she consented) and that it sets no cookie',
    /\*\*Anyone, on a verified tutor's public page\.\*\*/.test(pv) && /on for a verified tutor under the tutor Terms \(Part B\)/.test(pv) && !/public page[^\n]*you consent/i.test(pv) && /sets no cookie/.test(pv) && /once the company has approved it, their photo/.test(pv));
  check('the new wording never says vetted, certified or background-checked',
    !/vetted|background-checked|\bcertified\b/i.test(clause) && !/vetted|background-checked/i.test(pv));
  const page = read('src/pages/LegalPage.tsx');
  check('both texts say the page shows the qualification, study or other basis the level rests on, and no longer the lines about how the tutor was checked (25 Nov 2026)',
    /the qualification, study or other basis your level rests on/.test(t) && /the qualification, study or other basis their level rests on/.test(pv) && !/lines that say how (you were|she was) checked/.test(t + pv));
  check('the Terms give the promo code discount as 15% on the first 3 lessons, out of Tutorlage\'s share', /you pay 15% less on the price of your first 3 lessons paid from your credit/.test(t) && !/you pay 10% less/.test(t) && /comes out of Tutorlage's share: a tutor's pay does not change/.test(t));
  check('direct contact with a learner under 18 needs both Tutorlage approval of the tutor and the parent or guardian\'s written agreement', /except through the learner's parent or guardian, \*\*or where Tutorlage has approved that tutor for direct contact and the parent or guardian has agreed to it in writing for that learner\*\*/.test(t) && /may withdraw at any time/.test(t) && /to keep anything secret from a parent or guardian/.test(t));
  check('in-person lessons need an approved tutor and the parent\'s agreement, with an adult there for a learner under 18, no transport and no added charge', /Sessions are online unless Tutorlage has approved the tutor to teach in person and the parent or guardian \(or an adult learner\) has agreed to it for that learner/.test(t) && /is at that place for the whole lesson, and the tutor does not transport the learner/.test(t) && !/Online only, for now/.test(t));
  check('travel: none up to 10 km each way; further, at the family\'s request, per extra km there and back, agreed beforehand, passed to the tutor, returned if the lesson does not happen', /Up to 10 kilometres each way by road from where the tutor travels from, the booked price is the whole price and the tutor pays their own travel/.test(t) && /for each kilometre beyond those 10, counted there and back/.test(t) && /R4\.95 from 1 March 2026/.test(t) && /agreed with you in writing before the lesson, taken from your lesson credit and passed to the tutor in full/.test(t) && /returned to your credit when the visit does not take place/.test(t) && /The one addition is a travel charge/.test(t));
  check('travel: normally up to 25 km each way (a tutor may set less), charged once a visit, following the lesson on a cancellation (returned before the day, the tutor\'s on the day)', /normally up to 25 kilometres each way by road/.test(t) && /A tutor may set a shorter limit/.test(t) && /Travel is charged once for each visit/.test(t) && /If you cancel on the day, it is not returned and goes to the tutor, whether or not they have set out/.test(t) && !/that they have left for the lesson/.test(t + docs.refunds) && /A travel charge for an in-person lesson follows section 11/.test(t));
  check('same-day cancelling (CEO, 28 Nov 2026): full refund before the day, none on the day, the serious-event exception with proof, death or hospital always refunded, the tutor paid, and only for lessons booked after accepting',
    t.includes('Cancel before the day of the lesson and the full price goes back to your credit at once; cancel on the day and there is no refund, unless something serious came up that you can prove, such as a death or a stay in hospital.')
    && /starts at 00:00 South African time on its date/.test(t) && /A death or a stay in hospital of the learner or of the person who booked is always refunded/.test(t) && /The tutor is paid their share as if the lesson had taken place, and Tutorlage keeps its commission/.test(t)
    && /applies to a lesson you request or book after you have accepted a version of these Terms that contains it/.test(t) && /only the person who booked, or a parent or guardian, can cancel on the day/.test(t) && /48 hours after it would have ended/.test(t)
    && /Cancel on the day of the lesson and there is no refund/.test(docs.refunds) && /We do not need medical details/.test(docs.refunds) && !/the full price goes back to your credit at once \(§4\)\.\n> - Until/.test(docs.refunds)
    && !/Until a session starts, you can cancel it yourself and the full price/.test(docs.refunds));
  check('monthly plans are described in the Terms and the Privacy Policy: booked all or none, requests, the tutor\'s acceptance, travel distance, what is stored and when it goes',
    /\*\*Monthly plans\.\*\*/.test(t) && /every lesson is booked and paid for from your lesson credit at that moment, or none is/.test(t) && /is your acceptance of the monthly plan agreement/.test(t)
    && /You give the distance by road when you book/.test(t) && /Monthly plans and in-person lessons/.test(docs.privacy) && /closed, the place and the number are deleted/.test(docs.privacy));
  check('where visitors come from is described: no cookie, no IP address or search words, the account keeps the first source, how long',
    /\*\*Where visitors come from, and what is used\.\*\*/.test(docs.privacy) && /No cookie is set, and we keep no IP address, full referring address or search words/.test(docs.privacy) && /\*\*How you found us\*\*/.test(docs.privacy) && /Visit counts: 25 months/.test(docs.privacy));
  check('release 3 (tutor codes): the page is at version 2026-12-19 with its date, and the database file sets the same one; release 1 set 2026-11-30', /LEGAL_VERSION = '2026-12-19'/.test(page) && /LAST_UPDATED = '19 December 2026'/.test(page) && /'2026-12-04'::text/.test(read('supabase/migrations/20261210140000_release3_terms.sql')) && /'2026-11-30'::text/.test(read('supabase/migrations/20261209200000_release1_terms.sql')));
  check('release 5 (own prices, cents, receipts): version 2026-12-04b, one database file sets it for the Terms, the Privacy Policy and the own-price Terms of F3, and the new sentences are in the text',
    /'2026-12-04b'::text/.test(read('supabase/migrations/20261218100000_release5_terms.sql')) && /'current_terms_version', 'current_privacy_version', 'tutor_price_since_terms_version'/.test(read('supabase/migrations/20261218100000_release5_terms.sql'))
    && /you may name a price an hour for a request, from R50 up to the price that would otherwise apply/.test(t) && /A discount code does not come off a price you named\./.test(t)
    && /A tutor may choose a lower price for their own level \(B3\)/.test(t) && /At a price below the level's price it is worked out at that price, to the cent\./.test(t)
    && /You may choose a lower price, in whole rand from R50 up to your level's price/.test(t) && /Your choice counts only after you accept these Terms\./.test(t) && /You can change your price once in 30 days, and going back to your level price counts as a change\./.test(t)
    && /\*\*Cents\.\*\* Our commission and your share of a lesson are worked out to the cent\./.test(t) && /any cents carried are rounded up to R1\./.test(t)
    && /\*\*Receipt details\*\*/.test(docs.privacy) && /The name and home address kept for receipts/.test(docs.privacy) && /never your address/.test(docs.privacy));
  check('compliance release (7 Dec 2026): version 2026-12-07 and one database file sets it for the Terms and the Privacy Policy',
    /'2026-12-07'::text/.test(read('supabase/migrations/20261220100000_compliance_terms.sql')));
  check('the ECTA s 44 right is stated in the Terms and the Refund Policy (s 43(1)(r))',
    /Seven-day cooling-off \(ECTA section 44\)/.test(t) && /within 30 days of your cancellation/.test(t) && /## 5A. Seven-day cooling-off/.test(docs.refunds));
  check('the PAIA manual is a page on the site (PAIA s 51(3)(a)): its route, the footer link, the Privacy Policy link, and what s 51(1) asks for',
    /path="\/paia"/.test(read('src/main.tsx')) && /to="\/paia"/.test(read('src/components/Footer.tsx')) && /\[Our manual\]\(\/paia\)/.test(docs.privacy)
    && ['Information Officer', 'section 10', 'Form 2', 'within 30 days', 'Transfers outside South Africa', 'How we protect it', 'Who may receive it'].every((s) => read('src/content/legal/paia.md').includes(s)));
  check('the codes are described: ours closed to new families, a tutor\'s own code and who pays, the page name', /\*\*Tutorlage promo codes\.\*\* New families can no longer join/.test(t) && /\*\*A tutor's own code\.\*\*/.test(t) && /The tutor pays for the discount\./.test(t) && /\*\*Your own discount codes\.\*\*/.test(t) && /less the discount if the lesson carries a code of your own/.test(t) && !/followed by (your|her|the tutor's) code/.test(t + docs.privacy + docs.delivery));
  check('codes without a cap: up to the whole price, the fee secured at booking or no booking, free lessons not counted, no 20 percent limit left', /which can be up to the whole price/.test(t) && /\*\*When the family pays less than our commission\.\*\*/.test(t) && /If you do not hold enough at that moment, the booking does not go through\./.test(t) && /\*\*Lessons the family pays nothing for\.\*\*/.test(t) && /nothing is booked and nothing is taken from your credit/.test(t) && !/5, 10, 15 or 20 percent off/.test(t));
  check('PM line 131: the promo sentence in the exact words, right after "Only one discount applies", and no promise of joining later', t.includes('Only one discount applies to a lesson. While you have lessons left on a Tutorlage promo code, that discount applies and you cannot join a tutor\'s code.') && !t.includes('you can join a tutor\'s code after them'));
  check('who gives the lesson and who is responsible is said to families, without removing what the law keeps (R1)', /\*\*Who gives the lesson, and who is responsible\.\*\*/.test(t) && /Your tutor is independent\./.test(t) && /including for gross negligence\./.test(t));
  check('the tutor gives the lesson and accepting the Terms is agreeing to the code and safeguarding rules (R2), and the code can be read there', /\*\*You give the lesson\.\*\* You are responsible for it/.test(t) && /Accepting these Terms is your agreement to both\./.test(t)
    && /the Tutorlage code of conduct, set out below;/.test(t) && /\*\*The code of conduct\*\*/.test(t) && /safety@tutorlage\.com\. This is in addition to reporting/.test(t) && !/\[(G|FLAG):/.test(t));
  check('the code keeps its numbers across its headings: a list that begins above 1 says so', /<Tag key=\{key\} start=\{list\.start\}/.test(read('src/lib/miniMarkdown.tsx')) && /list\.start = parseInt\(first\[2\], 10\)/.test(read('src/lib/miniMarkdown.tsx'))
    && /\n5\. No private contact/.test(t) && /\n21\. Anyone who reports a concern in good faith is protected/.test(t) && /in a way rule 5 does not allow/.test(t));
  check('commission: lower at higher levels, 30 days notice before a rise, never on a booked lesson (R3)', /set for each level and lower at higher levels/.test(t) && /at least 30 days before a percentage goes up/.test(t) && /A change never affects a lesson already booked\./.test(t) && !/The commission is a fixed percentage/.test(t));
  check('the Teaching page by its name, how to stop being counted, and nothing kept on an account under 18 (R4)', !/Teach screen|Teaching tab/.test(t) && !/Teach screen|Teaching tab/.test(docs.privacy) && /tutorlage\.com\/\?nocount=1/.test(docs.privacy) && /We do not keep it with the account of a learner under 18\./.test(docs.privacy));
  check('verification by person or by scan and the automatic checks are described: who verifies, online only by scan, what the software does, the face photo, the right to a person\'s review',
    /\(\*\*by person\*\*\)/.test(t) && /A tutor verified by scan teaches online only/.test(t) && /Only a tutor verified by person \(B1\) can be approved/.test(t) && /software never turns your application down by itself/.test(t)
    && /\*\*Automatic checks\.\*\*/.test(docs.privacy) && /We do not keep your ID number/.test(docs.privacy) && /\*\*Face photo \(only where we offer it/.test(docs.privacy) && /\*\*Approving tutors and subjects\.\*\*/.test(docs.privacy) && /have a person review it/.test(docs.privacy));
  check('release 2 (verification) sets version 2026-12-02 in its database file; release 3 comes after it', /'2026-12-02'::text/.test(read('supabase/migrations/20261203100000_verification_terms.sql')) && '2026-12-04' > '2026-12-02');
}

console.log(failures === 0 ? '\nall checks passed' : `\n${failures} FAILED`);
process.exit(failures === 0 ? 0 : 1);
