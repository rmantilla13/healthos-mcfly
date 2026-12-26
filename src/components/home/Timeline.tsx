// A day from midnight to midnight. Pick a moment and it says what was going on then: that hour's heart rate, and the
// steps and energy by then. The maths is in charts/scrub.ts; every figure is a real reading, and says which hour it covers.
import { useEffect, useRef, useState } from 'react';
import type { DayData, Summary, TimelineEvent } from '../../../shared/types.ts';
import { hourLabel } from '../../charts/day.ts';
import { DAY_MINUTES, type HeartAt, type TotalAt, clockOf, eventSpan, momentAt, scrubMax } from '../../charts/scrub.ts';
import { clock, clockTime, fmt, fmtDate, useApi } from '../../lib.ts';
import { Panel, Unit } from '../../ui/ui.tsx';

const COLOR: Record<TimelineEvent['kind'], string> = { sleep: 'var(--accent)', nap: 'var(--accent)', workout: 'var(--data-2)', mindful: 'var(--data-3)' };
const doing = (e: TimelineEvent) => (e.kind === 'sleep' ? 'Asleep' : e.kind === 'nap' ? 'Napping' : e.title);
const across = (minute: number) => `${(minute / DAY_MINUTES) * 100}%`;
const minuteNow = () => new Date().getHours() * 60 + new Date().getMinutes();

/** Which hour a heart rate is the average of, or what comes after "None". */
function heartWords(h: HeartAt, isToday: boolean) {
  if (h.kind === 'reading') return h.partial ? `average since ${hourLabel(h.hour)}` : `average, ${hourLabel(h.hour)} to ${hourLabel(h.hour + 1)}`;
  if (h.kind === 'pending') return 'synced yet for this hour';
  if (h.kind === 'none') return `from ${hourLabel(h.hour)} to ${hourLabel(h.hour + 1)}`;
  return isToday ? 'yet today' : 'that day';
}
function totalWords(t: TotalAt, isToday: boolean) {
  if (t.kind === 'empty') return isToday ? 'yet today' : 'that day';
  if (t.kind === 'so-far') return 'so far today';
  return `${t.at === 24 ? 'in the whole day' : `by ${hourLabel(t.at)}`}${t.typical === null ? '' : `, usually ${fmt(t.typical)}`}`;
}

