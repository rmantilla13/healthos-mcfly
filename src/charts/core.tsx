// What every chart shares: measuring itself, pointing at a value (mouse, touch or arrow keys), ticks and paths.
import { type KeyboardEvent, type PointerEvent, type ReactNode, useCallback, useRef, useState } from 'react';

/**
 * Width of a container, kept current with a ResizeObserver. A callback ref, so it also
 * picks up an element that only mounts later (e.g. once data has arrived).
 */
export function useWidth<T extends HTMLElement>() {
  const [width, setWidth] = useState(0);
  const observer = useRef<ResizeObserver | null>(null);
  const ref = useCallback((el: T | null) => {
    observer.current?.disconnect();
    observer.current = null;
    if (!el) return;
    setWidth(el.getBoundingClientRect().width);
    observer.current = new ResizeObserver(([entry]) => setWidth(entry.contentRect.width));
    observer.current.observe(el);
  }, []);
  return [ref, width] as const;
}

/** The day pointed at, shared by charts of the same days so pointing at one marks them all (useCursor). */
export type Cursor = { date: string | null; set: (date: string | null) => void };
export function useCursor(): Cursor {
  const [date, set] = useState<string | null>(null);
  return { date, set };
}

/**
 * Pointing at one of n items. The pointer snaps to the nearest one, so readers aim at a day rather than a 2px line;
 * arrow keys do the same. With a `cursor`, which day is pointed at is shared with other charts.
 */
export function useScrub(n: number, xOf: (i: number) => number, dates?: string[], cursor?: Cursor) {
  const [own, setOwn] = useState<number | null>(null);
  // Which chart is being pointed at, of those that share the day: only that one shows a tooltip.
  const [here, setHere] = useState(false);
  const shared = cursor?.date && dates ? dates.indexOf(cursor.date) : -1;
  const index = cursor ? (shared < 0 ? null : shared) : own !== null && own < n ? own : null;
  const go = (i: number | null) => {
    setHere(i !== null);
    if (cursor && dates) cursor.set(i === null ? null : dates[i]);
    else setOwn(i);
  };

  const onPointerMove = (e: PointerEvent<SVGElement>) => {
    if (!n) return;
    const x = e.clientX - e.currentTarget.getBoundingClientRect().left;
    let best = 0;
    for (let i = 1; i < n; i++) if (Math.abs(xOf(i) - x) < Math.abs(xOf(best) - x)) best = i;
    if (best !== index) go(best);
  };
  const onKeyDown = (e: KeyboardEvent) => {
    if (!n) return;
    const at = index ?? n - 1;
    const to = { ArrowLeft: Math.max(0, at - 1), ArrowRight: Math.min(n - 1, at + 1), Home: 0, End: n - 1 }[e.key];
    if (to !== undefined) {
      e.preventDefault();
      go(to);
    } else if (e.key === 'Escape' && index !== null) {
      // Only the reading goes: a dialog around the chart stays open until Escape is pressed again.
      e.preventDefault();
      go(null);
    }
  };
  return {
    index,
    here,
    handlers: { onPointerMove, onPointerDown: onPointerMove, onPointerLeave: () => go(null), onFocus: () => n && index === null && go(n - 1), onBlur: () => go(null), onKeyDown, tabIndex: 0 },
  };
}

/** Decimals a tick step needs, so 0.5 steps read 96.5, 97.0, 97.5 rather than 97, 97, 98 (0.25 steps need two). */
export const stepDigits = (step: number | undefined) => (step ? (String(Number(step.toFixed(10))).split('.')[1]?.length ?? 0) : 0);

/** Clean axis ticks: 1, 2, 2.5 or 5 times a power of ten. */
export function niceTicks(min: number, max: number, count = 4): number[] {
  if (!Number.isFinite(min) || !Number.isFinite(max)) return [];
  if (min === max) {
    min -= 1;
    max += 1;
  }
  const raw = (max - min) / count;
  const pow = 10 ** Math.floor(Math.log10(raw));
  const step = [1, 2, 2.5, 5, 10].map((m) => m * pow).find((s) => s >= raw) ?? raw;
  const ticks: number[] = [];
  for (let t = Math.floor(min / step) * step; t <= max + step * 0.001; t += step) ticks.push(Number(t.toFixed(10)));
  if (ticks.at(-1)! < max) ticks.push(Number((ticks.at(-1)! + step).toFixed(10)));
  return ticks;
}

/** What's pointed at, beside it, on whichever side has more room. Its words wrap rather than run off that side. */
export function Tooltip({ x, y, width, children }: { x: number; y: number; width: number; children: ReactNode }) {
  const left = x > width / 2;
  return (
    <div className="tip" style={{ left: x, top: y, maxWidth: (left ? x : width - x) - 12, transform: `translate(${left ? 'calc(-100% - 12px)' : '12px'}, -50%)` }} role="status">
      {children}
    </div>
  );
}

/** One line of a tooltip: the value, what it is, and its series' colour when there's more than one. */
export const TooltipRow = ({ color, value, label }: { color?: string; value: ReactNode; label?: ReactNode }) => (
  <div className="tip-row">
    {color && <i style={{ background: color }} />}
    <strong>{value}</strong>
    {label && <span className="quiet">{label}</span>}
  </div>
);

/** Smooth path through points (monotone cubic), so trend lines never overshoot their data. */
export function smoothPath(pts: [number, number][]): string {
  const n = pts.length;
  if (n === 0) return '';
  if (n === 1) return `M${pts[0][0]},${pts[0][1]}`;
  const dx: number[] = [];
  const slope: number[] = [];
  for (let i = 0; i < n - 1; i++) {
    dx.push(pts[i + 1][0] - pts[i][0]);
    slope.push((pts[i + 1][1] - pts[i][1]) / (dx[i] || 1));
  }
  const tangent: number[] = [slope[0]];
  for (let i = 1; i < n - 1; i++) tangent.push(slope[i - 1] * slope[i] <= 0 ? 0 : (slope[i - 1] + slope[i]) / 2);
  tangent.push(slope[n - 2]);
  for (let i = 0; i < n - 1; i++) {
    if (slope[i] === 0) {
      tangent[i] = tangent[i + 1] = 0;
      continue;
    }
    const a = tangent[i] / slope[i];
    const b = tangent[i + 1] / slope[i];
    const h = a * a + b * b;
    if (h > 9) {
      const t = 3 / Math.sqrt(h);
      tangent[i] = t * a * slope[i];
      tangent[i + 1] = t * b * slope[i];
    }
  }
  let d = `M${pts[0][0]},${pts[0][1]}`;
  for (let i = 0; i < n - 1; i++) {
    const [x0, y0] = pts[i];
    const [x1, y1] = pts[i + 1];
    const h = dx[i] / 3;
    d += ` C${x0 + h},${y0 + tangent[i] * h} ${x1 - h},${y1 - tangent[i + 1] * h} ${x1},${y1}`;
  }
  return d;
}

/** The area between two edges (a usual range, a low to high band). */
export const areaPath = (top: [number, number][], bottom: [number, number][]) => (top.length > 1 ? `${smoothPath(top)} L${smoothPath([...bottom].reverse()).slice(1)} Z` : '');

/** Bar path with a 4px rounded data end and a square foot on the baseline. */
export function barPath(x: number, y: number, w: number, h: number, r = 4): string {
  if (h <= 0) return '';
  const rr = Math.min(r, w / 2, h);
  return `M${x},${y + h} V${y + rr} Q${x},${y} ${x + rr},${y} H${x + w - rr} Q${x + w},${y} ${x + w},${y + rr} V${y + h} Z`;
}
