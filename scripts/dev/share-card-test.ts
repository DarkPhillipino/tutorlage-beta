// Checks on the share card (redesign of 7 Dec 2026; before it 24 Nov 2026, JOBS CARD, WEEKLY and FACE; PM lines 69, 70 and 153): the grouping by grade range
// with a real tutor's seven subjects, the icons, the line under the name, the caption, the layout (nothing but the page address below the line WhatsApp covers,
// no subject or name cut off, with 1, 2, 4 and 8 grade ranges and long names), no QR code, the photo staying on the phone, the words that must never appear, and
// that the card code is loaded only from the lazy component (so only the Teach screen pays for it). The real drawing is checked in tests/browser/share-card.spec.ts.
// Run: npx tsx scripts/dev/share-card-test.ts
import fs from 'node:fs';
import {
  CARD_WORDS, ENGLISH_BOTH, PHOTO_ADVICE, SAFE_BOTTOM, SHARE_CARD_COPY, cardAddress, gradeSpan, groupByGradeRange, launchCaption, layoutShareCard, layoutWeeklyCard,
  nameForCard, parseWeeklyPost, subjectIcon, tutorLine, weeklyCaption, type TextMeasure,
} from '../../src/lib/shareCard';
import { CARD_CASES } from './share-card-cases';

let failures = 0;
const check = (name: string, ok: boolean, detail = '') => {
  if (!ok) failures += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${detail ? ` - ${detail}` : ''}`);
};
const root = new URL('../../', import.meta.url);
const read = (p: string) => fs.readFileSync(new URL(p, root), 'utf8');
const sub = (subject: string, minGrade: string, maxGrade: string) => ({ subject, minGrade, maxGrade });

const { odi, amira } = CARD_CASES.subjects;
const three = [sub('Mathematics', 'Grade 8', 'Grade 12'), sub('Physical Sciences', 'Grade 8', 'Grade 12'), sub('Accounting', 'Grade 10', 'Grade 12')];

// ---- the grouping by grade range ----
const flat = (g: ReturnType<typeof groupByGradeRange>) => g.map((x) => `${x.range}: ${x.subjects.join(', ')}`).join(' | ');
const oddGroups = flat(groupByGradeRange(odi));
check(
  "a seven-subject tutor: widest range first, both English subjects written once",
  oddGroups === `Grades 4–12: ${ENGLISH_BOTH} | Grades 4–9: Natural Sciences and Technology, Social Sciences | Grades 4–8: Mathematics | Grades 10–12: Geography, Life Sciences`,
  oddGroups,
);
check('all seven subjects are there (nothing cut off, none invented)', groupByGradeRange(odi).flatMap((g) => g.subjects).length === 6);
check('one box per grade range', flat(groupByGradeRange(amira)) === 'Grades 1–12: English Home Language | Grades 8–12: Geography', flat(groupByGradeRange(amira)));
check('subjects sharing a range go together', flat(groupByGradeRange(three)) === 'Grades 8–12: Mathematics, Physical Sciences | Grades 10–12: Accounting', flat(groupByGradeRange(three)));
const low = flat(groupByGradeRange([sub('Mathematics', 'Grade 5', 'Grade 5'), sub('Life Skills', 'Grade R', 'Grade 3')]));
check('one grade is "Grade 5"; Grade R sorts as the lowest', low === 'Grades R–3: Life Skills | Grade 5: Mathematics', low);
check('an end that is not a school grade is written in words', gradeSpan('Grade 12', 'Adult / Professional Development') === 'Grade 12 to Adult / Professional Development');
check('English is joined only when both share a range', flat(groupByGradeRange([sub('English Home Language', 'Grade 4', 'Grade 12'), sub('English First Additional Language', 'Grade 8', 'Grade 12')])) === 'Grades 4–12: English Home Language | Grades 8–12: English First Additional Language');
check('no subjects makes no boxes (the card is not offered)', groupByGradeRange([]).length === 0);

check('the line under the name runs from the lowest to the highest grade', tutorLine(odi) === 'Online Tutor | Grades 4–12' && tutorLine([sub('Mathematics', 'Grade 9', 'Grade 9')]) === 'Online Tutor | Grade 9', tutorLine(odi));
check('with an end that is not a school grade the line is plain', tutorLine([sub('Statistics', 'Grade 12', 'Adult / Professional Development')]) === 'Online Tutor');

const icons = ['English Home Language', 'isiZulu First Additional Language', 'Natural Sciences and Technology', 'Physical Sciences', 'Life Sciences', 'Mathematics', 'Mathematical Literacy', 'Geography', 'History', 'Social Sciences', 'Accounting', 'Economic and Management Sciences'].map(subjectIcon).join(' ');
check('icons: languages and the rest a book, sciences a flask, mathematics a calculator, geography, history and social sciences a globe', icons === 'book book flask flask flask calculator calculator globe globe globe book book', icons);

// ---- the caption ----
check('first name gets capitals', nameForCard('odirile') === 'Odirile' && nameForCard('mary-ann') === 'Mary-Ann' && nameForCard('  amira ') === 'Amira');
const link = 'https://tutorlage.com/t/AMIRA';
const cap = launchCaption('amira', amira, link);
check(
  "the caption is the ordered words, one line per grade range, the link on its own line",
  cap === `Looking for extra academic support?\nI'm Amira, an online tutor on Tutorlage.\n\nI tutor:\n- English Home Language, Grades 1-12\n- Geography, Grades 8-12\n\nView my profile and book a lesson:\n${link}\n\nKnow a parent or learner who could benefit? Please reshare this post.`,
  cap,
);
check('the address on the picture has no https', cardAddress('ODI') === 'tutorlage.com/t/ODI', cardAddress('ODI'));
check("the picture's words", CARD_WORDS.question === 'Looking for extra academic support?' && CARD_WORDS.button('Amira') === 'View Amira’s profile and book' && CARD_WORDS.pill === 'SUBJECTS & GRADES' && CARD_WORDS.slogan === 'Learning without limits' && CARD_WORDS.meet === 'MEET' && CARD_WORDS.brand === 'TUTORLAGE');

