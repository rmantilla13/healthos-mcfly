// One day's food log on Nutrition's first tab: what was logged, its water, and adding by hand (something from the last
// month again, a food from the databases, or amounts typed from a label). It's all kept through /api/nutrition/log, and
// no date or amount is ever in an address. McFly's estimates are in NutritionChat.tsx.
import { type FormEvent, useEffect, useId, useMemo, useState } from 'react';
import type { FoodDay } from '../../shared/foodday.ts';
import type { FoodEntry, FoodLog, FoodResult, FoodSearch, FoodValues, NutritionNumbers, Units } from '../../shared/types.ts';
import { Icon } from '../components/Icon.tsx';
import { clockTime, fmt, isWater, notifyDataChanged, sendJson, typedNumber, useApi } from '../lib.ts';
import { Confirm, Empty, Field, Panel, Problem, Row, SAVING, Sheet, goOn, useAction } from '../ui/ui.tsx';

// ---------- amounts ----------

const FL_OZ_ML = 29.5735;

/** Every amount a day can have, in the order a label lists them: one name and unit wherever it's shown. */
const AMOUNTS = {
  energy_kcal: ['Calories', 'kcal'],
  protein_g: ['Protein', 'g'],
  carbs_g: ['Carbs', 'g'],
  fat_g: ['Fat', 'g'],
  fiber_g: ['Fiber', 'g'],
  sugar_g: ['Sugar', 'g'],
  sat_fat_g: ['Saturated fat', 'g'],
  sodium_mg: ['Sodium', 'mg'],
  caffeine_mg: ['Caffeine', 'mg'],
  alcohol_drinks: ['Alcohol', 'drinks'],
  water_ml: ['Water', 'mL'],
} as const;
export type AmountKey = keyof typeof AMOUNTS;

export const nameOf = (k: AmountKey) => AMOUNTS[k][0];
export const unitOf = (k: AmountKey, u: Units) => (k === 'water_ml' && u === 'imperial' ? 'fl oz' : AMOUNTS[k][1]);
/** How many of the stored unit are in one of the person's: water is kept in mL. */
export const perUnit = (k: AmountKey, u: Units) => (k === 'water_ml' && u === 'imperial' ? FL_OZ_ML : 1);

/** A decimal only for a small amount that has one: 0.5, not 6.0. A trace, or one drink in a month, isn't 0. */
export const number = (v: number) => (v > 0 && v < 0.05 ? '<0.1' : fmt(v, v < 10 && Math.round(v * 10) % 10 !== 0 ? 1 : 0));

/** A stored amount as the person reads it: "320 kcal", "17 g", "250 mL". A line never breaks between the two. */
export function written(k: AmountKey, v: number, u: Units) {
  const n = number(v / perUnit(k, u));
  return `${n}\u00a0${k === 'alcohol_drinks' && n === '1' ? 'drink' : unitOf(k, u)}`;
}

/** The same for a .stat, its unit small beside the number. */
export function Amount({ of, v, u }: { of: AmountKey; v: number; u: Units }) {
  const [n, unit] = written(of, v, u).split('\u00a0');
  return (
    <>
      {n} <small>{unit}</small>
    </>
  );
}

/** "320 kcal, 17 g protein, 9 g carbs, 8 g fat", from what the server sent, so what a person hid stays hidden. */
export const inWords = (v: FoodValues, u: Units) =>
  (['energy_kcal', 'protein_g', 'carbs_g', 'fat_g', 'alcohol_drinks', 'water_ml'] as const)
    .filter((k) => v[k] || (k === 'energy_kcal' && v[k] === 0))
    .map((k) => written(k, v[k]!, u) + (k === 'energy_kcal' || k === 'alcohol_drinks' ? '' : ` ${nameOf(k).toLowerCase()}`))
    .join(', ');

export const scaled = (v: FoodValues, by: number) => Object.fromEntries(Object.entries(v).map(([k, x]) => [k, x * by])) as FoodValues;

