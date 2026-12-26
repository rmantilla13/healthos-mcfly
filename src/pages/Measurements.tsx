// Body's Measurements tab: weight, body fat, lean body mass and cardio fitness over the range, and what the person
// typed in themselves, which is added and deleted here. A body's measurements are only ever stated: never coloured,
// held against a usual, or called good or bad. An entry typed in wins its day over a device's reading.
import { type FormEvent, type ReactNode, useId, useState } from 'react';
import { BODY_METHODS, BODY_METRICS, type BodyEntries, type BodyEntry, type BodyMethod, type BodyMetric, LB_PER_KG } from '../../shared/body.ts';
import type { Point, Status, Trends, Units } from '../../shared/types.ts';
import { ChartPanel, TrendChart } from '../charts/Charts.tsx';
import { MetricSheet, writing } from '../components/MetricSheet.tsx';
import { clockTime, fmt, fmtDate, href, localDay, longDate, mass, notifyDataChanged, sendJson, shiftDate, useApi, useUnits } from '../lib.ts';
import { signalOf } from '../signals.ts';
import { Confirm, Empty, Field, Loading, Notice, PageTools, Panel, Problem, RangePicker, Row, Segmented, Sheet, useAction, useRange } from '../ui/ui.tsx';
import '../styles/movement.css';

type Measured = BodyMetric | 'vo2max';
/** The list of entries shows this many until "Show all". */
const RECENT = 5;
/** Where an entry came from, when the person said. */
const FROM: Partial<Record<BodyMethod, string>> = { scale: 'a scale', scan: 'a scan', records: 'your records' };

/** What a measurement is called and how it reads: stored in kg, shown in the person's own units. */
function measureOf(metric: Measured, units: Units) {
  const own = BODY_METRICS.find((m) => m.metric === metric);
  const weighs = own?.unit === 'kg';
  const unit = weighs ? mass(0, units).unit : (own?.unit ?? signalOf('vo2max')!.unit);
  return { name: own?.label ?? signalOf('vo2max')!.name, unit, read: (v: number) => (weighs ? mass(v, units).value : v), as: writing(metric, (v) => fmt(v, 1), unit) };
}

export function Measurements({ tabs, status }: { tabs: ReactNode; status: Status }) {
  const [days, setDays] = useRange();
  const [open, setOpen] = useState<Measured | null>(null);
  const [adding, setAdding] = useState(false);
  // A year whatever the range, so a chart with nothing in its range can say when the last one was.
  const { data, error, loading } = useApi<Trends>('/trends?metrics=weight,body_fat,lean_mass,vo2max&days=365');
  // Every entry, back to 1900.
  const entries = useApi<BodyEntries>('/body/entries?days=36500');

  const added = entries.data?.entries ?? [];
  const measured = [...BODY_METRICS.map((m) => m.metric), 'vo2max' as const].filter((m) => data?.[m]?.length);
  const waiting = !data || (!entries.data && !entries.error);
  const failed = error ?? entries.error;
  const nothing = !waiting && !failed && !measured.length && !added.length;
  const add = (
    <button type="button" className="btn btn-primary" onClick={() => setAdding(true)}>
      Add a measurement
    </button>
  );
  const [first, ...rest] = measured.map((m, i) => (
    <Measure key={m} metric={m} points={data![m]} days={days} height={i ? undefined : 240} refreshing={loading} onOpen={() => setOpen(m)} />
  ));
  return (
    <>
      <PageTools tabs={tabs}>
        <RangePicker days={days} setDays={setDays} />
        {!nothing && add}
      </PageTools>
      {(waiting || failed) && <Loading error={failed} what="your measurements" />}
      {first}
      {rest.length > 0 && <div className="pairs">{rest}</div>}
      {added.length > 0 && <Entries entries={added} />}
      {nothing && (
        <Panel>
          <Empty title="No measurements yet" action={add}>
            Add your weight, body fat or lean body mass from a scale, a scan or your records. You don't need a device, and what Apple Health, WHOOP or Fitbit has shows here too.
          </Empty>
        </Panel>
      )}
      {open && <MetricSheet metric={open} onClose={() => setOpen(null)} />}
      {adding && <AddEntry demo={status.demo} onClose={() => setAdding(false)} />}
    </>
  );
}

/** One measurement over the range, and how it changed across it in plain numbers. */
function Measure({ metric, points: stored, days, height, refreshing, onOpen }: { metric: Measured; points: Point[]; days: number; height?: number; refreshing: boolean; onOpen: () => void }) {
  const { name, read, as } = measureOf(metric, useUnits());
  const today = localDay();
  const from = shiftDate(today, 1 - days);
  // In the person's units before it's drawn, so the lines behind the chart fall on round numbers of them.
  const all = stored.map((p) => ({ date: p.date, value: read(p.value) }));
  const points = all.filter((p) => p.date >= from);
  const [first, last] = [points[0], points.at(-1)];
  const change = last ? last.value - first.value : 0;
  return (
    <ChartPanel
      title={name}
      note={
        !last
          ? `Last measured on ${fmtDate(all.at(-1)!.date)}: ${as.format(all.at(-1)!.value)}`
          : `${as.format(last.value)} on ${fmtDate(last.date)}${
              last === first ? '' : `, ${fmt(Math.abs(change), 1) === fmt(0, 1) ? 'about the same as' : `${fmt(Math.abs(change), 1)} ${change < 0 ? 'lower' : 'higher'} than`} on ${fmtDate(first.date)}`
            }`
      }
      onOpen={onOpen}
      className={refreshing ? 'is-refreshing' : ''}
      table={{ columns: ['Day', name], rows: points.map((p) => [longDate(p.date), as.format(p.value)]) }}
    >
      <TrendChart points={points} from={from} to={today} format={as.format} tickFormat={as.ticks} height={height} dots={points.length <= 40} gapDays={90} label={`${name} over time`} />
    </ChartPanel>
  );
}

