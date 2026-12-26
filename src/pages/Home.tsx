// Home: the day in a sentence, then every reading against your own usual, beside the body it was taken from. A
// reading, or its point on the body, opens what it means. Under them, today's food and journal, and the extras a
// person turned on in "Choose what Home shows".
import { useCallback, useMemo, useRef, useState } from 'react';
import type { JournalData } from '../../shared/journal.ts';
import type { MetricKey } from '../../shared/metrics.ts';
import type { FoodLog, Settings, Status, Summary, SyncResult, WeekSummary } from '../../shared/types.ts';
import { BodyMap, figureOf, showsBody } from '../body/BodyMap.tsx';
import { Icon } from '../components/Icon.tsx';
import { Timeline } from '../components/home/Timeline.tsx';
import { MetricSheet } from '../components/MetricSheet.tsx';
import { EditWidgets } from '../components/shell/EditWidgets.tsx';
import { clock, clockTime, daysBetween, duration, fmt, fmtDate, hoursMinutes, href, isWater, localDay, notifyDataChanged, relativeDay, sendJson, useApi, useCardShown, useUnits } from '../lib.ts';
import { type Reading, SIGNALS, type Signal, TEMPERATURES, pointOf, sayDay, signalOf, unitOf, useReadings } from '../signals.ts';
import { UsualChip, UsualStrip, toneOf } from '../ui/Usual.tsx';
import { Loading, Notice, Panel, Problem, Row, Unit, useAction } from '../ui/ui.tsx';
import '../styles/home.css';

/** Without a WHOOP there's no strain, so the energy burned stands in for it. */
const ENERGY: Signal = { ...signalOf('strain')!, name: 'Active energy', inline: 'active energy', metrics: ['active_energy'], sheet: 'active_energy', unit: 'kcal', write: (v) => fmt(v) };
const HOME = [...SIGNALS.filter((s) => s.card), ENERGY, ...TEMPERATURES];

