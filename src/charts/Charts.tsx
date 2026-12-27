// The app's charts. A line for a level (heart rate, weight), bars for an amount (steps, hours), stacked bars for its
// parts. Each has the same tooltip by mouse, touch and arrow keys, and ChartPanel gives it a table of every value.
import { type ReactNode, useCallback, useState } from 'react';
import type { Point } from '../../shared/types.ts';
import { AGAINST_WORDS, against, bandName, outsideName, usualText } from '../../shared/usual.ts';
import { Icon } from '../components/Icon.tsx';
import { daysBetween, fmtDate, longDate, shiftDate, tableDate } from '../lib.ts';
import { Panel, Segmented } from '../ui/ui.tsx';
import { toneOf } from '../ui/Usual.tsx';
import { LONG, avg, dayTicks } from './range.ts';
import { type Cursor, Tooltip, TooltipRow, areaPath, barPath, niceTicks, smoothPath, useScrub, useWidth } from './core.tsx';

export const M = { top: 12, right: 10, bottom: 26, left: 40 };

/** Writes a tick: the value, and the step between ticks for labels that need its decimals (stepDigits). */
export type TickFormat = (v: number, step?: number) => string;
/** Every chart: what it writes, what it's called (read out), and optionally the days it spans and shares. */
type Common = {
  format: (v: number) => string;
  tickFormat?: TickFormat;
  label: string;
  height?: number;
  /** The first and last day of the axis; the data's own otherwise. */
  from?: string;
  to?: string;
  cursor?: Cursor;
  /** How a point's day reads in the tooltip ("Week of Oct 13"). */
  periodLabel?: (date: string) => string;
};


export function YAxis({ ticks, yOf, width, format }: { ticks: number[]; yOf: (v: number) => number; width: number; format: TickFormat }) {
  const step = ticks.length > 1 ? ticks[1] - ticks[0] : undefined;
  return (
    <g>
      {ticks.map((t) => (
        <g key={t}>
          <line x1={M.left} x2={width - M.right} y1={yOf(t)} y2={yOf(t)} className="grid" />
          <text x={M.left - 8} y={yOf(t)} dy="0.32em" textAnchor="end" className="axis">
            {format(t, step)}
          </text>
        </g>
      ))}
    </g>
  );
}

/** The days or months along the bottom, as many as fit, so labels never meet however uneven the data is. */
export function XAxis({ from, span, xOf, width, height, step }: { from: string; span: number; xOf: (day: number) => number; width: number; height: number; step?: number }) {
  const room = Math.max(1, Math.min(6, Math.floor((width - M.left - M.right) / 84)));
  const days = dayTicks(from, span, room, step);
  return (
    <g>
      {days.map((day, k) => {
        const x = xOf(day);
        const date = shiftDate(from, day);
        const newYear = !k || date.slice(0, 4) !== shiftDate(from, days[k - 1]).slice(0, 4);
        const text = fmtDate(date, span <= LONG ? { month: 'short', day: 'numeric' } : { month: 'short', year: newYear ? 'numeric' : undefined });
        return (
          <text key={day} x={x} y={height - 6} textAnchor={x < 24 ? 'start' : x > width - 24 ? 'end' : 'middle'} className="axis">
            {text}
          </text>
        );
      })}
    </g>
  );
}

/** The points' own days, as numbers along an axis that may start before them. */
export function useDayAxis(dates: string[], width: number, from?: string, to?: string, inset = 0) {
  const start = from ?? dates[0] ?? '';
  const end = to ?? dates.at(-1) ?? start;
  const span = start ? Math.max(0, daysBetween(start, end)) : 0;
  const xOf = useCallback((day: number) => M.left + inset + (span ? day / span : 0.5) * (width - M.left - M.right - inset * 2), [span, width, inset]);
  return { start, span, xOf, at: (date: string) => daysBetween(start, date) };
}

/**
 * A level over time. When the points carry the person's usual range (usual=1), it's the shaded band, and on up to
 * three months of days the ones outside it are marked. `range` is a fixed range instead (a lab's own).
 */
