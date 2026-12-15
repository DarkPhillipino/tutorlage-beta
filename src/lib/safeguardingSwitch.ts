import { useEffect, useState } from 'react';
import type { SupabaseClient } from '@supabase/supabase-js';

// Safeguarding phase 1 (PM lines 177 to 181). The database's switch `safeguarding_enforcement_on` decides whether police clearance is part of tutor
// sign-up (OFF, today) or has left it for the safeguarding checks (ON). Every screen that names police clearance asks this file.
// Any doubt (an older database without the function, an error, no answer yet) reads as OFF, so the site shows exactly what it shows today.

type Db = Pick<SupabaseClient, 'rpc'>;

// CEO spec s9: what a tutor reads at sign-up once police clearance has left it.
export const SAFEGUARDING_SIGNUP_NOTE =
  'You can create your account and complete your tutor profile now. Additional safeguarding verification may be required before you can teach certain students.';

export async function fetchSafeguardingOn(db: Db): Promise<boolean> {
  try {
    const { data, error } = await db.rpc('safeguarding_enforcement_on' as never);
    return !error && (data as unknown) === true;
  } catch {
    return false;
  }
}

// One read per page load is enough: the switch changes only in the final step of the apply plan.
let cached: Promise<boolean> | null = null;

export function useSafeguardingOn(db: Db): boolean {
  const [on, setOn] = useState(false);
  useEffect(() => {
    let live = true;
    cached ??= fetchSafeguardingOn(db);
    cached.then((value) => {
      if (live) setOn(value);
    });
    return () => {
      live = false;
    };
  }, [db]);
  return on;
}

// The tutor's own capabilities (my_safeguarding_capabilities). Only what the screens use is read; anything else is null.
export interface SafeguardingCapabilities {
  state: 'A' | 'B' | 'C' | 'D' | 'E' | 'F';
  canTeachMinor: boolean;
}

export function toSafeguardingCapabilities(raw: unknown): SafeguardingCapabilities | null {
  const d = raw as { state?: unknown; capabilities?: { can_teach_minor?: unknown } } | null;
  if (!d || typeof d !== 'object' || typeof d.state !== 'string' || !/^[A-F]$/.test(d.state)) return null;
  return { state: d.state as SafeguardingCapabilities['state'], canTeachMinor: d.capabilities?.can_teach_minor === true };
}

export async function fetchMySafeguardingCapabilities(db: Db): Promise<SafeguardingCapabilities | null> {
  try {
    const { data, error } = await db.rpc('my_safeguarding_capabilities' as never);
    return error ? null : toSafeguardingCapabilities(data);
  } catch {
    return null;
  }
}

// The line at the top of the request list for a tutor who may not take requests yet (switch ON only).
export function safeguardingBanner(caps: SafeguardingCapabilities | null): { tone: 'stop'; text: string } | null {
  if (!caps || caps.canTeachMinor) return null;
  if (caps.state === 'F') return { tone: 'stop', text: 'Your account is on hold, so you cannot accept requests. Tutorlage will contact you.' };
  return {
    tone: 'stop',
    text: 'You can accept requests once your safeguarding checks are complete. Your Teaching page, under Profile & verification, shows what to do next.',
  };
}
