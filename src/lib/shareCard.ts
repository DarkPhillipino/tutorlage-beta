// The share card (CEO, 7 Dec 2026, after a redesign review): a 9:16 picture a tutor posts on a WhatsApp status, and the caption that goes with it.
// What is on it, top to bottom: the logo mark and TUTORLAGE, the tutor's face (a photo, or the initial), "MEET {NAME}", "Online Tutor | Grades X–Y",
// SUBJECTS & GRADES, one cream box per grade range, "Looking for extra academic support?", a "View {Name}'s profile and book" button shape and the page address.
// The address on the picture replaces the 24 Nov "no link on the picture" rule. Still never: a QR code, a price, earnings, a surname, a contact detail or a campus.
// No gendered words: the tutor is named. WhatsApp lays the caption over the foot of a status, so everything but the address and the decoration ends above SAFE_BOTTOM.
// A subject or a name is never cut off: the type, then the face, gets smaller, and from five grade ranges the boxes may go in two columns.
// Pure text and layout helpers live here (tested); the drawing needs a canvas and is only reached from the lazy ShareCard component on the Teach screen.
// A picked photo is read, cropped and drawn on the tutor's own phone and never uploaded, stored or sent (PM line 69).
import { capitaliseName, gradesInWords, profileLink, type PublicPageSubject } from './publicTutorPage';
import { BRAND_MARK_URL, SLOGAN } from './brandMark';

export const CARD_W = 1080;
export const CARD_H = 1920;
export const SAFE_BOTTOM = 1600;

// Capitalise the first letter of each part of a first name ("odirile" -> "Odirile", "mary-ann" -> "Mary-Ann"); the rest is left as typed.
export const nameForCard = capitaliseName;

// "Grade 8" -> 8, "Grade R" -> 0, anything else -> null
function gradeNumber(g: string): number | null {
  const m = /^Grade\s+(R|[1-9]|1[0-2])$/i.exec(g.trim());
  if (!m) return null;
  return m[1].toUpperCase() === 'R' ? 0 : Number(m[1]);
}
const gradeWord = (n: number): string => (n === 0 ? 'R' : String(n));

// "Grades 4–12", "Grade 5" (one grade), or the plain words when an end is not a school grade.
export function gradeSpan(min: string, max: string): string {
  const lo = gradeNumber(min);
  const hi = gradeNumber(max);
  if (lo === null || hi === null) return gradesInWords(min, max);
  return lo === hi ? `Grade ${gradeWord(lo)}` : `Grades ${gradeWord(lo)}–${gradeWord(hi)}`;
}

// The line under the name: the lowest to the highest grade across every subject; plain "Online Tutor" when an end is not a school grade.
export function tutorLine(subjects: PublicPageSubject[]): string {
  const ends = subjects.flatMap((s) => [gradeNumber(s.minGrade), gradeNumber(s.maxGrade)]);
  const grades = ends.filter((e): e is number => e !== null);
  if (grades.length === 0 || grades.length !== ends.length) return 'Online Tutor';
  const lo = Math.min(...grades);
  const hi = Math.max(...grades);
  return `Online Tutor | ${lo === hi ? `Grade ${gradeWord(lo)}` : `Grades ${gradeWord(lo)}–${gradeWord(hi)}`}`;
}

export interface GradeGroup { range: string; subjects: string[] }

const isEnglishHome = (n: string) => /^english\b.*\bhome language\b/i.test(n);
const isEnglishFal = (n: string) => /^english\b.*\bfirst additional language\b/i.test(n);

// Subjects grouped by grade range, widest range first, subjects that share a range in one group. When both English subjects share a range they are
// written once. Only the subjects and ranges the public page returns: nothing is invented.
export const ENGLISH_BOTH = 'English (Home Language & First Additional Language)';

export function groupByGradeRange(subjects: PublicPageSubject[]): GradeGroup[] {
  const groups: { range: string; width: number; min: number; subjects: string[] }[] = [];
  for (const s of subjects) {
    const name = s.subject.trim();
    if (!name) continue;
    const range = gradeSpan(s.minGrade, s.maxGrade);
    let g = groups.find((x) => x.range === range);
    if (!g) {
      const lo = gradeNumber(s.minGrade);
      const hi = gradeNumber(s.maxGrade);
      g = { range, width: lo !== null && hi !== null ? hi - lo : 99, min: lo ?? -1, subjects: [] };
      groups.push(g);
    }
    if (!g.subjects.some((x) => x.toLowerCase() === name.toLowerCase())) g.subjects.push(name);
  }
  for (const g of groups) {
    const h = g.subjects.findIndex(isEnglishHome);
    const f = g.subjects.findIndex(isEnglishFal);
    if (h >= 0 && f >= 0) {
      const first = Math.min(h, f);
      g.subjects = g.subjects.filter((_n, i) => i !== h && i !== f);
      g.subjects.splice(first, 0, ENGLISH_BOTH);
    }
  }
  groups.sort((a, b) => b.width - a.width || a.min - b.min);
  return groups.map((g) => ({ range: g.range, subjects: g.subjects }));
}

