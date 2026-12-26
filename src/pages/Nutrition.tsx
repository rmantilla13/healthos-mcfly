// Nutrition: what a person logs in healthOS or in a food app, read through Apple Health. The first tab is one day: the way
// to add to it (NutritionChat.tsx), what was logged (FoodLog.tsx) and what it comes to. The second is the same amounts over
// time. The server has already removed every number the person chose not to see (server/nutrition.ts), and this page
// passes no judgement on the rest: no score, nothing remaining, over or under, no red or green. A target is one the
// person set, drawn as a plain line. A day with nothing logged is a gap, never a zero.
import '../styles/nutrition.css';
// .lane: an amount's words beside its chart, as on Vitals.
import '../styles/vitals.css';
import { type ReactNode, useState } from 'react';
import { CARDS } from '../../shared/cards.ts';
import type { NutritionData, NutritionNumbers, Point, Status, Units } from '../../shared/types.ts';
import { BarChart, ChartPanel, Legend, StackedBars } from '../charts/Charts.tsx';
import { useCursor } from '../charts/core.tsx';
import { avg, finished, weekLabel, weekly } from '../charts/range.ts';
import { HiddenHere } from '../components/CardChoices.tsx';
import { Icon } from '../components/Icon.tsx';
import { daysBetween, fmtDate, href, localDay, notifyDataChanged, sendJson, shiftDate, useApi, useCardShown } from '../lib.ts';
import { DayNav, Empty, Field, Loading, PageTools, Panel, Problem, RangePicker, Row, Tabs, useAction, useRange } from '../ui/ui.tsx';
import { type AmountKey, Amount, Logged, Water, type When, nameOf, number, perUnit, useFoodDay, written } from './FoodLog.tsx';
import { AddFood } from './NutritionChat.tsx';

const CHOICES: { value: NutritionNumbers; title: string; text: string }[] = [
  { value: 'all', title: 'Everything', text: 'Calories, protein, carbs, fat, fiber, sugar, sodium and drinks.' },
  { value: 'no_energy', title: 'Everything except calories', text: 'The same, with no calories anywhere, Ask McFly included.' },
  { value: 'none', title: 'No amounts', text: 'Only what you logged, and when.' },
];

/** Protein, carbs and fat, and the energy in a gram of each. */
const SPLIT = [
  { key: 'protein_g', color: 'var(--accent)', kcal: 4 },
  { key: 'carbs_g', color: 'var(--data-2)', kcal: 4 },
  { key: 'fat_g', color: 'var(--data-3)', kcal: 9 },
] as const;

const listed = (words: string[]) => new Intl.ListFormat('en-US').format(words);
const tick = (v: number) => v.toLocaleString(undefined, { maximumFractionDigits: 2 });

/**
 * What's loaded is kept by address, so the setting is in it: after a change, no view reuses an answer made for the old
 * one, which could still show the calories someone just chose to hide.
 */
const dataPath = (days: number, numbers: NutritionNumbers, more = '') => `/nutrition?days=${days}${more}&numbers=${numbers}`;

// ---------- the page ----------

const TABS = [
  { id: 'today', label: 'Log' },
  { id: 'trends', label: 'Over time' },
];

export function Nutrition({ status, params, refresh }: { status: Status; params: URLSearchParams; refresh: () => void }) {
  const { nutrition, nutritionNumbers: numbers, units } = status.settings;
  if (!nutrition || !numbers) return <TurnOn refresh={refresh} />;
  // Macros and Hydration were tabs of their own, and old links still name them.
  const overTime = ['trends', 'macros', 'hydration'].includes(params.get('tab') ?? '');
  const tabs = <Tabs tabs={TABS} current={overTime ? 'trends' : 'today'} hrefOf={(id) => (id === 'today' ? '#/nutrition' : `#/nutrition?tab=${id}`)} label="Nutrition" />;
  // The setting is the key too, so what's on screen goes with it when it's changed on another device.
  return (
    <>
      {overTime ? (
        <OverTime key={numbers} tabs={tabs} numbers={numbers} units={units} hosted={status.hosted} />
      ) : (
        <Day key={numbers} tabs={tabs} numbers={numbers} units={units} compose={params.get('compose') === '1'} />
      )}
      <p className="small quiet">
        Only you can see what you log. <a href="#/profile?tab=show">Change what shows, set your own targets, or turn Nutrition off</a>
      </p>
    </>
  );
}

