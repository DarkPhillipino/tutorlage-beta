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
