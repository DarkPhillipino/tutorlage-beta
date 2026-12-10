// THE /teach EXPERIMENT (CEO's "Recruitment conversion optimisation specification", 10 Dec 2026). The page as it was on 10 Dec is the CONTROL and stays the
// page everybody sees while `enabled` is false. Turning the experiment on, or off again, is this one switch and a publish: nothing else changes.
//
// How a visitor is placed: the random number the page already keeps in the browser (tutorlage.founding.visitor, the one "counting visitors" in the page's
// notice refers to) is hashed with the experiment's name, so the same browser always lands on the same side, also after a refresh or a return visit. The
// first placement is also kept beside it, so changing the weights in the middle of an experiment never moves someone who has already been placed.
// No address (?query) can choose a side. A tester sees a side by setting tutorlage.teach.preview in the browser's storage (control, treatment or combined);
// such a browser is never counted.

export interface TeachTreatment {
  /** "Teach what you know, set your own hours and earn money on your terms." in place of the original line. */
  improvedDescription: boolean;
  /** "Sign up to tutor" with an arrow, in place of "Sign up". */
  improvedPrimaryCTA: boolean;
  /** "How it works" in place of "See more" (same opening of the same information). */
  improvedSecondaryCTA: boolean;
  /** Bold serif headline, only "tutor" green, with the drawn underline. */
  enhancedHeadline: boolean;
  /** Flexible hours / Teach your skills / Earn independently, under the buttons. */
  showBenefits: boolean;
  /** The "Become a Tutor" label above the headline. */
  showIntroPill: boolean;
  /** The counting notice as a footer at the bottom of the page instead of under the buttons. */
  repositionPrivacyNotice: boolean;
}

export interface TeachExperimentConfig {
  enabled: boolean;
  experimentId: string;
  controlWeight: number;
  treatmentWeight: number;
  treatment: TeachTreatment;
}

export const CONTROL_TREATMENT: TeachTreatment = {
  improvedDescription: false,
  improvedPrimaryCTA: false,
  improvedSecondaryCTA: false,
  enhancedHeadline: false,
  showBenefits: false,
  showIntroPill: false,
  repositionPrivacyNotice: false,
};

// The fully refined design (spec Part A): every change at once. Kept ready as the "combined treatment"; not running.
export const COMBINED_TREATMENT: TeachTreatment = {
  improvedDescription: true,
  improvedPrimaryCTA: true,
  improvedSecondaryCTA: true,
  enhancedHeadline: true,
  showBenefits: true,
  showIntroPill: true,
  repositionPrivacyNotice: true,
};

// THE SWITCH. Off: everybody sees the control. The first experiment (spec §22, E01) changes the supporting line only.
// ON since 11 Dec 2026 (the CEO: "Yes, start it"): E01 runs 50/50. Do not change its weights or treatment while it runs; end it by setting enabled: false.
// To test the full design instead: experimentId 'teach_refined_v1' and treatment: COMBINED_TREATMENT. Use a NEW experimentId for every new test, so
// people are placed afresh and the report never mixes two tests.
export const TEACH_EXPERIMENT: TeachExperimentConfig = {
  enabled: true,
  experimentId: 'teach_copy_v1',
  controlWeight: 0.5,
  treatmentWeight: 0.5,
  treatment: { ...CONTROL_TREATMENT, improvedDescription: true },
};

export type TeachVariantId = 'control' | 'treatment';
export type TeachPreview = 'control' | 'treatment' | 'combined';

export interface TeachDesign {
  /** The experiment this visitor is in, or null when no experiment is running (or in a preview). */
  experimentId: string | null;
  /** The side shown; 'control' also when nothing is running. */
  variantId: TeachVariantId;
  flags: TeachTreatment;
  /** True only for a real visitor placed in a running experiment (the one case where an exposure is recorded). */
  inExperiment: boolean;
  preview: TeachPreview | null;
}

export const TEACH_PREVIEW_KEY = 'tutorlage.teach.preview';
export const TEACH_ASSIGNMENT_KEY = 'tutorlage.teach.assignment';

