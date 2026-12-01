import React, { useCallback, useEffect, useState } from 'react';
import { AlertCircle, Camera, CheckCircle2, Loader2, Trash2 } from 'lucide-react';
import { supabase } from '../lib/supabaseClient';
import { getErrorMessage } from '../lib/errors';
import { prepareFileForUpload } from '../lib/imageShrink';
import { FACE_CONSENT_VERSION, FACE_COPY, deleteFacePhoto, fetchFacePhoto, saveFacePhoto, type FaceDb, type FacePhotoState } from '../lib/facePhoto';

// The face check on the documents page of tutor sign-up. Nothing shows unless the database asks for it (the switch is off until the CEO says yes).
// Its consent is separate from the documents consent and never pre-ticked.
export const FacePhotoCard: React.FC<{ tutorId: string }> = ({ tutorId }) => {
  const db = supabase as unknown as FaceDb;
  const [state, setState] = useState<FacePhotoState | null>(null);
  const [agreed, setAgreed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(() => { void fetchFacePhoto(db).then(setState); }, [db]);
  useEffect(load, [load]);

  if (!state || (!state.open && !state.path)) return null;
  const changed = state.consentVersion !== null && state.consentVersion !== FACE_CONSENT_VERSION;

  const run = async (action: () => Promise<void>) => {
    setBusy(true);
    setError(null);
    try {
      await action();
      load();
    } catch (e) {
      setError(getErrorMessage(e, FACE_COPY.failed));
    } finally {
      setBusy(false);
    }
  };
  const choose = (file: File) => run(async () => saveFacePhoto(db, tutorId, await prepareFileForUpload(file, { reencode: true })));

  return (
    <section aria-label={FACE_COPY.title} data-face-card className={`mt-4 rounded-2xl border p-4 ${state.path ? 'border-emerald-200 bg-emerald-50/40' : 'border-slate-200 bg-white'}`}>
      <h3 className="text-sm font-bold text-[#0F172A]">{FACE_COPY.title}</h3>
      <p className="text-xs text-slate-600 leading-relaxed mt-1">{FACE_COPY.why}</p>
      {state.path && (
        <p role="status" className="mt-2 flex items-center gap-1.5 text-xs font-bold text-[#15803D]"><CheckCircle2 className="w-4 h-4" aria-hidden="true" />{FACE_COPY.given}</p>
      )}
      {state.open && (
        changed ? <p role="alert" className="mt-2 text-xs font-semibold text-rose-700">{FACE_COPY.changed}</p> : (
          <>
            <label className="mt-3 flex items-start gap-2.5 text-xs text-slate-700 cursor-pointer">
              <input type="checkbox" checked={agreed} disabled={busy} onChange={(e) => setAgreed(e.target.checked)} className="mt-0.5 w-4 h-4 accent-[#15803D] shrink-0" />
              <span className="leading-relaxed">{FACE_COPY.consent}</span>
            </label>
            <p className="mt-2 text-[11px] text-slate-600">{FACE_COPY.tips}</p>
            <input
              id="face-photo-input"
              type="file"
              accept="image/jpeg,image/png"
              capture="user"
              className="hidden"
              disabled={!agreed || busy}
              onChange={(e) => {
                const file = e.target.files?.[0];
                if (file) void choose(file);
                e.target.value = '';
              }}
            />
            <button
              type="button"
              disabled={!agreed || busy}
              onClick={() => document.getElementById('face-photo-input')?.click()}
              className="mt-2 flex items-center justify-center gap-1.5 bg-[#0F172A] hover:bg-slate-800 disabled:opacity-40 disabled:cursor-not-allowed text-white text-xs font-bold px-4 py-3 rounded-xl cursor-pointer"
            >
              {busy ? <Loader2 className="w-3.5 h-3.5 animate-spin" aria-hidden="true" /> : <Camera className="w-3.5 h-3.5" aria-hidden="true" />}
              {state.path ? FACE_COPY.retake : FACE_COPY.take}
            </button>
          </>
        )
      )}
      {state.path && (
        <button type="button" disabled={busy} onClick={() => void run(() => deleteFacePhoto(db))} className="mt-2 flex items-center gap-1.5 py-2 text-xs font-bold text-rose-700 hover:underline disabled:opacity-40 cursor-pointer">
          <Trash2 className="w-3.5 h-3.5" aria-hidden="true" />{FACE_COPY.remove}
        </button>
      )}
      {error && <p role="alert" className="mt-2 flex items-start gap-1.5 text-xs text-rose-700 font-semibold"><AlertCircle className="w-3.5 h-3.5 shrink-0 mt-0.5" aria-hidden="true" />{error}</p>}
    </section>
  );
};
