// Checks on the weekly post card (design of 7 Dec 2026; JOBS CARD, WEEKLY and FACE; PM lines 69, 70 and 153): the words and the address on the picture, the layout
// (nothing but the page address below the line WhatsApp covers, a long name never cut off), no QR code, the photo staying on the phone, the words that must never
// appear, the captions, and that the card code is loaded only from the lazy component. The card that introduced the tutor was removed on 14 Dec 2026 (PM line 190)
// and its checks with it. The real drawing is checked in tests/browser/share-card.spec.ts.
// Run: npx tsx scripts/dev/share-card-test.ts
import fs from 'node:fs';
import {
  CARD_WORDS, PHOTO_ADVICE, SAFE_BOTTOM, SHARE_CARD_COPY, cardAddress, layoutWeeklyCard, nameForCard, parseWeeklyPost, weeklyCaption, type TextMeasure,
} from '../../src/lib/shareCard';
import { CARD_CASES } from './share-card-cases';

let failures = 0;
const check = (name: string, ok: boolean, detail = '') => {
  if (!ok) failures += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${detail ? ` - ${detail}` : ''}`);
};
const root = new URL('../../', import.meta.url);
const read = (p: string) => fs.readFileSync(new URL(p, root), 'utf8');

// ---- the words ----
check('first name gets capitals', nameForCard('odirile') === 'Odirile' && nameForCard('mary-ann') === 'Mary-Ann' && nameForCard('  amira ') === 'Amira');
const link = 'https://tutorlage.com/t/AMIRA';
check('the address on the picture has no https', cardAddress('ODI') === 'tutorlage.com/t/ODI', cardAddress('ODI'));
check("the picture's words", CARD_WORDS.question === 'Looking for extra academic support?' && CARD_WORDS.button('Amira') === 'View Amira’s profile and book' && CARD_WORDS.slogan === 'Learning without limits' && CARD_WORDS.brand === 'TUTORLAGE');

// ---- the layout, with a stand-in for the phone's text widths (a bold system font runs about 0.6 of the size per letter) ----
const measure: TextMeasure = (text, size, weight) => text.length * size * (weight >= 600 ? 0.6 : 0.54);
for (const lessons of [0, 1, 12]) {
  const l = layoutWeeklyCard(measure, { firstName: CARD_CASES.longName, post: { week: 3, lessons } });
  check(`weekly card, ${lessons} lessons, long name: ends above the question`, l.rowsBottom < l.questionTop && l.button.y + l.button.h < SAFE_BOTTOM && l.face.top + l.face.d < l.rowsTop && l.rows[0].lines.join('') === CARD_CASES.longName);
}

const lib = read('src/lib/shareCard.ts');
const comp = read('src/components/ShareCard.tsx');
const libCode = lib.replace(/\/\/.*$/gm, '');
check('no QR code; the page address is drawn on the card', !/qrcode|drawQr|Scan to see/i.test(libCode + comp) && (libCode.match(/drawCta\(ctx, layout, cardAddress\(input\.code\)\)/g) ?? []).length === 1);
check('the QR library is gone from the project', !/qrcode-generator/.test(read('package.json')));
check('no gendered word on the card, its captions or its screen text', !/\b(she|her|hers|he|him|his)\b/i.test([...Object.values(SHARE_CARD_COPY), weeklyCaption({ week: 1, lessons: 3 }, link), weeklyCaption({ week: 1, lessons: 0 }, link), CARD_WORDS.question, CARD_WORDS.button('Sam'), ...(libCode.match(/'[^'\n]*'|`[^`\n]*`/g) ?? [])].join('\n')));