// ---- the layout, with a stand-in for the phone's text widths (a bold system font runs about 0.6 of the size per letter) ----
const measure: TextMeasure = (text, size, weight) => text.length * size * (weight >= 600 ? 0.6 : 0.54);
const squash = (t: string) => t.replace(/[\s•]+/g, '');
for (const c of CARD_CASES.launch) {
  const l = layoutShareCard(measure, { firstName: c.firstName, subjects: c.subjects });
  const groups = groupByGradeRange(c.subjects);
  const bottom = l.button.y + l.button.h;
  check(`${c.id}: everything but the address ends above ${SAFE_BOTTOM}`, bottom < SAFE_BOTTOM && l.boxesBottom < l.questionTop && l.face.top + l.face.d < l.name.top, `button ${bottom}, boxes ${l.boxesBottom}`);
  check(`${c.id}: one box per grade range, none past the edge, none over another`,
    l.boxes.length === groups.length
      && l.boxes.every((b) => b.x >= 0 && b.x + b.w <= 1080 && b.lines.every((t) => measure(t, b.size, 700) <= b.textW))
      && l.boxes.every((a, i) => l.boxes.every((b, j) => i >= j || a.x + a.w <= b.x || b.x + b.w <= a.x || a.y + a.h <= b.y || b.y + b.h <= a.y)));
  check(`${c.id}: no subject cut off`, groups.every((g, i) => squash(l.boxes[i].lines.join(' ')) === squash(g.subjects.join(' '))));
  check(`${c.id}: no name cut off`, l.name.lines.map((x) => x.name).join('') === nameForCard(c.firstName).toLocaleUpperCase('en-ZA') && squash(l.buttonLines.join(' ')) === squash(CARD_WORDS.button(nameForCard(c.firstName))));
}
const counts = CARD_CASES.launch.map((c) => groupByGradeRange(c.subjects).length);
check('the cases cover 1, 2, 4 and 8 grade ranges', [1, 2, 4, 8].every((n) => counts.includes(n)), counts.join(','));
for (const lessons of [0, 1, 12]) {
  const l = layoutWeeklyCard(measure, { firstName: CARD_CASES.longName, post: { week: 3, lessons } });
  check(`weekly card, ${lessons} lessons, long name: ends above the question`, l.rowsBottom < l.questionTop && l.button.y + l.button.h < SAFE_BOTTOM && l.face.top + l.face.d < l.rowsTop && l.rows[0].lines.join('') === CARD_CASES.longName);
}

const lib = read('src/lib/shareCard.ts');
const comp = read('src/components/ShareCard.tsx');
const libCode = lib.replace(/\/\/.*$/gm, '');
check('no QR code; the page address is drawn on both cards', !/qrcode|drawQr|Scan to see/i.test(libCode + comp) && (libCode.match(/drawCta\(ctx, layout, cardAddress\(input\.code\)\)/g) ?? []).length === 2);
check('the QR library is gone from the project', !/qrcode-generator/.test(read('package.json')));
check('no gendered word on the card, its captions or its screen text', !/\b(she|her|hers|he|him|his)\b/i.test([...Object.values(SHARE_CARD_COPY), cap, CARD_WORDS.question, CARD_WORDS.button('Sam'), ...(libCode.match(/'[^'\n]*'|`[^`\n]*`/g) ?? [])].join('\n')));

// ---- the photo stays on the phone ----
check('the photo code uploads and stores nothing', !/fetch\(|XMLHttpRequest|sendBeacon|\.upload\(|supabase|localStorage|sessionStorage|indexedDB|FileReader/.test(libCode + comp.replace(/\/\/.*$/gm, '')));
check('the photo advice is the CEO wording, under the picker', PHOTO_ADVICE === 'A photo of just you, shoulders up, in daylight, with a warm smile. No school or campus badges, no logos, no other people, no writing in the picture.' && /COPY\.photoAdvice/.test(comp));
check('the WhatsApp status privacy line is on the Teach screen near the button', SHARE_CARD_COPY.privacyLine === 'Before you post, check in WhatsApp status privacy that people can reshare your status.' && /COPY\.privacyLine/.test(comp));
check('the button says Share my profile', SHARE_CARD_COPY.share === 'Share my profile');
check('the picture is drawn again at the tap (so it carries the photo as it is now)', /await draw\(canvasRef\.current\)/.test(comp));

const files = [lib, comp].join('\n') + Object.values(SHARE_CARD_COPY).join('\n');
const banned = /\b(free|instant|instantly|wallet|vetted|certified|background[- ]check(ed)?)\b/i;
check('no banned word on the card or its text', !banned.test(files + cap), (files + cap).match(banned)?.[0] ?? '');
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

// ---- the weekly post (same design and rules) ----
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
