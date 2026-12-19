// THE LIBRARY, reader side (PM line 222 part C). NOT reachable from the site: no route, menu or page imports the reader yet, and the database refuses every call while
// library_enabled is off. The access rule lives in the database; this file only asks and shows. Ads are a made-up (mock) provider and are asked for only when the
// database says this page may carry them, once for each time a book is opened, and any failure means no advertisement.

export interface LibraryRpcClient {
  rpc: (name: string, args?: Record<string, unknown>) => PromiseLike<{ data: unknown; error: { message?: string } | null }>;
  storage: { from: (bucket: string) => { createSignedUrl: (path: string, seconds: number) => PromiseLike<{ data: { signedUrl: string } | null; error: { message?: string } | null }> } };
}

export type Access = 'ad_free' | 'ad_supported' | 'preview' | 'none';

export interface LibraryBook {
  work_id: string; edition_id: string; title: string; subtitle: string | null; authors: string[]; subject: string; grade_level: string | null; language: string; edition_label: string;
  access: Access; in_subscription: boolean; sale: { price_cents: number; currency: string } | null; reviewed: boolean; recommended: boolean;
  description: string | null; page_count: number; publisher: string; preview_pages: number; resume_page: number | null;
  sections: { page_number: number; section_id: string; heading: string }[];
  bookmarks: { id: string; page_number: number; note: string | null }[];
}

export interface LibraryPage {
  access: Access; ads: boolean; page_number: number; page_count: number; preview_pages: number; section_id: string; heading: string | null; body: string | null;
  image: { bucket: string; path: string; seconds: number } | null;
}

export interface Ad { event_id: string; placement: 'header' | 'footer'; provider: 'mock'; text: string }

export const ACCESS_WORDS: Record<Access, string> = { ad_free: 'Your copy, no advertisements', ad_supported: 'Read with advertisements', preview: 'Preview', none: 'Not included' };

const PLAIN: Record<string, string> = {
  library_not_available: 'The Library is not available.',
  no_access: 'This page is not part of what you can read.',
  no_page: 'There is no page with that number.',
  no_such_book: 'This book is not available.',
};

export function libraryError(error: unknown): string {
  const message = error instanceof Error ? error.message : typeof error === 'object' && error && 'message' in error ? String((error as { message: unknown }).message) : '';
  const code = message.split(':')[0].trim();
  return PLAIN[code] ?? 'Something went wrong. Check your connection and try again.';
}

async function call<T>(client: LibraryRpcClient, name: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await client.rpc(name, args);
  if (error) throw new Error(error.message ?? 'failed');
  return data as T;
}

export const loadBook = (client: LibraryRpcClient, editionId: string) => call<LibraryBook>(client, 'library_book', { p_edition: editionId });
export const openPage = (client: LibraryRpcClient, editionId: string, page: number) => call<LibraryPage>(client, 'library_open_page', { p_edition: editionId, p_page: page });
export const addBookmark = (client: LibraryRpcClient, editionId: string, page: number, note: string) => call<string>(client, 'library_add_bookmark', { p_edition: editionId, p_page: page, p_note: note || null });
export const removeBookmark = (client: LibraryRpcClient, id: string) => call<null>(client, 'library_remove_bookmark', { p_id: id });

export async function pageImageUrl(client: LibraryRpcClient, image: NonNullable<LibraryPage['image']>): Promise<string | null> {
  try {
    const { data, error } = await client.storage.from(image.bucket).createSignedUrl(image.path, image.seconds);
    return error ? null : data?.signedUrl ?? null;
  } catch {
    return null;
  }
}

/** The advertisements for this opening of a book. A page that may not carry them causes NO request at all, and anything going wrong gives none. */
export async function loadAds(client: LibraryRpcClient, editionId: string, page: Pick<LibraryPage, 'ads'>): Promise<Ad[]> {
  if (!page.ads) return [];
  try {
    const ads = await call<Ad[]>(client, 'library_ad_slots', { p_edition: editionId });
    return Array.isArray(ads) ? ads.filter((a) => a && typeof a.text === 'string' && (a.placement === 'header' || a.placement === 'footer')) : [];
  } catch {
    return [];
  }
}

export async function recordImpression(client: LibraryRpcClient, ad: Ad): Promise<void> {
  try {
    await client.rpc('library_record_ad_event', { p_event_id: ad.event_id, p_kind: 'impression' });
  } catch {
    // an unrecorded impression must never disturb reading
  }
}
