// What healthOS measures, once: what each reading is called, the stored metrics behind it, where it's taken on the
// body, how it's written, and which Home card it is. Home, Vitals and Body's map all read this list.
import { useMemo } from 'react';
import type { LearnKey } from '../shared/learn.ts';
import type { MetricKey } from '../shared/metrics.ts';
import type { Point, Trends, Units } from '../shared/types.ts';
import { type Against, against, daySentence, usualText } from '../shared/usual.ts';
import type { BodyPoint, SpotName } from './body/BodyMap.tsx';
import { daysBetween, fmt, fmtDate, hoursMinutes, mass, temp, useApi, useUnits } from './lib.ts';
import { toneOf } from './ui/Usual.tsx';

export type Signal = {
  /** Its explanation in shared/learn.ts, and its name in addresses. */
  id: LearnKey;
  name: string;
  /** As it reads in the middle of a sentence. */
  inline: string;
  /** Names in GET /api/trends, the preferred one first: devices differ in which they send. */
  metrics: string[];
  /** Its detail sheet; none for temperature and blood tests. */
  sheet?: MetricKey;
  /** Where it's taken, or comes from. Without one it's worked out from several places, `from`. */
  spot?: SpotName;
  from?: SpotName[];
  unit: string;
  write: (v: number, u: Units) => string;
  /** The Home card it is, for people who hid or added it. */
  card?: string;
  /** A total that grows through the day: today's isn't compared with a whole day's usual. */
  total?: true;
  /** Never held against a usual: weight, and cardio fitness, which comes too rarely to have one. */
  plain?: true;
};

const digits = (n: number) => (v: number) => fmt(v, n);

export const SIGNALS: Signal[] = [
  { id: 'sleep_hours', name: 'Sleep', inline: 'sleep', metrics: ['sleep_hours'], sheet: 'sleep_hours', spot: 'head', unit: '', write: hoursMinutes, card: 'home.sleep' },
  { id: 'resting_hr', name: 'Resting heart rate', inline: 'resting heart rate', metrics: ['resting_hr'], sheet: 'resting_hr', spot: 'heart', unit: 'bpm', write: digits(0), card: 'home.rhr' },
  { id: 'hrv', name: 'Heart rate variability', inline: 'heart rate variability', metrics: ['hrv_rmssd', 'hrv_sdnn'], sheet: 'hrv', spot: 'wrist', unit: 'ms', write: digits(0), card: 'home.hrv' },
  { id: 'resp_rate', name: 'Breathing rate', inline: 'breathing rate', metrics: ['resp_rate'], sheet: 'resp_rate', spot: 'lungLeft', unit: 'a minute', write: digits(1), card: 'home.resp' },
  { id: 'spo2', name: 'Blood oxygen', inline: 'blood oxygen', metrics: ['spo2'], sheet: 'spo2', spot: 'lungRight', unit: '%', write: digits(0), card: 'home.spo2' },
  { id: 'temperature', name: 'Temperature', inline: 'temperature', metrics: ['body_temp', 'wrist_temp', 'skin_temp'], spot: 'otherWrist', unit: '°', write: (v, u) => fmt(temp(v, u).value, 1) },
  { id: 'recovery', name: 'Recovery', inline: 'recovery', metrics: ['recovery'], sheet: 'recovery', from: ['head', 'heart', 'lungLeft', 'wrist'], unit: '%', write: digits(0), card: 'home.readiness' },
  { id: 'strain', name: 'Strain', inline: 'strain', metrics: ['strain'], sheet: 'strain', from: ['heart', 'shoulder', 'thigh'], unit: 'of 21', write: digits(1), card: 'home.load', total: true },
  { id: 'steps', name: 'Steps', inline: 'step count', metrics: ['steps'], sheet: 'steps', spot: 'foot', unit: '', write: digits(0), card: 'home.activity', total: true },
  { id: 'vo2max', name: 'Cardio fitness', inline: 'cardio fitness', metrics: ['vo2max'], sheet: 'vo2max', spot: 'thigh', unit: 'mL/kg·min', write: digits(1), plain: true },
  { id: 'glucose', name: 'Glucose', inline: 'glucose', metrics: ['glucose'], sheet: 'glucose', spot: 'upperArm', unit: 'mg/dL', write: digits(0) },
  { id: 'body_composition', name: 'Weight', inline: 'weight', metrics: ['weight'], sheet: 'weight', spot: 'otherFoot', unit: 'kg', write: (v, u) => fmt(mass(v, u).value, 1), plain: true },
];
export const signalOf = (id: string) => SIGNALS.find((s) => s.id === id);
/** Each temperature by itself. They differ by a degree or more, so a watch's never stands in for a thermometer's. */
export const TEMPERATURES: Signal[] = [
  ['body_temp', 'Body temperature'],
  ['wrist_temp', 'Wrist temperature'],
  ['skin_temp', 'Skin temperature'],
].map(([metric, name]) => ({ ...signalOf('temperature')!, name, inline: name.toLowerCase(), metrics: [metric] }));
/** Which reading it is, for a temperature; otherwise the signal's name. */
export const nameOf = (r: Reading) => TEMPERATURES.find((t) => t.metrics[0] === r.metric)?.name ?? r.signal.name;
export const signalOfMetric = (metric: string) => SIGNALS.find((s) => s.metrics.includes(metric));