/** What the person typed in, newest first, each with a way to delete it. */
function Entries({ entries }: { entries: BodyEntry[] }) {
  const units = useUnits();
  const [all, setAll] = useState(false);
  const [asking, setAsking] = useState<BodyEntry | null>(null);
  const said = (e: BodyEntry) => {
    const { name, read, as } = measureOf(e.metric, units);
    return { name, value: as.format(read(e.value)), when: `${fmtDate(e.date)}${e.time ? `, ${clockTime(e.time)}` : ''}` };
  };
  return (
    <Panel title="Added by you" note={`${entries.length} in all`}>
      <div className="rows">
        {(all ? entries : entries.slice(0, RECENT)).map((e) => {
          const { name, value, when } = said(e);
          return (
            <Row key={e.id} title={name} note={`${when}${FROM[e.method] ? `, from ${FROM[e.method]}` : ''}${e.note ? `. ${e.note}` : ''}`} value={value}>
              <button type="button" className="btn btn-small" onClick={() => setAsking(e)}>
                Delete
                <span className="sr-only">
                  {' '}
                  {name.toLowerCase()} from {when}
                </span>
              </button>
            </Row>
          );
        })}
      </div>
      {entries.length > RECENT && (
        <button type="button" className="btn" aria-expanded={all} onClick={() => setAll(!all)}>
          {all ? 'Show fewer' : `Show all ${entries.length}`}
        </button>
      )}
      {asking && (
        <Confirm title="Delete this measurement?" action="Delete measurement" run={() => sendJson('DELETE', `/body/entries/${asking.id}`).then(notifyDataChanged)} onClose={() => setAsking(null)}>
          {said(asking).name}, {said(asking).value}, from {said(asking).when}. This can't be undone.
        </Confirm>
      )}
    </Panel>
  );
}

function AddEntry({ demo, onClose }: { demo: boolean; onClose: () => void }) {
  const units = useUnits();
  const save = useAction();
  const id = useId();
  const [metric, setMetric] = useState<BodyMetric>('weight');
  const { min, max } = BODY_METRICS.find((m) => m.metric === metric)!;
  const { name, unit } = measureOf(metric, units);
  // The range in the units typed in; the server checks it again in kg.
  const [low, high] = unit === 'lb' ? [Math.ceil(min * LB_PER_KG), Math.floor(max * LB_PER_KG)] : [min, max];

  function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const { value, date, time, method, note } = Object.fromEntries(new FormData(e.currentTarget)) as Record<string, string>;
    void save.run(async () => {
      // A comma works as the decimal point too ("72,4").
      const number = Number(value.trim().replace(',', '.'));
      if (!(number >= low && number <= high)) throw new Error(`Write your ${name.toLowerCase()} as a number between ${low} and ${high}.`);
      await sendJson('POST', '/body/entries', { metric, value: number, unit, date, time: time || null, method: method || undefined, note: note.trim() || undefined });
      notifyDataChanged();
      onClose();
    });
  }

  return (
    <Sheet
      title="Add a measurement"
      size="sm"
      onClose={onClose}
      footer={
        <>
          <button type="button" className="btn" onClick={onClose}>
            Cancel
          </button>
          <button type="submit" form={id} className="btn btn-primary" disabled={save.busy || demo}>
            {save.busy ? 'Saving…' : 'Save measurement'}
          </button>
        </>
      }
    >
      {demo && (
        <Notice>
          This is demo data. Turn it off on <a href={href('integrations')}>Integrations</a> to add your own measurements.
        </Notice>
      )}
      <form id={id} className="stack" onSubmit={submit}>
        <div>
          <Segmented label="What you measured" value={metric} onChange={setMetric} options={BODY_METRICS.map((m) => ({ value: m.metric, label: m.label }))} />
        </div>
        <Field label={`${name} in ${unit}`} hint={`Between ${low} and ${high}`}>
          {/* Emptied when the measurement changes: a weight isn't a body fat. */}
          <input key={metric} name="value" inputMode="decimal" autoComplete="off" required />
        </Field>
        <div className="fields">
          <Field label="Day">
            <input name="date" type="date" defaultValue={localDay()} max={localDay()} min="1900-01-01" required />
          </Field>
          <Field label="Time (optional)">
            <input name="time" type="time" />
          </Field>
        </div>
        <Field label="Where it's from (optional)">
          <select name="method" defaultValue="">
            <option value="">Not set</option>
            {BODY_METHODS.map((m) => (
              <option key={m.method} value={m.method}>
                {m.label}
              </option>
            ))}
          </select>
        </Field>
        <Field label="Note (optional)">
          <input name="note" maxLength={200} autoComplete="off" />
        </Field>
        <Problem>{save.error}</Problem>
      </form>
    </Sheet>
  );
}
