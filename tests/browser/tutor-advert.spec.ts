import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { build } from 'esbuild';
import type { Page } from '@playwright/test';
import { test, expect } from './fixtures';
import { walkWorld, json } from './walk-world';
import { gotoTeaching } from './teaching';
import { ADVERT_CASES, ADVERT_SHOT_CASES } from '../../scripts/dev/tutor-advert-cases';

// THE TUTOR ADVERTISEMENT REALLY DRAWN (V2, CEO's brief of 11 Dec 2026). The advertisement code is bundled on its own and run in each browser with its real fonts;
// every piece of text the canvas is asked to draw is noted with where it lands. Checked for the CEO's six kinds of tutor and Amira: a 1080 x 1920 opaque PNG
// marked sRGB, every word inside WhatsApp's safe area (x 64-1016, y 160-1720), no text over other text, the page address once, every subject either on a card or
// counted in the "+ N more" line, no price, and the colour split measured. On the Teaching page: the panel shows the finished PNG and its four controls.
// ADVERT_SHOTS=<folder> saves each picture at full size and as a phone sees it in a chat (360 px wide). ADVERT_ODI_PAGE=<file> uses the public page answer saved
// in that file (public_tutor_page JSON, with the approved photo) for Odirile's picture instead of a drawn stand-in photo.
const SHOTS = process.env.ADVERT_SHOTS;
const ODI_PAGE = process.env.ADVERT_ODI_PAGE;

let bundle = '';
test.beforeAll(async () => {
  const out = await build({
    stdin: {
      contents: "import * as draw from './src/lib/tutorAdvertDraw'; import * as core from './src/lib/tutorAdvert'; import { parsePublicPage } from './src/lib/publicTutorPage'; window.ad = { ...core, ...draw, parsePublicPage };",
      resolveDir: '.',
      loader: 'ts',
    },
    bundle: true,
    format: 'esm',
    write: false,
    jsx: 'automatic',
    define: { 'process.env.NODE_ENV': '"production"' },
  });
  bundle = out.outputFiles[0].text;
});

async function open(page: Page) {
  await page.route('**/__advert', (r) => r.fulfill({ contentType: 'text/html', body: '<!doctype html><meta charset="utf-8"><body><script type="module" src="/__advert.js"></script>' }));
  await page.route('**/__advert.js', (r) => r.fulfill({ contentType: 'text/javascript; charset=utf-8', body: bundle }));
  await page.goto('/__advert');
  await page.waitForFunction(() => 'ad' in window);
}

interface Drawn { text: string; x0: number; x1: number; y0: number; y1: number }
interface Result {
  texts: Drawn[];
  png: string;
  width: number;
  height: number;
  opaque: boolean;
  srgb: boolean;
  chunks: string[];
  split: { navy: number; cream: number; green: number; other: number };
  preset: string;
  steps: string[];
  shown: number;
  omitted: number;
  marks: number;
}

// a drawn head and shoulders, not a real person, as a 512 px JPEG like an approved photo
async function standInPhoto(page: Page): Promise<string> {
  return page.evaluate(() => {
    const p = Object.assign(document.createElement('canvas'), { width: 512, height: 512 });
    const c = p.getContext('2d')!;
    c.fillStyle = '#d9e2ea'; c.fillRect(0, 0, 512, 512);
    c.fillStyle = '#1f3a5f'; c.beginPath(); c.ellipse(256, 520, 220, 200, 0, 0, Math.PI * 2); c.fill();
    c.fillStyle = '#8a5a3b'; c.fillRect(226, 300, 60, 70);
    c.beginPath(); c.ellipse(256, 220, 96, 116, 0, 0, Math.PI * 2); c.fill();
    c.fillStyle = '#241610'; c.beginPath(); c.ellipse(256, 150, 112, 76, 0, Math.PI, Math.PI * 2); c.fill();
    return p.toDataURL('image/jpeg', 0.9);
  });
}

