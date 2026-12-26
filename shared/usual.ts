// A reading against the person's own usual: the mean of the 30 days before it, give or take one and a half standard
// deviations (server/query.ts withUsual, sent as a point's low and high). One rule and one set of words for every page.
import type { Point } from './types.ts';

export type Against = 'well_below' | 'below' | 'within' | 'above' | 'well_above';

/**
 * Null while there's no usual: fewer than seven days of readings in the 30 before this one. With `format`, how
 * the page writes the reading, one that's written the same as the edge of the range counts as inside it.
 */
export function against({ value, low, high }: Point, format: (v: number) => string | number = (v) => v): Against | null {
  if (low === undefined || high === undefined) return null;
  const edge = value > high ? high : value < low ? low : value;
  if (format(value) === format(edge)) return 'within';
  const well = Math.abs(value - (low + high) / 2) > high - low;
  return value > high ? (well ? 'well_above' : 'above') : well ? 'well_below' : 'below';
}

export const AGAINST_WORDS: Record<Against, string> = {
  well_below: 'Well below your usual',
  below: 'Below your usual',
  within: 'Within your usual',
  above: 'Above your usual',
  well_above: 'Well above your usual',
};
/** Everyone's normal range (blood oxygen's, `normal` on a point), where higher is better: only below it is said. */
export const NORMAL_WORDS: Record<Against, string> = { well_below: 'Low', below: 'Slightly low', within: 'Normal', above: 'Normal', well_above: 'Normal' };
/** A reading's words, on the person's usual or, with `normal`, on everyone's normal range. */
export const wordsOf = (at: Against, normal?: boolean) => (normal ? NORMAL_WORDS : AGAINST_WORDS)[at];

/** True in the first week, and for ever of a reading taken too rarely to get one (glucose from a meter, once a week). */
export const NO_USUAL = 'No usual yet';

/** "52 to 55", as the page writes the reading; empty while there's none. */
export function usualText({ low, high }: Point, format: (v: number) => string) {
  if (low === undefined || high === undefined) return '';
  const [from, to] = [format(low), format(high)];
  return from === to ? from : `${from} to ${to}`;
}

const listed = (names: string[]) => (names.length > 1 ? `${names.slice(0, -1).join(', ')} and ${names.at(-1)}` : names[0]);

type Said = { name: string; at: Against | null; value: string; usual: string; normal?: boolean };

/**
 * The day in a sentence or two, from where each reading sits. `name` is as it reads mid-sentence ("resting heart rate").
 * One below everyone's normal range (blood oxygen) goes first, by itself, as it isn't about the person's usual.
 */
export function daySentence(signals: Said[], past = false, older = false): string {
  const low = signals.filter((s) => s.normal && s.at !== null && s.at !== 'within');
  const lows = low.map((s) => `Your ${s.name} ${past ? 'was' : 'is'} ${s.value}, ${NORMAL_WORDS[s.at!].toLowerCase()}; normal is ${s.usual}.`);
  const rest = signals.filter((s) => !low.includes(s));
  return [...lows, ...(rest.length || !low.length ? [usualSentence(rest, past, older, low.length > 0)] : [])].join(' ');
}

function usualSentence(signals: Said[], past: boolean, older: boolean, also: boolean): string {
  const [is, are] = past ? ['was', 'were'] : ['is', 'are'];
  if (!signals.length) return 'No readings for this day.';
  const known = signals.filter((s) => s.at !== null);
  if (!known.length) return `${NO_USUAL}. It takes seven readings within 30 days.`;
  const out = known.filter((s) => s.at !== 'within');
  const missing = known.length < signals.length;
  const here = older ? `here from ${past ? 'that day' : 'today'}` : 'here';
  if (!out.length) {
    if (!missing && known.length > 1) return `Everything${also ? ' else' : ''} ${here} ${is} within your usual.`;
    const which = known.length > 3 ? `${known.length} of your ${signals.length} readings` : `Your ${listed(known.map((s) => s.name))}`;
    return `${which} ${known.length > 1 ? are : is} within your usual.${missing ? ' The rest have no usual yet.' : ''}`;
  }
  const others = known.length > out.length;
  const rest = missing ? ` ${others ? 'Some of the others' : 'The rest'} have no usual yet.` : others ? ` Everything else ${here} ${is} as usual.` : '';
  const side = (at: Against | null) => (at!.endsWith('above') ? 'above' : 'below');
  const names = listed(out.map((s) => s.name));
  if (out.length === 1) return `Your ${names} ${is} ${out[0].value}, ${out[0].at!.replace('_', ' ')} your usual ${out[0].usual}.${rest}`;
  const together = out.every((s) => side(s.at) === side(out[0].at));
  // Too many to name in one sentence: how many, and the page lists them.
  if (out.length > 3) return `${out.length < signals.length ? `${out.length} of your ${signals.length}` : `All ${out.length} of your`} readings ${are} ${together ? side(out[0].at) : 'outside'} your usual.`;
  if (together) return `Your ${names} ${are} ${side(out[0].at)} your usual.${rest}`;
  if (out.length === 2) return `Your ${out[0].name} ${is} ${side(out[0].at)} your usual and your ${out[1].name} ${is} ${side(out[1].at)} it.${rest}`;
  return `Your ${names} ${are} outside your usual.${rest}`;
}
