// One measurement up close, opened from any page that shows it: the numbers that matter over a day, week, month or year,
// the days themselves over the person's usual, and what it all means. The figures come from GET /api/metric and the days
// from GET /api/trends. Opened on a range with nothing in it, it moves to its longest one and says so, since the page
// behind it may show an older reading; something never measured says so instead, with no ranges to try.
import { type ReactNode, useEffect, useState } from 'react';
import {
  METRIC_INFO,
  type MetricFigure,
  type MetricKey,
  type MetricRange,
  type MetricSheet as SheetData,
  RANGE_LABEL,
  emptyWindowText,
  mmolFromMgDl,
  nothingToShow,
  showSheet,
  stillEmpty,
  widenedNote,
  widerRange,
} from '../../shared/metrics.ts';
import type { DayMetric, Point, Trends } from '../../shared/types.ts';
import { type Against, NORMAL_WORDS, NO_USUAL, against, usualText } from '../../shared/usual.ts';
import { Explain } from '../body/Explain.tsx';
import { BarChart, ChartPanel, Legend, type TickFormat, TrendChart, UsualLegend } from '../charts/Charts.tsx';
import { DayChart } from '../charts/Day.tsx';
import { Year } from '../charts/Year.tsx';
import { stepDigits } from '../charts/core.tsx';
import { cumulative, drawThrough, hourSpan } from '../charts/day.ts';
import { finished, weekLabel } from '../charts/range.ts';
import { compact, fmt, fmtDate, hoursMinutes, href, longDate, shiftDate, tableDate, useApi } from '../lib.ts';
import { SIGNALS } from '../signals.ts';
import { toneOf, UsualChip } from '../ui/Usual.tsx';
import { DayNav, Empty, Loading, Segmented, Sheet, Unit } from '../ui/ui.tsx';

// ---------- how it's written ----------

/** `unit` brings its own space: " bpm", but "%". */
export type Writing = { number: (v: number) => string; unit: string; format: (v: number) => string; ticks: TickFormat };

/** With spaces that a line can't end on, so "7h 12m" and "52 bpm" stay in one piece in a narrow table. */
const unbroken = (text: string) => text.replaceAll(' ', '\u00a0');

/** A value and its unit, apart (the unit is set smaller) and together, and the ticks beside a chart of it. */
export function writing(metric: string, number: (v: number) => string, bare: string): Writing {
  const unit = unbroken(bare && !/^[%°]/.test(bare) ? ` ${bare}` : bare);
  return {
    number: (v) => unbroken(number(v)),
    unit,
    format: (v) => `${unbroken(number(v))}${unit}`,
    // As many decimals as the steps between ticks need, so they never read "7h, 7h, 8h, 8h".
    ticks: metric === 'steps' || metric === 'active_energy' ? compact : (v, step) => `${fmt(v, stepDigits(step))}${metric === 'sleep_hours' ? 'h' : ''}`,
  };
}

const signalFor = (metric: MetricKey) => SIGNALS.find((s) => s.sheet === metric);
const nameOf = (metric: MetricKey) => signalFor(metric)?.name ?? METRIC_INFO[metric].label;

/** As every other page writes this measurement. The server sends weights in the person's own unit already. */
function writingOf(metric: MetricKey, sheet: SheetData): Writing {
  const signal = signalFor(metric);
  if (signal) return writing(metric, (v) => signal.write(v, 'metric'), metric === 'weight' ? sheet.unit : signal.unit);
  return writing(metric, METRIC_INFO[metric].duration ? hoursMinutes : (v) => fmt(v, sheet.digits), sheet.unit);
}

export const Value = ({ v, as }: { v: number; as: Writing }) => (
  <>
    {as.number(v)}
    <Unit>{as.unit.trim()}</Unit>
  </>
);


// ---------- where it comes from ----------