/** The amounts a person can type: never calories when they hid them, and none at all when they hid every amount. */
const typedKeys = (numbers: NutritionNumbers) =>
  (['energy_kcal', 'protein_g', 'carbs_g', 'fat_g', 'water_ml'] as const).filter((k) => numbers === 'all' || (numbers === 'no_energy' && k !== 'energy_kcal'));

/** Where an entry's amounts are from, unless they were typed in. */
const originOf = (e: FoodEntry) => (e.method === 'estimate' ? "McFly's estimate" : e.ref && `From ${databaseOf(e.ref)}`);
const databaseOf = (ref: string) => (ref.startsWith('off:') ? 'Open Food Facts' : 'USDA');

const portionOf = (e: FoodEntry) => (e.quantity === 1 ? e.portion : `${number(e.quantity)} × ${e.portion || 'portion'}`);

// ---------- reading and writing ----------

/** The day and time a new entry gets, worked out when it's added. */
export type When = () => { date: string; time: string };

/** Changes the log, then every view loads its data again. */
async function change<T>(method: 'POST' | 'PATCH' | 'DELETE', path: string, body?: unknown) {
  const saved = await sendJson<T>(method, `/nutrition/log${path}`, body);
  notifyDataChanged();
  return saved;
}

/** One day of the log, asked for with a POST so its date is in the body. It loads again whenever anything changes. */
export function useFoodDay(date: string | null, numbers: NutritionNumbers) {
  const [data, setData] = useState<FoodDay>();
  const [error, setError] = useState<Error>();
  const [version, setVersion] = useState(0);
  useEffect(() => {
    const again = () => setVersion((v) => v + 1);
    window.addEventListener('healthos:data', again);
    return () => window.removeEventListener('healthos:data', again);
  }, []);
  useEffect(() => {
    // An answer about a day that's no longer the one shown is dropped.
    let alive = true;
    setError(undefined);
    sendJson<FoodDay>('POST', '/nutrition/log/day', date ? { date } : {})
      .then((d) => alive && setData(d))
      .catch((e: Error) => alive && setError(e));
    return () => {
      alive = false;
    };
  }, [date, numbers, version]);
  return { data, error, setData };
}

/** Adding with one tap: it says what was added, and the last one can be taken back. */
function useOneTap(when: When) {
  const save = useAction();
  const [last, setLast] = useState<{ id: string; words: string } | null>(null);
  const add = (entry: Pick<FoodEntry, 'name' | 'values'> & Partial<FoodEntry>, words: string) =>
    save.run(async () => {
      const { id } = await change<FoodEntry>('POST', '', { method: 'quick', ...entry, ...when() });
      setLast({ id, words });
      return true;
    });
  const undo = () =>
    save.run(async () => {
      await change('DELETE', `/${last!.id}`);
      setLast(null);
    });
  const said = (
    <>
      <div className="line small" role="status">
        {last && (
          <>
            Added {last.words}
            <button ref={goOn} type="button" className="btn btn-small" aria-disabled={save.busy || undefined} onClick={() => save.busy || undo()}>
              Undo
            </button>
          </>
        )}
      </div>
      <Problem>{save.error}</Problem>
    </>
  );
  return { add, busy: save.busy, said };
}

// ---------- one entry ----------

