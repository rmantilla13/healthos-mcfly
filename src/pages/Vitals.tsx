// Vitals: everything measured once a day on one time axis, so a night that shows up in several signals is seen at once;
// any two of them against each other; and the rest of what's recorded. Each opens its own chart (MetricSheet).
import { useCallback, useMemo, useRef, useState } from 'react';
import type { MetricKey } from '../../shared/metrics.ts';
import type { DayData, Point, Units } from '../../shared/types.ts';
import { NO_USUAL, against } from '../../shared/usual.ts';
import { ChartPanel, TrendChart, UsualLegend } from '../charts/Charts.tsx';
import { Compare } from '../charts/Compare.tsx';
import { pairs, sentence } from '../charts/compare.ts';
import { type Cursor, useCursor } from '../charts/core.tsx';
import { hourLabel, lastReading } from '../charts/day.ts';
import { finished } from '../charts/range.ts';
import { HiddenHere } from '../components/CardChoices.tsx';
import { Icon } from '../components/Icon.tsx';
import { MetricSheet, Value, type Writing, writing } from '../components/MetricSheet.tsx';
import { fmtDate, href, localDay, longDate, relativeDay, shiftDate, temp, useApi, useCardShown, useUnits } from '../lib.ts';
import { type Reading, SIGNALS, type Signal, TEMPERATURES, unitOf, useReadings, written } from '../signals.ts';
import { UsualChip } from '../ui/Usual.tsx';
import { Empty, Loading, PageTools, Panel, RangePicker, Row, Segmented, useRange } from '../ui/ui.tsx';
import '../styles/vitals.css';

/** Measured every day, and whole once measured. */
const LANES = SIGNALS.filter((s) => !s.total && !['vo2max', 'glucose', 'body_composition'].includes(s.id)).flatMap((s) => (s.id === 'temperature' ? TEMPERATURES : s));
const OTHERS = SIGNALS.filter((s) => !LANES.includes(s) && s.id !== 'temperature');
/** The card a reading has on Body: hidden there, it's hidden here. */
const CARD: Partial<Record<Signal['id'], string>> = { resting_hr: 'body.rhr', hrv: 'body.hrv', recovery: 'body.recovery', strain: 'body.strain', steps: 'body.steps', glucose: 'body.glucose', body_composition: 'body.composition' };

type Lane = { signal: Signal; points: Point[]; as: Writing; byDay: Map<string, Point> };

/** A reading ready to chart: in the units the person reads, so the axis has round numbers in those. */
function laneOf({ signal, metric, points }: Reading, units: Units, from: string): Lane {
  const own = (v: number) => (signal.id === 'temperature' ? temp(v, units).value : v);
  const shown = points
    .filter((p) => p.date >= from)
    .map((p) => (p.low === undefined || p.high === undefined ? { date: p.date, value: own(p.value) } : { date: p.date, value: own(p.value), low: own(p.low), high: own(p.high) }));
  return { signal, points: shown, as: writing(metric, (v) => signal.write(v, 'metric'), unitOf(signal, units)), byDay: new Map(shown.map((p) => [p.date, p])) };
}