export function Home({ date, status }: { date: string | null; setDate: (d: string | null) => void; status: Status | undefined }) {
  const units = useUnits();
  const shown = useCardShown();
  const today = localDay();
  const day = date ?? today;
  const daily = useReadings(HOME, { days: 30, day, date, today });
  const rest = useApi<Summary>(`/summary${date ? `?date=${date}` : ''}`);
  // A day arrives whole: until it has, the one before stays up as it was, dimmed. Without its summary it's just the readings.
  const kept = useRef({ day, all: daily.readings, summary: rest.data });
  if (daily.current && (rest.current || rest.error)) {
    kept.current = { day, all: daily.readings, summary: rest.current ? rest.data : kept.current.day === day ? kept.current.summary : undefined };
  }
  const { all, summary } = kept.current;
  const past = kept.current.day !== today;
  const [open, setOpen] = useState<MetricKey | null>(null);
  const [lit, setLit] = useState<string | null>(null);
  const [editing, setEditing] = useState(false);
  /** While a moment is picked on the timeline, the body's heart keeps its pace. */
  const [bpm, setBpm] = useState<number | null>(null);

  const readings = useMemo(() => {
    const strain = all?.some((r) => r.metric === 'strain');
    // A temperature shows only on a day it's outside the usual: without it, the sentence would call that day a usual one.
    const temperature = all?.find((r) => !r.signal.card && isOut(r));
    const mine = (all ?? []).filter((r) => (r.signal.card ? shown(r.signal.card) && !(strain && r.signal === ENERGY) : r === temperature));
    // What's outside the usual comes first; the rest keep their order.
    return mine.sort((a, b) => Number(isOut(b)) - Number(isOut(a)));
  }, [all, shown]);
  const points = useMemo(() => readings.map((r) => pointOf(r.signal, r, units)), [readings, units]);
  const show = useCallback((id: string) => {
    const signal = readings.find((r) => r.signal.id === id)?.signal;
    if (signal?.sheet) setOpen(signal.sheet);
    else if (signal) location.hash = `#/body?about=${signal.id}`;
  }, [readings]);

  if (!all || (daily.error && kept.current.day !== day)) return <Loading error={daily.error} what="your readings" />;
  const wanted = HOME.some((s) => s.card && shown(s.card));
  const latest = (id: string) => all.find((r) => r.signal.id === id)?.latest.value;
  const week = shown('home.week') ? summary?.week : undefined;
  // Beside the week's own figures, only what they don't already say: these look back seven days, so the two could disagree.
  const insights = shown('home.insights') ? summary?.insights.filter((i) => !week || !['sleep', 'rhr', 'hrv', 'steps'].includes(i.id)) : undefined;
  return (
    <div className={`stack${daily.loading || rest.loading ? ' is-refreshing' : ''}`}>
      {wanted && <Say readings={readings} past={past} />}
      {summary?.flags?.map((f) => (
        <Notice key={f.id} tone={f.tone === 'caution' ? 'watch' : undefined} icon="heart" action={<a className="btn btn-small" href={href(f.page)}>Open Vitals</a>}>
          <strong className="strong">{f.title}.</strong> {f.text}
        </Notice>
      ))}
      {wanted && readings.length > 0 && (
        <div className="home-day">
          <Readings readings={readings} today={today} lit={lit} onPoint={setLit} onOpen={show} />
          {showsBody(status?.settings) && <BodyMap variant={figureOf(status?.settings)} points={points} lit={lit} onPoint={setLit} onChoose={show} bpm={bpm ?? latest('resting_hr')} breaths={latest('resp_rate')} />}
        </div>
      )}
      <div className="cols home-log">
        {status && shown('home.nutrition') && <Food key={`food${day}`} settings={status.settings} day={day} today={today} />}
        {shown('home.journal') && <Checkin key={`journal${day}`} day={day} today={today} />}
      </div>
      {summary && shown('home.timeline') && <Timeline key={summary.timeline.date} timeline={summary.timeline} day={kept.current.day} today={today} onHeart={setBpm} />}
      {rest.error && !summary && <Loading error={rest.error} what="the rest of this day" />}
      {(week || insights) && (
        <Panel title={week ? 'This week' : 'Lately'} note={week && `${span(week)}, next to the same days last week`}>
          {week && <WeekFigures week={week} today={today} />}
          {insights && (
            <div className="rows">
              {insights.map((i) => (
                <Row key={i.id} icon={i.icon} title={i.text} note={daysBetween(i.date, day) > 1 && `As of ${fmtDate(i.date)}`} href={href(i.page)} />
              ))}
            </div>
          )}
          {!week && insights?.length === 0 && <p className="quiet">This fills in after a week or two of readings.</p>}
        </Panel>
      )}
      <div className="line">
        {status?.whoop.connected && <Sync status={status} />}
        {status && (
          <button type="button" className="btn btn-plain push" onClick={() => setEditing(true)}>
            Choose what Home shows
          </button>
        )}
      </div>
      {open && <MetricSheet metric={open} date={date} onClose={() => setOpen(null)} />}
      {editing && status && <EditWidgets status={status} reload={notifyDataChanged} onClose={() => setEditing(false)} />}
    </div>
  );
}

/** Taken that day, and outside the usual: an older reading says when it's from instead. */
const isOut = (r: Reading) => r.age === 0 && toneOf(r.at) !== undefined;

function Say({ readings, past }: { readings: Reading[]; past: boolean }) {
  const [first, ...rest] = sayDay(readings, useUnits(), past).split(/(?<=\.) /);
  return (
    <h2 className="home-say">
      {first} <span className="quiet">{rest.join(' ')}</span>
    </h2>
  );
}

