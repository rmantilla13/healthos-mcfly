// The way to log on Nutrition's first tab: one field for what you had, typed or spoken, a photo of it, or a barcode's
// digits. McFly estimates the amounts, and nothing counts until the person has checked them; the food databases are
// searched instead when they ask, or when there's no AI key. Words, photos and dates go in a request's body, and healthOS
// keeps neither the words nor the photo.
import { type FormEvent, type KeyboardEvent, type ReactNode, useEffect, useId, useRef, useState } from 'react';
import { AI_PROVIDERS, type AiProvider, type AiStatus } from '../../shared/ai.ts';
import type { FoodDay } from '../../shared/foodday.ts';
import type { FoodEstimate, FoodSearch, FoodValues, NutritionNumbers, Units } from '../../shared/types.ts';
import { Icon } from '../components/Icon.tsx';
import { useVoiceNote } from '../hooks/useVoiceNote.ts';
import { fmtDate, notifyDataChanged, sendJson, typedNumber, useApi } from '../lib.ts';
import { Field, Panel, Problem, useAction } from '../ui/ui.tsx';
import { EntrySheet, Found, LogAgain, type When, inWords, scaled } from './FoodLog.tsx';

/** The longest description the server takes. */
const MAX_WORDS = 1000;
/** Long edge of a photo sent for an estimate: plenty to tell foods apart. */
const PHOTO_EDGE = 1280;
const COMPANY: Record<AiProvider, string> = { anthropic: 'Anthropic', openai: 'OpenAI', gemini: 'Google' };
const KEY = Object.fromEntries(AI_PROVIDERS.map((p) => [p.provider, p.label])) as Record<AiProvider, string>;

type Photo = { mediaType: 'image/jpeg'; data: string };
type Shared = { day: FoodDay; numbers: NutritionNumbers; units: Units };

/** A photo as a JPEG address, made smaller on this device, which also drops where and with what it was taken. */
async function shrink(file: File) {
  const url = URL.createObjectURL(file);
  try {
    const img = new Image();
    img.src = url;
    await img.decode();
    const scale = Math.min(1, PHOTO_EDGE / Math.max(img.naturalWidth, img.naturalHeight));
    const canvas = document.createElement('canvas');
    canvas.width = Math.round(img.naturalWidth * scale);
    canvas.height = Math.round(img.naturalHeight * scale);
    canvas.getContext('2d')!.drawImage(img, 0, 0, canvas.width, canvas.height);
    return canvas.toDataURL('image/jpeg', 0.85);
  } catch {
    throw new Error("That photo couldn't be opened here. Try a JPEG or PNG, or describe it instead.");
  } finally {
    URL.revokeObjectURL(url);
  }
}

/** What an estimate was made from, then what to change about it, within the server's limit. */
function corrected(before: string, change: string) {
  const tail = `. Correction: ${change}`;
  if (!before || tail.length >= MAX_WORDS) return change.slice(0, MAX_WORDS);
  return before.replace(/[\s.]+$/, '').slice(0, MAX_WORDS - tail.length) + tail;
}

/** Said wherever something is about to be logged on another day than today. */
const forDay = (date: string) => `For ${fmtDate(date, { weekday: 'long', month: 'long', day: 'numeric' })}`;

/** A panel's title. When the panel takes another's place, the title takes the focus that would otherwise be lost. */
function Title({ focus, children }: { focus: boolean; children: ReactNode }) {
  const ref = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    if (focus) ref.current?.focus();
    // Only as it appears.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  return (
    <span ref={ref} tabIndex={-1}>
      {children}
    </span>
  );
}

