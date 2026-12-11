// Checks on the tutor advertisement V2 (CEO's brief of 11 Dec 2026): the grade wording, the grouping of subjects with the same grades, the language merge, the level
// panel taken from the public page's level card without the price, the line under the name, the words, the caption, the file name, the layout for the CEO's six
// kinds of tutor (everything a viewer must read inside WhatsApp's safe area, nothing over anything else, no type below the minimum, no subject or name cut off,
// an honest "+ N more" line), the sRGB PNG step, the cache key, and that nothing private or gendered can reach the picture. The real drawing is checked in
// tests/browser/tutor-advert.spec.ts. Run: npx tsx scripts/dev/tutor-advert-test.ts
import fs from 'node:fs';
import {
  ADVERT_COPY, ADVERT_H, ADVERT_W, MIN_TYPE, SAFE, TEMPLATE_VERSION, academicDescription, advertCacheInput, advertCaption, advertClassification, advertData, advertFileName,
  checkAdvertLayout, formatGradeRanges, groupCompatibleSubjects, layoutAdvert, pngAsSrgb, possessive, type FontSpec, type Measure,
} from '../../src/lib/tutorAdvert';
import { ADVERT_CASES } from './tutor-advert-cases';

let failures = 0;
const check = (name: string, ok: boolean, detail = '') => {
  if (!ok) failures += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${detail ? ` - ${detail}` : ''}`);
};
const root = new URL('../../', import.meta.url);
const read = (p: string) => fs.readFileSync(new URL(p, root), 'utf8');
const sub = (subject: string, minGrade: string, maxGrade: string) => ({ subject, minGrade, maxGrade });
const g = (n: number | string) => `Grade ${n}`;

// ---- grades ----
check('one grade', formatGradeRanges([12]) === 'Grade 12', formatGradeRanges([12]));
check('a run', formatGradeRanges([4, 5, 6, 7, 8]) === 'Grades 4–8');
check('separate grades', formatGradeRanges([4, 6, 8]) === 'Grades 4, 6 & 8', formatGradeRanges([4, 6, 8]));
check('two runs', formatGradeRanges([4, 5, 6, 10, 11, 12]) === 'Grades 4–6 & 10–12', formatGradeRanges([4, 5, 6, 10, 11, 12]));
check('Grade R first', formatGradeRanges([0, 1, 2, 3]) === 'Grades R–3' && formatGradeRanges([0]) === 'Grade R');
check('the same grade twice is said once', formatGradeRanges([9, 9, 10]) === 'Grades 9–10');

// ---- the line under the name ----
check('grades without a gap: the page’s own words', academicDescription(ADVERT_CASES.odirile.subjects) === 'Tutor for Grades 4 to 12', academicDescription(ADVERT_CASES.odirile.subjects));
const gap = [sub('Mathematics', g(4), g(6)), sub('Physical Sciences', g(10), g(12))];
check('grades with a gap: never a span that claims grades not taught', academicDescription(gap) === 'Tutor for Grades 4–6 & 10–12', academicDescription(gap));
check('an end that is not a school grade: the page’s plain line', academicDescription(ADVERT_CASES.noClassification.subjects) === 'Tutor on Tutorlage');

// ---- grouping ----
const flat = (subjects: Parameters<typeof groupCompatibleSubjects>[0]) => groupCompatibleSubjects(subjects).map((x) => `${x.gradeLabel}: ${x.title}`).join(' | ');
const odiGroups = flat(ADVERT_CASES.odirile.subjects);
check(
  "Odirile's seven subjects: four cards, widest first, both English subjects written once",
  odiGroups === 'Grades 4–12: English (Home Language & First Additional Language) | Grades 4–9: Natural Sciences and Technology · Social Sciences | Grades 4–8: Mathematics | Grades 10–12: Geography · Life Sciences',
  odiGroups,
);
check('the merged English card counts as two real subjects', groupCompatibleSubjects(ADVERT_CASES.odirile.subjects).reduce((n, x) => n + x.subjectCount, 0) === 7);
check('English is joined only when both have the same grades', flat([sub('English Home Language', g(4), g(12)), sub('English First Additional Language', g(8), g(12))]) === 'Grades 4–12: English Home Language | Grades 8–12: English First Additional Language');
check('the merge works for any language', flat([sub('isiZulu First Additional Language', g(4), g(9)), sub('isiZulu Home Language', g(4), g(9))]) === 'Grades 4–9: isiZulu (Home Language & First Additional Language)');
check('different languages are never merged', flat([sub('English Home Language', g(4), g(9)), sub('Afrikaans First Additional Language', g(4), g(9))]) === 'Grades 4–9: Afrikaans First Additional Language · English Home Language');
check('a subject listed twice shows once', flat([sub('Mathematics', g(4), g(9)), sub('Mathematics ', g(4), g(9))]) === 'Grades 4–9: Mathematics');
check('an end that is not a school grade keeps its own card, in words', flat([sub('Statistics', g(12), 'Adult / Professional Development')]) === 'Grade 12 to Adult / Professional Development: Statistics');
check('no subjects, no cards', groupCompatibleSubjects([]).length === 0);
check('the order does not depend on the order the page gives', flat([...ADVERT_CASES.odirile.subjects].reverse()) === odiGroups);

// ---- level panel, words, caption ----
const c = advertClassification(ADVERT_CASES.odirile);
check("Odirile's panel: Established, Credential on record, Level 2C, tick", c?.label === 'Established' && c.credential === 'Credential on record' && c.level === 'Level 2C' && c.tick, JSON.stringify(c));
const rec = advertClassification(ADVERT_CASES.oneSubject);
check('a level on her own record: tick, no credential line', rec?.tick === true && rec.credential === null && rec.level === 'Level 1A');
check('no level name: no panel', advertClassification(ADVERT_CASES.noClassification) === null);
check('no basis: no tick', advertClassification({ ...ADVERT_CASES.odirile, basis: null })?.tick === false);
check('the possessive', possessive('Odirile') === 'Odirile’s' && possessive('Thomas') === 'Thomas’' && ADVERT_COPY.enquiry('Odirile') === 'View Odirile’s profile and enquire.');
const odi = advertData(ADVERT_CASES.odirile);
check('the address on the picture: no https, the code exactly as it is', odi.displayUrl === 'tutorlage.com/t/ODI' && advertData(ADVERT_CASES.sixGroups).displayUrl === 'tutorlage.com/t/Thandi7' && advertData(ADVERT_CASES.sixGroups).url === 'https://tutorlage.com/t/Thandi7');
check('heading: grades when every card is school grades, levels otherwise', odi.heading === 'SUBJECTS & GRADES' && advertData(ADVERT_CASES.noClassification).heading === 'SUBJECTS & LEVELS');
check('the name gets its capital', advertData(ADVERT_CASES.oneSubject).displayName === 'Lerato' && advertData(ADVERT_CASES.noClassification).displayName === 'Keabetswe');
const cap = advertCaption(odi);
check(
  'the caption: the launch caption, one line per card, the full address on its own line',
  cap === "Looking for extra academic support?\nI'm Odirile, an online tutor on Tutorlage.\n\nI tutor:\n- English (Home Language & First Additional Language), Grades 4-12\n- Natural Sciences and Technology, Social Sciences, Grades 4-9\n- Mathematics, Grades 4-8\n- Geography, Life Sciences, Grades 10-12\n\nView my profile and book a lesson:\nhttps://tutorlage.com/t/ODI\n\nKnow a parent or learner who could benefit? Please reshare this post.",
  cap,
);
check('file name', advertFileName('Odirile') === 'tutorlage-odirile-advertisement.png' && advertFileName('Nontsikelelo-Oluwaseun') === 'tutorlage-nontsikelelo-oluwaseun-advertisement.png' && advertFileName('Zoë') === 'tutorlage-zoe-advertisement.png');

// ---- nothing private reaches the picture ----
const shown = JSON.stringify(Object.values(ADVERT_CASES).map(advertData));
check('no price, currency, hours or credential wording in what the picture shows', !/\b280\b|ZAR|"price"|"currency"|Monday|enrolment|B\.Ed/.test(shown));
const lib = read('src/lib/tutorAdvert.ts') + read('src/lib/tutorAdvertDraw.ts');
const libCode = lib.replace(/\/\/.*$/gm, '');
const strings = (libCode.match(/'[^'\n]*'|`[^`\n]*`/g) ?? []).join('\n') + Object.values(ADVERT_COPY).map((v) => (typeof v === 'function' ? v(1 as never) : v)).join('\n') + cap;
check('no gendered word in the picture’s words or caption', !/\b(she|her|hers|he|him|his)\b/i.test(strings), strings.match(/\b(she|her|hers|he|him|his)\b/i)?.[0] ?? '');
check('no banned word', !/\b(free|instant|instantly|wallet|vetted|certified|guaranteed|best)\b/i.test(strings), strings.match(/\b(free|instant|instantly|wallet|vetted|certified|guaranteed|best)\b/i)?.[0] ?? '');
check('no price, earnings, QR code, button or chevron in the advertisement code', !/\.price\b|\bearn|income|qrcode|drawQr|chevron|ChevronRight|surname|campus/i.test(libCode));
check('the drawing never posts anywhere', !/sendBeacon|XMLHttpRequest|\.upload\(|supabase|localStorage|sessionStorage/.test(libCode) && !/fetch\((?!url)/.test(libCode));

// ---- the layout, with a stand-in for the phone's text widths ----
const measure: Measure = (text: string, f: FontSpec) => text.length * f.size * (f.family === 'serif' ? 0.5 : f.weight >= 600 ? 0.58 : 0.52) + (f.spacing ?? 0) * text.length;
const squash = (t: string) => t.replace(/\s+/g, '');
for (const [id, page] of Object.entries(ADVERT_CASES)) {
  const data = advertData(page);
  let l: ReturnType<typeof layoutAdvert>;
  try {
    l = layoutAdvert(measure, data);
  } catch (e) {
    check(`${id}: a layout fits`, false, String(e));
    continue;
  }
  check(`${id}: no problem found by the checker (${l.preset}, ${l.steps.length} adjustments, ${l.shown}/${data.groups.length} cards)`, checkAdvertLayout(measure, l).length === 0, checkAdvertLayout(measure, l).join('; '));
  const texts = [l.name, l.description, l.heading, l.headline, ...(l.enquiry ? [l.enquiry] : []), ...l.rows.flatMap((r) => [r.name, r.grade])];
  check(`${id}: no type below the minimum`, l.name.font.size >= MIN_TYPE.name && l.description.font.size >= MIN_TYPE.description && l.rows.every((r) => r.name.font.size >= MIN_TYPE.subject && r.grade.font.size >= MIN_TYPE.grade) && l.url.font.size >= MIN_TYPE.url && (!l.enquiry || l.enquiry.font.size >= MIN_TYPE.enquiry));
  check(`${id}: every line within the safe area`, texts.every((t) => t.lines.every((line, i) => {
    const w = measure(line, t.font);
    const x0 = t.align === 'center' ? t.x - w / 2 : t.x;
    return x0 >= SAFE.left && x0 + w <= SAFE.right && t.top + i * t.lh >= SAFE.top && t.top + (i + 1) * t.lh <= SAFE.bottom;
  })));
  check(`${id}: the name is whole`, squash(l.name.lines.join('')) === squash(data.displayName));
  check(`${id}: no subject cut off, none invented`, l.rows.every((r, i) => squash(r.name.lines.join(' ')) === squash(data.groups[i].title)) && l.rows.every((r, i) => squash(r.grade.lines.join(' ')) === squash(data.groups[i].gradeLabel)));
  const hidden = data.groups.slice(l.shown).reduce((n, x) => n + x.subjectCount, 0);
  check(`${id}: the "+ N more" line counts the real subjects left out`, hidden === 0 ? l.overflow === null : l.overflow?.lines.join(' ') === ADVERT_COPY.more(hidden), `${hidden} hidden`);
  check(`${id}: the page address is on one line, the bottom of its pill at most ${SAFE.bottom}`, l.url.text === data.displayUrl && l.url.y + l.url.h <= SAFE.bottom && measure(l.url.text, l.url.font) <= l.url.w - 2 * l.url.border);
  check(`${id}: the banner, cream and footer follow each other`, l.heroBottom < l.footerCurve.top && l.footerCurve.top + l.footerCurve.h <= l.headline.top && l.headline.top + l.headline.lines.length * l.headline.lh <= l.url.y);
  console.log(`      ${id}: ${l.preset} +${l.steps.length}, banner ends ${l.heroBottom}, footer curve starts ${l.footerCurve.top}, cards ${l.rows.map((r) => r.card.h).join('/')}, name ${l.name.font.size}px ${l.name.lines.length} line(s)${l.stacked ? ' stacked' : ''}`);
}
const twenty = layoutAdvert(measure, advertData(ADVERT_CASES.twentySubjects));
check('twenty subjects: some cards are left out and said so', twenty.shown < advertData(ADVERT_CASES.twentySubjects).groups.length && twenty.overflow !== null);
check('one subject: spacious', layoutAdvert(measure, advertData(ADVERT_CASES.oneSubject)).preset === 'spacious');
check('six groups: compact', layoutAdvert(measure, advertData(ADVERT_CASES.sixGroups)).preset === 'compact');
check('the canvas size', ADVERT_W === 1080 && ADVERT_H === 1920);

// ---- PNG ----
const tinyPng = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC', 'base64');
const withText = (() => {
  // a tEXt chunk after IHDR, which must not survive
  const ihdrEnd = 8 + 25;
  const text = Buffer.from([0, 0, 0, 4, 0x74, 0x45, 0x58, 0x74, 0x61, 0x00, 0x62, 0x63, 0, 0, 0, 0]);
  return Buffer.concat([tinyPng.subarray(0, ihdrEnd), text, tinyPng.subarray(ihdrEnd)]);
})();
const out = Buffer.from(pngAsSrgb(new Uint8Array(withText)));
const chunks: string[] = [];
for (let at = 8; at + 12 <= out.length;) {
  const len = out.readUInt32BE(at);
  chunks.push(out.subarray(at + 4, at + 8).toString('latin1'));
  at += 12 + len;
}
check('PNG: an sRGB chunk right after the header, nothing else added, the text chunk gone', chunks.join(',') === 'IHDR,sRGB,IDAT,IEND', chunks.join(','));
check('PNG: the sRGB chunk is well formed', out.subarray(33, 33 + 13).toString('hex') === '0000000173524742' + '00aece1ce9', out.subarray(33, 46).toString('hex'));
check('PNG: anything else is returned as it was', pngAsSrgb(new Uint8Array([1, 2, 3]))[0] === 1);

// ---- cache ----
const k1 = advertCacheInput(odi);
check('the cache key changes with what the picture shows', k1 !== advertCacheInput({ ...odi, groups: odi.groups.slice(1) }) && k1 !== advertCacheInput({ ...odi, photo: 'x' }) && k1 !== advertCacheInput({ ...odi, classification: null }));
check('the cache key carries the template and brand versions', k1.includes(TEMPLATE_VERSION) && /BRAND_VERSION/.test(read('src/lib/tutorAdvert.ts')));
check('the cache key carries no price', !/280|ZAR/.test(k1));

// ---- reached only through the lazy Teach screen component ----
const importers: string[] = [];
const walk = (dir: string) => {
  let entries: fs.Dirent[] = [];
  try { entries = fs.readdirSync(new URL(`${dir}/`, root), { withFileTypes: true }); } catch { return; }
  for (const e of entries) {
    if (e.isDirectory()) walk(`${dir}/${e.name}`);
    else if (/\.(ts|tsx)$/.test(e.name) && /from '[^']*\/(tutorAdvert|tutorAdvertDraw)'|import\('[^']*\/(tutorAdvert|tutorAdvertDraw)'\)/.test(read(`${dir}/${e.name}`))) importers.push(`${dir}/${e.name}`);
  }
};
walk('src');
check('the advertisement code is reached only from the lazy share component', importers.sort().join(',') === 'src/components/ShareCard.tsx,src/lib/tutorAdvertDraw.ts', importers.join(','));

process.exitCode = failures === 0 ? 0 : 1;
