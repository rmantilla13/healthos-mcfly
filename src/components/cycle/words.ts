// The Cycle page's words, and the one place that says what a day is. A day that hasn't come yet is always an estimate,
// and none is ever called safe.
import type { CervicalMucus, CycleData, CycleFields, CycleInsights, CyclePhase, FertilityDay, Flow, OvulationTest, SexualActivity, Symptom, TempDisturbance, TempSource, Units } from '../../../shared/types.ts';
import { daysBetween, fmt, fmtDate, shiftDate, temp } from '../../lib.ts';

/** All there is: the server's most. */
export const DAYS = 3650;
export const LOG = `/cycle?days=${DAYS}`;

export const FLOW: Record<Flow, string> = { none: 'None', unspecified: 'Some', light: 'Light', medium: 'Medium', heavy: 'Heavy' };
export const TEST: Record<OvulationTest, string> = { negative: 'Negative', lh_surge: 'LH surge', estrogen_surge: 'Estrogen surge', indeterminate: 'Unclear' };
export const MUCUS: Record<CervicalMucus, string> = { dry: 'Dry', sticky: 'Sticky', creamy: 'Creamy', watery: 'Watery', egg_white: 'Egg white' };
export const SEX: Record<SexualActivity, string> = { protected: 'Protected', unprotected: 'Unprotected', unspecified: 'Not noted' };
export const DISTURBED: Record<TempDisturbance, string> = { sick: 'Sick or feverish', alcohol: 'Alcohol', sleep: 'Short or unusual sleep', travel: 'Travel', other: 'Other' };
export const SYMPTOM: Record<Symptom, string> = {
  cramps: 'Cramps',
  bloating: 'Bloating',
  breast_tenderness: 'Breast tenderness',
  headache: 'Headache',
  acne: 'Acne',
  fatigue: 'Fatigue',
  mood_changes: 'Mood changes',
  back_pain: 'Lower back pain',
  nausea: 'Nausea',
  appetite_changes: 'Appetite changes',
  sleep_changes: 'Sleep changes',
  hot_flashes: 'Hot flashes',
};
export const SOURCE: Record<TempSource, string> = { bbt: 'Thermometer', wrist: 'Apple Watch', skin: 'WHOOP' };
/** As it reads in the middle of a sentence. */
export const READINGS: Record<TempSource, string> = { bbt: 'thermometer readings', wrist: 'Apple Watch wrist temperature', skin: 'WHOOP skin temperature' };
export const PHASE: Record<CyclePhase['name'], { name: string; note: string; when: string }> = {
  menstrual: { name: 'Period', note: 'Energy often picks up as it ends.', when: 'during your period' },
  follicular: { name: 'Follicular phase', note: 'Before ovulation. Estrogen rises through this phase.', when: 'before ovulation' },
  ovulatory: { name: 'Around ovulation', note: 'The days just before ovulation are the most fertile.', when: 'around ovulation' },
  luteal: { name: 'Luteal phase', note: 'After ovulation. Temperature and resting heart rate often run a little higher.', when: 'after ovulation' },
};
/** Against the most fertile day of a cycle, so never as a chance of pregnancy, which is a number of its own. */
const FERTILE: Record<FertilityDay['level'], string> = { medium: 'Fertile', high: 'Very fertile', peak: 'Most fertile' };
export const DEVIATION: Record<CycleInsights['deviations'][number]['kind'], (d: CycleInsights['deviations'][number]) => string> = {
  frequent: (d) => `${d.count} of your last ${d.of} cycles were shorter than 24 days.`,
  infrequent: (d) => `${d.count} of your last ${d.of} cycles were longer than 38 days.`,
  irregular: (d) => `Your last ${d.of} cycles varied by ${d.spread} days, more than the 7 to 9 days usually seen.`,
  prolonged: (d) => `${d.count} of your last ${d.of} periods lasted more than 8 days.`,
  spotting: (d) => `You logged spotting between periods in ${d.count} of your last ${d.of} cycles.`,
};

export const plural = (n: number, word: string) => `${n} ${word}${n === 1 ? '' : 's'}`;
export const span = (a: string, b: string) => (a === b ? fmtDate(a) : `${fmtDate(a)} to ${fmtDate(b)}`);
/** The estimate, or while fewer than two cycles are complete, the early one that leans on typical cycles. */
export const estimateOf = (d: CycleData) => d.estimate ?? d.earlyEstimate ?? null;
/** A difference between two temperatures: in °F it scales but doesn't shift. */
export const difference = (c: number, u: Units) => (u === 'imperial' ? c * 1.8 : c);
export const signed = (v: number, digits: number) => `${v > 0 ? '+' : v < 0 ? '−' : ''}${fmt(Math.abs(v), digits)}`;
export const tempChange = (c: number, u: Units) => `${signed(difference(c, u), 2)}${temp(0, u).unit}`;
export const temperature = (c: number, u: Units) => `${fmt(temp(c, u).value, 2)}${temp(c, u).unit}`;