export function TrendChart({
  points,
  format,
  tickFormat = format,
  label,
  height = 200,
  from,
  to,
  cursor,
  periodLabel = longDate,
  range,
  dots = false,
  gapDays = 3,
  xLabels = true,
}: Common & {
  points: Point[];
  /** Off for charts stacked on one time axis, all but the last. */
  xLabels?: boolean;
  range?: { low: number | null; high: number | null };
  /** A dot on every reading, for the few that a lab or a scale gives. */
  dots?: boolean;
  /** Points further apart than this many days are a gap, and the line breaks there. */
  gapDays?: number;
}) {
  const [ref, width] = useWidth<HTMLDivElement>();
  const dates = points.map((p) => p.date);
  const axis = useDayAxis(dates, width, from, to);
  const xAt = (i: number) => axis.xOf(axis.at(dates[i]));
  const { index, here, handlers } = useScrub(points.length, xAt, dates, cursor);
  if (!points.length) return <NoData height={height} />;

  const values = points.flatMap((p) => [p.value, p.low ?? p.value, p.high ?? p.value]).concat([range?.low, range?.high].filter((v) => v !== null && v !== undefined));
  const [min, max] = [Math.min(...values), Math.max(...values)];
  // With no range to give the scale, it spans at least 5% of the value, so 300 g of weight doesn't look like a cliff.
  const room = range || points.some((p) => p.low !== undefined) ? 0 : Math.max(0, max * 0.05 - (max - min)) / 2;
  const ticks = niceTicks(min - room, max + room, height < 130 ? 2 : 4);
  const lo = ticks[0];
  const hi = ticks.at(-1)!;
  const base = height - (xLabels ? M.bottom : M.top);
  const yOf = (v: number) => M.top + (1 - (v - lo) / (hi - lo || 1)) * (base - M.top);

  // Break the line where days are missing, rather than drawing through the gap.
  const runs: number[][] = [];
  points.forEach((p, i) => (i && daysBetween(points[i - 1].date, p.date) <= gapDays ? runs.at(-1)!.push(i) : runs.push([i])));
  const known = (i: number) => points[i].low !== undefined && points[i].high !== undefined;
  const on = index === null ? points.length - 1 : index;
  const at = against(points[on], format);

  return (
    <div className="chart" ref={ref} style={{ height }}>
      {width > 0 && (
        <svg width={width} height={height} {...handlers} role="img" aria-label={label}>
          {range && <rect x={M.left} width={width - M.left - M.right} y={yOf(range.high ?? hi)} height={Math.max(0, yOf(range.low ?? lo) - yOf(range.high ?? hi))} className="band" />}
          {runs.map((run) => {
            const usual = run.filter(known);
            return <path key={run[0]} d={areaPath(usual.map((i) => [xAt(i), yOf(points[i].high!)]), usual.map((i) => [xAt(i), yOf(points[i].low!)]))} className="band" />;
          })}
          <YAxis ticks={ticks} yOf={yOf} width={width} format={tickFormat} />
          {xLabels && <XAxis from={axis.start} span={axis.span} xOf={axis.xOf} width={width} height={height} />}
          {runs.map((run) =>
            run.length > 1 ? (
              <path key={`${dates[run[0]]}-${points.length}`} d={smoothPath(run.map((i) => [xAt(i), yOf(points[i].value)]))} pathLength={1} className="data-line draw" />
            ) : (
              <circle key={dates[run[0]]} cx={xAt(run[0])} cy={yOf(points[run[0]].value)} r={3} className="data-dot" />
            ),
          )}
          {points.map((p, i) => {
            const tone = toneOf(against(p, format));
            return dots || (marks(points, i) && tone) ? <circle key={p.date} cx={xAt(i)} cy={yOf(p.value)} r={dots ? 4.5 : 3.5} className="data-dot" data-tone={tone} /> : null;
          })}
          {index !== null && <line x1={xAt(index)} x2={xAt(index)} y1={M.top} y2={base} className="cross" />}
          <circle cx={xAt(on)} cy={yOf(points[on].value)} r={5} className="data-dot" data-tone={toneOf(at)} />
          <rect width={width} height={height} fill="transparent" />
        </svg>
      )}
      {here && index !== null && (
        <Tooltip x={xAt(index)} y={yOf(points[index].value)} width={width}>
          <TooltipRow value={format(points[index].value)} label={periodLabel(points[index].date)} />
          {at && <div>{AGAINST_WORDS[at]}</div>}
        </Tooltip>
      )}
    </div>
  );
}

type Row = { date: string; values: Record<string, number> };
export type StackSeries = { key: string; label: string; color: string };

/**
 * An amount per day, and its parts when it has any (`series`, from the bottom up). Days without a reading are gaps,
 * never zeros. `partial` is a day that isn't over, drawn lighter. `goal` is a dashed line, which the legend names.
 */