export interface TeachStore {
  getItem(key: string): string | null;
  setItem(key: string, value: string): void;
}

const NAME_RE = /^[a-z0-9_]{1,40}$/;

// FNV-1a (32 bit) of "experiment:visitor", as a number from 0 up to (not including) 1. Small, fast and the same in every browser.
export function bucketOf(experimentId: string, visitorId: string): number {
  let h = 0x811c9dc5;
  const s = `${experimentId}:${visitorId.toLowerCase()}`;
  for (let i = 0; i < s.length; i += 1) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h / 0x1_0000_0000;
}

// Weights are shares; anything not a positive number counts as 0, and if both are 0 everybody gets the control.
export function variantForBucket(bucket: number, controlWeight: number, treatmentWeight: number): TeachVariantId {
  const c = Number.isFinite(controlWeight) && controlWeight > 0 ? controlWeight : 0;
  const t = Number.isFinite(treatmentWeight) && treatmentWeight > 0 ? treatmentWeight : 0;
  if (t === 0) return 'control';
  return bucket < c / (c + t) ? 'control' : 'treatment';
}

export function readPreview(store: TeachStore | null): TeachPreview | null {
  try {
    const v = store?.getItem(TEACH_PREVIEW_KEY) ?? null;
    return v === 'control' || v === 'treatment' || v === 'combined' ? v : null;
  } catch {
    return null;
  }
}

export interface TeachAssignment {
  e: string;
  v: TeachVariantId;
}

export function readAssignment(store: TeachStore | null): TeachAssignment | null {
  try {
    const a = JSON.parse(store?.getItem(TEACH_ASSIGNMENT_KEY) ?? 'null') as TeachAssignment | null;
    return a && typeof a.e === 'string' && NAME_RE.test(a.e) && (a.v === 'control' || a.v === 'treatment') ? a : null;
  } catch {
    return null;
  }
}

function keepAssignment(store: TeachStore | null, a: TeachAssignment): void {
  try {
    store?.setItem(TEACH_ASSIGNMENT_KEY, JSON.stringify(a));
  } catch {
    // Storage blocked: the same side is worked out again from the visitor number (which then also lasts one page load only).
  }
}

// What this page load shows. Never throws; any doubt is the control.
export function resolveTeachDesign(config: TeachExperimentConfig, visitorId: string | null, store: TeachStore | null): TeachDesign {
  const preview = readPreview(store);
  if (preview) {
    const flags = preview === 'combined' ? COMBINED_TREATMENT : preview === 'treatment' ? config.treatment : CONTROL_TREATMENT;
    return { experimentId: null, variantId: preview === 'control' ? 'control' : 'treatment', flags, inExperiment: false, preview };
  }
  const off: TeachDesign = { experimentId: null, variantId: 'control', flags: CONTROL_TREATMENT, inExperiment: false, preview: null };
  if (!config.enabled || !visitorId || !NAME_RE.test(config.experimentId)) return off;
  const kept = readAssignment(store);
  let variantId: TeachVariantId;
  if (kept && kept.e === config.experimentId) {
    variantId = kept.v;
  } else {
    variantId = variantForBucket(bucketOf(config.experimentId, visitorId), config.controlWeight, config.treatmentWeight);
    keepAssignment(store, { e: config.experimentId, v: variantId });
  }
  return { experimentId: config.experimentId, variantId, flags: variantId === 'treatment' ? config.treatment : CONTROL_TREATMENT, inExperiment: true, preview: null };
}

// The refined layout (spec Part A) is used when any change other than wording is on; wording-only changes keep the original layout exactly.
export const usesRefinedLayout = (f: TeachTreatment): boolean => f.enhancedHeadline || f.showBenefits || f.showIntroPill || f.repositionPrivacyNotice;

export const TEACH_COPY = {
  description: 'Teach what you know, set your own hours and earn money on your terms.',
  primaryCta: 'Sign up to tutor',
  // The same words open and closed; the arrow turns and aria-expanded says which (spec §11).
  secondaryCta: 'How it works',
  introPill: 'Become a Tutor',
  benefits: ['Flexible hours', 'Teach your skills', 'Earn independently'] as const,
};