/** A dialog for an entry to change, a food from the databases to add, or, with neither, one typed in from its label. */
export function EntrySheet({
  entry,
  food,
  barcode,
  when,
  numbers,
  units,
  onAdded,
  onClose,
}: {
  entry?: FoodEntry;
  food?: FoodResult;
  barcode?: boolean;
  when?: When;
  numbers: NutritionNumbers;
  units: Units;
  onAdded?: () => void;
  onClose: () => void;
}) {
  const form = useId();
  const save = useAction();
  const [start] = useState(() => ({ name: entry?.name ?? '', time: entry?.time ?? when!().time, count: String(entry?.quantity ?? 1) }));
  const [name, setName] = useState(start.name);
  const [time, setTime] = useState(start.time);
  const [count, setCount] = useState(start.count);
  const [portion, setPortion] = useState(0);
  const [typed, setTyped] = useState<Partial<Record<AmountKey, string>>>({});
  const [deleting, setDeleting] = useState(false);
  const many = typedNumber(count);

  /** What isn't typed over follows how many, as it does on the server. */
  const untyped = (k: AmountKey & keyof FoodValues) => {
    const kept = entry?.values[k];
    return kept === undefined ? '' : String(Math.round(((kept * (many > 0 ? many / entry!.quantity : 1)) / perUnit(k, units)) * 10) / 10);
  };
  const edits = (Object.entries(typed) as [AmountKey & keyof FoodValues, string][]).filter(([k, text]) => text !== untyped(k));

  const submit = (e: FormEvent) => {
    e.preventDefault();
    void save.run(async () => {
      // Null takes an amount away.
      const values: Record<string, number | null> = {};
      for (const [k, text] of edits) {
        const v = typedNumber(text);
        if (Number.isNaN(v)) throw new Error(`${nameOf(k)} should be a number.`);
        if (text.trim() || entry) values[k] = text.trim() ? v * perUnit(k, units) : null;
      }
      if (entry) await change('PATCH', `/${entry.id}`, { name, time, quantity: many, ...(Object.keys(values).length ? { values } : {}) });
      else {
        const what = food ? { method: barcode ? 'barcode' : 'search', ref: food.ref, portionIndex: portion, quantity: many } : { method: 'quick', name, values };
        await change('POST', '', { ...what, date: when!().date, time });
      }
      onAdded?.();
      onClose();
    });
  };

  return (
    <Sheet
      title={food?.name ?? (entry ? 'Change this' : 'Type it in')}
      size="sm"
      unsaved={save.busy ? SAVING : name !== start.name || time !== start.time || count !== start.count || portion !== 0 || edits.length > 0}
      onClose={onClose}
      footer={
        <>
          {entry && (
            <button type="button" className="btn btn-danger" disabled={save.busy} onClick={() => setDeleting(true)}>
              Delete entry
            </button>
          )}
          <button className="btn btn-primary" form={form} disabled={save.busy}>
            {save.busy ? 'Saving…' : entry ? 'Save changes' : 'Add to the log'}
          </button>
        </>
      }
    >
      <form id={form} className="stack" onSubmit={submit}>
        {food ? (
          <Field label="Portion">
            <select value={portion} onChange={(e) => setPortion(Number(e.target.value))}>
              {food.portions.map((p, i) => (
                <option key={p.label} value={i}>
                  {p.label}
                </option>
              ))}
            </select>
          </Field>
        ) : (
          <Field label="What was it?" hint={entry ? undefined : 'You can leave this empty.'}>
            <input value={name} onChange={(e) => setName(e.target.value)} maxLength={100} required={Boolean(entry)} />
          </Field>
        )}
        <div className="fields">
          {(entry || food) && (
            <Field label="How many" hint={entry?.portion && `Each is ${entry.portion}`}>
              <input inputMode="decimal" value={count} onChange={(e) => setCount(e.target.value)} required />
            </Field>
          )}
          <Field label="Time">
            <input type="time" value={time} onChange={(e) => setTime(e.target.value)} required />
          </Field>
          {!food &&
            typedKeys(numbers).map((k) => (
              <Field key={k} label={`${nameOf(k)} (${unitOf(k, units)})`}>
                <input inputMode="decimal" value={typed[k] ?? untyped(k)} onChange={(e) => setTyped({ ...typed, [k]: e.target.value })} />
              </Field>
            ))}
        </div>
        {food && many > 0 && numbers !== 'none' && (
          <p className="inset" role="status">
            {inWords(scaled(food.portions[portion].values, many), units) || "The amounts for this food aren't known."}
          </p>
        )}
        <Problem>{save.error}</Problem>
      </form>
      {entry && deleting && (
        <Confirm
          title={`Delete ${entry.name}?`}
          action="Delete entry"
          run={async () => {
            await change('DELETE', `/${entry.id}`);
            onClose();
          }}
          onClose={() => setDeleting(false)}
        >
          It goes from this day's log and its totals. You can't undo this.
        </Confirm>
      )}
    </Sheet>
  );
}

