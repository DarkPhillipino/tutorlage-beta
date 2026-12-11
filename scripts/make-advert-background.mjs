// Makes the tutor advertisement's library background (CEO's "Advertisement Generator V2", 11 Dec 2026) ONCE, from the full-size original of the library
// photograph that the public tutor page's phone banner (public/images/tutor-profile-hero.webp) was made from: the CEO's picture of 10 Dec 2026, 2496x1664.
// The phone banner itself is only 480 px tall with navy painted into its left half, so the advertisement's 700 px banner would have to enlarge it. This is the
// same photograph, only made smaller (1600 px wide) and saved as WebP: no crop, no colour change, no text, no logo. The navy fade is drawn by the
// advertisement's code. Run once, and again only if the photograph changes:
//   node scripts/make-advert-background.mjs <path to the original JPEG>
// It uses the Chromium that Playwright installs. The picture is committed; the build does not run this.
import { chromium } from '@playwright/test';
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const source = process.argv[2];
if (!source) throw new Error('Give the path of the original photograph.');
const out = fileURLToPath(new URL('../public/images/tutor-advert-library.webp', import.meta.url));
const WIDTH = 1600;

const browser = await chromium.launch();
const page = await browser.newPage();
await page.setContent('<!doctype html><body></body>');
const dataUrl = await page.evaluate(
  async ({ src, width }) => {
    const img = new Image();
    img.src = src;
    await img.decode();
    const height = Math.round((img.naturalHeight * width) / img.naturalWidth);
    // Halved step by step so the smaller picture stays sharp.
    let from = img;
    let w = img.naturalWidth;
    let h = img.naturalHeight;
    while (w / 2 > width) {
      const c = Object.assign(document.createElement('canvas'), { width: Math.round(w / 2), height: Math.round(h / 2) });
      const x = c.getContext('2d');
      x.imageSmoothingQuality = 'high';
      x.drawImage(from, 0, 0, c.width, c.height);
      from = c;
      w = c.width;
      h = c.height;
    }
    const c = Object.assign(document.createElement('canvas'), { width, height });
    const x = c.getContext('2d');
    x.imageSmoothingQuality = 'high';
    x.drawImage(from, 0, 0, width, height);
    return c.toDataURL('image/webp', 0.86);
  },
  { src: `data:image/jpeg;base64,${readFileSync(source).toString('base64')}`, width: WIDTH },
);
await browser.close();
writeFileSync(out, Buffer.from(dataUrl.split(',')[1], 'base64'));
console.log(`wrote ${out}`);
