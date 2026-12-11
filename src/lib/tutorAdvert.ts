// THE TUTOR ADVERTISEMENT, V2 (CEO's "Automated Tutor Advertisement Generator V2", 11 Dec 2026; it replaces the look of the 7 Dec share card): a 1080x1920 PNG for a
// WhatsApp status, made on the tutor's own phone from her PUBLIC PAGE ONLY (public_tutor_page). It is a marketing edition of the page, not a screenshot of it:
// the library banner with the navy fade, the logo and slogan, her approved photo (or her initial), her first name in the page's serif, the page's own grade line,
// the page's own level panel WITHOUT the price, her subjects and grades as cards, a headline, one line of enquiry copy and her page address.
// This file holds the pure parts (tested in scripts/dev/tutor-advert-test.ts): the data, the subject grouping, the grade wording, the words, the caption and the
// layout engine, which is told how wide a piece of text is and never draws. The drawing is src/lib/tutorAdvertDraw.ts.
// Never on the picture: the price, a surname, contact details, a campus, a QR code, buttons, chevrons, anything the public page does not show.
import {
  PUBLIC_PAGE_COPY, capitaliseName, gradesInWords, profileLink, tutorSubtitle, type PublicPageSubject, type PublicTutorPage,
} from './publicTutorPage';
import { SLOGAN } from './brandMark';

export const ADVERT_W = 1080;
export const ADVERT_H = 1920;
// Where WhatsApp may lay its own bars and buttons over a status (the CEO's conservative figures). Everything a viewer must read stays inside.
export const SAFE = { left: 64, right: 1016, top: 160, bottom: 1720 } as const;
// Change these when the template or a brand picture changes: a saved advertisement made with older ones is then made again.
export const TEMPLATE_VERSION = 'advert-v2-2026-12-11';
export const BRAND_VERSION = 'logo-2026-12-08.slogan-2026-12-07.library-2026-12-10';

// The public tutor page's own colours (TutorProfile.tsx, TutorLevelCard.tsx).
export const ADVERT_COLOURS = {
  navy: '#101828',
  cream: '#F8F6F0',
  card: '#FFFFFF',
  cardBorder: '#E2E8F0',
  green: '#15803D',
  slate: '#475569',
  light: '#E2E8F0', // text-slate-200: the grade line under the name
  lighter: '#CBD5E1', // text-slate-300: the slogan and "Credential on record"
  white: '#FFFFFF',
} as const;

export const ADVERT_COPY = {
  headline: 'Extra support for your learning journey.',
  // The CEO's preferred short enquiry line: no "her" or "his", the tutor is named.
  enquiry: (name: string) => `View ${possessive(name)} profile and enquire.`,
  more: (n: number) => `+ ${n} more ${n === 1 ? 'subject' : 'subjects'} on the profile`,
  headingGrades: 'SUBJECTS & GRADES',
  headingLevels: 'SUBJECTS & LEVELS',
} as const;

// The words around the picture on the Teaching page (CEO's brief, section 19).
export const ADVERT_PANEL_COPY = {
  heading: 'Your personalised advertisement',
  how: 'Automatically generated using your public tutor profile. WhatsApp Status format · 1080 × 1920 PNG.',
  making: 'Making your advertisement…',
  failed: 'Could not make the advertisement on this phone. You can still copy your profile link.',
  noPhoto: 'Your initial is shown until your profile photo is approved.',
  kept: 'A picture you have already posted does not change later. Your public page always shows your latest details.',
  download: 'Download advertisement',
  share: 'Share advertisement',
  copyLink: 'Copy profile link',
  copyCaption: 'Copy caption',
  copied: 'Copied',
  captionLabel: 'Caption',
  alt: (name: string) => `${possessive(name)} Tutorlage advertisement: photo, first name, level, subjects and grades, and the profile address.`,
} as const;

// "Odirile" -> "Odirile’s", "Thomas" -> "Thomas’"
export function possessive(name: string): string {
  return /s$/i.test(name) ? `${name}’` : `${name}’s`;
}

// ---- grades ----------------------------------------------------------------------------------------------------------------------------------------------
// "Grade 8" -> 8, "Grade R" -> 0, anything else (for example "Adult / Professional Development") -> null
export function gradeNumber(g: string): number | null {
  const m = /^Grade\s+(R|[1-9]|1[0-2])$/i.exec(g.trim());
  if (!m) return null;
  return m[1].toUpperCase() === 'R' ? 0 : Number(m[1]);
}
const gradeWord = (n: number): string => (n === 0 ? 'R' : String(n));

// The CEO's grade formatter: "Grades 4–8", "Grade 12", "Grades 4, 6 & 8", "Grades 4–6 & 10–12". Grade R is 0.
export function formatGradeRanges(grades: number[]): string {
  const sorted = [...new Set(grades)].filter((g) => Number.isInteger(g) && g >= 0 && g <= 12).sort((a, b) => a - b);
  if (sorted.length === 0) return '';
  const ranges: string[] = [];
  let start = sorted[0];
  let end = sorted[0];
  const close = () => ranges.push(start === end ? gradeWord(start) : `${gradeWord(start)}–${gradeWord(end)}`);
  for (const g of sorted.slice(1)) {
    if (g === end + 1) end = g;
    else {
      close();
      start = g;
      end = g;
    }
  }
  close();
  const words = ranges.length === 1 ? ranges[0] : `${ranges.slice(0, -1).join(', ')} & ${ranges[ranges.length - 1]}`;
  return `${sorted.length === 1 ? 'Grade' : 'Grades'} ${words}`;
}

const span = (lo: number, hi: number): number[] => Array.from({ length: Math.max(0, hi - lo + 1) }, (_v, i) => lo + i);