const SOURCE: Record<string, string> = { apple: 'Apple Health', whoop: 'WHOOP', noop: 'NOOP', fitbit: 'Fitbit', demo: 'demo data' };
const NIGHT = 'Each night counts toward the morning it ends';
/** What one day's value is, where it isn't simply the day's reading. */
const DAY_NOTE: Partial<Record<MetricKey, string>> = {
  glucose: "Each day is the average of that day's readings",
  weight: "Each day is that day's last weigh-in",
  body_fat: "Each day is that day's last reading",
  lean_mass: "Each day is that day's last reading",
  sleep_hours: NIGHT,
  sleep_performance: NIGHT,
  sleep_efficiency: NIGHT,
};

function sourceText(s: SheetData) {
  // Devices are "From …"; what the person typed in is said apart: "From Apple Health, and added by you."
  const devices = s.sources.filter((x) => x !== 'manual').map((x) => SOURCE[x] ?? x);
  const from = devices.length ? `From ${devices.join(' and ')}${s.sources.includes('manual') ? ', and added by you' : ''}` : s.sources.length ? 'Added by you' : '';
  const method = s.metric === 'hrv_sdnn' ? 'Measured as SDNN, by Apple Watch' : s.metric === 'hrv_rmssd' ? 'Measured as RMSSD, during sleep' : '';
  // A day's own note stands beside its number instead.
  const days = s.range === 'day' ? '' : s.headline.note?.replace('; t', '. T');
  return [from, method, s.range !== 'day' && DAY_NOTE[s.key], days].filter(Boolean).map((x) => `${x}.`).join(' ');
}

const EMPTY: Partial<Record<MetricKey, string>> = {
  glucose: 'Glucose appears when a CGM or meter writes to Apple Health.',
  weight: 'Add a measurement on Body, or connect a smart scale through Apple Health.',
  body_fat: 'Add a measurement on Body, or connect a smart scale through Apple Health.',
  lean_mass: 'Add a measurement on Body, or connect a smart scale through Apple Health.',
  recovery: 'Recovery comes from WHOOP.',
  strain: 'Strain comes from WHOOP.',
  vo2max: 'Cardio fitness comes from Apple Watch, after outdoor walks and runs.',
  sleep_performance: "Sleep performance comes from WHOOP, or NOOP's estimate of it.",
  sleep_efficiency: 'Sleep efficiency comes from WHOOP, NOOP or Fitbit, or from Apple Watch nights that record time in bed.',
};
/** What a person can type in themselves, on Body. */
const OWN_ENTRIES = new Set<MetricKey>(['weight', 'body_fat', 'lean_mass']);
/** Read every few days or weeks: a dot for each and a line between them, never a calendar of mostly empty days. */
const NOW_AND_THEN = new Set<MetricKey>([...OWN_ENTRIES, 'vo2max']);

// ---------- the sheet ----------