type View = { tabs: ReactNode; numbers: NutritionNumbers; units: Units };

// ---------- one day ----------

function Day({ tabs, numbers, units, compose }: View & { compose: boolean }) {
  const [date, setDate] = useState<string | null>(null);
  const log = useFoodDay(date, numbers);
  const today = log.data?.today ?? localDay();
  const viewing = date ?? today;
  const back = daysBetween(viewing, today);
  // One of two lengths, so the address never says which day. The longer one loads a week before it's needed, so stepping
  // back doesn't show an empty day in between.
  const totals = useApi<NutritionData>(dataPath(back < 23 ? 30 : 366, numbers));
  const when: When = () => ({ date: viewing, time: viewing === today ? new Date().toTimeString().slice(0, 5) : '12:00' });
  const data = totals.data;
  const water = data?.hydration.water.find((p) => p.date === viewing)?.value ?? 0;
  return (
    <>
      <PageTools tabs={tabs}>
        {/* A year back is as far as the totals go. */}
        <DayNav date={date} setDate={(d) => setDate(d && daysBetween(d, today) > 365 ? date : d)} today={today} />
      </PageTools>
      {!log.data || !data || (log.error && log.data.date !== viewing) ? (
        <Loading error={log.error ?? totals.error} what="your food log" />
      ) : (
        <div className={`${numbers === 'none' ? 'stack' : 'split'} ${log.data.date === viewing && data.start <= viewing ? '' : 'is-refreshing'}`}>
          <div className="stack">
            <AddFood day={log.data} setDay={log.setData} when={when} compose={compose} numbers={numbers} units={units} />
            <Logged day={log.data} numbers={numbers} units={units} />
          </div>
          {numbers !== 'none' && (
            <div className="stack">
              <Totals data={data} date={viewing} numbers={numbers} units={units} />
              <Water key={viewing} day={log.data} total={water} target={data.targets.water_ml} when={when} numbers={numbers} units={units} />
            </div>
          )}
        </div>
      )}
    </>
  );
}

