// A month of the cycle: what was logged, and for this cycle which days are estimated to matter. Every day that's been
// opens to log it. It goes back as far as the entries that are loaded, so a day can't be saved over without being seen.
import { type CSSProperties, useMemo, useState } from 'react';
import type { CycleData } from '../../../shared/types.ts';
import { daysBetween, fmtDate, shiftDate, useUnits } from '../../lib.ts';
import { Arrow, Panel } from '../../ui/ui.tsx';
import { dayReader, describe } from './words.ts';

const WEEK = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
/** How deep a fertile day's colour is: deepest on the most fertile. */
const depth = (chance: number) => ({ '--deep': `${Math.round(12 + chance * 34)}%` }) as CSSProperties;

export function Calendar({ data, oldest, onOpen }: { data: CycleData; oldest: string; onOpen: (date: string) => void }) {
  const units = useUnits();
  const [month, setMonth] = useState(data.today.slice(0, 7));
  const logged = useMemo(() => new Map(data.days.map((d) => [d.date, d])), [data.days]);
  const read = useMemo(() => dayReader(data), [data]);

  const first = `${month}-01`;
  const next = `${shiftDate(first, 32).slice(0, 7)}-01`;
  const lead = (new Date(`${first}T00:00:00Z`).getUTCDay() + 6) % 7;
  const weeks = Math.ceil((lead + daysBetween(first, next)) / 7);

  return (
    <Panel
      title={fmtDate(first, { month: 'long', year: 'numeric' })}
      action={
        <div className="days">
          <Arrow to="left" label="The month before" off={first <= oldest} onClick={() => setMonth(shiftDate(first, -1).slice(0, 7))} />
          <Arrow to="right" label="The month after" off={first > shiftDate(data.today, 31)} onClick={() => setMonth(next.slice(0, 7))} />
        </div>
      }
    >
      <table className="month">
        <thead>
          <tr>
            {WEEK.map((w) => (
              <th key={w} scope="col" abbr={w}>
                {w.slice(0, 2)}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {Array.from({ length: weeks }, (_, w) => (
            <tr key={w}>
              {WEEK.map((_, d) => {
                const date = shiftDate(first, w * 7 + d - lead);
                if (date < first || date >= next) return <td key={date} />;
                const is = read(date);
                const day = logged.get(date);
                const entry = day && describe(day, units);
                return (
                  <td key={date}>
                    <button
                      type="button"
                      data-kind={is.kind === 'after' ? undefined : is.kind}
                      style={is.kind === 'fertile' ? depth(is.chance ?? 0) : undefined}
                      disabled={date > data.today || date < oldest}
                      aria-current={date === data.today ? 'date' : undefined}
                      aria-label={[fmtDate(date, { weekday: 'long', month: 'long', day: 'numeric' }), ...is.words, entry].filter(Boolean).join(', ')}
                      onClick={() => onOpen(date)}
                    >
                      {Number(date.slice(8))}
                      <span>
                        {is.ovulation && <i data-mark="ovulation" />}
                        {/* Bleeding is already the day's colour. */}
                        {day && Object.keys(day).some((k) => !['date', 'apple', 'manual', 'flow', 'periodStart'].includes(k)) && <i data-mark="entry" />}
                      </span>
                    </button>
                  </td>
                );
              })}
            </tr>
          ))}
        </tbody>
      </table>
      <ul className="legend month-key">
        <li>
          <i data-kind="period" /> Period
        </li>
        <li>
          <i data-kind="fertile" style={depth(0.6)} /> Fertile, deeper when more so
        </li>
        <li>
          <i data-kind="start" /> Next period may start
        </li>
        <li>
          <i data-mark="ovulation" /> Ovulation
        </li>
        <li>
          <i data-mark="entry" /> Something else logged
        </li>
      </ul>
    </Panel>
  );
}
