import React, { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { Download, Share2, Copy, Camera, ImagePlus, Trash2, Link2 } from 'lucide-react';
import { fetchPublicPage, profileLink, type PublicPageClient, type PublicTutorPage } from '../lib/publicTutorPage';
import {
  SHARE_CARD_COPY as COPY, canvasToPng, drawWeeklyCard, parseWeeklyPost, photoFromDataUri, preparePhoto, weeklyCaption, type CardPhoto, type WeeklyPost,
} from '../lib/shareCard';
import { ADVERT_PANEL_COPY as AD, advertCaption, advertData, advertFileName } from '../lib/tutorAdvert';
import { advertFor } from '../lib/tutorAdvertDraw';

// The tutor's advertisement (V2, CEO 11 Dec 2026; it replaces the 7 Dec share card) and the weekly post on the Teach screen. Loaded only when her page is on and
// she opens the Teach screen (lazy from PublicPageCard), so the canvas drawing is not part of any other screen. The advertisement is made in her phone from her
// public page only and kept there until something it shows changes; the weekly post is drawn when she taps. Nothing is sent anywhere and a photo she picks for
// the weekly post is never uploaded or stored (PM lines 69 and 70). The weekly numbers come from the database (my_weekly_post: lessons COMPLETED in the last 7 days).

// A caption box as tall as its words, so it never has a scroll bar of its own (PM line 152).
function useFitHeight(ref: React.RefObject<HTMLTextAreaElement | null>, deps: unknown[]) {
  useLayoutEffect(() => {
    const box = ref.current;
    if (!box) return undefined;
    const fit = () => {
      box.style.height = 'auto';
      box.style.height = `${box.scrollHeight + box.offsetHeight - box.clientHeight}px`;
    };
    fit();
    window.addEventListener('resize', fit);
    // A box inside a panel that is closed has no width to measure: fit it again the moment it is drawn (9 Dec 2026, the Teaching page's panels).
    let width = box.clientWidth;
    const watch = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(() => { if (box.clientWidth !== width) { width = box.clientWidth; fit(); } });
    watch?.observe(box);
    return () => { window.removeEventListener('resize', fit); watch?.disconnect(); };
  }, deps);
}

const copyText = (text: string, done: () => void) => {
  try {
    navigator.clipboard?.writeText(text);
    done();
  } catch {
    /* the words are shown, so they can be copied by hand */
  }
};

const saveFile = (file: File) => {
  const url = URL.createObjectURL(file);
  const a = document.createElement('a');
  a.href = url;
  a.download = file.name;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 5000);
};

const canShareFiles = () => typeof navigator !== 'undefined' && typeof navigator.canShare === 'function' && typeof navigator.share === 'function';
const PRIMARY = 'min-h-9 px-3 rounded-lg bg-[#15803D] hover:bg-[#166534] text-white text-xs font-bold cursor-pointer inline-flex items-center gap-1.5';
const SECONDARY = 'min-h-9 px-3 rounded-lg border border-slate-300 bg-white text-xs font-bold text-[#0F172A] cursor-pointer inline-flex items-center gap-1.5';

