// The Family board: everyone who shares, each against their own usual and never against each other. A line per person,
// and at #/family?member=<id> their last 30 days. Everything here is what the server sends for a person who shares
// (server/family.ts); whether you share is set in Profile, under Sharing.
import { useEffect, useState } from 'react';
import type { FamilyBoard, FamilyCyclePhase, FamilyMember, FamilyReason, Point } from '../../shared/types.ts';
import { NO_USUAL } from '../../shared/usual.ts';
import { BarChart, ChartPanel, type TickFormat, TrendChart } from '../charts/Charts.tsx';
import { type Cursor, stepDigits, useCursor } from '../charts/core.tsx';
import { hourLabel } from '../charts/day.ts';
import { Icon } from '../components/Icon.tsx';
import { initialOf } from '../components/shell/Avatar.tsx';
import { compact, fmt, fmtDate, hoursMinutes, href, notifyDataChanged, relativeDay, sendJson, shiftDate, useApi } from '../lib.ts';
import { signalOf, written } from '../signals.ts';
import '../styles/family.css';
import { Loading, PageTools, Panel, Problem, Tabs, useAction } from '../ui/ui.tsx';

/** Other people's changes don't move your data version, so the board re-reads itself while it's open. */
const REFRESH_MS = 5 * 60_000;

export function Family({ isAdmin, refreshStatus, params }: { isAdmin: boolean; refreshStatus: () => void; params: URLSearchParams }) {
  const { data, error, reload } = useApi<FamilyBoard>('/family');
  useFamilyRefresh(reload);
  const person = params.get('member');
  const ready = Boolean(data);
  // A person's page (or the board again) starts at its top, not where the last one was scrolled to, with their tab in sight.
  useEffect(() => {
    window.scrollTo(0, 0);
    document.querySelector('.tabs [aria-current]')?.scrollIntoView({ block: 'nearest', inline: 'center' });
  }, [person, ready]);

  if (!data) return <Loading error={error} what="the Family board" />;
  if (!data.sharing) return <SharingOff onOn={() => (reload(), refreshStatus())} />;
  const { members, today } = data;
  const stale = <Problem>{error && `Couldn't check for changes. ${error.message}`}</Problem>;

  if (person) {
    const m = members.find((x) => x.id === person);
    return (
      <>
        <PageTools
          tabs={
            <Tabs
              label="People"
              current={person}
              hrefOf={(id) => (id ? memberHref(id) : href('family'))}
              tabs={[{ id: '', label: 'Everyone' }, ...members.map((x) => ({ id: x.id, label: x.isYou ? 'You' : x.name }))]}
            />
          }
        />
        {stale}
        {m ? <Person key={m.id} m={m} today={today} /> : <Panel title="This person isn't on the Family board right now." />}
      </>
    );
  }

  return (
    <>
      {stale}
      <Panel className="family">
        <ul className="rows">
          {members.map((m) => (
            <li key={m.id}>
              <a className="row" href={memberHref(m.id)}>
                <Who m={m} today={today} />
                <Now readings={readingsOf(m).slice(0, 4)} />
                <Icon name="chevron-right" size={16} />
              </a>
            </li>
          ))}
        </ul>
      </Panel>
      {members.length === 1 && (
        <Panel title="No one else is sharing yet">
          <p className="quiet">Other people with an account here show up once they share.</p>
          {isAdmin && (
            <a className="btn" href={href('admin')}>
              Invite someone
            </a>
          )}
        </Panel>
      )}
      <div className="small quiet">
        <p>Each person is compared only with their own last 30 days. A reading outside someone's usual can be a reason to check in with them.</p>
        <p>
          Everyone chooses what they share. <a href="#/profile?tab=sharing">Change what you share</a>
        </p>
      </div>
    </>
  );
}

/**
 * Other people's changes don't move your data version, so a cached board could outlive someone turning
 * sharing off. Re-read it on opening, every few minutes while visible, and on returning to the tab.
 */
