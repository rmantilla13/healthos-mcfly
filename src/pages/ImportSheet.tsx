// Integrations → an export from NOOP or from Fitbit / Google Health: read in this browser (src/import/), shown as what
// was found, then its days sent to POST /api/<source>/import in chunks of whole days. The file itself never leaves the
// device.
import { type ReactNode, useEffect, useRef, useState } from 'react';
import type { Status } from '../../shared/types.ts';
import { LB_PER_KG, fitbitChunks, fitbitFinish, fitbitPreview, fitbitRows, needsWeightUnit, typicalWeight } from '../import/fitbit.ts';
import { noopChunks, noopFinish, noopPreview, noopRows, readNoopZip } from '../import/noop.ts';
import { readFitbitExport } from '../import/readFitbit.ts';
import { fmt, fullDate, notifyDataChanged, sendJson } from '../lib.ts';
import { DropZone, Notice, Problem, Segmented, Sheet } from '../ui/ui.tsx';

type Unit = 'kg' | 'lb';

type Found = {
  counts: [what: string, n: number][];
  days: number;
  firstDate: string | null;
  lastDate: string | null;
  note?: string;
  chunks: () => unknown[];
  finish: () => unknown;
};

type Read = {
  /** Weigh-ins that came without a unit: about what they read, to ask which it is. */
  weight?: number;
  found: (unit: Unit) => Found;
};

type Source = {
  name: string;
  how: ReactNode;
  /** What leaves the browser. */
  sends: string;
  wrongFile: string;
  nothing: string;
  /** What happens to readings that are already there. */
  keeps: string;
  read: (files: File[], on: { timeZone: string; today: string }, progress: (read: number, total: number) => void) => { done: Promise<Read>; cancel: () => void };
};

const days = (n: number) => `${fmt(n)} ${n === 1 ? 'day' : 'days'}`;

const Out = ({ to, children }: { to: string; children: ReactNode }) => (
  <a href={to} target="_blank" rel="noreferrer">
    {children}
  </a>
);

const SOURCES: Record<'noop' | 'fitbit', Source> = {
  noop: {
    name: 'NOOP',
    how: (
      <>
        <p>
          <Out to="https://github.com/ryanbr/noop">NOOP</Out> reads the strap over Bluetooth, with no WHOOP account. Its scores are its own estimates.
        </p>
        <ol className="steps">
          <li>In NOOP, sync your strap. Then open Settings, Backup &amp; restore, Export CSV.</li>
          <li>Save the .zip (on iPhone, to Files), then choose it here.</li>
        </ol>
      </>
    ),
    sends: "per-day readings, each night's sleep times and your workouts",
    wrongFile: 'Choose the .zip NOOP saved. In NOOP, it comes from Settings, Backup & restore, Export CSV.',
    nothing: 'No readings were found in this export. Sync your strap in NOOP, then export again.',
    keeps: "When the WHOOP connection has the same day, WHOOP's own numbers are shown. Apple Health, Fitbit and your own entries stay as they are, and each keeps its source.",
    read: ([file], on) => ({
      cancel: () => {},
      done: (async (): Promise<Read> => {
        const raw = noopRows(await readNoopZip(file), on);
        const { recoveryDays, nights, workouts, ...span } = noopPreview(raw);
        return {
          found: () => ({
            ...span,
            counts: [
              ['Days of recovery and strain', recoveryDays],
              ['Nights of sleep', nights],
              ['Workouts', workouts],
            ],
            note: raw.estimatedDays
              ? `NOOP worked ${raw.estimatedDays === span.days ? 'these out' : `out ${days(raw.estimatedDays)}`} on your phone from the strap's own readings, so recovery, strain and sleep scores are its estimates, not WHOOP's.`
              : undefined,
            chunks: () => noopChunks(raw),
            finish: () => noopFinish(raw),
          }),
        };
      })(),
    }),
  },
  fitbit: {
    name: 'Fitbit',
    how: (
      <>
        <p>Automatic sync needs an approved Google Health app, so your readings come from an export.</p>
        <ol className="steps">
          <li>
            Ask for your Fitbit data at <Out to="https://takeout.google.com">takeout.google.com</Out>. Choose only Fitbit, or Google Health if your account moved to Google.
          </li>
          <li>Choose the .zip here, or the unzipped Fitbit folder. A large export comes as several .zip files: choose them all at once.</li>
        </ol>
      </>
    ),
    sends: "per-day readings and each night's sleep times and stages",
    wrongFile: 'Drop the .zip from Takeout here, or choose the unzipped folder.',
    nothing: 'No Fitbit readings were found here. Choose the export from Takeout with Fitbit (or Google Health) selected.',
    keeps: 'Readings from Apple Health, WHOOP and your own entries stay as they are, and each keeps its source.',
    read(files, { timeZone, today }, progress) {
      const inputs = files.map((file) => ({ file, path: file.webkitRelativePath || file.name }));
      const { done, cancel } = readFitbitExport(inputs, timeZone, ({ read, total }) => progress(read, total));
      return {
        cancel,
        done: done.then((raw): Read => ({
          weight: needsWeightUnit(raw) ? (typicalWeight(raw) ?? undefined) : undefined,
          found(weightUnit) {
            const rows = fitbitRows(raw, { weightUnit, today });
            const p = fitbitPreview(rows);
            return {
              days: p.days,
              firstDate: p.firstDate,
              lastDate: p.lastDate,
              counts: [
                ['Nights of sleep', p.sleepNights],
                ['Days of heart rate', p.heartDays],
                ['Days of resting heart rate', p.restingDays],
                ['Nights of heart rate variability', p.hrvNights],
                ['Nights of breathing rate', p.respNights],
                ['Nights of blood oxygen', p.spo2Nights],
                ['Days of steps', p.stepDays],
                ['Weigh-ins', p.weighIns],
              ],
              chunks: () => fitbitChunks(rows),
              finish: () => fitbitFinish(rows),
            };
          },
        })),
      };
    },
  },
};

