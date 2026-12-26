// Sleep on a clock. NightPanel: one night, hanging from the line between awake and asleep, so the deeper the sleep the
// lower it reaches, with heart rate under it on the same hours. BedToWake: many nights, each a bar from falling asleep
// to waking, with the evening at the top.
import type { PointerEvent } from 'react';
import type { DayData, SleepNightDetail, SleepSegment, SleepStage } from '../../shared/types.ts';
import { hourLabel } from './day.ts';
import { clock, daysBetween, duration, fmt, fmtDate, hoursMinutes } from '../lib.ts';
import { ChartPanel, M, XAxis, YAxis, useDayAxis } from './Charts.tsx';
import { type Cursor, Tooltip, TooltipRow, barPath, niceTicks, smoothPath, useCursor, useScrub, useWidth } from './core.tsx';
import { STAGES } from './range.ts';

const HOUR = 3_600_000;
const ms = (iso: string) => Date.parse(iso);

const [deep, light, rem, awake] = STAGES;
/** Each stage's name and colour, and how far below the line it reaches. */
const LOOK: Record<SleepStage, { label: string; color: string; depth: number }> = {
  deep: { ...deep, depth: 3 },
  light: { ...light, depth: 2 },
  rem: { ...rem, depth: 1 },
  awake: { ...awake, depth: 0 },
  in_bed: { label: 'In bed', color: 'var(--mark)', depth: 0 },
  // All an older Watch says.
  asleep: { label: 'Asleep', color: light.color, depth: 2 },
};
export const hasStages = (segments: SleepSegment[]) => segments.some((s) => s.stage === 'deep' || s.stage === 'rem' || s.stage === 'light');

// ---------- one night ----------

type Hour = { at: number; wall: string; bpm: number | null; typical: number | null };

/** The night's clock hours, each with its heart rate. The clocks can change during a night, on an hour, so each hour is read in the offset of the next timestamp. */
function hoursOf(stamps: string[], days: DayData[]): Hour[] {
  const offset = (iso: string) => {
    const m = /([+-])(\d{2}):?(\d{2})$/.exec(iso);
    return m ? (m[1] === '-' ? -1 : 1) * (Number(m[2]) * 60 + Number(m[3])) * 60_000 : 0;
  };
  const out: Hour[] = [];
  const first = ms(stamps[0]) + offset(stamps[0]);
  for (let at = first - (first % HOUR) - offset(stamps[0]); at < ms(stamps.at(-1)!); at += HOUR) {
    const wall = new Date(at + offset(stamps.find((s) => ms(s) >= at)!)).toISOString();
    const heart = days.find((d) => d.date === wall.slice(0, 10))?.metrics.heart_rate;
    const hour = Number(wall.slice(11, 13));
    out.push({ at, wall, bpm: heart?.hours[hour] ?? null, typical: heart?.typical[hour] ?? null });
  }
  return out;
}

/** One night as a chart, and the same as a table. Nothing when only its totals are known. */
export function NightPanel({ night, days, note }: { night: SleepNightDetail; days: DayData[]; note: string }) {
  const { segments } = night;
  const start = segments[0]?.start ?? night.fellAsleep;
  const end = segments.at(-1)?.end ?? night.wokeUp;
  if (!start || !end) return null;
  const hours = hoursOf(segments.length ? segments.flatMap((s) => [s.start, s.end]) : [start, end], days);
  const heart = hours.some((h) => h.bpm !== null);
  if (!segments.length && !heart) return null;
  const bpm = (v: number | null | undefined) => (v == null ? '' : `${fmt(v)} bpm`);
  return (
    <ChartPanel
      className="bare"
      title="Through the night"
      note={note}
      table={
        segments.length
          ? {
              columns: ['From', 'To', 'Stage', 'Length', ...(heart ? ['Heart rate'] : [])],
              // Tables turn their rows round to show the newest day first; a night reads from its beginning.
              rows: segments.toReversed().map((s) => [clock(s.start), clock(s.end), LOOK[s.stage].label, duration(length(s)), ...(heart ? [bpm(hourAt(hours, s)?.bpm)] : [])]),
            }
          : { columns: ['Hour', 'Heart rate', 'Usual'], rows: hours.toReversed().map((h) => [clock(h.wall), bpm(h.bpm), bpm(h.typical)]) }
      }
    >
      <NightChart key={start} segments={segments} start={start} end={end} hours={hours} heart={heart} />
    </ChartPanel>
  );
}

