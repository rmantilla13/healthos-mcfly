// Sleep: one night, and nights over time. A night counts on the day you wake up, and everything on the first tab is about
// the night the bar names. Its figures are all from the one device that the server picked for it.
import { useMemo, useState } from 'react';
import { CARDS } from '../../shared/cards.ts';
import { type MetricKey } from '../../shared/metrics.ts';
import type { DayData, Patterns, Point, SleepNight, SleepNightDetail, SleepSegment, SleepTiming, Status, Summary, Trends } from '../../shared/types.ts';
import { AGAINST_WORDS, type Against, against } from '../../shared/usual.ts';
import { BarChart, ChartPanel, Legend, Spark, StackedBars, TrendPanel } from '../charts/Charts.tsx';
import { BedToWake, NightPanel, type Span, eveningClock, hasStages } from '../charts/Night.tsx';
import { stepDigits, useCursor } from '../charts/core.tsx';
import { STAGES, avg, weekLabel, weekly } from '../charts/range.ts';
import { HiddenHere } from '../components/CardChoices.tsx';
import { Icon } from '../components/Icon.tsx';
import { MetricSheet } from '../components/MetricSheet.tsx';
import { isOverTime } from '../components/shell/nav.ts';
import { clock, daysBetween, duration, fmt, fmtDate, hoursMinutes, href, localDay, shiftDate, useApi, useCardShown, useCardsKnown } from '../lib.ts';
import { UsualChip, UsualStrip } from '../ui/Usual.tsx';
import { Empty, Loading, PageTools, Panel, RangePicker, Row, Tabs, useRange } from '../ui/ui.tsx';

type Open = (metric: MetricKey) => void;
const percent = (v: number) => `${fmt(v)}%`;

export function Sleep({ params, date, setDate }: { params: URLSearchParams; date: string | null; setDate: (d: string | null) => void }) {
  const over = isOverTime(params);
  const [days, setDays] = useRange();
  const [open, setOpen] = useState<MetricKey | null>(null);
  const tabs = [
    { id: 'night', label: date ? `Night to ${fmtDate(date)}` : 'Last night' },
    { id: 'trends', label: 'Over time' },
  ];
  return (
    <>
      <PageTools tabs={<Tabs label="Sleep" tabs={tabs} current={over ? 'trends' : 'night'} hrefOf={(id) => (id === 'night' ? '#/sleep' : '#/sleep?tab=trends')} />}>
        {over && <RangePicker days={days} setDays={setDays} />}
      </PageTools>
      {over ? <OverTime days={days} onOpen={setOpen} /> : <OneNight date={date} setDate={setDate} onOpen={setOpen} />}
      {open && <MetricSheet metric={open} date={over ? null : date} onClose={() => setOpen(null)} />}
    </>
  );
}

// ---------- one night ----------

const SOURCE = { apple: 'Apple Health', whoop: 'WHOOP', noop: 'NOOP', fitbit: 'Fitbit' };

/** Why a night has its stages' totals, but not when each one was. */
const NO_TIMES = {
  whoop: "WHOOP shares each stage's total, not when in the night it happened.",
  noop: "NOOP's export has this night's stage totals, not when in the night each happened.",
  fitbit: "The Fitbit export has this night's stage totals, not when in the night each happened.",
};
/** The iPhone app sends the last month's nights again once, with their stages (SyncState.recentDays). */
const RESENT_DAYS = 30;

/** Something that can record a night is set up. */
const hasSource = (st: Status | undefined) => !!st && (st.demo || st.whoop.connected || !!(st.apple.lastSync || st.apple.lastImport || st.noop?.lastImport || st.fitbit?.lastImport));

/** Before the first night. A device that's connected may be one that doesn't record sleep. */
const NoNights = ({ status }: { status: Status | undefined }) => (
  <Empty
    title="No nights yet"
    action={
      <a className="btn" href={href('integrations')}>
        Connect a device
      </a>
    }
  >
    {hasSource(status)
      ? "Each night shows here once your watch or strap has sent it. If yours doesn't record sleep, connect one that does."
      : 'Connect a watch or a strap that records sleep, and each night shows here.'}
  </Empty>
);