// The line under the name. Where her grades run without a gap, the public page's own words ("Tutor for Grades 4 to 12"); with a gap the true ranges
// ("Tutor for Grades 4–6 & 10–12"), never a span that claims grades she does not teach. Anything that is not a school grade: the page's "Tutor on Tutorlage".
export function academicDescription(subjects: PublicPageSubject[]): string {
  const ends = subjects.map((s) => [gradeNumber(s.minGrade), gradeNumber(s.maxGrade)] as const);
  if (ends.length === 0 || ends.some(([a, b]) => a === null || b === null)) return tutorSubtitle(subjects);
  const all = ends.flatMap(([a, b]) => span(Math.min(a!, b!), Math.max(a!, b!)));
  const lo = Math.min(...all);
  const hi = Math.max(...all);
  if (new Set(all).size === hi - lo + 1) return tutorSubtitle(subjects);
  return `Tutor for ${formatGradeRanges(all)}`;
}

// ---- subjects --------------------------------------------------------------------------------------------------------------------------------------------
export interface AdvertGroup {
  title: string; // the subjects as written on the card, joined by " · "
  names: string[];
  gradeLabel: string;
  school: boolean; // both ends are school grades
  subjectCount: number; // the real number of subjects in the card (a merged "English (Home Language & First Additional Language)" is two)
  iconSubject: string; // the subject whose picture the card shows (its first; a merged language shows its Home Language book)
  width: number;
  low: number;
}

const VARIANTS = ['Home Language', 'First Additional Language', 'Second Additional Language'] as const;
const variantOf = (name: string): { base: string; variant: string } | null => {
  const m = /^(.+?)\s+(Home Language|First Additional Language|Second Additional Language)$/i.exec(name.trim());
  if (!m) return null;
  const variant = VARIANTS.find((v) => v.toLowerCase() === m[2].toLowerCase()) ?? m[2];
  return { base: m[1].trim(), variant };
};

// Two or more variants of one language in the SAME card (so with exactly the same grades) are written once: "English (Home Language & First Additional
// Language)". Variants with different grades are in different cards and stay apart.
// Also gives, per name, the subject whose picture the card shows: a merged language shows its first variant's (Home Language's book where it has one).
function mergeLanguageVariants(names: string[]): { names: string[]; iconNames: string[] } {
  const byBase = new Map<string, { base: string; variants: string[]; first: number }>();
  names.forEach((n, i) => {
    const v = variantOf(n);
    if (!v) return;
    const key = v.base.toLowerCase();
    const entry = byBase.get(key) ?? { base: v.base, variants: [], first: i };
    if (!entry.variants.includes(v.variant)) entry.variants.push(v.variant);
    entry.first = Math.min(entry.first, i);
    byBase.set(key, entry);
  });
  const out: string[] = [];
  const iconNames: string[] = [];
  const done = new Set<string>();
  names.forEach((n) => {
    const v = variantOf(n);
    const entry = v ? byBase.get(v.base.toLowerCase()) : undefined;
    if (!v || !entry || entry.variants.length < 2) {
      out.push(n);
      iconNames.push(n);
      return;
    }
    if (done.has(entry.base.toLowerCase())) return;
    done.add(entry.base.toLowerCase());
    const ordered = VARIANTS.filter((x) => entry.variants.includes(x));
    out.push(`${entry.base} (${ordered.join(' & ')})`);
    iconNames.push(`${entry.base} ${ordered[0]}`);
  });
  return { names: out, iconNames };
}

// One card per set of grades: only subjects with exactly the same grades share a card (Tutorlage teaches online only, so the teaching mode is the same).
// Widest grade range first, then the lowest grade, then the title, so the same page always gives the same cards.
export function groupCompatibleSubjects(subjects: PublicPageSubject[]): AdvertGroup[] {
  const groups = new Map<string, { names: string[]; seen: Set<string>; label: string; school: boolean; width: number; low: number }>();
  for (const s of subjects) {
    const name = s.subject.trim().replace(/\s+/g, ' ');
    if (!name) continue;
    const a = gradeNumber(s.minGrade);
    const b = gradeNumber(s.maxGrade);
    const school = a !== null && b !== null;
    const key = school ? `g:${Math.min(a, b)}-${Math.max(a, b)}` : `t:${s.minGrade.trim().toLowerCase()}|${s.maxGrade.trim().toLowerCase()}`;
    let g = groups.get(key);
    if (!g) {
      g = {
        names: [],
        seen: new Set(),
        label: school ? formatGradeRanges(span(Math.min(a, b), Math.max(a, b))) : gradesInWords(s.minGrade, s.maxGrade),
        school,
        width: school ? Math.abs(b - a) : 99,
        low: school ? Math.min(a, b) : 99,
      };
      groups.set(key, g);
    }
    if (g.seen.has(name.toLowerCase())) continue;
    g.seen.add(name.toLowerCase());
    g.names.push(name);
  }
  return [...groups.values()]
    .map((g) => {
      // alphabetical inside a card, so the same subjects always read the same way whatever order the page gives them in
      const { names: merged, iconNames } = mergeLanguageVariants([...g.names].sort((a, b) => a.localeCompare(b, 'en')));
      return {
        title: merged.join(' · '),
        names: merged,
        gradeLabel: g.label,
        school: g.school,
        subjectCount: g.names.length,
        iconSubject: iconNames[0],
        width: g.width,
        low: g.low,
      };
    })
    .sort((x, y) => y.width - x.width || x.low - y.low || x.title.localeCompare(y.title, 'en'));
}

// ---- the data on the advertisement (everything from the public page answer) ------------------------------------------------------------------------------
export interface AdvertClassification {
  label: string; // the level's name, as on the page ("Established")
  credential: string | null; // "Credential on record" only where the page says it
  level: string | null; // "Level 2C"
  tick: boolean; // the green tick: the page shows it when the level rests on her own credential or record
}

export interface AdvertData {
  code: string;
  displayName: string;
  photo: string | null;
  description: string;
  classification: AdvertClassification | null;
  heading: string;
  groups: AdvertGroup[];
  url: string;
  displayUrl: string;
}

