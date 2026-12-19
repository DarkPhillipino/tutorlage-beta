import React, { useCallback, useEffect, useRef, useState } from 'react';
import { ArrowLeft, Bookmark, ChevronLeft, ChevronRight, Loader2 } from 'lucide-react';
import {
  ACCESS_WORDS, addBookmark, libraryError, loadAds, loadBook, openPage, pageImageUrl, recordImpression, removeBookmark,
  type Ad, type LibraryBook, type LibraryPage, type LibraryRpcClient,
} from '../lib/library';

// THE LIBRARY reader (PM line 222 part C, L4). NOT imported by the app: there is no route to it. Mobile first. Advertisements sit above and below the page, never over
// it, never between the reader and the next page, and are labelled. A copy that was bought shows none and asks for none.

const BUTTON = 'inline-flex items-center justify-center gap-2 min-h-11 px-4 rounded-lg border border-[#008C32] bg-white hover:bg-[#F0FAF5] text-[#006F29] text-[14px] font-semibold cursor-pointer disabled:opacity-50 disabled:cursor-default';
const CARD = 'bg-white border border-[#E0E6ED] rounded-xl p-4 md:p-6 min-w-0';

const AdSlot: React.FC<{ ad: Ad | undefined }> = ({ ad }) =>
  ad ? (
    <aside data-ad={ad.placement} aria-label="Advertisement" className="rounded-lg border border-dashed border-[#CBD5E1] bg-[#F8FAFC] px-3 py-2 text-[13px] text-[#475569] min-w-0">
      <span className="font-semibold uppercase tracking-wide text-[11px] mr-2">Advertisement</span>
      {ad.text}
    </aside>
  ) : null;

