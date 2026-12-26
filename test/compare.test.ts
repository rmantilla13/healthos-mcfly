// Vitals, "Two signals together": which days are paired, when it's a pattern, and what it says. And the days an axis names.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pairs, pattern, sentence } from '../src/charts/compare.ts';
import { dayTicks } from '../src/charts/range.ts';
import { shiftDate } from '../src/lib.ts';

const day = (i: number) => new Date(Date.UTC(2026, 1, 20) + i * 86_400_000).toISOString().slice(0, 10);
const points = (vs: number[]) => vs.map((value, i) => ({ date: day(i), value }));
/** The same shuffle every time: 0 to n-1 in an order with no trend. */
const mixed = (n: number) => Array.from({ length: n }, (_, i) => (i * 7 + 3) % n);

const sleep = { id: 'sleep_hours', inline: 'sleep' } as const;
const hrv = { id: 'hrv', inline: 'heart rate variability' } as const;

test('only days with both are paired, and "the day after" crosses the end of a month', () => {
  const a = [{ date: '2026-02-27', value: 1 }, { date: '2026-02-28', value: 2 }, { date: '2026-03-02', value: 3 }];
  const b = [{ date: '2026-02-28', value: 20 }, { date: '2026-03-01', value: 30 }, { date: '2026-03-02', value: 40 }];
  assert.deepEqual(pairs(a, b, false), [{ date: '2026-02-28', x: 2, y: 20 }, { date: '2026-03-02', x: 3, y: 40 }]);
  assert.deepEqual(pairs(a, b, true), [{ date: '2026-02-27', x: 1, y: 20 }, { date: '2026-02-28', x: 2, y: 30 }]);
});

test('says what the days show, and never more', () => {
  const x = mixed(30);
  const up = pairs(points(x), points(x.map((v, i) => v + (i % 3))), false);
  assert.equal(pattern(up), 'higher');
  assert.equal(sentence(sleep, hrv, up, false), 'On days with more sleep, your heart rate variability tended to be higher (30 days)');
  assert.equal(sentence(hrv, sleep, up, true), 'The day after higher heart rate variability, your sleep tended to be longer (30 days)');

  const down = pairs(points(x), points(x.map((v) => -v)), false);
  assert.equal(sentence(hrv, sleep, down, false), 'On days with higher heart rate variability, your sleep tended to be shorter (30 days)');

  assert.equal(sentence(sleep, hrv, up.slice(0, 13), false), 'Needs at least 14 days with both (this range has 13)');
});

test('chance, a flat line and one wild day are not a pattern', () => {
  const unrelated = pairs(points(Array.from({ length: 30 }, (_, i) => i)), points(mixed(30)), false);
  assert.equal(sentence(sleep, hrv, unrelated, false), 'No clear pattern in 30 days');
  assert.equal(pattern(pairs(points(mixed(30)), points(Array(30).fill(97)), false)), 'none');
  assert.equal(pattern([...unrelated.slice(0, 29), { date: day(29), x: 9000, y: 9000 }]), 'none');
});

test('an axis names days evenly apart, and over a year the first of evenly spaced months', () => {
  const named = (from: string, span: number, room: number) => dayTicks(from, span, room).map((d) => shiftDate(from, d));
  assert.deepEqual(dayTicks('2026-12-18', 6, 6), [0, 1, 2, 3, 4, 5, 6]);
  assert.deepEqual(dayTicks('2026-12-18', 6, 2), [0, 3, 6]);
  assert.deepEqual(dayTicks('2026-12-18', 0, 4), [0]);
  assert.deepEqual(named('2025-12-24', 365, 6), ['2026-01-01', '2026-03-01', '2026-05-01', '2026-07-01', '2026-09-01', '2026-11-01']);
  assert.deepEqual(named('2025-12-24', 365, 3), ['2026-01-01', '2026-05-01', '2026-09-01']);
  // A bar a week is labelled on its own Monday.
  assert.deepEqual(dayTicks('2026-11-23', 28, 6, 7), [0, 7, 14, 21, 28]);
  // Years of weigh-ins: still no more than fit.
  assert.ok(dayTicks('2016-03-05', 3900, 5).length <= 5);
});