function useFamilyRefresh(reload: () => void) {
  useEffect(() => {
    reload();
    const onShow = () => document.visibilityState === 'visible' && reload();
    const t = setInterval(onShow, REFRESH_MS);
    window.addEventListener('focus', onShow);
    document.addEventListener('visibilitychange', onShow);
    return () => {
      clearInterval(t);
      window.removeEventListener('focus', onShow);
      document.removeEventListener('visibilitychange', onShow);
    };
  }, [reload]);
}

const memberHref = (id: string) => `${href('family')}?member=${encodeURIComponent(id)}`;

// ---------- who they are, and how they're doing ----------

const DEVICE: Record<FamilyMember['devices'][number], string> = { whoop: 'WHOOP', watch: 'Apple Watch', iphone: 'iPhone' };
const PHASE: Record<FamilyCyclePhase, string> = { period: 'Period', follicular: 'Follicular phase', luteal: 'Luteal phase' };
const SIGNAL: Record<FamilyReason, string> = { recovery: 'recovery', hrv: 'hrv', resting_hr: 'resting_hr', sleep: 'sleep_hours' };

const capital = (s: string) => (s.startsWith('iPhone') ? s : s.slice(0, 1).toUpperCase() + s.slice(1));
/** "yesterday", "3 days ago", "Dec 12": relativeDay in the middle of a sentence. */
const when = (date: string, today: string) => relativeDay(date, today).replace(/^(Today|Yesterday)$/, (w) => w.toLowerCase());
/** Nothing new from any device, rather than only from the watch or WHOOP. */
const allQuiet = (m: FamilyMember) => m.status === 'quiet' && (m.latestDataDate === null || m.latestDataDate === m.quietSince);

/** The server's status and its reasons as one line. */
function standing(m: FamilyMember) {
  const usual = `${m.isYou ? 'your' : 'their'} usual`;
  // Only a phone measures them, so there's nothing to compare.
  if (m.status === null) return 'Heart readings need a watch or WHOOP';
  if (m.status === 'learning') return NO_USUAL;
  if (m.status === 'good') return `Within ${usual}`;
  if (m.status === 'quiet') return m.quietSince ? `Last ${allQuiet(m) ? '' : 'watch or WHOOP '}data was ${when(m.quietSince, m.today)}` : 'No data yet';
  const names = (rs: FamilyReason[]) => rs.map((r) => signalOf(SIGNAL[r])!.inline).join(' and ');
  const above = names(m.reasons.filter((r) => r === 'resting_hr'));
  const below = names(m.reasons.filter((r) => r !== 'resting_hr'));
  return capital(`${[below && `${below} below`, above && `${above} above`].filter(Boolean).join(' and ')} ${usual}`);
}

/** Their picture, name and how they're doing; under it, what measures them and how fresh that is. */
function Who({ m, today }: { m: FamilyMember; today: string }) {
  const fresh = [m.devices.map((d) => DEVICE[d]).join(' and '), m.latestDataDate && !allQuiet(m) && `last data ${when(m.latestDataDate, m.today)}`].filter(Boolean).join(', ');
  const there = m.today !== today && `It's ${fmtDate(m.today, { weekday: 'long' })} there`;
  return (
    <>
      <Face m={m} />
      <div className="row-text">
        <h2>
          <span>
            {m.name}
            {m.isYou && <span className="quiet"> (you)</span>}
          </span>{' '}
          {m.cyclePhase && <span className="chip">{PHASE[m.cyclePhase]}</span>}{' '}
          {m.demo && (
            <span className="chip" data-tone="quiet">
              Demo data
            </span>
          )}
        </h2>
        <p className={m.reasons.length ? 'is-watch' : undefined}>{standing(m)}</p>
        <small>{capital([fresh, there].filter(Boolean).join('. '))}</small>
      </div>
    </>
  );
}

/** Their photo, or their initial when there's none (or it can't be loaded any more). */
function Face({ m }: { m: FamilyMember }) {
  const [failed, setFailed] = useState(false);
  return (
    <span className="avatar" aria-hidden="true">
      {m.avatar && !failed ? <img src={`/api/family/${encodeURIComponent(m.id)}/avatar.png?v=${m.avatar}`} alt="" onError={() => setFailed(true)} /> : initialOf(m.name)}
    </span>
  );
}

// ---------- their readings ----------