/** One row per reading, and one column down them all: your usual. What's different stands outside it. */
function Readings({ readings, today, lit, onPoint, onOpen }: { readings: Reading[]; today: string; lit: string | null; onPoint: (id: string | null) => void; onOpen: (id: string) => void }) {
  const units = useUnits();
  return (
    <section className="panel readings" aria-labelledby="readings">
      <ul>
        <li className="readings-usual" aria-hidden="true" />
        <li className="readings-head">
          <h2 id="readings">Your readings</h2>
          <p className="small" aria-hidden="true">
            <span className="quiet">Lower</span>
            <span className="strong">Your usual</span>
            <span className="quiet">Higher</span>
          </p>
        </li>
        {readings.map(({ signal, latest, points, at, age, soFar }) => (
          <li key={signal.name} className="reading" data-lit={signal.id === lit || undefined} onPointerEnter={() => onPoint(signal.id)} onPointerLeave={() => onPoint(null)}>
            <div>
              <h3>
                <button type="button" onClick={() => onOpen(signal.id)} onFocus={() => onPoint(signal.id)} onBlur={() => onPoint(null)}>
                  {signal.name}
                </button>
              </h3>
              {soFar ? <small className="quiet">So far today</small> : age ? <small className="quiet">{relativeDay(latest.date, today)}</small> : <UsualChip at={at} normal={latest.normal} />}
            </div>
            <p className="stat">
              {signal.write(latest.value, units)}<Unit>{unitOf(signal, units)}</Unit>
            </p>
            {!soFar && <UsualStrip point={latest} past={points.slice(0, -1)} format={(v) => signal.write(v, units)} old={age > 0} />}
            <Icon name="chevron-right" size={16} />
          </li>
        ))}
      </ul>
      <p className="small quiet">Each small line is one of the 30 days before. Your usual is where most of them fall.</p>
    </section>
  );
}

/** Keeps a line's place until what it says has loaded. */
const WAITING = '\u00a0';
const UNREAD = "Couldn't be loaded";

/** What was logged that day, and the way to log more. No calories for people who chose not to see them. */
function Food({ settings, day, today }: { settings: Settings; day: string; today: string }) {
  const back = daysBetween(day, today);
  // The log goes back a month.
  const { data, error } = useApi<FoodLog>(settings.nutrition && back < 31 ? `/nutrition/log?days=${back + 1}` : null);
  const entries = data?.entries.filter((e) => e.date === day) ?? [];
  const kcal = settings.nutritionNumbers === 'all' ? entries.reduce((a, e) => a + (e.values.energy_kcal ?? 0), 0) : 0;
  const when = back === 0 ? 'today' : 'that day';
  const food = entries.filter((e) => !isWater(e)).length;
  const said = food ? `${food} ${food === 1 ? 'entry' : 'entries'} ${when}${kcal ? `, ${fmt(kcal)} kcal` : ''}` : entries.length ? `Only water ${when}` : `Nothing logged ${when}`;
  return (
    <Row
      icon="nutrition"
      title="Nutrition"
      note={!settings.nutrition ? 'Keep track of what you eat and drink.' : back >= 31 ? 'The log here goes back a month' : data ? said : error ? UNREAD : WAITING}
    >
      <a className="btn" href={settings.nutrition && !back ? '#/nutrition?compose=1' : href('nutrition')}>
        {!settings.nutrition ? 'Set it up' : back ? 'Open Nutrition' : 'Log food'}
      </a>
    </Row>
  );
}

/** The day's journal. What was written stays on the Journal page: this only says that it was. */
function Checkin({ day, today }: { day: string; today: string }) {
  const past = day !== today;
  const { data, error } = useApi<JournalData>(`/journal?days=${daysBetween(day, today) + 1}`);
  const latest = data?.entries.find((e) => e.date === day);
  const none = past ? 'Nothing written that day' : 'How are you feeling today?';
  return (
    <Row icon="journal" title="Journal" note={latest ? `Written at ${clockTime(latest.time)}` : data ? none : error ? UNREAD : WAITING}>
      <a className="btn" href={past ? '#/journal' : '#/journal?new=1'}>
        {past ? 'Open Journal' : latest ? 'Write more' : 'Write a check-in'}
      </a>
    </Row>
  );
}

