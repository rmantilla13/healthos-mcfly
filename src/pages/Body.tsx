// Body: the 3D body as a map of what's measured. Each point is where a reading is taken, or the part of you it's
// about; choosing one turns the body to it and says how it's measured, what can move it and when to talk to a doctor.
// Movement, and the measurements you take yourself, have their own tabs.
import { type ReactNode, useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { flushSync } from 'react-dom';
import type { LabsData } from '../../shared/labs.ts';
import type { LearnKey } from '../../shared/learn.ts';
import type { MetricKey } from '../../shared/metrics.ts';
import type { Status } from '../../shared/types.ts';
import { Beats } from '../body/Beats.tsx';
import { BodyMap, figureOf, showsBody } from '../body/BodyMap.tsx';
import { Explain } from '../body/Explain.tsx';
import { HiddenHere } from '../components/CardChoices.tsx';
import { MetricSheet } from '../components/MetricSheet.tsx';
import { fmtDate, href, localDay, relativeDay, useApi, useCardShown, useUnits } from '../lib.ts';
import { type Reading, SIGNALS, type Signal, TEMPERATURES, nameOf, pointOf, sayDay, signalOf, unitOf, useReadings, written } from '../signals.ts';
import { UsualChip, UsualStrip, toneOf } from '../ui/Usual.tsx';
import { Loading, PageTools, Panel, Row, Tabs, Unit } from '../ui/ui.tsx';
import { Activity } from './Activity.tsx';
import { Measurements } from './Measurements.tsx';
import '../styles/explore.css';

const TABS = [
  { id: 'explore', label: 'Explore' },
  { id: 'activity', label: 'Activity' },
  { id: 'metabolism', label: 'Measurements' },
];

export function Body({ params, status }: { params: URLSearchParams; status: Status }) {
  const asked = params.get('tab');
  // Links to tabs this page used to have: strain is on Activity now, and the rest are on Vitals.
  const moved = ['recovery', 'cardiovascular', 'temperature'].includes(asked ?? '');
  useEffect(() => {
    if (moved) location.replace(href('vitals'));
  }, [moved]);
  if (moved) return null;
  const tab = asked === 'strain' ? 'activity' : (TABS.find((t) => t.id === asked)?.id ?? 'explore');
  const tabs = <Tabs label="Body" tabs={TABS} current={tab} hrefOf={(id) => (id === 'explore' ? '#/body' : `#/body?tab=${id}`)} />;
  if (tab === 'activity') return <Activity tabs={tabs} status={status} />;
  if (tab === 'metabolism') return <Measurements tabs={tabs} status={status} />;
  return <Explore tabs={tabs} status={status} about={params.get('about') as LearnKey | null} />;
}

const BLOOD: Signal = { id: 'blood_tests', name: 'Blood tests', inline: 'blood tests', metrics: [], spot: 'elbow', unit: '', write: String };
/**
 * Down one side of the body and then the other, by height, so the lines to them never cross. The last two are worked
 * out from several points. `card`: what hides it, for people who chose not to see it on Body.
 */
const PLACES: { id: LearnKey; side?: 'left' | 'right'; card?: string }[] = [
  { id: 'sleep_hours', side: 'left' },
  { id: 'spo2', side: 'left' },
  { id: 'glucose', side: 'left', card: 'body.glucose' },
  { id: 'temperature', side: 'left' },
  { id: 'vo2max', side: 'left' },
  { id: 'steps', side: 'left', card: 'body.steps' },
  { id: 'resp_rate', side: 'right' },
  { id: 'resting_hr', side: 'right', card: 'body.rhr' },
  { id: 'blood_tests', side: 'right', card: 'body.biomarkers' },
  { id: 'hrv', side: 'right', card: 'body.hrv' },
  { id: 'body_composition', side: 'right', card: 'body.composition' },
  { id: 'recovery', card: 'body.recovery' },
  { id: 'strain', card: 'body.strain' },
];
const MEASURED = [...SIGNALS, ...TEMPERATURES];
/** `also`: for the temperature, the ones that aren't the main reading. A watch's and a thermometer's can both be there. */
type Part = { id: LearnKey; side?: 'left' | 'right'; signal: Signal; reading?: Reading; also: Reading[]; value?: string };
/** Its readings from today that are outside the usual. */
const outOf = (p: Part) => [p.reading, ...p.also].filter((r) => r !== undefined).filter((r) => !r.age && toneOf(r.at));

/** `about`: the point to open on, from its address. */
function Explore({ tabs, status, about }: { tabs: ReactNode; status: Status; about: LearnKey | null }) {
  const units = useUnits();
  const shown = useCardShown();
  const today = localDay();
  // Weight and cardio fitness may be weeks apart.
  const { readings, error } = useReadings(MEASURED, { days: 90, day: today, date: null, today });
  const labs = useApi<LabsData>('/labs');
  const [chosen, setChosen] = useState(about);
  const [lit, setLit] = useState<string | null>(null);
  const [open, setOpen] = useState<MetricKey | null>(null);
  const top = useRef<HTMLDivElement>(null);

  const parts = useMemo(
    () =>
      PLACES.filter((p) => !p.card || shown(p.card)).map(({ id, side }): Part => {
        const signal = signalOf(id) ?? BLOOD;
        const reading = readings?.find((r) => r.signal === signal);
        const also = id === 'temperature' ? (readings ?? []).filter((r) => TEMPERATURES.includes(r.signal) && r.metric !== reading?.metric) : [];
        const drawn = labs.data?.panels[0]?.collected;
        const blood = signal === BLOOD ? (drawn ? fmtDate(drawn) : labs.data ? undefined : labs.error ? "Couldn't be loaded" : 'Loading…') : undefined;
        return { id, side, signal, reading, also, value: reading ? written(signal, reading.latest.value, units) : blood };
      }),
    [readings, labs.data, labs.error, units, shown],
  );
  const points = useMemo(() => parts.map((p) => ({ ...pointOf(p.signal, p.reading, units), ...(!p.reading && { note: p.value }), ...(outOf(p).length && { tone: 'watch' as const }) })), [parts, units]);
  const part = parts.find((p) => p.id === chosen);
  const latest = (id: LearnKey) => parts.find((p) => p.id === id)?.reading?.latest.value;

  /** Its explanation opens under the body on a phone, and may have been scrolled past on a computer: its title comes into view. */
  const show = (id: LearnKey | null, block: ScrollLogicalPosition) => {
    flushSync(() => setChosen(id));
    const title = top.current!.querySelector<HTMLElement>(':scope > .panel h2')!;
    title.scrollIntoView({ block, behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' });
    return title;
  };
  /** From the end of one explanation to the start of the next, with the body turning as you go. The button pressed is gone by then. */
  const goTo = (id: LearnKey | null) => {
    const title = show(id, 'end');
    title.tabIndex = -1;
    title.focus({ preventScroll: true });
  };
  const ready = Boolean(readings);
  useEffect(() => {
    if (about && ready) top.current!.querySelector(':scope > .panel h2')!.scrollIntoView({ block: 'nearest' });
  }, [about, ready]);

  if (!readings) return <><PageTools tabs={tabs} /><Loading error={error} what="your readings" /></>;
  const label = (p: Part) => (
    <button type="button" className="place" aria-pressed={p.id === chosen} onClick={() => show(p.id === chosen ? null : p.id, 'nearest')} onPointerEnter={() => setLit(p.id)} onPointerLeave={() => setLit(null)} onFocus={() => setLit(p.id)} onBlur={() => setLit(null)}>
      <span>{p.signal.name}</span>
      <small>{p.value ?? 'No reading'}</small>
      {p.reading?.age ? <small>{relativeDay(p.reading.latest.date, today)}</small> : <UsualChip at={p.reading?.at ?? null} />}
    </button>
  );
  const next = part && parts[(parts.indexOf(part) + 1) % parts.length];
  const drawn = showsBody(status.settings) && shown('body.figure');
  const several = parts.filter((p) => !p.side);
  return (
    <>
      <PageTools tabs={tabs} />
      <div className="explore" ref={top}>
        <div className="explore-map">
          <Plate parts={parts} chosen={chosen} lit={lit ?? chosen} label={label}>
            {(onPlace) =>
              drawn && (
                <BodyMap variant={figureOf(status.settings)} points={points} chosen={chosen} lit={lit} onPoint={setLit} onChoose={(id) => show(id as LearnKey, 'nearest')} bpm={latest('resting_hr')} breaths={latest('resp_rate')} onPlace={onPlace} />
              )
            }
          </Plate>
          {several.length > 0 && (
            <div className="line">
              <span className="small quiet">Worked out from several of these</span>
              {several.map((p) => (
                <span key={p.id}>{label(p)}</span>
              ))}
            </div>
          )}
        </div>
        {part && next ? (
          <About key={part.id} part={part} today={today} labs={labs} bpm={latest('resting_hr')} onOpen={setOpen}>
            <div className="line">
              <button type="button" className="btn" onClick={() => goTo(next.id)}>
                Next: {next.signal.name.toLowerCase()}
              </button>
              <button type="button" className="btn btn-plain" onClick={() => goTo(null)}>
                Whole body
              </button>
            </div>
          </About>
        ) : (
          <Panel title="Where your readings come from">
            <p>
              {drawn ? "Each point is where a reading is taken, or the part of you it's about. Choose one" : 'Choose a reading'} to see how it's measured, what can move it up or down, and when to talk to a doctor.
            </p>
            <Outside parts={parts} onChoose={goTo} />
            <button type="button" className="btn" onClick={() => goTo(parts[0].id)}>
              Start at the top
            </button>
          </Panel>
        )}
      </div>
      <HiddenHere ids={['body.figure', ...PLACES.flatMap((p) => p.card ?? [])]} />
      {open && <MetricSheet metric={open} onClose={() => setOpen(null)} />}
    </>
  );
}

/** What's outside the usual today, as the way in to what that can mean. */
function Outside({ parts, onChoose }: { parts: Part[]; onChoose: (id: LearnKey) => void }) {
  const units = useUnits();
  const out = parts.flatMap((p) => outOf(p).map((r) => ({ id: p.id, r })));
  if (!out.length) return <p className="quiet">{sayDay(parts.flatMap((p) => (p.reading ? [p.reading, ...p.also] : [])), units)}</p>;
  return (
    <section>
      <h3>{out.some(({ r }) => r.latest.normal) ? 'Low, or outside your usual, today' : 'Outside your usual today'}</h3>
      <div className="rows">
        {out.map(({ id, r }) => (
          <Row key={r.metric} title={nameOf(r)} note={<UsualChip at={r.at} />} value={written(r.signal, r.latest.value, units)} onClick={() => onChoose(id)} />
        ))}
      </div>
    </section>
  );
}

/** The body with a label for each point down its sides, joined to it by a line that follows as the body turns. */
function Plate({ parts, chosen, lit, label, children }: { parts: Part[]; chosen: string | null; lit: string | null; label: (p: Part) => ReactNode; children: (onPlace: (id: string, x: number, y: number, seen: number | null) => void) => ReactNode }) {
  const plate = useRef<HTMLDivElement>(null);
  const lines = useRef(new Map<string, SVGPolylineElement>());
  /** Where each line leaves its label, and which way; and where the body's own picture starts. */
  const ends = useRef({ of: new Map<string, { x: number; y: number; by: number }>(), left: 0, top: 0 });
  const measure = useCallback(() => {
    // Leaving the page, the observer can fire once more after it's gone.
    if (!plate.current) return;
    const map = plate.current.querySelector<HTMLElement>('.body-map');
    if (map) Object.assign(ends.current, { left: map.offsetLeft, top: map.offsetTop });
    for (const li of plate.current.querySelectorAll<HTMLElement>('li')) {
      const onLeft = li.dataset.side === 'left';
      ends.current.of.set(li.dataset.id!, { x: onLeft ? li.offsetLeft + li.offsetWidth + 8 : li.offsetLeft - 8, y: li.offsetTop + 15, by: onLeft ? 18 : -18 });
    }
  }, []);
  useLayoutEffect(measure);
  useEffect(() => {
    const size = new ResizeObserver(measure);
    size.observe(plate.current!);
    return () => size.disconnect();
  }, [measure]);
  const onPlace = useCallback((id: string, x: number, y: number, seen: number | null) => {
    const line = lines.current.get(id);
    const { of, left, top } = ends.current;
    const end = of.get(id);
    if (!line || !end) return;
    line.setAttribute('points', `${end.x},${end.y} ${end.x + end.by},${end.y} ${left + x},${top + y}`);
    // Faint round the back of the body, and gone while the body has leaned in past it.
    line.style.opacity = String(seen === null ? 0 : 0.3 + 0.7 * seen);
  }, []);
  // On a phone the labels are a row to swipe: it follows what's chosen on the body, or by going to the next.
  useEffect(() => {
    const label = plate.current!.querySelector<HTMLElement>(`li[data-id='${chosen}']`);
    const row = label?.parentElement;
    if (row) row.scrollTo({ left: label.offsetLeft - (row.clientWidth - label.offsetWidth) / 2 });
  }, [chosen]);
  const sides = parts.filter((p) => p.side);
  const body = children(onPlace);
  return (
    <div className="plate" ref={plate} data-plain={!body || undefined}>
      {body}
      <svg className="plate-lines" aria-hidden="true">
        {sides.map((p) => (
          <polyline
            key={p.id}
            ref={(line) => {
              if (line) lines.current.set(p.id, line);
              else lines.current.delete(p.id);
            }}
            data-lit={p.id === lit || undefined}
          />
        ))}
      </svg>
      <ul>
        {sides.map((p) => (
          <li key={p.id} data-id={p.id} data-side={p.side}>
            {label(p)}
          </li>
        ))}
      </ul>
    </div>
  );
}

/** One measurement: what it reads now, and what it means. */
function About({ part: { signal, reading, also, id }, today, labs: { data: labs, error }, bpm, onOpen, children }: { part: Part; today: string; labs: { data?: LabsData; error?: Error }; bpm?: number; onOpen: (m: MetricKey) => void; children: ReactNode }) {
  const units = useUnits();
  return (
    <Panel title={reading ? nameOf(reading) : signal.name}>
      {reading ? (
        <div className="stack-tight">
          <div className="line">
            <p className="stat stat-big">
              {signal.write(reading.latest.value, units)}<Unit>{unitOf(signal, units)}</Unit>
            </p>
            <span className="quiet">{reading.soFar ? 'so far today' : relativeDay(reading.latest.date, today)}</span>
            {!reading.age && <UsualChip at={reading.at} />}
          </div>
          {!reading.soFar && !signal.plain && <UsualStrip point={reading.latest} past={reading.points.slice(-31, -1)} format={(v) => signal.write(v, units)} old={reading.age > 0} />}
          {also.length > 0 && (
            <div className="rows">
              {also.map((r) => (
                <Row key={r.metric} title={nameOf(r)} note={<>{relativeDay(r.latest.date, today)} {!r.age && <UsualChip at={r.at} />}</>} value={written(r.signal, r.latest.value, units)} />
              ))}
            </div>
          )}
        </div>
      ) : id === 'blood_tests' && labs?.panels.length ? (
        <p>
          {labs.markers.length} markers on file, last taken on {fmtDate(labs.panels[0].collected)}.
        </p>
      ) : id === 'blood_tests' && !labs ? (
        <Loading error={error} what="your blood tests" />
      ) : (
        <p className="quiet">You have no recent reading of this.</p>
      )}
      {reading && id === 'resting_hr' && <Beats bpm={reading.latest.value} />}
      {reading && id === 'hrv' && <Beats bpm={bpm ?? 60} vary={reading.latest.value} kind={reading.metric === 'hrv_sdnn' ? 'sdnn' : 'rmssd'} />}
      <Explain of={id} at={reading?.age ? null : reading?.at} />
      {id === 'blood_tests' ? (
        <a className="btn" href={href('labs')}>
          Open blood records
        </a>
      ) : signal.sheet && reading ? (
        <button type="button" className="btn" onClick={() => onOpen(signal.sheet!)}>
          See it over time
        </button>
      ) : (
        reading && (
          <a className="btn" href={href('vitals')}>
            See it over time
          </a>
        )
      )}
      {children}
    </Panel>
  );
}
