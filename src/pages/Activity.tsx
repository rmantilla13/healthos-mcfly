// Body's Activity tab: a day's movement by the hour next to how this person's day usually goes, then steps, strain,
// active and resting energy, exercise and heart rate recovery over the range, and the workouts: minutes by kind, and
// each one with its details.
// Today's totals are still growing, so they're called "so far" and are never averaged or held against a usual.
import { type ReactNode, useState } from 'react';
import type { MetricKey } from '../../shared/metrics.ts';
import type { DayData, DayMetric, Point, Status, Trends, Workout } from '../../shared/types.ts';
import { type SportKind, distanceIn, num, sportKind } from '../../shared/workouts.ts';
import { BarChart, ChartPanel, Legend, TrendPanel } from '../charts/Charts.tsx';
import { DayChart } from '../charts/Day.tsx';
import { cumulative, drawThrough, extent, hourLabel, hourSpan } from '../charts/day.ts';
import { avg, finished, weekLabel, weekly } from '../charts/range.ts';
import type { IconName } from '../components/Icon.tsx';
import { MetricSheet, type Writing, writing } from '../components/MetricSheet.tsx';
import { WorkoutSheet } from '../components/body/WorkoutCard.tsx';
import { clock, compact, daysBetween, duration, fmt, fmtDate, fullDate, hoursMinutes, href, localDay, longDate, relativeDay, shiftDate, useApi, useUnits } from '../lib.ts';
import { signalOf, written } from '../signals.ts';
import { DayNav, Empty, Loading, PageTools, Panel, RangePicker, Row, Segmented, Unit, useRange } from '../ui/ui.tsx';
import '../styles/movement.css';

/** What's recorded by the hour. */
const HOURLY: { metric: DayMetric; name: string; as: Writing }[] = [
  { metric: 'steps', name: 'Steps', as: writing('steps', fmt, '') },
  { metric: 'active_energy', name: 'Active energy', as: writing('active_energy', fmt, 'kcal') },
  { metric: 'heart_rate', name: 'Heart rate', as: writing('heart_rate', fmt, 'bpm') },
];
const KINDS: Record<SportKind, { name: string; icon: IconName }> = {
  run: { name: 'Running', icon: 'steps' },
  walk: { name: 'Walking', icon: 'steps' },
  cycle: { name: 'Cycling', icon: 'activity' },
  swim: { name: 'Swimming', icon: 'activity' },
  strength: { name: 'Strength', icon: 'body' },
  mind: { name: 'Yoga and stretching', icon: 'spark' },
  other: { name: 'Other', icon: 'activity' },
};
/** The list of workouts shows this many until "Show all". */
const RECENT = 10;

const mondayOf = (day: string) => shiftDate(day, -((new Date(`${day}T00:00:00Z`).getUTCDay() + 6) % 7));

