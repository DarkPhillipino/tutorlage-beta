import { mkdirSync, writeFileSync } from 'node:fs';
import { gotoTeaching } from './teaching';
import { build } from 'esbuild';
import type { Page } from '@playwright/test';
import { test, expect } from './fixtures';
import { walkWorld, json } from './walk-world';
import { CARD_CASES } from '../../scripts/dev/share-card-cases';

// THE SHARE CARD REALLY DRAWN (redesign of 7 Dec 2026, PM line 153). The card code is bundled on its own and run in each browser; every piece of text the
// canvas is asked to draw is noted with where it lands. Checked: nothing but the page address below y = 1600 (WhatsApp's caption covers the foot of a status),
// nothing off the card or over other text, no subject or name cut off, with 1, 2, 4 and 8 grade ranges, long subject names, a long first name, with and without
// a photo, and the weekly card. CARD_SHOTS=<folder> also saves the pictures.
const SHOTS = process.env.CARD_SHOTS;

let bundle = '';
test.beforeAll(async () => {
  const out = await build({
    stdin: { contents: "import * as card from './src/lib/shareCard'; window.card = card;", resolveDir: '.', loader: 'ts' },
    bundle: true, format: 'esm', write: false,
  });
  bundle = out.outputFiles[0].text;
});

async function open(page: Page) {
  await page.route('**/__card', (r) => r.fulfill({ contentType: 'text/html', body: '<!doctype html><meta charset="utf-8"><body><script type="module" src="/__card.js"></script>' }));
  await page.route('**/__card.js', (r) => r.fulfill({ contentType: 'text/javascript; charset=utf-8', body: bundle }));
  await page.goto('/__card');
  await page.waitForFunction(() => 'card' in window);
}

interface Drawn { text: string; x0: number; x1: number; y0: number; y1: number }

type Input = { firstName: string; code: string; subjects?: unknown[]; post?: { week: number; lessons: number }; photo: boolean };

async function draw(page: Page, input: Input): Promise<{ texts: Drawn[]; png: string; marks: number }> {
  return page.evaluate(async (i) => {
    const card = (window as any).card;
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
    let photo = null;
    if (i.photo) {
      // a drawn head and shoulders, not a real person
      const p = Object.assign(document.createElement('canvas'), { width: 600, height: 800 });
      const c = p.getContext('2d')!;
      c.fillStyle = '#d9e2ea'; c.fillRect(0, 0, 600, 800);
      c.fillStyle = '#1f3a5f'; c.beginPath(); c.ellipse(300, 720, 250, 260, 0, 0, Math.PI * 2); c.fill();
      c.fillStyle = '#8a5a3b'; c.fillRect(262, 390, 76, 90);
      c.beginPath(); c.ellipse(300, 300, 120, 145, 0, 0, Math.PI * 2); c.fill();
      c.fillStyle = '#241610'; c.beginPath(); c.ellipse(300, 215, 138, 95, 0, Math.PI, Math.PI * 2); c.fill();
      const blob: Blob = await new Promise((ok) => p.toBlob((b) => ok(b!), 'image/png'));
      photo = await card.preparePhoto(new File([blob], 'me.png', { type: 'image/png' }));
    }
    const canvas = document.createElement('canvas');
    if (i.post) await card.drawWeeklyCard(canvas, { firstName: i.firstName, code: i.code, post: i.post, photo });
    else await card.drawShareCard(canvas, { firstName: i.firstName, code: i.code, subjects: i.subjects, photo });
    proto.fillText = fill;
    proto.drawImage = image;
    return { texts, png: canvas.toDataURL('image/png'), marks };
  }, input);
}

const squash = (t: string) => t.replace(/[\s•]+/g, '');