// The level panel follows the page's level card (TutorLevelCard.tsx) exactly, without the price. No level name: no panel.
export function advertClassification(page: Pick<PublicTutorPage, 'levelName' | 'levelId' | 'basis'>): AdvertClassification | null {
  const label = page.levelName.trim();
  if (!label) return null;
  return {
    label,
    credential: page.basis?.kind === 'credential' ? PUBLIC_PAGE_COPY.credentialHeading : null,
    level: page.levelId.trim() ? `Level ${page.levelId.trim()}` : null,
    tick: page.basis !== null,
  };
}

export function advertData(page: PublicTutorPage): AdvertData {
  const groups = groupCompatibleSubjects(page.subjects);
  const url = profileLink(page.code);
  return {
    code: page.code,
    displayName: capitaliseName(page.firstName),
    photo: page.photo,
    description: academicDescription(page.subjects),
    classification: advertClassification(page),
    heading: groups.length > 0 && groups.every((g) => g.school) ? ADVERT_COPY.headingGrades : ADVERT_COPY.headingLevels,
    groups,
    url,
    // the address as typed by hand: no https://, the code exactly as it is (never lower-cased)
    displayUrl: url.replace(/^https?:\/\//i, ''),
  };
}

// The caption that goes with the picture (the CEO's launch caption of 7 Dec 2026, one line per card, the full address on its own line so WhatsApp makes it tappable).
export function advertCaption(data: AdvertData): string {
  const lines = data.groups.map((g) => `- ${g.names.join(', ')}, ${g.gradeLabel.replace(/–/g, '-')}`);
  return [
    'Looking for extra academic support?',
    `I'm ${data.displayName}, an online tutor on Tutorlage.`,
    '',
    ...(lines.length ? ['I tutor:', ...lines, ''] : []),
    'View my profile and book a lesson:',
    data.url,
    '',
    'Know a parent or learner who could benefit? Please reshare this post.',
  ].join('\n');
}

// "tutorlage-odirile-advertisement.png": letters and digits only.
export function advertFileName(name: string): string {
  const slug = name.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 40);
  return `tutorlage-${slug || 'tutor'}-advertisement.png`;
}

// ---- layout ------------------------------------------------------------------------------------------------------------------------------------------------
export interface FontSpec { family: 'serif' | 'sans'; size: number; weight: number; spacing?: number }
export type Measure = (text: string, font: FontSpec) => number;

export interface TextBlock { lines: string[]; font: FontSpec; x: number; top: number; lh: number; align: 'left' | 'center'; width: number }
export interface Rect { x: number; y: number; w: number; h: number }

export interface AdvertRow {
  card: Rect & { r: number };
  icon: Rect & { r: number; size: number; subject: string };
  divider: Rect;
  name: TextBlock;
  grade: TextBlock;
}

export interface AdvertLayout {
  preset: 'spacious' | 'standard' | 'compact';
  steps: string[];
  shown: number; // cards drawn
  omittedSubjects: number;
  heroBottom: number;
  heroCurve: { top: number; h: number };
  brand: { emblem: Rect; word: TextBlock; slogan: TextBlock };
  portrait: { x: number; y: number; d: number; border: number };
  stacked: boolean;
  separator: Rect | null;
  name: TextBlock;
  description: TextBlock;
  panel: null | {
    box: Rect & { r: number };
    tick: { cx: number; cy: number; d: number } | null;
    label: TextBlock;
    credential: TextBlock | null;
    divider: Rect | null;
    pill: (Rect & { text: string; font: FontSpec }) | null;
  };
  heading: TextBlock;
  underline: Rect;
  rows: AdvertRow[];
  overflow: TextBlock | null;
  footerCurve: { top: number; h: number };
  headline: TextBlock;
  enquiry: TextBlock | null;
  url: Rect & { text: string; font: FontSpec; border: number };
  problems: string[];
}

// The three densities (CEO's table, section 12), in 1080x1920 picture pixels, with the spacing each one uses between the parts.
const PRESETS = {
  spacious: { portrait: 310, portraitMin: 280, nameMax: 108, nameMin: 64, desc: 40, subject: 44, grade: 36, rowMin: 150, gap: 20, padV: 22, padH: 24, iconW: 120, iconH: 112, iconR: 28, icon: 72, rowR: 30, divH: 80, subjectMin: 38, gradeMin: 32, subGap: 6, brandGap: 44, panelGap: 36, curve: 80, headTop: 36, underGap: 28 },
  standard: { portrait: 270, portraitMin: 250, nameMax: 104, nameMin: 56, desc: 38, subject: 38, grade: 32, rowMin: 116, gap: 16, padV: 18, padH: 22, iconW: 104, iconH: 96, iconR: 26, icon: 60, rowR: 28, divH: 72, subjectMin: 34, gradeMin: 30, subGap: 6, brandGap: 40, panelGap: 32, curve: 72, headTop: 30, underGap: 24 },
  compact: { portrait: 230, portraitMin: 210, nameMax: 84, nameMin: 60, desc: 34, subject: 34, grade: 30, rowMin: 92, gap: 10, padV: 12, padH: 20, iconW: 76, iconH: 70, iconR: 20, icon: 46, rowR: 20, divH: 60, subjectMin: 30, gradeMin: 28, subGap: 4, brandGap: 34, panelGap: 26, curve: 64, headTop: 24, underGap: 20 },
} as const;
type PresetName = keyof typeof PRESETS;

// The smallest type the picture may use; nothing is ever drawn smaller.
export const MIN_TYPE = { name: 54, description: 30, subject: 30, grade: 28, enquiry: 28, url: 34, headline: 40, classification: 32, credential: 28 } as const;

// The adjustments, in the CEO's order of priority (section 17), applied one after another to the compact density when no density fits as it is. Then (8) fewer
// cards with an honest "+ N more" line, and (9) a controlled error, never a broken picture.
const STEPS = [
  'less decorative spacing',
  'shorter footer copy', // the footer already carries the CEO's short line ("View Odirile’s profile and enquire."), so nothing changes here
  'smaller photo, within the density\'s limits',
  'tighter level panel',
  'tighter subject cards',
  'smallest allowed type',
  'no enquiry line',
] as const;

