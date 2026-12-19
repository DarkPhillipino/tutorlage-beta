// The Library reader (PM line 222 part C): what it asks the database, and that nothing on the site reaches it. No network, no database.
// Run: npx tsx scripts/dev/library-reader-test.ts
import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { libraryError, loadAds, type LibraryRpcClient } from '../../src/lib/library';
import { PAGE_META } from '../../src/lib/pageMeta';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}

function client(answer: () => { data: unknown; error: { message?: string } | null }, calls: string[]): LibraryRpcClient {
  return {
    rpc: async (name) => { calls.push(name); return answer(); },
    storage: { from: () => ({ createSignedUrl: async () => ({ data: null, error: null }) }) },
  };
}

const good = { event_id: 'a', placement: 'header', provider: 'mock', text: 'made up' };

async function main() {
  let calls: string[] = [];
  const owner = await loadAds(client(() => ({ data: [good], error: null }), calls), 'e', { ads: false });
  check('a page that may not carry advertisements causes no request at all', owner.length === 0 && calls.length === 0, calls.join(','));
  calls = [];
  const sub = await loadAds(client(() => ({ data: [good, { event_id: 'b', placement: 'popup', provider: 'mock', text: 'no' }], error: null }), calls), 'e', { ads: true });
  check('one request, and only header or footer placements are kept', calls.length === 1 && sub.length === 1 && sub[0].placement === 'header');
  calls = [];
  check('an error from the database gives no advertisement', (await loadAds(client(() => ({ data: null, error: { message: 'x' } }), calls), 'e', { ads: true })).length === 0);
  check('a broken connection gives no advertisement', (await loadAds(client(() => { throw new Error('offline'); }, calls), 'e', { ads: true })).length === 0);
  check('nonsense in place of a list gives no advertisement', (await loadAds(client(() => ({ data: { a: 1 }, error: null }), calls), 'e', { ads: true })).length === 0);
  check('refusals are said in plain words', libraryError(new Error('library_not_available')) === 'The Library is not available.' && !/_/.test(libraryError(new Error('no_access'))) && !/pg_|sql/i.test(libraryError(new Error('PGRST202: x'))));

  const walk = (dir: string, out: string[] = []): string[] => {
    for (const name of readdirSync(dir)) {
      const p = join(dir, name);
      if (statSync(p).isDirectory()) walk(p, out);
      else if (/\.(ts|tsx)$/.test(name)) out.push(p.replace(/\\/g, '/'));
    }
    return out;
  };
  const importers = walk('src').filter((f) => !/^src\/(dev\/|pages\/LibraryReader\.tsx$|lib\/library\.ts$)/.test(f) && /from '[^']*(LibraryReader|lib\/library|\/library)'|import\('[^']*LibraryReader/.test(readFileSync(f, 'utf8')));
  check('nothing in the app imports the reader: there is no route to it', importers.length === 0, importers.join(' '));
  check('no page, address or description on the site mentions the Library', PAGE_META.every((p) => !/library/i.test(`${p.path} ${p.title} ${p.description}`)));
  check('the preview page is not part of the build', !/dev-library/.test(readFileSync('vite.config.ts', 'utf8')) && (!existsSync('dist') || !existsSync('dist/dev-library-reader.html')));

  console.log(failed ? `\n${failed} check(s) FAILED` : '\nall library reader checks passed');
  process.exit(failed ? 1 : 0);
}
void main();
