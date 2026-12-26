// Two signals side by side: the days that have both, whether one tends to be higher when the other is, and the sentence
// that says so. It never says why: two things can move together because of a third.
import type { Point } from '../../shared/types.ts';
import type { Signal } from '../signals.ts';

export type Pair = { date: string; x: number; y: number };

const MIN_DAYS = 14;

/** The days both were measured, oldest first. `later` takes the second one's reading from the day after. */
export function pairs(a: Point[], b: Point[], later: boolean): Pair[] {
  const second = new Map(b.map((p) => [Date.parse(p.date), p.value]));
  return a.flatMap((p) => {
    const y = second.get(Date.parse(p.date) + (later ? 86_400_000 : 0));
    return y === undefined ? [] : [{ date: p.date, x: p.value, y }];
  });
}

/** Each value's place from lowest to highest; equal values share the middle of theirs. */
function places(vs: number[]) {
  const sorted = [...vs].sort((a, b) => a - b);
  return vs.map((v) => (sorted.indexOf(v) + sorted.lastIndexOf(v)) / 2);
}

/**
 * Whether the second tends to be higher or lower when the first is high. It goes by place rather than size (Spearman's
 * correlation), so one wild day can't make a pattern, and it has to be both strong enough to see (0.3) and unlikely to
 * be luck for that many days (2 over their square root).
 */
export function pattern(ps: Pair[]): 'few' | 'none' | 'higher' | 'lower' {
  const n = ps.length;
  if (n < MIN_DAYS) return 'few';
  const [xs, ys] = [places(ps.map((p) => p.x)), places(ps.map((p) => p.y))];
  const middle = (n - 1) / 2;
  const sum = (as: number[], bs: number[]) => as.reduce((t, a, i) => t + (a - middle) * (bs[i] - middle), 0);
  const r = sum(xs, ys) / (Math.sqrt(sum(xs, xs) * sum(ys, ys)) || 1);
  return Math.abs(r) < Math.max(0.3, 2 / Math.sqrt(n)) ? 'none' : r > 0 ? 'higher' : 'lower';
}

/** A signal running high, as it reads after "On days with". */
const MORE: Partial<Record<Signal['id'], string>> = {
  sleep_hours: 'more sleep',
  resting_hr: 'a higher resting heart rate',
  resp_rate: 'a higher breathing rate',
  temperature: 'a higher temperature',
  strain: 'more strain',
  steps: 'more steps',
};

export function sentence(a: Pick<Signal, 'id' | 'inline'>, b: Pick<Signal, 'id' | 'inline'>, ps: Pair[], later: boolean): string {
  const found = pattern(ps);
  if (found === 'few') return `Needs at least ${MIN_DAYS} days with both (this range has ${ps.length})`;
  if (found === 'none') return `No clear pattern in ${ps.length} days`;
  const way = b.id === 'sleep_hours' ? { higher: 'longer', lower: 'shorter' }[found] : found;
  return `${later ? 'The day after' : 'On days with'} ${MORE[a.id] ?? `higher ${a.inline}`}, your ${b.inline} tended to be ${way} (${ps.length} days)`;
}