interface Params {
  preset: PresetName;
  level: number; // how many STEPS are applied
  extra: { heading: number; rowGap: number; rowMin: number };
}

const LINE = { name: 1.08, desc: 1.2, subject: 1.15, grade: 1.15, headline: 1.15, enquiry: 1.25, heading: 1.15, panel: 1.15 } as const;

// Words wrapped to a width. A word longer than the width is broken after a hyphen if it has one, else between letters (a name or subject is never cut off).
function wrapGreedy(measure: Measure, text: string, font: FontSpec, maxWidth: number): string[] {
  const pieces: string[] = [];
  for (const word of text.split(/\s+/).filter(Boolean)) {
    if (measure(word, font) <= maxWidth) {
      pieces.push(word);
      continue;
    }
    let rest = word;
    while (rest) {
      let cut = rest.length;
      while (cut > 1 && measure(rest.slice(0, cut), font) > maxWidth) cut -= 1;
      const hyphen = rest.lastIndexOf('-', cut - 1);
      if (cut < rest.length && hyphen > 0) cut = hyphen + 1;
      pieces.push(`${rest.slice(0, cut)}\u0000`); // \u0000: glued to the next piece without a space
      rest = rest.slice(cut);
    }
    pieces[pieces.length - 1] = pieces[pieces.length - 1].replace(/\u0000$/, '');
  }
  const lines: string[] = [];
  let cur = '';
  for (const p of pieces) {
    const glue = cur === '' || cur.endsWith('\u0000') ? '' : ' ';
    const next = `${cur.replace(/\u0000$/, '')}${glue}${p}`;
    if (cur && measure(next.replace(/\u0000/g, ''), font) > maxWidth) {
      lines.push(cur.replace(/\u0000/g, ''));
      cur = p;
    } else cur = next;
  }
  if (cur) lines.push(cur.replace(/\u0000/g, ''));
  return lines;
}

// The same number of lines as the plain wrap, but as even as they can be, so no word is left alone on a last line ("journey.").
function wrapEven(measure: Measure, text: string, font: FontSpec, maxWidth: number): string[] {
  const greedy = wrapGreedy(measure, text, font, maxWidth);
  if (greedy.length < 2) return greedy;
  let lo = maxWidth / greedy.length;
  let hi = maxWidth;
  let best = greedy;
  for (let i = 0; i < 12; i += 1) {
    const mid = (lo + hi) / 2;
    const tryLines = wrapGreedy(measure, text, font, mid);
    if (tryLines.length <= greedy.length) {
      best = tryLines;
      hi = mid;
    } else lo = mid;
  }
  return best;
}

// Wraps text for the picture. Subjects sharing a card ("Natural Sciences and Technology · Social Sciences") break between subjects, never inside one when
// it fits on its own line; a line that goes on ends with the dot.
export function wrapText(measure: Measure, text: string, font: FontSpec, maxWidth: number): string[] {
  if (!text.includes(' · ') || measure(text, font) <= maxWidth) return wrapEven(measure, text, font, maxWidth);
  const lines: string[] = [];
  let cur = '';
  for (const seg of text.split(' · ')) {
    const next = cur ? `${cur} · ${seg}` : seg;
    if (cur && measure(`${next}`, font) <= maxWidth) {
      cur = next;
      continue;
    }
    if (cur) lines.push(`${cur} ·`);
    // a subject too long for a line of its own is wrapped by words, leaving room for the dot when another subject follows
    const parts = wrapEven(measure, seg, font, maxWidth - measure(' ·', font));
    lines.push(...parts.slice(0, -1));
    cur = parts[parts.length - 1];
  }
  if (cur) lines.push(cur);
  return lines;
}

const blockH = (b: Pick<TextBlock, 'lines' | 'lh'>): number => b.lines.length * b.lh;
const lh = (size: number, k: number): number => Math.round(size * k);

function block(measure: Measure, text: string, font: FontSpec, x: number, top: number, width: number, k: number, align: 'left' | 'center' = 'left'): TextBlock {
  return { lines: wrapText(measure, text, font, width), font, x, top, lh: lh(font.size, k), align, width };
}

// The largest size from `max` down to `min` at which the text needs at most `maxLines` lines; null when even `min` needs more.
function fitBlock(measure: Measure, text: string, base: Omit<FontSpec, 'size'>, max: number, min: number, maxLines: number, width: number, k: number, x = 0, align: 'left' | 'center' = 'left'): TextBlock | null {
  for (let size = max; size >= min; size -= 2) {
    const b = block(measure, text, { ...base, size }, x, 0, width, k, align);
    if (b.lines.length <= maxLines) return b;
  }
  return null;
}

