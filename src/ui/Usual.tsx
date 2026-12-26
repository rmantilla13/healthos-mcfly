// Where a reading sits on its range. The range is always the middle 40% of the strip, whatever is measured, so readings
// in different units line up and one look down the column finds what's different.
import type { ReactNode } from 'react';
import type { Point } from '../../shared/types.ts';
import { type Against, NO_USUAL, against, usualText, wordsOf } from '../../shared/usual.ts';
import type { Tone } from './ui.tsx';

export const toneOf = (at: Against | null): Tone | undefined => (at === null || at === 'within' ? undefined : 'watch');

/** In % of the strip. A range with one end only (a lab's "<200" or ">39") runs on to the side it has no end on. */
function place(v: number, low: number | null, high: number | null) {
  if (low === null) return (70 * v) / (high || 1);
  if (high === null) return v < low ? (30 * v) / low : 30 + (40 * (v - low)) / (low || 1);
  return 30 + (40 * (v - low)) / (high - low || 1);
}
const onStrip = (at: number) => Math.min(98, Math.max(2, at));

/**
 * A reading on its range. `past` marks earlier readings, `limit` a result that is itself a limit ("<0.3"), and
 * `children` is the range in words. For the eye only: whatever is beside it says the same in words.
 */
export function RangeStrip({ value, low, high, past = [], tone, limit, children }: { value: number; low: number | null; high: number | null; past?: number[]; tone?: Tone; limit?: boolean; children?: ReactNode }) {
  const at = place(value, low, high);
  return (
    <div aria-hidden="true">
      <div className="strip">
        <span className="strip-band" style={{ left: low === null ? 0 : '30%', right: high === null ? 0 : '30%' }} />
        <svg viewBox="0 0 100 10" preserveAspectRatio="none">
          <path d={past.map((v) => `M${onStrip(place(v, low, high)).toFixed(1)},0V10`).join('')} />
        </svg>
        <span className="dot" data-tone={tone} data-limit={limit || undefined} data-off={at < 2 ? 'low' : at > 98 ? 'high' : undefined} style={{ left: `${onStrip(at)}%` }} />
      </div>
      {children && <p className="strip-range">{children}</p>}
    </div>
  );
}

/**
 * A reading on the person's own usual range, or on everyone's normal range for a `normal` point (blood oxygen's). `past`
 * is the days before; `format` writes the reading, without its unit.
 * `old`: from an earlier day than the one shown, about which it says nothing, so it's never marked.
 */
export function UsualStrip({ point, past, format, old }: { point: Point; past: Point[]; format: (v: number) => string; old?: boolean }) {
  if (point.low === undefined || point.high === undefined) return <p className="strip-none">{NO_USUAL}</p>;
  const usual = usualText(point, format);
  return (
    <div>
      <span className="sr-only">
        {point.normal ? 'Normal' : 'Usually'} {usual}
      </span>
      <RangeStrip value={point.value} low={point.low} high={point.high} past={past.map((p) => p.value)} tone={old ? 'quiet' : toneOf(against(point, format))}>
        {point.normal ? `Normal ${usual}` : usual}
      </RangeStrip>
    </div>
  );
}

/** The same in words, shown only when there's something to say: inside the usual it's just read out. */
export function UsualChip({ at, normal }: { at: Against | null; normal?: boolean }) {
  if (at === null) return null;
  return at === 'within' ? (
    <span className="sr-only">{wordsOf(at, normal)}</span>
  ) : (
    <span className="chip" data-tone="watch">
      {wordsOf(at, normal)}
    </span>
  );
}
