// The /teach experiment and the recruitment counts (CEO's recruitment conversion specification, 10 Dec 2026): the rules that run in the browser.
// No network, no browser.
import { readFileSync } from 'node:fs';
import {
  COMBINED_TREATMENT, CONTROL_TREATMENT, TEACH_ASSIGNMENT_KEY, TEACH_COPY, TEACH_EXPERIMENT, TEACH_PREVIEW_KEY, type TeachExperimentConfig, type TeachStore,
  bucketOf, readAssignment, resolveTeachDesign, usesRefinedLayout, variantForBucket,
} from '../../src/lib/teachExperiment';
import { RECRUITMENT_EVENTS, buildRecruitmentPayload, deviceCategory, keptSide, previewIsOn, signUpFaultCode } from '../../src/lib/recruitmentAnalytics';

let failed = 0;
const check = (name: string, ok: boolean, got: unknown = '') => { console.log(ok ? `ok   ${name}` : `FAIL ${name} ${JSON.stringify(got)}`); if (!ok) failed++; };
const memory = (seed: Record<string, string> = {}): TeachStore & { map: Map<string, string> } => {
  const map = new Map(Object.entries(seed));
  return { map, getItem: (k) => map.get(k) ?? null, setItem: (k, v) => void map.set(k, v) };
};
const uuid = (i: number) => `${i.toString(16).padStart(8, '0')}-aaaa-4bbb-8ccc-${(i * 7919).toString(16).padStart(12, '0')}`;
const on = (over: Partial<TeachExperimentConfig> = {}): TeachExperimentConfig => ({ ...TEACH_EXPERIMENT, enabled: true, ...over });

// The switch as it ships
// Switched ON 11 Dec 2026 (the CEO). What runs must be E01 exactly: 50/50, and only the supporting line differs from the control.
check('the running experiment is E01: teach_copy_v1, 50/50, description only', TEACH_EXPERIMENT.enabled === true && TEACH_EXPERIMENT.experimentId === 'teach_copy_v1'
  && TEACH_EXPERIMENT.controlWeight === 0.5 && TEACH_EXPERIMENT.treatmentWeight === 0.5
  && JSON.stringify(TEACH_EXPERIMENT.treatment) === JSON.stringify({ ...CONTROL_TREATMENT, improvedDescription: true }));
check('the first experiment changes the supporting line only (spec E01)', JSON.stringify(TEACH_EXPERIMENT.treatment) === JSON.stringify({ ...CONTROL_TREATMENT, improvedDescription: true }), TEACH_EXPERIMENT.treatment);
check('the combined treatment has every change on, the control none', Object.values(COMBINED_TREATMENT).every(Boolean) && Object.values(CONTROL_TREATMENT).every((v) => !v));
check('the flags can be set one by one (seven separate switches)', Object.keys(CONTROL_TREATMENT).length === 7);
check('off: everybody sees the control and nothing is recorded as an exposure', (() => {
  const d = resolveTeachDesign({ ...TEACH_EXPERIMENT, enabled: false }, uuid(1), memory());
  return d.variantId === 'control' && !d.inExperiment && d.experimentId === null && Object.values(d.flags).every((v) => !v);
})());
check('off: no placement is written to the browser', (() => { const s = memory(); resolveTeachDesign({ ...TEACH_EXPERIMENT, enabled: false }, uuid(1), s); return s.map.size === 0; })());