// The advertisement: the finished PNG itself as the preview, and the four controls (CEO's brief, section 19). No automatic posting.
const AdvertPanel: React.FC<{ page: PublicTutorPage }> = ({ page }) => {
  const data = React.useMemo(() => advertData(page), [page]);
  const caption = advertCaption(data);
  const [state, setState] = useState<'making' | 'ready' | 'failed'>('making');
  const [file, setFile] = useState<File | null>(null);
  const [preview, setPreview] = useState<string | null>(null);
  const [copied, setCopied] = useState<'link' | 'caption' | null>(null);
  const captionRef = useRef<HTMLTextAreaElement>(null);
  useFitHeight(captionRef, [caption, state]);

  useEffect(() => {
    let live = true;
    let url: string | null = null;
    setState('making');
    advertFor(data).then(
      ({ png }) => {
        if (!live) return;
        url = URL.createObjectURL(png);
        setFile(new File([png], advertFileName(data.displayName), { type: 'image/png' }));
        setPreview(url);
        setState('ready');
      },
      () => live && setState('failed'),
    );
    return () => {
      live = false;
      if (url) URL.revokeObjectURL(url);
    };
  }, [data]);

  const flash = (what: 'link' | 'caption') => {
    setCopied(what);
    setTimeout(() => setCopied(null), 2500);
  };
  const share = async () => {
    if (!file) return;
    try {
      // The picture and the caption (with her link) go together; a phone that cannot do that saves the picture and she copies the caption.
      if (navigator.canShare({ files: [file], text: caption })) await navigator.share({ files: [file], text: caption });
      else saveFile(file);
    } catch {
      /* she closed the share sheet: nothing to do */
    }
  };

  return (
    <div className="space-y-2 pt-2 border-t border-slate-200" data-testid="tutor-advert">
      <p className="text-[11px] font-bold text-slate-500 uppercase tracking-wider">{AD.heading}</p>
      <p className="text-[11px] text-slate-700 leading-relaxed">{AD.how}</p>
      {state === 'making' && <p className="text-[11px] text-slate-500" role="status">{AD.making}</p>}
      {state === 'failed' && <p className="text-[11px] text-slate-600" role="status">{AD.failed}</p>}
      {state === 'ready' && preview && file && (
        <>
          <img src={preview} alt={AD.alt(data.displayName)} width={1080} height={1920} className="w-44 h-auto rounded-lg border border-slate-200 shadow-xs" data-testid="tutor-advert-preview" />
          {!data.photo && <p className="text-[11px] text-slate-600 leading-relaxed">{AD.noPhoto}</p>}
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={() => saveFile(file)} className={PRIMARY}>
              <Download className="w-3.5 h-3.5" aria-hidden="true" />{AD.download}
            </button>
            {canShareFiles() && (
              <button type="button" onClick={share} className={SECONDARY}>
                <Share2 className="w-3.5 h-3.5" aria-hidden="true" />{AD.share}
              </button>
            )}
            <button type="button" onClick={() => copyText(data.url, () => flash('link'))} className={SECONDARY}>
              <Link2 className="w-3.5 h-3.5" aria-hidden="true" />{copied === 'link' ? AD.copied : AD.copyLink}
            </button>
            <button type="button" onClick={() => copyText(caption, () => flash('caption'))} className={SECONDARY}>
              <Copy className="w-3.5 h-3.5" aria-hidden="true" />{copied === 'caption' ? AD.copied : AD.copyCaption}
            </button>
          </div>
          <p className="text-[11px] text-slate-600 leading-relaxed">{COPY.privacyLine}</p>
          <label className="block text-[11px] font-semibold text-slate-600" htmlFor="tutor-advert-caption">{AD.captionLabel}</label>
          <textarea id="tutor-advert-caption" ref={captionRef} readOnly value={caption} rows={3} className="w-full resize-none overflow-hidden text-[11px] text-slate-700 border border-slate-300 rounded-lg p-2 bg-white" />
          <p className="text-[11px] text-slate-500 leading-relaxed">{AD.kept}</p>
        </>
      )}
    </div>
  );
};

interface PanelProps {
  heading: string;
  how: string;
  caption: string;
  fileName: string;
  idBase: string;
  alt: string;
  draw: (canvas: HTMLCanvasElement) => Promise<unknown>;
}