async function drawCase(page: Page, raw: unknown): Promise<Result> {
  return page.evaluate(async (input) => {
    const ad = (window as any).ad;
    const data = ad.advertData(input);
    const texts: Drawn[] = [];
    let marks = 0;
    const proto = CanvasRenderingContext2D.prototype;
    const fill = proto.fillText;
    const image = proto.drawImage;
    proto.fillText = function (this: CanvasRenderingContext2D, t: string, x: number, y: number) {
      const w = this.measureText(t).width;
      const size = Number(/(\d+(?:\.\d+)?)px/.exec(this.font)![1]);
      const x0 = this.textAlign === 'center' ? x - w / 2 : x;
      texts.push({ text: t, x0, x1: x0 + w, y0: y - size / 2, y1: y + size / 2 });
      fill.call(this, t, x, y);
    };
    proto.drawImage = function (this: CanvasRenderingContext2D, ...args: unknown[]) {
      if (args[0] instanceof HTMLImageElement && args[0].src.endsWith('/logo-mark.webp')) marks += 1;
      (image as (...a: unknown[]) => void).apply(this, args);
    } as typeof image;
    const canvas = document.createElement('canvas');
    const l = await ad.drawAdvert(canvas, data);
    proto.fillText = fill;
    proto.drawImage = image;
    const blob: Blob = await ad.advertPng(canvas);
    const bytes = new Uint8Array(await blob.arrayBuffer());
    const chunks: string[] = [];
    const view = new DataView(bytes.buffer);
    for (let at = 8; at + 12 <= bytes.length;) {
      const len = view.getUint32(at);
      chunks.push(String.fromCharCode(...bytes.slice(at + 4, at + 8)));
      at += 12 + len;
    }
    // the picture read back from the PNG file itself
    const img = new Image();
    img.src = URL.createObjectURL(blob);
    await img.decode();
    const back = Object.assign(document.createElement('canvas'), { width: img.naturalWidth, height: img.naturalHeight });
    const bc = back.getContext('2d')!;
    bc.drawImage(img, 0, 0);
    const px = bc.getImageData(0, 0, back.width, back.height).data;
    let opaque = true;
    const split = { navy: 0, cream: 0, green: 0, other: 0 };
    for (let i = 0; i < px.length; i += 4) {
      if (px[i + 3] !== 255) opaque = false;
      const [r, g, b] = [px[i], px[i + 1], px[i + 2]];
      const lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      if (g > r + 25 && g > b + 10 && lum < 170) split.green += 1;
      else if (lum > 200) split.cream += 1; // cream page and white cards
      else if (lum < 90) split.navy += 1; // navy and the darkened banner
      else split.other += 1;
    }
    const total = back.width * back.height;
    for (const k of Object.keys(split) as (keyof typeof split)[]) split[k] = Math.round((split[k] / total) * 1000) / 10;
    const reader = new FileReader();
    const png: string = await new Promise((ok) => { reader.onload = () => ok(String(reader.result)); reader.readAsDataURL(blob); });
    return {
      texts, png, width: img.naturalWidth, height: img.naturalHeight, opaque, srgb: chunks[1] === 'sRGB', chunks, split,
      preset: l.preset, steps: l.steps, shown: l.shown, omitted: l.omittedSubjects, marks,
    };
  }, raw);
}

const squash = (t: string) => t.replace(/\s+/g, '');

const save = async (page: Page, name: string, png: string) => {
  if (!SHOTS) return;
  mkdirSync(SHOTS, { recursive: true });
  writeFileSync(`${SHOTS}/${name}.png`, Buffer.from(png.split(',')[1], 'base64'));
  // as a phone shows it in a chat: 360 px wide
  await page.setViewportSize({ width: 360, height: 640 });
  await page.setContent(`<body style="margin:0;background:#fff"><img id="i" src="${png}" style="width:360px;display:block"></body>`);
  await page.waitForFunction(() => (document.getElementById('i') as HTMLImageElement).complete);
  await page.locator('#i').screenshot({ path: `${SHOTS}/${name}-360.png` });
};