type Reading = {
  name: string;
  write: (v: number) => string;
  tick: TickFormat;
  /** The latest, and what there is to say about it: when it's from if that isn't today, and their usual. */
  value: number | null;
  note: string;
  /** The server gave this one as a reason: it's clearly outside their own usual. */
  outside?: boolean;
  /** The last 30 days. */
  points: Point[];
  /** An amount that grows through the day: bars, and today's is only so far. */
  total?: true;
};

const tick = (suffix = ''): TickFormat => (v, step) => `${(step ?? 0) >= 1000 ? compact(v) : fmt(v, stepDigits(step))}${suffix}`;
/** A reading's one name and way of being written, from src/signals.ts. None of these differ between metric and imperial. */
const as = (id: string) => {
  const s = signalOf(id)!;
  return { name: s.name, write: (v: number) => written(s, v, 'metric') };
};

/** The board shows the first four; a person's page charts every one that has data. */
function readingsOf(m: FamilyMember): Reading[] {
  const { sleep, steps, history: h } = m;
  const say = (...parts: (string | false | undefined)[]) => capital(parts.filter(Boolean).join(', '));
  const older = (at: { date: string }) => at.date !== m.today && when(at.date, m.today);
  /** Now, else the last one in the 30 days, with its day. */
  const level = (id: string, now: { value: number; date: string; usual: number | null } | null, points: Point[], reason: FamilyReason): Reading => {
    const at = now ?? points.at(-1);
    const { name, write } = as(id);
    return {
      name,
      write,
      tick: tick(id === 'recovery' ? '%' : ''),
      value: at?.value ?? null,
      note: say(at && older(at), now?.usual != null && `usual ${write(now.usual)}`),
      outside: m.reasons.includes(reason),
      points,
    };
  };
  const recovery = m.readiness ? m.readiness.kind === 'recovery' : h.readiness ? h.readiness.kind === 'recovery' : m.devices.includes('whoop');
  const load = h.load?.points.at(-1);
  return [
    {
      ...as('sleep_hours'),
      // A phone only knows the time in bed. The nights it filled in for a watch are left out of the 30 days.
      name: h.sleep.inBed ? 'Time in bed' : 'Sleep',
      tick: tick('h'),
      value: sleep?.hours ?? null,
      note: sleep
        ? // Sleep is dated by the morning you woke: yesterday's means last night's hasn't synced yet.
          say(sleep.date !== m.today && 'the night before last', sleep.inBed ? `${h.sleep.inBed ? '' : 'in bed, '}from the iPhone` : sleep.usual !== null && `usual ${hoursMinutes(sleep.usual)}`)
        : 'None for last night',
      outside: m.reasons.includes('sleep'),
      points: h.sleep.points,
    },
    level(recovery ? 'recovery' : 'hrv', m.readiness, h.readiness?.points ?? [], recovery ? 'recovery' : 'hrv'),
    level('resting_hr', m.restingHr, h.restingHr, 'resting_hr'),
    {
      ...as('steps'),
      tick: tick(),
      value: steps?.value ?? null,
      note: !steps ? 'None yet today' : steps.source === 'whoop' ? 'So far today, since waking' : steps.asOfHour === null ? 'So far today' : `So far, by ${hourLabel(steps.asOfHour + 1)}${steps.usualByNow === null ? '' : `, usually about ${fmt(Math.round(steps.usualByNow / 100) * 100)}`}`,
      points: h.steps,
      total: true,
    },
    ...(h.load && load
      ? [
          {
            ...(h.load.kind === 'strain' ? as('strain') : { name: 'Active energy', write: (v: number) => `${fmt(v)} kcal` }),
            tick: tick(),
            value: load.value,
            note: load.date === m.today ? 'So far today' : capital(when(load.date, m.today)),
            points: h.load.points,
            total: true as const,
          },
        ]
      : []),
  ];
}