/** The night's figures come rounded to a hundredth of an hour, which can read a minute off the same night elsewhere. */
const exact = (hours: number, at: Point | undefined) => (at && Math.abs(at.value - hours) < 0.006 ? at.value : hours);

/** Hours in each stage, added up from its stretches, for a night too short for the phone to send totals. */
function totalsOf(segments: SleepSegment[]) {
  const t = { awake: 0, rem: 0, light: 0, deep: 0 };
  for (const s of segments) if (s.stage !== 'in_bed') t[s.stage === 'asleep' ? 'light' : s.stage] += (Date.parse(s.end) - Date.parse(s.start)) / 3_600_000;
  return t;
}

function OneNight({ date, setDate, onOpen }: { date: string | null; setDate: (d: string | null) => void; onOpen: Open }) {
  const q = date ? `?date=${date}` : '';
  const { data: night, error, loading } = useApi<SleepNightDetail>(`/sleep/night${q}`);
  const usual = useApi<Trends>(`/trends?metrics=sleep_hours,sleep_in_bed,sleep_performance,sleep_efficiency,${STAGES.map((s) => s.key)}&days=31&usual=1${date ? `&date=${date}` : ''}`);
  const { data: summary } = useApi<Summary>(`/summary${q}`);
  const { data: status } = useApi<Status>('/status');
  const shown = useCardShown();
  const known = useCardsKnown();
  // Heart rate comes by the calendar day, and a night spans two of them: those of the night on screen, even while the next one loads.
  const day = night?.date ?? date ?? localDay();
  const heart = (d: string) => (shown('sleep.rhr') ? `/day?metrics=heart_rate&date=${d}` : null);
  const beats = [useApi<DayData>(heart(day)), useApi<DayData>(heart(shiftDate(day, -1)))];
  // The usual and the heart rate add lines to the page, so it's drawn once they're in and nothing moves after.
  const waiting = !known || [usual, ...(shown('sleep.rhr') ? beats : [])].some((r) => !r.data && !r.error);
  // The night before stays on screen while the next one loads, but not when that fails: it isn't the one the bar names.
  if (!night || waiting || (error && night.date !== (date ?? night.today))) return <Loading error={error} what="this night" />;

  const { segments, source } = night;
  if (night.asleepHours === null && !night.fellAsleep && !segments.length) {
    return (
      <Panel className={loading ? 'is-refreshing' : ''}>
        {night.lastNight ? (
          <Empty
            title={date ? 'No sleep recorded for this night' : 'No sleep recorded for last night'}
            action={
              <button type="button" className="btn" onClick={() => setDate(night.lastNight === night.today ? null : night.lastNight!)}>
                Show the night to {fmtDate(night.lastNight)}
              </button>
            }
          >
            Your watch or strap may not have sent it yet.
          </Empty>
        ) : (
          <NoNights status={status} />
        )}
      </Panel>
    );
  }

  const pointOf = (metric: string) => usual.data?.[metric]?.find((p) => p.date === night.date);
  const total = pointOf('sleep_hours');
  const asleep = night.asleepHours === null ? null : exact(night.asleepHours, total);
  const at = total && asleep !== null ? against({ ...total, value: asleep }, hoursMinutes) : null;
  // WHOOP's and NOOP's records begin on getting into bed; the others' at the first moment asleep.
  const record = source === 'whoop' || source === 'noop';
  const bed = record ? night.fellAsleep : segments[0]?.stage === 'in_bed' ? segments[0].start : null;
  const times = [bed && `in bed at ${clock(bed)}`, !record && night.fellAsleep && `asleep at ${clock(night.fellAsleep)}`, night.wokeUp && `up at ${clock(night.wokeUp)}`].filter(Boolean).join(', ');

  const staged = hasStages(segments);
  const stages = night.stages ?? (staged ? totalsOf(segments) : null);
  const whole = stages ? stages.awake + stages.rem + stages.light + stages.deep : 0;
  // From the top of the chart down: awake first, deep last.
  const parts = whole
    ? STAGES.toReversed().map((s) => {
        const at = pointOf(s.key);
        const hours = exact(stages![s.key.slice(6) as keyof typeof stages], at);
        return { ...s, hours, share: Math.round((hours / whole) * 100), at: at ? against({ ...at, value: hours }, hoursMinutes) : null };
      })
    : [];

  const score = (metric: 'sleep_performance' | 'sleep_efficiency', value: number) => {
    const p = pointOf(metric);
    return { metric, value: percent(value), at: p ? against({ ...p, value }, percent) : null };
  };
  const naps = summary?.timeline.date === night.date ? summary.timeline.events.filter((e) => e.kind === 'nap') : [];
  const latency = night.insights.find((i) => i.id === 'latency');
  const inBed = night.inBedHours === null ? null : exact(night.inBedHours, pointOf('sleep_in_bed'));
  const rest: { name: string; value: string; note?: string; metric?: MetricKey; at?: Against | null }[] = [
    shown('sleep.insights') && night.latencyMin !== null && { name: 'Time to fall asleep', value: duration(night.latencyMin), note: latency?.text.replace(/^You fell asleep |\.$/g, '') },
    shown('sleep.score') && night.performance != null && { name: 'Sleep performance', ...score('sleep_performance', night.performance), note: `${source === 'noop' ? "NOOP's estimate" : "WHOOP's score"} of the sleep you got against the sleep you needed` },
    shown('sleep.efficiency') && night.efficiency != null && { name: 'Sleep efficiency', ...score('sleep_efficiency', night.efficiency), note: `Time asleep as a share of ${inBed === null ? 'time' : `the ${hoursMinutes(inBed)}`} in bed` },
    shown('sleep.total') &&
      naps.length > 0 && {
        name: naps.length > 1 ? 'Naps' : 'Nap',
        value: duration(naps.reduce((min, n) => min + (Date.parse(n.end) - Date.parse(n.start)) / 60_000, 0)),
        note: `${naps.map((n) => `${clock(n.start)} to ${clock(n.end)}`).join(', ')}, counted in the total`,
      },
  ].filter((x) => !!x);

  const main = (['sleep.total', 'sleep.timeline', 'sleep.stages'] as const).some(shown);
  if (!main && !rest.length) {
    return (
      <Panel>
        <Empty
          title="Everything about the night is hidden"
          action={
            <a className="btn" href="#/profile?tab=show">
              Choose what Sleep shows
            </a>
          }
        />
      </Panel>
    );
  }

  return (
    <>
      {main && (
        <Panel
          className={loading ? 'is-refreshing' : ''}
          title={
            shown('sleep.total') && (
              <button type="button" className="opens stat" onClick={() => onOpen('sleep_hours')}>
                {asleep === null ? 'Your night' : `You slept ${hoursMinutes(asleep)}`}
                <Icon name="chevron-right" size={16} />
              </button>
            )
          }
          note={at === 'within' ? AGAINST_WORDS.within : <UsualChip at={at} />}
        >
          {shown('sleep.total') && (
            <div className="split">
              <p>
                {times && `${times[0].toUpperCase()}${times.slice(1)}. `}
                {source && !status?.demo && <span className="quiet">From {SOURCE[source]}.</span>}
              </p>
              {total && asleep !== null && (
                <div>
                  <UsualStrip point={{ ...total, value: asleep }} past={usual.data!.sleep_hours.filter((p) => p.date < night.date)} format={hoursMinutes} />
                </div>
              )}
            </div>
          )}
          {shown('sleep.timeline') && <NightPanel night={night} days={beats.flatMap((b) => b.data ?? [])} note={staged ? 'Deeper sleep reaches lower' : ''} />}
          {shown('sleep.stages') &&
            (parts.length ? (
              <>
                {!staged && (
                  <div className="share" aria-hidden="true">
                    {parts.map((p) => (
                      <i key={p.key} style={{ flexGrow: p.hours, background: p.color }} />
                    ))}
                  </div>
                )}
                <dl className="stats">
                  {parts.map((p) => (
                    <div key={p.key}>
                      <dt className="legend">
                        <span>
                          <i style={{ background: p.color }} />
                          {p.label}
                        </span>
                      </dt>
                      <dd className="stat">{hoursMinutes(p.hours)}</dd>
                      <dd>
                        {p.share}% of the night <UsualChip at={p.at} />
                      </dd>
                    </div>
                  ))}
                </dl>
                {!staged && (
                  <p className="small quiet">
                    {source && source !== 'apple'
                      ? NO_TIMES[source]
                      : daysBetween(night.date, night.today) <= RESENT_DAYS
                        ? 'The stages through the night arrive once the healthOS iPhone app is updated and syncs.'
                        : "The stages through the night aren't available for this night."}
                  </p>
                )}
              </>
            ) : (
              <p className="small quiet">No stages for this night. Apple Watch, WHOOP and Fitbit all record them.</p>
            ))}
        </Panel>
      )}
      {rest.length > 0 && (
        <Panel title="Also from this night" className={loading ? 'is-refreshing' : ''}>
          <dl className="stats">
            {rest.map(({ name, value, note, metric, at }) => (
              <div key={name}>
                <dt>
                  {metric ? (
                    <button type="button" className="opens" onClick={() => onOpen(metric)}>
                      {name}
                      <Icon name="chevron-right" size={16} />
                    </button>
                  ) : (
                    name
                  )}
                </dt>
                <dd className="stat">{value}</dd>
                <dd>
                  {note} {at && <UsualChip at={at} />}
                </dd>
              </div>
            ))}
          </dl>
        </Panel>
      )}
      <HiddenHere ids={CARDS.filter((c) => c.page === 'sleep').map((c) => c.id)} />
    </>
  );
}