export function MetricSheet({ metric, date = null, range: initial, onClose }: { metric: MetricKey; date?: string | null; range?: MetricRange; onClose: () => void }) {
  const info = METRIC_INFO[metric];
  const [range, setRange] = useState<MetricRange>(initial && info.ranges.includes(initial) ? initial : info.initial);
  // Set once the person presses a range: from then on the sheet shows the one they chose, empty or not.
  const [picked, setPicked] = useState(false);
  // The range it opened on, when it moved to a longer one by itself because that one had nothing in it.
  const [widened, setWidened] = useState<MetricRange | null>(null);
  // The hours can be looked at a day at a time; the longer ranges still end on the page's day.
  const [day, setDay] = useState(date);
  const until = range === 'day' ? day : date;
  const { data: sheet, error, loading, current } = useApi<SheetData>(`/metric/${metric}?range=${range}${until ? `&date=${until}` : ''}`);
  // A year at once, with the usual, so changing range redraws without waiting. What's read now and then has no usual.
  const days = useApi<Trends>(
    range === 'day' || NOW_AND_THEN.has(metric) ? null : `/trends?metrics=${metric === 'hrv' ? 'hrv_rmssd,hrv_sdnn' : metric}&days=365&usual=1${date ? `&date=${date}` : ''}`,
  );

  // A range this person doesn't have (Day, before the phone has sent any hours) falls back to the first one they do.
  // One with nothing in it, until the person picks a range themselves, moves to the longest: the page it was opened
  // from may show a reading older than the window (a weigh-in two months ago), which the sheet shouldn't deny. Only on
  // data that's current: an older copy kept from before a sync may be empty where the window now isn't.
  useEffect(() => {
    if (!sheet || sheet.range !== range || !current) return;
    if (!sheet.ranges.includes(range)) return void setRange(sheet.ranges[0]);
    const wider = picked ? null : widerRange(sheet);
    if (wider) {
      setWidened(range);
      setRange(wider);
    }
  }, [sheet, range, picked, current]);

  // Another range stays up while the one asked for loads, except one that's empty or about to be left (showSheet):
  // either would flash "Nothing in the last 30 days" on the way to a range that has something.
  // Nor when the one asked for failed: these numbers are another range's, or another day's.
  const missed = error && sheet && (sheet.range !== range || sheet.to !== (until ?? sheet.today));
  const shown = sheet && !missed && showSheet(sheet, range, picked) && (days.data || days.error || range === 'day' || NOW_AND_THEN.has(metric)) ? sheet : undefined;
  // Never measured at all (an older server doesn't say, and counts as measured).
  const never = sheet?.everMeasured === false;
  // Said only while the range shown bears it out: a reading synced into the first window since the move drops it.
  const note = widened && !picked && shown?.range === range && stillEmpty(widened, shown) ? widenedNote(widened, range) : null;

  const daily = shown && days.data?.[shown.metric ?? metric]?.filter((p) => p.date >= shown.from && p.date <= shown.to);
  const as = sheet && writingOf(metric, sheet);
  // Today's total is still growing, so it's never held against whole days.
  const last = shown && !shown.partialToday && shown.range !== 'day' ? daily?.at(-1) : undefined;
  const at = last && as ? against(last, as.format) : null;

  return (
    <Sheet title={nameOf(metric)} size="lg" onClose={onClose}>
      {/* The ranges wait for the first answer, rather than showing and then going. */}
      {sheet && !never && (sheet.ranges.length > 1 || range === 'day') && (
        <div className="line">
          {sheet.ranges.length > 1 && (
            <Segmented
              label="Range"
              value={range}
              onChange={(r) => {
                setPicked(true);
                setRange(r);
              }}
              options={sheet.ranges.map((r) => ({ value: r, label: RANGE_LABEL[r] }))}
            />
          )}
          {range === 'day' && (
            <div className="push">
              <DayNav date={day} setDate={setDay} today={sheet.today} />
            </div>
          )}
        </div>
      )}
      {note && (
        <p className="quiet" role="status">
          {note}
        </p>
      )}
      {never ? (
        <Never metric={metric} onClose={onClose} />
      ) : !shown || !as ? (
        <Loading error={error} what="these readings" />
      ) : nothingToShow(shown) ? (
        <p className="quiet">
          {shown.range === 'day' && !shown.day?.metrics[metric as DayMetric]
            ? 'Hour by hour readings come from Apple Watch and iPhone, through the healthOS iPhone app.'
            : (emptyWindowText(shown) ?? EMPTY[metric] ?? (shown.to === shown.today ? 'Nothing recorded yet today.' : 'Nothing recorded on this day.'))}
        </p>
      ) : (
        <div className={`stack${loading ? ' is-refreshing' : ''}`}>
          <Figures sheet={shown} as={as} last={last} at={at} />
          {shown.range === 'day' ? <Hours sheet={shown} as={as} /> : <Days sheet={shown} as={as} daily={daily} />}
          <p className="small quiet">{sourceText(shown)}</p>
        </div>
      )}
      <Explain of={metric} at={at} />
    </Sheet>
  );
}