/** The board's four, each in its own column. One with nothing in the 30 days keeps its place, and says nothing. */
function Now({ readings }: { readings: Reading[] }) {
  const known = (r: Reading) => r.value !== null || r.points.length > 0;
  if (!readings.some(known)) return null;
  return (
    <dl>
      {readings.map((r) => (
        <div key={r.name}>
          {known(r) && (
            <>
              <dt className="small quiet">{r.name}</dt>
              <dd className={`strong nums${r.outside ? ' is-watch' : ''}`}>{r.value === null ? '—' : r.write(r.value)}</dd>
              <dd className="small quiet">{r.note}</dd>
            </>
          )}
        </div>
      ))}
    </dl>
  );
}

// ---------- one person ----------

function Person({ m, today }: { m: FamilyMember; today: string }) {
  const cursor = useCursor();
  const lanes = readingsOf(m).filter((r) => r.points.length);
  const days = [...new Set(lanes.flatMap((r) => r.points.map((p) => p.date)))].sort();
  const lastLine = lanes.findLast((r) => !r.total);
  return (
    <>
      <div className="family">
        <div className="row">
          <Who m={m} today={today} />
        </div>
      </div>
      {lanes.length ? (
        <ChartPanel
          title="Last 30 days"
          table={{
            columns: ['Day', ...lanes.map((r) => r.name)],
            rows: days.map((d) => [
              fmtDate(d, { weekday: 'short', month: 'short', day: 'numeric' }),
              ...lanes.map((r) => {
                const p = r.points.find((x) => x.date === d);
                return p && `${r.write(p.value)}${r.total && d === m.today ? ' so far' : ''}`;
              }),
            ]),
          }}
        >
          {lanes.map((r) => (
            <Lane key={r.name} r={r} today={m.today} cursor={cursor} xLabels={r === lastLine} />
          ))}
        </ChartPanel>
      ) : (
        <Panel title="Nothing recorded in the last 30 days" />
      )}
      <p className="small quiet">
        {m.isYou ? 'This is what the others on the board can see. ' : `Only what ${m.name} shares is here. `}
        {[m.sleep, m.readiness, m.restingHr].some((r) => r && r.usual !== null) && `Usual is ${m.isYou ? 'your' : 'their'} own average over the 30 days before. `}
        {m.isYou && <a href={href('home')}>Open your full dashboard</a>}
      </p>
    </>
  );
}

/** One reading over the 30 days, its words beside its chart. Pointing at a day in any of them reads that day in all. */
function Lane({ r, today, cursor, xLabels }: { r: Reading; today: string; cursor: Cursor; xLabels: boolean }) {
  const day = cursor.date;
  const value = day ? (r.points.find((p) => p.date === day)?.value ?? null) : r.value;
  const chart = { points: r.points, format: r.write, tickFormat: r.tick, label: `${r.name}, last 30 days`, from: shiftDate(today, -29), to: today, cursor };
  return (
    <section className="family-lane">
      <div>
        <h3>{r.name}</h3>
        <p className={`stat${r.outside && !day ? ' is-watch' : ''}`}>{value === null ? '—' : r.write(value)}</p>
        <p className="small quiet">{!day ? r.note : r.total && day === today ? 'So far today' : fmtDate(day, { weekday: 'short', month: 'short', day: 'numeric' })}</p>
      </div>
      {r.total ? <BarChart {...chart} height={120} partial={today} /> : <TrendChart {...chart} height={xLabels ? 112 : 98} xLabels={xLabels} />}
    </section>
  );
}

// ---------- sharing ----------

/** Turned off somewhere else (another tab, the iPhone app) while this page was open. */
function SharingOff({ onOn }: { onOn: () => void }) {
  const save = useAction();
  return (
    <Panel title="Family is off">
      <p className="quiet">You don't see anyone, and nobody sees you.</p>
      <p className="quiet">
        Everyone who shares sees each other's sleep last night, recovery or heart rate variability, steps today, resting heart rate and training load, the last 30 days of each, and how they compare with their usual.
      </p>
      <button
        type="button"
        className="btn btn-primary"
        disabled={save.busy}
        onClick={() =>
          save.run(async () => {
            await sendJson('PUT', '/settings', { familySharing: true });
            notifyDataChanged();
            onOn();
          })
        }
      >
        Turn on sharing
      </button>
      <Problem>{save.error}</Problem>
    </Panel>
  );
}