export type SubjectIcon = 'book' | 'flask' | 'calculator' | 'globe';

// The icon of a box goes by its first subject. Languages and anything else not named here are a book.
export function subjectIcon(subject: string): SubjectIcon {
  if (/geograph|histor|social science/i.test(subject)) return 'globe';
  if (/math/i.test(subject)) return 'calculator';
  if (/(natural|physical|life|agricultural|marine|computer) science|physics|chemistry|biology/i.test(subject)) return 'flask';
  return 'book';
}

// The launch caption (CEO, 7 Dec 2026): one line per grade range, then the page address on its own line (WhatsApp makes it tappable).
export function launchCaption(firstName: string, subjects: PublicPageSubject[], link: string): string {
  const lines = groupByGradeRange(subjects).map((g) => `- ${g.subjects.join(', ')}, ${g.range.replace('–', '-')}`);
  return [
    'Looking for extra academic support?',
    `I'm ${nameForCard(firstName)}, an online tutor on Tutorlage.`,
    '',
    'I tutor:',
    ...lines,
    '',
    'View my profile and book a lesson:',
    link,
    '',
    'Know a parent or learner who could benefit? Please reshare this post.',
  ].join('\n');
}

export const PHOTO_ADVICE = 'A photo of just you, shoulders up, in daylight, with a warm smile. No school or campus badges, no logos, no other people, no writing in the picture.';

export const SHARE_CARD_COPY = {
  heading: 'Your share card',
  how: 'Tap Share my profile to post this picture on your WhatsApp status. Your page address is on the picture and in the caption, where people can tap it. Change the words as you like.',
  privacyLine: 'Before you post, check in WhatsApp status privacy that people can reshare your status.',
  photoHeading: 'Your photo (optional)',
  photoAdvice: PHOTO_ADVICE,
  photoStays: 'Your photo stays on your phone. It is only drawn onto your card here; it is not uploaded or saved anywhere.',
  photoTake: 'Take a photo',
  photoChoose: 'Choose a photo',
  photoRemove: 'Remove my photo',
  photoFailed: 'Could not use that picture. Please choose a JPG, PNG or WebP photo.',
  download: 'Save the card',
  share: 'Share my profile',
  copyCaption: 'Copy the caption',
  copied: 'Copied',
  captionLabel: 'Caption',
  making: 'Making your card…',
  weeklyHeading: 'Your weekly post',
  weeklyHow: 'Made from your real numbers: the lessons you completed in the last 7 days. Post it on your WhatsApp status and change the words as you like.',
  failed: 'Could not make the card on this phone. You can still copy your link above.',
  alt: 'Your share card: Tutorlage, your face if you added a photo, your first name, your subjects and grades, and your page address.',
  weeklyAlt: 'Your weekly post: Tutorlage, your face if you added a photo, your first name, your lessons this week and your page address.',
} as const;

// The words on the picture besides the name, the subjects and the address.
export const CARD_WORDS = {
  brand: 'TUTORLAGE',
  slogan: SLOGAN,
  meet: 'MEET',
  pill: 'SUBJECTS & GRADES',
  question: 'Looking for extra academic support?',
  button: (name: string) => `View ${name}’s profile and book`,
} as const;