// The public page answer as the database gives it, for one of the sample tutors.
const asAnswer = (c: (typeof ADVERT_CASES)[keyof typeof ADVERT_CASES], photo: string | null) => ({
  code: c.code, first_name: c.firstName, level_id: c.levelId, level_name: c.levelName, price: c.price, currency: c.currency, tier_line: c.tierLine,
  basis: c.basis, discount: c.discount, hours: c.hours, taking_requests: c.takingRequests, books_on_confirm: c.booksOnConfirm, plans: c.plans, photo,
  subjects: c.subjects.map((s) => ({ subject: s.subject, min_grade: s.minGrade, max_grade: s.maxGrade })),
});

for (const id of ADVERT_SHOT_CASES) {
  test(`tutor advertisement: ${id}`, async ({ page, problems }, info) => {
    test.skip(!['chromium', 'phone-android', 'webkit', 'firefox', 'phone-iphone'].includes(info.project.name));
    await open(page);
    const c = ADVERT_CASES[id];
    let answer: unknown = asAnswer(c, id === 'odirile' || id === 'longEverything' || id === 'sixGroups' ? await standInPhoto(page) : null);
    if (id === 'odirile' && ODI_PAGE) answer = JSON.parse(readFileSync(ODI_PAGE, 'utf8'));
    const pageData = await page.evaluate((a) => (window as any).ad.parsePublicPage(a), answer);
    expect(pageData, 'the answer reads as a public page').not.toBeNull();
    const r = await drawCase(page, pageData);
    console.log(`${info.project.name} ${id}: ${r.preset}${r.steps.length ? ` + ${r.steps.length} adjustments` : ''}, ${r.shown} cards${r.omitted ? `, ${r.omitted} more on the profile` : ''}; colours: navy ${r.split.navy}%, cream/white ${r.split.cream}%, green ${r.split.green}%, other ${r.split.other}%`);
    await save(page, `${info.project.name}-${id}`, r.png);

    expect([r.width, r.height]).toEqual([1080, 1920]);
    expect(r.opaque, 'every pixel opaque').toBe(true);
    expect(r.srgb, 'marked sRGB').toBe(true);
    expect(r.chunks.filter((k) => !['IHDR', 'sRGB', 'IDAT', 'IEND'].includes(k)), 'no other information in the file').toEqual([]);
    expect(r.marks, 'the logo mark is drawn once').toBe(1);

    const address = `tutorlage.com/t/${c.code}`;
    expect(r.texts.filter((t) => t.text === address), 'the page address once, its code as it is').toHaveLength(1);
    for (const t of r.texts) {
      expect(t.x0, `${t.text} inside the safe area`).toBeGreaterThanOrEqual(64 - 0.5);
      expect(t.x1, `${t.text} inside the safe area`).toBeLessThanOrEqual(1016 + 0.5);
      expect(t.y0, `${t.text} inside the safe area`).toBeGreaterThanOrEqual(160 - 0.5);
      expect(t.y1, `${t.text} inside the safe area`).toBeLessThanOrEqual(1720 + 0.5);
    }
    // the initial is drawn over the photo circle, which holds nothing else
    const over = r.texts.flatMap((a, i) => r.texts.slice(i + 1).filter((b) => a.x0 < b.x1 - 1 && b.x0 < a.x1 - 1 && a.y0 < b.y1 - 2 && b.y0 < a.y1 - 2).map((b) => `${a.text} / ${b.text}`));
    expect(over, 'no text over other text').toEqual([]);
    const all = squash(r.texts.map((t) => t.text).join(''));
    expect(all).toContain(squash(c.firstName.replace(/(^|-)(\p{L})/gu, (_m, a: string, b: string) => a + b.toUpperCase())));
    expect(all).toContain('Tutorlage');
    expect(all).toContain(squash('Learning without limits'));
    expect(all).toContain(squash('Extra support for your learning journey.'));
    expect(all, 'no price').not.toMatch(/R\s?280|280|ZAR/);
    expect(all, 'no gendered word').not.toMatch(/\b(she|her|he|his|him)\b/i);
    const expected = await page.evaluate((p) => (window as any).ad.advertData(p).groups.map((g: { title: string; subjectCount: number }) => [g.title, g.subjectCount]), pageData);
    let missing = 0;
    for (const [title, n] of expected as [string, number][]) {
      if (!all.includes(squash(title))) missing += n;
    }
    expect(missing, 'subjects not on a card are counted in the "+ N more" line').toBe(r.omitted);
    if (r.omitted) expect(all).toContain(squash(`+ ${r.omitted} more subject${r.omitted === 1 ? '' : 's'} on the profile`));
    expect(problems.pageErrors).toEqual([]);
  });
}