/** A unit as the person sees it: °C or °F, kg or lb. */
export const unitOf = (s: Signal, u: Units) => (s.id === 'temperature' ? temp(0, u).unit : s.id === 'body_composition' ? mass(0, u).unit : s.unit);
/** "72 ms", "97%", "7h 12m". */
export function written(s: Signal, v: number, u: Units) {
  const unit = unitOf(s, u);
  return `${s.write(v, u)}${unit && !/^[%°]/.test(unit) ? ' ' : ''}${unit}`;
}

export type Reading = {
  signal: Signal;
  /** The stored metric the points are from. */
  metric: string;
  points: Point[];
  latest: Point;
  /** Where the latest sits against the person's usual; null while there's none, for an unfinished total, and for a plain one. */
  at: Against | null;
  /** Days between it and the day shown. */
  age: number;
  /** Today's total, still growing. */
  soFar: boolean;
};

/** Each signal's readings over the `days` up to `day`, with the person's usual range. Those never measured are left out. */
export function useReadings(signals: Signal[], { days, day, date, today }: { days: number; day: string; date: string | null; today: string }) {
  const units = useUnits();
  const metrics = [...new Set(signals.flatMap((s) => s.metrics))].join(',');
  const { data, error, loading, current } = useApi<Trends>(`/trends?metrics=${metrics}&days=${days}&usual=1${date ? `&date=${date}` : ''}`);
  const readings = useMemo(
    () =>
      data &&
      signals.flatMap((signal): Reading[] => {
        // The newest, or the preferred one on a tie, as the server picks it (pickMetric): so a row and its sheet agree.
        const found = signal.metrics.filter((m) => data[m]?.length).map((m) => ({ metric: m, points: data[m], latest: data[m].at(-1)! }));
        const best = found.reduce<(typeof found)[number] | undefined>((a, b) => (a && a.latest.date >= b.latest.date ? a : b), undefined);
        if (!best) return [];
        const soFar = Boolean(signal.total) && best.latest.date === today;
        return [{ signal, ...best, at: soFar || signal.plain ? null : against(best.latest, (v) => signal.write(v, units)), age: daysBetween(best.latest.date, day), soFar }];
      }),
    [data, metrics, day, today, units],
  );
  return { readings, error, loading, current };
}

/** The day in a sentence, from the readings taken that day. */
export function sayDay(readings: Reading[], units: Units, past = false) {
  const taken = readings.filter((r) => r.age === 0 && !r.soFar && !r.signal.plain);
  if (taken.length) {
    return daySentence(
      taken.map(({ signal, latest, at }) => ({ name: signal.inline, at, value: written(signal, latest.value, units), usual: usualText(latest, (v) => signal.write(v, units)), normal: latest.normal })),
      past,
      readings.some((r) => r.age > 0),
    );
  }
  if (!readings.length) return 'No readings yet. Each morning, yours will show here next to what’s usual for you.';
  return past ? 'Nothing was measured on this day. These are the readings before it.' : 'Nothing from last night yet. These are your latest readings.';
}

/** Its point on the body. A reading from an earlier day says nothing about the one shown, so it isn't marked. */
export const pointOf = (signal: Signal, reading: Reading | undefined, units: Units): BodyPoint => ({
  id: signal.id,
  spot: signal.spot,
  from: signal.from,
  label: signal.name,
  note: reading && `${written(signal, reading.latest.value, units)}${reading.age ? `, ${fmtDate(reading.latest.date)}` : ''}`,
  tone: !reading || reading.age ? 'quiet' : toneOf(reading.at),
});
