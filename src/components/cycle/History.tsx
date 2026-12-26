// The cycles before this one: how long they were, the temperature through them, and what tends to come when.
import { useState } from 'react';
import type { CycleData, CycleHistory, CycleInsights, Units } from '../../../shared/types.ts';
import { ChartPanel, Legend, M, YAxis } from '../../charts/Charts.tsx';
import { Tooltip, TooltipRow, niceTicks, smoothPath, stepDigits, useScrub, useWidth } from '../../charts/core.tsx';
import { daysBetween, fmt, fmtDate, shiftDate, temp, useUnits } from '../../lib.ts';
import { signalOf } from '../../signals.ts';
import { Arrow, Panel, Row } from '../../ui/ui.tsx';
import { COLOR, DEVIATION, PHASE, READINGS, SOURCE, SYMPTOM, dayReader, difference, estimateOf, legendOf, plural, signed, span, tempChange, temperature } from './words.ts';

// ---------- how long they were ----------

export function Lengths({ data }: { data: CycleData }) {
  const units = useUnits();
  const { stats } = data;
  // One whose period was logged long ago isn't a cycle this long: the ones since weren't logged.
  const recent = (data.history ?? []).filter((c) => c.end || data.noEstimate !== 'stale').slice(-6);
  const deviations = data.insights?.deviations ?? [];
  const longest = Math.max(...recent.map((c) => c.days));
  const days = (n: number) => (
    <>
      {n} <small>{n === 1 ? 'day' : 'days'}</small>
    </>
  );
  return (
    <Panel title={stats.cycleDays === null ? 'Your cycles' : `Your cycles usually last ${plural(stats.cycleDays, 'day')}`} note={`${plural(data.periods.length, 'period')} logged`}>
      <dl className="stats">
        {stats.shortest !== null && stats.longest !== null && stats.shortest !== stats.longest && (
          <div>
            <dt>Shortest to longest</dt>
            <dd className="stat">
              {stats.shortest} to {days(stats.longest)}
            </dd>
            {stats.regular != null && <dd>{stats.regular ? 'Regular' : 'Not regular'}</dd>}
          </div>
        )}
        {stats.periodDays !== null && (
          <div>
            <dt>Period</dt>
            <dd className="stat">{days(stats.periodDays)}</dd>
          </div>
        )}
        {stats.lutealDays != null && (
          <div>
            <dt>Ovulation to next period</dt>
            <dd className="stat">{days(stats.lutealDays)}</dd>
          </div>
        )}
      </dl>
      {recent.length > 0 && (
        <ChartPanel
          className="bare lengths-chart"
          title={recent.length > 1 ? `The last ${recent.length}, side by side` : recent[0].end ? 'The last one' : 'This cycle so far'}
          legend={
            <Legend
              items={[
                { label: 'Period', color: COLOR.period },
                { label: 'Other days', color: COLOR.other },
                ...(recent.some((c) => c.ovulation) ? [{ label: 'After ovulation', color: COLOR.after }] : []),
              ]}
            />
          }
          table={{
            columns: ['Started', 'Days', 'Period days', 'Ovulation', 'Temperature'],
            rows: recent.map((c) => [
              fmtDate(c.start),
              c.end ? c.days : `${c.days} so far`,
              c.periodDays ?? '–',
              c.ovulation ? `Day ${c.follicularDays}${c.ovulation.basis === 'lh_test' ? ' (LH test)' : ''}` : 'Not found',
              c.temperature?.rise == null ? 'No rise found' : tempChange(c.temperature.rise, units),
            ]),
          }}
        >
          <ol className="lengths">
            {recent.map((c) => {
              const period = Math.min(c.periodDays ?? 0, c.days);
              const after = c.follicularDays === null ? 0 : c.days - Math.max(c.follicularDays, period);
              return (
                <li key={c.start}>
                  <span className="small quiet nums">{fmtDate(c.start)}</span>
                  <span className="share" style={{ width: `${(c.days / longest) * 100}%` }} aria-hidden="true">
                    {period > 0 && <i style={{ flex: period, background: COLOR.period }} />}
                    <i style={{ flex: c.days - period - after, background: COLOR.other }} />
                    {after > 0 && <i style={{ flex: after, background: COLOR.after }} />}
                  </span>
                  <span className="small nums">
                    {plural(c.days, 'day')}
                    {!c.end && ' so far'}
                  </span>
                </li>
              );
            })}
          </ol>
        </ChartPanel>
      )}
      {deviations.length > 0 && (
        <div className="inset stack-tight">
          {deviations.map((d) => (
            <p key={d.kind}>{DEVIATION[d.kind](d)}</p>
          ))}
          <p className="small quiet">That’s outside the ranges doctors usually see (FIGO). It’s often nothing, but worth mentioning to one if it goes on.</p>
        </div>
      )}
    </Panel>
  );
}