const CardPanel: React.FC<PanelProps> = ({ heading, how, caption, fileName, idBase, alt, draw }) => {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const [state, setState] = useState<'making' | 'ready' | 'failed'>('making');
  const [copied, setCopied] = useState(false);
  const captionRef = useRef<HTMLTextAreaElement>(null);
  useFitHeight(captionRef, [caption, state]);

  useEffect(() => {
    let live = true;
    if (!canvasRef.current) return undefined;
    setState('making');
    draw(canvasRef.current).then(
      () => live && setState('ready'),
      () => live && setState('failed'),
    );
    return () => {
      live = false;
    };
  }, [draw]);

  // The picture is drawn again at the tap, so it always carries her photo as it is now.
  const makeFile = async (): Promise<File | null> => {
    if (!canvasRef.current) return null;
    try {
      await draw(canvasRef.current);
      const blob = await canvasToPng(canvasRef.current);
      return new File([blob], fileName, { type: 'image/png' });
    } catch {
      return null;
    }
  };

  const save = async () => {
    const file = await makeFile();
    if (file) saveFile(file);
  };

  const canShare = canShareFiles();
  const share = async () => {
    const file = await makeFile();
    if (!file) return;
    try {
      // The picture and the caption (with her link) go together; a phone that cannot do that saves the card and she copies the caption.
      if (navigator.canShare({ files: [file], text: caption })) await navigator.share({ files: [file], text: caption });
      else await save();
    } catch {
      /* she closed the share sheet: nothing to do */
    }
  };

  const copyCaption = () => copyText(caption, () => {
    setCopied(true);
    setTimeout(() => setCopied(false), 2500);
  });

  return (
    <div className="space-y-2 pt-2 border-t border-slate-200" data-testid={idBase}>
      <p className="text-[11px] font-bold text-slate-500 uppercase tracking-wider">{heading}</p>
      <p className="text-[11px] text-slate-700 leading-relaxed">{how}</p>
      {state === 'making' && <p className="text-[11px] text-slate-500" role="status">{COPY.making}</p>}
      {state === 'failed' && <p className="text-[11px] text-slate-600" role="status">{COPY.failed}</p>}
      <canvas ref={canvasRef} aria-label={alt} role="img" className={state === 'ready' ? 'w-40 h-auto rounded-lg border border-slate-200 shadow-xs' : 'hidden'} />
      {state === 'ready' && (
        <>
          <div className="flex flex-wrap gap-2">
            {canShare && (
              <button type="button" onClick={share} className={PRIMARY}>
                <Share2 className="w-3.5 h-3.5" aria-hidden="true" />{COPY.share}
              </button>
            )}
            <button type="button" onClick={save} className={canShare ? SECONDARY : PRIMARY}>
              <Download className="w-3.5 h-3.5" aria-hidden="true" />{COPY.download}
            </button>
          </div>
          <p className="text-[11px] text-slate-600 leading-relaxed">{COPY.privacyLine}</p>
          <label className="block text-[11px] font-semibold text-slate-600" htmlFor={`${idBase}-caption`}>{COPY.captionLabel}</label>
          <textarea id={`${idBase}-caption`} ref={captionRef} readOnly value={caption} rows={3} className="w-full resize-none overflow-hidden text-[11px] text-slate-700 border border-slate-300 rounded-lg p-2 bg-white" />
          <button type="button" onClick={copyCaption} className={SECONDARY}>
            <Copy className="w-3.5 h-3.5" aria-hidden="true" />{copied ? COPY.copied : COPY.copyCaption}
          </button>
        </>
      )}
    </div>
  );
};