test('the same page gives the same picture, and a change to it gives a new one', async ({ page }, info) => {
  test.skip(info.project.name !== 'chromium');
  await open(page);
  const out = await page.evaluate(async (c) => {
    const ad = (window as any).ad;
    const data = ad.advertData(c);
    const first = await ad.advertFor(data);
    const again = await ad.advertFor(data);
    const changed = await ad.advertFor({ ...data, groups: data.groups.slice(1) });
    return { first: first.fromCache, again: again.fromCache, changed: changed.fromCache, same: (await first.png.arrayBuffer()).byteLength === (await again.png.arrayBuffer()).byteLength };
  }, ADVERT_CASES.amira);
  expect(out).toEqual({ first: false, again: true, changed: false, same: true });
});

// On the Teaching page: the finished picture as the preview, its four controls, and the caption box as tall as its words; a narrow phone and the CEO's window.
for (const [width, height] of [[360, 640], [1280, 585], [1920, 1080]] as const) {
  test(`the advertisement panel on the Teaching page, ${width} x ${height}`, async ({ page }, info) => {
    test.skip(info.project.name !== 'chromium');
    await page.setViewportSize({ width, height });
    await walkWorld(page, 'tutor', {});
    await page.route(/rpc\/my_weekly_post/, (r) => (r.request().method() === 'OPTIONS' ? r.fallback() : r.fulfill(json({ week: 2, lessons: 0 }))));
    await gotoTeaching(page, { tab: 'profile-verification' });
    const panel = page.getByTestId('tutor-advert');
    const img = panel.getByTestId('tutor-advert-preview');
    await expect(img).toBeVisible({ timeout: 30_000 });
    expect(await img.evaluate((e: HTMLImageElement) => [e.naturalWidth, e.naturalHeight])).toEqual([1080, 1920]);
    for (const name of ['Download advertisement', 'Copy profile link', 'Copy caption']) await expect(panel.getByRole('button', { name })).toBeVisible();
    await expect(panel.getByText('Your personalised advertisement')).toBeVisible();
    const box = panel.locator('textarea');
    expect(await box.evaluate((e) => e.scrollHeight - e.clientHeight)).toBeLessThanOrEqual(1);
    expect(await box.inputValue()).toMatch(/https:\/\/tutorlage\.com\/t\/\S+/);
    const [download] = await Promise.all([page.waitForEvent('download'), panel.getByRole('button', { name: 'Download advertisement' }).click()]);
    expect(download.suggestedFilename()).toMatch(/^tutorlage-[a-z0-9-]+-advertisement\.png$/);
    if (SHOTS) {
      mkdirSync(SHOTS, { recursive: true });
      await panel.scrollIntoViewIfNeeded();
      await page.screenshot({ path: `${SHOTS}/teaching-panel-${width}x${height}.png` });
    }
  });
}
