// Logging a day: today in one tap on the page, and any day in full in a sheet. The server replaces the whole of what was
// logged by hand on a day, so a save makes its change to the day as it's stored right then: it may have been logged on
// the phone too, since the page loaded.
import { useEffect, useId, useRef, useState } from 'react';
import type { CycleData, CycleFields, Flow, Symptom, Units } from '../../../shared/types.ts';
import { fmt, fmtDate, getJson, notifyDataChanged, sendJson, temp, useUnits } from '../../lib.ts';
import { Confirm, Field, Panel, Problem, SAVING, Sheet, useAction } from '../../ui/ui.tsx';
import { DISTURBED, FLOW, LOG, MUCUS, SEX, SYMPTOM, TEST, dayReader, describe } from './words.ts';

type Change = (day: CycleFields) => CycleFields;
/** `of`: the day as it's shown. */
type Edit = { of: CycleFields; set: (change: Change) => void };
const changed = (day: CycleFields | undefined, changes: Change[]) => changes.reduce((d, change) => change(d), day ?? {});
let last: Promise<unknown> = Promise.resolve();
/** One after the other, from the page or a day's sheet, so each finds the day as the one before it left it. */
function saveDay(date: string, change: Change) {
  const turn = last.catch(() => {}).then(async () => {
    const { days } = await getJson<CycleData>(LOG);
    return sendJson('POST', '/cycle/day', { date, ...change(days.find((d) => d.date === date)?.manual ?? {}) });
  });
  last = turn;
  return turn;
}

/** A few things to tap, that wrap. Tapping one that's on takes it off. */
function Taps<T extends string>({ label, hint, options, on, tap }: { label: string; hint?: string; options: Partial<Record<T, string>>; on: (key: T) => boolean; tap: (key: T) => void }) {
  const id = useId();
  return (
    <div className="stack-tight" role="group" aria-labelledby={id} aria-describedby={hint && `${id}-hint`}>
      <h3 id={id}>{label}</h3>
      <div className="line taps">
        {(Object.keys(options) as T[]).map((key) => (
          <button key={key} type="button" className="choice" aria-pressed={on(key)} onClick={() => tap(key)}>
            {options[key]}
          </button>
        ))}
      </div>
      {hint && (
        <p id={`${id}-hint`} className="hint">
          {hint}
        </p>
      )}
    </div>
  );
}

/** One of a few, for one field of the day. */
function One<K extends 'ovulationTest' | 'mucus' | 'tempDisturbed' | 'sexualActivity' | 'flow'>({ field, of, set, ...rest }: Edit & { field: K; label: string; hint?: string; options: Partial<Record<NonNullable<CycleFields[K]>, string>> }) {
  return <Taps {...rest} on={(key) => of[field] === key} tap={(key) => set((day) => ({ ...day, [field]: of[field] === key ? undefined : key }))} />;
}

/** What's logged most: bleeding and symptoms. */
function Basics({ of, set }: Edit) {
  const { unspecified, ...flows } = FLOW;
  const has = new Set<Symptom>(of.symptoms);
  return (
    <>
      <One label="Flow" field="flow" of={of} set={set} options={of.flow === 'unspecified' ? FLOW : (flows as Partial<Record<Flow, string>>)} />
      <Taps<'periodStart' | 'spotting'> label="Period" options={{ periodStart: 'First day of my period', spotting: 'Spotting' }} on={(key) => Boolean(of[key])} tap={(key) => set((day) => ({ ...day, [key]: of[key] ? undefined : true }))} />
      <Taps<Symptom>
        label="Symptoms"
        options={SYMPTOM}
        on={(key) => has.has(key)}
        tap={(key) =>
          set((day) => {
            const others = (day.symptoms ?? []).filter((s) => s !== key);
            const symptoms = has.has(key) ? others : [...others, key].sort();
            return { ...day, symptoms: symptoms.length ? symptoms : undefined };
          })
        }
      />
    </>
  );
}

const fromApple = (apple: CycleFields | undefined, units: Units) =>
  apple && describe(apple, units) && <p className="small quiet">From Apple Health: {describe(apple, units)}. If you log the same thing here, yours counts instead.</p>;

