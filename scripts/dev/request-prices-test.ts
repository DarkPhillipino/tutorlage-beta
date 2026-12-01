// The tutor's price on requests and a price the family names (PM line 128 F4), switched off: the app's side. The database rules and money are proved by
// supabase/tests/request_prices.sql. Run: npx tsx scripts/dev/request-prices-test.ts
import { readFileSync } from 'node:fs';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { REQUEST_PRICE_COPY, fetchFamilyNamed, fetchRequestPriceOptions, parseRequestPriceOptions, readNamedPrice } from '../../src/lib/requestPrice';
import { RequestPriceBox } from '../../src/components/RequestPriceBox';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');

async function main() {
  const raw = { open: true, tutor_price: 230, named: true, min: 50, max: 230 };
  const o = parseRequestPriceOptions(raw)!;
  check('the options are read; closed, odd and empty answers show nothing', o.tutorPrice === 230 && o.named && o.min === 50 && o.max === 230 && parseRequestPriceOptions({ open: false }) === null && parseRequestPriceOptions(null) === null
    && parseRequestPriceOptions({ ...raw, tutor_price: null, named: false }) === null && parseRequestPriceOptions({ ...raw, max: 'x' }) === null && parseRequestPriceOptions({ ...raw, max: 50, tutor_price: null }) === null);
  const typed = ['', '  ', '230', 'R120', '50', '229'].map((t) => String(readNamedPrice(t, o))).join(' ');
  check('nothing typed and the full price are nothing named; R50 to one under are offered', typed === 'null null null 120 50 229', typed);
  const wrong = ['49', '231', '12.5', '-80', 'abc', '1000000'].map((t) => String(readNamedPrice(t, o)));
  check('anything else cannot be sent', wrong.every((w) => w === 'wrong'), wrong.join(' '));
  check('with naming closed, whatever was typed counts for nothing', readNamedPrice('60', { ...o, named: false }) === null && readNamedPrice('60', null) === null);
  const calls: unknown[] = [];
  const db = (data: unknown, error: unknown = null) => ({ rpc: async (fn: string, args?: unknown) => { calls.push([fn, args]); return { data, error }; } }) as unknown as Parameters<typeof fetchRequestPriceOptions>[0];
  await fetchRequestPriceOptions(db(raw), '2C', null);
  check('the database is asked for the level and the tutor', JSON.stringify(calls) === '[["request_price_options",{"p_level":"2C","p_tutor":null}]]', JSON.stringify(calls));
  const broken = { rpc: async () => { throw new Error('offline'); } } as unknown as Parameters<typeof fetchRequestPriceOptions>[0];
  check('an older database or a failure: closed, and no request is marked', (await fetchRequestPriceOptions(db(null, { code: 'PGRST202' }), '2C', null)) === null && (await fetchRequestPriceOptions(broken, '2C', null)) === null
    && (await fetchFamilyNamed(db(null, { code: 'PGRST202' }))).size === 0 && (await fetchFamilyNamed(broken)).size === 0 && (await fetchFamilyNamed(db(null))).size === 0);
  check('the requests the family named come back by request', (await fetchFamilyNamed(db([{ id: 'a', price_rand: 120 }, { id: 'b', price_rand: 0 }]))).get('a') === 120);
  const box = (options: typeof o | null, text: string) => renderToStaticMarkup(React.createElement(RequestPriceBox, { options, text, tutorName: 'Thandi', onText: () => undefined }));
  const open = box(o, '120');
  check('the box says the tutor\'s price, the range, that a tutor may leave it, and no codes', /Thandi’s price: R230 an hour\./.test(open) && /from R50 to R229/.test(open) && /accepts it or leaves it/.test(open) && /Discount codes do not apply/.test(open) && /You are offering R120 an hour\./.test(open), open);
  check('a wrong price is said and marked', /aria-invalid="true"/.test(box(o, '10')) && /Name a whole-rand price from R50 to R229/.test(box(o, '10')));
  check('closed: no box; tutor price only: no input', box(null, '') === '' && !/<input/.test(box({ ...o, named: false }, '')) && /R230 an hour/.test(box({ ...o, named: false }, '')));
  check('what the tutor reads', REQUEST_PRICE_COPY.tutorSees(120) === 'The family named this price: R120 an hour. Accept it or leave it.');

  const migration = read('supabase/migrations/20261216100000_request_prices.sql');
  check('both switches start off; the reads may be retried', /'price_on_requests_enabled', 'false'/.test(migration) && /'family_price_enabled', 'false'/.test(migration) && ['request_price_options', 'family_named_requests'].every((f) => read('src/lib/readTimeout.ts').includes(`'${f}'`)));
  const prices = read('src/components/PricesPage.tsx');
  check('the request screen never sends the full price for a wrong one, asks no discount on a named price, and sends it', /priceChoice\.named === 'wrong' && priceChoice\.options\) \{\n\s*setSendError/.test(prices)
    && /usePromoQuote\(walletMode && namedPrice === null,/.test(prices) && /familyPriceRand: namedPrice,/.test(prices) && /familyPriceRand \? \{ family_price_rand: familyPriceRand \}/.test(read('src/lib/queries.ts')));
  check('a booking from a tutor\'s page has no price box', !/RequestPriceBox|familyPriceRand/.test(read('src/components/TutorBookingPage.tsx')));
  console.log(failed ? `${failed} FAIL` : 'request prices: all ok');
  process.exit(failed ? 1 : 0);
}
void main();