// ---------- temperature ----------

export function Temperature({ data }: { data: CycleData }) {
  const history = data.history ?? [];
  // Kept by its first day, so logging a new period moves on to that cycle unless another was chosen.
  const [start, setStart] = useState<string | null>(null);
  const units = useUnits();
  const chosen = history.findIndex((c) => c.start === start);
  const index = chosen < 0 ? history.length - 1 : chosen;
  const cycle = history[index];
  const temps = data.temperatures ?? [];
  const inCycle = temps.filter((t) => t.date >= cycle.start && t.date <= (cycle.end ?? data.today));
  const source = cycle.temperature?.source;
  const others = [...new Set(inCycle.map((t) => t.source))].filter((s) => s !== source);
  const name = cycle.end ? span(cycle.start, cycle.end) : 'This cycle';
  const { rise } = cycle.temperature ?? {};
  const around = cycle.ovulation && fmtDate(cycle.ovulation.date);
  const found = {
    confirmed: `It rose${rise ? ` about ${fmt(difference(rise, units), 2)}${temp(0, units).unit}` : ''} after ovulation, around ${around}`,
    lh_test: `No lasting rise. A positive LH test puts ovulation around ${around}`,
    waiting: 'No lasting rise yet',
    not_found: 'No lasting rise',
    no_data: 'Too few readings to look for a rise',
  }[cycle.status];

  return (
    <Panel
      title="Temperature through your cycle"
      note="It rises a little after ovulation and stays up until the next period."
      action={
        temps.length > 0 &&
        history.length > 1 && (
          <div className="days">
            <Arrow to="left" label="The cycle before" off={index <= 0} onClick={() => setStart(history[index - 1].start)} />
            <span className="nowrap" aria-live="polite">
              {name}
            </span>
            <Arrow to="right" label="The cycle after" off={index >= history.length - 1} onClick={() => setStart(history[index + 1].start)} />
          </div>
        )
      }
    >
      {source && inCycle.some((t) => t.source === source) ? (
        <TemperatureChart data={data} index={index} name={name} title={found} />
      ) : (
        <p className="quiet">No temperatures in this cycle. Wear an Apple Watch (Series 8 or later) or a WHOOP to sleep and each night’s shows here, or log a thermometer reading when you wake.</p>
      )}
      {source && (
        <p className="hint">
          In {temp(0, units).unit} above or below your own usual level, from your {READINGS[source]}.
          {others.length > 0 && ` Also recorded: ${others.map((s) => SOURCE[s]).join(' and ')}. Each cycle uses the device that covered it best, because devices read at different levels.`}
        </p>
      )}
    </Panel>
  );
}

const HEIGHT = 280;
/** Under the plot: the phases, then the numbers of the days. */
const PLOT = HEIGHT - 42;