export function Vitals(_: { params: URLSearchParams }) {
  const [days, setDays] = useRange();
  const [open, setOpen] = useState<MetricKey | null>(null);
  const units = useUnits();
  const shown = useCardShown();
  const today = localDay();
  const from = shiftDate(today, 1 - days);

  const daily = useReadings(LANES, { days, day: today, date: null, today });
  // A year of these whatever the range: the last fitness estimate or weigh-in can be months old.
  const rest = useReadings(OTHERS, { days: 365, day: today, date: null, today });
  const heart = useApi<DayData>('/day?metrics=heart_rate').data;

  const chosen = useCallback(({ signal }: Reading) => !CARD[signal.id] || shown(CARD[signal.id]!), [shown]);
  const lanes = useMemo(() => (daily.readings ?? []).filter(chosen).map((r) => laneOf(r, units, from)).filter((l) => l.points.length), [daily.readings, chosen, units, from]);
  const others = useMemo(() => (rest.readings ?? []).filter(chosen), [rest.readings, chosen]);
  // Whole days only, and not weight: it isn't something to hold against the rest.
  const totals = useMemo(
    () =>
      others
        .filter((r) => r.signal.total || r.signal.id === 'glucose')
        .map((r) => laneOf(r.signal.total ? { ...r, points: finished(r.points, today) } : r, units, from))
        .filter((l) => l.points.length),
    [others, units, from, today],
  );
  const heartHours = shown('body.heart') ? heart?.metrics.heart_rate?.hours : undefined;
  const heartAt = heartHours ? lastReading(heartHours, heart!.asOf) : null;

  return (
    <>
      <PageTools>
        <RangePicker days={days} setDays={setDays} />
      </PageTools>
      {daily.error && daily.readings && <Loading error={daily.error} what="all of this range" />}
      {!daily.readings ? (
        <Loading error={daily.error} what="your vitals" />
      ) : lanes.length ? (
        <DayByDay lanes={lanes} from={from} to={today} refreshing={daily.loading} onOpen={setOpen} />
      ) : (
        daily.readings.every(chosen) && (
          <Panel>
            <Empty
              title="No readings in this range"
              action={
                <a className="btn" href={href('integrations')}>
                  Connect a device
                </a>
              }
            >
              Sleep, heart and breathing readings from a watch or a strap show here, day by day. If yours are older, choose a longer range.
            </Empty>
          </Panel>
        )
      )}
      {lanes.length + totals.length > 1 && <Together signals={[...lanes, ...totals]} />}
      {rest.error && !rest.readings && daily.readings && <Loading error={rest.error} what="your other readings" />}
      {(heartHours || others.length > 0) && (
        <Panel title="Also recorded">
          <div className="rows">
            {heartHours && (
              <Row
                title="Heart rate"
                note={heartAt === null ? 'Nothing yet today' : `Around ${hourLabel(heartAt)} today`}
                value={heartAt === null ? undefined : `${Math.round(heartHours[heartAt]!)} bpm`}
                onClick={() => setOpen('heart_rate')}
              />
            )}
            {others.map((r) => (
              <Row
                key={r.signal.id}
                title={r.signal.name}
                note={r.soFar ? 'So far today' : relativeDay(r.latest.date, today)}
                value={written(r.signal, r.latest.value, units)}
                onClick={() => setOpen(r.signal.sheet!)}
              />
            ))}
          </div>
        </Panel>
      )}
      <HiddenHere ids={[...Object.values(CARD), 'body.heart']} />
      {open && <MetricSheet metric={open} onClose={() => setOpen(null)} />}
    </>
  );
}

/**
 * A lane for each signal, all over the same days. Pointing at a day in one marks it in all, and the words follow. The
 * lanes don't fit on a phone's screen together, so a day that's tapped stays marked when the finger lifts.
 */
function DayByDay({ lanes, from, to, refreshing, onOpen }: { lanes: Lane[]; from: string; to: string; refreshing: boolean; onOpen: (metric: MetricKey) => void }) {
  const cursor = useCursor();
  const touch = useRef(false);
  const held: Cursor = { date: cursor.date, set: (date) => (date || !touch.current) && cursor.set(date) };
  const table = useMemo(
    () => ({
      columns: ['Day', ...lanes.map((l) => l.signal.name)],
      rows: [...new Set(lanes.flatMap((l) => [...l.byDay.keys()]))].sort().map((date) => [longDate(date), ...lanes.map(({ byDay, as }) => (byDay.has(date) ? as.format(byDay.get(date)!.value) : ''))]),
    }),
    [lanes],
  );
  const usual = lanes.some((l) => l.points.some((p) => p.low !== undefined));
  return (
    <ChartPanel
      title="Day by day"
      legend={
        <div className="line small quiet">
          <p>Pick a day to see it in every chart</p>
          {usual ? <UsualLegend charts={lanes.map((l) => ({ points: l.points, format: l.as.format }))} /> : <p>{NO_USUAL}. That takes seven readings within 30 days.</p>}
        </div>
      }
      table={table}
      className={refreshing ? 'is-refreshing' : ''}
    >
      <div onPointerOverCapture={(e) => (touch.current = e.pointerType === 'touch')} onBlur={(e) => !e.currentTarget.contains(e.relatedTarget) && cursor.set(null)}>
        {lanes.map((lane, i) => (
          <LaneRow key={lane.signal.name} lane={lane} from={from} to={to} cursor={held} last={i === lanes.length - 1} onOpen={onOpen} />
        ))}
      </div>
    </ChartPanel>
  );
}

