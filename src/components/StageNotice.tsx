import React, { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { supabase } from '../lib/supabaseClient';
import { STAGE_PATH, loadStage, needsStageNotice, type StageInfo } from '../lib/academyStage';

// ACADEMY D28: on the Teaching page, ONLY while a tutor's scope is narrowed or their permission is paused (and the Academy is on), one quiet line pointing to the stage page.
// Any doubt (switch off, older database, no answer) shows nothing at all, so the page is exactly as before.
export const StageNotice: React.FC = () => {
  const [info, setInfo] = useState<StageInfo | null>(null);
  const navigate = useNavigate();
  useEffect(() => {
    let live = true;
    loadStage(supabase).then((s) => { if (live) setInfo(s); }).catch(() => undefined);
    return () => { live = false; };
  }, []);
  if (!info || !needsStageNotice(info) || !info.available) return null;
  return (
    <div className="mt-3 rounded-xl bg-[#FFF5DF] px-4 py-3 text-[14px] leading-relaxed text-[#925B12]" data-stage-notice>
      {info.stage === 'suspended' ? 'Your teaching permission is paused.' : 'Your teaching scope has been narrowed.'}{' '}
      <a href={STAGE_PATH} className="font-semibold underline min-h-[44px] inline-flex items-center" onClick={(e) => { e.preventDefault(); navigate(STAGE_PATH); window.scrollTo({ top: 0 }); }}>See why, and what you can do</a>
    </div>
  );
};