// ---------- over time ----------

const hourTicks = (v: number, step?: number) => `${fmt(v, stepDigits(step))}h`;

/** What else a night is given, each as its average and a small trend. Time in bed has no sheet of its own. */
const REST: { metric: string; sheet?: MetricKey; name: string; write: (v: number) => string }[] = [
  { metric: 'sleep_performance', sheet: 'sleep_performance', name: 'Sleep performance', write: percent },
  { metric: 'sleep_efficiency', sheet: 'sleep_efficiency', name: 'Sleep efficiency', write: percent },
  { metric: 'sleep_in_bed', name: 'Time in bed', write: hoursMinutes },
];

/** At most 30 values, all a small trend has room for: each is a run of nights averaged. */
const thin = (ps: Point[]) => {
  const run = Math.ceil(ps.length / 30);
  return ps.filter((_, i) => i % run === 0).map((_, i) => avg(ps.slice(i * run, (i + 1) * run))!);
};

/** Each night on the evening's clock, or each week's average past three months. */
function spansOf(nights: SleepNight[], slept: Point[], days: number): Span[] {
  const wake = weekly(nights.map((n) => ({ date: n.date, value: n.wakeMin + 6 * 60 })), days);
  // Not the nights' own hours, which are rounded too.
  const hours = new Map(weekly(slept, days).map((p) => [p.date, p.value]));
  return weekly(nights.map((n) => ({ date: n.date, value: n.bedMin })), days).map((p, i) => ({ date: p.date, bed: p.value, wake: wake[i].value, hours: hours.get(p.date) ?? null }));
}