const Never = ({ metric, onClose }: { metric: MetricKey; onClose: () => void }) => (
  <Empty
    title="No measurement yet"
    action={
      <div className="line">
        {OWN_ENTRIES.has(metric) && (
          <a className="btn btn-primary" href="#/body?tab=metabolism" onClick={onClose}>
            Add a measurement
          </a>
        )}
        <a className="btn" href={href('integrations')} onClick={onClose}>
          Connect a device
        </a>
      </div>
    }
  >
    {EMPTY[metric] ?? 'Connect a device that measures it, or import what you already have.'}
  </Empty>
);

/** The numbers that matter: where it is now and what's usual, then the range's average, lowest and highest. */
function Figures({ sheet, as, last, at }: { sheet: SheetData; as: Writing; last?: Point; at: Against | null }) {
  const { headline, change } = sheet;
  const figure = (f: MetricFigure, ...notes: ReactNode[]) =>
    f.value !== null && (
      <div key={f.label}>
        <dt>{f.label}</dt>
        {/* The hours with activity are a plain count: the label says what of. */}
        <dd className="stat">{f.unit === sheet.unit ? <Value v={f.value} as={as} /> : fmt(f.value)}</dd>
        {notes.filter(Boolean).map((n, i) => (
          <dd key={i}>{n}</dd>
        ))}
      </div>
    );
  if (sheet.range === 'day') {
    // The iPhone app shows the server's words as they are; here someone's own normal is called their usual.
    const noted = (f: MetricFigure) => figure({ ...f, label: f.label.replace('Typical', 'Usual') }, f.note?.replace('median of', 'over').replace(/^./, (c) => c.toUpperCase()));
    return <dl className="stats">{[headline, ...sheet.tiles].map(noted)}</dl>;
  }

  const on = (f: MetricFigure) => f.date && fmtDate(f.date, { month: 'short', day: 'numeric', year: sheet.range === 'year' ? 'numeric' : undefined });
  const latest = sheet.tiles.at(-1)!;
  /** A single reading, or several that read the same, is said once. */
  const one = new Set([headline, ...sheet.tiles].map((f) => f.value !== null && as.format(f.value))).size === 1;
  const average = [sheet.key === 'glucose' && `${fmt(mmolFromMgDl(headline.value ?? 0), 1)} mmol/L`, change && `${as.format(change.previous)}${one ? ' on average' : ''} in ${change.against}`];
  return (
    <dl className="stats">
      {figure(
        latest,
        latest.date === sheet.today ? (latest.note ? 'So far today' : 'Today') : on(latest),
        last && (last.low === undefined ? NO_USUAL : `${last.normal ? 'Normal' : 'Usually'} ${usualText(last, as.number)}${as.unit}`),
        at && <UsualChip at={at} normal={last?.normal} />,
        ...(one ? average : []),
      )}
      {!one && figure(headline, ...average)}
      {!one && sheet.tiles.slice(0, -1).map((t) => figure(t, on(t)))}
    </dl>
  );
}