/** Where today is in the cycle, and when the next period may come. */
export function headline(d: CycleData): string {
  const next = estimateOf(d)?.nextPeriod;
  if (!d.current) return 'No period logged yet';
  if (!next) return `Your last logged period started on ${fmtDate(d.current.start)}`;
  const when = next.earliest === next.latest ? `around ${fmtDate(next.date)}` : `between ${fmtDate(next.earliest)} and ${fmtDate(next.latest)}`;
  const days = daysBetween(d.today, next.date);
  return next.latest < d.today ? `Day ${d.current.day}. Your period was likely to start ${when}.` : `Day ${d.current.day}. Your next period is likely to start ${when}${days > 0 ? `, in about ${plural(days, 'day')}` : ''}.`;
}

/** What was logged on a day, in a line. */
export function describe(f: CycleFields, u: Units): string {
  return [
    f.flow && (f.flow === 'none' ? 'no flow' : `${FLOW[f.flow].toLowerCase()} flow`),
    f.periodStart && 'first day of a period',
    f.spotting && 'spotting',
    f.ovulationTest && `ovulation test: ${f.ovulationTest === 'lh_surge' ? TEST.lh_surge : TEST[f.ovulationTest].toLowerCase()}`,
    f.mucus && `${MUCUS[f.mucus].toLowerCase()} mucus`,
    f.bbt !== undefined && temperature(f.bbt, u),
    f.tempDisturbed && `temperature may be off (${DISTURBED[f.tempDisturbed].toLowerCase()})`,
    ...(f.symptoms ?? []).map((s) => SYMPTOM[s].toLowerCase()),
    f.sexualActivity && `sex (${SEX[f.sexualActivity].toLowerCase()})`,
  ]
    .filter(Boolean)
    .join(', ');
}

/** `start`: a day the next period may start on. */
export type Kind = 'period' | 'start' | 'fertile' | 'after';
/** Each phase's colour, wherever it shows. It carries no judgement, and words always say it too. */
export const COLOR: Record<Kind | 'other', string> = { period: 'var(--data-3)', start: 'var(--data-3)', fertile: 'var(--data-2)', after: 'var(--accent)', other: 'var(--line)' };
const NAME: Record<Kind, string> = { period: 'Period', fertile: 'Fertile, estimated', after: 'After ovulation', start: 'Next period may start' };
/** A chart's legend: only the kinds of day it draws. */
export const legendOf = (days: DayIs[], names: Partial<typeof NAME> = {}) =>
  (Object.keys(NAME) as Kind[]).filter((k) => days.some((d) => d.kind === k)).map((k) => ({ label: names[k] ?? NAME[k], color: COLOR[k], kind: k === 'start' ? ('dash' as const) : undefined }));
export type DayIs = {
  /** Its number in its cycle, 1 on the first day of the period. */
  day?: number;
  kind?: Kind;
  /** How fertile it is, estimated, against the most fertile day (1). None is known for the other days, which isn't no chance of pregnancy. */
  chance?: number;
  ovulation?: 'found' | 'estimated';
  words: string[];
};

/** What a day is, for the strip, the calendar and the temperature chart alike, so they can't disagree. */
export function dayReader(d: CycleData): (date: string) => DayIs {
  const next = estimateOf(d)?.nextPeriod;
  const history = d.history ?? [];
  const fertile = new Map((d.fertility ?? []).map((f) => [f.date, f]));
  const period = new Set([
    ...d.periods.flatMap((p) => Array.from({ length: p.days }, (_, i) => shiftDate(p.start, i))),
    ...d.days.filter((x) => x.flow && x.flow !== 'none').map((x) => x.date),
  ]);
  return (date) => {
    const cycle = history.findLast((c) => c.start <= date);
    const found = cycle?.ovulation?.date;
    const ovulated = found ?? (cycle && !cycle.end ? estimateOf(d)?.ovulation : undefined);
    const f = fertile.get(date);
    const start = next && date >= d.today && date >= next.earliest && date <= next.latest;
    const kind = period.has(date) ? 'period' : start ? 'start' : f ? 'fertile' : ovulated && date > ovulated ? 'after' : undefined;
    return {
      day: cycle && daysBetween(cycle.start, date) + 1,
      kind,
      chance: f?.chance,
      ovulation: ovulated !== date ? undefined : found ? 'found' : 'estimated',
      words: [
        kind === 'period' && 'Period',
        kind === 'start' && 'Next period may start',
        f && `${FERTILE[f.level]}, estimated`,
        ovulated === date && (found ? 'Ovulation' : 'Ovulation, estimated'),
        kind === 'after' && (found ? 'After ovulation' : 'After ovulation, estimated'),
      ].filter((w) => typeof w === 'string'),
    };
  };
}
