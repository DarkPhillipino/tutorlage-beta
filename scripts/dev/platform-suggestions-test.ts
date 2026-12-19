// Checks on the "HELP SHAPE TUTORLAGE" box of the Learn and Teach screens, the Suggestions box until 14 Dec 2026 (CEO's request, 5 Nov 2026; PM line 195, build
// plan section 10). Run: npx tsx scripts/dev/platform-suggestions-test.ts
// Proves, with a fake database client, rendered markup and by reading the source and the migration text: the words are the plan's; seven categories; the checks
// run before any call; the browser calls one function with the text, the category and the page's path (no query string, no user id) and gets the reference back;
// every answer of the database becomes a plain sentence; what a person types is never rendered as HTML; the box sits just above the footer for a signed-in
// person only; the client's constants and sentences equal the migrations'; no new text says "free".
// It does NOT prove the database behaviour (supabase/tests/platform_suggestions.sql and suggestion_categories.sql, rolled back) or the box in a real browser.
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { MemoryRouter } from 'react-router-dom';
import {
  SUGGESTIONS_PER_DAY, SUGGESTION_CATEGORIES, SUGGESTION_COPY, SUGGESTION_MAX_CHARS, checkSuggestion, describeSuggestionError, sendSuggestion, suggestionLength,
  suggestionRoute, type SuggestionClient,
} from '../../src/lib/platformSuggestions';
import { PlatformSuggestionBox } from '../../src/components/PlatformSuggestionBox';