/** The composer, or, while an estimate waits to be checked, the estimate. */
export function AddFood({ day, setDay, when, compose, numbers, units }: Shared & { setDay: (change: (d: FoodDay | undefined) => FoodDay | undefined) => void; when: When; compose: boolean }) {
  const ask = useAction();
  // What the waiting estimate was made from, in memory only, so a correction can send it again.
  const made = useRef<{ batch: string; words: string; photo: Photo | null; note: string } | null>(null);
  const swapped = useRef(false);

  const estimate = async (words: string, photo: Photo | null, at: ReturnType<When>) => {
    const r = await ask.run(() => sendJson<FoodEstimate>('POST', '/nutrition/estimate', { description: words, image: photo, ...at }));
    if (!r) return;
    made.current = { batch: r.batch, words, photo, note: r.note };
    swapped.current = true;
    // Shown at once; the day then loads again with the same estimate in it.
    setDay((d) => d && { ...d, drafts: r.drafts, draftBatch: r.drafts.length ? r.batch : null });
    if (!r.drafts.length) ask.setError(r.note);
    notifyDataChanged();
  };

  if (!day.draftBatch || !day.drafts.length)
    return <Composer day={day} numbers={numbers} units={units} when={when} compose={compose} focus={swapped.current} busy={ask.busy} error={ask.error} onEstimate={(words, photo) => estimate(words, photo, when())} />;

  const mine = made.current?.batch === day.draftBatch ? made.current : null;
  return (
    <Review
      key={day.draftBatch}
      day={day}
      numbers={numbers}
      units={units}
      note={mine?.note}
      focus={swapped.current}
      busy={ask.busy}
      error={ask.error}
      onCorrect={(change) => {
        const before = mine ? mine.words : day.drafts.map((d) => (d.portion ? `${d.name} (${d.portion})` : d.name)).join('; ');
        return estimate(corrected(before, change), mine?.photo ?? null, { date: day.drafts[0].date, time: day.drafts[0].time });
      }}
      onDone={() => {
        swapped.current = true;
        setDay((d) => d && { ...d, drafts: [], draftBatch: null });
        notifyDataChanged();
      }}
    />
  );
}

