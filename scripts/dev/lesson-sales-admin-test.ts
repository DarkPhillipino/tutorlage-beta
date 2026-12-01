// The admin figure for lesson sales over any 12 months (PM line 128, F12): the admin side of migration 20261212120000_lesson_sales_watch.sql.
// Run: npx tsx scripts/dev/lesson-sales-admin-test.ts
// Proves, with a fake client and the screen drawn to markup: the one function is asked, nothing is drawn while it is switched off or missing, an unreadable
// answer is never shown as no sales, the two warnings are worded, and the figures appear. The SQL is proved by supabase/tests/lesson_sales_watch.sql.
import { createRequire } from 'node:module';
import { fetchLessonSales, monthWords, salesRand, salesWarningText, type WalletAdminClient } from '../../admin/src/lib/walletAdmin';
import { WalletBalancesBody } from '../../admin/src/components/WalletBalancesBody';

const adminRequire = createRequire(new URL('../../admin/package.json', import.meta.url));
const AdminReact = adminRequire('react') as typeof import('react');
const renderAdmin = (adminRequire('react-dom/server') as typeof import('react-dom/server')).renderToStaticMarkup;

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const words = (h: string) => h.replace(/<[^>]+>/g, ' ').replace(/&#x27;|&apos;/g, "'").replace(/\s+/g, ' ');
const calls: { fn: string; args: unknown }[] = [];
const client = (answer: unknown, error: unknown = null) => ({ rpc: async (fn: string, args: unknown) => { calls.push({ fn, args }); return { data: answer, error }; } }) as unknown as WalletAdminClient;
const good = {
  on: true, as_at: '2026-12-01', warning_rand: 1500000, last_12_months_rand: 1234567.5, of_which_card_rand: 500, highest_12_months_rand: 1600000,
  highest_12_months_to: '2026-11', booked_ahead_rand: 4600, warning: 'reached', months: [{ month: '2026-12', rand: 280 }, { month: '2026-11', rand: 120000 }],
};

const run = async () => {
  const r = await fetchLessonSales(client(good));
  check('it asks the one function, with nothing', JSON.stringify(calls.at(-1)) === JSON.stringify({ fn: 'admin_lesson_sales', args: {} }));
  check('the figures are read', r?.state === 'ok' && r.sales.last12Rand === 1234567.5 && r.sales.highest12Rand === 1600000 && r.sales.bookedRand === 4600 && r.sales.cardRand === 500 && r.sales.warning === 'reached' && r.sales.months.length === 2);
  check('switched off: nothing is drawn', (await fetchLessonSales(client({ on: false }))) === null);
  check('a database without the function: nothing is drawn', (await fetchLessonSales(client(null, { code: 'PGRST202', message: 'Could not find the function' }))) === null);
  check('a refusal or a fault says so', (await fetchLessonSales(client(null, { code: '42501', message: 'Finance admins only' })))?.state === 'error'
    && (await fetchLessonSales({ rpc: async () => { throw new Error('down'); } } as unknown as WalletAdminClient))?.state === 'error');
  check('an answer without the figures is a fault, never "R0 of sales"', (await fetchLessonSales(client({ on: true })))?.state === 'error');
  check('amounts are grouped and months worded', salesRand(1500000) === 'R1 500 000' && salesRand(280) === 'R280' && monthWords('2026-11') === 'November 2026');
  const sales = r?.state === 'ok' ? r.sales : null;
  check('the reached warning names the amount, the PM, the written view and the plan', !!sales && /Lesson sales have reached R1 500 000 within 12 months\. Tell the PM now: our written view .* agent or the seller .* raised commission plan/.test(salesWarningText(sales) ?? ''));
  check('the expected warning says "will reach"; none says nothing', !!sales && /will reach R1 500 000/.test(salesWarningText({ ...sales, warning: 'expected' }) ?? '') && salesWarningText({ ...sales, warning: null }) === null);
  const props = { totals: { state: 'not_available' as const, note: 'x' }, list: { state: 'ok' as const, wallets: [] }, term: '', onTerm: () => undefined, onSearch: () => undefined, selected: null, onSelect: () => undefined,
    check: { state: 'idle' as const }, onRunCheck: () => undefined, canAdjust: false, onAdjust: async () => null, onRetry: () => undefined };
  const shown = renderAdmin(AdminReact.createElement(WalletBalancesBody, { ...props, lessonSales: r }));
  check('the screen shows the warning, the three figures, what is counted and the months', /data-sales-warning="reached"/.test(shown) && /Last 12 months/.test(words(shown)) && /R1 234 568/.test(words(shown)) && /R1 600 000/.test(words(shown))
    && /ending November 2026/.test(words(shown)) && /R4 600/.test(words(shown)) && /Money added to a wallet is not a sale/.test(words(shown)) && /Month by month/.test(words(shown)) && /R120 000/.test(words(shown)), words(shown).slice(0, 400));
  const quiet = renderAdmin(AdminReact.createElement(WalletBalancesBody, { ...props, lessonSales: r?.state === 'ok' ? { state: 'ok' as const, sales: { ...r.sales, warning: null } } : null }));
  check('no warning, no warning box', /data-lesson-sales/.test(quiet) && !/data-sales-warning/.test(quiet));
  check('switched off or not read: the screen is as before', !/data-lesson-sales|Lesson sales/.test(renderAdmin(AdminReact.createElement(WalletBalancesBody, { ...props, lessonSales: null }))) && !/data-lesson-sales/.test(renderAdmin(AdminReact.createElement(WalletBalancesBody, props))));
  console.log(failed ? `${failed} FAILED` : 'ALL PASS');
  process.exit(failed ? 1 : 0);
};
void run();
