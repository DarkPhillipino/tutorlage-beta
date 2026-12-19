// Academy D28 (PM line 219 (a)): the tutor's stage page and the request to have a restriction or suspension looked at again. Run: npx tsx scripts/dev/academy-stage-page-test.ts
// Proves, with a fake database client and rendered markup: the calls use the database's names and send no tutor id; the refusals read as plain sentences; the page shows the stated
// reason and the right block for each state of the request; it is "not found" (onClosed) while the database says the Academy is off; the notice on the Teaching page only
// appears for a narrowed or paused tutor; the bell notices open the stage page; the address is wired and noindex; no booking, payment, accreditation, licence, SACE or "expert" words.
// It does NOT prove the database behaviour (supabase/tests/academy_stage_followups.sql, rolled back) or how it looks (checked by eye at 1280x585 and 1920x1080).
import { readFileSync } from 'node:fs';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import {
  OUTCOME_WORDS, STAGE_PATH, STAGE_PLAIN, STAGE_TITLE, appealView, loadStage, needsStageNotice, sendAppeal, stageError, statementOk, type StageInfo, type TutorStage,
} from '../../src/lib/academyStage';
import { notificationTarget } from '../../src/lib/notificationTarget';
import { PAGE_META } from '../../src/lib/pageMeta';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const read = (p: string) => readFileSync(p, 'utf8').replace(/\r\n/g, '\n');
function fake(data: unknown = null, error: { message: string } | null = null) {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const db = { rpc: async (fn: string, args?: Record<string, unknown>) => { calls.push({ fn, args: args ?? {} }); return { data, error }; } };
  return { db, calls };
}
const info = (over: Partial<Extract<StageInfo, { available: true }>> = {}): StageInfo => ({
  available: true, stage: 'suspended', can_appeal: true, window_ends: '2027-01-17T09:00:00+00:00', decided_on: '2026-12-18T09:00:00+00:00', reason: 'Concern about the lesson plans.', appeal: null, ...over,
});