export function Timeline({ timeline, day: shown, today, onHeart }: { timeline: Summary['timeline']; day: string; today: string; onHeart: (bpm: number | null) => void }) {
  const isToday = timeline.date === today;
  const slider = useRef<HTMLInputElement>(null);
  const [now, setNow] = useState(minuteNow);
  useEffect(() => {
    if (!isToday) return;
    // Not while it has focus: a screen reader would read out the new time every minute.
    const t = setInterval(() => document.activeElement !== slider.current && setNow(minuteNow()), 60_000);
    return () => clearInterval(t);
  }, [isToday]);

  const { data } = useApi<DayData>(`/day?metrics=heart_rate,steps,active_energy${isToday ? '' : `&date=${timeline.date}`}`);
  const day = data?.date === timeline.date ? data : undefined;
  const max = scrubMax(isToday, now, day?.asOf ?? null);
  /** The minute picked; null is now, or the end of a day that's over. */
  const [picked, setPicked] = useState<number | null>(null);
  const live = picked === null;
  const minute = live ? max : Math.min(picked, max);
  const { events, heart, steps, energy } = momentAt(day, timeline.events, timeline.date, minute, live);

  // The body's heart keeps the pace of the hour picked.
  const bpm = !live && heart?.kind === 'reading' ? heart.avg : null;
  useEffect(() => onHeart(bpm), [bpm, onHeart]);
  useEffect(() => () => onHeart(null), [onHeart]);

  // The day's own step count, when the hours don't add up to it (WHOOP sends no hours).
  const total = day?.metrics.steps?.total;
  const hourSteps = day?.metrics.steps?.hours.reduce<number>((a, v) => a + (v ?? 0), 0) ?? 0;
  const apart = total && total.value > hourSteps * 1.01 + 1;

  const when = live ? (isToday ? 'Now' : 'End of the day') : clockTime(clockOf(minute));
  const what = events.length ? events.map(doing).join(' and ') : 'Nothing logged';
  const stats = [
    heart && { name: 'Heart rate', value: heart.kind === 'reading' ? heart.avg : null, unit: 'bpm', note: heartWords(heart, isToday) },
    // Each hour is rounded, so at the end the day's own count stands: it's the one every other page shows.
    steps && { name: 'Steps', value: steps.kind === 'empty' ? null : live && total && !apart ? total.value : steps.value, unit: '', note: totalWords(steps, isToday) },
    energy && { name: 'Active energy', value: energy.kind === 'empty' ? null : energy.value, unit: 'kcal', note: totalWords(energy, isToday) },
  ].filter((s) => s !== undefined);

  return (
    <Panel
      title="Timeline"
      // The latest day with anything on it, when the one shown has nothing.
      note={timeline.date !== shown && fmtDate(timeline.date, { weekday: 'long', month: 'long', day: 'numeric' })}
      action={
        !live && (
          <button
            type="button"
            className="btn btn-small"
            onClick={() => {
              setPicked(null);
              slider.current?.focus();
            }}
          >
            {isToday ? 'Back to now' : 'Back to the end'}
          </button>
        )
      }
    >
      <p className="line">
        <span className="strong nums">{when}</span>
        <span>{what}</span>
      </p>
      {stats.length > 0 && (
        <dl className="stats">
          {stats.map((s) => (
            <div key={s.name}>
              <dt>{s.name}</dt>
              <dd className="stat">
                {s.value === null ? 'None' : <>{fmt(s.value)}<Unit>{s.unit}</Unit></>}
              </dd>
              <dd>{s.note}</dd>
            </div>
          ))}
        </dl>
      )}
      <div className="day-track">
        {timeline.events.map((e) => {
          const { from, drawnTo } = eventSpan(e, timeline.date);
          return <i key={e.id} style={{ left: across(from), width: across(drawnTo - from), background: COLOR[e.kind] }} />;
        })}
        <input
          ref={slider}
          type="range"
          min={0}
          max={max}
          step={5}
          value={minute}
          style={{ '--to': across(max) } as React.CSSProperties}
          aria-label="Time of day"
          aria-valuetext={`${when}. ${what}. ${stats.map((s) => `${s.name}: ${s.value === null ? 'none' : `${fmt(s.value)} ${s.unit}`} ${s.note}`).join('. ')}`}
          onChange={(e) => setPicked(e.target.valueAsNumber >= max - 4 ? null : e.target.valueAsNumber)}
        />
        {[0, 6, 12, 18, 24].map((h) => (
          <small key={h} style={{ left: across(h * 60) }}>
            {hourLabel(h)}
          </small>
        ))}
      </div>
      {timeline.events.length > 0 && (
        <ul className="legend">
          {timeline.events.map((e) => (
            <li key={e.id}>
              <button type="button" onClick={() => setPicked(Math.min(max, Math.round((eventSpan(e, timeline.date).from + eventSpan(e, timeline.date).to) / 2)))}>
                <i style={{ background: COLOR[e.kind] }} />
                {e.title}, {clock(e.start)} to {clock(e.end)}
                {e.detail && ` (${e.detail})`}
              </button>
            </li>
          ))}
        </ul>
      )}
      {steps && apart && (
        <p className="small quiet">
          {total.source === 'whoop' ? `Steps by the hour are from your iPhone or Apple Watch. WHOOP counted ${fmt(total.value)} for the day.` : `The hours here add up to ${fmt(hourSteps)} steps. The day's count is ${fmt(total.value)}.`}
        </p>
      )}
    </Panel>
  );
}