// Placement
check('the bucket is a number from 0 up to 1', Array.from({ length: 500 }, (_, i) => bucketOf('teach_copy_v1', uuid(i))).every((b) => b >= 0 && b < 1));
check('the same browser always gets the same bucket (also in capitals)', bucketOf('teach_copy_v1', uuid(42)) === bucketOf('teach_copy_v1', uuid(42).toUpperCase()));
check('a new experiment name places people afresh', Array.from({ length: 50 }, (_, i) => i).some((i) => variantForBucket(bucketOf('teach_copy_v1', uuid(i)), 1, 1) !== variantForBucket(bucketOf('teach_refined_v1', uuid(i)), 1, 1)));
const split = (() => { let t = 0; for (let i = 0; i < 10000; i += 1) if (variantForBucket(bucketOf('teach_copy_v1', `${uuid(i)}`), 0.5, 0.5) === 'treatment') t += 1; return t; })();
check('50/50 weights split 10 000 browsers close to half (4 800 to 5 200)', split > 4800 && split < 5200, split);
const split90 = (() => { let t = 0; for (let i = 0; i < 10000; i += 1) if (variantForBucket(bucketOf('teach_copy_v1', uuid(i)), 0.9, 0.1) === 'treatment') t += 1; return t; })();
check('90/10 weights give about a tenth the treatment (800 to 1 200)', split90 > 800 && split90 < 1200, split90);
check('a zero, negative or broken treatment weight means control for everybody', [0, -1, Number.NaN].every((w) => variantForBucket(0.99, 0.5, w) === 'control') && variantForBucket(0.01, 0, 1) === 'treatment');
check('on: a real visitor is placed, recorded as in the experiment, and the placement is kept', (() => {
  const s = memory();
  const d = resolveTeachDesign(on(), uuid(7), s);
  const kept = readAssignment(s);
  return d.inExperiment && d.experimentId === 'teach_copy_v1' && kept?.e === 'teach_copy_v1' && kept.v === d.variantId;
})());
check('on: the kept placement wins when the weights change later', (() => {
  const s = memory({ [TEACH_ASSIGNMENT_KEY]: JSON.stringify({ e: 'teach_copy_v1', v: 'treatment' }) });
  return resolveTeachDesign(on({ controlWeight: 1, treatmentWeight: 0 }), uuid(7), s).variantId === 'treatment';
})());
check('on: a placement kept for an OLDER experiment is ignored and replaced', (() => {
  const s = memory({ [TEACH_ASSIGNMENT_KEY]: JSON.stringify({ e: 'old_test', v: 'treatment' }) });
  const d = resolveTeachDesign(on({ controlWeight: 1, treatmentWeight: 0 }), uuid(7), s);
  return d.variantId === 'control' && readAssignment(s)?.e === 'teach_copy_v1';
})());
check('on: the treatment side gets exactly the configured flags', (() => {
  const s = memory({ [TEACH_ASSIGNMENT_KEY]: JSON.stringify({ e: 'teach_copy_v1', v: 'treatment' }) });
  return JSON.stringify(resolveTeachDesign(on(), uuid(7), s).flags) === JSON.stringify(TEACH_EXPERIMENT.treatment);
})());
check('on: no visitor number (storage blocked) means the control, not in the experiment', (() => { const d = resolveTeachDesign(on(), null, memory()); return d.variantId === 'control' && !d.inExperiment; })());
check('on: a bad experiment name means the control', !resolveTeachDesign(on({ experimentId: 'Bad Name!' }), uuid(1), memory()).inExperiment);
check('a damaged kept placement is ignored', readAssignment(memory({ [TEACH_ASSIGNMENT_KEY]: '{not json' })) === null && readAssignment(memory({ [TEACH_ASSIGNMENT_KEY]: '{"e":"x","v":"banana"}' })) === null);
check('storage that throws never breaks the page', (() => {
  const bad: TeachStore = { getItem: () => { throw new Error('blocked'); }, setItem: () => { throw new Error('blocked'); } };
  const d = resolveTeachDesign(on(), uuid(3), bad);
  return d.inExperiment && (d.variantId === 'control' || d.variantId === 'treatment');
})());

// Previews (testers)
check('a preview shows its side and is never in the experiment', (['control', 'treatment', 'combined'] as const).every((p) => {
  const d = resolveTeachDesign(on(), uuid(5), memory({ [TEACH_PREVIEW_KEY]: p }));
  return d.preview === p && !d.inExperiment && d.experimentId === null;
}));
check('preview "combined" shows the whole design even while the experiment is off', JSON.stringify(resolveTeachDesign(TEACH_EXPERIMENT, uuid(5), memory({ [TEACH_PREVIEW_KEY]: 'combined' })).flags) === JSON.stringify(COMBINED_TREATMENT));
check('an unknown preview word is ignored', resolveTeachDesign(TEACH_EXPERIMENT, uuid(5), memory({ [TEACH_PREVIEW_KEY]: 'everything' })).preview === null);
check('no address can pick a side (the code never reads the query)', !/location\.(search|href)|URLSearchParams/.test(readFileSync(new URL('../../src/lib/teachExperiment.ts', import.meta.url), 'utf8')));

// Layout rule
check('wording-only changes keep the original layout; any visual change uses the refined one',
  !usesRefinedLayout({ ...CONTROL_TREATMENT, improvedDescription: true, improvedPrimaryCTA: true, improvedSecondaryCTA: true })
  && (['enhancedHeadline', 'showBenefits', 'showIntroPill', 'repositionPrivacyNotice'] as const).every((k) => usesRefinedLayout({ ...CONTROL_TREATMENT, [k]: true })));