export function Activity({ tabs, status }: { tabs: ReactNode; status: Status }) {
  const [days, setDays] = useRange();
  const [date, setDate] = useState<string | null>(null);
  const [open, setOpen] = useState<{ metric: MetricKey; date?: string } | null>(null);
  const units = useUnits();
  const today = localDay();
  const from = shiftDate(today, 1 - days);
  // Whole weeks, so the first bar isn't cut short.
  const since = days > 7 ? mondayOf(from) : from;
  // With its year when that isn't this one: a year back, "since Dec 22" would read as two days ago.
  const sinceText = fmtDate(since);
  // Far enough back for the day picked by the hour too, which can be before the range.
  const reach = Math.max(days, daysBetween(date ?? today, today) + 1);
  const trends = useApi<Trends>(`/trends?metrics=steps,active_energy,resting_energy,exercise_min,strain,hr_recovery&days=${reach}&usual=1`);
  const day = useApi<DayData>(`/day?metrics=steps,active_energy,heart_rate${date ? `&date=${date}` : ''}`);
  const workouts = useApi<Workout[]>(`/workouts?days=${daysBetween(since, today) + 1}`);

  const tools = (
    <PageTools tabs={tabs}>
      <RangePicker days={days} setDays={setDays} />
    </PageTools>
  );
  const error = trends.error ?? day.error ?? workouts.error;
  if (!trends.data || !day.data || !workouts.data) return <>{tools}<Loading error={error} what="your activity" /></>;

  // What's loaded can go further back than the range: only the days asked for are drawn.
  const pointsOf = (metric: string) => (trends.data![metric] ?? []).filter((p) => p.date >= from);
  const steps = pointsOf('steps');
  const energy = pointsOf('active_energy');
  const resting = pointsOf('resting_energy');
  const exercise = pointsOf('exercise_min');
  const strain = pointsOf('strain');
  const recovery = pointsOf('hr_recovery');
  const recoveryAs = writing('hr_recovery', fmt, 'bpm');
  const strainAs: Writing = { ...writing('strain', fmt, ''), format: (v) => written(signalOf('strain')!, v, units) };
  // Today's list can hold one that hasn't happened yet.
  const done = workouts.data.filter((w) => w.date >= since && !(Date.parse(w.end) > Date.now()));
  const goal = status.settings.stepGoal;
  const common = { days, from, today, refreshing: trends.loading };
  const nothing = ![steps, energy, resting, exercise, strain, recovery, done].some((list) => list.length);

  return (
    <>
      {tools}
      {error && <Loading error={error} what="the latest" />}
      <Day d={day.data} totals={trends.data} date={date} setDate={setDate} goal={goal} refreshing={day.loading} onOpen={(metric) => setOpen({ metric, date: day.data!.date })} />
      {nothing && (
        <Panel>
          <Empty
            title="Nothing to show for these days"
            action={
              <a className="btn" href={href('integrations')}>
                Connect a device
              </a>
            }
          >
            Steps, energy and workouts from a phone, a watch or a strap show here. If yours are older, choose a longer range.
          </Empty>
        </Panel>
      )}
      {steps.length > 0 && <Daily {...common} title="Steps" points={steps} as={HOURLY[0].as} goal={goal} onOpen={() => setOpen({ metric: 'steps' })} />}
      <div className="pairs">
        {energy.length > 0 && <Daily {...common} title="Active energy" points={energy} as={HOURLY[1].as} onOpen={() => setOpen({ metric: 'active_energy' })} />}
        {resting.length > 0 && <Daily {...common} title="Resting energy" points={resting} as={writing('resting_energy', fmt, 'kcal')} />}
        {exercise.length > 0 && <Daily {...common} title="Exercise" points={exercise} as={{ ...writing('exercise_min', fmt, ''), format: duration }} />}
        {/* A year of days is a scribble as a line: past three months it's a bar a week, like the rest. */}
        {strain.length > 0 &&
          (days > 90 ? (
            <Daily {...common} title="Strain" points={strain} as={strainAs} onOpen={() => setOpen({ metric: 'strain' })} />
          ) : (
            <TrendPanel
              title="Strain"
              points={finished(strain, today)}
              format={strainAs.format}
              tickFormat={strainAs.ticks}
              from={from}
              to={today}
              onOpen={() => setOpen({ metric: 'strain' })}
              className={trends.loading ? 'is-refreshing' : ''}
            />
          ))}
        {recovery.length > 0 && (
          <TrendPanel
            title="Heart rate recovery"
            note="How far it drops in the minute after a workout"
            points={recovery}
            format={recoveryAs.format}
            tickFormat={recoveryAs.ticks}
            from={from}
            to={today}
            className={trends.loading ? 'is-refreshing' : ''}
          />
        )}
      </div>
      {done.length > 0 && <WorkoutTime list={done} since={since} sinceText={sinceText} today={today} byWeek={days > 7} refreshing={workouts.loading} />}
      {!nothing && <Workouts list={done} sinceText={sinceText} today={today} userId={status.user.id} refreshing={workouts.loading} />}
      {open && <MetricSheet {...open} range={open.date ? 'day' : undefined} onClose={() => setOpen(null)} />}
    </>
  );
}