const rootRequire = createRequire(new URL('../../package.json', import.meta.url));
const React = rootRequire('react') as typeof import('react');
const render = (rootRequire('react-dom/server') as typeof import('react-dom/server')).renderToStaticMarkup;

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');
const code = (p: string) => read(p).replace(/\/\*[\s\S]*?\*\//g, '').replace(/^\s*\/\/.*$/gm, '');

const MIGRATION = read('supabase/migrations/20261105120000_platform_suggestions.sql');
const CATEGORIES_SQL = read('supabase/migrations/20261226100000_suggestion_categories.sql');

type Answer = { data: unknown; error: { code?: string; message?: string } | null };
// A fake client: records every call and answers as scripted.
function fake(answer: () => Answer | Promise<Answer> = () => ({ data: 'FB-ABCD', error: null })) {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const db: SuggestionClient = {
    rpc: async (fn: string, args: Record<string, unknown>) => { calls.push({ fn, args }); return answer(); },
  };
  return { db, calls };
}

async function main() {
  // ---- the words (the plan's) ----
  check('the box is called "Help shape Tutorlage", with the plan\'s line for learners and parents and its line for tutors',
    SUGGESTION_COPY.heading === 'Help shape Tutorlage' && SUGGESTION_COPY.introLearner === "We're a growing South African platform. Tell us what would make learning here better."
    && SUGGESTION_COPY.introTutor === 'Help us build better tools for tutors. Report a problem, suggest an improvement, or see what changed recently.');
  check('the warning above the message and the two sentences after a send are the plan\'s',
    SUGGESTION_COPY.privacy === "Please don't include passwords, ID numbers, card details or other people's personal details." && SUGGESTION_COPY.thanks === 'Thank you. We read every message.'
    && SUGGESTION_COPY.failed === "Your message didn't send. Please try again, or write to support@tutorlage.com.");
  check('the seven categories of the operating policies, in order', SUGGESTION_CATEGORIES.map((c) => c.label).join(' | ')
    === 'General feedback | Feature suggestion | Website problem | Tutor experience | Student experience | Accessibility concern | Other');
  check('the limits are 1,000 characters and 5 a day', SUGGESTION_MAX_CHARS === 1000 && SUGGESTIONS_PER_DAY === 5);
  check('no sentence of the box says "free"', !/\bfree\b/i.test(Object.values(SUGGESTION_COPY).join(' ')));

  // ---- the checks run before any call ----
  check('an empty or blank text is refused in plain words', JSON.stringify(checkSuggestion('')) === JSON.stringify({ ok: false, message: SUGGESTION_COPY.empty }) && !checkSuggestion('  \n \t ').ok);
  check('a text is trimmed', JSON.stringify(checkSuggestion('  more tutors  ')) === JSON.stringify({ ok: true, body: 'more tutors' }));
  check('exactly 1,000 characters pass; 1,001 are refused in plain words', checkSuggestion('a'.repeat(1000)).ok && JSON.stringify(checkSuggestion('a'.repeat(1001))) === JSON.stringify({ ok: false, message: SUGGESTION_COPY.tooLong }));
  check('characters are counted as the database counts them: an emoji is one', suggestionLength('a😀b') === 3 && checkSuggestion('😀'.repeat(1000)).ok && !checkSuggestion('😀'.repeat(1001)).ok);
  check('the page address is the path only: a query string or a #part never leaves the browser',
    suggestionRoute('/support?token=abc#x') === '/support' && suggestionRoute('/a#access_token=1') === '/a' && suggestionRoute('https://x.invalid/a') === null && suggestionRoute(null) === null
    && suggestionRoute('/' + 'a'.repeat(300))!.length === 120);

  // ---- the one write ----
  const a = fake();
  const sent = await sendSuggestion(a.db, { body: '  Please add Afrikaans  ', category: 'feature', route: '/support?src=x' });
  check('a send calls send_platform_suggestion with the trimmed text, the category and the path, and nothing about who the person is',
    a.calls.length === 1 && a.calls[0].fn === 'send_platform_suggestion'
    && JSON.stringify(a.calls[0].args) === JSON.stringify({ p_body: 'Please add Afrikaans', p_category: 'feature', p_route: '/support' }));
  check('the reference the database answers with is handed back', 'reference' in sent && sent.reference === 'FB-ABCD');
  const plain = fake();
  await sendSuggestion(plain.db, { body: 'x' });
  check('with no category chosen it is "general", with no page none', plain.calls[0].args.p_category === 'general' && plain.calls[0].args.p_route === null);
  const b = fake();
  const refused = await sendSuggestion(b.db, { body: '   ' });
  check('a blank text never reaches the database', !refused.ok && b.calls.length === 0);
  const c = fake();
  await sendSuggestion(c.db, { body: 'x'.repeat(1001) });
  check('a too-long text never reaches the database', c.calls.length === 0);

  // ---- every answer of the database becomes a plain sentence ----
  const answer = async (err: { code?: string; message?: string }) => (await sendSuggestion(fake(() => ({ data: null, error: err })).db, { body: 'hello' })) as { ok: false; message: string };
  check('the 5-a-day refusal (code 54000) says so in plain words', (await answer({ code: '54000', message: 'You can send up to 5 suggestions a day. Please try again tomorrow.' })).message === SUGGESTION_COPY.limit);
  check('the same refusal is recognised by its words when the code is lost', describeSuggestionError({ message: 'You can send up to 5 suggestions a day. Please try again tomorrow.' }) === SUGGESTION_COPY.limit);
  check('a database without the table or the function says suggestions are not open yet (PGRST205, PGRST202, 42P01, 42883, or the words)',
    ['PGRST205', 'PGRST202', '42P01', '42883'].every((code) => describeSuggestionError({ code }) === SUGGESTION_COPY.notOpen)
    && describeSuggestionError({ message: 'Could not find the function public.send_platform_suggestion(p_body, p_category, p_route) in the schema cache' }) === SUGGESTION_COPY.notOpen);
  check('the database\'s own plain sentences that start "Please" are shown as they are',
    ['Please write your suggestion first.', 'Please keep your suggestion to 1,000 characters or fewer.', 'Please choose a category from the list.'].every((m) => describeSuggestionError({ code: '22023', message: m }) === m)
    && describeSuggestionError({ code: '42501', message: 'Please sign in to send a suggestion.' }) === 'Please sign in to send a suggestion.');
  check('any other refusal shows the general sentence, never raw database words',
    (await answer({ code: '42501', message: 'new row violates row-level security policy for table "platform_suggestions" secret_detail' })).message === SUGGESTION_COPY.failed
    && describeSuggestionError({ code: '22023', message: 'internal detail' }) === SUGGESTION_COPY.failed && describeSuggestionError(null) === SUGGESTION_COPY.failed);
  const thrown = await sendSuggestion({ rpc: () => { throw new Error('Failed to fetch'); } }, { body: 'hello' });
  check('a network failure (a throw) is the general sentence', 'message' in thrown && thrown.message === SUGGESTION_COPY.failed);

  // ---- the box, drawn ----
  const noop = fake().db;
  const draw = (props: Partial<{ audience: 'learner' | 'tutor'; initialText: string; initialStatus: 'writing' | 'sent'; initialError: string | null; initialReference: string | null }> = {}) =>
    render(React.createElement(MemoryRouter, null, React.createElement(PlatformSuggestionBox, { client: noop, ...props }))).replace(/<!-- -->/g, '');
  const empty = draw();
  check('the empty box: heading, seven categories, one text box limited to 1,000, the warning, a counter, and a Send button that waits for a text',
    /<h2[^>]*>Help shape Tutorlage<\/h2>/.test(empty) && (empty.match(/<option /g) ?? []).length === 7 && (empty.match(/<textarea/g) ?? []).length === 1 && /maxlength="1000"/i.test(empty)
    && empty.includes("Please don&#x27;t include passwords, ID numbers, card details or other people&#x27;s personal details.") && />0 \/ 1000</.test(empty) && /<button[^>]*disabled=""[^>]*>Send suggestion<\/button>/.test(empty));
  check('it has a "What\'s new" link to /updates', /<a[^>]*href="\/updates"[^>]*>What&#x27;s new<\/a>/.test(empty));
  check('learners and parents see their line, tutors theirs', empty.includes('Tell us what would make learning here better.') && !empty.includes('better tools for tutors') && draw({ audience: 'tutor' }).includes('Help us build better tools for tutors.'));
  check('a box with a text has a Send button that is ready', /<button(?![^>]*disabled="")[^>]*>Send suggestion<\/button>/.test(draw({ initialText: 'More subjects please' })));
  const thanks = draw({ initialStatus: 'sent', initialReference: 'FB-7KQ2' });
  check('after a send: the thank-you with the reference, no text box, a way to send another',
    /role="status"/.test(thanks) && thanks.includes('Thank you. We read every message.') && /Reference: <span data-suggestion-reference="true"[^>]*>FB-7KQ2<\/span>/.test(thanks) && !/<textarea/.test(thanks) && thanks.includes('Send another suggestion'));
  const withError = draw({ initialText: 'My long idea', initialError: SUGGESTION_COPY.limit });
  check('a refusal shows in an alert and the text stays in the box', /role="alert"/.test(withError) && withError.includes('You can send up to 5 suggestions a day.') && withError.includes('My long idea'));
  const nasty = draw({ initialText: '<script>alert(1)</script><img src=x onerror=alert(2)>' });
  check('what a person types is never rendered as HTML: tags are escaped', !/<script>alert/.test(nasty) && !/<img src=x/.test(nasty) && nasty.includes('&lt;script&gt;alert(1)&lt;/script&gt;'));
  const boxSource = code('src/components/PlatformSuggestionBox.tsx');
  const formSource = code('src/components/SuggestionForm.tsx');
  check('neither the box nor the form uses dangerouslySetInnerHTML or innerHTML', !/dangerouslySetInnerHTML|innerHTML/.test(boxSource + formSource + code('src/lib/platformSuggestions.ts')));
  check('the form keeps the text when a send fails and clears it only on success', /if \('message' in result\) \{\s*setError\(result\.message\);\s*setStatus\('writing'\);\s*\} else \{\s*setText\(''\);/.test(formSource));
  check('a second tap while a send is running is ignored (one send at a time)', /if \(sendingRef\.current\) return;/.test(formSource));
  check('neither file imports the database client itself (so they load under Node); the app binds it in lib/suggestionDb.ts',
    !/supabaseClient/.test(boxSource + formSource) && /supabase as unknown as SuggestionClient/.test(code('src/lib/suggestionDb.ts')));

  // ---- where it sits ----
  const app = code('src/App.tsx');
  const footerAt = app.search(/<Footer\b[^>]*\/>/);
  const boxAt = app.indexOf('<PlatformSuggestionBox');
  check('the page imports the box and draws it just above the footer', /import \{ PlatformSuggestionBox \} from '\.\/components\/PlatformSuggestionBox';/.test(app) && boxAt > 0 && footerAt > boxAt && app.slice(boxAt, footerAt).replace(/\s+/g, ' ').length < 700);
  check('only for a signed-in person, and only on the learn page (the home view) and the Teach page (the teach view; both sides since 9 Nov), not on the wallet, sessions, prices, tiers or about screens, nor (11 Dec 2026) the Teaching page, nor (14 Dec 2026) under the safeguarding form or (15 Dec) the safeguarding course, nor (18 Dec) the teaching-stage page',
    /\{\(view === 'home' \|\| view === 'teach'\) && user && !onTeachingPage && !onSafeguardingPage && !onCoursePage && !onStagePage && \(/.test(app.slice(Math.max(0, boxAt - 600), boxAt + 100)) && /client=\{suggestionDb\} audience=\{role === 'tutor' \? 'tutor' : 'learner'\}/.test(app.slice(boxAt, boxAt + 200)));
  const grid = code('src/components/SuggestionsGrid.tsx');
  check('the old five-card grid is now headed "Ways to learn", and its old "Suggestions" heading is gone', />\s*Ways to learn\s*</.test(grid) && !/<h2[^>]*>\s*Suggestions\s*<\/h2>/.test(grid));
  const specs = ['a11y', 'free-sessions', 'perf', 'sa-time', 'signed-in', 'smoke', 'states', 'wallet'].map((n) => read(`tests/browser/${n}.spec.ts`)).join('\n');
  check('no browser test looks for the old "Suggestions" heading', !/Suggestions/.test(specs));

  // ---- the client and the migrations agree ----
  const grant = /grant insert \(([^)]*)\) on public\.platform_suggestions to authenticated/.exec(MIGRATION);
  check('the plain insert the old app used is still allowed (two columns), so the live site keeps working between the database change and the publish', !!grant && grant[1].split(',').map((s) => s.trim()).sort().join() === 'body,user_id' && !/revoke insert/.test(CATEGORIES_SQL));
  check('the migration\'s limit is the client\'s: 5 in any 24 hours, 1,000 characters', /c_limit constant integer := 5;/.test(CATEGORIES_SQL) && /interval '24 hours'/.test(CATEGORIES_SQL) && /char_length\(body\) between 1 and 1000/.test(MIGRATION));
  const listed = SUGGESTION_CATEGORIES.map((x) => `'${x.value}'`).join(', ');
  check('the categories the browser offers are the categories the database accepts, in both places', CATEGORIES_SQL.split(`(${listed})`).length === 3);
  check('the function and its three arguments are named as the browser calls them', /create or replace function public\.send_platform_suggestion\(p_body text, p_category text default null, p_route text default null\)/.test(CATEGORIES_SQL));
  const sentences = [SUGGESTION_COPY.empty, SUGGESTION_COPY.tooLong, SUGGESTION_COPY.limit, SUGGESTION_COPY.signIn];
  check('the sentences the database raises are word for word the ones the box shows', sentences.every((s) => CATEGORIES_SQL.includes(`'${s}'`)), sentences.filter((s) => !CATEGORIES_SQL.includes(`'${s}'`)).join(' | '));
  check('the send never asks for a row back and never touches the table itself (a person cannot read it)', !/(?:db|client|supabase)\.from\(|\.select\(/.test(code('src/lib/platformSuggestions.ts') + formSource));

  // ---- new text ----
  const newText = [boxSource, formSource, code('src/lib/platformSuggestions.ts'), grid].join('\n');
  check('nothing new offers "free" lessons or sessions', !/\bfree\b/i.test(newText));

  console.log(failed === 0 ? '\nall checks passed' : `\n${failed} FAILED`);
  process.exit(failed === 0 ? 0 : 1);
}
main();
