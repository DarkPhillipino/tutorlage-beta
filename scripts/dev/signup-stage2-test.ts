// Sign-up automation, stage 2 (CEO, 28 Nov 2026): the look at a photo before it is sent, the preview, and the wiring. The file fingerprint,
// the duplicate alert and the file lock are database rules, proved by supabase/tests/signup_stage2.sql.
// Run: npx tsx scripts/dev/signup-stage2-test.ts
import { readFileSync } from 'node:fs';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { BLUR_BELOW, CAPTURE_COPY, MIN_LONG_SIDE, judgePhoto, measureGray, measurePhoto } from '../../src/lib/captureCheck';
import { PhotoPreview } from '../../src/components/PhotoPreview';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');

async function main() {
  const flat = new Uint8Array(100 * 100).fill(200);
  const lines = Uint8Array.from({ length: 100 * 100 }, (_, i) => ((i % 100) % 4 < 2 ? 40 : 220));
  const a = measureGray(flat, 100, 100);
  const b = measureGray(lines, 100, 100);
  check('a blank page measures no edges; a page with writing measures many; brightness is the average', a.sharpness === 0 && a.brightness === 200 && b.sharpness > 1000 && Math.round(b.brightness) === 130, JSON.stringify([a, b]));
  const good = { width: 1600, height: 1200, sharpness: 300, brightness: 160 };
  check('a clear photo: nothing to say', judgePhoto(good).stop === null && judgePhoto(good).warnings.length === 0);
  check('small or blank pictures are not sent', judgePhoto({ ...good, width: 240, height: 160 }).stop === CAPTURE_COPY.tooSmall && judgePhoto({ ...good, width: MIN_LONG_SIDE - 1, height: 700 }).stop === CAPTURE_COPY.tooSmall
    && judgePhoto({ ...good, height: MIN_LONG_SIDE, width: 700 }).stop === null && judgePhoto({ ...good, sharpness: 0.5 }).stop === CAPTURE_COPY.blank);
  check('blur, darkness and glare only warn: the tutor decides', judgePhoto({ ...good, sharpness: BLUR_BELOW - 1 }).warnings.join() === CAPTURE_COPY.blurred && judgePhoto({ ...good, brightness: 40 }).warnings.join() === CAPTURE_COPY.dark
    && judgePhoto({ ...good, brightness: 250, sharpness: 20 }).warnings.join() === CAPTURE_COPY.glare && judgePhoto({ ...good, brightness: 250 }).warnings.length === 0);
  check('a phone that cannot open the picture here sends it as before', (await measurePhoto(new Blob(['x'], { type: 'image/jpeg' }))) === null);
  const html = renderToStaticMarkup(React.createElement(PhotoPreview, { file: new Blob(['x']), warnings: [CAPTURE_COPY.dark], busy: false, onSend: () => undefined, onAgain: () => undefined }));
  check('the preview asks the tutor to look, shows the warning and offers both choices', html.includes(CAPTURE_COPY.check) && html.includes(CAPTURE_COPY.dark) && html.includes(CAPTURE_COPY.send) && html.includes(CAPTURE_COPY.again));
  for (const [file, name] of [['src/components/TutorDocumentsPage.tsx', 'the sign-up page'], ['src/components/VerificationDocumentsPanel.tsx', 'the Teaching tab']]) {
    const text = read(file);
    check(`${name}: a photo is measured, stopped if unusable, and shown before it is sent`, /judgePhoto\(facts\)/.test(text) && /if \(judged\.stop\) throw new Error\(judged\.stop\);/.test(text) && /setPreview\(\{[^}]*warnings: judged\.warnings \}\);\s*return;/.test(text) && /<PhotoPreview file=\{preview\.file\}/.test(text));
    check(`${name}: the police date is checked again when the previewed file is sent`, /const sendPreview = async \(\) => \{[\s\S]{0,400}policeCertificateProblem\(issuedOn/.test(text));
  }

  if (failed > 0) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('all ok');
}
void main();