function Composer({ day, numbers, units, when, compose, focus, busy, error, onEstimate }: Shared & { when: When; compose: boolean; focus: boolean; busy: boolean; error: string | null; onEstimate: (words: string, photo: Photo | null) => void }) {
  const { can } = day;
  const id = useId();
  const field = useRef<HTMLTextAreaElement>(null);
  const file = useRef<HTMLInputElement>(null);
  const [text, setText] = useState('');
  const [photo, setPhoto] = useState<string | null>(null);
  const [found, setFound] = useState<(FoodSearch & { barcode: boolean }) | null>(null);
  const [typing, setTyping] = useState(false);
  const look = useAction();
  const all = can.estimate && can.voice;
  const { data: ai } = useApi<AiStatus>(all ? null : '/ai');
  const voice = useVoiceNote({
    enabled: Boolean(can.voice),
    onText: (words) => {
      setText((t) => (t.trim() ? `${t.trimEnd()} ${words}` : words));
      field.current?.focus();
    },
  });

  useEffect(() => {
    if (compose) field.current?.focus();
  }, [compose]);

  const words = text.replace(/\s+/g, ' ').trim();
  const barcode = /^[\d\s-]{8,}$/.test(words);
  const estimates = can.estimate && !barcode;
  const search = () => look.run(async () => setFound({ ...(await sendJson<FoodSearch>('POST', '/nutrition/foods/search', { query: words })), barcode }));
  const submit = (e: FormEvent) => {
    e.preventDefault();
    look.setError(null);
    if (estimates) onEstimate(words, photo ? { mediaType: 'image/jpeg', data: photo.slice(photo.indexOf(',') + 1) } : null);
    else void search();
  };
  // Enter sends and Shift+Enter starts a new line, except on a touch keyboard, or while a word is still being composed.
  const onKeyDown = (e: KeyboardEvent<HTMLTextAreaElement>) => {
    if (e.key !== 'Enter' || e.shiftKey || e.nativeEvent.isComposing || matchMedia('(pointer: coarse)').matches) return;
    e.preventDefault();
    if (words || photo) e.currentTarget.form!.requestSubmit();
  };
  const waiting = busy || look.busy;
  const talk = { idle: 'Hold to talk', starting: 'Starting', recording: `${voice.byKey ? 'Press' : 'Let go'} to stop, 0:${String(voice.seconds).padStart(2, '0')}`, transcribing: 'Writing it down' }[voice.state];

  return (
    <Panel title={<Title focus={focus}><label htmlFor={id}>What did you have?</label></Title>} note={day.date !== day.today && forDay(day.date)}>
      <form className="stack-tight" onSubmit={submit}>
        <textarea
          id={id}
          ref={field}
          className="input"
          rows={2}
          maxLength={MAX_WORDS}
          value={text}
          disabled={busy}
          onChange={(e) => {
            setText(e.target.value);
            setFound(null);
          }}
          onKeyDown={onKeyDown}
          placeholder={can.estimate ? 'Two eggs on toast and a coffee' : 'Greek yogurt, or the number under a barcode'}
        />
        {photo && (
          <div className="line">
            <img className="nutrition-photo" src={photo} alt="The photo you chose" />
            <button type="button" className="btn btn-small" disabled={busy} onClick={() => setPhoto(null)}>
              Remove the photo
            </button>
          </div>
        )}
        <div className="line">
          {can.estimate && (
            <>
              <button type="button" className="btn" disabled={busy} onClick={() => file.current?.click()}>
                <Icon name="camera" />
                Photo
              </button>
              {/* Its value is cleared so the same photo can be chosen twice. */}
              <input
                ref={file}
                type="file"
                accept="image/*"
                hidden
                onChange={(e) => {
                  const chosen = e.target.files?.[0];
                  e.target.value = '';
                  if (chosen) void look.run(async () => setPhoto(await shrink(chosen)));
                }}
              />
            </>
          )}
          {can.voice && (
            <button type="button" className="btn nums nutrition-talk" disabled={busy} aria-pressed={voice.state === 'recording'} {...voice.bind}>
              <Icon name="mic" />
              {talk}
            </button>
          )}
          <span className="line push">
            {estimates && (
              <button type="button" className="btn" disabled={waiting || words.length < 2} onClick={search}>
                Search foods
              </button>
            )}
            <button className="btn btn-primary" disabled={waiting || !(estimates ? words || photo : words.length > 1)}>
              {estimates ? (busy ? 'Working it out' : numbers === 'none' ? 'Make the list' : 'Estimate') : look.busy ? 'Searching' : barcode ? 'Look it up' : 'Search foods'}
            </button>
          </span>
        </div>
        <p role="status" className="sr-only">
          {busy ? 'McFly is working it out' : voice.state === 'idle' ? '' : talk}
        </p>
        <Problem>{look.error ?? voice.error ?? error}</Problem>
      </form>
      {found && (
        <Found
          key={found.results.map((f) => f.ref).join()}
          found={found}
          usda={can.usda}
          when={when}
          numbers={numbers}
          units={units}
          onAdded={() => {
            setFound(null);
            setText('');
          }}
        />
      )}
      {can.estimate && (
        <p className="hint">
          McFly {numbers === 'none' ? 'makes a list of what it was' : 'works out the amounts'}, and nothing is saved until you check it.{numbers !== 'none' && ' A few words about oil, sauces or portion size help most.'} Your words and photos go to {COMPANY[can.estimateProvider ?? 'anthropic']} for that, and healthOS doesn't
          keep them. {can.estimateSource === 'own' ? `It uses your own ${KEY[can.estimateProvider ?? 'anthropic']} key.` : 'Each one counts as a McFly question.'}
          {can.voice && can.estimateProvider !== 'openai' && ' OpenAI writes down what you say first.'}
        </p>
      )}
      {!all && ai?.byok && (
        <p className="hint">
          <a href="#/profile?connect=openai">Add your OpenAI key</a> {can.estimate ? 'to say it out loud instead.' : 'and McFly can work out the amounts from your words, your voice or a photo.'}
        </p>
      )}
      {numbers === 'all' && <LogAgain key={day.date} when={when} units={units} />}
      {numbers !== 'none' && (
        <p className="line">
          Know the amounts?
          <button type="button" className="btn btn-small" onClick={() => setTyping(true)}>
            Type them in
          </button>
        </p>
      )}
      {typing && <EntrySheet when={when} numbers={numbers} units={units} onClose={() => setTyping(false)} />}
    </Panel>
  );
}