// ---- the photo stays on the phone ----
check('the photo code uploads and stores nothing', !/fetch\(|XMLHttpRequest|sendBeacon|\.upload\(|supabase|localStorage|sessionStorage|indexedDB|FileReader/.test(libCode + comp.replace(/\/\/.*$/gm, '')));
check('the photo advice is the CEO wording, under the picker', PHOTO_ADVICE === 'A photo of just you, shoulders up, in daylight, with a warm smile. No school or campus badges, no logos, no other people, no writing in the picture.' && /COPY\.photoAdvice/.test(comp));
check('the WhatsApp status privacy line is on the Teach screen near the button', SHARE_CARD_COPY.privacyLine === 'Before you post, check in WhatsApp status privacy that people can reshare your status.' && /COPY\.privacyLine/.test(comp));
check('the button says Share my profile', SHARE_CARD_COPY.share === 'Share my profile');
check('the picture is drawn again at the tap (so it carries the photo as it is now)', /await draw\(canvasRef\.current\)/.test(comp));

const files = [lib, comp].join('\n') + Object.values(SHARE_CARD_COPY).join('\n');
const banned = /\b(free|instant|instantly|wallet|vetted|certified|background[- ]check(ed)?)\b/i;
check('no banned word on the card or its text', !banned.test(files), files.match(banned)?.[0] ?? '');
check('no price, earnings or surname on the card', !/\b(price|earn|income|surname|R\d)/i.test(libCode), '');
check('no campus on the card', !/campus/i.test(libCode.replace(PHOTO_ADVICE, '')));

const importers = ['src', 'admin/src'].flatMap((d) => {
  const out: string[] = [];
  const walk = (dir: string) => {
    let entries: fs.Dirent[] = [];
    try { entries = fs.readdirSync(new URL(`${dir}/`, root), { withFileTypes: true }); } catch { return; }
    for (const e of entries) {
      if (e.isDirectory()) walk(`${dir}/${e.name}`);
      else if (/\.(ts|tsx)$/.test(e.name) && /from '[^']*\/(shareCard|ShareCard)'|import\('[^']*\/(shareCard|ShareCard)'\)/.test(read(`${dir}/${e.name}`))) out.push(`${dir}/${e.name}`);
    }
  };
  walk(d);
  return out;
});
// src/lib/tutorPhoto.ts may take the photo advice (one sentence) from the card's file, and nothing else of it
const adviceOnly = (read('src/lib/tutorPhoto.ts').match(/^import [^\n]*'\.\/shareCard';/gm) ?? []).join() === "import { PHOTO_ADVICE } from './shareCard';";
check('the card code is reached only through the lazy import', adviceOnly && importers.sort().join(',') === 'src/components/PublicPageCard.tsx,src/components/ShareCard.tsx,src/lib/tutorPhoto.ts', importers.join(','));

// ---- the weekly captions ----
const w3 = weeklyCaption({ week: 2, lessons: 3 }, link);
const w1 = weeklyCaption({ week: 1, lessons: 1 }, link);
const w0 = weeklyCaption({ week: 4, lessons: 0 }, link);
check('weekly caption with lessons is the CEO wording, link on its own line', w3 === `Week 2: I taught 3 lessons. Thank you to the families who trusted me. Know a parent looking for a tutor? Please reshare this post.\n${link}`, w3);
check('one lesson reads "1 lesson"', w1.startsWith('Week 1: I taught 1 lesson.'), w1);
check('zero lessons switches to the thank-you caption, no week and no number', w0 === `Thank you to everyone who has supported me so far. I'm still looking for my first families. Please help me reach them by resharing this post, it would be greatly appreciated.\n${link}` && !/Week|taught/.test(w0), w0);
check('the numbers are read as whole counts only', parseWeeklyPost({ week: 3, lessons: 2 })?.lessons === 2 && parseWeeklyPost({ week: 0, lessons: 2 }) === null && parseWeeklyPost({ week: 1, lessons: -1 }) === null && parseWeeklyPost({ week: 1, lessons: 'x' }) === null && parseWeeklyPost(null) === null);
check('no banned word, price or earnings in the weekly captions', !banned.test(w3 + w1 + w0) && !/\b(price|earn|income|R\d)/i.test(w3 + w1 + w0));
check('the Monday notice and the page-live notice open the Teach screen', /'weekly_post_ready'/.test(read('src/lib/notificationTarget.ts')) && /'public_page_live'/.test(read('src/lib/notificationTarget.ts')));

process.exitCode = failures === 0 ? 0 : 1;