/** Entries as rows. Choosing one opens it, to change or delete. */
function Entries({ entries, numbers, units }: { entries: FoodEntry[]; numbers: NutritionNumbers; units: Units }) {
  const [open, setOpen] = useState<FoodEntry | null>(null);
  return (
    <>
      <div className="rows">
        {entries.map((e) => {
          const { energy_kcal, ...rest } = e.values;
          return (
            <Row
              key={e.id}
              title={e.name}
              note={[[e.time && clockTime(e.time), portionOf(e)].filter(Boolean).join(', '), !isWater(e) && inWords(rest, units), originOf(e)].filter(Boolean).join('. ')}
              value={isWater(e) ? written('water_ml', e.values.water_ml!, units) : energy_kcal === undefined ? undefined : written('energy_kcal', energy_kcal, units)}
              onClick={() => setOpen(e)}
            />
          );
        })}
      </div>
      {open && <EntrySheet entry={open} numbers={numbers} units={units} onClose={() => setOpen((now) => (now === open ? null : now))} />}
    </>
  );
}

// ---------- the panels ----------

/** What was logged here that day, except water, which has its own panel where it can be added to. */
export function Logged({ day, numbers, units }: { day: FoodDay; numbers: NutritionNumbers; units: Units }) {
  const food = day.entries.filter((e) => !isWater(e));
  const elsewhere = day.countedApp && day.countedApp !== 'healthOS';
  return (
    <Panel title="What you logged" note={food.length > 1 && `${food.length} entries`}>
      {food.length ? (
        <Entries entries={food} numbers={numbers} units={units} />
      ) : (
        <Empty title="Nothing logged here">{elsewhere ? `This day's totals come from ${day.countedApp}.` : 'What you add shows here. Choose an entry to change or delete it.'}</Empty>
      )}
    </Panel>
  );
}

/** The day's water, wherever it was logged (`total`, in mL), and one tap to add more. */
export function Water({ day, total, target, when, numbers, units }: { day: FoodDay; total: number; target?: number; when: When; numbers: NutritionNumbers; units: Units }) {
  const tap = useOneTap(when);
  const [other, setOther] = useState('');
  const here = day.entries.filter(isWater);
  const add = (amount: number) => {
    const ml = amount * perUnit('water_ml', units);
    return tap.add({ name: 'Water', values: { water_ml: ml } }, written('water_ml', ml, units));
  };
  const unit = unitOf('water_ml', units);
  return (
    <Panel title="Water" note={target && `Your target is ${written('water_ml', target, units)}`}>
      {total > 0 ? (
        <p className="stat">
          <Amount of="water_ml" v={total} u={units} />
        </p>
      ) : (
        <p className="quiet">None logged.</p>
      )}
      <div className="stack-tight">
        <div className="line">
          {(units === 'imperial' ? [8, 12, 16] : [250, 500, 750]).map((n) => (
            <button key={n} type="button" className="btn btn-small" aria-label={`Add ${n} ${unit}`} disabled={tap.busy} onClick={() => add(n)}>
              <Icon name="plus" size={14} />
              {n} {unit}
            </button>
          ))}
          <form
            className="line nutrition-other"
            onSubmit={async (e) => {
              e.preventDefault();
              const field = e.currentTarget.querySelector('input')!;
              if (!(await add(typedNumber(other)))) return;
              setOther('');
              field.focus();
            }}
          >
            <input className="input" inputMode="decimal" value={other} onChange={(e) => setOther(e.target.value)} aria-label={`Another amount, in ${unit}`} placeholder={`Other ${unit}`} />
            <button className="btn btn-small" disabled={tap.busy || !(typedNumber(other) > 0)}>
              Add
            </button>
          </form>
        </div>
        {tap.said}
      </div>
      {here.length > 0 && (
        <details className="nutrition-drinks">
          <summary className="small">
            {here.length === 1 ? '1 drink' : `${here.length} drinks`} logged here, to change or delete
          </summary>
          <Entries entries={here} numbers={numbers} units={units} />
        </details>
      )}
    </Panel>
  );
}