export const cardAddress = (code: string): string => profileLink(code).replace(/^https?:\/\//, '');

// ---- layout (pure: it only needs to be told how wide a piece of text is) -----------------------------------------------------------------------------------
export type TextMeasure = (text: string, size: number, weight: number) => number;

export function wrap(measure: TextMeasure, text: string, size: number, weight: number, maxWidth: number): string[] {
  const words = text.split(/\s+/).filter(Boolean);
  const lines: string[] = [];
  let cur = '';
  for (const w of words) {
    const t = cur ? `${cur} ${w}` : w;
    if (cur && measure(t, size, weight) > maxWidth) {
      lines.push(cur);
      cur = w;
    } else cur = t;
  }
  if (cur) lines.push(cur);
  return lines;
}

// Subjects joined by a dot; a line breaks between two subjects where it can (the dot is dropped there), inside a subject only when it is longer than a line.
function subjectLines(measure: TextMeasure, subjects: string[], size: number, maxWidth: number): string[] {
  const lines: string[] = [];
  let cur = '';
  for (const subject of subjects) {
    const joined = cur ? `${cur} • ${subject}` : subject;
    if (measure(joined, size, 700) <= maxWidth) {
      cur = joined;
      continue;
    }
    if (cur) lines.push(cur);
    const own = wrap(measure, subject, size, 700, maxWidth);
    cur = own.pop() ?? '';
    lines.push(...own);
  }
  if (cur) lines.push(cur);
  return lines;
}

// The largest size, from `size` down, at which the text is no wider than `maxWidth`.
function fitSize(measure: TextMeasure, text: string, size: number, weight: number, maxWidth: number, floor = 1): number {
  let s = size;
  while (s > floor && measure(text, s, weight) > maxWidth) s -= 1;
  return s;
}

const QUESTION_SIZE = 52;
const BUTTON_X = 64;
const BUTTON_H = 112;
const BUTTON_TOP = SAFE_BOTTOM - 10 - BUTTON_H;
const QUESTION_TOP = BUTTON_TOP - 20 - 62;
const BUTTON_TEXT_X = BUTTON_X + 180;
const BUTTON_TEXT_W = CARD_W - BUTTON_X - 40 - BUTTON_TEXT_X;

export interface CtaLayout { questionTop: number; button: { x: number; y: number; w: number; h: number }; buttonLines: string[]; buttonSize: number }

function ctaLayout(measure: TextMeasure, name: string): CtaLayout {
  const text = CARD_WORDS.button(name);
  let size = fitSize(measure, text, 44, 700, BUTTON_TEXT_W, 36);
  let lines = [text];
  if (measure(text, size, 700) > BUTTON_TEXT_W) {
    size = 38;
    lines = wrap(measure, text, size, 700, BUTTON_TEXT_W);
    while (size > 1 && (lines.length > 2 || lines.some((l) => measure(l, size, 700) > BUTTON_TEXT_W))) {
      size -= 1;
      lines = wrap(measure, text, size, 700, BUTTON_TEXT_W);
    }
  }
  return { questionTop: QUESTION_TOP, button: { x: BUTTON_X, y: BUTTON_TOP, w: CARD_W - BUTTON_X * 2, h: BUTTON_H }, buttonLines: lines, buttonSize: size };
}

export interface CardBox {
  x: number; y: number; w: number; h: number;
  icon: SubjectIcon; iconD: number; edge: number;
  textX: number; textW: number;
  lines: string[]; size: number;
  range: string; rangeSize: number;
}

export interface LaunchLayout extends CtaLayout {
  face: { top: number; d: number };
  name: { top: number; size: number; lines: { meet: string; name: string }[] };
  subtitle: { top: number; text: string };
  ruleY: number;
  pillTop: number;
  scale: number;
  columns: 1 | 2;
  boxes: CardBox[];
  boxesBottom: number;
}

const BOX_X = 48;
const BOX_TOTAL_W = CARD_W - BOX_X * 2;
const FACE_TOP = 158;
const NAME_W = 1000;
const NAME_LH = 1.08;

// "MEET ODIRILE" on one line; a long name gets "MEET" on its own line and the name under it, as large as it fits.
function nameBlock(measure: TextMeasure, name: string): LaunchLayout['name'] {
  const upper = name.toLocaleUpperCase('en-ZA');
  const one = `${CARD_WORDS.meet} ${upper}`;
  const size = fitSize(measure, one, 122, 800, NAME_W, 92);
  if (measure(one, size, 800) <= NAME_W) return { top: 0, size, lines: [{ meet: CARD_WORDS.meet, name: upper }] };
  return { top: 0, size: fitSize(measure, upper, 92, 800, NAME_W), lines: [{ meet: CARD_WORDS.meet, name: '' }, { meet: '', name: upper }] };
}

function boxesAt(measure: TextMeasure, groups: GradeGroup[], scale: number, columns: 1 | 2): { boxes: CardBox[]; height: number; fits: boolean } {
  const gap = Math.round(14 * scale);
  const w = columns === 1 ? BOX_TOTAL_W : Math.floor((BOX_TOTAL_W - gap) / 2);
  const iconD = Math.round((columns === 1 ? 88 : 66) * scale);
  const edge = Math.round((columns === 1 ? 22 : 16) * scale);
  const textX = edge + iconD + Math.round((columns === 1 ? 28 : 16) * scale);
  const textW = w - textX - edge;
  const usual = Math.round(34 * scale);
  const rangeSize = Math.round(32 * scale);
  let fits = true;
  const boxes: CardBox[] = groups.map((g) => {
    let size = usual;
    let lines = subjectLines(measure, g.subjects, size, textW);
    // a line that is only a little too long is written a little smaller rather than broken after its last word
    const whole = g.subjects.join(' • ');
    const smaller = fitSize(measure, whole, usual, 700, textW, Math.round(usual * 0.88));
    if (lines.length > 1 && measure(whole, smaller, 700) <= textW) {
      size = smaller;
      lines = [whole];
    }
    if (lines.some((l) => measure(l, size, 700) > textW) || measure(g.range, rangeSize, 400) > textW) fits = false;
    const textH = lines.length * Math.round(size * 1.2) + Math.round(rangeSize * 1.2);
    return {
      x: 0, y: 0, w, h: Math.max(textH + Math.round(30 * scale), iconD + Math.round(20 * scale)),
      icon: subjectIcon(g.subjects[0]), iconD, edge, textX, textW, lines, size, range: g.range, rangeSize,
    };
  });
  // in rows: one box a row, or two side by side with the same height
  let y = 0;
  for (let i = 0; i < boxes.length; i += columns) {
    const row = boxes.slice(i, i + columns);
    const h = Math.max(...row.map((b) => b.h));
    row.forEach((b, c) => {
      b.x = BOX_X + c * (w + gap) + (row.length < columns ? Math.floor((w + gap) / 2) : 0);
      b.y = y;
      b.h = h;
    });
    y += h + gap;
  }
  return { boxes, height: y - gap, fits };
}

// The sizes tried, best first: [type scale in hundredths, face diameter].
function* sizes(): Generator<[number, number]> {
  for (let s = 135; s >= 100; s -= 5) for (let d = 480; d >= 380; d -= 10) yield [s / 100, d];
  for (let s = 100; s >= 88; s -= 2) for (let d = 420; d >= 320; d -= 10) yield [s / 100, d];
  for (let s = 86; s >= 74; s -= 2) for (let d = 330; d >= 270; d -= 10) yield [s / 100, d];
  // beyond any real list: the type goes on shrinking so that every subject is still drawn
  for (let s = 72; s >= 4; s -= 2) yield [s / 100, 260];
}

export function layoutShareCard(measure: TextMeasure, input: { firstName: string; subjects: PublicPageSubject[] }): LaunchLayout {
  const name = nameForCard(input.firstName) || 'Your tutor';
  const groups = groupByGradeRange(input.subjects);
  const head = nameBlock(measure, name);
  const nameH = head.lines.length * Math.round(head.size * NAME_LH);
  const GAP_NAME = 30;
  const GAP_SUB = 6;
  const SUB_H = 68;
  const GAP_RULE = 14;
  const GAP_PILL = 20;
  const PILL_H = 72;
  const GAP_BOXES = 20;
  // everything between the foot of the face and the first box
  const under = GAP_NAME + nameH + GAP_SUB + SUB_H + GAP_RULE + GAP_PILL + PILL_H + GAP_BOXES;
  const floor = QUESTION_TOP - 20;
  const columnChoices: (1 | 2)[] = groups.length >= 5 ? [1, 2] : [1];

  let chosen = { scale: 0.04, d: 260, columns: columnChoices[columnChoices.length - 1], built: boxesAt(measure, groups, 0.04, columnChoices[columnChoices.length - 1]) };
  search: for (const [scale, d] of sizes()) {
    const room = floor - (FACE_TOP + d + under);
    for (const columns of columnChoices) {
      const built = boxesAt(measure, groups, scale, columns);
      if (!built.fits || built.height > room) continue;
      chosen = { scale, d, columns, built };
      break search;
    }
  }

  // spare room is shared out so a short list does not leave a hole above the question
  const spare = Math.max(0, floor - (FACE_TOP + chosen.d + under + chosen.built.height));
  const step = Math.min(40, Math.floor(spare / 5));
  const faceTop = FACE_TOP + step;
  const nameTop = faceTop + chosen.d + GAP_NAME + step;
  const subtitleTop = nameTop + nameH + GAP_SUB;
  const ruleY = subtitleTop + SUB_H + GAP_RULE;
  const pillTop = ruleY + GAP_PILL + step;
  const boxesTop = pillTop + PILL_H + GAP_BOXES + Math.floor(Math.max(0, spare - step * 3) / 2);
  return {
    ...ctaLayout(measure, name),
    face: { top: faceTop, d: chosen.d },
    name: { ...head, top: nameTop },
    subtitle: { top: subtitleTop, text: tutorLine(input.subjects) },
    ruleY,
    pillTop,
    scale: chosen.scale,
    columns: chosen.columns,
    boxes: chosen.built.boxes.map((b) => ({ ...b, y: b.y + boxesTop })),
    boxesBottom: boxesTop + chosen.built.height,
  };
}

// ---- drawing ---------------------------------------------------------------------------------------------------------------------------------------------
const FONT = 'system-ui, -apple-system, "Segoe UI", Roboto, Arial, sans-serif';
const BG = '#0A4A32';
const BG_LIGHT = '#0F5C3F';
const DEEP = '#063422';
const CREAM = '#F6F1E1';
const LEAF = '#57AD82';
const MINT = '#8FD6B0';
const INK = '#0B3D2A';
const WHITE = '#FFFFFF';

// Line icons from the lucide set the site already uses (24 x 24 drawing space).
const ICONS = {
  book: ['M12 7v14', 'M3 18a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h5a4 4 0 0 1 4 4 4 4 0 0 1 4-4h5a1 1 0 0 1 1 1v13a1 1 0 0 1-1 1h-6a3 3 0 0 0-3 3 3 3 0 0 0-3-3z'],
  flask: ['M14 2v6a2 2 0 0 0 .245.96l5.51 10.08A2 2 0 0 1 18 22H6a2 2 0 0 1-1.755-2.96l5.51-10.08A2 2 0 0 0 10 8V2', 'M6.453 15h11.094', 'M8.5 2h7'],
  calculator: ['M6 2h12a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2z', 'M8 6h8', 'M16 14v4', 'M16 10h.01', 'M12 10h.01', 'M8 10h.01', 'M12 14h.01', 'M8 14h.01', 'M12 18h.01', 'M8 18h.01'],
  globe: ['M2 12a10 10 0 1 0 20 0a10 10 0 1 0-20 0', 'M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20', 'M2 12h20'],
  user: ['M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2', 'M8 7a4 4 0 1 0 8 0a4 4 0 1 0-8 0'],
  cap: ['M21.42 10.922a1 1 0 0 0-.019-1.838L12.83 5.18a2 2 0 0 0-1.66 0L2.6 9.08a1 1 0 0 0 0 1.832l8.57 3.908a2 2 0 0 0 1.66 0z', 'M22 10v6', 'M6 12.5V16a6 3 0 0 0 12 0v-3.5'],
} as const;

function icon(ctx: CanvasRenderingContext2D, name: keyof typeof ICONS, cx: number, cy: number, size: number, color: string, line = 1.8): void {
  ctx.save();
  ctx.translate(cx - size / 2, cy - size / 2);
  ctx.scale(size / 24, size / 24);
  ctx.strokeStyle = color;
  ctx.lineWidth = line;
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';
  for (const d of ICONS[name]) ctx.stroke(new Path2D(d));
  ctx.restore();
}

function rounded(ctx: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number): void {
  const k = Math.min(r, w / 2, h / 2);
  ctx.beginPath();
  ctx.moveTo(x + k, y);
  ctx.arcTo(x + w, y, x + w, y + h, k);
  ctx.arcTo(x + w, y + h, x, y + h, k);
  ctx.arcTo(x, y + h, x, y, k);
  ctx.arcTo(x, y, x + w, y, k);
  ctx.closePath();
}

// Text is placed by the middle of its line, which sits the same on every phone's font.
function write(ctx: CanvasRenderingContext2D, text: string, x: number, middle: number, size: number, weight: number, color: string, align: CanvasTextAlign = 'center'): void {
  ctx.font = `${weight} ${size}px ${FONT}`;
  ctx.fillStyle = color;
  ctx.textAlign = align;
  ctx.textBaseline = 'middle';
  ctx.fillText(text, x, middle);
}

const measureOn = (ctx: CanvasRenderingContext2D): TextMeasure => (text, size, weight) => {
  ctx.font = `${weight} ${size}px ${FONT}`;
  return ctx.measureText(text).width;
};

// Deep green, light curved corners and faint line art of a book and a graduate's cap.
function drawBackground(ctx: CanvasRenderingContext2D, artY: number): void {
  const glow = ctx.createRadialGradient(CARD_W / 2, 620, 80, CARD_W / 2, 620, 1300);
  glow.addColorStop(0, BG_LIGHT);
  glow.addColorStop(1, BG);
  ctx.fillStyle = glow;
  ctx.fillRect(0, 0, CARD_W, CARD_H);
  const shape = (color: string, from: [number, number], curve: [number, number, number, number, number, number], corner: [number, number]) => {
    ctx.beginPath();
    ctx.moveTo(...from);
    ctx.bezierCurveTo(...curve);
    ctx.lineTo(...corner);
    ctx.closePath();
    ctx.fillStyle = color;
    ctx.fill();
  };
  shape(LEAF, [250, 0], [160, 20, 130, 150, 0, 205], [0, 0]);
  shape(CREAM, [185, 0], [120, 14, 95, 105, 0, 146], [0, 0]);
  shape(DEEP, [0, 1690], [170, 1720, 250, 1875, 450, 1920], [0, 1920]);
  shape(LEAF, [1080, 1640], [1040, 1790, 880, 1790, 750, 1920], [1080, 1920]);
  shape(CREAM, [1080, 1722], [1040, 1838, 920, 1838, 830, 1920], [1080, 1920]);
  const art = (name: 'book' | 'cap', x: number, turn: number, size: number) => {
    ctx.save();
    ctx.globalAlpha = 0.32;
    ctx.translate(x, artY);
    ctx.rotate(turn);
    icon(ctx, name, 0, 0, size, LEAF, 1);
    ctx.restore();
  };
  art('book', 132, -0.16, 178);
  art('cap', 948, 0.16, 190);
}

let brandMark: Promise<HTMLImageElement | null> | null = null;
// The logo mark is our own small file. If it cannot be read the card is still made, with the name alone, and it is asked for again next time.
function loadBrandMark(): Promise<HTMLImageElement | null> {
  brandMark ??= new Promise((done) => {
    const img = new Image();
    img.onload = () => done(img);
    img.onerror = () => {
      brandMark = null;
      done(null);
    };
    img.src = BRAND_MARK_URL;
  });
  return brandMark;
}

function drawBrand(ctx: CanvasRenderingContext2D, mark: HTMLImageElement | null): void {
  const size = 50;
  const track = 13;
  const d = 90;
  const space = 24;
  ctx.font = `700 ${size}px ${FONT}`;
  const letters = [...CARD_WORDS.brand].map((ch) => ({ ch, w: ctx.measureText(ch).width }));
  const wordW = letters.reduce((a, l) => a + l.w + track, -track);
  const sloganSize = 32;
  ctx.font = `600 ${sloganSize}px ${FONT}`;
  const blockW = Math.max(wordW, ctx.measureText(CARD_WORDS.slogan).width);
  let x = (CARD_W - blockW - (mark ? d + space : 0)) / 2;
  const middle = 80;
  if (mark) {
    ctx.save();
    ctx.beginPath();
    ctx.arc(x + d / 2, middle, d / 2, 0, Math.PI * 2);
    ctx.clip();
    ctx.drawImage(mark, x, middle - d / 2, d, d);
    ctx.restore();
    x += d + space;
  }
  const centre = x + blockW / 2;
  x = centre - wordW / 2;
  for (const l of letters) {
    write(ctx, l.ch, x, middle - 18, size, 700, WHITE, 'left');
    x += l.w + track;
  }
  write(ctx, CARD_WORDS.slogan, centre, middle + 27, sloganSize, 600, CREAM);
}

export interface CardPhoto { source: CanvasImageSource }

function drawFace(ctx: CanvasRenderingContext2D, top: number, d: number, photo: CardPhoto | null, initial: string): void {
  const r = d / 2;
  const cx = CARD_W / 2;
  const cy = top + r;
  ctx.save();
  ctx.beginPath();
  ctx.arc(cx, cy, r, 0, Math.PI * 2);
  ctx.closePath();
  ctx.fillStyle = CREAM;
  ctx.fill();
  if (photo) {
    ctx.clip();
    ctx.drawImage(photo.source, cx - r, cy - r, d, d);
  } else write(ctx, initial, cx, cy + d * 0.03, Math.round(d * 0.5), 700, BG);
  ctx.restore();
  ctx.beginPath();
  ctx.arc(cx, cy, r + 5, 0, Math.PI * 2);
  ctx.strokeStyle = CREAM;
  ctx.lineWidth = 10;
  ctx.stroke();
}

// The question, the button shape and the page address: the foot of both cards. Only the address sits below SAFE_BOTTOM.
function drawCta(ctx: CanvasRenderingContext2D, cta: CtaLayout, address: string): void {
  const measure = measureOn(ctx);
  write(ctx, CARD_WORDS.question, CARD_W / 2, cta.questionTop + 31, fitSize(measure, CARD_WORDS.question, QUESTION_SIZE, 700, 1000), 700, WHITE);

  const b = cta.button;
  rounded(ctx, b.x, b.y, b.w, b.h, b.h / 2);
  ctx.fillStyle = CREAM;
  ctx.fill();
  const middle = b.y + b.h / 2;
  icon(ctx, 'user', b.x + 86, middle, 60, INK, 2);
  ctx.fillStyle = LEAF;
  ctx.fillRect(b.x + 146, middle - 34, 3, 68);
  const lh = Math.round(cta.buttonSize * 1.15);
  cta.buttonLines.forEach((line, i) => write(ctx, line, BUTTON_TEXT_X + BUTTON_TEXT_W / 2, middle + (i - (cta.buttonLines.length - 1) / 2) * lh, cta.buttonSize, 700, INK));

  const size = fitSize(measure, address, 44, 700, 820);
  const w = measure(address, size, 700) + 150;
  const x = (CARD_W - w) / 2;
  const y = SAFE_BOTTOM + 28;
  rounded(ctx, x, y, w, 88, 44);
  ctx.fillStyle = DEEP;
  ctx.fill();
  ctx.strokeStyle = CREAM;
  ctx.lineWidth = 4;
  ctx.stroke();
  icon(ctx, 'globe', x + 60, y + 44, 46, CREAM, 1.8);
  write(ctx, address, x + 104, y + 46, size, 700, WHITE, 'left');
}

function context(canvas: HTMLCanvasElement): CanvasRenderingContext2D {
  canvas.width = CARD_W;
  canvas.height = CARD_H;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('no canvas');
  return ctx;
}

const initialOf = (name: string): string => ([...name][0] ?? 'T').toLocaleUpperCase('en-ZA');

// Draws the share card on a canvas of CARD_W x CARD_H. Nothing is sent anywhere. Returns the layout it used (for the checks).
export async function drawShareCard(
  canvas: HTMLCanvasElement,
  input: { firstName: string; code: string; subjects: PublicPageSubject[]; photo?: CardPhoto | null },
): Promise<LaunchLayout> {
  const mark = await loadBrandMark();
  const ctx = context(canvas);
  const name = nameForCard(input.firstName) || 'Your tutor';
  const layout = layoutShareCard(measureOn(ctx), input);

  drawBackground(ctx, layout.face.top + layout.face.d * 0.52);
  drawBrand(ctx, mark);
  drawFace(ctx, layout.face.top, layout.face.d, input.photo ?? null, initialOf(name));

  const lineH = Math.round(layout.name.size * NAME_LH);
  layout.name.lines.forEach((line, i) => {
    const middle = layout.name.top + lineH * i + lineH / 2;
    ctx.font = `800 ${layout.name.size}px ${FONT}`;
    const meetW = line.meet ? ctx.measureText(line.name ? `${line.meet} ` : line.meet).width : 0;
    const nameW = line.name ? ctx.measureText(line.name).width : 0;
    const x = (CARD_W - meetW - nameW) / 2;
    if (line.meet) write(ctx, line.meet, x, middle, layout.name.size, 800, WHITE, 'left');
    if (line.name) write(ctx, line.name, x + meetW, middle, layout.name.size, 800, CREAM, 'left');
  });
  write(ctx, layout.subtitle.text, CARD_W / 2, layout.subtitle.top + 34, fitSize(measureOn(ctx), layout.subtitle.text, 56, 600, 1000), 600, WHITE);
  ctx.fillStyle = LEAF;
  ctx.globalAlpha = 0.6;
  ctx.fillRect(60, layout.ruleY, CARD_W - 120, 3);
  ctx.globalAlpha = 1;

  ctx.font = `800 44px ${FONT}`;
  const pillW = ctx.measureText(CARD_WORDS.pill).width + 96;
  rounded(ctx, (CARD_W - pillW) / 2, layout.pillTop, pillW, 72, 36);
  ctx.fillStyle = DEEP;
  ctx.fill();
  write(ctx, CARD_WORDS.pill, CARD_W / 2, layout.pillTop + 38, 44, 800, CREAM);

  for (const box of layout.boxes) {
    rounded(ctx, box.x, box.y, box.w, box.h, Math.round(34 * layout.scale));
    ctx.fillStyle = CREAM;
    ctx.fill();
    const cx = box.x + box.edge + box.iconD / 2;
    const cy = box.y + box.h / 2;
    ctx.beginPath();
    ctx.arc(cx, cy, box.iconD / 2, 0, Math.PI * 2);
    ctx.fillStyle = BG;
    ctx.fill();
    icon(ctx, box.icon, cx, cy, box.iconD * 0.6, CREAM, 1.8);
    const subjectH = Math.round(box.size * 1.2);
    const rangeH = Math.round(box.rangeSize * 1.2);
    let y = box.y + (box.h - subjectH * box.lines.length - rangeH) / 2;
    for (const line of box.lines) {
      write(ctx, line, box.x + box.textX, y + subjectH / 2, box.size, 700, INK, 'left');
      y += subjectH;
    }
    write(ctx, box.range, box.x + box.textX, y + rangeH / 2, box.rangeSize, 400, INK, 'left');
  }

  drawCta(ctx, layout, cardAddress(input.code));
  return layout;
}

// ---- The weekly card (JOB WEEKLY): REAL numbers, counts only; same frame and rules as the share card ----------------------------------------------------------
// Lessons COMPLETED in the last 7 days (the database counts them; never scheduled, never invented). No price, earnings, learner or family detail.
export interface WeeklyPost { week: number; lessons: number }

export function parseWeeklyPost(data: unknown): WeeklyPost | null {
  if (!data || typeof data !== 'object') return null;
  const d = data as Record<string, unknown>;
  const week = Number(d.week);
  const lessons = Number(d.lessons);
  if (!Number.isInteger(week) || week < 1 || !Number.isInteger(lessons) || lessons < 0) return null;
  return { week, lessons };
}

export function lessonsWord(n: number): string {
  return n === 1 ? '1 lesson' : `${n} lessons`;
}

// The CEO's weekly words; the page address is on its own line.
export function weeklyCaption(post: WeeklyPost, link: string): string {
  if (post.lessons >= 1) {
    return `Week ${post.week}: I taught ${lessonsWord(post.lessons)}. Thank you to the families who trusted me. Know a parent looking for a tutor? Please reshare this post.\n${link}`;
  }
  return `Thank you to everyone who has supported me so far. I'm still looking for my first families. Please help me reach them by resharing this post, it would be greatly appreciated.\n${link}`;
}

export interface Row { text: string; size: number; weight: number; color: string; mt: number; lh: number }

export function weeklyRows(name: string, post: WeeklyPost): Row[] {
  const rows: Row[] = [
    { text: name, size: 104, weight: 800, color: CREAM, mt: 0, lh: 1.15 },
    { text: `Week ${post.week}`, size: 56, weight: 700, color: MINT, mt: 8, lh: 1.2 },
  ];
  if (post.lessons >= 1) {
    rows.push({ text: String(post.lessons), size: 240, weight: 800, color: WHITE, mt: 14, lh: 0.96 });
    rows.push({ text: post.lessons === 1 ? 'lesson taught this week' : 'lessons taught this week', size: 54, weight: 600, color: CREAM, mt: 8, lh: 1.2 });
    rows.push({ text: 'Thank you to the families who trusted me', size: 44, weight: 400, color: WHITE, mt: 30, lh: 1.3 });
  } else {
    rows.push({ text: 'Thank you', size: 92, weight: 800, color: WHITE, mt: 30, lh: 1.15 });
    rows.push({ text: "to everyone who has supported me. I'm still looking for my first families. Please reshare this post.", size: 48, weight: 400, color: CREAM, mt: 20, lh: 1.3 });
  }
  return rows;
}

const WEEKLY_W = 940;

export interface WeeklyLayout extends CtaLayout {
  face: { top: number; d: number };
  rows: { row: Row; lines: string[]; size: number }[];
  rowsTop: number;
  rowsBottom: number;
}

export function layoutWeeklyCard(measure: TextMeasure, input: { firstName: string; post: WeeklyPost }): WeeklyLayout {
  const name = nameForCard(input.firstName) || 'Your tutor';
  // the name is never cut off: a long one is written smaller
  const rows = weeklyRows(name, input.post).map((row, i) => {
    const size = i === 0 ? fitSize(measure, row.text, row.size, row.weight, WEEKLY_W) : row.size;
    return { row, size, lines: i === 0 ? [row.text] : wrap(measure, row.text, size, row.weight, WEEKLY_W) };
  });
  const height = rows.reduce((a, r, i) => a + (i ? r.row.mt : 0) + r.lines.length * Math.round(r.size * r.row.lh), 0);
  const floor = QUESTION_TOP - 30;
  const d = Math.max(260, Math.min(460, floor - FACE_TOP - 40 - height));
  const spare = Math.max(0, floor - FACE_TOP - d - 40 - height);
  const faceTop = FACE_TOP + Math.floor(spare / 3);
  const rowsTop = faceTop + d + 40 + Math.floor(spare / 3);
  return { ...ctaLayout(measure, name), face: { top: faceTop, d }, rows, rowsTop, rowsBottom: rowsTop + height };
}

export async function drawWeeklyCard(
  canvas: HTMLCanvasElement,
  input: { firstName: string; code: string; post: WeeklyPost; photo?: CardPhoto | null },
): Promise<WeeklyLayout> {
  const mark = await loadBrandMark();
  const ctx = context(canvas);
  const name = nameForCard(input.firstName) || 'Your tutor';
  const layout = layoutWeeklyCard(measureOn(ctx), input);
  drawBackground(ctx, layout.face.top + layout.face.d * 0.52);
  drawBrand(ctx, mark);
  drawFace(ctx, layout.face.top, layout.face.d, input.photo ?? null, initialOf(name));
  let y = layout.rowsTop;
  layout.rows.forEach((r, i) => {
    if (i) y += r.row.mt;
    const step = Math.round(r.size * r.row.lh);
    for (const line of r.lines) {
      write(ctx, line, CARD_W / 2, y + step / 2, r.size, r.row.weight, r.row.color);
      y += step;
    }
  });
  drawCta(ctx, layout, cardAddress(input.code));
  return layout;
}

export function canvasToPng(canvas: HTMLCanvasElement): Promise<Blob> {
  return new Promise((resolve, reject) => {
    canvas.toBlob((b) => (b ? resolve(b) : reject(new Error('no picture'))), 'image/png');
  });
}

// ---- the photo: read, cropped to a square (the circle is drawn on the card) and kept in memory only ----------------------------------------------------------
const PHOTO_SIZE = 720;

// Turns the picture picked into a square canvas (centred across, a little above the middle so a face stays in), turned the right way up. Never uploaded.
export async function preparePhoto(file: File): Promise<CardPhoto> {
  if (!/^image\//.test(file.type)) throw new Error('not a picture');
  let bitmap: ImageBitmap | HTMLImageElement;
  let w: number;
  let h: number;
  if (typeof createImageBitmap === 'function') {
    const b = await createImageBitmap(file, { imageOrientation: 'from-image' });
    bitmap = b;
    w = b.width;
    h = b.height;
  } else {
    const url = URL.createObjectURL(file);
    try {
      const img = new Image();
      await new Promise<void>((ok, bad) => {
        img.onload = () => ok();
        img.onerror = () => bad(new Error('bad picture'));
        img.src = url;
      });
      bitmap = img;
      w = img.naturalWidth;
      h = img.naturalHeight;
    } finally {
      URL.revokeObjectURL(url);
    }
  }
  if (!w || !h) throw new Error('empty picture');
  const side = Math.min(w, h);
  const sx = Math.round((w - side) / 2);
  const sy = Math.round((h - side) * 0.3);
  const c = document.createElement('canvas');
  c.width = PHOTO_SIZE;
  c.height = PHOTO_SIZE;
  const cx = c.getContext('2d');
  if (!cx) throw new Error('no canvas');
  cx.drawImage(bitmap, sx, sy, side, side, 0, 0, PHOTO_SIZE, PHOTO_SIZE);
  if ('close' in bitmap) (bitmap as ImageBitmap).close();
  return { source: c };
}

// The approved profile photo (a small JPEG data address from the public page answer) as a card photo: already a square, drawn into the circle. Read on the phone.
export function photoFromDataUri(uri: string): Promise<CardPhoto> {
  return new Promise((ok, bad) => {
    const img = new Image();
    img.onload = () => ok({ source: img });
    img.onerror = () => bad(new Error('bad picture'));
    img.src = uri;
  });
}
