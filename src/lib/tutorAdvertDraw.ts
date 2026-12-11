// THE TUTOR ADVERTISEMENT DRAWN (V2, 11 Dec 2026): the layout from tutorAdvert.ts painted on a 1080x1920 canvas on the tutor's own phone, then saved as an opaque PNG
// marked sRGB. Everything is drawn by code from the brand's own pieces: the library background (public/images/tutor-advert-library.webp), the logo mark
// (logo-mark.webp), the public page's fonts, colours and Lucide subject pictures, and her approved public photo. Nothing is sent anywhere: the picture is kept only
// in this phone's browser storage (IndexedDB), under a key made from everything it shows, so it is made again when any of that changes.
import { createElement } from 'react';
import { flushSync } from 'react-dom';
import { createRoot } from 'react-dom/client';
import { Check, type LucideIcon } from 'lucide-react';
import { BRAND_MARK_URL } from './brandMark';
import { subjectIcon } from './subjectIcons';
import {
  ADVERT_COLOURS as C, ADVERT_H, ADVERT_W, advertCacheInput, layoutAdvert, pngAsSrgb, type AdvertData, type AdvertLayout, type FontSpec, type Measure, type Rect, type TextBlock,
} from './tutorAdvert';

export const ADVERT_BACKGROUND_URL = `${import.meta.env?.BASE_URL ?? '/'}images/tutor-advert-library.webp`;

// The public page's own type: Tailwind's serif (the name on the page) and sans stacks, read from the page so the advertisement follows any change to them.
const SERIF_FALLBACK = 'ui-serif, Georgia, Cambria, "Times New Roman", Times, serif';
const SANS_FALLBACK = 'ui-sans-serif, system-ui, sans-serif, "Apple Color Emoji", "Segoe UI Emoji", "Segoe UI Symbol", "Noto Color Emoji"';
function fontStacks(): { serif: string; sans: string } {
  const css = typeof document !== 'undefined' ? getComputedStyle(document.documentElement) : null;
  return {
    serif: css?.getPropertyValue('--font-serif').trim() || SERIF_FALLBACK,
    sans: css?.getPropertyValue('--font-sans').trim() || SANS_FALLBACK,
  };
}

type Ctx = CanvasRenderingContext2D & { letterSpacing?: string };

function useFont(ctx: Ctx, f: FontSpec, stacks: { serif: string; sans: string }) {
  ctx.font = `${f.weight} ${f.size}px ${f.family === 'serif' ? stacks.serif : stacks.sans}`;
  if ('letterSpacing' in ctx) ctx.letterSpacing = `${f.spacing ?? 0}px`;
}

function loadImage(src: string): Promise<HTMLImageElement> {
  return new Promise((ok, fail) => {
    const img = new Image();
    img.decoding = 'async';
    img.onload = () => ok(img);
    img.onerror = () => fail(new Error(`could not load ${src.slice(0, 60)}`));
    img.src = src;
  });
}

// A Lucide picture as an image: the same React component the public page uses, rendered once off screen into its SVG.
const iconCache = new Map<string, Promise<HTMLImageElement>>();
function iconImage(Icon: LucideIcon, size: number, colour: string, stroke: number): Promise<HTMLImageElement> {
  const key = `${Icon.displayName ?? ''}|${size}|${colour}|${stroke}`;
  let p = iconCache.get(key);
  if (!p) {
    const host = document.createElement('div');
    const root = createRoot(host);
    flushSync(() => root.render(createElement(Icon, { size, color: colour, strokeWidth: stroke, absoluteStrokeWidth: false })));
    const svg = host.innerHTML;
    root.unmount();
    p = loadImage(`data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`);
    iconCache.set(key, p);
  }
  return p;
}

function roundRect(ctx: Ctx, r: Rect, radius: number) {
  const k = Math.min(radius, r.w / 2, r.h / 2);
  ctx.beginPath();
  ctx.moveTo(r.x + k, r.y);
  ctx.arcTo(r.x + r.w, r.y, r.x + r.w, r.y + r.h, k);
  ctx.arcTo(r.x + r.w, r.y + r.h, r.x, r.y + r.h, k);
  ctx.arcTo(r.x, r.y + r.h, r.x, r.y, k);
  ctx.arcTo(r.x, r.y, r.x + r.w, r.y, k);
  ctx.closePath();
}

function text(ctx: Ctx, b: TextBlock, colour: string, stacks: { serif: string; sans: string }) {
  useFont(ctx, b.font, stacks);
  ctx.fillStyle = colour;
  ctx.textAlign = b.align;
  ctx.textBaseline = 'middle';
  b.lines.forEach((line, i) => ctx.fillText(line, b.x, b.top + i * b.lh + b.lh / 2));
}