export function StackedBars({
  rows,
  series,
  format,
  tickFormat = format,
  label,
  height = 200,
  from,
  to,
  cursor,
  periodLabel = longDate,
  goal,
  partial,
  stepDays = 1,
}: Common & { rows: Row[]; series: StackSeries[]; goal?: number; partial?: string; stepDays?: number }) {
  const [ref, width] = useWidth<HTMLDivElement>();
  const dates = rows.map((r) => r.date);
  const slots = dates.length ? daysBetween(from ?? dates[0], to ?? dates.at(-1)!) / stepDays + 1 : 1;
  const slot = (width - M.left - M.right) / slots;
  const barW = Math.max(1, Math.min(24, slot > 5 ? slot - 2 : slot * 0.8));
  const axis = useDayAxis(dates, width, from, to, slot / 2);
  const xAt = (i: number) => axis.xOf(axis.at(dates[i]));
  const { index, here, handlers } = useScrub(rows.length, xAt, dates, cursor);
  if (!rows.length) return <NoData height={height} />;

  const totalOf = (r: Row) => series.reduce((a, s) => a + (r.values[s.key] ?? 0), 0);
  const ticks = niceTicks(0, Math.max(...rows.map(totalOf), goal ?? 0) || 1, 4);
  const base = height - M.bottom;
  const yOf = (v: number) => base - (v / ticks.at(-1)!) * (base - M.top);
  const shown = index === null ? null : rows[index];

  return (
    <div className="chart" ref={ref} style={{ height }}>
      {width > 0 && (
        <svg width={width} height={height} {...handlers} role="img" aria-label={label}>
          <YAxis ticks={ticks} yOf={yOf} width={width} format={tickFormat} />
          <XAxis from={axis.start} span={axis.span} xOf={axis.xOf} width={width} height={height} step={stepDays} />
          <g key={`${dates[0]}-${rows.length}`}>
            {rows.map((r, i) => {
              const parts = series.filter((s) => r.values[s.key] > 0);
              let sum = 0;
              return (
                <g key={r.date} className="bar-grow" opacity={(index !== null && index !== i ? 0.55 : 1) * (r.date === partial ? 0.5 : 1)}>
                  {parts.map((s, k) => {
                    const foot = yOf(sum) - (k && barW >= 4 ? 2 : 0);
                    sum += r.values[s.key];
                    // Only the last part has the rounded end; 2px of the panel shows between parts.
                    return <path key={s.key} d={barPath(xAt(i) - barW / 2, yOf(sum), barW, foot - yOf(sum), k === parts.length - 1 ? 4 : 0)} fill={s.color} />;
                  })}
                </g>
              );
            })}
          </g>
          {goal && <line x1={M.left} x2={width - M.right} y1={yOf(goal)} y2={yOf(goal)} className="guide" />}
          <rect width={width} height={height} fill="transparent" />
        </svg>
      )}
      {here && shown && index !== null && (
        <Tooltip x={xAt(index)} y={Math.min(base - 24, Math.max(M.top + 16, yOf(totalOf(shown))))} width={width}>
          <TooltipRow value={format(totalOf(shown))} label={periodLabel(shown.date)} />
          {series.length > 1 && [...series].reverse().map((s) => <TooltipRow key={s.key} color={s.color} value={format(shown.values[s.key] ?? 0)} label={s.label} />)}
          {shown.date === partial && <div>So far today</div>}
        </Tooltip>
      )}
    </div>
  );
}

const ONE: StackSeries[] = [{ key: 'v', label: '', color: 'var(--accent)' }];
/** An amount per day. */
export const BarChart = ({ points, ...rest }: Omit<Parameters<typeof StackedBars>[0], 'rows' | 'series'> & { points: Point[] }) => (
  <StackedBars rows={points.map((p) => ({ date: p.date, values: { v: p.value } }))} series={ONE} {...rest} />
);

/** A trend small enough to sit in a row, beside the words and numbers that say what it shows. */
export function Spark({ values, width = 96, height = 28 }: { values: number[]; width?: number; height?: number }) {
  if (values.length < 2) return null;
  const lo = Math.min(...values);
  const span = Math.max(...values) - lo || 1;
  const pts = values.map((v, i): [number, number] => [5 + (i / (values.length - 1)) * (width - 10), 5 + (1 - (v - lo) / span) * (height - 10)]);
  return (
    <svg width={width} height={height} aria-hidden="true">
      <path d={smoothPath(pts)} className="data-line" />
      <circle cx={pts.at(-1)![0]} cy={pts.at(-1)![1]} r={4} className="data-dot" />
    </svg>
  );
}

