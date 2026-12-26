// What pages do to a range of days before drawing it.
import type { Point } from '../../shared/types.ts';
import { fmtDate, shiftDate } from '../lib.ts';

export const avg = (ps: Point[]) => (ps.length ? ps.reduce((a, p) => a + p.value, 0) / ps.length : null);

/** The days that are over: today's total is still growing, so it isn't a day to average or compare. */
export const finished = (ps: Point[], today: string) => ps.filter((p) => p.date !== today);

/** Past three months a bar a day is too thin to read, so each bar is a week's average, dated its Monday. */
export function weekly(ps: Point[], days: number): Point[] {
  if (days <= 90) return ps;
  const weeks = new Map<string, number[]>();
  for (const p of ps) {
    const d = new Date(`${p.date}T00:00:00Z`);
    d.setUTCDate(d.getUTCDate() - ((d.getUTCDay() + 6) % 7));
    const monday = d.toISOString().slice(0, 10);
    weeks.set(monday, [...(weeks.get(monday) ?? []), p.value]);
  }
  return [...weeks].map(([date, vs]) => ({ date, value: vs.reduce((a, b) => a + b, 0) / vs.length }));
}

export const weekLabel = (monday: string) => `Week of ${fmtDate(monday)}`;

/** Sleep stages as GET /api/trends names them, deepest first (a night's stacked bar starts at the bottom). */
export const STAGES = [
  { key: 'sleep_deep', label: 'Deep', color: 'var(--stage-deep)' },
  { key: 'sleep_light', label: 'Light', color: 'var(--stage-light)' },
  { key: 'sleep_rem', label: 'REM', color: 'var(--stage-rem)' },
  { key: 'sleep_awake', label: 'Awake', color: 'var(--stage-awake)' },
];

/** Past this many days an axis names months instead of days. */
export const LONG = 200;
/**
 * The days to label along an axis `span` days long, about `room` of them. Whole days apart: a week is every day, every
 * other or every third, never Mon, Tue, Thu. `step` is 7 for a bar a week, so each label is a bar's own day. On a long one, the first of every month, or of every second one and so on.
 */
export function dayTicks(from: string, span: number, room: number, step = 1): number[] {
  if (span <= LONG) {
    const slots = Math.round(span / step);
    const gaps = slots && Math.round(slots / Math.ceil(slots / room));
    return Array.from({ length: gaps + 1 }, (_, k) => gaps && Math.round((k / gaps) * slots) * step);
  }
  const firsts = Array.from({ length: span }, (_, d) => d + 1).filter((d) => shiftDate(from, d).endsWith('-01'));
  const every = [1, 2, 3, 4, 6].find((n) => firsts.length / n <= room) ?? 12 * Math.ceil(firsts.length / 12 / room);
  return firsts.filter((_, k) => k % every === 0);
}