function checkPlaces(texts: Drawn[], address: string) {
  const link = texts.filter((t) => t.text === address);
  expect(link, 'the page address is drawn once').toHaveLength(1);
  expect(link[0].y0).toBeGreaterThanOrEqual(1600);
  expect(link[0].y1).toBeLessThanOrEqual(1920);
  for (const t of texts) {
    expect(t.x0, `${t.text} starts on the card`).toBeGreaterThanOrEqual(20);
    expect(t.x1, `${t.text} ends on the card`).toBeLessThanOrEqual(1060);
    if (t.text !== address) expect(t.y1, `${t.text} is above the caption line`).toBeLessThanOrEqual(1600);
  }
  const over = texts.flatMap((a, i) => texts.slice(i + 1).filter((b) => a.x0 < b.x1 - 1 && b.x0 < a.x1 - 1 && a.y0 < b.y1 - 2 && b.y0 < a.y1 - 2).map((b) => `${a.text} / ${b.text}`));
  expect(over, 'no text over other text').toEqual([]);
}

const save = (name: string, png: string) => {
  if (!SHOTS) return;
  mkdirSync(SHOTS, { recursive: true });
  writeFileSync(`${SHOTS}/${name}.png`, Buffer.from(png.split(',')[1], 'base64'));
};

for (const c of CARD_CASES.launch) {
  for (const photo of [false, true]) {
    test(`share card ${c.id}${photo ? ' with a photo' : ''}`, async ({ page, problems }, info) => {
      await open(page);
      const { texts, png, marks } = await draw(page, { firstName: c.firstName, code: c.code, subjects: c.subjects, photo });
      save(`${info.project.name}-${c.id}${photo ? '-photo' : ''}`, png);
      expect(marks, 'the logo mark is on the card').toBe(1);
      checkPlaces(texts, `tutorlage.com/t/${c.code}`);
      const all = squash(texts.map((t) => t.text).join(''));
      for (const s of c.subjects) {
        if (/^English (Home|First)/.test(s.subject) && all.includes(squash('English (Home Language & First Additional Language)'))) continue;
        expect(all, s.subject).toContain(squash(s.subject));
      }
      const name = c.firstName.replace(/(^|-)(\p{L})/gu, (_m, a: string, b: string) => a + b.toUpperCase());
      expect(all).toContain(squash(name.toUpperCase()));
      expect(all).toContain(squash(`View ${name}’s profile and book`));
      expect(all).toContain(squash('Looking for extra academic support?'));
      // the initial (drawn large) stands in for a photo
      expect(texts.some((t) => t.text === name[0] && t.y1 - t.y0 > 100)).toBe(!photo);
      expect(problems.pageErrors).toEqual([]);
    });
  }
}

for (const lessons of [0, 3]) {
  for (const [firstName, code, photo] of [['amira', 'AMIRA', true], [CARD_CASES.longName, 'NONTSIKELELO', false]] as const) {
    test(`weekly card, ${lessons} lessons, ${code}`, async ({ page }, info) => {
      await open(page);
      const { texts, png, marks } = await draw(page, { firstName, code, post: { week: 2, lessons }, photo });
      save(`${info.project.name}-weekly-${lessons}-${code.toLowerCase()}`, png);
      expect(marks).toBe(1);
      checkPlaces(texts, `tutorlage.com/t/${code}`);
    });
  }
}

// On the Teaching page the two caption boxes are as tall as their words: no scroll bar of their own, on a narrow phone and on the CEO's window.
for (const [width, height] of [[360, 640], [1280, 585]] as const) {
  test(`the caption boxes show every line, ${width} x ${height}`, async ({ page }) => {
    await page.setViewportSize({ width, height });
    await walkWorld(page, 'tutor', {});
    await page.route(/rpc\/my_weekly_post/, (r) => (r.request().method() === 'OPTIONS' ? r.fallback() : r.fulfill(json({ week: 2, lessons: 0 }))));
    await gotoTeaching(page, { tab: 'profile-verification' });
    for (const id of ['tutor-advert', 'weekly-post']) {
      const box = page.getByTestId(id).locator('textarea');
      await expect(box).toBeVisible({ timeout: 20_000 });
      expect(await box.evaluate((e) => e.scrollHeight - e.clientHeight), id).toBeLessThanOrEqual(1);
      expect((await box.inputValue()).length).toBeGreaterThan(50);
    }
  });
}