function build(measure: Measure, data: AdvertData, groups: AdvertGroup[], omittedSubjects: number, p: Params): AdvertLayout {
  const P = PRESETS[p.preset];
  const at = (n: number) => p.level >= n; // a step of STEPS is applied (1-based)
  const problems: string[] = [];
  const X0 = SAFE.left;
  const W = SAFE.right - SAFE.left;

  // ---- brand: the logo mark, "Tutorlage" and the slogan, at the top of the safe area
  const emblemD = 96;
  const brandTop = SAFE.top;
  const wordFont: FontSpec = { family: 'sans', size: 56, weight: 800 };
  const sloganFont: FontSpec = { family: 'sans', size: 28, weight: 500 };
  const wordLh = lh(56, 1.05);
  const sloganLh = lh(28, 1.2);
  const brandTextH = wordLh + 6 + sloganLh;
  const brandH = Math.max(emblemD, brandTextH);
  const brandTextTop = brandTop + Math.round((brandH - brandTextH) / 2);
  const textX = X0 + emblemD + 24;
  const brand = {
    emblem: { x: X0, y: brandTop + Math.round((brandH - emblemD) / 2), w: emblemD, h: emblemD },
    word: { lines: ['Tutorlage'], font: wordFont, x: textX, top: brandTextTop, lh: wordLh, align: 'left' as const, width: SAFE.right - textX },
    slogan: { lines: [SLOGAN], font: sloganFont, x: textX, top: brandTextTop + wordLh + 6, lh: sloganLh, align: 'left' as const, width: SAFE.right - textX },
  };

  // ---- identity: photo left, a thin line, the name and the grade line right; a very long name puts the photo above the name instead
  const identityTop = brandTop + brandH + (at(1) ? P.brandGap - 10 : P.brandGap);
  let d: number = at(3) ? P.portraitMin : P.portrait;
  const descSize = at(6) ? Math.max(MIN_TYPE.description, P.desc - 4) : P.desc;
  let stacked = false;
  let name: TextBlock | null = null;
  let description: TextBlock | null = null;
  const nameBase = { family: 'serif' as const, weight: 400 };
  const descBase = { family: 'sans' as const, weight: 400 };
  for (let attempt = 0; attempt < 3 && !name; attempt += 1) {
    const colX = X0 + d + 24 + 3 + 34;
    const colW = SAFE.right - colX;
    const oneLineMin = Math.max(P.nameMin, Math.round(P.nameMax * 0.72));
    name = fitBlock(measure, data.displayName, nameBase, P.nameMax, oneLineMin, 1, colW, LINE.name, colX)
      ?? fitBlock(measure, data.displayName, nameBase, Math.round(P.nameMax * 0.86), P.nameMin, 2, colW, LINE.name, colX);
    description = fitBlock(measure, data.description, descBase, descSize, MIN_TYPE.description, 2, colW, LINE.desc, colX);
    if (!name || !description) {
      name = null;
      if (attempt === 0) d = Math.max(200, d - 30);
      else stacked = true;
    }
    if (stacked && !name) break;
  }
  if (!name || !description) {
    stacked = true;
    name = fitBlock(measure, data.displayName, nameBase, P.nameMax, MIN_TYPE.name, 2, W, LINE.name, ADVERT_W / 2, 'center')
      ?? block(measure, data.displayName, { ...nameBase, size: MIN_TYPE.name }, ADVERT_W / 2, 0, W, LINE.name, 'center');
    description = fitBlock(measure, data.description, descBase, descSize, MIN_TYPE.description, 2, W, LINE.desc, ADVERT_W / 2, 'center')
      ?? block(measure, data.description, { ...descBase, size: MIN_TYPE.description }, ADVERT_W / 2, 0, W, LINE.desc, 'center');
    if (name.lines.length > 2) problems.push('name needs more than two lines');
  }
  const textH = blockH(name) + 16 + blockH(description);
  let identityBottom: number;
  let portrait: AdvertLayout['portrait'];
  let separator: Rect | null = null;
  if (!stacked) {
    const rowH = Math.max(d, textH);
    portrait = { x: X0, y: identityTop + Math.round((rowH - d) / 2), d, border: 8 };
    name.top = identityTop + Math.round((rowH - textH) / 2);
    description.top = name.top + blockH(name) + 16;
    const sepH = Math.min(d - 40, Math.max(150, Math.min(180, textH)));
    separator = { x: X0 + d + 24, y: portrait.y + Math.round((d - sepH) / 2), w: 3, h: sepH };
    identityBottom = identityTop + rowH;
  } else {
    d = Math.min(d, 230);
    portrait = { x: Math.round((ADVERT_W - d) / 2), y: identityTop, d, border: 8 };
    name.top = identityTop + d + 24;
    description.top = name.top + blockH(name) + 12;
    identityBottom = description.top + blockH(description);
  }

  // ---- the level panel (the page's level card without the price)
  let panel: AdvertLayout['panel'] = null;
  let heroContentBottom = identityBottom;
  const c = data.classification;
  if (c) {
    const top = identityBottom + (at(1) ? P.panelGap - 8 : P.panelGap);
    const padH = 32;
    const padV = at(4) ? 14 : 20;
    const tickD = 60;
    let pill: (Rect & { text: string; font: FontSpec }) | null = null;
    let divider: Rect | null = null;
    let right = X0 + W - padH;
    if (c.level) {
      const font: FontSpec = { family: 'sans', size: 32, weight: 700 };
      const pw = Math.ceil(measure(c.level, font)) + 60;
      pill = { x: right - pw, y: 0, w: pw, h: 64, text: c.level, font };
      divider = { x: pill.x - 38, y: 0, w: 2, h: 72 };
      right = divider.x - 34;
    }
    const lx = X0 + padH + (c.tick ? tickD + 24 : 0);
    const lw = right - lx;
    const label = fitBlock(measure, c.label, { family: 'sans', weight: 700 }, 40, MIN_TYPE.classification, 2, lw, LINE.panel, lx)
      ?? block(measure, c.label, { family: 'sans', size: MIN_TYPE.classification, weight: 700 }, lx, 0, lw, LINE.panel);
    const credential = c.credential
      ? fitBlock(measure, c.credential, { family: 'sans', weight: 400 }, 30, MIN_TYPE.credential, 2, lw, LINE.panel, lx)
        ?? block(measure, c.credential, { family: 'sans', size: MIN_TYPE.credential, weight: 400 }, lx, 0, lw, LINE.panel)
      : null;
    const textBlockH = blockH(label) + (credential ? 4 + blockH(credential) : 0);
    const h = Math.max(at(4) ? 100 : 116, padV * 2 + Math.max(c.tick ? tickD : 0, textBlockH, pill ? 64 : 0, divider ? 72 : 0));
    const mid = top + h / 2;
    label.top = Math.round(mid - textBlockH / 2);
    if (credential) credential.top = label.top + blockH(label) + 4;
    if (pill) pill.y = Math.round(mid - pill.h / 2);
    if (divider) divider.y = Math.round(mid - divider.h / 2);
    panel = {
      box: { x: X0, y: top, w: W, h, r: 30 },
      tick: c.tick ? { cx: X0 + padH + tickD / 2, cy: Math.round(mid), d: tickD } : null,
      label,
      credential,
      divider,
      pill,
    };
    heroContentBottom = top + h;
  }

  // ---- the curve into cream: its highest point at least 24 px under the last thing in the banner
  const heroCurveH = at(1) ? P.curve - 8 : P.curve;
  const heroCurveTop = heroContentBottom + 24;
  const heroBottom = heroCurveTop + heroCurveH;

  // ---- heading and cards on cream
  const headingFont: FontSpec = { family: 'sans', size: 46, weight: 800, spacing: 1 };
  const heading: TextBlock = { lines: [data.heading], font: headingFont, x: X0, top: heroBottom + (at(1) ? P.headTop - 6 : P.headTop) + p.extra.heading, lh: lh(46, LINE.heading), align: 'left', width: W };
  const underline: Rect = { x: X0, y: heading.top + heading.lh + (at(1) ? 8 : 12), w: 128, h: 8 };
  let y = underline.y + underline.h + (at(1) ? P.underGap - 6 : P.underGap);

  const gap = (at(5) ? Math.max(8, P.gap - 2) : P.gap) + p.extra.rowGap;
  const padV = at(5) ? Math.max(10, P.padV - 2) : P.padV;
  const rowMin = (at(5) ? Math.max(84, P.rowMin - 8) : P.rowMin) + p.extra.rowMin;
  const subjectSize = at(6) ? P.subjectMin : P.subject;
  const gradeSize = at(6) ? P.gradeMin : P.grade;
  const rows: AdvertRow[] = [];
  for (const g of groups) {
    const cardX = X0;
    const textLeft = cardX + P.padH + P.iconW + 24 + 2 + 26;
    const textW = cardX + W - P.padH - textLeft;
    // a three-line card is better than very small type; below three lines the type gets smaller down to the minimum
    const nameBlock = fitBlock(measure, g.title, { family: 'sans', weight: 700 }, subjectSize, MIN_TYPE.subject, 3, textW, LINE.subject, textLeft)
      ?? block(measure, g.title, { family: 'sans', size: MIN_TYPE.subject, weight: 700 }, textLeft, 0, textW, LINE.subject);
    const gradeBlock = fitBlock(measure, g.gradeLabel, { family: 'sans', weight: 500 }, gradeSize, MIN_TYPE.grade, 2, textW, LINE.grade, textLeft)
      ?? block(measure, g.gradeLabel, { family: 'sans', size: MIN_TYPE.grade, weight: 500 }, textLeft, 0, textW, LINE.grade);
    const tH = blockH(nameBlock) + P.subGap + blockH(gradeBlock);
    const h = Math.max(rowMin, padV * 2 + Math.max(P.iconH, tH));
    const mid = y + h / 2;
    nameBlock.top = Math.round(mid - tH / 2);
    gradeBlock.top = nameBlock.top + blockH(nameBlock) + P.subGap;
    const divH = Math.min(P.divH, h - padV * 2);
    rows.push({
      card: { x: cardX, y, w: W, h, r: P.rowR },
      icon: { x: cardX + P.padH, y: Math.round(mid - P.iconH / 2), w: P.iconW, h: P.iconH, r: P.iconR, size: P.icon, subject: g.iconSubject },
      divider: { x: cardX + P.padH + P.iconW + 24, y: Math.round(mid - divH / 2), w: 2, h: divH },
      name: nameBlock,
      grade: gradeBlock,
    });
    y += h + gap;
  }
  let contentBottom = rows.length ? y - gap : y;
  let overflow: TextBlock | null = null;
  if (omittedSubjects > 0) {
    overflow = block(measure, ADVERT_COPY.more(omittedSubjects), { family: 'sans', size: 30, weight: 600 }, X0, contentBottom + 14, W, 1.2);
    contentBottom = overflow.top + blockH(overflow);
  }

  // ---- footer, built up from the bottom of the safe area
  const urlFont = fitBlock(measure, data.displayUrl, { family: 'sans', weight: 700 }, 58, MIN_TYPE.url, 1, 880 - 2 * 42 - 8, 1.1);
  const urlSize = urlFont?.font.size ?? MIN_TYPE.url;
  if (!urlFont) problems.push('page address too long for one line');
  const urlTextW = Math.ceil(measure(data.displayUrl, { family: 'sans', size: urlSize, weight: 700 }));
  const urlW = Math.min(880, urlTextW + 2 * 42 + 8);
  const urlH = 96;
  const url = { x: Math.round((ADVERT_W - urlW) / 2), y: SAFE.bottom - 8 - urlH, w: urlW, h: urlH, text: data.displayUrl, font: { family: 'sans' as const, size: urlSize, weight: 700 }, border: 4 };
  let enquiry: TextBlock | null = null;
  let above = url.y - 26;
  if (!at(7)) {
    enquiry = fitBlock(measure, ADVERT_COPY.enquiry(data.displayName), { family: 'sans', weight: 400 }, at(6) ? 30 : 34, MIN_TYPE.enquiry, 2, W, LINE.enquiry, ADVERT_W / 2, 'center');
    if (enquiry) {
      enquiry.top = above - blockH(enquiry);
      above = enquiry.top - 20;
    }
  }
  // one line from 48 down to 42 px (the CEO's range); else two even lines
  const headline = fitBlock(measure, ADVERT_COPY.headline, { family: 'serif', weight: 700 }, 48, 42, 1, W, LINE.headline, ADVERT_W / 2, 'center')
    ?? fitBlock(measure, ADVERT_COPY.headline, { family: 'serif', weight: 700 }, 46, MIN_TYPE.headline, 2, W, LINE.headline, ADVERT_W / 2, 'center')
    ?? block(measure, ADVERT_COPY.headline, { family: 'serif', size: MIN_TYPE.headline, weight: 700 }, ADVERT_W / 2, 0, W, LINE.headline, 'center');
  headline.top = above - blockH(headline);
  const footerCurveH = 60;
  const footerCurveTop = headline.top - (at(1) ? 22 : 32) - footerCurveH;

  if (contentBottom + 24 > footerCurveTop) problems.push(`cards reach ${contentBottom}, the footer starts at ${footerCurveTop}`);

  const layout: AdvertLayout = {
    preset: p.preset,
    steps: STEPS.slice(0, p.level),
    shown: rows.length,
    omittedSubjects,
    heroBottom,
    heroCurve: { top: heroCurveTop, h: heroCurveH },
    brand,
    portrait,
    stacked,
    separator,
    name,
    description,
    panel,
    heading,
    underline,
    rows,
    overflow,
    footerCurve: { top: footerCurveTop, h: footerCurveH },
    headline,
    enquiry,
    url,
    problems,
  };
  layout.problems.push(...checkAdvertLayout(measure, layout));
  return layout;
}

