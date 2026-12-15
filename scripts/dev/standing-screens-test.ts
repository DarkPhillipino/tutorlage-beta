// Recruitment standards, stage 5 (PM line 174 (h)): the tutor's standing screens and the public ratings, checked without a browser or a database.
// The fixtures are the REAL answers of the database functions, printed by the rolled-back proof supabase/tests/recruitment_stage5.sql (group J).
//   npx --no-install tsx scripts/dev/standing-screens-test.ts
import fs from 'node:fs';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import {
  BANNED_LABELS, KIND_CHOICES, NO_RATINGS_WORDS, STATUS_WORDS, disputeLine, dropSentence, ceilingSentence, formatDay, groundChoices, lowSentence, overallRatingWords,
  parseDisputable, parsePublicRatings, parseRequests, parseStanding, parseWarning, ratingWords, reasonProblem, requestLine, statusMeaning, subjectRatingWords, warningText, windowSentence,
  type OfferingStatus, type ProgressView, type StandingApi, type StandingView,
} from '../../src/lib/standing';
import { LowRatingsCardView, ProgressCardView, SubjectsCardView } from '../../src/components/StandingCards';

let failures = 0;
const check = (name: string, ok: boolean, detail = '') => {
  if (!ok) failures += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${detail ? ` - ${detail}` : ''}`);
};
const fx = JSON.parse(fs.readFileSync(new URL('./standing-screens-fixtures.json', import.meta.url), 'utf8'));
const src = (p: string) => fs.readFileSync(new URL(`../../${p}`, import.meta.url), 'utf8');
const noApi: StandingApi = {
  standing: async () => null, requests: async () => null, warning: async () => null, disputable: async () => [], dispute: async () => undefined, reinstate: async () => undefined,
};
const text = (html: string) => html.replace(/<[^>]+>/g, ' ').replace(/&#x27;/g, "'").replace(/&quot;/g, '"').replace(/&amp;/g, '&').replace(/\s+/g, ' ');

// ---------------------------------------------------------------- switch OFF: nothing
check('O1 the database answers null while the switch is off: nothing is parsed', parseStanding(null) === null && parseRequests(null) === null && parseWarning(null) === null && parsePublicRatings(null) === null);
check('O2 no public rating words without an answer', subjectRatingWords(null, 'Zorology') === null && overallRatingWords(null) === null);
const loader = src('src/components/StandingCards.tsx');
check('O3 the loader draws nothing (null) when the first read answers nothing', /if \(!s\) \{ setStanding\(null\); return; \}/.test(loader) && /if \(!standing\) return null;/.test(loader));
const page = src('src/pages/TutorPublicPage.tsx');
// After the rebase onto main's public-page redesign (11 Dec) the lines are drawn inside SubjectTiles in TutorProfile.tsx; the page hands it the words.
const tiles = src('src/components/TutorProfile.tsx');
check('O4 the public page draws a rating line only when there are words for it', /overall=\{overallRatingWords\(ratings\)\}/.test(page) && /ratingFor=\{\(subject\) => subjectRatingWords\(ratings, subject\)\}/.test(page) && /\{overall && </.test(tiles) && /\{rating && </.test(tiles));
check('O5 the public page function itself is not called differently (same rpc, same argument)', /client\.rpc\('public_tutor_page', \{ p_code: code \}\)/.test(src('src/lib/publicTutorPage.ts')));
check('O6 the Teaching page places the cards once', (src('src/components/TeachingPage.tsx').match(/<StandingCards api=\{realStandingApi\} \/>/g) ?? []).length === 1);

// ---------------------------------------------------------------- the database's real answers
const st = parseStanding(fx.standing) as StandingView;
check('P1 the standing parses', !!st && !!st.progress && st.subjects.length === 1);
const p = st.progress as ProgressView;
check('P2 completed and rated lessons are two separate numbers (6 and 5)', p.completedLessons === 6 && p.ratedLessons === 5);
check('P3 the window is the new one, after the level change', !!p.window && p.window.number === 2 && p.window.afterDemotion && p.window.rated === 1 && p.window.low === 0);
check('P4 the ceiling and the last drop are read', p.ceiling?.level === '2B' && p.lastDrop?.from === '2C' && p.lastDrop?.to === '2B');
const progressHtml = text(renderToStaticMarkup(React.createElement(ProgressCardView, { progress: p })));
check('P5 the card shows the two numbers under their own names', /6 Completed lessons/.test(progressHtml) && /5 Rated lessons/.test(progressHtml), progressHtml.slice(0, 160));
check('P6 the card says what a window is, how many are rated and that unrated lessons are neutral',
  progressHtml.includes('A window is your first 10 rated lessons after your level changed. 1 of 10 rated so far.') && progressHtml.includes('A lesson nobody has rated is neutral'));
check('P7 after a level change: the old and new level, that the new window counts only later lessons, and what the ceiling means',
  progressHtml.includes('Your level changed from Level 2C to Level 2B') && progressHtml.includes('It counts only lessons completed after that day') && progressHtml.includes('Level 2B is the highest level you can hold'));
check('P8 never a sum of the two numbers (11) anywhere', !/\b11\b/.test(progressHtml));
check('P9 the low-rating sentence for each window state',
  lowSentence({ ...p.window!, low: 0 }).startsWith('No low ratings so far') && lowSentence({ ...p.window!, low: 1 }).startsWith('1 low rating so far') &&
  lowSentence({ ...p.window!, status: 'failed', low: 2 }).startsWith('It ended with 2 low ratings') && lowSentence({ ...p.window!, status: 'passed', low: 1 }).startsWith('You finished it with 1 low rating'));
check('P10 a first window with no change shows no drop and no ceiling', dropSentence({ ...p, lastDrop: null, ceiling: null, window: { ...p.window!, afterDemotion: false } }) === null &&
  ceilingSentence({ ...p, ceiling: null }) === null && windowSentence({ ...p.window!, afterDemotion: false }) === 'A window is your first 10 rated lessons. 1 of 10 rated so far.');

const s0 = st.subjects[0];
check('S1 the subject, its status and its open warning are read', s0.name === 'Zorology' && s0.status === 'active' && !!s0.warningCase && s0.completed === 6 && s0.rated === 5);
const reqs = parseRequests(fx.requests)!;
const subjHtml = text(renderToStaticMarkup(React.createElement(SubjectsCardView, { api: noApi, standing: st, requests: null, reload: () => undefined })));
check('S2 an active subject says it is open and offers the notice', subjHtml.includes('Open for bookings') && subjHtml.includes('Read the notice'));
const susp: StandingView = { ...st, subjects: [{ ...s0, status: 'suspended', reason: 'Three low ratings in a row and the lesson plans were not sent', warningCase: null }] };
const suspHtml = text(renderToStaticMarkup(React.createElement(SubjectsCardView, { api: noApi, standing: susp, requests: reqs, reload: () => undefined })));
check('S3 a suspended subject: plain status, the officer\'s own words, the request and the officer\'s answer, and the way to ask again',
  suspHtml.includes('Not open for new bookings') && suspHtml.includes('An officer wrote: “Three low ratings in a row and the lesson plans were not sent”') &&
  suspHtml.includes('Not approved yet') && suspHtml.includes('Please also send two lesson plans for Grade 10') && suspHtml.includes('Ask for this to be reopened'), suspHtml.slice(0, 300));
const openReq = { ...reqs, reinstatements: [{ ...reqs.reinstatements[0], status: 'open' as const, answer: null, decidedAt: null }] };
const openHtml = text(renderToStaticMarkup(React.createElement(SubjectsCardView, { api: noApi, standing: susp, requests: openReq, reload: () => undefined })));
check('S4 while a request is open the tutor cannot send a second one', openHtml.includes('An officer will read it and answer') && !openHtml.includes('Ask for this to be reopened'));
const closedSwitch = text(renderToStaticMarkup(React.createElement(SubjectsCardView, { api: noApi, standing: { ...susp, reinstatementOpen: false }, requests: null, reload: () => undefined })));
check('S5 with the reinstatement switch off there is no way to ask', !closedSwitch.includes('Ask for this to be reopened'));
check('S6 every status has plain words, and a restricted subject names its grades',
  (['active', 'under_review', 'restricted', 'suspended', 'removed'] as OfferingStatus[]).every((x) => STATUS_WORDS[x].length > 0 && statusMeaning({ status: x, minGrade: 'Grade 8', maxGrade: 'Grade 9' }).length > 0) &&
  statusMeaning({ status: 'restricted', minGrade: 'Grade 8', maxGrade: 'Grade 9' }) === 'Families can book you for Grade 8 to Grade 9 only.');
check('S7 every kind of evidence the database accepts can be chosen', KIND_CHOICES.map((k) => k.value).join(',') === 'training,study,results,preparation,demonstration,other');
check('S8 an empty subject list draws no card', renderToStaticMarkup(React.createElement(SubjectsCardView, { api: noApi, standing: { ...st, subjects: [] }, requests: null, reload: () => undefined })) === '');

const w = parseWarning(fx.warning)!;
check('W1 the warning detail: subject, 2 of 5, the latest ratings newest first', w.subject === 'Zorology' && w.low === 2 && w.of === 5 && w.latest.length === 5 && w.latest[0].rating === 5 && w.latest[1].low);
check('W2 the warning words are the spec\'s, with the subject filled in', warningText(w).startsWith('Your recent Zorology lessons have received two ratings of three stars or below.'));

const rated = parseDisputable(fx.disputable);
check('D1 the low ratings parse, with the dispute state', rated.length === 2 && rated[0].canDispute && rated[1].disputeStatus === 'kept');
check('D2 each low rating says "can be disputed until <date>"', disputeLine(rated[0]) === `Can be disputed until ${formatDay(rated[0].disputeUntil)}.` && /^Can be disputed until \d{1,2} \w{3} 2026\.$/.test(disputeLine(rated[0])), disputeLine(rated[0]));
check('D3 a decided dispute says what was decided', disputeLine(rated[1]) === 'You disputed this rating and an officer decided it stands.');
check('D4 after 7 days only serious grounds are offered, and the line says so',
  groundChoices(true).map((g) => g.value).join(',') === 'fraud,extortion,abusive_content,other_serious' && groundChoices(false).length === 8 &&
  disputeLine({ ...rated[0], seriousOnly: true }).startsWith('The 7 days are over.'));
check('D5 a pending dispute says the rating still counts', disputeLine({ ...rated[0], canDispute: false, disputeStatus: 'pending' }).includes('it still counts'));
check('D6 the reason needs 20 characters', reasonProblem('too short') !== null && reasonProblem('This is twenty chars') === null);
const ratHtml = text(renderToStaticMarkup(React.createElement(LowRatingsCardView, { api: noApi, ratings: rated, requests: reqs, reload: () => undefined })));
check('D7 the card shows the stars, the date line, the officer\'s answer and one dispute button (only for the open one)',
  ratHtml.includes('1 star, Zorology, Grade 10') && ratHtml.includes('Can be disputed until') && ratHtml.includes('An officer wrote: “The room log shows the lesson ran for the full hour so the rating stands”') &&
  (ratHtml.match(/Dispute this rating/g) ?? []).length === 1, ratHtml.slice(0, 300));
check('D8 no low ratings and no disputes: no card', renderToStaticMarkup(React.createElement(LowRatingsCardView, { api: noApi, ratings: [], requests: { reinstatements: [], disputes: [] }, reload: () => undefined })) === '');
check('D9 a request line for each state', requestLine({ ...reqs.reinstatements[0], status: 'approved' }).includes('next 5 lessons') && requestLine({ ...reqs.reinstatements[0], status: 'open' }).includes('An officer will read it'));

// ---------------------------------------------------------------- the public ratings
const pr = parsePublicRatings(fx.ratings)!;
check('Q1 the database answer parses: 2.0 from 1 rating', pr.overall?.average === 2 && pr.overall?.count === 1 && pr.subjects[0].subject === 'Zorology');
check('Q2 a rating always comes with its count', ratingWords(4.8, 3) === '4.8 stars from 3 ratings' && ratingWords(5, 1) === '5.0 stars from 1 rating' && subjectRatingWords(pr, 'Zorology') === '2.0 stars from 1 rating');
check('Q3 a subject with no rating says it is new, never a 5 or a 0', subjectRatingWords(pr, 'Quilology') === NO_RATINGS_WORDS && !/\b[05](\.0)? stars/.test(NO_RATINGS_WORDS));
check('Q4 no ratings at all: no overall line', overallRatingWords(parsePublicRatings({ overall: null, subjects: [] })) === null && overallRatingWords(parsePublicRatings({ overall: { count: 0, average: null }, subjects: [] })) === null);
check('Q5 the overall line is the database\'s average of all valid ratings (never worked out here from subject averages)', !/reduce|subjects\.map\([^)]*average/.test(src('src/lib/standing.ts').split('the public ratings')[1] ?? ''));
check('Q6 no verdict words for a tutor with few ratings: no "new tutor", "top", "excellent" or star colours', !/top|excellent|amazing|poor|bad|new tutor/i.test(ratingWords(2, 1) + ratingWords(5, 1) + NO_RATINGS_WORDS) && !/amber|yellow|text-red|bg-red/.test(page));

// ---------------------------------------------------------------- words
const allWords = [
  progressHtml, subjHtml, suspHtml, openHtml, ratHtml, warningText(w), NO_RATINGS_WORDS, ...Object.values(STATUS_WORDS),
  ...(['active', 'under_review', 'restricted', 'suspended', 'removed'] as OfferingStatus[]).map((x) => statusMeaning({ status: x, minGrade: null, maxGrade: null })),
  ...groundChoices(false).map((g) => g.label), ...KIND_CHOICES.map((k) => k.label), loader,
].join(' \n ');
check('X1 none of the banned labels or verdict words appear anywhere on these screens', !BANNED_LABELS.test(allWords), (allWords.match(BANNED_LABELS) ?? [''])[0]);
check('X2 no legal language', !/hereby|pursuant|liable|liability|breach of contract|in terms of section|clause \d/i.test(allWords));
check('X3 the Terms are not touched by this stage', !/terms/i.test(src('src/lib/standingData.ts') + src('src/lib/standing.ts')) && !/TermsPage|LegalPage/.test(loader));
check('X4 colours: navy, cream, white and the one green of the buttons only', !/#[0-9A-Fa-f]{6}/.test(loader.replace(/#FAF7F2|#0F172A|#15803D|#166534/g, '')));

// ---------------------------------------------------------------- every call matches a database function, name and argument names
const migs = fs.readdirSync(new URL('../../supabase/migrations/', import.meta.url)).filter((f) => f.startsWith('202612231')).map((f) => src(`supabase/migrations/${f}`)).join('\n');
const calls = [...(src('src/lib/standingData.ts') + src('src/lib/standing.ts')).matchAll(/rpc\('([a-z_]+)'(?:, \{ ([^}]*) \})?\)/g)]
  .map((m) => ({ fn: m[1], args: (m[2] ?? '').split(',').map((a) => a.split(':')[0].trim()).filter(Boolean) }));
const mismatched = calls.filter(({ fn, args }) => {
  const def = migs.match(new RegExp(`create (?:or replace )?function public\\.${fn}\\(([^)]*)\\)`));
  if (!def) return true;
  const params = def[1].split(',').map((x) => x.trim().split(/\s+/)[0]).filter(Boolean);
  return params.length !== args.length || args.some((a) => !params.includes(a));
});
check('X5 each of the 7 calls names a function of the stage 4 or 5 migrations, with the same argument names', calls.length === 7 && mismatched.length === 0, `${calls.length} calls; mismatched: ${mismatched.map((m) => m.fn).join(', ')}`);

console.log(failures ? `\n${failures} FAILED` : '\nall checks passed');
process.exit(failures ? 1 : 0);
