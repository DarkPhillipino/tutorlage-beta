// The Teaching page's address and the tutor's opening screen (CEO, 30 Nov 2026).
export const TEACHING_PATH = '/teaching';

// A tutor opens on Teach at the start address; an address that asks for a particular place (the wallet, the sessions, anything after "?view=") keeps it.
export function opensOnTeach(role: string, pathname: string, search: string): boolean {
  if (role !== 'tutor' || (pathname !== '/' && pathname !== TEACHING_PATH)) return false;
  try {
    return !new URLSearchParams(search).get('view');
  } catch {
    return true;
  }
}

// THE TEACHING PAGE'S FOUR TABS (CEO's "Teaching page redesign: implementation specification", 11 Dec 2026, section 6). Each has its own address, so a tutor can refresh, bookmark or go Back:
// /teaching is the Overview; the others are /teaching?tab=... . The older addresses /teaching#availability and /teaching#public-page (the dashboard's buttons, the bell) still work.
export type TeachingTab = 'overview' | 'subjects-pricing' | 'availability' | 'profile-verification';
export const TEACHING_TABS: { id: TeachingTab; label: string }[] = [
  { id: 'overview', label: 'Overview' },
  { id: 'subjects-pricing', label: 'Subjects & pricing' },
  { id: 'availability', label: 'Availability' },
  { id: 'profile-verification', label: 'Profile & verification' },
];
const OLD_HASHES: Record<string, TeachingTab> = { '#availability': 'availability', '#public-page': 'profile-verification' };

export function teachingTabFrom(search: string, hash: string): TeachingTab {
  let asked: string | null = null;
  try { asked = new URLSearchParams(search).get('tab'); } catch { asked = null; }
  const found = TEACHING_TABS.find((t) => t.id === asked);
  if (found) return found.id;
  return OLD_HASHES[hash] ?? 'overview';
}

// The address of a tab (the Overview is plain /teaching). `hash` keeps a part of the tab to scroll to, such as #public-page.
export function teachingTabHref(tab: TeachingTab, hash = ''): string {
  return (tab === 'overview' ? TEACHING_PATH : `${TEACHING_PATH}?tab=${tab}`) + hash;
}

// UNSAVED CHANGES (section 6.2: "Do not silently discard changes"). The page records here whether one of its forms holds changes that are not saved; the page asks before it changes
// tab, the browser asks before a reload or close, and the app asks (confirmLeaveTeaching) before its own buttons take the tutor off the page.
export const UNSAVED_WARNING = 'You have changes on this page that are not saved. Leave without saving them?';
let unsaved = false;
export function setTeachingUnsaved(value: boolean): void {
  unsaved = value;
}
export function teachingUnsaved(): boolean {
  return unsaved;
}
// True when it is fine to leave: nothing unsaved, or the tutor chose to leave anyway (which drops the changes).
export function confirmLeaveTeaching(ask: (message: string) => boolean = (m) => window.confirm(m)): boolean {
  if (!unsaved) return true;
  if (!ask(UNSAVED_WARNING)) return false;
  unsaved = false;
  return true;
}