// Every box a viewer must read, with what it is.
export function essentialBoxes(measure: Measure, l: AdvertLayout): { what: string; x0: number; y0: number; x1: number; y1: number }[] {
  const text = (what: string, b: TextBlock) =>
    b.lines.map((line, i) => {
      const w = measure(line, b.font);
      const x0 = b.align === 'center' ? b.x - w / 2 : b.x;
      return { what: `${what}: ${line}`, x0, y0: b.top + i * b.lh, x1: x0 + w, y1: b.top + (i + 1) * b.lh };
    });
  const rect = (what: string, r: Rect) => ({ what, x0: r.x, y0: r.y, x1: r.x + r.w, y1: r.y + r.h });
  const out = [
    rect('logo', l.brand.emblem),
    ...text('brand', l.brand.word),
    ...text('slogan', l.brand.slogan),
    rect('photo', { x: l.portrait.x, y: l.portrait.y, w: l.portrait.d, h: l.portrait.d }),
    ...text('name', l.name),
    ...text('grade line', l.description),
    ...text('heading', l.heading),
    rect('page address', l.url),
    ...text('headline', l.headline),
  ];
  if (l.panel) out.push(rect('level panel', l.panel.box));
  for (const r of l.rows) out.push(rect(`card ${r.name.lines.join(' ')}`, r.card));
  if (l.overflow) out.push(...text('more', l.overflow));
  if (l.enquiry) out.push(...text('enquiry', l.enquiry));
  return out;
}