const length = (s: SleepSegment) => (ms(s.end) - ms(s.start)) / 60_000;
/** The hour a stretch's middle falls in. */
const hourAt = (hours: Hour[], s: { start: string; end: string }) => hours.findLast((h) => h.at <= (ms(s.start) + ms(s.end)) / 2);

const LEFT = 44;
const RIGHT = 10;
/** How far a waking stands above the line. */
const UP = 18;
/** The height of a level of sleep: the same at any width, so the page doesn't move once the width is known. */
const ROW = 48;
const LANE = 72;

function NightChart({ segments, start, end, hours, heart }: { segments: SleepSegment[]; start: string; end: string; hours: Hour[]; heart: boolean }) {
  const [ref, width] = useWidth<HTMLDivElement>();
  const from = ms(start);
  const to = ms(end);
  const plot = width - LEFT - RIGHT;
  const x = (t: number) => LEFT + (Math.min(to, Math.max(from, t)) - from) * (plot / (to - from));

  // What can be pointed at: each stretch, or each hour when there's only heart rate.
  const stops = segments.length ? segments.map((s) => [ms(s.start), ms(s.end)]) : hours.map((h) => [h.at, h.at + HOUR]);
  const ids = stops.map(([a]) => String(a));
  const cursor = useCursor();
  // As many hours as have room for their label.
  const every = [1, 2, 3, 4].find((n) => (n * HOUR * plot) / (to - from) >= 48) ?? 6;
  const middle = (i: number) => (x(stops[i][0]) + x(stops[i][1])) / 2;
  const { index, handlers } = useScrub(stops.length, middle, ids, cursor);
  // The stretch under the pointer, not the one whose middle is nearest: a long one can sit beside a short one.
  const point = (e: PointerEvent<SVGElement>) => {
    const t = from + (e.clientX - e.currentTarget.getBoundingClientRect().left - LEFT) * ((to - from) / plot);
    cursor.set(ids.at(stops.findIndex(([, b]) => t < b))!);
  };

  const staged = hasStages(segments);
  const depthOf = (s: SleepStage) => (s === 'asleep' && !staged ? 1 : LOOK[s].depth);
  const levels = staged ? [LOOK.rem, LOOK.light, LOOK.deep] : segments.length ? [{ ...LOOK.asleep, depth: 1 }] : [];
  const line = segments.length ? UP + 4 : 0;
  const floor = line + levels.length * ROW;
  const lane = floor + 34;
  const base = heart ? lane + LANE : floor;
  const height = base + M.bottom;

  const beats = hours.flatMap((h) => [h.bpm, h.typical]).filter((v) => v !== null);
  const ticks = niceTicks(Math.min(...beats), Math.max(...beats), 2);
  const yOf = (v: number) => lane + (1 - (v - ticks[0]) / (ticks.at(-1)! - ticks[0])) * LANE;
  /** The line through one of an hour's two values, in pieces where hours are missing. */
  const lines = (key: 'bpm' | 'typical') =>
    hours
      .reduce<[number, number][][]>((out, h) => (h[key] === null ? [...out, []] : [...out.slice(0, -1), [...out.at(-1)!, [x(h.at + HOUR / 2), yOf(h[key])]]]), [[]])
      .filter((r) => r.length);

  const on = index === null ? null : segments[index];
  const hour = index === null ? null : on ? hourAt(hours, on) : hours[index];

  return (
    <div className="chart" ref={ref} style={{ height }}>
      {width > 0 && (
        <svg
          width={width}
          height={height}
          {...handlers}
          onPointerMove={point}
          onPointerDown={point}
          role="img"
          aria-label={`${segments.length ? `How deep you slept${heart ? ', and your heart rate,' : ''}` : 'Your heart rate'} from ${clock(start)} to ${clock(end)}`}
        >
          {segments.length > 0 && (
            <text x={LEFT - 8} y={line - UP / 2} dy="0.32em" textAnchor="end" className="axis">
              Awake
            </text>
          )}
          {levels.map((l) => (
            <g key={l.label}>
              <line x1={LEFT} x2={width - RIGHT} y1={line + l.depth * ROW} y2={line + l.depth * ROW} className="grid" />
              <text x={LEFT - 8} y={line + l.depth * ROW} dy="0.32em" textAnchor="end" className="axis">
                {l.label}
              </text>
            </g>
          ))}
          {/* Sleep sinks from the line and wakings rise from it. */}
          {[true, false].map((up) => (
            <g key={String(up)} className="bar-grow" style={{ transformOrigin: up ? 'bottom' : 'top' }}>
              {segments.map((s, i) => {
                const depth = depthOf(s.stage);
                if ((depth === 0) !== up) return null;
                const x0 = x(ms(s.start));
                const w = Math.max(1.5, x(ms(s.end)) - x0 - 1);
                const h = up ? UP : depth * ROW;
                return (
                  <path key={s.start} d={barPath(x0, 0, w, h)} transform={up ? `translate(0 ${line - h})` : `translate(0 ${line + h}) scale(1 -1)`} fill={LOOK[s.stage].color} opacity={index === null || index === i ? 1 : 0.55} />
                );
              })}
            </g>
          ))}
          {segments.length > 0 && <line x1={LEFT} x2={width - RIGHT} y1={line} y2={line} className="cross" />}
          {heart && (
            <g>
              <text x={LEFT} y={lane - 12} className="axis">
                Heart rate. Dashed: your usual day.
              </text>
              {ticks.map((t) => (
                <g key={t}>
                  <line x1={LEFT} x2={width - RIGHT} y1={yOf(t)} y2={yOf(t)} className="grid" />
                  <text x={LEFT - 8} y={yOf(t)} dy="0.32em" textAnchor="end" className="axis">
                    {fmt(t)}
                  </text>
                </g>
              ))}
              {lines('typical').map((r) => (
                <path key={r[0][0]} d={smoothPath(r)} className="typical" />
              ))}
              {lines('bpm').map((r, k) =>
                r.length > 1 ? <path key={k} d={smoothPath(r)} pathLength={1} className="data-line draw" /> : <circle key={k} cx={r[0][0]} cy={r[0][1]} r={3} className="data-dot" />,
              )}
              {hour?.bpm != null && <circle cx={x(hour.at + HOUR / 2)} cy={yOf(hour.bpm)} r={5} className="data-dot" />}
            </g>
          )}
          {hours
            .filter((h) => h.at >= from && Number(h.wall.slice(11, 13)) % every === 0)
            .map((h) => (
              <text key={h.at} x={x(h.at)} y={height - 6} textAnchor="middle" className="axis">
                {hourLabel(Number(h.wall.slice(11, 13)))}
              </text>
            ))}
          <rect width={width} height={height} fill="transparent" />
        </svg>
      )}
      {index !== null && (
        <Tooltip x={middle(index)} y={on ? line + (depthOf(on.stage) * ROW) / 2 : lane + LANE / 2} width={width}>
          {on && <TooltipRow color={LOOK[on.stage].color} value={LOOK[on.stage].label} label={duration(length(on))} />}
          <div>{on ? `${clock(on.start)} to ${clock(on.end)}` : hour && `From ${clock(hour.wall)}`}</div>
          {hour?.bpm != null && <TooltipRow value={`${fmt(hour.bpm)} bpm`} label="heart rate" />}
        </Tooltip>
      )}
    </div>
  );
}

