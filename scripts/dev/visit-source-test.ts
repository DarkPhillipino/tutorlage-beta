// Where people come from (PM line 118): the rules that run in the browser. No network, no browser.
import { readFileSync } from 'node:fs';
import {
  type SourceStore, dueToday, firstSourceOf, hasSavedSignIn, isNewAccount, keepFirstSource, pageGroupOf, referrerKind, todayInSouthAfrica, visitBody,
} from '../../src/lib/visitSource';

let failed = 0;
const check = (name: string, ok: boolean, got: unknown = '') => { console.log(ok ? `ok   ${name}` : `FAIL ${name} ${JSON.stringify(got)}`); if (!ok) failed++; };
const memory = (): SourceStore => { const m = new Map<string, string>(); return { getItem: (k) => m.get(k) ?? null, setItem: (k, v) => void m.set(k, v) }; };
const kind = (r: string) => referrerKind(r, 'tutorlage.com');

check('Google search from any country, and the Android search app', ['https://www.google.com/', 'https://www.google.co.za/', 'https://google.de/search?q=x', 'android-app://com.google.android.googlequicksearchbox/'].every((r) => kind(r) === 'google'));
check('Google sign-in, mail and other Google services are not a search', kind('https://accounts.google.com/o/oauth2') === 'direct' && kind('https://mail.google.com/') === 'site' && kind('https://docs.google.com/') === 'site' && kind('https://google.com.evil.example/') === 'site');
check('other search engines', ['https://www.bing.com/search?q=a', 'https://duckduckgo.com/', 'https://search.yahoo.com/', 'https://www.ecosia.org/'].every((r) => kind(r) === 'search'));
check('WhatsApp, by web link or Android app', ['https://l.wl.co/l?u=x', 'https://web.whatsapp.com/', 'https://wa.me/2782', 'android-app://com.whatsapp/'].every((r) => kind(r) === 'whatsapp'));
check('Facebook and Instagram', ['https://l.facebook.com/l.php', 'https://m.facebook.com/', 'https://l.instagram.com/', 'android-app://com.instagram.android/'].every((r) => kind(r) === 'social'));
check('another website; a look-alike is not WhatsApp', kind('https://news.example.org/a') === 'site' && kind('https://notwhatsapp.com.example/') === 'site');
check('nothing, our own pages, the sign-in and bank pages, and nonsense are "direct or unknown"', ['', 'https://tutorlage.com/about', 'https://www.tutorlage.com/', 'https://abc.supabase.co/auth/v1/callback', 'https://checkout.paystack.com/x', 'not an address'].every((r) => kind(r) === 'direct'));
const faculty = firstSourceOf('?src=F1', '/teach', 'https://www.google.com/', 'tutorlage.com');
check('the tag in the link comes first (the faculty message), in lower case', faculty.source === 'tag' && faculty.tag === 'f1' && faculty.page === 'teach', faculty);
check('else a tutor code, from ?code= or the tutor page address', firstSourceOf('?code=Odi', '/', '', 'x').tag === 'odi' && firstSourceOf('', '/t/AMIRA/book', 'https://wa.me/', 'x').source === 'tutor' && firstSourceOf('', '/t/AMIRA', '', 'x').tag === 'amira');
check('a tag that is not a plain word is ignored; no address or search words are ever kept', JSON.stringify(firstSourceOf('?src=https%3A%2F%2Fa.b&q=private', '/', 'https://www.google.com/search?q=private', 'tutorlage.com')) === '{"source":"google","tag":null,"page":"home"}');
check('page kinds; payment, room and account pages are not counted', ['/', '/teach', '/t/X', '/t/X/signup', '/signup/tutor', '/signin/student', '/about', '/privacy', '/nope'].map(pageGroupOf).join() === 'home,teach,tutor,signup,signup,signin,about,legal,other' && ['/room/abc', '/payment/callback', '/wallet/topup-return', '/auth/callback', '/reset-password', '/tutor-documents'].every((p) => pageGroupOf(p) === null));
const s = memory();
keepFirstSource(s, faculty);
check('the FIRST source stays', keepFirstSource(s, { source: 'google', tag: null, page: 'home' }).tag === 'f1');
check('once per event per day', dueToday(s, 'visit', '2026-12-01') && !dueToday(s, 'visit', '2026-12-01') && dueToday(s, 'signup_open', '2026-12-01') && dueToday(s, 'visit', '2026-12-02'));
check('the day is the South African day', todayInSouthAfrica(new Date('2026-11-30T22:30:00Z')) === '2026-12-01');
check('only an account made in the last 14 days is given a source', isNewAccount('2026-11-20T00:00:00Z', Date.parse('2026-11-29T00:00:00Z')) && !isNewAccount('2026-11-01T00:00:00Z', Date.parse('2026-11-29T00:00:00Z')) && !isNewAccount(undefined) && !isNewAccount('not a date'));
check('a browser with a saved sign-in is not a new visitor', hasSavedSignIn(['x', 'sb-abc-auth-token']) && !hasSavedSignIn(['tutorlage.source']));
check('what is sent holds exactly the number, the event and the three words', Object.keys(visitBody('n', 'visit', faculty)).join() === 'p_visitor,p_event,p_source,p_tag,p_page');
const counter = readFileSync('src/lib/visitCounter.ts', 'utf8');
check('counting sets no cookie and respects ?nocount=1 and robots', !/document\.cookie/.test(counter) && /countingSwitchedOff/.test(counter) && /looksLikeBot/.test(counter));
const main = readFileSync('src/main.tsx', 'utf8');
check('the source is remembered before the app starts, and the tracker runs in it', main.indexOf('rememberFirstSource();') > 0 && main.indexOf('rememberFirstSource();') < main.indexOf('createRoot(document') && /<SourceTracker \/>/.test(main));
check('both sign-up forms send the browser number', ['src/pages/CreateAccount.tsx', 'src/pages/TutorSignUp.tsx'].every((f) => /\.\.\.sourceSignupMetadata\(\),/.test(readFileSync(f, 'utf8'))));
if (failed) { console.log(`${failed} FAILED`); process.exit(1); }
console.log('ALL PASS');