/** Days in the person's zone (Settings), else this device's: exports write many times in UTC, and days are local. */
function calendarOf({ settings }: Status) {
  try {
    return new Intl.DateTimeFormat('en-CA', { timeZone: settings.timeZone ?? undefined });
  } catch {
    return new Intl.DateTimeFormat('en-CA');
  }
}

/** How far along something is, in words and as a bar. */
export const Progress = ({ value, max, children }: { value: number; max: number; children: ReactNode }) => (
  <div role="status">
    <label className="stack-tight">
      {children}
      <progress value={value} max={max || 1} />
    </label>
  </div>
);

type Phase =
  | { kind: 'choose'; error?: string }
  | { kind: 'reading'; read: number; total: number }
  | { kind: 'preview'; read: Read }
  | { kind: 'sending'; sent: number; total: number }
  | { kind: 'done'; days: number }
  | { kind: 'failed'; message: string; found: Found; chunks: unknown[]; next: number };

/**
 * `children`: what's here from this source already, above the way to import more. Closed while it sends, it carries on:
 * `onStop` says why it stopped (null once it's going again), for the page to show.
 */
export function ImportSheet({
  from,
  title,
  status,
  refresh,
  onStop,
  onClose,
  children,
}: {
  from: 'noop' | 'fitbit';
  title: string;
  status: Status;
  refresh: () => void;
  onStop: (why: string | null) => void;
  onClose: () => void;
  children?: ReactNode;
}) {
  const source = SOURCES[from];
  const [phase, setPhase] = useState<Phase>({ kind: 'choose' });
  const [folder, setFolder] = useState(false);
  const [unit, setUnit] = useState<Unit | ''>('');
  // Which read is the latest: one that was stopped has nothing more to say.
  const turn = useRef(0);
  const cancel = useRef(() => {});
  useEffect(() => () => cancel.current(), []);

  async function read(files: File[]) {
    // Files from a chosen folder say where in it they were; anything else has to be a .zip.
    const usable = files.filter((f) => f.webkitRelativePath || /\.zip$/i.test(f.name));
    if (!usable.length) return setPhase({ kind: 'choose', error: source.wrongFile });
    const mine = ++turn.current;
    const say = (next: Phase) => turn.current === mine && setPhase(next);
    setUnit('');
    setPhase({ kind: 'reading', read: 0, total: 0 });
    const calendar = calendarOf(status);
    const job = source.read(usable, { timeZone: calendar.resolvedOptions().timeZone, today: calendar.format(new Date()) }, (n, total) => say({ kind: 'reading', read: n, total }));
    cancel.current = job.cancel;
    try {
      say({ kind: 'preview', read: await job.done });
    } catch (e) {
      say({ kind: 'choose', error: (e as Error).message });
    }
  }

  function startOver() {
    turn.current++;
    cancel.current();
    setPhase({ kind: 'choose' });
  }

  async function send(found: Found, chunks = found.chunks(), next = 0) {
    onStop(null);
    for (let i = next; i <= chunks.length; i++) {
      setPhase({ kind: 'sending', sent: i, total: chunks.length });
      try {
        // The last call says what the whole import held, for Integrations to show.
        if (i < chunks.length) await sendJson('POST', `/${from}/import`, chunks[i]);
        else await sendJson('POST', `/${from}/import/finish`, found.finish());
      } catch (e) {
        const message = (e as Error).message;
        setPhase({ kind: 'failed', message, found, chunks, next: i });
        onStop(message);
        return refresh();
      }
    }
    setPhase({ kind: 'done', days: found.days });
    refresh();
    notifyDataChanged();
  }

  // The weigh-ins are counted as if their unit were known, so they show before it's chosen.
  const found = phase.kind === 'preview' ? phase.read.found(unit || 'kg') : null;
  const weight = phase.kind === 'preview' ? phase.read.weight : undefined;

  return (
    <Sheet
      title={title}
      onClose={onClose}
      footer={
        phase.kind === 'reading' ? (
          <button type="button" className="btn" onClick={startOver}>
            Stop
          </button>
        ) : found ? (
          <>
            <button type="button" className="btn" onClick={startOver}>
              Choose another
            </button>
            {found.days > 0 && (
              <button type="button" className="btn btn-primary" disabled={weight !== undefined && !unit} onClick={() => void send(found)}>
                Import
              </button>
            )}
          </>
        ) : phase.kind === 'failed' ? (
          <>
            <button type="button" className="btn" onClick={onClose}>
              Close
            </button>
            <button type="button" className="btn btn-primary" onClick={() => void send(phase.found, phase.chunks, phase.next)}>
              Try again
            </button>
          </>
        ) : phase.kind === 'done' ? (
          <button type="button" className="btn btn-primary" onClick={onClose}>
            Done
          </button>
        ) : undefined
      }
    >
      {phase.kind === 'choose' && (
        <>
          {children}
          {source.how}
          <div className="stack-tight">
            {from === 'fitbit' && (
              <div>
                <Segmented
                  label="What you have"
                  value={folder ? 'folder' : 'zip'}
                  onChange={(v) => setFolder(v === 'folder')}
                  options={[
                    { value: 'zip', label: 'Zip files' },
                    { value: 'folder', label: 'Folder' },
                  ]}
                />
              </div>
            )}
            <DropZone
              key={String(folder)}
              button={folder ? 'Choose folder' : 'Choose .zip'}
              hint={folder ? undefined : 'Or drop it here'}
              accept={folder ? undefined : '.zip,application/zip'}
              multiple={from === 'fitbit'}
              folder={folder}
              onFiles={(files) => void read(files)}
            />
            <Problem>{phase.error}</Problem>
          </div>
          <p className="small quiet">
            healthOS reads the export here, in this browser; only {source.sends} are sent to your account. Nothing else about the file leaves this device.
          </p>
        </>
      )}

      {phase.kind === 'reading' && (
        <>
          <Progress value={phase.read} max={phase.total}>
            Reading your export…
          </Progress>
          <p className="small quiet">It stays on this device while it's read.</p>
        </>
      )}

      {found && found.days === 0 && (
        <Notice tone="error" icon="alert">
          {source.nothing}
        </Notice>
      )}
      {found && found.days > 0 && (
        <>
          <div role="status">
            <h3>Found {days(found.days)}</h3>
            {found.firstDate && found.lastDate && (
              <p className="quiet">
                From {fullDate(found.firstDate)} to {fullDate(found.lastDate)}
              </p>
            )}
          </div>
          <dl className="stats">
            {found.counts.map(
              ([what, n]) =>
                n > 0 && (
                  <div key={what}>
                    <dt>{what}</dt>
                    <dd className="stat">{fmt(n)}</dd>
                  </div>
                ),
            )}
          </dl>
          {weight !== undefined && (
            <div className="stack-tight">
              <p>Your weigh-ins read about {fmt(weight, weight % 1 ? 1 : 0)}. The export doesn't say which unit: are they in kilograms or pounds?</p>
              <div className="line">
                <Segmented
                  label="Unit of your weigh-ins"
                  value={unit}
                  onChange={setUnit}
                  options={[
                    { value: 'kg', label: 'Kilograms' },
                    { value: 'lb', label: 'Pounds' },
                  ]}
                />
                {unit === 'lb' && <span className="small quiet">That's {fmt(weight / LB_PER_KG, 1)} kg</span>}
              </div>
            </div>
          )}
          <div className="stack-tight small quiet">
            {found.note && <p>{found.note}</p>}
            <p>
              Days already imported from {source.name} are updated from this export. {source.keeps}
            </p>
          </div>
        </>
      )}

      {phase.kind === 'sending' && (
        <>
          <Progress value={phase.sent} max={phase.total}>
            Sending… {fmt(Math.min(phase.sent + 1, phase.total))} of {fmt(phase.total)}
          </Progress>
          <p className="small quiet">You can close this. It carries on while healthOS is open.</p>
        </>
      )}

      {phase.kind === 'done' && (
        <div role="status">
          <Notice icon="check">
            Imported {days(phase.days)}. These readings are marked as {source.name}.
          </Notice>
        </div>
      )}

      {phase.kind === 'failed' && (
        <Notice tone="error" icon="alert">
          Sending stopped: {phase.message} The days already sent are saved; try again to send the rest.
        </Notice>
      )}
    </Sheet>
  );
}