function TemperatureChart({ data, index, name, title }: { data: CycleData; index: number; name: string; title: string }) {
  const units = useUnits();
  const [ref, width] = useWidth<HTMLDivElement>();
  const history = data.history!;
  const cycle = history[index];
  const { source, coverline } = cycle.temperature!;
  const read = dayReader(data);
  const readings = (c: CycleHistory) =>
    data.temperatures!.filter((t) => t.source === source && t.date >= c.start && t.date <= (c.end ?? data.today)).map((t) => ({ ...t, day: daysBetween(c.start, t.date) + 1, change: difference(t.deviation, units) }));
  const points = readings(cycle);
  // Only cycles from the same device can lie over each other.
  const earlier = history.slice(Math.max(0, index - 5), index).filter((c) => c.temperature?.source === source).map(readings).map((r) => r.filter((t) => !t.excluded));
  const next = cycle.end ? null : estimateOf(data)?.nextPeriod.date;
  const span = Math.max(14, next ? daysBetween(cycle.start, next) : cycle.days, points.at(-1)!.day);
  const length = Math.max(span, ...earlier.map((r) => r.at(-1)?.day ?? 0));
  const cover = coverline === null ? null : difference(coverline, units);
  const all = [...points, ...earlier.flat()].map((t) => t.change);
  // Room for a rise even before there's one, so a few early readings don't look like big swings.
  const ticks = niceTicks(Math.min(...all, difference(-0.2, units)), Math.max(...all, cover ?? 0, difference(0.4, units)), 4);
  const step = (width - M.left - M.right) / length;
  const xOf = (day: number) => M.left + (day - 0.5) * step;
  const weeks = Math.ceil(length / 7 / Math.max(3, Math.floor(width / 60)));
  const yOf = (v: number) => M.top + ((ticks.at(-1)! - v) / (ticks.at(-1)! - ticks[0])) * (PLOT - M.top);
  const path = (r: typeof points) => smoothPath(r.map((t) => [xOf(t.day), yOf(t.change)]));
  const { index: over, handlers } = useScrub(points.length, (i) => xOf(points[i].day));
  const at = over === null ? null : points[over];
  const phases = Array.from({ length: span }, (_, i) => ({ ...read(shiftDate(cycle.start, i)), i })).filter((p) => p.kind !== 'start');
  const tests = data.days.filter((d) => d.ovulationTest === 'lh_surge' && d.date >= cycle.start && d.date <= (cycle.end ?? data.today)).map((d) => ({ date: d.date, day: daysBetween(cycle.start, d.date) + 1 }));
  const ovulation = cycle.ovulation && daysBetween(cycle.start, cycle.ovulation.date) + 1;
  const noted = (t: (typeof points)[number]) =>
    [t.excluded && (t.excluded === 'disturbed' ? 'Left out: marked as possibly off' : 'Left out: far from the ones around it'), tests.some((x) => x.day === t.day) && 'Positive LH test', ...read(t.date).words].filter((w) => typeof w === 'string');

  return (
    <ChartPanel
      className="bare"
      title={title}
      legend={
        <Legend
          items={[
            { label: name, color: 'var(--ink)', kind: 'line' },
            ...(earlier.length ? [{ label: earlier.length > 1 ? `The ${earlier.length} cycles before` : 'The cycle before', color: 'var(--mark)', kind: 'line' as const }] : []),
            ...(cover === null ? [] : [{ label: 'Cover line, which a rise has to pass', color: 'var(--mark)', kind: 'dash' as const }]),
            ...legendOf(phases),
          ]}
        />
      }
      table={{
        columns: ['Date', 'Day', 'Temperature', 'Against your usual', 'Noted'],
        rows: points.map((t) => [fmtDate(t.date), t.day, temperature(t.value, units), tempChange(t.deviation, units), noted(t).join(', ')]),
      }}
    >
      <div className="chart" ref={ref} style={{ height: HEIGHT }}>
        {width > 0 && (
          <svg width={width} height={HEIGHT} role="img" aria-label={`Temperature by day of the cycle, ${name}. ${title}.`} {...handlers}>
            <rect width={width} height={HEIGHT} fill="none" pointerEvents="all" />
            <YAxis ticks={ticks} yOf={yOf} width={width} format={(v, s) => signed(v, stepDigits(s))} />
            {phases.map(({ kind, i }) => kind && <rect key={i} x={xOf(i + 1) - step / 2 + 1} y={PLOT + 8} width={Math.max(2, step - 2)} height={6} rx={2} fill={COLOR[kind]} opacity={shiftDate(cycle.start, i) > data.today ? 0.6 : 1} />)}
            {Array.from({ length }, (_, i) => i + 1)
              .filter((d) => d === 1 || d % (7 * weeks) === 0)
              .map((d) => (
                <text key={d} x={xOf(d)} y={HEIGHT - 6} textAnchor="middle" className="axis">
                  {d === 1 ? 'Day 1' : d}
                </text>
              ))}
            {earlier.map((r, i) => (
              <path key={i} d={path(r)} fill="none" stroke="var(--mark)" strokeWidth={1.25} opacity={0.5} />
            ))}
            {cover !== null && <line x1={M.left} x2={width - M.right} y1={yOf(cover)} y2={yOf(cover)} className="typical" />}
            {ovulation && (
              <>
                <line x1={xOf(ovulation)} x2={xOf(ovulation)} y1={M.top + 16} y2={PLOT + 14} className="cross" />
                <text x={xOf(ovulation)} y={M.top + 10} textAnchor="middle" className="axis halo">
                  Ovulation
                </text>
              </>
            )}
            {tests.map((t) => (
              <text key={t.date} x={xOf(t.day)} y={PLOT - 6} textAnchor="middle" className="axis halo">
                LH
              </text>
            ))}
            <path d={path(points.filter((t) => !t.excluded))} pathLength={1} className="data-line draw" style={{ stroke: 'var(--ink)' }} />
            {points.map((t) => (
              <circle key={t.date} cx={xOf(t.day)} cy={yOf(t.change)} r={t === at ? 5 : 3} fill={t.excluded ? 'var(--surface)' : 'var(--ink)'} stroke={t.excluded ? 'var(--mark)' : 'var(--surface)'} strokeWidth={1.5} />
            ))}
          </svg>
        )}
        {at && (
          <Tooltip x={xOf(at.day)} y={yOf(at.change)} width={width}>
            <strong>
              Day {at.day}, {fmtDate(at.date)}
            </strong>
            <TooltipRow value={temperature(at.value, units)} label={`${tempChange(at.deviation, units)} from your usual`} />
            {noted(at).map((w) => (
              <div key={w}>{w}</div>
            ))}
          </Tooltip>
        )}
      </div>
      {(tests.length > 0 || points.some((t) => t.excluded)) && (
        <p className="hint">
          {tests.length > 0 && 'LH marks a positive LH test. '}
          {points.some((t) => t.excluded) && 'A hollow dot is a reading left out of the search for a rise.'}
        </p>
      )}
    </ChartPanel>
  );
}

