// Two signals against each other: a dot for each day that has both. What the dots add up to is said in words beside it
// (compare.ts).
import { type PointerEvent, useMemo } from 'react';
import { fmtDate, shiftDate } from '../lib.ts';
import { M, type TickFormat, YAxis } from './Charts.tsx';
import type { Pair } from './compare.ts';
import { Tooltip, TooltipRow, niceTicks, useCursor, useScrub, useWidth } from './core.tsx';

export type Axis = { name: string; unit: string; format: (v: number) => string; tickFormat: TickFormat };

const HEIGHT = 320;
/** Room for the upright axis's name above the dots, and the other's under its ticks. */
const TOP = 36;
const BOTTOM = 48;

const named = ({ name, unit }: Axis) => (unit ? `${name} (${unit})` : name);

export function Compare({ pairs, x, y, later }: { pairs: Pair[]; x: Axis; y: Axis; later: boolean }) {
  const [ref, width] = useWidth<HTMLDivElement>();
  // From left to right, so the arrow keys move the way they point.
  const days = useMemo(() => pairs.toSorted((a, b) => a.x - b.x || a.y - b.y), [pairs]);
  const cursor = useCursor();

  const span = (vs: number[], count: number) => niceTicks(Math.min(...vs), Math.max(...vs), count);
  const xs = span(days.map((p) => p.x), width < 480 ? 3 : 6);
  const ys = span(days.map((p) => p.y), 4);
  const base = HEIGHT - BOTTOM;
  const along = (v: number, ticks: number[]) => (v - ticks[0]) / (ticks.at(-1)! - ticks[0]);
  const xOf = (v: number) => M.left + 8 + along(v, xs) * (width - M.left - M.right - 16);
  const yOf = (v: number) => base - along(v, ys) * (base - TOP);

  const { index, handlers } = useScrub(days.length, (i) => xOf(days[i].x), days.map((p) => p.date), cursor);
  if (!days.length) return null;
  // The nearest dot, up and down as well as along.
  const point = (e: PointerEvent<SVGElement>) => {
    const box = e.currentTarget.getBoundingClientRect();
    const far = (p: Pair) => Math.hypot(xOf(p.x) - e.clientX + box.left, yOf(p.y) - e.clientY + box.top);
    cursor.set(days.reduce((a, b) => (far(b) < far(a) ? b : a)).date);
  };
  // A dot that's tapped stays read when the finger that covers it lifts.
  const leave = (e: PointerEvent) => e.pointerType !== 'touch' && cursor.set(null);
  const on = index === null ? undefined : days[index];
  const r = days.length > 100 ? 4 : 5;

  return (
    <div className="chart" ref={ref} style={{ height: HEIGHT }}>
      {width > 0 && (
        <svg width={width} height={HEIGHT} {...handlers} onPointerMove={point} onPointerDown={point} onPointerLeave={leave} role="img" aria-label={`${x.name} and ${y.name}: a dot for each of ${days.length} days`}>
          <text y={14} className="axis">
            {named(y)}
          </text>
          <YAxis ticks={ys} yOf={yOf} width={width} format={y.tickFormat} />
          {xs.map((t) => (
            <g key={t}>
              <line x1={xOf(t)} x2={xOf(t)} y1={TOP} y2={base} className="grid" />
              <text x={xOf(t)} y={base + 18} textAnchor="middle" className="axis">
                {x.tickFormat(t, xs[1] - xs[0])}
              </text>
            </g>
          ))}
          <text x={width - M.right} y={HEIGHT - 6} textAnchor="end" className="axis">
            {named(x)}
          </text>
          {on && <path d={`M${M.left},${yOf(on.y)} H${xOf(on.x)} V${base}`} fill="none" className="cross" />}
          {days.map((p) => (
            <circle key={p.date} cx={xOf(p.x)} cy={yOf(p.y)} r={r} className="data-dot" opacity={on && on !== p ? 0.45 : 1} />
          ))}
          {on && <circle cx={xOf(on.x)} cy={yOf(on.y)} r={r + 1.5} className="data-dot" />}
          <rect width={width} height={HEIGHT} fill="transparent" />
        </svg>
      )}
      {on && (
        <Tooltip x={xOf(on.x)} y={yOf(on.y)} width={width}>
          <TooltipRow value={x.format(on.x)} label={x.name} />
          <TooltipRow value={y.format(on.y)} label={y.name} />
          <div className="quiet">{later ? `${fmtDate(on.date)}, then ${fmtDate(shiftDate(on.date, 1))}` : fmtDate(on.date, { weekday: 'short', month: 'short', day: 'numeric', year: 'numeric' })}</div>
        </Tooltip>
      )}
    </div>
  );
}