/** What the day comes to, from the one app that counts for it, as everywhere else in Nutrition. */
function Totals({ data, date, numbers, units }: { data: NutritionData; date: string; numbers: NutritionNumbers; units: Units }) {
  const day = data.days.find((d) => d.date === date);
  const amounts: Partial<Record<AmountKey, number>> = { ...day?.values, caffeine_mg: data.hydration.caffeine.find((p) => p.date === date)?.value };
  const main = (['energy_kcal', 'protein_g', 'carbs_g', 'fat_g'] as const).filter((k) => amounts[k] !== undefined);
  const also = (['fiber_g', 'sugar_g', 'sat_fat_g', 'sodium_mg', 'caffeine_mg', 'alcohol_drinks'] as const).filter((k) => amounts[k]);
  // Shares of the energy, or of the weight for someone who hid calories.
  const parts = SPLIT.map((s) => ({ ...s, amount: (amounts[s.key] ?? 0) * (numbers === 'all' ? s.kcal : 1) }));
  const whole = parts.reduce((a, p) => a + p.amount, 0);
  return (
    <Panel title={date === data.today ? 'So far today' : 'The whole day'}>
      {main.length > 0 ? (
        <dl className="stats">
          {main.map((k) => {
            const target = (data.targets as Partial<Record<AmountKey, number>>)[k];
            return (
              <div key={k}>
                <dt>{nameOf(k)}</dt>
                <dd className="stat">
                  <Amount of={k} v={amounts[k]!} u={units} />
                </dd>
                {target && <dd>Your target is {number(target)}</dd>}
              </div>
            );
          })}
        </dl>
      ) : (
        !also.length && <p className="quiet">{day ? 'No amounts came with what was logged.' : date === data.today ? "This adds up what you log. There's nothing yet." : 'Nothing was logged that day.'}</p>
      )}
      {whole > 0 && (
        <div className="stack-tight">
          <h3>{numbers === 'all' ? 'Where the calories come from' : 'Protein, carbs and fat by weight'}</h3>
          <div className="share" aria-hidden="true">
            {parts.map((p) => p.amount > 0 && <i key={p.key} style={{ flex: p.amount, background: p.color }} />)}
          </div>
          <Legend items={parts.map((p) => ({ label: `${nameOf(p.key)} ${Math.round((p.amount / whole) * 100)}%`, color: p.color }))} />
        </div>
      )}
      {also.length > 0 && <p className="small">{main.length > 0 && 'Also '}{listed(also.map((k) => `${written(k, amounts[k]!, units)}${k === 'alcohol_drinks' ? ' of alcohol' : ` ${nameOf(k).toLowerCase()}`}`))}.</p>}
      {day && (day.app !== 'healthOS' || day.otherApps.length > 0) && (
        <p className="small quiet">
          From {day.app}.{' '}
          {day.otherApps.length > 0 && (
            <>
              This day is in {listed(day.otherApps)} too, and only one counts. <a href="#/nutrition?tab=trends">Choose which</a>
            </>
          )}
        </p>
      )}
    </Panel>
  );
}

// ---------- over time ----------

/** The first four always show; the rest are one press away. */
const LANES: AmountKey[] = ['energy_kcal', 'protein_g', 'water_ml', 'caffeine_mg', 'fiber_g', 'sugar_g', 'sat_fat_g', 'sodium_mg', 'alcohol_drinks'];
const CARD: Partial<Record<AmountKey, string>> = { energy_kcal: 'nutrition.energy', protein_g: 'nutrition.protein', water_ml: 'nutrition.water' };

/**
 * An amount by day in the person's own unit. Water and caffeine count from every app, so they're kept apart. For someone
 * who logs alcohol, a logged day without any is a day with none: an average of only the days they drank would mislead.
 */
const pointsOf = (data: NutritionData, k: AmountKey, units: Units): Point[] => {
  const none = k === 'alcohol_drinks' && data.days.some((d) => d.values.alcohol_drinks) ? 0 : undefined;
  return (
    k === 'water_ml'
      ? data.hydration.water
      : k === 'caffeine_mg'
        ? data.hydration.caffeine
        : data.days.flatMap((d) => {
            const value = d.values[k] ?? none;
            return value === undefined ? [] : [{ date: d.date, value }];
          })
  ).map((p) => ({ date: p.date, value: p.value / perUnit(k, units) }));
};