/** One day by the hour. The title is what the day came to. */
function Day({ d, totals, date, setDate, goal, refreshing, onOpen }: { d: DayData; totals: Trends; date: string | null; setDate: (d: string | null) => void; goal: number; refreshing: boolean; onOpen: (m: MetricKey) => void }) {
  const [picked, setPicked] = useState<DayMetric>('steps');
  const kinds = HOURLY.filter((k) => d.metrics[k.metric]);
  const kind = kinds.find((k) => k.metric === picked) ?? kinds[0];
  if (!kind) return null;

  const has = (m: DayMetric) => (kinds.some((k) => k.metric === m) ? d.metrics[m] : undefined);
  const through = drawThrough(d.date, d.today, d.asOf);
  const isToday = d.date === d.today;
  const when = isToday ? 'so far today' : d.date === shiftDate(d.today, -1) ? 'yesterday' : `on ${fmtDate(d.date, { weekday: 'long', month: 'long', day: 'numeric' })}`;
  const soFar = (m: DayMetric) => (through === null ? undefined : cumulative(has(m)?.hours ?? [], through)[through]);
  /** Rounded, because the middle of a month of days isn't an exact number to reach. */
  const typical = (m: DayMetric, step: number) => {
    const about = Math.round(((through !== null && has(m)?.typical[through]) || 0) / step) * step;
    return about ? `about ${fmt(about)}${isToday ? ` by ${hourLabel(through! + 1)}` : ''}` : null;
  };

  const steps = has('steps')?.total?.value ?? soFar('steps');
  const energy = soFar('active_energy');
  const heart = through === null ? null : extent(has('heart_rate')?.min?.slice(0, through + 1), has('heart_rate')?.max?.slice(0, through + 1));
  const [stepsUsual, energyUsual] = [typical('steps', 100), typical('active_energy', 10)];
  const [exercise, strain] = ['exercise_min', 'strain'].map((m) => totals[m]?.find((p) => p.date === d.date)?.value);
  const stats = [
    energy && { name: 'Active energy', value: fmt(energy), unit: 'kcal', note: energyUsual && `Usually ${energyUsual}` },
    exercise !== undefined && { name: 'Exercise', value: duration(exercise), unit: '', note: null },
    strain !== undefined && { name: 'Strain', value: fmt(strain, 1), unit: 'of 21', note: null },
    heart && { name: 'Heart rate', value: `${fmt(heart[0])} to ${fmt(heart[1])}`, unit: 'bpm', note: 'Lowest to highest' },
  ].filter((s) => !!s);

  return (
    <Panel
      title={has('steps') ? `${steps ? `${fmt(steps)} steps` : 'No steps recorded'} ${when}` : `${kind.name} ${when}`}
      note={stepsUsual && `Usually ${stepsUsual}`}
      action={<DayNav date={date} setDate={setDate} today={d.today} />}
      className={refreshing ? 'is-refreshing' : ''}
    >
      <div className={stats.length ? 'day-hours' : ''}>
        <div className="stack">
          {kinds.length > 1 && (
            <div>
              <Segmented label="Shown by the hour" value={kind.metric} onChange={setPicked} options={kinds.map((k) => ({ value: k.metric, label: k.name }))} />
            </div>
          )}
          <Hours key={kind.metric} d={d} kind={kind} through={through} goal={goal} onOpen={() => onOpen(kind.metric)} />
        </div>
        {stats.length > 0 && (
          <dl className="stats">
            {stats.map((s) => (
              <div key={s.name}>
                <dt>{s.name}</dt>
                <dd className="stat">
                  {s.value}<Unit>{s.unit}</Unit>
                </dd>
                {s.note && <dd>{s.note}</dd>}
              </div>
            ))}
          </dl>
        )}
      </div>
    </Panel>
  );
}

