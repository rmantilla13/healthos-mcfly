// One day, hour by hour, against the person's typical day.
import { useCallback } from 'react';
import type { DaySeries } from '../../shared/types.ts';
import { M, type TickFormat, YAxis } from './Charts.tsx';
import { Tooltip, TooltipRow, areaPath, niceTicks, smoothPath, useScrub, useWidth } from './core.tsx';
import { HOURS, cumulative, extent, hourLabel, hourSpan, lastReading } from './day.ts';

type Pt = [number, number];

/** Runs of consecutive hours that have values, so a gap in the data isn't drawn through. */
function runs(values: (number | null)[], x: (h: number) => number, y: (v: number) => number): Pt[][] {
  const out: Pt[][] = [[]];
  values.forEach((v, h) => (v === null ? out.push([]) : out.at(-1)!.push([x(h), y(v)])));
  return out.filter((r) => r.length);
}

/**
 * `running`: a running total (steps, energy) climbing from zero at midnight, plotted at the end of each hour, against
 * the dashed typical total by then, so "ahead of or behind a usual day" reads at a glance. `hourly`: an hourly average
 * (heart rate) at the middle of each hour, with its low to high band. Only hours up to `through` are drawn.
 */
export function DayChart({
  kind,
  series,
  through,
  format,
  tickFormat = format,
  height = 200,
  goal,
  label,
}: {
  kind: 'running' | 'hourly';
  series: DaySeries;
  through: number | null;
  format: (v: number) => string;
  tickFormat?: TickFormat;
  height?: number;
  goal?: { value: number; label: string };
  label: string;
}) {
  const [ref, width] = useWidth<HTMLDivElement>();
  const running = kind === 'running';
  const plotW = Math.max(0, width - M.left - M.right);
  const x = useCallback((h: number) => M.left + ((running ? h + 1 : h + 0.5) / HOURS) * plotW, [running, plotW]);
  const { index, handlers } = useScrub(through === null ? 0 : through + 1, x);
  const shown = running ? cumulative(series.hours, through) : series.hours.map((v, h) => (through !== null && h <= through ? v : null));
  const band = !running && series.min && series.max ? { min: series.min, max: series.max } : null;
  const span = extent(shown, series.typical, band?.min, band?.max, goal ? [goal.value] : undefined);
  if (through === null || !span) {
    return (
      <p className="quiet chart-empty" style={{ height }}>
        {series.total ? 'No hourly readings on this day.' : 'No readings on this day.'}
      </p>
    );
  }

  const ticks = niceTicks(running ? 0 : span[0], span[1], 4);
  const lo = ticks[0];
  const hi = ticks.at(-1)!;
  const base = height - M.bottom;
  const y = (v: number) => M.top + (1 - (v - lo) / (hi - lo || 1)) * (base - M.top);
  // Running totals start from zero at midnight.
  const fromMidnight = (r: Pt[]): Pt[] => (running ? [[M.left, y(0)], ...r] : r);
  const lines = runs(shown, x, y).map(fromMidnight);
  const typical = runs(series.typical, x, y).map(fromMidnight);
  // Hours with both a low and a high, split where one is missing.
  const both = band ? band.min.map((v, h) => (h <= through && v !== null && band.max[h] !== null ? h : null)) : [];
  const bands = both.reduce<number[][]>((out, h) => (h === null ? [...out, []] : [...out.slice(0, -1), [...out.at(-1)!, h]]), [[]]);

  const endH = running ? through : lastReading(shown, through);
  const focusH = index ?? endH;
  const focusV = focusH === null ? null : shown[focusH];
  const xAt = (h: number) => M.left + (h / HOURS) * plotW;

  return (
    <div className="chart" ref={ref} style={{ height }}>
      {width > 0 && (
        <svg width={width} height={height} {...handlers} role="img" aria-label={label}>
          {band && bands.map((hs, k) => <path key={k} d={areaPath(hs.map((h) => [x(h), y(band.max[h]!)]), hs.map((h) => [x(h), y(band.min[h]!)]))} className="band" />)}
          <YAxis ticks={ticks} yOf={y} width={width} format={tickFormat} />
          {(plotW > 260 ? [0, 6, 12, 18, 24] : [0, 12, 24]).map((h) => (
            <text key={h} x={xAt(h)} y={height - 6} textAnchor={h === 0 ? 'start' : h === 24 ? 'end' : 'middle'} className="axis">
              {hourLabel(h)}
            </text>
          ))}
          {goal && (
            <g>
              <line x1={M.left} x2={width - M.right} y1={y(goal.value)} y2={y(goal.value)} className="guide" />
              <text x={M.left + 4} y={y(goal.value) - 5} className="axis halo">
                {goal.label}
              </text>
            </g>
          )}
          {typical.map((r, k) => (
            <path key={k} d={smoothPath(r)} className="typical" />
          ))}
          {lines.map((r, k) =>
            r.length > 1 ? <path key={k} d={smoothPath(r)} pathLength={1} className="data-line draw" /> : <circle key={k} cx={r[0][0]} cy={r[0][1]} r={3} className="data-dot" />,
          )}
          {index !== null && <line x1={x(index)} x2={x(index)} y1={M.top} y2={base} className="cross" />}
          {focusH !== null && focusV !== null && <circle cx={x(focusH)} cy={y(focusV)} r={5} className="data-dot" />}
          <rect width={width} height={height} fill="transparent" />
        </svg>
      )}
      {index !== null && (
        <Tooltip x={x(index)} y={y(shown[index] ?? series.typical[index] ?? (lo + hi) / 2)} width={width}>
          <div className="quiet">{hourSpan(index)}</div>
          {running ? (
            <>
              <TooltipRow value={format(shown[index] ?? 0)} label="so far" />
              <TooltipRow value={format(series.hours[index] ?? 0)} label="this hour" />
            </>
          ) : shown[index] !== null ? (
            <>
              <TooltipRow value={format(shown[index]!)} label="average" />
              {band && band.min[index] !== null && band.max[index] !== null && <TooltipRow value={`${tickFormat(band.min[index]!)} to ${format(band.max[index]!)}`} label="lowest to highest" />}
            </>
          ) : (
            <TooltipRow value="No reading" />
          )}
          {series.typical[index] !== null && <TooltipRow value={format(series.typical[index]!)} label={running ? 'usual by then' : 'usual'} />}
        </Tooltip>
      )}
    </div>
  );
}
