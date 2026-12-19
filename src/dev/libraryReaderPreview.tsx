// Development only (dev-library-reader.html; the production build takes index.html alone, so this is never published as a page). A made-up book and a made-up
// database, to look at the reader: ?access=ad_supported (default), ad_free, preview, image or off. Every call is listed in window.libraryCalls.
import React from 'react';
import { createRoot } from 'react-dom/client';
import '../index.css';
import { LibraryReader } from '../pages/LibraryReader';
import type { LibraryRpcClient } from '../lib/library';

const mode = new URLSearchParams(location.search).get('access') ?? 'ad_supported';
const access = mode === 'image' ? 'ad_supported' : mode;
const calls: string[] = [];
(window as unknown as { libraryCalls: string[] }).libraryCalls = calls;
let bookmarks: { id: string; page_number: number; note: null }[] = [];

const PAGES = [
  { heading: 'Balancing an equation', body: 'This is made-up book text for looking at the reader.\n\nAn equation says that two amounts are equal. Whatever you do to one side, do to the other side too, and the two amounts stay equal.\n\nExample: from x + 4 = 9, take 4 from both sides to get x = 5.' },
  { heading: null, body: 'A second made-up page.\n\nTry it: solve x + 7 = 12. Then check your answer by putting it back into the first equation.' },
  { heading: 'Two steps', body: 'A third made-up page, with a longer word to check wrapping: simultaneousequationswithoutanyspacesatallbecausesomebookshavelongaddresses.' },
];

const picture = 'data:image/svg+xml;utf8,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="800" height="1000"><rect width="800" height="1000" fill="#F1F5F9"/><text x="60" y="120" font-size="44" fill="#0D1728">A made-up picture page</text></svg>');

const client: LibraryRpcClient = {
  async rpc(name, args) {
    calls.push(name);
    if (mode === 'off') return { data: null, error: { message: 'library_not_available' } };
    if (name === 'library_book') {
      return {
        data: {
          work_id: 'w', edition_id: 'e', title: 'Made-up Algebra: equations step by step', subtitle: null, authors: ['A Made-up Writer'], subject: 'Mathematics', grade_level: 'Grade 10', language: 'en',
          edition_label: 'First edition', access, in_subscription: true, sale: null, reviewed: false, recommended: false, description: null, page_count: 3, publisher: 'Made-up Press',
          preview_pages: 1, resume_page: null, sections: [{ page_number: 1, section_id: 's1', heading: 'Balancing an equation' }, { page_number: 3, section_id: 's2', heading: 'Two steps' }], bookmarks: [...bookmarks],
        }, error: null,
      };
    }
    if (name === 'library_open_page') {
      const n = Number(args?.p_page);
      const p = PAGES[n - 1];
      return {
        data: {
          access, ads: access === 'ad_supported', page_number: n, page_count: 3, preview_pages: 1, section_id: 's1', heading: p.heading,
          body: mode === 'image' ? null : p.body, image: mode === 'image' ? { bucket: 'library-pages', path: 'x.png', seconds: 60 } : null,
        }, error: null,
      };
    }
    if (name === 'library_ad_slots') {
      return { data: [{ event_id: 'a', placement: 'header', provider: 'mock', text: 'Made-up advertisement, for testing' }, { event_id: 'b', placement: 'footer', provider: 'mock', text: 'Made-up advertisement, for testing' }], error: null };
    }
    if (name === 'library_add_bookmark') { bookmarks = [...bookmarks, { id: String(args?.p_page), page_number: Number(args?.p_page), note: null }]; }
    if (name === 'library_remove_bookmark') { bookmarks = bookmarks.filter((b) => b.id !== String(args?.p_id)); }
    return { data: null, error: null };
  },
  storage: { from: () => ({ createSignedUrl: async () => ({ data: { signedUrl: picture }, error: null }) }) },
};

createRoot(document.getElementById('root')!).render(
  <div className="min-h-screen bg-[#F8FAFC]">
    <LibraryReader client={client} editionId="e" onClose={() => calls.push('closed')} />
  </div>,
);
