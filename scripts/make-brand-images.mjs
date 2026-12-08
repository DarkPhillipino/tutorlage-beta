// Draws the site's picture files into public/ from the logo (assets/brand/tutorlage-logo-master.jpg, CEO 8 Dec 2026): the small mark beside the name and on
// the share card (logo-mark.webp), the 1200x630 link picture (og-image.png: what WhatsApp, Facebook, X and Google show when a link is pasted), the iPhone
// home-screen icon (apple-touch-icon.png) and favicon.ico. Run once, and again only if the look changes:
//   node scripts/make-brand-images.mjs
// It uses the Chromium that Playwright installs (npx playwright install chromium). The pictures are committed; the build does not run this.
import { chromium } from '@playwright/test';
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const at = (path) => fileURLToPath(new URL(`../${path}`, import.meta.url));
const out = (name) => at(`public/${name}`);

// The mark is the white moon with the graduate and a slim navy ring (4% of the width each side), so the figure is as large as it can be.
// This square of the 1427 x 2000 master: the moon is 1142 wide, centred at (713.5, 1007).
const CROP = { x: 92.5, y: 386, side: 1242 };
const MOON = { x: 713.5, y: 1007, r: 571 };
// The drawing sits left of the middle of the moon, so it is moved to the middle and enlarged (CEO, 8 Dec 2026: "Bigger figure"). It is not redrawn or
// recoloured, and the master is not changed. FIGURE is the smallest circle round the drawing. How much it grows is set so that it never meets the ring:
// 14% in general (18% would touch at header sizes), and less in the two smallest tab icons, where a pixel is wider than the gap.
const FIGURE = { x: 618.6, y: 1032.3, r: 465.7 };
const grow = (size) => (size <= 16 ? 1.08 : size <= 32 ? 1.12 : 1.14);
const master = `data:image/jpeg;base64,${readFileSync(at('assets/brand/tutorlage-logo-master.jpg')).toString('base64')}`;

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1 });

// The mark at a given size, round (clear corners) or square, as a data address. Halved step by step so the small sizes stay sharp.
async function mark(size, { round = true, type = 'image/png', quality } = {}) {
  await page.setContent('<!doctype html><body></body>');
  return page.evaluate(
    async ({ master, CROP, MOON, FIGURE, k, size, round, type, quality }) => {
      const img = new Image();
      img.src = master;
      await img.decode();
      const canvas = (s) => Object.assign(document.createElement('canvas'), { width: s, height: s });
      let from = canvas(CROP.side);
      const f = from.getContext('2d');
      f.drawImage(img, CROP.x, CROP.y, CROP.side, CROP.side, 0, 0, CROP.side, CROP.side);
      // clear the moon to its own white, then put the drawing back in its middle, larger
      const [mx, my] = [MOON.x - CROP.x, MOON.y - CROP.y];
      f.fillStyle = 'rgb(254, 254, 254)';
      f.beginPath();
      f.arc(mx, my, MOON.r - 3, 0, Math.PI * 2);
      f.fill();
      const pad = FIGURE.r + 4;
      f.save();
      f.beginPath();
      f.arc(mx, my, pad * k, 0, Math.PI * 2);
      f.clip();
      f.imageSmoothingQuality = 'high';
      f.drawImage(img, FIGURE.x - pad, FIGURE.y - pad, 2 * pad, 2 * pad, mx - pad * k, my - pad * k, 2 * pad * k, 2 * pad * k);
      f.restore();
      while (from.width / 2 > size) {
        const half = canvas(Math.round(from.width / 2));
        const h = half.getContext('2d');
        h.imageSmoothingQuality = 'high';
        h.drawImage(from, 0, 0, half.width, half.width);
        from = half;
      }
      const done = canvas(size);
      const d = done.getContext('2d');
      d.imageSmoothingQuality = 'high';
      if (round) {
        d.beginPath();
        d.arc(size / 2, size / 2, size / 2, 0, Math.PI * 2);
        d.clip();
      }
      d.drawImage(from, 0, 0, size, size);
      return done.toDataURL(type, quality);
    },
    { master, CROP, MOON, FIGURE, k: grow(size), size, round, type, quality },
  );
}
const bytes = (dataUri) => Buffer.from(dataUri.slice(dataUri.indexOf(',') + 1), 'base64');

// The one small file the site and the share card load: kept well under 15 KB.
const small = bytes(await mark(192, { type: 'image/webp', quality: 0.86 }));
writeFileSync(out('logo-mark.webp'), small);

writeFileSync(out('apple-touch-icon.png'), bytes(await mark(180, { round: false })));

const shareHtml = `<!doctype html><html><body style="margin:0;width:1200px;height:630px;background:#FAF7F2;font-family:Georgia,'Times New Roman',serif;color:#0F172A;position:relative;overflow:hidden">
  <div style="position:absolute;left:0;top:0;bottom:0;width:28px;background:#15803D"></div>
  <div style="position:absolute;left:96px;top:72px;display:flex;align-items:center;gap:24px">
    <img src="${await mark(216)}" style="width:108px;height:108px" alt="">
    <div>
      <div style="font-size:60px;font-weight:700;letter-spacing:-1px;line-height:1.05">Tutorlage</div>
      <div style="font-size:32px;color:#475569;font-style:italic">Learning without limits</div>
    </div>
  </div>
  <div style="position:absolute;left:96px;top:236px;width:960px;font-size:76px;line-height:1.1;font-weight:700">Send one request. A tutor who fits accepts it.</div>
  <div style="position:absolute;left:96px;bottom:84px;font-size:36px;color:#15803D;font-weight:700;font-family:Arial,Helvetica,sans-serif;letter-spacing:.5px">Online tutoring in South Africa</div>
  <div style="position:absolute;right:96px;bottom:84px;font-size:32px;color:#475569;font-family:Arial,Helvetica,sans-serif">tutorlage.com</div>
</body></html>`;
await page.setContent(shareHtml);
writeFileSync(out('og-image.png'), await page.screenshot({ type: 'png' }));

// favicon.ico: an icon file that holds three PNG pictures (every browser since Windows Vista / Chrome 4 reads that form).
const sizes = [16, 32, 48];
const pngs = [];
for (const s of sizes) pngs.push(bytes(await mark(s)));
const header = Buffer.alloc(6);
header.writeUInt16LE(0, 0); // reserved
header.writeUInt16LE(1, 2); // type: icon
header.writeUInt16LE(sizes.length, 4);
let offset = header.length + 16 * sizes.length;
const entries = sizes.map((s, i) => {
  const e = Buffer.alloc(16);
  e.writeUInt8(s, 0); // width
  e.writeUInt8(s, 1); // height
  e.writeUInt16LE(1, 4); // colour planes
  e.writeUInt16LE(32, 6); // bits per pixel
  e.writeUInt32LE(pngs[i].length, 8);
  e.writeUInt32LE(offset, 12);
  offset += pngs[i].length;
  return e;
});
writeFileSync(out('favicon.ico'), Buffer.concat([header, ...entries, ...pngs]));

await browser.close();
console.log(`wrote public/logo-mark.webp (${small.length} bytes), public/og-image.png, public/apple-touch-icon.png, public/favicon.ico`);
