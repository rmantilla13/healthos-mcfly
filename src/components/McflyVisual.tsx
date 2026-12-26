// The charts and numbers McFly puts in an answer (show_visual in server/mcfly.ts). The server read every number from
// the person's own data; this only draws them, with the app's own charts and a table for each.
import type { McflyVisual as Visual } from '../../shared/types.ts';
import { BarChart, ChartPanel, Legend, StackedBars, type TickFormat, TrendChart } from '../charts/Charts.tsx';
import { stepDigits } from '../charts/core.tsx';
import { STAGES, weekLabel } from '../charts/range.ts';
import { compact, fmt, fmtDate, fullDate, hoursMinutes } from '../lib.ts';
import { Panel, Row } from '../ui/ui.tsx';

/** Units read to one decimal (temperatures, weights, distances, speeds, breathing), and units read whole. */
const ONE_DECIMAL = new Set(['°C', '°F', 'kg', 'lb', 'km', 'mi', 'mph', 'km/h', 'breaths/min', 'mL/kg/min']);
const WHOLE = new Set(['steps', 'kcal', 'bpm', 'min', 'mL', 'ms', 'mg', 'flights', 'hours', 'mmHg', 'mg/dL']);

/** How a unit's values read: hours as "7h 24m", a fever of 100.4 °F with its .4, anything else with a decimal if one of them has it. */
function writer(unit: string, values: (number | null)[]) {
  if (unit === 'h') return hoursMinutes;
  const digits = ONE_DECIMAL.has(unit) || (!WHOLE.has(unit) && values.some((v) => v !== null && !Number.isInteger(v))) ? 1 : 0;
  return (v: number) => `${fmt(v, digits)}${unit && unit !== '%' ? ' ' : ''}${unit}`;
}
const ticker =
  (unit: string): TickFormat =>
  (v, step) =>
    `${(step ?? 0) >= 1000 ? compact(v) : fmt(v, stepDigits(step))}${unit === 'h' ? 'h' : ''}`;

const between = (from: string, to: string) => (from === to ? fmtDate(from) : `${fmtDate(from)} to ${fmtDate(to)}`);
const count = (n: number, one: string) => `${n} ${one}${n === 1 ? '' : 's'}`;
const NOT_OVER = "Today isn't over, so it isn't counted.";

export function McflyVisual({ visual: v }: { visual: Visual }) {
  if (v.kind === 'trend' || v.kind === 'bars') {
    const write = writer(v.unit, v.points.map((p) => p.value));
    const weekly = v.resolution !== 'day';
    const today = v.partialToday && !weekly ? v.points.at(-1)?.date : undefined;
    const chart = { format: write, tickFormat: ticker(v.unit), height: 180, label: v.title, periodLabel: weekly ? weekLabel : undefined };
    return (
      <ChartPanel
        title={v.title}
        // The average is of the daily values, on weekly charts too.
        note={v.mean !== null && `${write(v.mean)} on average over ${count(v.days ?? v.points.length, 'day')}${weekly ? ', shown week by week' : ''}.${v.partialToday ? ` ${NOT_OVER}` : ''}`}
        legend={v.kind === 'bars' && v.goal && <Legend items={[{ label: `Your goal, ${write(v.goal)}`, color: 'var(--mark)', kind: 'dash' }]} />}
        table={{ columns: [weekly ? 'Week of' : 'Day', v.title], rows: v.points.map((p) => [fullDate(p.date), `${write(p.value)}${p.date === today ? ' so far' : ''}`]) }}
      >
        {v.kind === 'bars' ? (
          <BarChart {...chart} points={v.points} goal={v.goal ?? undefined} partial={today} stepDays={weekly ? 7 : 1} />
        ) : (
          // A line down to a day that isn't over would look like a drop.
          <TrendChart {...chart} points={v.points.length > 1 ? v.points.filter((p) => p.date !== today) : v.points} gapDays={weekly ? 10 : 3} />
        )}
      </ChartPanel>
    );
  }

  if (v.kind === 'compare') {
    const write = writer(v.unit, v.periods.map((p) => p.mean));
    const [a, b] = v.periods;
    const change = a.mean !== null && b.mean ? Math.round(((a.mean - b.mean) / Math.abs(b.mean)) * 100) : null;
    return (
      <Amounts
        title={v.title}
        note={change === null ? undefined : change === 0 ? 'About the same' : `${change > 0 ? 'Up' : 'Down'} ${Math.abs(change)}%`}
        items={v.periods.map((p) => ({
          name: p.label,
          note: `${p.days && p.from !== p.to ? `Average of ${count(p.days, 'day')}, ` : ''}${between(p.from, p.to)}${p.partialToday ? `. ${NOT_OVER}` : ''}`,
          value: p.mean === null ? 'No data' : write(p.mean),
          size: Math.abs(p.mean ?? 0),
        }))}
      />
    );
  }

  if (v.kind === 'stats') {
    return (
      <Panel title={v.title}>
        <dl className="stats">
          {v.items.map((it) => (
            <div key={it.label}>
              <dt>{it.label}</dt>
              <dd className="stat">{it.value === null ? '—' : writer(it.unit, [it.value])(it.value)}</dd>
              {/* The day it's from, or "average of 7 days" and which ones. */}
              <dd>
                {/^\d{4}-\d\d-\d\d$/.test(it.note)
                  ? fmtDate(it.note, { weekday: 'short', month: 'short', day: 'numeric' })
                  : `${it.note.slice(0, 1).toUpperCase()}${it.note.slice(1)}${it.from && it.to && it.value !== null ? `, ${between(it.from, it.to)}` : ''}`}
              </dd>
            </div>
          ))}
        </dl>
      </Panel>
    );
  }

  if (v.kind === 'stages') {
    return (
      <ChartPanel
        title={v.title}
        legend={<Legend items={STAGES} />}
        table={{ columns: ['Night', ...STAGES.map((s) => s.label)], rows: v.rows.map((r) => [fullDate(r.date), ...STAGES.map((s) => hoursMinutes(r.values[s.key] ?? 0))]) }}
      >
        <StackedBars rows={v.rows} series={STAGES} format={hoursMinutes} tickFormat={ticker('h')} height={190} label={v.title} />
      </ChartPanel>
    );
  }

  // Anything else is from a newer server: leave it out.
  if (v.kind !== 'sports') return null;
  return <Amounts title={v.title} items={v.items.map((it) => ({ name: it.sport, note: count(it.count, 'workout'), value: hoursMinutes(it.minutes / 60), size: it.minutes }))} />;
}

/** A few amounts under each other, each with a bar as long as its share of the largest. */
function Amounts({ title, note, items }: { title: string; note?: string; items: { name: string; note: string; value: string; size: number }[] }) {
  const most = Math.max(...items.map((it) => it.size));
  return (
    <Panel title={title} note={note}>
      <div className="rows">
        {items.map((it, i) => (
          <Row key={i} title={it.name} note={it.note} value={<strong className="nums">{it.value}</strong>}>
            {it.size > 0 && <progress value={it.size} max={most} aria-hidden="true" />}
          </Row>
        ))}
      </div>
    </Panel>
  );
}

/** The one line a visual leaves in the conversation McFly reads back next time. */
export const visualNote = (v: Visual) => `[Showed a chart: ${v.title}]`;
