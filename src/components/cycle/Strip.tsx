// This cycle as one strip of days, up to the last one the next period is likely to start on. A day's colour says what it
// is; its height is how fertile it is, on the days that have an estimate. Days still to come are lighter.
import type { CycleData, CycleEstimate } from '../../../shared/types.ts';
import { ChartPanel, Legend } from '../../charts/Charts.tsx';
import { Tooltip, barPath, useScrub, useWidth } from '../../charts/core.tsx';
import { daysBetween, fmtDate, shiftDate } from '../../lib.ts';
import { COLOR, dayReader, legendOf } from './words.ts';

const HEIGHT = 136;
/** What the days stand on, and how tall a day without an estimate is. */
const FLOOR = 92;
const LOW = 14;
const TALL = 46;

export function Strip({ data, estimate }: { data: CycleData & { current: { start: string; day: number } }; estimate: CycleEstimate }) {
  const [ref, width] = useWidth<HTMLDivElement>();
  const read = dayReader(data);
  const n = Math.max(daysBetween(data.current.start, estimate.nextPeriod.latest) + 1, data.current.day);
  const days = Array.from({ length: n }, (_, i) => shiftDate(data.current.start, i)).map((date) => ({ date, ...read(date) }));
  const step = width / n;
  const xOf = (i: number) => (i + 0.5) * step;
  const top = (i: number) => FLOOR - LOW - (days[i].chance ?? 0) * TALL;
  const bar = Math.max(3, step - Math.min(4, step / 4));
  const { index, handlers } = useScrub(n, xOf);
  const at = index === null ? null : days[index];
  // Kept inside the picture at either end.
  const anchor = (x: number) => (x < 32 ? 'start' : x > width - 32 ? 'end' : 'middle');
  const today = data.current.day - 1;
  const ovulation = days.findIndex((d) => d.ovulation);
  // A date for each week since it started, or for every second one when they wouldn't fit.
  const weeks = 7 * Math.max(1, Math.ceil(46 / (7 * step)));

  return (
    <ChartPanel
      className="bare"
      title="This cycle, day by day"
      legend={<Legend items={legendOf(days, { fertile: 'Fertile, taller when more so' })} />}
      table={{ columns: ['Date', 'Day', 'What it is'], rows: days.map((d) => [<span className="nowrap">{fmtDate(d.date, { weekday: 'short', month: 'short', day: 'numeric' })}</span>, d.day, d.words.join(', ') || 'Nothing noted']) }}
    >
      <div className="chart" ref={ref} style={{ height: HEIGHT }}>
        {width > 0 && (
          <svg width={width} height={HEIGHT} role="img" aria-label={`This cycle, day by day. Today is day ${data.current.day}.`} {...handlers}>
            <rect width={width} height={HEIGHT} fill="none" pointerEvents="all" />
            {days.map((d, i) => {
              const shape = barPath(xOf(i) - bar / 2, top(i), bar, FLOOR - top(i));
              return d.kind === 'start' ? (
                <path key={d.date} d={shape} fill="none" stroke={COLOR.start} strokeDasharray="3 2" />
              ) : (
                <path key={d.date} d={shape} fill={COLOR[d.kind ?? 'other']} opacity={i > today ? 0.6 : 1} className="bar-grow" />
              );
            })}
            {ovulation >= 0 && (
              // Above the tallest day there can be, so it never sits on the one beside it.
              <g>
                <line x1={xOf(ovulation)} x2={xOf(ovulation)} y1={20} y2={top(ovulation) - 2} className="cross" />
                <path d={`M${xOf(ovulation)},16l4,4l-4,4l-4,-4z`} fill={COLOR.after} />
                <text x={xOf(ovulation)} y={11} textAnchor={anchor(xOf(ovulation))} className="axis">
                  Ovulation
                </text>
              </g>
            )}
            <path d={`M${xOf(today)},${FLOOR + 3}l4,6h-8z`} fill="var(--ink)" />
            <text x={xOf(today)} y={FLOOR + 21} textAnchor={anchor(xOf(today))} className="axis">
              Today
            </text>
            {days.map(
              (d, i) =>
                i % weeks === 0 && (
                  <text key={d.date} x={xOf(i)} y={HEIGHT - 2} textAnchor={anchor(xOf(i))} className="axis">
                    {fmtDate(d.date)}
                  </text>
                ),
            )}
            {index !== null && <rect x={xOf(index) - bar / 2 - 1} y={top(index) - 1} width={bar + 2} height={FLOOR - top(index) + 2} rx={5} fill="none" stroke="var(--ink)" strokeWidth={2} />}
          </svg>
        )}
        {at && (
          <Tooltip x={xOf(index!)} y={top(index!)} width={width}>
            <strong>
              Day {at.day}, {fmtDate(at.date, { weekday: 'short', month: 'short', day: 'numeric' })}
            </strong>
            {at.words.map((w) => (
              <div key={w}>{w}</div>
            ))}
          </Tooltip>
        )}
      </div>
    </ChartPanel>
  );
}
