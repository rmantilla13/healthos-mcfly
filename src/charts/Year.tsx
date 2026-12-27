// A year as a calendar: a square for each day, a column for each week, stronger the higher the reading. Days outside the
// person's usual have a ring. On a phone it scrolls sideways inside itself, starting at the newest week.
import { type KeyboardEvent, type PointerEvent, useLayoutEffect, useRef, useState } from 'react';
import type { Point } from '../../shared/types.ts';
import { AGAINST_WORDS, against, outsideName } from '../../shared/usual.ts';
import { daysBetween, fmtDate, shiftDate } from '../lib.ts';
import { toneOf } from '../ui/Usual.tsx';
import { Tooltip, TooltipRow, useWidth } from './core.tsx';

/** Room for the weekdays on the left, which stay put, and the months along the top. */
const LEFT = 34;
const TOP = 20;

const SHADES = [20, 40, 60, 80, 100].map((part) => `color-mix(in oklab, var(--accent) ${part}%, var(--surface))`);

export function Year({ points, from, to, format, label }: { points: Point[]; from: string; to: string; format: (v: number) => string; label: string }) {
  const [ref, width] = useWidth<HTMLDivElement>();
  const box = useRef<HTMLDivElement>(null);
  const [day, setDay] = useState<string | null>(null);

  const monday = shiftDate(from, -((new Date(`${from}T00:00:00Z`).getUTCDay() + 6) % 7));
  const weeks = Math.floor(daysBetween(monday, to) / 7) + 1;
  const room = Math.max(0, width - LEFT);
  const fits = room / weeks;
  // As wide as there's room for. When that's too small to see and touch, wide enough, with half a week cut off at the
  // edge to show that there's more to scroll to.
  const cell = fits >= 13 ? Math.min(fits, 18) : room / (Math.ceil(room / 18) - 0.5);
  const place = (date: string) => {
    const n = daysBetween(monday, date);
    return { x: Math.floor(n / 7) * cell, y: TOP + (n % 7) * cell };
  };
  useLayoutEffect(() => {
    if (box.current) box.current.scrollLeft = box.current.scrollWidth;
  }, [width, to]);

  // The ends leave out the highest and lowest one in twenty, so one odd day can't make all the others look the same. Each
  // day's usual counts too, so a steady reading looks steady.
  const sorted = points.flatMap((p) => [p.value, p.low ?? p.value, p.high ?? p.value]).sort((a, b) => a - b);
  const low = sorted[Math.floor((sorted.length - 1) * 0.05)];
  const high = sorted[Math.ceil((sorted.length - 1) * 0.95)];
  const step = (high - low) / SHADES.length;
  /** The shade of each reading as it's written, lowest first: days that read the same look the same. */
  const shades = new Map<string, number>();
  for (const v of points.map((p) => p.value).sort((a, b) => a - b))
    if (!shades.has(format(v))) shades.set(format(v), Math.min(4, Math.max(0, Math.floor((v - low) / (step || 1)))));
  const steps = [...shades];
  // The key names the ends of the shades that are there.
  const [first, last] = [steps[0]?.[1] ?? 0, steps.at(-1)?.[1] ?? 0];

  const days = new Map(points.map((p) => [p.date, p]));
  const ringed = (p: Point) => toneOf(against(p, format)) === 'watch';
  /** A month is named over the week its first day is in, if at least four of its weeks are here. */
  const months = Array.from({ length: weeks }, (_, w) => shiftDate(monday, w * 7 + 6).slice(0, 7))
    .flatMap((month, w, all) => (month === all[w - 1] ? [] : [{ month, w }]))
    .filter(({ w }, i, all) => (all[i + 1]?.w ?? weeks) - w >= 4);

  const point = (e: PointerEvent<SVGElement>) => {
    const at = e.currentTarget.getBoundingClientRect();
    const row = Math.min(6, Math.max(0, Math.floor((e.clientY - at.top - TOP) / cell)));
    const date = shiftDate(monday, Math.floor((e.clientX - at.left) / cell) * 7 + row);
    setDay(date >= from && date <= to ? date : null);
  };
  const onKeyDown = (e: KeyboardEvent) => {
    const by = { ArrowUp: -1, ArrowDown: 1, ArrowLeft: -7, ArrowRight: 7 }[e.key];
    const next = e.key === 'Home' ? from : e.key === 'End' ? to : by && shiftDate(day ?? to, by);
    if (next) {
      e.preventDefault();
      if (next < from || next > to) return;
      setDay(next);
      const { x } = place(next);
      const view = box.current!;
      view.scrollLeft = Math.min(x, Math.max(view.scrollLeft, x + cell - view.clientWidth));
    } else if (e.key === 'Escape' && day) {
      // Only the reading goes: the dialog around it stays open.
      e.preventDefault();
      setDay(null);
    }
  };

  const on = day ? days.get(day) : undefined;
  const at = on ? against(on, format) : null;
  const height = TOP + cell * 7;
  return (
    <>
      <ul className="legend">
        {first !== last && (
          <li>
            {steps.findLast(([, s]) => s === first)![0]} or less
            {SHADES.slice(first, last + 1).map((background) => (
              <i key={background} style={{ background }} />
            ))}
            {steps.find(([, s]) => s === last)![0]} or more
          </li>
        )}
        {points.some(ringed) && (
          <li>
            <i style={{ boxShadow: 'inset 0 0 0 2px var(--watch)' }} />
            {outsideName(points)}
          </li>
        )}
      </ul>
      <div className="chart" ref={ref} style={{ minHeight: height, display: 'flex', alignItems: 'flex-start' }}>
        {width > 0 && (
          <>
            <svg width={LEFT} height={height} aria-hidden="true">
              {[0, 2, 4, 6].map((row) => (
                <text key={row} y={TOP + (row + 0.5) * cell} dy="0.32em" className="axis">
                  {fmtDate(shiftDate(monday, row), { weekday: 'short' })}
                </text>
              ))}
            </svg>
            <div ref={box} style={{ overflowX: 'auto', overflowY: 'hidden' }}>
              <svg
                width={weeks * cell}
                height={height}
                style={{ outlineOffset: -2 }}
                role="img"
                aria-label={label}
                tabIndex={0}
                onPointerMove={point}
                onPointerDown={point}
                // A day that's tapped stays read when the finger that covers it lifts.
                onPointerLeave={(e) => e.pointerType !== 'touch' && setDay(null)}
                onFocus={() => setDay((d) => d ?? to)}
                onBlur={() => setDay(null)}
                onKeyDown={onKeyDown}
              >
                <rect width={weeks * cell} height={height} fill="transparent" />
                {months.map(({ month, w }) => (
                  <text key={month} x={w * cell} y={12} className="axis">
                    {fmtDate(`${month}-01`, { month: 'short', year: month.endsWith('-01') ? 'numeric' : undefined })}
                  </text>
                ))}
                {Array.from({ length: daysBetween(from, to) + 1 }, (_, i) => {
                  const date = shiftDate(from, i);
                  const { x, y } = place(date);
                  const p = days.get(date);
                  const ring = p && ringed(p);
                  const inset = ring ? 4 : 1;
                  return (
                    <g key={date}>
                      <rect x={x + inset} y={y + inset} width={cell - inset * 2} height={cell - inset * 2} rx={ring ? 1.5 : 3} fill={p ? SHADES[shades.get(format(p.value))!] : 'var(--hover)'} />
                      {(ring || date === day) && (
                        <rect x={x + 2} y={y + 2} width={cell - 4} height={cell - 4} rx={2.5} fill="none" stroke={date === day ? 'var(--ink)' : 'var(--watch)'} strokeWidth={2} />
                      )}
                    </g>
                  );
                })}
              </svg>
            </div>
          </>
        )}
        {day && (
          <Tooltip x={LEFT + place(day).x + cell / 2 - (box.current?.scrollLeft ?? 0)} y={place(day).y + cell / 2} width={width}>
            <TooltipRow value={on ? format(on.value) : 'No reading'} label={fmtDate(day, { weekday: 'short', month: 'short', day: 'numeric', year: 'numeric' })} />
            {at && <div>{AGAINST_WORDS[at]}</div>}
          </Tooltip>
        )}
      </div>
    </>
  );
}