// ---------- many nights ----------

/** Minutes after 18:00 as a clock time, so an evening and the small hours after it sit side by side: 330 is 23:30. */
export const eveningClock = (min: number) => clock(new Date((Math.round(min) + 18 * 60) * 60_000).toISOString());

/** A night in minutes after 18:00, or a week's average of them. */
export type Span = { date: string; bed: number; wake: number; hours: number | null };

/** `usual` draws the usual bedtime and wake-up across the nights. */
export function BedToWake({
  nights,
  usual,
  from = nights[0]?.date,
  to = nights.at(-1)?.date,
  stepDays = 1,
  periodLabel = (d) => fmtDate(d, { weekday: 'short', month: 'short', day: 'numeric' }),
  cursor,
}: {
  nights: Span[];
  usual?: { bed: number; wake: number };
  from?: string;
  to?: string;
  stepDays?: number;
  periodLabel?: (date: string) => string;
  cursor?: Cursor;
}) {
  const height = 300;
  const [ref, width] = useWidth<HTMLDivElement>();
  const dates = nights.map((n) => n.date);
  const slot = (width - M.left - M.right) / (from && to ? daysBetween(from, to) / stepDays + 1 : 1);
  const barW = Math.max(1, Math.min(24, slot > 5 ? slot - 2 : slot * 0.8));
  const axis = useDayAxis(dates, width, from, to, slot / 2);
  const xAt = (i: number) => axis.xOf(axis.at(dates[i]));
  const { index, here, handlers } = useScrub(nights.length, xAt, dates, cursor);
  if (!nights.length) {
    return (
      <p className="quiet chart-empty" style={{ height }}>
        Nothing recorded in this range.
      </p>
    );
  }

  const times = [...nights, ...(usual ? [usual] : [])];
  const first = Math.min(...times.map((n) => n.bed));
  const last = Math.max(...times.map((n) => n.wake));
  const step = last - first > 14 * 60 ? 240 : 120;
  const top = Math.floor(first / step) * step;
  const ticks = Array.from({ length: Math.ceil((last - top) / step) + 1 }, (_, k) => top + k * step);
  const base = height - M.bottom;
  const yOf = (min: number) => M.top + ((min - top) / (ticks.at(-1)! - top)) * (base - M.top);
  const night = index === null ? null : nights[index];

  return (
    <div className="chart" ref={ref} style={{ height }}>
      {width > 0 && (
        <svg width={width} height={height} {...handlers} role="img" aria-label="When each night began and ended">
          <YAxis ticks={ticks} yOf={yOf} width={width} format={(min) => hourLabel(min / 60 + 18)} />
          <g key={`${from}-${nights.length}`} className="bar-grow" style={{ transformOrigin: 'top' }}>
            {nights.map((n, i) => (
              <rect key={n.date} x={xAt(i) - barW / 2} y={yOf(n.bed)} width={barW} height={Math.max(1, yOf(n.wake) - yOf(n.bed))} rx={Math.min(4, barW / 2)} fill="var(--accent)" opacity={index !== null && index !== i ? 0.55 : 1} />
            ))}
          </g>
          {usual &&
            (['bed', 'wake'] as const).map((k) => (
              <line key={k} x1={M.left} x2={width - M.right} y1={yOf(usual[k])} y2={yOf(usual[k])} className="guide" />
            ))}
          <XAxis from={axis.start} span={axis.span} xOf={axis.xOf} width={width} height={height} step={stepDays} />
          <rect width={width} height={height} fill="transparent" />
        </svg>
      )}
      {here && night && (
        <Tooltip x={xAt(index!)} y={(yOf(night.bed) + yOf(night.wake)) / 2} width={width}>
          <TooltipRow value={`${eveningClock(night.bed)} to ${eveningClock(night.wake)}`} label={periodLabel(night.date)} />
          {night.hours !== null && <div>{hoursMinutes(night.hours)} asleep</div>}
        </Tooltip>
      )}
    </div>
  );
}