function Days({ sheet, as, daily }: { sheet: SheetData; as: Writing; daily?: Point[] }) {
  const label = nameOf(sheet.key);
  const { chart } = METRIC_INFO[sheet.key];
  const { format, ticks: tickFormat } = as;
  const partial = sheet.partialToday ? sheet.to : undefined;
  // Without days of its own (weight; sleep efficiency, which isn't stored), a year is a line of weekly averages.
  const points = daily?.length ? daily : sheet.points;
  const weekly = points === sheet.points && sheet.resolution === 'week';
  const calendar = sheet.range === 'year' && !weekly;
  const whole = calendar ? finished(points, partial ?? '') : points;
  const usual = whole.some((p) => p.low !== undefined);
  /** "8h 06m, above": of what is in the next column. */
  const said = (p: Point) => {
    const at = p.date === partial ? null : against(p, format);
    return toneOf(at) ? `, ${p.normal ? NORMAL_WORDS[at!].toLowerCase() : at!.replace('_', ' ')}` : p.date === partial ? ' so far today' : '';
  };
  const name = `${label}, ${RANGE_LABEL[sheet.range].toLowerCase()}`;
  return (
    <ChartPanel
      className="bare"
      title={weekly ? 'The average of each week' : calendar ? 'Every day of the year' : NOW_AND_THEN.has(sheet.key) ? 'Each reading' : sheet.key.startsWith('sleep') ? 'Each night' : 'Each day'}
      legend={
        !calendar &&
        (chart === 'trend' ? usual && <UsualLegend charts={[{ points: whole, format }]} /> : !weekly && sheet.goal && <Legend items={[{ label: `Your goal, ${format(sheet.goal)}`, color: 'var(--mark)', kind: 'dash' }]} />)
      }
      table={{
        columns: [weekly ? 'Week of' : 'Day', label, ...(usual ? ['Your usual'] : [])],
        rows: whole.map((p) => [tableDate(p.date, sheet.range === 'year'), `${format(p.value)}${said(p)}`, ...(usual ? [p.low === undefined || p.date === partial ? '' : unbroken(`${usualText(p, as.number)}${as.unit}`)] : [])]),
      }}
    >
      {calendar && whole.length ? (
        <Year points={whole} from={sheet.from} to={partial ? shiftDate(partial, -1) : sheet.to} format={format} label={`${name}, a square for each day`} />
      ) : chart === 'bars' && !weekly ? (
        <BarChart points={points} from={sheet.from} to={sheet.to} format={format} tickFormat={tickFormat} label={name} partial={partial} goal={sheet.goal ?? undefined} />
      ) : (
        <TrendChart
          points={points}
          // A week's average is dated its Monday, which can be before the year's first day.
          from={weekly ? undefined : sheet.from}
          to={weekly ? undefined : sheet.to}
          format={format}
          tickFormat={tickFormat}
          label={name}
          dots={NOW_AND_THEN.has(sheet.key) && points.length <= 40}
          gapDays={NOW_AND_THEN.has(sheet.key) ? 90 : weekly ? 14 : 3}
          periodLabel={weekly ? weekLabel : undefined}
        />
      )}
    </ChartPanel>
  );
}

function Hours({ sheet, as }: { sheet: SheetData; as: Writing }) {
  const d = sheet.day;
  const series = d?.metrics[sheet.key as DayMetric];
  if (!d || !series) return null;
  const running = sheet.key !== 'heart_rate';
  const through = drawThrough(d.date, d.today, d.asOf);
  const sum = cumulative(series.hours, through);
  const cell = (v: number | null | undefined, write = as.format) => (v === null || v === undefined ? '' : write(v));
  const hours = through === null ? [] : Array.from({ length: through + 1 }, (_, h) => h);
  return (
    <ChartPanel
      className="bare"
      title={running ? 'By the hour, added up' : 'By the hour'}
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
          ? { columns: ['Hour', 'This hour', 'So far', 'Usual by then'], rows: hours.map((h) => [unbroken(hourSpan(h)), as.format(series.hours[h] ?? 0), cell(sum[h]), cell(series.typical[h])]) }
          : { columns: ['Hour', 'Average bpm', 'Lowest bpm', 'Highest bpm', 'Usual bpm'], rows: hours.map((h) => [unbroken(hourSpan(h)), ...[series.hours, series.min, series.max, series.typical].map((s) => cell(s?.[h], as.number))]) }
      }
    >
      <DayChart
        kind={running ? 'running' : 'hourly'}
        series={series}
        through={through}
        format={as.format}
        tickFormat={as.ticks}
        height={240}
        goal={sheet.goal ? { value: sheet.goal, label: `Goal ${compact(sheet.goal)}` } : undefined}
        label={`${nameOf(sheet.key)} by the hour, ${longDate(d.date)}`}
      />
    </ChartPanel>
  );
}
