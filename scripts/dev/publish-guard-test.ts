// Checks that scripts/publish-app.mjs refuses a branch that is behind the live code (PM lines 196 and 197, 14 Dec 2026). Run: npx tsx scripts/dev/publish-guard-test.ts
// Why: the script publishes the branch's WHOLE tree on top of origin/main, so a behind branch silently removes whatever went live after it started (it took a
// release off the live site for five minutes). Proved by running the real script in a throwaway repository with a local "origin": no network, nothing of
// this repository is read or changed except the two files the script itself needs, copied into the throwaway one.
import { execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}

const root = fileURLToPath(new URL('../../', import.meta.url));
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'tutorlage-publish-guard-'));
const emptyConfig = path.join(tmp, 'gitconfig');
fs.writeFileSync(emptyConfig, '[core]\n\tautocrlf = false\n'); // or Windows' own setting rewrites line ends and invents changes
const env: NodeJS.ProcessEnv = {
  ...process.env,
  GIT_CONFIG_GLOBAL: emptyConfig, // no signing, hooks path or identity from this computer
  GIT_AUTHOR_NAME: 'Test', GIT_AUTHOR_EMAIL: 'test@example.invalid', GIT_COMMITTER_NAME: 'Test', GIT_COMMITTER_EMAIL: 'test@example.invalid',
};
delete env.GIT_DIR;
delete env.GIT_WORK_TREE;
delete env.GIT_INDEX_FILE;

const origin = path.join(tmp, 'origin.git');
const work = path.join(tmp, 'work');
const other = path.join(tmp, 'other');
const git = (cwd: string, ...args: string[]): string => execFileSync('git', args, { cwd, env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
const commit = (cwd: string, file: string, text: string, message: string): void => {
  fs.mkdirSync(path.dirname(path.join(cwd, file)), { recursive: true });
  fs.writeFileSync(path.join(cwd, file), text);
  git(cwd, 'add', '-A');
  git(cwd, 'commit', '-q', '-m', message);
};
const publish = (...args: string[]) => spawnSync(process.execPath, ['scripts/publish-app.mjs', ...args], { cwd: work, env, encoding: 'utf8' });
const hasPublicMain = (): boolean => spawnSync('git', ['rev-parse', '--verify', '-q', 'refs/heads/public-main'], { cwd: work, env }).status === 0;
const live = (): string => git(origin, 'rev-parse', 'main');

try {
  git(tmp, 'init', '-q', '--bare', '-b', 'main', origin);
  git(tmp, 'init', '-q', '-b', 'main', work);
  git(work, 'remote', 'add', 'origin', origin);
  for (const file of ['scripts/publish-app.mjs', 'scripts/git-hooks/pre-push']) {
    fs.mkdirSync(path.dirname(path.join(work, file)), { recursive: true });
    fs.copyFileSync(path.join(root, file), path.join(work, file));
  }
  commit(work, 'app.txt', 'one\n', 'start');
  git(work, 'push', '-q', 'origin', 'main');

  // Someone else publishes while this branch is being worked on.
  git(tmp, 'clone', '-q', origin, other);
  commit(other, 'live.txt', 'somebody else went live\n', 'their release');
  git(other, 'push', '-q', 'origin', 'main');
  commit(work, 'app.txt', 'two\n', 'my change');

  const before = live();
  const refused = publish('My release');
  check('a behind branch is refused', refused.status === 1, `status ${refused.status} ${refused.stderr}`);
  check('it says in plain words that the branch is behind the live code and must be brought up to date', /behind the live code/.test(refused.stderr) && /git rebase origin\/main/.test(refused.stderr), refused.stderr);
  check('nothing is built: there is no public-main, and origin is untouched', !hasPublicMain() && live() === before);
  const forced = publish('My release', '--allow-dirty', '--keep-published=app.txt');
  check('no flag skips it', forced.status === 1 && !hasPublicMain(), `status ${forced.status} ${forced.stderr}`);

  git(work, 'fetch', '-q', 'origin');
  git(work, 'rebase', '-q', 'origin/main');
  // A file that must stay private, so that the next step is the real case: the published commit differs from the branch.
  commit(work, 'Drake/note.md', 'private\n', 'a private note');
  const accepted = publish('My release');
  check('a current branch is accepted', accepted.status === 0 && hasPublicMain(), `status ${accepted.status} ${accepted.stderr}`);
  const files = hasPublicMain() ? git(work, 'ls-tree', '-r', '--name-only', 'public-main').split('\n') : [];
  check('what it builds sits on origin/main, keeps their release and leaves the private file out',
    hasPublicMain() && git(work, 'rev-parse', 'public-main^') === before && files.includes('live.txt') && files.includes('app.txt') && !files.includes('Drake/note.md'), files.join(' '));

  check('the published commit is under the Tutorlage identity, though git on this computer says otherwise',
    hasPublicMain() && git(work, 'log', '-1', '--format=%an|%ae|%cn|%ce', 'public-main') === 'Tutorlage|noreply@tutorlage.com|Tutorlage|noreply@tutorlage.com');
  const byHand = git(work, 'commit-tree', 'public-main^{tree}', '-p', 'public-main^', '-m', 'made by hand');
  const pushed = spawnSync('git', ['push', '-q', 'origin', `${byHand}:main`], { cwd: work, env, encoding: 'utf8' });
  check('pushing a commit under any other identity is refused', pushed.status !== 0 && /Tutorlage identity/.test(pushed.stderr) && live() === before, `status ${pushed.status} ${pushed.stderr}`);

  // After it is pushed, the branch it came from does not contain the public commit yet.
  git(work, 'push', '-q', 'origin', 'public-main:main');
  commit(work, 'app.txt', 'three\n', 'my next change');
  const again = publish('My next release');
  check('after a publish the same branch is refused until it takes origin/main in', again.status === 1 && /behind the live code/.test(again.stderr), `status ${again.status} ${again.stderr}`);
  git(work, 'fetch', '-q', 'origin');
  // The published commit holds "two" and the branch now holds "three" on the same line, so this conflicts; the person keeps their newer line (-X ours).
  git(work, 'merge', '-q', '-X', 'ours', '--no-edit', 'origin/main');
  const merged = publish('My next release');
  check('with origin/main brought in it is accepted, and the private file stays in the branch and out of what is published',
    merged.status === 0 && fs.existsSync(path.join(work, 'Drake/note.md')) && git(work, 'rev-parse', 'public-main^') === live() && !git(work, 'ls-tree', '-r', '--name-only', 'public-main').includes('Drake/'),
    `status ${merged.status} ${merged.stderr}`);
} finally {
  fs.rmSync(tmp, { recursive: true, force: true });
}

console.log(failed === 0 ? '\nall checks passed' : `\n${failed} FAILED`);
process.exit(failed === 0 ? 0 : 1);