// What is wrong with a layout: anything a viewer must read outside the safe area, two things over each other, type below the minimum, or text wider than its box.
export function checkAdvertLayout(measure: Measure, l: AdvertLayout): string[] {
  const problems: string[] = [];
  const boxes = essentialBoxes(measure, l);
  for (const b of boxes) {
    if (b.x0 < SAFE.left - 0.5 || b.x1 > SAFE.right + 0.5 || b.y0 < SAFE.top - 0.5 || b.y1 > SAFE.bottom + 0.5) problems.push(`outside the safe area: ${b.what}`);
  }
  // overlaps between top-level pieces (texts inside the panel and the cards are checked against their own box below)
  for (let i = 0; i < boxes.length; i += 1) {
    for (let j = i + 1; j < boxes.length; j += 1) {
      const a = boxes[i];
      const b = boxes[j];
      if (a.x0 < b.x1 - 0.5 && b.x0 < a.x1 - 0.5 && a.y0 < b.y1 - 0.5 && b.y0 < a.y1 - 0.5) problems.push(`over each other: ${a.what} / ${b.what}`);
    }
  }
  const inside = (what: string, t: TextBlock, r: Rect) => {
    t.lines.forEach((line, i) => {
      const w = measure(line, t.font);
      const x0 = t.align === 'center' ? t.x - w / 2 : t.x;
      if (x0 < r.x - 0.5 || x0 + w > r.x + r.w + 0.5 || t.top + i * t.lh < r.y - 0.5 || t.top + (i + 1) * t.lh > r.y + r.h + 0.5) problems.push(`${what} spills out of its box: ${line}`);
    });
  };
  for (const r of l.rows) {
    inside('subject', r.name, r.card);
    inside('grades', r.grade, r.card);
    if (r.name.font.size < MIN_TYPE.subject) problems.push('subject type too small');
    if (r.grade.font.size < MIN_TYPE.grade) problems.push('grade type too small');
  }
  if (l.panel) {
    inside('level', l.panel.label, l.panel.box);
    if (l.panel.credential) inside('credential', l.panel.credential, l.panel.box);
    if (l.panel.pill) {
      const p = l.panel.pill;
      if (measure(p.text, p.font) > p.w || p.y < l.panel.box.y || p.y + p.h > l.panel.box.y + l.panel.box.h) problems.push('level badge spills out');
    }
  }
  if (measure(l.url.text, l.url.font) > l.url.w - 2 * l.url.border) problems.push('page address wider than its box');
  if (l.name.font.size < MIN_TYPE.name) problems.push('name type too small');
  if (l.description.font.size < MIN_TYPE.description) problems.push('grade line type too small');
  if (l.url.font.size < MIN_TYPE.url) problems.push('address type too small');
  // the curves never touch what is above or below them
  const heroContentBottom = l.panel ? l.panel.box.y + l.panel.box.h : l.description.top + blockH(l.description);
  if (l.heroCurve.top < heroContentBottom + 24 - 0.5) problems.push('the cream curve comes within 24 px of the banner content');
  if (l.heading.top < l.heroBottom) problems.push('heading on the curve');
  const last = l.overflow ? l.overflow.top + blockH(l.overflow) : l.rows.length ? l.rows[l.rows.length - 1].card.y + l.rows[l.rows.length - 1].card.h : l.underline.y + l.underline.h;
  if (last + 24 > l.footerCurve.top + 0.5) problems.push('the footer curve comes within 24 px of the cards');
  if (l.headline.top < l.footerCurve.top + l.footerCurve.h) problems.push('headline on the footer curve');
  return problems;
}

export class AdvertLayoutError extends Error {}

const NO_EXTRA = { heading: 0, rowGap: 0, rowMin: 0 };