/** An estimate to check: change a name or how many, leave something out, or tell McFly what's wrong. Then it's saved. */
function Review({ day, numbers, units, note, focus, busy, error, onCorrect, onDone }: Shared & { note?: string; focus: boolean; busy: boolean; error: string | null; onCorrect: (change: string) => void; onDone: () => void }) {
  const batch = day.draftBatch;
  const [items, setItems] = useState(() => day.drafts.map((draft) => ({ draft, name: draft.name, count: String(draft.quantity) })));
  const [time, setTime] = useState(day.drafts[0].time);
  const [change, setChange] = useState('');
  const save = useAction();
  const waiting = busy || save.busy;
  const edit = (id: string, to: { name?: string; count?: string }) => setItems((all) => all.map((x) => (x.draft.id === id ? { ...x, ...to } : x)));
  const amounts = items.map(({ draft, count }) => scaled(draft.values, (typedNumber(count) || 0) / draft.quantity));
  const total: FoodValues = {};
  for (const v of amounts) for (const k of Object.keys(v) as (keyof FoodValues)[]) total[k] = (total[k] ?? 0) + v[k]!;

  const keep = () =>
    save.run(async () => {
      for (const { draft, name, count } of items) {
        const quantity = typedNumber(count);
        if (name !== draft.name || quantity !== draft.quantity || time !== draft.time) await sendJson('PATCH', `/nutrition/log/${draft.id}`, { name, quantity, ...(time && { time }) });
      }
      await sendJson('POST', '/nutrition/log/save', { batch, ids: items.map((x) => x.draft.id) });
      onDone();
    });
  const discard = () =>
    save.run(async () => {
      await sendJson('POST', '/nutrition/log/discard', { batch });
      onDone();
    });

  return (
    <Panel title={<Title focus={focus}>Check this before it's saved</Title>} note={day.drafts[0].date !== day.today && forDay(day.drafts[0].date)}>
      {note && <p>{note}</p>}
      {numbers !== 'none' && <p className="quiet">These are rough{numbers === 'all' && ', often a third off on calories'}. You can change them here, or any time after.</p>}
      <ul className="rows">
        {items.map(({ draft, name, count }, i) => (
          <li key={draft.id} className="nutrition-draft">
            <input className="input" aria-label="Name" value={name} maxLength={100} onChange={(e) => edit(draft.id, { name: e.target.value })} />
            <input className="input" aria-label={`How many: ${name}`} inputMode="decimal" value={count} onChange={(e) => edit(draft.id, { count: e.target.value })} />
            <p className="small">
              × {draft.portion || 'portion'}
              <span className="quiet">{inWords(amounts[i], units)}</span>
            </p>
            <button type="button" className="icon-btn" aria-label={`Leave out ${name}`} title="Leave out" onClick={() => setItems(items.filter((x) => x.draft !== draft))}>
              <Icon name="x" />
            </button>
          </li>
        ))}
      </ul>
      {items.length > 1 && numbers !== 'none' && (
        <p>
          <span className="quiet">Together</span> {inWords(total, units)}
        </p>
      )}
      <form
        className="nutrition-change"
        onSubmit={(e) => {
          e.preventDefault();
          onCorrect(change.trim());
        }}
      >
        <Field label="Something wrong?">
          <input value={change} maxLength={300} onChange={(e) => setChange(e.target.value)} placeholder="The coffee had no milk" />
        </Field>
        <button className="btn" disabled={waiting || !change.trim()}>
          {busy ? 'Working it out' : 'Estimate again'}
        </button>
      </form>
      <Problem>{save.error ?? error}</Problem>
      <div className="line">
        <label className="line">
          Time
          <input className="input nutrition-time" type="time" value={time} onChange={(e) => setTime(e.target.value)} />
        </label>
        <span className="line push">
          <button type="button" className="btn" disabled={waiting} onClick={discard}>
            Discard
          </button>
          <button type="button" className="btn btn-primary" disabled={waiting || !items.length} onClick={keep}>
            {items.length === 1 ? 'Save it' : `Save ${items.length} items`}
          </button>
        </span>
      </div>
      <p role="status" className="sr-only">
        {busy ? 'McFly is working it out' : ''}
      </p>
    </Panel>
  );
}