// The optional face photo: picked or taken on her own phone, cropped and kept in memory here; it is never uploaded.
const PhotoPicker: React.FC<{ hasPhoto: boolean; failed: boolean; onFile: (f: File) => void; onRemove: () => void }> = ({ hasPhoto, failed, onFile, onRemove }) => {
  const choose = useRef<HTMLInputElement>(null);
  const take = useRef<HTMLInputElement>(null);
  const picked = (e: React.ChangeEvent<HTMLInputElement>) => {
    const f = e.target.files?.[0];
    e.target.value = '';
    if (f) onFile(f);
  };
  const btn = 'min-h-9 px-3 rounded-lg border border-slate-300 bg-white text-xs font-bold text-[#0F172A] cursor-pointer inline-flex items-center gap-1.5';
  return (
    <div className="space-y-2 pt-2 border-t border-slate-200" data-testid="share-card-photo">
      <p className="text-[11px] font-bold text-slate-500 uppercase tracking-wider">{COPY.photoHeading}</p>
      <div className="flex flex-wrap gap-2">
        <button type="button" onClick={() => take.current?.click()} className={btn}>
          <Camera className="w-3.5 h-3.5" aria-hidden="true" />{COPY.photoTake}
        </button>
        <button type="button" onClick={() => choose.current?.click()} className={btn}>
          <ImagePlus className="w-3.5 h-3.5" aria-hidden="true" />{COPY.photoChoose}
        </button>
        {hasPhoto && (
          <button type="button" onClick={onRemove} className={btn}>
            <Trash2 className="w-3.5 h-3.5" aria-hidden="true" />{COPY.photoRemove}
          </button>
        )}
      </div>
      <input ref={take} type="file" accept="image/*" capture="user" className="hidden" onChange={picked} aria-label={COPY.photoTake} />
      <input ref={choose} type="file" accept="image/jpeg,image/png,image/webp" className="hidden" onChange={picked} aria-label={COPY.photoChoose} />
      <p className="text-[11px] text-slate-700 leading-relaxed">{COPY.photoAdvice}</p>
      <p className="text-[11px] text-slate-600 leading-relaxed">{COPY.photoStays}</p>
      {failed && <p className="text-[11px] font-bold text-rose-600" role="alert">{COPY.photoFailed}</p>}
    </div>
  );
};

const ShareCard: React.FC<{ client: PublicPageClient; code: string }> = ({ client, code }) => {
  const [page, setPage] = useState<PublicTutorPage | null>(null);
  const [weekly, setWeekly] = useState<WeeklyPost | null>(null);
  const [pickedPhoto, setPhoto] = useState<CardPhoto | null>(null);
  const [storedPhoto, setStoredPhoto] = useState<CardPhoto | null>(null);
  const [photoFailed, setPhotoFailed] = useState(false);
  const link = profileLink(code);

  useEffect(() => {
    let live = true;
    fetchPublicPage(client, code).then((p) => {
      if (!live) return;
      setPage(p);
      // Her approved profile photo is used on the card automatically; it comes with the page answer (a small JPEG), nothing else is fetched.
      if (p?.photo) photoFromDataUri(p.photo).then((ph) => live && setStoredPhoto(ph), () => undefined);
    });
    Promise.resolve(client.rpc('my_weekly_post')).then(
      ({ data, error }) => live && !error && setWeekly(parseWeeklyPost(data)),
      () => undefined,
    );
    return () => {
      live = false;
    };
  }, [client, code]);

  const onFile = (f: File) => {
    setPhotoFailed(false);
    preparePhoto(f).then(setPhoto, () => setPhotoFailed(true));
  };

  // The advertisement uses only her approved photo (or her initial); a photo picked here is for the weekly post only, and stays on the phone.
  const photo = storedPhoto ?? pickedPhoto;
  const weeklyDraw = React.useCallback(
    (canvas: HTMLCanvasElement) => (page && weekly ? drawWeeklyCard(canvas, { firstName: page.firstName, code, post: weekly, photo }) : Promise.reject(new Error('no numbers'))),
    [page, code, weekly, photo],
  );

  return (
    <>
      {page && page.subjects.length > 0 && <AdvertPanel page={page} />}
      {page && weekly && !storedPhoto && <PhotoPicker hasPhoto={photo !== null} failed={photoFailed} onFile={onFile} onRemove={() => setPhoto(null)} />}
      {page && weekly && (
        <CardPanel
          heading={COPY.weeklyHeading}
          how={COPY.weeklyHow}
          caption={weeklyCaption(weekly, link)}
          fileName={`tutorlage-week-${weekly.week}.png`}
          idBase="weekly-post"
          alt={COPY.weeklyAlt}
          draw={weeklyDraw}
        />
      )}
    </>
  );
};

export default ShareCard;