/** What the marks are: a square for bars and bands, a line, or a dashed line. */
export const Legend = ({ items }: { items: { label: string; color: string; kind?: 'line' | 'dash' }[] }) => (
  <ul className="legend">
    {items.map((it) => (
      <li key={it.label}>
        <i data-kind={it.kind} style={it.kind === 'dash' ? { color: it.color } : { background: it.color }} />
        {it.label}
      </li>
    ))}
  </ul>
);
/** Days outside the usual are marked on up to three months of them: over a year they'd hide the line. The last always is. */
const marks = (points: Point[], i: number) => points.length <= 100 || i === points.length - 1;
/** What the band on a TrendChart means, and its marked days when there are any. */
export function UsualLegend({ charts }: { charts: { points: Point[]; format: (v: number) => string }[] }) {
  const out = charts.some(({ points, format }) => points.some((p, i) => marks(points, i) && toneOf(against(p, format))));
  const names = [...new Set(charts.map((c) => bandName(c.points)))];
  const [band, outside] = names.length > 1 ? ['Your usual, or normal for blood oxygen', 'Outside it'] : [names[0], outsideName(charts.flatMap((c) => c.points))];
  return <Legend items={[{ label: band, color: 'var(--usual)' }, ...(out ? [{ label: outside, color: 'var(--watch)' }] : [])]} />;
}

const NoData = ({ height }: { height: number }) => (
  <p className="quiet chart-empty" style={{ height }}>
    Nothing recorded in this range.
  </p>
);

/** `rows` go oldest first; the table shows the newest first. A day, or a value and its unit, stays on one line: only longer words wrap. */
export type ChartData = { columns: string[]; rows: ReactNode[][] };

export function DataTable({ columns, rows }: ChartData) {
  return (
    <div className="table-wrap" tabIndex={0} role="region" aria-label={columns.join(', ')}>
      <table>
        <thead>
          <tr>
            {columns.map((c) => (
              <th key={c} scope="col">
                {c}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.toReversed().map((r, i) => (
            <tr key={i}>
              {r.map((c, j) => (
                <td key={j} className={String(c).length < 30 ? 'nowrap' : undefined}>
                  {c}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

/**
 * A chart with its title and the same values as a table, so nothing depends on pointing.
 * `onOpen`: the title opens more about it, such as a metric's own sheet.
 */
export function ChartPanel({ title, note, legend, table, onOpen, className, children }: { title: string; note?: ReactNode; legend?: ReactNode; table: ChartData; onOpen?: () => void; className?: string; children: ReactNode }) {
  const [view, setView] = useState<'chart' | 'table'>('chart');
  return (
    <Panel
      title={
        onOpen ? (
          <button type="button" className="opens" onClick={onOpen}>
            {title}
            <Icon name="chevron-right" size={16} />
          </button>
        ) : (
          title
        )
      }
      note={note}
      className={className}
      action={
        <Segmented
          label={`${title}: chart or table`}
          value={view}
          onChange={setView}
          options={[
            { value: 'chart', label: 'Chart', icon: 'chart' },
            { value: 'table', label: 'Table', icon: 'table' },
          ]}
        />
      }
    >
      {view === 'table' ? (
        <DataTable {...table} />
      ) : (
        <>
          {legend}
          {children}
        </>
      )}
    </Panel>
  );
}

/** A level over a range: its latest value and average in words, the line over the person's usual, and the same as a table. */
export function TrendPanel({ title, points, format, note, onOpen, className, ...chart }: Omit<Parameters<typeof TrendChart>[0], 'label'> & { title: string; note?: string; onOpen?: () => void; className?: string }) {
  const last = points.at(-1);
  const long = !!last && daysBetween(points[0].date, last.date) > 90;
  const mean = avg(points);
  const usual = points.some((p) => p.low !== undefined);
  return (
    <ChartPanel
      title={title}
      onOpen={onOpen}
      className={className}
      note={last && mean !== null ? `${format(last.value)} on ${fmtDate(last.date)}, ${format(mean)} on average${note ? `. ${note}` : ''}` : note}
      legend={usual && <UsualLegend charts={[{ points, format }]} />}
      table={{
        columns: ['Day', title, ...(usual ? [bandName(points)] : [])],
        rows: points.map((p) => [tableDate(p.date, long), format(p.value), ...(usual ? [usualText(p, format)] : [])]),
      }}
    >
      <TrendChart points={points} format={format} label={`${title} over time`} {...chart} />
    </ChartPanel>
  );
}