export function LogToday({ data, onMore }: { data: CycleData; onMore: () => void }) {
  const units = useUnits();
  const day = data.days.find((d) => d.date === data.today);
  // What was tapped, over what's stored, until the server has it and has sent it back.
  const [taps, setTaps] = useState<Change[]>([]);
  const [saved, setSaved] = useState(false);
  const save = useAction();
  const waiting = useRef(0);

  useEffect(() => {
    if (!waiting.current) setTaps([]);
  }, [data]);

  async function set(tap: Change) {
    setTaps((all) => [...all, tap]);
    setSaved(false);
    waiting.current += 1;
    const ok = await save.run(() => saveDay(data.today, tap));
    waiting.current -= 1;
    if (!ok) setTaps((all) => all.filter((t) => t !== tap));
    if (waiting.current) return;
    setSaved(true);
    notifyDataChanged();
  }

  return (
    <Panel title="Log today" note={fmtDate(data.today, { weekday: 'long', month: 'long', day: 'numeric' })}>
      <div className="stack-log">
        {fromApple(day?.apple, units)}
        <Basics of={changed(day?.manual, taps)} set={set} />
        <Problem>{save.error && `That didn't save, so it's back to what was logged before. ${save.error}`}</Problem>
        <div className="line">
          <p className="small quiet" role="status">
            {!saved && taps.length ? 'Saving…' : saved && !save.error ? 'Saved' : 'Each tap saves by itself.'}
          </p>
          <button type="button" className="btn btn-small push" onClick={onMore}>
            Tests, temperature and more
          </button>
        </div>
      </div>
    </Panel>
  );
}

/** Any day that's been, with everything that can be logged. */
export function DaySheet({ date, data, onClose }: { date: string; data: CycleData; onClose: () => void }) {
  const units = useUnits();
  const form = useId();
  const save = useAction();
  const day = data.days.find((d) => d.date === date);
  const [edits, setEdits] = useState<Change[]>([]);
  const [typed, setTyped] = useState<string | null>(null);
  const [clearing, setClearing] = useState(false);
  const of = changed(day?.manual, edits);
  const edit: Edit = { of, set: (change) => setEdits([...edits, change]) };
  const is = dayReader(data)(date);
  const unit = temp(0, units).unit;

  const kept = of.bbt === undefined ? '' : fmt(temp(of.bbt, units).value, 2);
  const temperature = typed ?? kept;

  /** The temperature as typed, in °C. One that wasn't changed stays exactly as it was stored. */
  function bbt(): CycleFields {
    if (temperature === kept) return {};
    if (!temperature.trim()) return { bbt: undefined };
    const v = Number(temperature.trim().replace(',', '.'));
    const celsius = units === 'imperial' ? ((v - 32) * 5) / 9 : v;
    if (!(celsius >= 34 && celsius <= 40)) throw new Error(`Write the temperature as a number between ${fmt(temp(34, units).value, 0)} and ${fmt(temp(40, units).value, 0)}${unit}.`);
    return { bbt: celsius };
  }
  async function send(change: Change) {
    await saveDay(date, change);
    notifyDataChanged();
    onClose();
  }

  return (
    <Sheet
      title={date === data.today ? 'Today' : fmtDate(date, { weekday: 'long', month: 'long', day: 'numeric', ...(date.slice(0, 4) !== data.today.slice(0, 4) && { year: 'numeric' }) })}
      unsaved={save.busy ? SAVING : temperature !== kept || JSON.stringify(of) !== JSON.stringify(day?.manual ?? {})}
      onClose={onClose}
      footer={
        <>
          {day?.manual && (
            <button type="button" className="btn btn-danger" disabled={save.busy} onClick={() => setClearing(true)}>
              Clear what I logged
            </button>
          )}
          <button type="submit" form={form} className="btn btn-primary" disabled={save.busy}>
            {save.busy ? 'Saving…' : 'Save changes'}
          </button>
        </>
      }
    >
      <form
        id={form}
        className="stack-log"
        onSubmit={(e) => {
          e.preventDefault();
          void save.run(async () => {
            const typedIn = bbt();
            await send((stored) => ({ ...changed(stored, edits), ...typedIn }));
          });
        }}
      >
        {is.day !== undefined && <p className="quiet">{[`Day ${is.day} of ${data.current && date >= data.current.start ? 'this' : 'that'} cycle`, ...is.words].join('. ')}.</p>}
        {fromApple(day?.apple, units)}
        <Basics {...edit} />
        <One label="Ovulation test" field="ovulationTest" options={TEST} {...edit} />
        <One label="Cervical mucus" field="mucus" options={MUCUS} {...edit} />
        <Field label={`Temperature on waking (${unit})`} hint="Taken with a thermometer, before getting up.">
          <input inputMode="decimal" autoComplete="off" placeholder={units === 'imperial' ? '97.7' : '36.5'} value={temperature} onChange={(e) => setTyped(e.target.value)} />
        </Field>
        <One label="Temperature may be off" field="tempDisturbed" options={DISTURBED} hint="This leaves the morning’s readings, from your thermometer, Watch and WHOOP, out of the search for a rise." {...edit} />
        <One label="Sex" field="sexualActivity" options={SEX} {...edit} />
        <Problem>{save.error}</Problem>
      </form>
      {clearing && (
        <Confirm title="Clear what you logged on this day?" action="Clear what I logged" run={() => send(() => ({}))} onClose={() => setClearing(false)}>
          It can't be undone. Anything from Apple Health stays.
        </Confirm>
      )}
    </Sheet>
  );
}