/** The day's hours as a line over the typical day: added up for steps and energy, each hour's average for heart rate. */
function Hours({ d, kind: { metric, name, as }, through, goal, onOpen }: { d: DayData; kind: (typeof HOURLY)[number]; through: number | null; goal: number; onOpen: () => void }) {
  const series = d.metrics[metric]!;
  const running = metric !== 'heart_rate';
  const sum = cumulative(series.hours, through);
  const total = series.total;
  const cell = (v: number | null | undefined) => (v === null || v === undefined ? '' : as.format(v));
  const hours = through === null ? [] : Array.from({ length: through + 1 }, (_, h) => h);
  return (
    <ChartPanel
      className="bare"
      title={`${name} by the hour${running ? ', added up' : ''}`}
      // WHOOP has no hours: those are the phone's or the watch's own count, which can be lower than the day's.
      note={total?.source === 'whoop' && through !== null && total.value > (sum[through] ?? 0) && `The day's total is from WHOOP. The hours are from your iPhone or Apple Watch, and add up to ${as.format(sum[through] ?? 0)}.`}
      onOpen={onOpen}
      legend={
        <Legend
          items={[
            ...(running ? [] : [{ label: 'Lowest to highest in the hour', color: 'var(--usual)' }]),
            { label: 'Your usual day', color: 'var(--mark)', kind: 'dash' },
          ]}
        />
      }
      table={
        running
          ? { columns: ['Hour', 'This hour', 'So far', 'Usual by then'], rows: hours.map((h) => [hourSpan(h), as.format(series.hours[h] ?? 0), cell(sum[h]), cell(series.typical[h])]) }
          : { columns: ['Hour', 'Average', 'Lowest', 'Highest', 'Usual'], rows: hours.map((h) => [hourSpan(h), cell(series.hours[h]), cell(series.min?.[h]), cell(series.max?.[h]), cell(series.typical[h])]) }
      }
    >
      <DayChart
        kind={running ? 'running' : 'hourly'}
        series={series}
        through={through}
        format={as.format}
        tickFormat={as.ticks}
        height={240}
        goal={metric === 'steps' ? { value: goal, label: `Goal ${compact(goal)}` } : undefined}
        label={`${name} by the hour, ${longDate(d.date)}`}
      />
    </ChartPanel>
  );
}

/** An amount each day; past three months, each week's average day. */
function Daily({ title, points, days, from, today, as, goal, refreshing, onOpen }: { title: string; points: Point[]; days: number; from: string; today: string; as: Writing; goal?: number; refreshing: boolean; onOpen?: () => void }) {
  const byWeek = days > 90;
  const whole = finished(points, today);
  const mean = avg(whole);
  const bars = byWeek ? weekly(whole, days) : points;
  return (
    <ChartPanel
      title={title}
      note={mean !== null && `${as.format(mean)} a day on average${byWeek ? ', and each bar is a week' : ''}`}
      onOpen={onOpen}
      className={refreshing ? 'is-refreshing' : ''}
      legend={goal && <Legend items={[{ label: `Your goal, ${as.format(goal)}`, color: 'var(--mark)', kind: 'dash' }]} />}
      table={{
        columns: byWeek ? ['Week of', 'Average day'] : ['Day', title],
        rows: bars.map((p) => [byWeek ? fullDate(p.date) : longDate(p.date), `${as.format(p.value)}${p.date === today ? ' so far' : ''}`]),
      }}
    >
      <BarChart
        points={bars}
        from={byWeek ? mondayOf(from) : from}
        to={byWeek ? mondayOf(today) : today}
        stepDays={byWeek ? 7 : 1}
        periodLabel={byWeek ? weekLabel : undefined}
        partial={today}
        format={as.format}
        tickFormat={as.ticks}
        goal={goal}
        label={byWeek ? `${title}, each week's average day` : `${title} each day`}
      />
    </ChartPanel>
  );
}