function OverTime({ tabs, numbers, units, hosted }: View & { hosted: boolean }) {
  const [days, setDays] = useRange();
  const [more, setMore] = useState(false);
  const cursor = useCursor();
  const shown = useCardShown();
  const { data, error, loading } = useApi<NutritionData>(dataPath(days, numbers, '&insights=1'));
  const tools = (
    <PageTools tabs={tabs}>
      <RangePicker days={days} setDays={setDays} />
    </PageTools>
  );
  if (!data)
    return (
      <>
        {tools}
        <Loading error={error} what="what you logged" />
      </>
    );

  const { today } = data;
  // What was asked for may still be loading: the days drawn are the ones that came.
  const byWeek = daysBetween(data.start, data.end) > 90;
  /** The Monday a bar starts on, when a bar is a week. */
  const barOf = (date: string) => (byWeek ? weekly([{ date, value: 0 }], 365)[0].date : date);
  const dayOf = (d: string) => (byWeek ? weekLabel(d) : d === today ? 'So far today' : fmtDate(d, { weekday: 'short', month: 'short', day: 'numeric' }));
  const series = (k: AmountKey) => {
    const points = pointsOf(data, k, units);
    const bars = byWeek ? weekly(finished(points, today), 365) : points;
    return { key: k, name: nameOf(k), points, bars, byDay: new Map(bars.map((p) => [p.date, p.value])), format: (v: number) => written(k, v * perUnit(k, units), units) };
  };
  type Series = ReturnType<typeof series>;
  const datesOf = (all: Series[]) => [...new Set(all.flatMap((s) => [...s.byDay.keys()]))].sort();
  const tableOf = (all: Series[]) => ({
    columns: [byWeek ? 'Average day in' : 'Day', ...all.map((s) => s.name)],
    rows: datesOf(all).map((d) => [dayOf(d), ...all.map((s) => (s.byDay.has(d) ? s.format(s.byDay.get(d)!) : ''))]),
  });
  const axis = { from: barOf(data.start), to: barOf(data.end), partial: today, stepDays: byWeek ? 7 : 1, periodLabel: byWeek ? weekLabel : undefined };

  const lanes = LANES.filter((k) => !CARD[k] || shown(CARD[k])).map(series).filter((s) => s.points.length);
  const front = lanes.filter((s) => LANES.indexOf(s.key) < 4);
  const drawn = more || !front.length ? lanes : front;
  const targets: Partial<Record<AmountKey, number>> = data.targets;
  const split = shown('nutrition.macros') ? SPLIT.map((s) => ({ ...series(s.key), color: s.color })) : [];
  const hasSplit = split.some((s) => s.points.length);
  // Those with a lane have their average there.
  const typical = split.flatMap((s) => {
    if (drawn.some((l) => l.key === s.key)) return [];
    const mean = avg(finished(s.points, today));
    return mean === null ? [] : [`${s.format(mean)} ${s.name.toLowerCase()}`];
  });

  return (
    <>
      {tools}
      {!data.days.length && !lanes.length ? (
        <Panel>
          <Empty
            title="Nothing logged in these days"
            action={
              <a className="btn" href="#/nutrition?compose=1">
                Log something
              </a>
            }
          >
            What you log shows here, day by day. A food app such as MyFitnessPal, Cronometer, Lose It!, MacroFactor or Yazio can fill it in too: turn on Apple Health in that app, then{' '}
            {hosted ? 'open the healthOS iPhone app, which sends it the next time it syncs.' : <>open the healthOS iPhone app, or import your Health export again from <a href={href('integrations')}>Integrations</a>.</>}
          </Empty>
        </Panel>
      ) : (
        <div className={`stack ${loading ? 'is-refreshing' : ''}`}>
          {error && <Loading error={error} what="all of this range" />}
          {lanes.length > 0 && (
            <ChartPanel title={byWeek ? 'Week by week' : 'Day by day'} note={byWeek && 'An average day in each week'} legend={drawn.some((s) => targets[s.key]) && <Legend items={[{ label: 'Your target', color: 'var(--mark)', kind: 'dash' }]} />} table={tableOf(drawn)}>
              <div>
                {drawn.map((s) => {
                  const whole = finished(s.points, today);
                  const mean = avg(whole);
                  const at = cursor.date ? s.byDay.get(cursor.date) : (mean ?? s.points.at(-1)!.value);
                  const target = targets[s.key];
                  return (
                    <div className="lane" key={s.key}>
                      <div className="lane-words">
                        <h3>{s.name}</h3>
                        <p className="stat">{at === undefined ? <small>Nothing logged</small> : <Amount of={s.key} v={at * perUnit(s.key, units)} u={units} />}</p>
                        <p className="line small quiet">{cursor.date ? dayOf(cursor.date) : mean === null ? 'So far today' : `Average of ${whole.length} logged ${whole.length === 1 ? 'day' : 'days'}`}</p>
                      </div>
                      <BarChart
                        {...axis}
                        points={s.bars}
                        cursor={cursor}
                        format={s.format}
                        tickFormat={tick}
                        goal={target && target / perUnit(s.key, units)}
                        label={`${s.name}, ${byWeek ? 'week by week' : 'day by day'}`}
                        height={124}
                      />
                    </div>
                  );
                })}
              </div>
              {lanes.length > front.length && front.length > 0 && (
                <button type="button" className="btn" aria-expanded={more} onClick={() => setMore(!more)}>
                  {more ? 'Show fewer' : `Show ${lanes.length - front.length} more`}
                </button>
              )}
            </ChartPanel>
          )}
          <div className={hasSplit && shown('nutrition.logged') && !byWeek ? 'split' : 'stack'}>
            {hasSplit && (
              <ChartPanel
                title="Protein, carbs and fat"
                legend={
                  <>
                    {typical.length > 0 && <p className="small quiet">On average {listed(typical)} a day</p>}
                    <Legend items={split.map((s) => ({ label: s.name, color: s.color }))} />
                  </>
                }
                table={tableOf(split)}
              >
                <StackedBars
                  {...axis}
                  rows={datesOf(split).map((date) => ({ date, values: Object.fromEntries(split.flatMap((s) => (s.byDay.has(date) ? [[s.key, s.byDay.get(date)!]] : []))) }))}
                  series={split.map((s) => ({ key: s.key, label: s.name, color: s.color }))}
                  cursor={cursor}
                  format={(v) => `${number(v)} g`}
                  tickFormat={tick}
                  label={`Protein, carbs and fat, ${byWeek ? 'week by week' : 'day by day'}`}
                />
              </ChartPanel>
            )}
            {shown('nutrition.logged') && <DaysLogged data={data} />}
          </div>
          {numbers !== 'none' && shown('nutrition.insights') && (
            <Panel title="What tends to go together" note="That doesn't show that one causes the other">
              {data.insights.length > 0 ? (
                <div className="rows">
                  {data.insights.map((p) => (
                    <Row key={p.id} icon={p.icon} title={p.text} note={p.detail} />
                  ))}
                </div>
              ) : (
                <p className="quiet">
                  Nothing stands out yet. With enough days of both, healthOS looks at caffeine and that night's sleep, and at alcohol and the next morning's heart rate variability.
                </p>
              )}
            </Panel>
          )}
          <WhichApp data={data} />
          <HiddenHere ids={CARDS.filter((c) => c.page === 'nutrition').map((c) => c.id)} />
        </div>
      )}
    </>
  );
}

