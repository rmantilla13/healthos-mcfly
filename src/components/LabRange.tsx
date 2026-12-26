// A blood result against the range its report printed: the strip, the words when it's outside, and how it changed since
// the test before. The words carry the meaning; the strip only repeats them. For Blood records and its dialogs.
import { type LabMarker, type LabResult, decimalsOf, rangeLabel, statusLabel, unitKey } from '../../shared/labs.ts';
import { fmtDate } from '../lib.ts';
import { RangeStrip } from '../ui/Usual.tsx';

export const isOut = (r: LabResult) => r.status === 'below' || r.status === 'above';
/** The server rounds a marker's values to four figures, so this writes them whole and drops the noise subtracting adds. */
export const num = (v: number) => v.toLocaleString(undefined, { maximumSignificantDigits: 4 });
export const printed = (r: LabResult) => (r.unit ? `${r.valueText} ${r.unit}` : r.valueText);

/** Said on screen only when the result is outside its range, and always read out. */
export const LabStatus = ({ r }: { r: LabResult }) =>
  isOut(r) ? (
    <span className="chip" data-tone="watch">
      {statusLabel(r)}
    </span>
  ) : (
    <span className="sr-only">{statusLabel(r)}</span>
  );

/** The result on its range, or the range in words when there are no numbers to place it on. `past`: earlier results. */
export function LabStrip({ r, past }: { r: LabResult; past?: number[] }) {
  const { value, range } = r;
  const words = range ? rangeLabel(r) : 'No range printed';
  if (value === null || !range || (range.low === null && range.high === null)) return <p className="strip-none">{words}</p>;
  return (
    <>
      <span className="sr-only">range {words}</span>
      <RangeStrip value={value} low={range.low} high={range.high} past={past} tone={isOut(r) ? 'watch' : undefined} limit={r.qualifier !== null}>
        {words}
      </RangeStrip>
    </>
  );
}

/**
 * "Up 12 since March": the latest result next to the test before it. Only two exact numbers on one scale are
 * subtracted; anything else ("<0.3", a word, a unit that can't be converted) says what the last one was instead.
 */
export function sinceLast(m: Pick<LabMarker, 'latest' | 'history' | 'points'>, today: string): string {
  const last = m.history.findLast((h) => h.collected < m.latest.collected);
  if (!last) return 'First test';
  const sameMonth = last.collected.slice(0, 7) === m.latest.collected.slice(0, 7);
  const year = last.collected.slice(0, 4) === today.slice(0, 4) ? undefined : 'numeric';
  const when = fmtDate(last.collected, sameMonth ? { month: 'short', day: 'numeric', year } : { month: 'long', year });
  const [before, now] = [last, m.latest].map((r) => m.points.find((p) => p.id === r.id)?.value);
  if (before === undefined || now === undefined) return `Was ${printed(last)} ${sameMonth ? 'on' : 'in'} ${when}`;
  // One converted from another unit has decimals that no lab printed: as many as the latest result has.
  const places = unitKey(last.unit) === unitKey(m.latest.unit) ? 9 : decimalsOf(m.latest.valueText, m.latest.value!);
  const change = Number((now - before).toFixed(places));
  if (!change) return `No change since ${when}`;
  return `${change > 0 ? 'Up' : 'Down'} ${num(Math.abs(change))} since ${when}`;
}