// The CEO's curve between sections, in a 1080 x 100 box: low on the left, high on the right.
function curve(ctx: Ctx, top: number, h: number, kind: 'hero' | 'footer') {
  const y = (v: number) => top + (v / 100) * h;
  ctx.beginPath();
  if (kind === 'hero') {
    ctx.moveTo(0, y(92));
    ctx.bezierCurveTo(220, y(20), 460, y(50), 680, y(65));
    ctx.bezierCurveTo(860, y(75), 1010, y(40), 1080, y(0));
  } else {
    ctx.moveTo(0, y(100));
    ctx.bezierCurveTo(180, y(10), 500, y(30), 730, y(32));
    ctx.bezierCurveTo(920, y(34), 1010, y(20), 1080, y(0));
  }
}

const navy = (a: number) => `rgba(16, 24, 40, ${a})`;

// The banner: navy, the library photograph with its globe at the right edge (as on the public page's phone banner), and the navy fades that keep the left and
// the top quiet for the logo, photo and name.
function drawHero(ctx: Ctx, bg: HTMLImageElement | null, bottom: number) {
  ctx.save();
  ctx.beginPath();
  ctx.rect(0, 0, ADVERT_W, bottom);
  ctx.clip();
  ctx.fillStyle = C.navy;
  ctx.fillRect(0, 0, ADVERT_W, bottom);
  if (bg) {
    // the globe's centre in the 1600 x 1067 picture is about (1006, 506); it lands near (990, 265), and the picture always reaches the bottom of the banner
    const s = Math.max(0.86, (bottom - 265) / 561) * (bg.naturalWidth ? 1600 / bg.naturalWidth : 1);
    const w = bg.naturalWidth * s;
    const h = bg.naturalHeight * s;
    const gx = 1006 * (bg.naturalWidth / 1600) * s;
    const gy = 506 * (bg.naturalWidth / 1600) * s;
    ctx.drawImage(bg, 990 - gx, 265 - gy, w, h);
  }
  const across = ctx.createLinearGradient(0, 0, ADVERT_W, 0);
  across.addColorStop(0, navy(0.96));
  across.addColorStop(0.3, navy(0.9));
  across.addColorStop(0.62, navy(0.62));
  across.addColorStop(0.85, navy(0.28));
  across.addColorStop(1, navy(0.12));
  ctx.fillStyle = across;
  ctx.fillRect(0, 0, ADVERT_W, bottom);
  const down = ctx.createLinearGradient(0, 0, 0, bottom);
  down.addColorStop(0, navy(0.85));
  down.addColorStop(0.22, navy(0.3));
  down.addColorStop(0.45, navy(0));
  down.addColorStop(0.62, navy(0));
  down.addColorStop(1, navy(0.82));
  ctx.fillStyle = down;
  ctx.fillRect(0, 0, ADVERT_W, bottom);
  ctx.restore();
}

export interface AdvertPieces {
  background: HTMLImageElement | null;
  mark: HTMLImageElement | null;
  photo: HTMLImageElement | null;
}

export async function loadAdvertPieces(data: AdvertData): Promise<AdvertPieces> {
  const [background, mark, photo] = await Promise.all([
    loadImage(ADVERT_BACKGROUND_URL).catch(() => null),
    loadImage(BRAND_MARK_URL).catch(() => null),
    data.photo ? loadImage(data.photo).catch(() => null) : Promise.resolve(null),
  ]);
  return { background, mark, photo };
}

export function canvasMeasure(ctx: Ctx): Measure {
  const stacks = fontStacks();
  return (t, f) => {
    useFont(ctx, f, stacks);
    return ctx.measureText(t).width;
  };
}