function LaneRow({ lane: { signal, points, as, byDay }, from, to, cursor, last, onOpen }: { lane: Lane; from: string; to: string; cursor: Cursor; last: boolean; onOpen: (metric: MetricKey) => void }) {
  const on = cursor.date ? byDay.get(cursor.date) : points.at(-1)!;
  const day = on?.date ?? cursor.date!;
  return (
    <div className="lane">
      <div className="lane-words">
        <h3>
          {signal.sheet ? (
            <button type="button" className="opens" onClick={() => onOpen(signal.sheet!)}>
              {signal.name}
              <Icon name="chevron-right" size={16} />
            </button>
          ) : (
            signal.name
          )}
        </h3>
        <p className="stat">{on ? <Value v={on.value} as={as} /> : <small>No reading</small>}</p>
        <p className="line small quiet">
          {day !== to && fmtDate(day)}
          {on && <UsualChip at={against(on, as.format)} normal={on.normal} />}
        </p>
      </div>
      {/* The last has the days along its bottom, and as much more height. */}
      <TrendChart points={points} from={from} to={to} cursor={cursor} format={as.format} tickFormat={as.ticks} label={`${signal.name}, day by day`} height={last ? 106 : 92} xLabels={last} />
    </div>
  );
}

/** Any two, a dot for each day, and in words whether they tend to move together. */
function Together({ signals }: { signals: Lane[] }) {
  const [first, setFirst] = useState('Sleep');
  const [second, setSecond] = useState('Heart rate variability');
  const [later, setLater] = useState(false);
  const a = signals.find((s) => s.signal.name === first) ?? signals.find((s) => s.signal.name !== second)!;
  const b = signals.find((s) => s.signal.name === second && s !== a) ?? signals.find((s) => s !== a)!;
  const days = useMemo(() => pairs(a.points, b.points, later), [a, b, later]);
  const pick = (label: string, mine: Lane, other: Lane, set: (name: string) => void, setOther: (name: string) => void) => (
    <select
      className="input"
      aria-label={label}
      value={mine.signal.name}
      onChange={(e) => {
        // Choosing the one that's already on the other side swaps them.
        if (e.target.value === other.signal.name) setOther(mine.signal.name);
        set(e.target.value);
      }}
    >
      {signals.map((s) => (
        <option key={s.signal.name}>{s.signal.name}</option>
      ))}
    </select>
  );
  const axis = ({ as, signal }: Lane) => ({ name: signal.name, unit: signal.id === 'sleep_hours' ? 'hours' : as.unit.trim(), format: as.format, tickFormat: as.ticks });
  return (
    <Panel title="Two readings together" className="together">
      <div className="line">
        <span className="line">Compare {pick('First reading', a, b, setFirst, setSecond)}</span>
        <span className="line">with {pick('Second reading', b, a, setSecond, setFirst)}</span>
        <Segmented
          label="Which day of the second reading"
          value={later ? 'later' : 'same'}
          onChange={(v) => setLater(v === 'later')}
          options={[
            { value: 'same', label: 'The same day' },
            { value: 'later', label: 'The day after' },
          ]}
        />
      </div>
      <ChartPanel
        className="bare"
        title={sentence(a.signal, b.signal, days, later)}
        table={{ columns: ['Day', a.signal.name, later ? `${b.signal.name}, the day after` : b.signal.name], rows: days.map((p) => [longDate(p.date), a.as.format(p.x), b.as.format(p.y)]) }}
      >
        <Compare pairs={days} x={axis(a)} y={axis(b)} later={later} />
      </ChartPanel>
      <p className="small quiet">Two things that move together don't show that one causes the other.</p>
    </Panel>
  );
}
