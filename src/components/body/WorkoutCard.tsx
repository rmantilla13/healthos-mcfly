// One workout's details: its own figures, the last few sessions of the same sport, and a few general suggestions.
// Every figure is the workout's own, as Apple Health or WHOOP recorded it; pace and speed are its duration divided by
// its distance. Only the average and highest heart rate are recorded, so there's no trace or time in zones to show.
// The suggestions come from plain rules (shared/workouts.ts) and their ticks stay in this browser.
import { useState } from 'react';
import type { Workout } from '../../../shared/types.ts';
import {
  TICKS_KEY,
  barMetric,
  distanceIn,
  formatPace,
  num,
  paceOf,
  readTicks,
  recentSessions,
  recoverySuggestions,
  sportKind,
  suggestionsApply,
  tickKey,
  writeTicks,
} from '../../../shared/workouts.ts';
import { BarChart, ChartPanel } from '../../charts/Charts.tsx';
import { clock, duration, fmt, fmtDate, longDate, useApi, useUnits } from '../../lib.ts';
import { Loading, Sheet, Unit } from '../../ui/ui.tsx';

/** How far back to look for the sport's earlier sessions. */
const DAYS = 90;
const SOURCE: Record<string, string> = { apple: 'Apple Health', whoop: 'WHOOP', noop: 'NOOP', 'apple+whoop': 'Apple Health and WHOOP', 'apple+noop': 'Apple Health and NOOP' };

export function WorkoutSheet({ w, userId, onClose }: { w: Workout; userId: string; onClose: () => void }) {
  const units = useUnits();
  const { data: list, error } = useApi<Workout[]>(`/workouts?days=${DAYS}&date=${w.date}`);
  const metres = num(w.distance_m);
  const minutes = num(w.duration_min);
  const dist = metres === null ? null : distanceIn(metres, units, sportKind(w.sport));
  const pace = paceOf(w, units);
  const [avg, max, kcal, strain, effort] = [w.avg_hr, w.max_hr, w.energy_kcal, w.strain, w.effort].map(num);
  const stats = [
    dist && ['Distance', fmt(dist.value, dist.digits), dist.unit],
    minutes && ['Duration', duration(minutes)],
    pace && [pace.kind === 'speed' ? 'Average speed' : 'Average pace', ...formatPace(pace, fmt).split(/ (.+)/)],
    avg && ['Average heart rate', fmt(avg), 'bpm'],
    max && ['Highest heart rate', fmt(max), 'bpm'],
    kcal && ['Energy', fmt(kcal), 'kcal'],
    strain && ['Strain', fmt(strain, 1), 'of 21'],
    // Apple Health's score: the person's own rating, else Apple Watch's estimate.
    effort && ['Effort', fmt(effort), 'of 10'],
  ].filter((s) => !!s);

  return (
    <Sheet title={w.sport} onClose={onClose}>
      <p className="quiet">
        {longDate(w.date)}, {clock(w.start)} to {clock(w.end)}. From {SOURCE[w.source] ?? 'demo data'}.
      </p>
      <dl className="stats">
        {stats.map(([name, value, unit]) => (
          <div key={name}>
            <dt>{name}</dt>
            <dd className="stat">
              {value}<Unit>{unit}</Unit>
            </dd>
          </div>
        ))}
      </dl>
      {list ? <Sessions w={w} list={list} /> : <Loading error={error} what="your other workouts" />}
      {suggestionsApply(w, Date.now()) && <Suggestions w={w} storageKey={tickKey(userId, w.id, w.date)} />}
    </Sheet>
  );
}

/** The same sport's last few sessions, this one last: their distance when most have one, otherwise their time. */
function Sessions({ w, list }: { w: Workout; list: Workout[] }) {
  const units = useUnits();
  const kind = sportKind(w.sport);
  const sport = w.sport.toLowerCase();
  const sessions = recentSessions(list, w);
  if (sessions.length < 2) return <p className="quiet">No other {sport} sessions in the {DAYS} days before to compare with.</p>;
  const far = barMetric(sessions, w) === 'distance';
  const unit = distanceIn(1000, units, kind).unit;
  const format = far ? (v: number) => `${fmt(v, v >= 100 ? 0 : 1)} ${unit}` : duration;
  const byDay = new Map<string, number>();
  for (const s of sessions) byDay.set(s.date, (byDay.get(s.date) ?? 0) + ((far ? distanceIn(num(s.distance_m) ?? 0, units, kind).value : num(s.duration_min)) ?? 0));
  const points = [...byDay].map(([date, value]) => ({ date, value }));
  const title = far ? 'Distance' : 'Time';
  return (
    <ChartPanel
      className="bare"
      title={title}
      note={`Your last ${sessions.length} ${sport} sessions, by day`}
      table={{ columns: ['Day', title], rows: points.map((p) => [fmtDate(p.date, { weekday: 'short', month: 'short', day: 'numeric' }), format(p.value)]) }}
    >
      <BarChart points={points} format={format} tickFormat={far ? (v) => fmt(v) : duration} height={160} label={`${title} of your last ${sessions.length} ${sport} sessions`} />
    </ChartPanel>
  );
}

function loadTicks(key: string): string[] {
  try {
    return readTicks(localStorage.getItem(TICKS_KEY), key);
  } catch {
    return [];
  }
}

function saveTicks(key: string, ids: string[]) {
  try {
    localStorage.setItem(TICKS_KEY, writeTicks(localStorage.getItem(TICKS_KEY), key, ids, Date.now()));
  } catch {
    // Storage blocked or full: the ticks still work, for as long as the page is open.
  }
}

/** For a session that ended in the last 18 hours: for an older one they'd be beside the point. */
function Suggestions({ w, storageKey }: { w: Workout; storageKey: string }) {
  const [ticked, setTicked] = useState(() => loadTicks(storageKey));
  const toggle = (id: string, on: boolean) => {
    const next = on ? [...ticked, id] : ticked.filter((x) => x !== id);
    setTicked(next);
    saveTicks(storageKey, next);
  };
  return (
    <section>
      <h3>General suggestions</h3>
      <p className="small quiet">Common ideas after a session like this, not personal or medical advice.</p>
      <div className="rows">
        {recoverySuggestions(w).map((s) => (
          <label key={s.id} className="row">
            <input type="checkbox" checked={ticked.includes(s.id)} onChange={(e) => toggle(s.id, e.target.checked)} />
            <span className="row-text">
              <span>{s.text}</span>
              <small>{s.why}</small>
            </span>
          </label>
        ))}
      </div>
    </section>
  );
}