const span = (w: WeekSummary) => [...new Set([w.start, w.end])].map((d) => fmtDate(d, { weekday: 'long' })).join(' to ');
/** Monday to the day shown, each figure next to the same days of the week before. */
function WeekFigures({ week, today }: { week: WeekSummary; today: string }) {
  const { sleep, steps, workouts, hrv, restingHr, recovery } = week;
  /** Null without a week before; changes too small to mean anything say so. */
  const change = (now: number, before: number | null, small: number, write: (v: number) => string, more: string, less: string) => {
    if (before === null) return null;
    const by = now - before;
    return Math.abs(by) < small ? 'about the same' : `${write(Math.abs(by))} ${by > 0 ? more : less}`;
  };
  const percent = (of: number | null) => (v: number) => `${Math.round((v / of!) * 100)}%`;
  const figures = [
    sleep.avg !== null && { name: 'Sleep a night', value: hoursMinutes(sleep.avg), notes: [change(sleep.avg, sleep.prev, 5 / 60, hoursMinutes, 'more', 'less')] },
    steps.avg !== null && {
      name: 'Steps a day',
      value: fmt(steps.avg),
      notes: [change(steps.avg, steps.prev, (steps.prev ?? 0) * 0.05, percent(steps.prev), 'more', 'fewer'), week.end === today && 'up to yesterday', steps.goalDays > 0 && `goal met on ${steps.goalDays} of ${steps.daysWithData} days`],
    },
    { name: 'Workouts', value: fmt(workouts.count), notes: [workouts.count > 0 && `${duration(workouts.minutes)} in all`] },
    restingHr.avg !== null && { name: 'Resting heart rate', value: fmt(restingHr.avg), unit: 'bpm', notes: [change(restingHr.avg, restingHr.prev, 1, (v) => `${fmt(v, 1)} bpm`, 'higher', 'lower')] },
    hrv.avg !== null && { name: 'Heart rate variability', value: fmt(hrv.avg), unit: 'ms', notes: [change(hrv.avg, hrv.prev, (hrv.prev ?? 0) * 0.03, percent(hrv.prev), 'higher', 'lower')] },
    recovery.avg !== null && { name: 'Recovery', value: fmt(recovery.avg), unit: '%', notes: [change(recovery.avg, recovery.prev, 3, (v) => `${fmt(v)} points`, 'higher', 'lower')] },
  ].filter((f) => f !== false);
  return (
    <dl className="stats">
      {figures.map((f) => (
        <div key={f.name}>
          <dt>{f.name}</dt>
          <dd className="stat">
            {f.value}<Unit>{f.unit}</Unit>
          </dd>
          {f.notes.filter(Boolean).map((n, i) => (
            <dd key={i}>{n}</dd>
          ))}
        </div>
      ))}
    </dl>
  );
}

/** When WHOOP last synced, and a way to sync it now. The iPhone sends its readings by itself. */
function Sync({ status }: { status: Status }) {
  const { syncing, lastSync, lastError } = status.whoop;
  const sync = useAction();
  const minutes = lastSync ? Math.max(0, Math.round((Date.now() - Date.parse(lastSync)) / 60_000)) : null;
  const ago = minutes === null ? null : minutes < 1 ? 'just now' : minutes < 60 ? `${minutes} min ago` : minutes < 24 * 60 ? `${Math.round(minutes / 60)}h ago` : `on ${fmtDate(lastSync!.slice(0, 10))}, ${clock(lastSync!)}`;
  return (
    <>
      <span className="small quiet" role="status">
        {syncing || sync.busy ? 'Syncing WHOOP…' : ago ? `WHOOP synced ${ago}` : "WHOOP hasn't synced yet"}
      </span>
      <button type="button" className="btn btn-plain btn-small" disabled={syncing || sync.busy} onClick={() => sync.run(() => sendJson<SyncResult>('POST', '/sync')).then(notifyDataChanged)}>
        Sync now
      </button>
      <Problem>{sync.error ?? lastError}</Problem>
    </>
  );
}