// Draws the advertisement on the canvas (made 1080 x 1920) and returns the layout used.
export async function drawAdvert(canvas: HTMLCanvasElement, data: AdvertData, pieces?: AdvertPieces): Promise<AdvertLayout> {
  canvas.width = ADVERT_W;
  canvas.height = ADVERT_H;
  const ctx = canvas.getContext('2d', { alpha: false }) as Ctx | null;
  if (!ctx) throw new Error('This phone cannot draw the picture.');
  if (typeof document !== 'undefined' && document.fonts?.ready) await document.fonts.ready;
  const stacks = fontStacks();
  const l = layoutAdvert(canvasMeasure(ctx), data);
  const p = pieces ?? (await loadAdvertPieces(data));
  const [tick, ...icons] = await Promise.all([
    iconImage(Check, 36, C.white, 3.2),
    ...l.rows.map((r) => iconImage(subjectIcon(r.icon.subject), r.icon.size, C.white, 2)),
  ]);

  ctx.imageSmoothingQuality = 'high';
  ctx.fillStyle = C.cream;
  ctx.fillRect(0, 0, ADVERT_W, ADVERT_H);

  // ---- banner
  drawHero(ctx, p.background, l.heroBottom);
  if (p.mark) ctx.drawImage(p.mark, l.brand.emblem.x, l.brand.emblem.y, l.brand.emblem.w, l.brand.emblem.h);
  text(ctx, l.brand.word, C.white, stacks);
  text(ctx, l.brand.slogan, C.lighter, stacks);

  // her photo in a white ring, or her initial as on the page
  const { x, y, d, border } = l.portrait;
  ctx.save();
  ctx.beginPath();
  ctx.arc(x + d / 2, y + d / 2, d / 2, 0, Math.PI * 2);
  ctx.fillStyle = C.white;
  ctx.fill();
  ctx.beginPath();
  ctx.arc(x + d / 2, y + d / 2, d / 2 - border, 0, Math.PI * 2);
  ctx.clip();
  if (p.photo) {
    // the approved photo is already her framed square; a non-square one is cut to its centre
    const side = Math.min(p.photo.naturalWidth, p.photo.naturalHeight);
    ctx.drawImage(p.photo, (p.photo.naturalWidth - side) / 2, (p.photo.naturalHeight - side) / 2, side, side, x + border, y + border, d - 2 * border, d - 2 * border);
  } else {
    ctx.fillStyle = C.light;
    ctx.fillRect(x, y, d, d);
    useFont(ctx, { family: 'serif', size: Math.round(d * 0.42), weight: 400 }, stacks);
    ctx.fillStyle = C.navy;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(data.displayName.slice(0, 1).toLocaleUpperCase('en-ZA'), x + d / 2, y + d / 2 + d * 0.03);
  }
  ctx.restore();

  if (l.separator) {
    ctx.fillStyle = 'rgba(255, 255, 255, 0.7)';
    ctx.fillRect(l.separator.x, l.separator.y, l.separator.w, l.separator.h);
  }
  ctx.save();
  ctx.shadowColor = navy(0.55);
  ctx.shadowBlur = 12;
  ctx.shadowOffsetY = 1;
  text(ctx, l.name, C.white, stacks);
  text(ctx, l.description, C.light, stacks);
  ctx.restore();

  // the level panel: the page's level card without the price
  if (l.panel) {
    const pn = l.panel;
    roundRect(ctx, pn.box, pn.box.r);
    ctx.fillStyle = 'rgba(17, 28, 46, 0.84)';
    ctx.fill();
    ctx.lineWidth = 2;
    ctx.strokeStyle = 'rgba(255, 255, 255, 0.24)';
    ctx.stroke();
    if (pn.tick) {
      ctx.beginPath();
      ctx.arc(pn.tick.cx, pn.tick.cy, pn.tick.d / 2, 0, Math.PI * 2);
      ctx.fillStyle = C.green;
      ctx.fill();
      ctx.drawImage(tick, pn.tick.cx - 18, pn.tick.cy - 18, 36, 36);
    }
    text(ctx, pn.label, C.white, stacks);
    if (pn.credential) text(ctx, pn.credential, C.lighter, stacks);
    if (pn.divider) {
      ctx.fillStyle = 'rgba(255, 255, 255, 0.3)';
      ctx.fillRect(pn.divider.x, pn.divider.y, pn.divider.w, pn.divider.h);
    }
    if (pn.pill) {
      roundRect(ctx, pn.pill, pn.pill.h / 2);
      ctx.fillStyle = 'rgba(255, 255, 255, 0.10)';
      ctx.fill();
      ctx.lineWidth = 2;
      ctx.strokeStyle = 'rgba(255, 255, 255, 0.3)';
      ctx.stroke();
      useFont(ctx, pn.pill.font, stacks);
      ctx.fillStyle = C.white;
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText(pn.pill.text, pn.pill.x + pn.pill.w / 2, pn.pill.y + pn.pill.h / 2 + 1);
    }
  }

  // ---- the curve into cream, the heading and the cards
  curve(ctx, l.heroCurve.top, l.heroCurve.h, 'hero');
  ctx.lineTo(1080, l.heroBottom + 2);
  ctx.lineTo(0, l.heroBottom + 2);
  ctx.closePath();
  ctx.fillStyle = C.cream;
  ctx.fill();

  text(ctx, l.heading, C.navy, stacks);
  roundRect(ctx, l.underline, l.underline.h / 2);
  ctx.fillStyle = C.green;
  ctx.fill();

  l.rows.forEach((r, i) => {
    ctx.save();
    roundRect(ctx, r.card, r.card.r);
    ctx.fillStyle = C.card;
    ctx.shadowColor = 'rgba(17, 28, 46, 0.06)';
    ctx.shadowBlur = 10;
    ctx.shadowOffsetY = 5;
    ctx.fill();
    ctx.restore();
    roundRect(ctx, r.card, r.card.r);
    ctx.lineWidth = 1.5;
    ctx.strokeStyle = C.cardBorder;
    ctx.stroke();
    roundRect(ctx, r.icon, r.icon.r);
    ctx.fillStyle = C.green;
    ctx.fill();
    ctx.drawImage(icons[i], r.icon.x + (r.icon.w - r.icon.size) / 2, r.icon.y + (r.icon.h - r.icon.size) / 2, r.icon.size, r.icon.size);
    ctx.fillStyle = C.green;
    ctx.fillRect(r.divider.x, r.divider.y, r.divider.w, r.divider.h);
    text(ctx, r.name, C.navy, stacks);
    text(ctx, r.grade, C.green, stacks);
  });
  if (l.overflow) text(ctx, l.overflow, C.slate, stacks);

  // ---- footer
  curve(ctx, l.footerCurve.top, l.footerCurve.h, 'footer');
  ctx.lineTo(1080, ADVERT_H);
  ctx.lineTo(0, ADVERT_H);
  ctx.closePath();
  ctx.fillStyle = C.navy;
  ctx.fill();
  text(ctx, l.headline, C.white, stacks);
  if (l.enquiry) text(ctx, l.enquiry, C.light, stacks);
  roundRect(ctx, l.url, l.url.h / 2);
  ctx.fillStyle = C.green;
  ctx.fill();
  ctx.lineWidth = l.url.border;
  ctx.strokeStyle = C.white;
  roundRect(ctx, { x: l.url.x + l.url.border / 2, y: l.url.y + l.url.border / 2, w: l.url.w - l.url.border, h: l.url.h - l.url.border }, (l.url.h - l.url.border) / 2);
  ctx.stroke();
  useFont(ctx, l.url.font, stacks);
  ctx.fillStyle = C.white;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(l.url.text, l.url.x + l.url.w / 2, l.url.y + l.url.h / 2 + 2);
  return l;
}