function OverTime({ days, onOpen }: { days: number; onOpen: Open }) {
  const timing = useApi<SleepTiming>(`/sleep?days=${days}`);
  // The usual is the last 30 days, as everywhere else, whatever range is on screen.
  const recent = useApi<SleepTiming>('/sleep?days=30');
  const month = recent.data?.stats;
  const trends = useApi<Trends>(`/trends?metrics=sleep_hours,${[...STAGES.map((s) => s.key), ...REST.map((r) => r.metric), 'sleep_consistency']}&days=${days}&usual=1`);
  const newest = useApi<SleepNightDetail>('/sleep/night');
  const deep = newest.data?.insights.find((i) => i.id === 'deep');
  const { data: status } = useApi<Status>('/status');
  const cursor = useCursor();

  const t = trends.data;
  const spans = useMemo(() => spansOf(timing.data?.nights ?? [], t?.sleep_hours ?? [], days), [timing.data, t, days]);
  const stages = useMemo(() => {
    const byDate = new Map<string, Record<string, number>>();
    for (const s of STAGES) for (const p of weekly(t?.[s.key] ?? [], days)) byDate.set(p.date, { ...byDate.get(p.date), [s.key]: p.value });
    return [...byDate].sort(([a], [b]) => a.localeCompare(b)).map(([date, values]) => ({ date, values }));
  }, [t, days]);

  const error = timing.error ?? trends.error;
  if (!timing.data || !t || [recent, newest].some((r) => !r.data && !r.error)) return <Loading error={error} what="your sleep" />;
  const slept = t.sleep_hours ?? [];
  if (!spans.length && !slept.length) {
    return (
      <Panel>
        {newest.data && !newest.data.lastNight ? (
          <NoNights status={status} />
        ) : (
          <Empty
            title="No nights in this range"
            action={
              !hasSource(status) && (
                <a className="btn" href={href('integrations')}>
                  Connect a device
                </a>
              )
            }
          >
            Nights from a watch or a strap show here. If yours are older, choose a longer range.
          </Empty>
        )}
      </Panel>
    );
  }

  const today = localDay();
  const from = shiftDate(today, 1 - days);
  const week = days > 90;
  // A week's bar is dated its Monday, so those run over their own dates.
  const bars = week ? { stepDays: 7, periodLabel: weekLabel } : { from, to: today };
  const first = week ? 'Week of' : 'Night';
  const refreshing = timing.loading || trends.loading ? 'is-refreshing' : '';

  const steady = month && month.nights >= 7 && month.avgBedMin !== null && month.avgWakeMin !== null ? month : null;
  const usual = steady ? { bed: steady.avgBedMin!, wake: steady.avgWakeMin! + 6 * 60 } : undefined;
  const shift = steady?.socialJetlag ?? 0;
  const mean = (key: string) => stages.reduce((sum, r) => sum + (r.values[key] ?? 0), 0) / stages.length;
  const night = STAGES.reduce((sum, s) => sum + mean(s.key), 0);
  const rest = REST.filter((r) => t[r.metric]?.length);

  return (
    <>
      {error && <Loading error={error} what="all of this range" />}
      <ChartPanel
        className={refreshing}
        title={usual ? `You usually sleep from ${eveningClock(usual.bed)} to ${eveningClock(usual.wake)}` : 'Bed to wake'}
        note={
          steady ? (
            <>
              Give or take {duration(steady.bedSd!)} at bedtime and {duration(steady.wakeSd!)} at wake-up.
              {Math.abs(shift) >= 30 && ` Weekends run ${duration(Math.abs(shift))} ${shift > 0 ? 'later' : 'earlier'}.`}
            </>
          ) : (
            month && `Your usual times show after a week of nights. So far there ${month.nights === 1 ? 'is 1' : `are ${month.nights}`}.`
          )
        }
        legend={usual && <Legend items={[{ label: 'Your usual bedtime and wake-up', color: 'var(--mark)', kind: 'dash' }]} />}
        table={{ columns: [first, 'Bedtime', 'Wake-up', 'Asleep'], rows: spans.map((n) => [fmtDate(n.date), eveningClock(n.bed), eveningClock(n.wake), n.hours === null ? '' : hoursMinutes(n.hours)]) }}
      >
        <BedToWake nights={spans} usual={usual} cursor={cursor} {...bars} />
      </ChartPanel>
      <div className="cols">
        <TrendPanel className={refreshing} title="Time asleep" points={slept} format={hoursMinutes} tickFormat={hourTicks} from={from} to={today} cursor={cursor} onOpen={() => onOpen('sleep_hours')} />
        {stages.length > 0 && (
          <ChartPanel
            className={refreshing}
            title={week ? 'Stages, a week at a time' : 'Stages each night'}
            note={deep?.text}
            legend={<Legend items={STAGES.map((s) => ({ label: `${s.label} ${hoursMinutes(mean(s.key))}, ${Math.round((mean(s.key) / night) * 100)}%`, color: s.color }))} />}
            table={{ columns: [first, ...STAGES.map((s) => s.label)], rows: stages.map((r) => [fmtDate(r.date), ...STAGES.map((s) => hoursMinutes(r.values[s.key] ?? 0))]) }}
          >
            <StackedBars rows={stages} series={STAGES} format={hoursMinutes} tickFormat={hourTicks} label="Time in each stage" cursor={cursor} {...bars} />
          </ChartPanel>
        )}
      </div>
      <div className="split">
        {month && <Need stats={month} scored={rest.some((r) => r.metric === 'sleep_performance')} slept={slept.filter((p) => p.date > shiftDate(today, -7))} today={today} />}
        {rest.length > 0 && (
          <Panel title="On average" className={refreshing}>
            <div className="rows">
              {rest.map(({ metric, sheet, name, write }) => (
                <Row key={metric} title={name} value={write(avg(t[metric])!)} onClick={sheet && (() => onOpen(sheet))}>
                  <Spark values={thin(t[metric])} width={64} />
                </Row>
              ))}
            </div>
          </Panel>
        )}
      </div>
      {t.sleep_consistency?.length > 0 && (
        <TrendPanel className={refreshing} title="Sleep consistency" note="How alike your sleep times are" points={t.sleep_consistency} format={percent} from={from} to={today} cursor={cursor} />
      )}
      <GoesWith />
    </>
  );
}