// ---------- patterns ----------

type Body = CycleInsights['body'][number];
const BODY = { resting_hr: { name: signalOf('resting_hr')?.name ?? 'Resting heart rate', digits: 1 }, hrv: { name: signalOf('hrv')?.name ?? 'Heart rate variability', digits: 0 }, temperature: { name: 'Temperature', digits: 2 } };

function bodyRow(b: Body, units: Units) {
  const { name, digits } = BODY[b.metric];
  const value = (v: number) => (b.metric === 'temperature' ? tempChange(v, units) : `${fmt(v, digits)} ${b.unit}`);
  const change = b.luteal - b.follicular;
  const size = b.metric === 'temperature' ? tempChange(Math.abs(change), units).slice(1) : `${fmt(Math.abs(change), digits)} ${b.unit}`;
  return (
    <Row
      key={b.metric}
      title={`${name} is ${Number(fmt(Math.abs(change), digits)) === 0 ? 'about the same' : `${size} ${change > 0 ? 'higher' : 'lower'}`} after ovulation`}
      note={`${value(b.follicular)} before it, ${value(b.luteal)} after, over ${plural(b.cycles, 'cycle')}`}
    />
  );
}

export function Patterns({ insights }: { insights?: CycleInsights }) {
  const units = useUnits();
  const { body = [], symptoms = [] } = insights ?? {};
  return (
    <Panel title="Patterns" note="From your own cycles">
      {!body.length && !symptoms.length ? (
        <p className="quiet">
          These show after a few cycles: how your resting heart rate, heart rate variability and temperature change after ovulation, once a temperature rise or an LH test finds it, and when the symptoms you log tend to come.
        </p>
      ) : (
        <div className="rows">
          {body.map((b) => bodyRow(b, units))}
          {symptoms.slice(0, 6).map((s) => (
            <Row key={s.symptom} title={`${SYMPTOM[s.symptom]} ${s.phase ? `mostly ${PHASE[s.phase].when}` : 'at different points'}`} note={`Logged in ${plural(s.cycles, 'cycle')}`} />
          ))}
        </div>
      )}
    </Panel>
  );
}