check('the copy is the specification\'s, word for word', TEACH_COPY.description === 'Teach what you know, set your own hours and earn money on your terms.'
  && TEACH_COPY.primaryCta === 'Sign up to tutor' && TEACH_COPY.secondaryCta === 'How it works' && TEACH_COPY.introPill === 'Become a Tutor'
  && TEACH_COPY.benefits.join('|') === 'Flexible hours|Teach your skills|Earn independently');

// Counts
const ctx = { visitorId: uuid(9), sessionId: uuid(10), sourceKind: 'tag', campaignTag: 'f1', experimentId: 'teach_copy_v1', variantId: 'treatment', device: 'mobile' as const };
const p = buildRecruitmentPayload('tutor_registration_validation_error', 'signup', ctx, { step_id: 'account_details', field_category: 'password', error_code: 'password_mismatch' }, uuid(11));
check('a count carries exactly the agreed fields', Object.keys(p).sort().join() === 'campaign_tag,device,error_code,event_id,event_name,experiment_id,field_category,page,schema_version,session_id,source_kind,step_id,variant_id,visitor_id', Object.keys(p));
check('the f1 tag and the experiment side travel with every count', p.campaign_tag === 'f1' && p.experiment_id === 'teach_copy_v1' && p.variant_id === 'treatment' && p.schema_version === 1);
check('unused details are null, never left out', buildRecruitmentPayload('teach_signup_click', 'teach', ctx).step_id === null && buildRecruitmentPayload('teach_signup_click', 'teach', ctx).error_code === null);
check('every count has its own random id (repeats are dropped by the database)', buildRecruitmentPayload('teach_signup_click', 'teach', ctx).event_id !== buildRecruitmentPayload('teach_signup_click', 'teach', ctx).event_id);
check('the browser can never claim a finished registration, a verification or an approval', !RECRUITMENT_EVENTS.some((e) => ['tutor_registration_complete', 'tutor_verification_start', 'tutor_verification_complete', 'tutor_approved', 'tutor_activated'].includes(e)));
check('the events match the database list exactly', (() => {
  const sql = readFileSync(new URL('../../supabase/migrations/20261222100000_recruitment_funnel.sql', import.meta.url), 'utf8');
  const inTable = sql.slice(sql.indexOf('event_name text not null check'), sql.indexOf('visitor_id uuid not null'));
  return RECRUITMENT_EVENTS.every((e) => inTable.includes(`'${e}'`)) && (inTable.match(/'[a-z_]+'/g) ?? []).length === RECRUITMENT_EVENTS.length;
})());
check('device by width: under 768 mobile, under 1024 tablet, else desktop', [320, 767, 768, 1023, 1024, 1920].map(deviceCategory).join() === 'mobile,mobile,tablet,tablet,desktop,desktop');
check('sign-up faults become fixed codes, never the message', signUpFaultCode('Database error saving new user') === 'account_refused' && signUpFaultCode('Email rate limit exceeded', 429) === 'rate_limited'
  && signUpFaultCode('Error sending confirmation email') === 'email_not_sent' && signUpFaultCode('boom', 503) === 'server_error' && signUpFaultCode('someone@example.com is taken', 400) === 'other' && signUpFaultCode(null) === 'other');
check('the count code reads nothing from the page or a form (no fields, no typed text)', !/\.value\b|FormData|querySelector|getElementBy|document\.|innerText|textContent/.test(
  readFileSync(new URL('../../src/lib/recruitmentAnalytics.ts', import.meta.url), 'utf8').replace(/\/\/.*$/gm, '')));

check('the count code reads the same preview and placement as the experiment code', (() => {
  const cases = [{}, { [TEACH_PREVIEW_KEY]: 'combined' }, { [TEACH_PREVIEW_KEY]: 'nope' }, { [TEACH_ASSIGNMENT_KEY]: JSON.stringify({ e: 'teach_copy_v1', v: 'treatment' }) },
    { [TEACH_ASSIGNMENT_KEY]: '{"e":"Bad!","v":"control"}' }, { [TEACH_ASSIGNMENT_KEY]: '{broken' }];
  return cases.every((c) => {
    const s = memory(c as Record<string, string>);
    const design = resolveTeachDesign(TEACH_EXPERIMENT, null, s);
    return previewIsOn(s) === (design.preview !== null) && JSON.stringify(keptSide(s)) === JSON.stringify(readAssignment(s));
  });
})());

console.log(failed ? `\n${failed} FAILED` : '\nall passed');
process.exit(failed ? 1 : 0);
