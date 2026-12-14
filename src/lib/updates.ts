// What's New (/updates): the shape of an entry and the two rules the page depends on (CEO directive on startup positioning, 11 Dec 2026; PM line 184, plan 5.6).
// The entries themselves are in src/content/updates.ts. No database: an entry appears when a release carries it with status 'published'.

export type UpdateCategory = 'New feature' | 'Improvement' | 'Fix';
export type UpdateAudience = 'Everyone' | 'Families' | 'Tutors';

export interface UpdateEntry {
  id: string; // never reused
  slug: string; // the entry's anchor on the page: /updates#slug
  title: string;
  summary: string; // one or two sentences, written for the people who use Tutorlage
  detail?: string; // behind "See more"
  category: UpdateCategory;
  audience: UpdateAudience;
  status: 'draft' | 'published'; // only 'published' is ever shown
  publishedDate: string; // YYYY-MM-DD: the day the change went live on the site (the date shown, and the sort order)
  relatedRoute?: string; // a page of this site the entry is about
  relatedLabel?: string; // the words of that link; needed when relatedRoute is set
  createdDate: string; // YYYY-MM-DD: the entry was written
  updatedDate: string; // YYYY-MM-DD: the entry was last changed
}

// The entries the page shows: published ones only, newest first. Entries of the same day keep the order they have in the file.
export function publishedUpdates(entries: readonly UpdateEntry[]): UpdateEntry[] {
  return entries.filter((e) => e.status === 'published').sort((a, b) => b.publishedDate.localeCompare(a.publishedDate));
}

const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

// "2026-12-11" as "11 December 2026". Worked out from the text, so a reader's time zone can never move it to another day.
export function updateDateLabel(isoDate: string): string {
  const [year, month, day] = isoDate.split('-').map(Number);
  return `${day} ${MONTHS[month - 1]} ${year}`;
}
