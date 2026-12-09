// A tutor's own price (PM line 128 F2), switched off: the app's side. The database rules and money are proved by supabase/tests/tutor_price_slider.sql.
// Run: npx tsx scripts/dev/price-slider-test.ts
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { fetchPriceOptions, fetchPriceState, parsePriceOptions, parsePriceState, saveMyPrice, splitOf, type PriceOptions } from '../../src/lib/priceSlider';
import { PriceSliderView } from '../../src/components/PriceSliderView';
import { PriceTermsView } from '../../src/components/PriceTermsView';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');
// ladder F: each level price and our rand there
const points = [[50, 15], [80, 22.4], [110, 28.6], [150, 36], [180, 40.5], [230, 47.725], [280, 53.2], [350, 61.25], [400, 66], [460, 71.3], [530, 76.85], [600, 82.5], [650, 86.125], [720, 91.8], [800, 98], [1200, 120]]
  .map(([price, rand]) => ({ price, rand }));
// md5 of "50:15.00,51:...,1200:120.00," as the database works the commission at every whole rand (line F of the database test prints it)
const DATABASE_MD5 = '67bbf947b869c7b1cb055286b935ec75';

async function main() {
  let all = '';
  for (let price = 50; price <= 1200; price += 1) all += `${price}:${splitOf(points, price)!.ours.toFixed(2)},`;
  check('at every whole rand R50 to R1200 the screen shows the commission the database charges', createHash('md5').update(all).digest('hex') === DATABASE_MD5);
  const s = splitOf(points, 255)!;
  check('a lesson at R255: our commission R50.46 (19.79%), the tutor R204.54', s.ours === 50.46 && s.pct === 19.79 && s.yours === 204.54, JSON.stringify(s));
  check('level prices keep their share; outside them there is nothing', splitOf(points, 280)!.pct === 19 && splitOf(points, 230)!.ours === 47.73 && splitOf(points, 49) === null && splitOf(points, 1201) === null);
  const raw = { open: true, level: '2C', min: '50', max: '280', chosen: 255, points: [{ price: 280, rand: '53.2' }, { price: 50, rand: 15 }] };
  const o = parsePriceOptions(raw)!;
  check('the options are read; closed or odd answers show nothing', o.min === 50 && o.max === 280 && o.chosen === 255 && o.points[0].price === 50 && parsePriceOptions({ open: false }) === null && parsePriceOptions(null) === null && parsePriceOptions({ ...raw, max: 50 }) === null && parsePriceOptions({ ...raw, chosen: 999 })!.chosen === null);
  const calls: unknown[] = [];
  const db = (data: unknown, error: unknown = null) => ({ rpc: async (fn: string, args?: unknown) => { calls.push([fn, args]); return { data, error }; } }) as unknown as Parameters<typeof fetchPriceOptions>[0];
  await saveMyPrice(db(raw), null);
  const saved = JSON.stringify(calls);
  check('an older database shows nothing; saving calls the database, null for the level price', (await fetchPriceOptions(db(null, { code: 'PGRST202' }))) === null && saved === '[["set_my_price",{"p_price":null}]]');
  let refused = '';
  try { await saveMyPrice(db(null, { message: 'Choose a price from R50 to R280' }), 999); } catch (e) { refused = (e as { message: string }).message; }
  check('a refusal is passed on in the database\'s words', refused === 'Choose a price from R50 to R280');
  const html = (options: PriceOptions, value: number) => renderToStaticMarkup(React.createElement(PriceSliderView, { options, value, busy: false, note: null, onChange: () => undefined, onSave: () => undefined, onLevel: () => undefined }));
  const shown = html({ ...o, level: '2C', points: points.filter((p) => p.price <= 280) }, 230);
  check('the slider shows the range, what families pay, our commission and the tutor\'s share', /type="range"/.test(shown) && /min="50"/.test(shown) && /max="280"/.test(shown) && /Families pay R230 an hour/.test(shown) && /Our commission R47\.73 \(20\.75%\)\. You receive R182\.27\./.test(shown) && /Use my level price/.test(shown) && !/Use my level price/.test(html({ ...o, chosen: null }, 280)), shown);
  check('the Teaching page holds it; the switch starts off; the read may be retried', /price=\{<PriceSliderCard \/>\}/.test(read('src/components/TeachingPage.tsx')) && /<PublicPageCard \/>/.test(read('src/components/TeachingPage.tsx')) && /'tutor_price_slider_enabled', 'false'/.test(read('supabase/migrations/20261213110000_price_slider.sql')) && /'my_price_options'/.test(read('src/lib/readTimeout.ts')));
  const held = parsePriceOptions({ ...raw, change_days: 30, change_from: '2026-12-31' })!;
  const heldHtml = html({ ...held, points: points.filter((p) => p.price <= 280) }, 255);
  check('after a change the screen says the day it can be changed again and nothing can be moved', held.changeFrom === '2026-12-31' && /You can change it again from Thu 31 Dec/.test(heldHtml) && (heldHtml.match(/disabled=""/g) ?? []).length === 5, heldHtml);
  check('before a change it says the limit; an older database says nothing', /once in 30 days/.test(html({ ...held, changeFrom: null }, 255)) && !/once in/.test(shown) && o.changeDays === 0 && o.changeFrom === null);
  check('the limit file sets 30 days', /'tutor_price_change_days', '30'/.test(read('supabase/migrations/20261214100000_price_change_limit.sql')));
  // F3 (the Terms a tutor accepts before setting a price): the accept line is on the Teaching page only, never on a booking or payment screen
  check('the slider card itself speaks of no commission; the accept line is in its own view', !/commission/i.test(read('src/components/PriceSliderCard.tsx')) && /PriceTermsView/.test(read('src/components/PriceSliderCard.tsx')));
  const importers = ['src/components/PricesPage.tsx', 'src/components/RequestPriceBox.tsx', 'src/components/TeachingPage.tsx', 'src/components/LessonReceipts.tsx', 'src/components/UpcomingSessionsPanel.tsx']
    .filter((p) => /PriceTermsView|PRICE_TERMS_COPY|needs_terms|acceptCurrentPolicies/.test(read(p)));
  check('no booking, request or payment screen carries the accept line', importers.length === 0, importers.join(', '));
  check('only the slider card asks the database for the line', /PriceTermsView/.test(read('src/components/PriceSliderCard.tsx')) && /<PriceSliderCard \/>/.test(read('src/components/TeachingPage.tsx')));
  const needs = parsePriceState({ open: false, needs_terms: true });
  check('closed with the Terms to accept: the line shows; closed otherwise, an older database, an open slider or nothing: it does not', needs.options === null && needs.needsTerms === true
    && !parsePriceState({ open: false, needs_terms: false }).needsTerms && !parsePriceState({ open: false }).needsTerms && !parsePriceState(null).needsTerms && !parsePriceState(raw).needsTerms && parsePriceState(raw).options !== null);
  const asked: string[] = [];
  const stateDb = (data: unknown, error: unknown = null) => ({ rpc: async (fn: string) => { asked.push(fn); return { data, error }; } }) as unknown as Parameters<typeof fetchPriceState>[0];
  check('an error or an older database shows no line', (await fetchPriceState(stateDb(null, { code: 'PGRST202' }))).needsTerms === false && (await fetchPriceState(stateDb({ open: false, needs_terms: true }))).needsTerms === true && asked.every((a) => a === 'my_price_options'));
  const line = renderToStaticMarkup(React.createElement(PriceTermsView, { busy: false, note: null, termsHref: '/terms', privacyHref: '/privacy', onAccept: () => undefined }));
  check('the accept line has the two links and one button, with no price figure and no talk of a booking', /\/terms/.test(line) && /\/privacy/.test(line) && (line.match(/<button/g) ?? []).length === 1 && /I accept the new Terms and Privacy Policy/.test(line) && !/R\d/.test(line) && !/book/i.test(line), line);
  check('the Terms version setting starts empty and is asked by the price switches', /'tutor_price_since_terms_version', '""'/.test(read('supabase/migrations/20261217100000_tutor_price_terms.sql')) && /tutor_price_terms_ok\(c\.tutor_id\)/.test(read('supabase/migrations/20261217100000_tutor_price_terms.sql')));

  if (failed > 0) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('all ok');
}
void main();