// The densities a list may use, best first: one or two cards may be spacious, up to four standard, any number compact (CEO's table, section 12).
function presetsFor(groups: AdvertGroup[]): PresetName[] {
  if (groups.length <= 2) return ['spacious', 'standard', 'compact'];
  if (groups.length <= 4) return ['standard', 'compact'];
  return ['compact'];
}

// The CEO's algorithm (section 17): the best density that fits as it is; else the compact density with the adjustments in order; else fewer cards with an honest
// "+ N more subjects" line. The picture itself is never scaled down. Spare room is shared out on the cream. Throws AdvertLayoutError when nothing fits.
export function layoutAdvert(measure: Measure, data: AdvertData): AdvertLayout {
  const all = data.groups;
  let chosen: AdvertLayout | null = null;
  let params: Params | null = null;
  let lastProblems: string[] = [];
  const tries: Params[] = [
    ...presetsFor(all).map((preset) => ({ preset, level: 0, extra: NO_EXTRA })),
    ...STEPS.map((_s, i) => ({ preset: 'compact' as const, level: i + 1, extra: NO_EXTRA })),
  ];
  for (const p of tries) {
    const l = build(measure, data, all, 0, p);
    lastProblems = l.problems;
    if (l.problems.length === 0) {
      chosen = l;
      params = p;
      break;
    }
  }
  let shownGroups = all;
  let omitted = 0;
  if (!chosen) {
    for (let keep = all.length - 1; keep >= 1 && !chosen; keep -= 1) {
      const rest = all.slice(keep).reduce((n, g) => n + g.subjectCount, 0);
      const p = { preset: 'compact' as const, level: STEPS.length, extra: NO_EXTRA };
      const l = build(measure, data, all.slice(0, keep), rest, p);
      lastProblems = l.problems;
      if (l.problems.length === 0) {
        chosen = l;
        params = p;
        shownGroups = all.slice(0, keep);
        omitted = rest;
      }
    }
  }
  if (!chosen || !params) throw new AdvertLayoutError(`No layout fits this profile: ${lastProblems.slice(0, 4).join('; ')}`);

  // Share out the spare room on the cream (never in the banner, which would only add navy): taller cards for a short list, a little more air between
  // cards, then the heading and cards are set in the middle of the cream so a short list does not leave a hole above the footer.
  const n = shownGroups.length;
  let spare = spareRoom(chosen);
  if (spare > 8) {
    const extra = {
      ...NO_EXTRA,
      rowGap: n > 1 ? Math.min(10, Math.floor((spare * 0.15) / (n - 1))) : 0,
      rowMin: params.preset === 'spacious' ? Math.min(40, Math.floor((spare * 0.3) / Math.max(1, n))) : 0,
    };
    const roomier = build(measure, data, shownGroups, omitted, { ...params, extra });
    if (roomier.problems.length === 0) {
      chosen = roomier;
      params = { ...params, extra };
    }
    spare = spareRoom(chosen);
    if (spare > 8) {
      const centred = build(measure, data, shownGroups, omitted, { ...params, extra: { ...params.extra, heading: Math.min(160, Math.floor(spare / 2)) } });
      if (centred.problems.length === 0) chosen = centred;
    }
  }
  return chosen;
}

function spareRoom(l: AdvertLayout): number {
  const last = l.overflow ? l.overflow.top + blockH(l.overflow) : l.rows.length ? l.rows[l.rows.length - 1].card.y + l.rows[l.rows.length - 1].card.h : l.underline.y + l.underline.h;
  return l.footerCurve.top - 24 - last;
}

// ---- the PNG file -------------------------------------------------------------------------------------------------------------------------------------------
const CRC_TABLE = (() => {
  const t = new Uint32Array(256);
  for (let n = 0; n < 256; n += 1) {
    let c = n;
    for (let k = 0; k < 8; k += 1) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    t[n] = c >>> 0;
  }
  return t;
})();
function crc32(bytes: Uint8Array): number {
  let c = 0xffffffff;
  for (const b of bytes) c = CRC_TABLE[(c ^ b) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

// Says in the file that its colours are sRGB (an sRGB chunk right after the header) and keeps only the chunks a picture needs, so no text or other
// information rides along. The pixels are not touched. Anything that is not a PNG is returned as it is.
export function pngAsSrgb(png: Uint8Array): Uint8Array {
  const sig = [137, 80, 78, 71, 13, 10, 26, 10];
  if (png.length < 33 || sig.some((v, i) => png[i] !== v)) return png;
  const view = new DataView(png.buffer, png.byteOffset, png.byteLength);
  const keep = new Set(['IHDR', 'PLTE', 'IDAT', 'IEND', 'tRNS']);
  const parts: Uint8Array[] = [png.slice(0, 8)];
  let at = 8;
  let addedSrgb = false;
  while (at + 12 <= png.length) {
    const len = view.getUint32(at);
    const type = String.fromCharCode(...png.slice(at + 4, at + 8));
    const end = at + 12 + len;
    if (end > png.length) return png;
    if (keep.has(type)) parts.push(png.slice(at, end));
    if (type === 'IHDR' && !addedSrgb) {
      const chunk = new Uint8Array(13);
      const dv = new DataView(chunk.buffer);
      dv.setUint32(0, 1);
      chunk.set([115, 82, 71, 66], 4); // "sRGB"
      chunk[8] = 0; // perceptual
      dv.setUint32(9, crc32(chunk.slice(4, 9)));
      parts.push(chunk);
      addedSrgb = true;
    }
    at = end;
    if (type === 'IEND') break;
  }
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let o = 0;
  for (const p of parts) {
    out.set(p, o);
    o += p.length;
  }
  return out;
}

// The key a finished advertisement is kept under on the phone: everything the picture shows, the photo, and the template and brand versions. When any of
// them changes the key changes, so the picture is made again; opening the Teaching page again with nothing changed reuses the saved one.
export function advertCacheInput(data: AdvertData): string {
  return JSON.stringify({ t: TEMPLATE_VERSION, b: BRAND_VERSION, d: data });
}