// The canvas as a PNG file marked sRGB.
export async function advertPng(canvas: HTMLCanvasElement): Promise<Blob> {
  const blob = await new Promise<Blob | null>((ok) => canvas.toBlob(ok, 'image/png'));
  if (!blob) throw new Error('This phone could not save the picture.');
  const fixed = pngAsSrgb(new Uint8Array(await blob.arrayBuffer()));
  return new Blob([fixed as BlobPart], { type: 'image/png' });
}

// ---- the copy kept on this phone ----------------------------------------------------------------------------------------------------------------------------
const DB = 'tutorlage-advert';
const STORE = 'pictures';

async function sha256(s: string): Promise<string> {
  const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s));
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

function openDb(): Promise<IDBDatabase | null> {
  return new Promise((ok) => {
    try {
      const req = indexedDB.open(DB, 1);
      req.onupgradeneeded = () => req.result.createObjectStore(STORE);
      req.onsuccess = () => ok(req.result);
      req.onerror = () => ok(null);
      req.onblocked = () => ok(null);
    } catch {
      ok(null);
    }
  });
}

async function cached(key: string): Promise<Blob | null> {
  const db = await openDb();
  if (!db) return null;
  return new Promise((ok) => {
    try {
      const req = db.transaction(STORE, 'readonly').objectStore(STORE).get(key);
      req.onsuccess = () => ok(req.result instanceof Blob ? req.result : null);
      req.onerror = () => ok(null);
    } catch {
      ok(null);
    }
  });
}

// Only the newest picture is kept: an older one is never shown again, so it is removed.
async function keep(key: string, png: Blob): Promise<void> {
  const db = await openDb();
  if (!db) return;
  await new Promise<void>((ok) => {
    try {
      const tx = db.transaction(STORE, 'readwrite');
      const store = tx.objectStore(STORE);
      store.clear();
      store.put(png, key);
      tx.oncomplete = () => ok();
      tx.onerror = () => ok();
    } catch {
      ok();
    }
  });
}

// The advertisement for this public page: the kept copy when nothing it shows, nor the template or brand, has changed; otherwise drawn again and kept.
export async function advertFor(data: AdvertData): Promise<{ png: Blob; fromCache: boolean }> {
  const key = await sha256(advertCacheInput(data)).catch(() => '');
  if (key) {
    const hit = await cached(key);
    if (hit) return { png: hit, fromCache: true };
  }
  const canvas = document.createElement('canvas');
  await drawAdvert(canvas, data);
  const png = await advertPng(canvas);
  if (key) await keep(key, png);
  return { png, fromCache: false };
}
