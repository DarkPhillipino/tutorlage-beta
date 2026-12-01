import React, { useEffect, useRef, useState } from 'react';
import { AlertCircle, Loader2 } from 'lucide-react';
import { CAPTURE_COPY } from '../lib/captureCheck';

// The picture a tutor is about to send, with anything that looks wrong, and two choices. Nothing is sent until they press Send.
export const PhotoPreview: React.FC<{ file: Blob; warnings: string[]; busy: boolean; onSend: () => void; onAgain: () => void }> = ({ file, warnings, busy, onSend, onAgain }) => {
  const [url, setUrl] = useState<string | null>(null);
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const made = URL.createObjectURL(file);
    setUrl(made);
    box.current?.scrollIntoView({ block: 'nearest' });
    return () => URL.revokeObjectURL(made);
  }, [file]);
  return (
    <div ref={box} data-photo-preview role="group" aria-label={CAPTURE_COPY.title} className="rounded-xl border border-slate-300 bg-white p-3 space-y-2">
      <p className="text-sm font-bold text-[#0F172A]">{CAPTURE_COPY.title}</p>
      {url && <img src={url} alt="The picture you are about to send" className="w-full max-h-96 object-contain rounded-lg bg-slate-100" />}
      <p className="text-xs text-slate-600">{CAPTURE_COPY.check}</p>
      {warnings.map((w) => (
        <p key={w} className="flex items-start gap-1.5 text-xs font-semibold text-amber-700">
          <AlertCircle className="w-3.5 h-3.5 shrink-0 mt-0.5" />
          <span>{w}</span>
        </p>
      ))}
      <div className="flex flex-wrap gap-2">
        <button type="button" onClick={onSend} disabled={busy} className="flex items-center gap-1.5 bg-[#15803D] hover:bg-[#166534] disabled:opacity-50 text-white text-xs font-bold px-4 py-3 rounded-xl cursor-pointer">
          {busy && <Loader2 className="w-3.5 h-3.5 animate-spin" />}
          {CAPTURE_COPY.send}
        </button>
        <button type="button" onClick={onAgain} disabled={busy} className="bg-slate-100 hover:bg-slate-200 disabled:opacity-50 text-[#0F172A] text-xs font-bold px-4 py-3 rounded-xl cursor-pointer">
          {CAPTURE_COPY.again}
        </button>
      </div>
    </div>
  );
};
