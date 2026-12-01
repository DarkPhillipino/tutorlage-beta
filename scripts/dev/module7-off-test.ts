// Module 7 is offered only where the database says so (PM lines 119 and 120). No network.
import { readFileSync } from 'node:fs';
import { fetchModule7Offered } from '../../src/lib/module7';
import { FOUNDING_COPY } from '../../src/lib/foundingList';

let failed = 0;
const check = (name: string, ok: boolean) => { console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}`); if (!ok) failed++; };
const db = (data: unknown, error: unknown = null) => ({ rpc: async () => ({ data, error }) });
const read = (f: string) => readFileSync(f, 'utf8');
(async () => {
  check('only a clear yes offers it: not an older database, a refusal, a thrown call or another answer', (await fetchModule7Offered(db(true))) && !(await fetchModule7Offered(db(false))) && !(await fetchModule7Offered(db(null, { code: 'PGRST202' }))) && !(await fetchModule7Offered(db('true'))) && !(await fetchModule7Offered({ rpc: () => { throw new Error('offline'); } })));
  check('the founding page words without the module name none', !/module|training/i.test(FOUNDING_COPY.signUpNow.startNoModule) && /\{module7 \? open\.start : open\.startNoModule\}/.test(read('src/pages/FoundingTutors.tsx')));
  const panel = read('src/components/Tier1Panel.tsx');
  check('the Teaching tab shows the module step only where offered, and numbers the steps', /\{module7 && <SafeguardingStep /.test(panel) && /step=\{module7 \? 3 : 2\}/.test(panel) && /modules\.filter\(\(m\) => m\.module !== 7\)/.test(panel));
  const off = read('supabase/migrations/20261202120000_module7_gate_off.sql');
  check('the database file keeps the switch off', /'module7_gate_on', 'false'::jsonb/.test(off));
  check('qualified credentials as the CEO listed them, and no student or higher certificate one', /'teaching_degree', 'teaching_degree_2y', 'teaching_degree_3y', 'teaching_degree_4y', 'sace_registered_teacher',\s+'sace_fet_subject_teacher', 'subject_leader', 'exam_marker', 'exam_moderator_examiner'\)\);/.test(read('supabase/migrations/20261202122000_module7_never_for_qualified.sql')));
  check('the sign-up page asks too before showing the module', read('src/components/SafeguardingCard.tsx').includes('fetchModule7Offered(supabase)]') && read('src/components/SafeguardingCard.tsx').includes('offered ? modules.find'));
  if (failed) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('ALL PASS');
})();