export const LibraryReader: React.FC<{ client: LibraryRpcClient; editionId: string; onClose: () => void }> = ({ client, editionId, onClose }) => {
  const [book, setBook] = useState<LibraryBook | null>(null);
  const [page, setPage] = useState<LibraryPage | null>(null);
  const [image, setImage] = useState<string | null>(null);
  const [ads, setAds] = useState<Ad[]>([]);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(true);
  const adsAsked = useRef(false);
  const top = useRef<HTMLDivElement>(null);

  const turn = useCallback(async (number: number) => {
    setBusy(true);
    setError('');
    try {
      const next = await openPage(client, editionId, number);
      setPage(next);
      setImage(next.image ? await pageImageUrl(client, next.image) : null);
      top.current?.scrollIntoView({ block: 'start' });
      // one request for each opening of a book, after the page is already readable; turning pages never asks again
      if (next.ads && !adsAsked.current) {
        adsAsked.current = true;
        void loadAds(client, editionId, next).then((got) => {
          setAds(got);
          got.forEach((a) => void recordImpression(client, a));
        });
      }
      if (!next.ads) setAds([]);
    } catch (e) {
      setError(libraryError(e));
    } finally {
      setBusy(false);
    }
  }, [client, editionId]);

  useEffect(() => {
    let live = true;
    adsAsked.current = false;
    setAds([]);
    setPage(null);
    loadBook(client, editionId)
      .then((b) => {
        if (!live) return;
        setBook(b);
        void turn(b.resume_page ?? 1);
      })
      .catch((e) => {
        if (!live) return;
        setError(libraryError(e));
        setBusy(false);
      });
    return () => { live = false; };
  }, [client, editionId, turn]);

  const toggleBookmark = async () => {
    if (!book || !page) return;
    setError('');
    try {
      const there = book.bookmarks.find((b) => b.page_number === page.page_number);
      if (there) await removeBookmark(client, there.id);
      else await addBookmark(client, editionId, page.page_number, '');
      setBook(await loadBook(client, editionId));
    } catch (e) {
      setError(libraryError(e));
    }
  };

  if (!book) {
    return (
      <div className="max-w-3xl mx-auto p-4 space-y-3">
        <button type="button" className={BUTTON} onClick={onClose}><ArrowLeft className="w-4 h-4" aria-hidden="true" />Back</button>
        {error ? <p role="alert" className="text-[14px] text-[#B42318]">{error}</p> : <p className="text-[14px] text-[#475569] flex items-center gap-2"><Loader2 className="w-4 h-4 animate-spin" aria-hidden="true" />Opening the book</p>}
      </div>
    );
  }

  const marked = !!page && book.bookmarks.some((b) => b.page_number === page.page_number);
  const lastReadable = page?.access === 'preview' ? Math.min(page.preview_pages, book.page_count) : book.page_count;

  return (
    <div ref={top} className="max-w-3xl mx-auto p-3 md:p-4 space-y-3 min-w-0" data-reader data-access={page?.access ?? book.access}>
      <div className="flex items-start gap-3 flex-wrap">
        <button type="button" className={BUTTON} onClick={onClose}><ArrowLeft className="w-4 h-4" aria-hidden="true" />Back</button>
        <div className="min-w-0 flex-1">
          <h1 className="text-[18px] md:text-[20px] font-bold text-[#0D1728] break-words">{book.title}</h1>
          <p className="text-[13px] text-[#475569] break-words">{[book.authors.join(', '), book.edition_label, book.publisher].filter(Boolean).join(' · ')}</p>
          <p className="text-[13px] font-semibold text-[#006F29]" data-access-words>{ACCESS_WORDS[page?.access ?? book.access]}</p>
        </div>
      </div>

      {book.sections.length > 0 && (
        <details className="bg-white border border-[#E0E6ED] rounded-xl px-4 md:px-6 py-1 min-w-0">
          <summary className="cursor-pointer min-h-11 flex items-center text-[14px] font-semibold text-[#006F29]">Contents</summary>
          <ul className="space-y-1">
            {book.sections.map((s) => (
              <li key={s.page_number}>
                <button type="button" className="min-h-11 w-full text-left text-[14px] text-[#0D1728] hover:underline cursor-pointer disabled:text-[#94A3B8] disabled:no-underline disabled:cursor-default" disabled={s.page_number > lastReadable} onClick={() => void turn(s.page_number)}>
                  {s.heading} <span className="text-[#475569]">(page {s.page_number})</span>
                </button>
              </li>
            ))}
          </ul>
        </details>
      )}

      <AdSlot ad={ads.find((a) => a.placement === 'header')} />

      <article className={CARD} aria-busy={busy}>
        {error && <p role="alert" className="text-[14px] text-[#B42318] mb-2">{error}</p>}
        {page ? (
          <>
            {page.heading && <h2 className="text-[17px] font-bold text-[#0D1728] mb-2 break-words">{page.heading}</h2>}
            {page.body && <p className="text-[16px] leading-7 text-[#1E293B] whitespace-pre-line break-words">{page.body}</p>}
            {page.image && (image ? <img src={image} alt={page.heading ?? `Page ${page.page_number}`} className="w-full h-auto" /> : <p className="text-[14px] text-[#475569]">The picture for this page could not be loaded. Open the page again.</p>)}
          </>
        ) : (
          <p className="text-[14px] text-[#475569]">{busy ? 'Opening the page' : ''}</p>
        )}
      </article>

      <AdSlot ad={ads.find((a) => a.placement === 'footer')} />

      {page && (
        <nav className="flex items-center justify-between gap-2 flex-wrap" aria-label="Pages">
          <button type="button" className={BUTTON} disabled={busy || page.page_number <= 1} onClick={() => void turn(page.page_number - 1)}><ChevronLeft className="w-4 h-4" aria-hidden="true" />Previous</button>
          <span className="text-[14px] text-[#475569]" data-page-number>Page {page.page_number} of {book.page_count}</span>
          <button type="button" className={BUTTON} disabled={busy || page.page_number >= lastReadable} onClick={() => void turn(page.page_number + 1)}>Next<ChevronRight className="w-4 h-4" aria-hidden="true" /></button>
          {page.access !== 'preview' && (
            <button type="button" className={BUTTON} aria-pressed={marked} disabled={busy} onClick={() => void toggleBookmark()}>
              <Bookmark className={`w-4 h-4 ${marked ? 'fill-current' : ''}`} aria-hidden="true" />{marked ? 'Remove bookmark' : 'Bookmark'}
            </button>
          )}
        </nav>
      )}

      {page?.access === 'preview' && <p className="text-[14px] text-[#475569]" data-preview-end>The preview is {Math.min(page.preview_pages, book.page_count)} {page.preview_pages === 1 ? 'page' : 'pages'}.</p>}
    </div>
  );
};

export default LibraryReader;