/**
 * Every day of the range, filled where something was logged: a record, not a streak. Up to a month it's a calendar with
 * the dates in it. Longer, each week is a column with the months above.
 */
function DaysLogged({ data }: { data: NutritionData }) {
  const byDay = new Map(data.days.map((d) => [d.date, d]));
  const count = daysBetween(data.start, data.end) + 1;
  const long = (d: string) => fmtDate(d, { weekday: 'short', month: 'short', day: 'numeric' });
  const across = count > 31;
  const before = (new Date(`${data.start}T00:00:00Z`).getUTCDay() + 6) % 7;
  const cells = Array.from({ length: count }, (_, i) => {
    const date = shiftDate(data.start, i);
    return { date, week: Math.floor((i + before) / 7) + 1, weekday: ((i + before) % 7) + 1, first: date.endsWith('-01'), app: byDay.get(date)?.app };
  });
  return (
    <ChartPanel
      title={`Logged on ${byDay.size} of ${count} days`}
      className="lanes"
      table={{ columns: ['Day', 'Counted from', 'Also logged in'], rows: data.days.map((d) => [long(d.date), d.app, listed(d.otherApps)]) }}
    >
      <div className={`nutrition-days ${across ? 'is-across' : ''}`} role="img" aria-label={`Something was logged on ${byDay.size} of the last ${count} days`}>
        {across
          ? // Every other month of a year: a phone hasn't room for twelve.
            cells
              .filter((c) => c.first)
              .filter((_, i, all) => all.length < 6 || i % 2)
              .map((c) => (
                <b key={c.date} style={{ gridArea: `1 / ${c.week}` }}>
                  {fmtDate(c.date, { month: 'short' })}
                </b>
              ))
          : ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'].map((d) => <b key={d}>{d}</b>)}
        {cells.map((c) => (
          <i key={c.date} data-on={Boolean(c.app)} title={c.app ? `${long(c.date)}, ${c.app}` : long(c.date)} style={{ gridArea: across ? `${c.weekday + 1} / ${c.week}` : `${c.week + 1} / ${c.weekday}` }}>
            {!across && (c.first ? fmtDate(c.date, { month: 'short' }) : Number(c.date.slice(8)))}
          </i>
        ))}
      </div>
    </ChartPanel>
  );
}

/** Food apps copy each other through Apple Health, so one counts for each day. This says which, for days in more than one. */
function WhichApp({ data }: { data: NutritionData }) {
  const save = useAction();
  const apps = [...new Set([...data.apps, ...(data.app ? [data.app] : [])])];
  if (apps.length < 2) return null;
  return (
    <Panel title="Which app counts">
      <div className="nutrition-app">
        <Field label="When two apps have the same day, use" hint="Food apps copy each other's logs, so healthOS counts one a day and never adds them up." error={save.error}>
          <select
            value={data.app ?? ''}
            disabled={save.busy}
            onChange={(e) => {
              const app = e.target.value || null;
              void save.run(async () => {
                await sendJson('PUT', '/settings', { nutritionApp: app });
                notifyDataChanged();
              });
            }}
          >
            <option value="">The one with the most in it</option>
            {apps.map((a) => (
              <option key={a} value={a}>
                {a}
              </option>
            ))}
          </select>
        </Field>
      </div>
    </Panel>
  );
}

// ---------- turning it on ----------

function TurnOn({ refresh }: { refresh: () => void }) {
  const save = useAction();
  return (
    <div className="split">
      <Panel title="Keep track of what you eat and drink">
        <p>Type it, say it, take a photo or look up a barcode. Or bring in the totals from a food app such as MyFitnessPal, Cronometer, Lose It!, MacroFactor or Yazio, through Apple Health.</p>
        <p>You'll see each day's amounts, water and caffeine, how they change, and what tends to go with better or worse sleep.</p>
        <div className="stack-tight">
          <h3 id="nutrition-choose">How much do you want to see?</h3>
          <p className="small quiet">Choosing one turns Nutrition on. You can change it any time in your Profile.</p>
        </div>
        <div className="choices" role="group" aria-labelledby="nutrition-choose">
          {CHOICES.map((c) => (
            <button
              key={c.value}
              type="button"
              className="choice"
              disabled={save.busy}
              onClick={() =>
                save.run(async () => {
                  await sendJson('PUT', '/settings', { nutrition: true, nutritionNumbers: c.value });
                  refresh();
                  notifyDataChanged();
                })
              }
            >
              <span>
                {c.title}
                <small>{c.text}</small>
              </span>
              <span className="push quiet">
                <Icon name="chevron-right" />
              </span>
            </button>
          ))}
        </div>
        <Problem>{save.error}</Problem>
      </Panel>
      <Panel title="It stays yours">
        <div className="rows">
          <Row icon="shield" title="Only you see it" note="Never on the Family board, and never in the admin screens." />
          <Row icon="check" title="Off until you choose" note="Nothing about food is read or kept before that. You can turn it off again, or delete it all." />
          <Row icon="message-square-text" title="McFly sees what you see" note="If you hide calories, Ask McFly never gets them either." />
          <Row icon="nutrition" title="No scores and no targets" note="You can set a target of your own. healthOS never suggests one." />
        </div>
      </Panel>
    </div>
  );
}
