import React from 'react';
import { ArrowLeft, ChevronRight } from 'lucide-react';
import { PriceLevel } from '../types';
import { LadderRow, tierGroups, tierRangeLine } from '../lib/ladderCopy';
import { PriceLadder } from './PriceLadder';

interface PriceTiersProps {
  rows: LadderRow[]; // the visible levels (visibleLadder has already left out any tier nobody real is in)
  available: Map<string, number> | null;
  onSelect: (level: PriceLevel) => void;
  currencySymbol: (code: string) => string;
  // The tier whose levels are open on the second screen, or null for the first screen with one card per tier. Held by the page, so the
  // search the person typed and the tier they had open both survive choosing a level and clearing it again.
  openTierId: number | null;
  onOpenTier: (tierId: number | null) => void;
}

export const BACK_TO_LEVELS = 'Back to levels';

// The prices, in two steps (CEO, 9 Dec 2026): first one card per tier with its name and its price range ("Associate, R50 - R150 per hour");
// tapping a card opens that tier's own levels (1A to 1D for Associate) with how a tutor gets to each, exactly the cards that used to be
// listed all at once. Choosing a level there is the same choice as before (onSelect), so nothing after it changes.
export const PriceTiers: React.FC<PriceTiersProps> = ({ rows, available, onSelect, currencySymbol, openTierId, onOpenTier }) => {
  const groups = tierGroups(rows);
  const open = openTierId === null ? null : groups.find((g) => g.tierId === openTierId) ?? null;

  if (open) {
    return (
      <div className="space-y-4 text-left" data-tier-open={open.tierId}>
        <button
          type="button"
          onClick={() => onOpenTier(null)}
          className="flex items-center space-x-1.5 text-xs font-bold text-slate-600 hover:text-[#0F172A] cursor-pointer"
        >
          <ArrowLeft className="w-4 h-4" aria-hidden="true" />
          <span>{BACK_TO_LEVELS}</span>
        </button>
        <PriceLadder rows={open.levels} available={available} selectedId={null} onSelect={onSelect} currencySymbol={currencySymbol} />
      </div>
    );
  }

  return (
    <div className="space-y-2.5 text-left" data-tier-cards>
      {groups.map((group) => (
        <button
          key={group.tierId}
          type="button"
          data-tier={group.tierId}
          onClick={() => onOpenTier(group.tierId)}
          className="w-full text-left flex items-center gap-4 p-4 rounded-2xl border border-slate-200 bg-white hover:border-[#15803D] hover:bg-emerald-50/40 transition-all cursor-pointer group"
        >
          <div className="flex-1 min-w-0">
            <div className="text-base font-extrabold text-[#0F172A] leading-tight">{group.name}</div>
            <div className="text-sm font-bold text-slate-700 mt-1">{tierRangeLine(group, currencySymbol(group.currencyCode))}</div>
            {group.quote && <p className="text-xs text-slate-500 mt-1.5 leading-relaxed">{group.quote}</p>}
          </div>
          <ChevronRight className="w-4 h-4 text-slate-400 group-hover:text-[#15803D] shrink-0" aria-hidden="true" />
        </button>
      ))}
    </div>
  );
};
