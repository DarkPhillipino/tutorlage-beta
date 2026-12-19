// Builds the commit that may go to GitHub: the app's files from the current commit, without Drake/,
// CLAUDE.md or any CONTEXT.md (the CEO's rule, 2026-10-02; the repository is public), on top of
// origin/main. Saves it as the local branch `public-main` and prints what changed. It does NOT push:
// pushing is a separate step, `git push origin public-main:main`, and needs the CEO's go-ahead.
//
// Run from the working branch with everything committed:  node scripts/publish-app.mjs ["message"] [--allow-dirty] [--keep-published=path,path]
// (the message, if given, must be the first argument)
// --keep-published=a,b: for each listed path, publish the version that origin/main already has (or leave the file out if
// origin/main has none), whatever the current commit holds. This is how code that is committed locally but not yet released
// (for example the scheduled-pulse code) is held back from one publish.
// It also installs the pre-push hook (scripts/git-hooks/pre-push) that refuses any push carrying those
// paths.
// It refuses a branch that does not contain origin/main (git merge-base --is-ancestor origin/main HEAD). After a publish the public commit is not
// in the branch it was built from, so bring origin/main into that branch before publishing from it again (lines changed since then will conflict: keep the
// newer ones).
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

// Also private: the seed that loads the Tier 1 tutor test's items WITH their answer keys (found 12 Oct: it was
// tracked and would have been published; publishing the keys would make the test worthless).
// (Its generator, build-tier1-items-sql.mjs, only exists to read the private item bank, so it stays private too.)
// admin/ (the self-updating admin app) is private too since 18 Nov 2026 (CEO: "stop admin being in the public repository").
const PRIVATE = /^Drake\/|^admin\/|^CLAUDE\.md$|(^|\/)CONTEXT\.md$|(^|\/)[^/]*items_seed\.sql$|(^|\/)build-tier1-items-sql\.mjs$/;
// A second, content-based guard: nothing in the published tree may insert Tier 1 items, whatever the file is called.
const KEY_CONTENT = 'insert into (public\\.)?tier1_items';
const keepArg = process.argv.find((a) => a.startsWith('--keep-published='));
const keepPublished = keepArg ? keepArg.slice('--keep-published='.length).split(',').filter(Boolean) : [];
const git = (args, opts = {}) => execFileSync('git', args, { encoding: 'utf8', ...opts }).trim();
// PM line 223 (CEO, 19 Dec 2026): the public repository carries no personal address. The published commit is always this identity, whatever
// this computer's git settings say; the pre-push hook refuses any other.
const PUBLISHER = { name: 'Tutorlage', email: 'noreply@tutorlage.com' };

// --allow-dirty: publish the current commit even though other tracked files have uncommitted changes (work in
// progress that is not ready, for example). Only the commit is ever published; the changes stay local. Say so
// to the CEO when you use it.
const allowDirty = process.argv.includes('--allow-dirty');
if (git(['status', '--porcelain', '--untracked-files=no'])) {
  if (!allowDirty) {
    console.error('Commit or put aside your changes first: this publishes the current commit only. (Or pass --allow-dirty to publish the commit and leave the uncommitted changes out.)');
    process.exit(1);
  }
  console.log('Note: uncommitted changes exist and are NOT part of what is published (only the current commit is).');
}

// The hook lives in the repository's shared hooks folder, so it guards every worktree.
const hooksDir = path.resolve(git(['rev-parse', '--git-common-dir']), 'hooks');
fs.mkdirSync(hooksDir, { recursive: true });
fs.copyFileSync(path.resolve('scripts/git-hooks/pre-push'), path.join(hooksDir, 'pre-push'));
fs.chmodSync(path.join(hooksDir, 'pre-push'), 0o755);