/** The time in all, and under it what the time went into, the most first. */
function WorkoutTime({ list, since, sinceText, today, byWeek, refreshing }: { list: Workout[]; since: string; sinceText: string; today: string; byWeek: boolean; refreshing: boolean }) {
  const byDate = new Map<string, Partial<Record<SportKind, number>>>();
  // The list is newest first; a chart goes from the oldest.
  for (const w of [...list].reverse()) {
    const date = byWeek ? mondayOf(w.date) : w.date;
    const kind = sportKind(w.sport);
    const hours = byDate.get(date) ?? {};
    byDate.set(date, { ...hours, [kind]: (hours[kind] ?? 0) + (num(w.duration_min) ?? 0) / 60 });
  }
  const rows = [...byDate].map(([date, hours]) => ({ date, hours, value: Object.values(hours).reduce((a, b) => a + b, 0) }));
  const kinds = (Object.keys(KINDS) as SportKind[])
    .map((kind) => ({ kind, times: list.filter((w) => sportKind(w.sport) === kind).length, hours: rows.reduce((a, r) => a + (r.hours[kind] ?? 0), 0) }))
    .filter((k) => k.times)
    .sort((a, b) => b.hours - a.hours);
  const as = writing('sleep_hours', hoursMinutes, '');
  const each = byWeek ? 'week' : 'day';
  const label = (d: string) => (!byWeek ? longDate(d) : d === mondayOf(today) ? 'This week so far' : weekLabel(d));
  return (
    <ChartPanel
      title={`Workout time each ${each}`}
      note={`${as.format(rows.reduce((a, r) => a + r.value, 0))} since ${sinceText}`}
      className={refreshing ? 'is-refreshing' : ''}
      table={{
        columns: [byWeek ? 'Week' : 'Day', ...kinds.map((k) => KINDS[k.kind].name), 'All'],
        rows: rows.map((r) => [label(r.date), ...kinds.map((k) => (r.hours[k.kind] ? as.format(r.hours[k.kind]!) : '')), as.format(r.value)]),
      }}
    >
      <BarChart
        points={rows}
        from={since}
        to={byWeek ? mondayOf(today) : today}
        stepDays={byWeek ? 7 : 1}
        periodLabel={label}
        format={as.format}
        tickFormat={(v, step = 1) => (step < 1 ? `${fmt(v * 60)}m` : as.ticks(v, step))}
        label={`Workout time each ${each}`}
      />
      <dl className="stats">
        {kinds.map((k) => (
          <div key={k.kind}>
            <dt>{KINDS[k.kind].name}</dt>
            <dd className="stat">{as.format(k.hours)}</dd>
            <dd>{k.times === 1 ? 'Once' : `${k.times} times`}</dd>
          </div>
        ))}
      </dl>
    </ChartPanel>
  );
}

function Workouts({ list, sinceText, today, userId, refreshing }: { list: Workout[]; sinceText: string; today: string; userId: string; refreshing: boolean }) {
  const units = useUnits();
  const [all, setAll] = useState(false);
  const [open, setOpen] = useState<Workout | null>(null);
  return (
    <Panel title="Workouts" note={`${list.length || 'None'} since ${sinceText}`} className={refreshing ? 'is-refreshing' : ''}>
      {list.length ? (
        <div className="rows">
          {(all ? list : list.slice(0, RECENT)).map((w) => {
            const kind = sportKind(w.sport);
            const metres = num(w.distance_m);
            const dist = metres === null ? null : distanceIn(metres, units, kind);
            return (
              <Row
                key={w.id}
                icon={KINDS[kind].icon}
                title={w.sport}
                note={`${relativeDay(w.date, today)}, ${clock(w.start)}`}
                value={`${dist ? `${fmt(dist.value, dist.digits)} ${dist.unit} in ` : ''}${duration(num(w.duration_min) ?? 0)}`}
                onClick={() => setOpen(w)}
              />
            );
          })}
        </div>
      ) : (
        <p className="quiet">Workouts come from Apple Health and WHOOP.</p>
      )}
      {list.length > RECENT && (
        <button type="button" className="btn" aria-expanded={all} onClick={() => setAll(!all)}>
          {all ? 'Show fewer' : `Show all ${list.length}`}
        </button>
      )}
      {open && <WorkoutSheet w={open} userId={userId} onClose={() => setOpen(null)} />}
    </Panel>
  );
}