/**
 * What was logged most in the last month, to log again with one tap. Only for someone who sees every amount: the copy is
 * made from what this page was sent, so an amount they hid would be missing from it.
 */
export function LogAgain({ when, units }: { when: When; units: Units }) {
  const { data } = useApi<FoodLog>('/nutrition/log?days=31');
  const tap = useOneTap(when);
  const often = useMemo(() => {
    const seen = new Map<string, { entry: FoodEntry; times: number }>();
    for (const e of data?.entries ?? []) {
      if (isWater(e) || !Object.keys(e.values).length) continue;
      const key = `${e.name} ${e.portion}`.toLowerCase();
      const times = (seen.get(key)?.times ?? 0) + 1;
      // The newest keeps its place at the end, so of two logged as often, the one had last comes first.
      seen.delete(key);
      seen.set(key, { entry: e, times });
    }
    return [...seen.values()].reverse().sort((a, b) => b.times - a.times).slice(0, 5);
  }, [data]);
  if (!often.length) return null;
  return (
    <div className="stack-tight">
      <div className="line" role="group" aria-label="Log again">
        <span className="small quiet">Log again</span>
        {often.map(({ entry: e }) => (
          <button
            // Not its id: pressing it logs a new one, and the focus stays.
            key={`${e.name} ${e.portion}`}
            type="button"
            className="btn btn-small nutrition-again"
            disabled={tap.busy}
            title={[portionOf(e), inWords(e.values, units)].filter(Boolean).join(', ')}
            onClick={() => tap.add({ name: e.name, portion: e.portion, quantity: e.quantity, values: scaled(e.values, 1 / e.quantity) }, e.name)}
          >
            <Icon name="plus" size={14} />
            <span>{e.name}</span>
          </button>
        ))}
      </div>
      {tap.said}
    </div>
  );
}

/** What the food databases have for some words, or for a barcode's digits. Choosing one asks how much. */
export function Found({ found, usda, when, numbers, units, onAdded }: { found: FoodSearch & { barcode: boolean }; usda: boolean; when: When; numbers: NutritionNumbers; units: Units; onAdded: () => void }) {
  const [food, setFood] = useState(found.results.length === 1 ? found.results[0] : null);
  const databases = `${usda ? 'USDA FoodData Central and ' : ''}Open Food Facts`;
  return (
    <div className="stack-tight" role="group" aria-label="Foods found">
      {found.notes.map((n) => (
        <p key={n} className="small quiet">
          {n}
        </p>
      ))}
      {found.results.length ? (
        <div className="table-wrap rows">
          {found.results.map((f) => (
            <Row
              key={f.ref}
              title={f.name}
              note={[f.brand, f.portions[0].label, usda && databaseOf(f.ref)].filter(Boolean).join(', ')}
              value={f.portions[0].values.energy_kcal === undefined ? undefined : written('energy_kcal', f.portions[0].values.energy_kcal, units)}
              onClick={() => setFood(f)}
            />
          ))}
        </div>
      ) : (
        !found.notes.length && (
          <p>{found.barcode ? `That barcode isn't in ${databases}. ${numbers === 'none' ? 'Search for the food by name instead.' : 'Type in the amounts from its label instead.'}` : 'Nothing found. Try fewer words, or other ones.'}</p>
        )
      )}
      <p className="hint">Foods are from {databases}. healthOS's server sends them your search, never your name.</p>
      {food && <EntrySheet food={food} barcode={found.barcode} when={when} numbers={numbers} units={units} onAdded={onAdded} onClose={() => setFood((now) => (now === food ? null : now))} />}
    </div>
  );
}