(async () => {
  // calls
  let f = fake({ available: false }); const off = await loadStage(f.db);
  check('the stage call has the database’s name and no argument (no tutor id)', f.calls[0].fn === 'my_academy_stage_appeal' && Object.keys(f.calls[0].args).length === 0 && off.available === false);
  f = fake('id'); await sendAppeal(f.db, '  I would like this looked at again, thank you.  ');
  check('the request has the database’s name, the trimmed statement and nothing else', f.calls[0].fn === 'appeal_my_academy_stage' && JSON.stringify(f.calls[0].args) === JSON.stringify({ p_statement: 'I would like this looked at again, thank you.' }));
  const codes = ['academy_not_available', 'not_a_tutor', 'nothing_to_appeal', 'appeal_window_closed', 'already_appealed', 'statement_needed'];
  const refusals = codes.map((c) => stageError({ message: `ERROR: ${c}` }));
  check('every refusal reads as its own plain sentence', new Set(refusals).size === codes.length && refusals.every((w) => /^[A-Z]/.test(w) && w.endsWith('.') && !/_/.test(w)), refusals.join(' | '));
  check('an unknown error does not leak technical text', !/xyz/.test(stageError({ message: 'xyz boom' })));
  f = fake(null, { message: 'ERROR: already_appealed' }); let m = ''; try { await sendAppeal(f.db, 'a statement that is long enough'); } catch (e) { m = (e as Error).message; }
  check('a refusal is thrown as a sentence', m === stageError({ message: 'already_appealed' }));
  check('the statement is 20 to 2000 characters, counted without the edges', !statementOk('too short') && statementOk('a statement that is long enough') && !statementOk('x'.repeat(2001)) && !statementOk('   ' + 'x'.repeat(10) + '   '));

  // what each state shows
  check('suspended and inside the window: the tutor can ask', appealView(info()).kind === 'can_ask');
  check('an open request: waiting; a claimed one says a reviewer is on it', appealView(info({ can_appeal: false, appeal: { status: 'open', outcome: null, asked_at: 'x', decided_at: null } })).kind === 'waiting'
    && (appealView(info({ can_appeal: false, appeal: { status: 'claimed', outcome: null, asked_at: 'x', decided_at: null } })) as { claimed: boolean }).claimed === true);
  check('a decided request shows its outcome', appealView(info({ stage: 'provisional', can_appeal: false, reason: null, appeal: { status: 'decided', outcome: 'upheld', asked_at: 'x', decided_at: '2026-12-20T09:00:00+00:00' } })).kind === 'decided');
  check('suspended, window gone, nothing asked: the window has closed', appealView(info({ can_appeal: false })).kind === 'window_closed');
  check('a provisional tutor with no request has nothing to ask about', appealView(info({ stage: 'provisional', can_appeal: false, reason: null })).kind === 'none');
  check('the Academy off: nothing', appealView({ available: false }).kind === 'none');
  check('the Teaching page notice is only for a narrowed or paused tutor', needsStageNotice(info()) && needsStageNotice(info({ stage: 'restricted' })) && !needsStageNotice(info({ stage: 'provisional' })) && !needsStageNotice({ available: false }));
  const stages: TutorStage[] = ['not_started', 'in_training', 'foundations_completed', 'competency_assessed', 'provisional', 'established', 'restricted', 'suspended', 'legacy'];
  check('all nine stages have a title and a sentence', stages.every((s) => STAGE_TITLE[s].length > 5 && STAGE_PLAIN[s].endsWith('.')));
  check('the three outcomes have a sentence and say who looked at it', (['upheld', 'dismissed', 'moot'] as const).every((o) => OUTCOME_WORDS[o].endsWith('.')) && /took no part/.test(OUTCOME_WORDS.upheld + OUTCOME_WORDS.dismissed));

  // the page
  const page = read('src/pages/AcademyStage.tsx'); const lib = read('src/lib/academyStage.ts'); const notice = read('src/components/StageNotice.tsx');
  const app = read('src/App.tsx'); const main = read('src/main.tsx');
  check('while the Academy is off the page tells App, which shows "not found"', /if \(!s\.available\) \{ onClosed\(\); return; \}/.test(page) && /onStagePage && stageClosed\) return <NotFound/.test(app));
  check('the page shows the stated reason and the request form with a counter and at least 20 characters', /data-reason/.test(page) && /info\.reason/.test(page) && /data-count/.test(page) && /statementOk\(statement\)/.test(page));
  check('the page names no reviewer and shows no note of anyone but the stated reason', !/reviewer_id|reviewer_name|decided_by|\.note\b/.test(page + lib + notice));
  check('the bell notices about the stage open the stage page', ['academy_stage_changed', 'academy_appeal_received', 'academy_appeal_decided'].every((t) => notificationTarget(t) === 'stage') && notificationTarget('wallet_topup') === 'wallet' && notificationTarget('safeguarding_correction') === 'safeguarding');
  check('the address is wired: route, signed-out redirect, App, noindex page entry', /path="\/teaching\/stage"/.test(main) && /pathname === '\/teaching\/stage'/.test(main) && STAGE_PATH === '/teaching/stage' && /onStagePage && role === 'tutor'/.test(app)
    && PAGE_META.some((p) => p.path === '/teaching/stage' && p.index === false));
  check('a family or a learner is sent away (tutors only)', /if \(!onStagePage \|\| !role\) return;\n    if \(role !== 'tutor'\) navigate\('\/', \{ replace: true \}\)/.test(app));
  check('the Teaching page shows the notice only through StageNotice, which shows nothing on any doubt', /<StageNotice \/>/.test(read('src/components/TeachingPage.tsx')) && /\.catch\(\(\) => undefined\)/.test(notice) && /needsStageNotice\(info\)/.test(notice));
  const all = [page, lib, notice].join('\n');
  const words = all.replace(/\/\/.*$/gm, '').replace(/\{\/\*[\s\S]*?\*\/\}/g, '');
  check('no booking, payment, wallet, refund or cancellation words on the page (comments aside)', !/\b(book(ing|ed)?|pay(ment|ing)?|wallet|refund|cancel(led|lation)?|checkout|price)\b/i.test(words), (words.match(/\b(book\w*|pay\w*|wallet|refund|cancel\w*|checkout|price)\b/i) ?? [])[0]);
  check('no accreditation, licence, SACE or expert wording; no AI decision wording', !/accredit|licen[cs]e|\bSACE\b|\bexpert\b|\bAI\b|machine learning/i.test(all));
  check('the page sends only the request, with no tutor id', !/(tutor|profile|user)_?id/i.test(lib.replace(/\/\/.*$/gm, '')));
  console.log(failed ? `${failed} FAILED` : 'ALL OK');
  process.exit(failed ? 1 : 0);
})();