/** The last week of nights against what the person needs, and how short the short ones fell in all. */
function Need({ stats, scored, slept, today }: { stats: SleepTiming['stats']; scored: boolean; slept: Point[]; today: string }) {
  const { need, debt } = stats;
  if (need === null || debt === null || !slept.length) {
    return (
      <Panel title="How much sleep you need">
        <p className="quiet">
          {need === null
            ? `This shows after two weeks of nights${stats.nights ? `, and you have ${stats.nights} so far` : ''}.`
            : `About ${hoursMinutes(need)} a night, the middle of your last 60. The last 7 days have no nights to compare with it.`}
        </p>
      </Panel>
    );
  }
  return (
    <ChartPanel
      title={debt * 60 >= 1 ? `You missed ${hoursMinutes(debt)} on short nights` : 'You got the sleep you need'}
      note={`Over the last ${stats.debtNights === 1 ? 'night' : `${stats.debtNights} nights`}`}
      legend={<Legend items={[{ label: `Your need, ${hoursMinutes(need)} a night`, color: 'var(--mark)', kind: 'dash' }]} />}
      table={{ columns: ['Night', 'Asleep', 'Your need'], rows: slept.map((p) => [fmtDate(p.date), hoursMinutes(p.value), hoursMinutes(need)]) }}
    >
      <BarChart points={slept} format={hoursMinutes} tickFormat={hourTicks} label="Time asleep against your need" from={shiftDate(today, -6)} to={today} goal={need} />
      <p className="small quiet">
        Your need here is the middle of your last 60 nights, kept between 7 and 9 hours. Longer nights aren't taken off.{scored && " Sleep performance uses your strap's own figure."}
      </p>
    </ChartPanel>
  );
}

/** What the person's own days say goes with their sleep. */
function GoesWith() {
  const { data, error } = useApi<Patterns>('/patterns');
  const list = (data?.patterns ?? []).filter((p) => p.page === 'sleep' || p.id === 'short_sleep_rhr');
  return (
    <Panel title="What goes with your sleep">
      {!data ? (
        <Loading error={error} what="your patterns" />
      ) : list.length ? (
        <>
          <div className="rows">
            {list.map((p) => (
              <Row key={p.id} icon={p.icon} title={p.text} note={p.detail} />
            ))}
          </div>
          <p className="small quiet">These compare your own days with each other. They show what tends to go together, not what causes what.</p>
        </>
      ) : (
        <p className="quiet">Nothing stands out yet. Patterns need a few months of days with and without each habit.</p>
      )}
    </Panel>
  );
}