git(['fetch', '--quiet', 'origin', 'main']);
// PM lines 196 and 197 (14 Dec 2026): what is published is this commit's WHOLE tree on top of origin/main, so a branch that does not contain
// origin/main silently removes whatever went live after it started (it took a release off the live site for five minutes that day). No flag skips this.
try {
  git(['merge-base', '--is-ancestor', 'origin/main', 'HEAD'], { stdio: 'pipe' });
} catch (error) {
  if (error.status !== 1) throw error; // 1 is git's "no"; anything else is git failing
  console.error('Stopped: this branch is behind the live code. origin/main has changes that this branch does not contain, so publishing it would remove them from the live site.');
  console.error('Bring it up to date first (git rebase origin/main, or git merge origin/main), settle anything that conflicts, test again, then run this script again.');
  process.exit(1);
}
const head = git(['rev-parse', '--short', 'HEAD']);
const indexFile = path.join(os.tmpdir(), `tutorlage-publish-${process.pid}.index`);
const env = { ...process.env, GIT_INDEX_FILE: indexFile };
try {
  git(['read-tree', 'HEAD'], { env });
  const remove = git(['ls-files'], { env }).split('\n').filter((p) => p && PRIVATE.test(p));
  if (remove.length) {
    execFileSync('git', ['update-index', '--force-remove', '--stdin'], { env, input: remove.join('\n') + '\n' });
  }
  for (const p of keepPublished) {
    let published = '';
    try {
      published = git(['ls-tree', 'origin/main', '--', p]);
    } catch {
      // not in origin/main
    }
    if (published) {
      const [meta, name] = published.split('	');
      const [mode, , sha] = meta.split(' ');
      execFileSync('git', ['update-index', '--add', '--cacheinfo', `${mode},${sha},${name}`], { env });
    } else {
      execFileSync('git', ['update-index', '--force-remove', '--', p], { env });
    }
  }
  const tree = git(['write-tree'], { env });
  const leaked = git(['ls-tree', '-r', '--name-only', tree]).split('\n').filter((p) => PRIVATE.test(p));
  if (leaked.length) throw new Error(`Private files still in the tree: ${leaked.join(', ')}`);
  let keyFiles = [];
  try {
    keyFiles = git(['grep', '-l', '-i', '-E', KEY_CONTENT, tree]).split('\n').filter(Boolean);
  } catch {
    // git grep exits 1 when nothing matches: that is the good case.
  }
  if (keyFiles.length) throw new Error(`Files that insert Tier 1 test items (answer keys) are still in the tree: ${keyFiles.join(', ')}`);

  if (tree === git(['rev-parse', 'origin/main^{tree}'])) {
    console.log('Nothing to publish: GitHub main already has exactly these files.');
    process.exit(0);
  }
  const message =
    (process.argv[2] ?? `Publish app code from ${head}`) +
    `\n\nBuilt by scripts/publish-app.mjs from ${head}, without Drake/, CLAUDE.md or CONTEXT.md files.` +
    '\n\nCo-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>';
  const identity = { ...process.env, GIT_AUTHOR_NAME: PUBLISHER.name, GIT_AUTHOR_EMAIL: PUBLISHER.email, GIT_COMMITTER_NAME: PUBLISHER.name, GIT_COMMITTER_EMAIL: PUBLISHER.email };
  const commit = git(['commit-tree', tree, '-p', 'origin/main', '-m', message], { env: identity });
  const wrote = git(['log', '-1', '--format=%an|%ae|%cn|%ce', commit]);
  if (wrote !== [PUBLISHER.name, PUBLISHER.email, PUBLISHER.name, PUBLISHER.email].join('|')) throw new Error('Stopped: the commit did not come out under the Tutorlage identity, so nothing is published.');
  git(['update-ref', 'refs/heads/public-main', commit]);

  console.log(`public-main = ${commit.slice(0, 7)} (on top of origin/main), ${remove.length} private files left out.`);
  console.log(git(['diff', '--stat', 'origin/main', commit]));
  console.log('\nNot pushed. When the CEO says go:  git push origin public-main:main');
} finally {
  fs.rmSync(indexFile, { force: true });
}
