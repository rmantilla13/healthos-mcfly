// Integrations: where readings come from. One row a source: what it brings, how it stands, when it last sent something
// and one button. The rest of a source is in its sheet: WHOOP's syncing, the Apple Health export and the iPhone app's
// token, and the exports from NOOP and Fitbit (ImportSheet.tsx). Then, on the owner's own machine, the demo data.
import '../styles/integrations.css';
import { type ReactNode, useEffect, useRef, useState } from 'react';
import type { Settings, Status } from '../../shared/types.ts';
import { Icon } from '../components/Icon.tsx';
import { copyText, fmt, fmtDate, fullDate, localDay, notifyDataChanged, relativeDay, sendJson, uploadFile } from '../lib.ts';
import { Confirm, DropZone, Notice, Panel, Problem, Row, Segmented, Sheet, useAction } from '../ui/ui.tsx';
import { ImportSheet, Progress } from './ImportSheet.tsx';

function ago(iso: string) {
  const mins = Math.round((Date.now() - Date.parse(iso)) / 60_000);
  if (mins < 1) return 'just now';
  if (mins < 60) return `${mins} min ago`;
  if (mins < 48 * 60) return `${Math.round(mins / 60)} h ago`;
  // The moment's day on this device's calendar.
  const day = new Date(iso).toLocaleDateString('en-CA');
  return mins < 6 * 24 * 60 ? relativeDay(day, localDay()) : fullDate(day);
}

/** ", Mar 2021 to Oct 2026": the months an import covers. */
function span(first: string | null, last: string | null) {
  if (!first || !last) return '';
  const [a, b] = [first, last].map((d) => fmtDate(d, { month: 'short', year: 'numeric' }));
  return a === b ? `, ${a}` : `, ${a} to ${b}`;
}

const count = (n: number, one: string) => `${fmt(n)} ${one}${n === 1 ? '' : 's'}`;

type Props = { status: Status; refresh: () => void };

/** `state` in a word and `when` it last sent something. `children` is its one button. */
function Source({ name, state, when, brings, problem, children }: { name: string; state: string; when?: ReactNode; brings: ReactNode; problem?: string | null; children?: ReactNode }) {
  return (
    <div className="source">
      <h3>{name}</h3>
      <div className="source-state">
        {problem ? (
          <span className="chip" data-tone="error">
            Needs attention
          </span>
        ) : /^Not /.test(state) ? (
          <p className="quiet">{state}</p>
        ) : (
          <span className="chip">{state}</span>
        )}
        {when && <p className="small quiet">{when}</p>}
      </div>
      <div className="source-about">
        <p className="quiet">{brings}</p>
        <Problem>{problem}</Problem>
      </div>
      <div className="source-do">{children}</div>
    </div>
  );
}

/** Opens a source's sheet. Its name is read out, since every row's button says the same. */
const Open = ({ name, onClick, children }: { name: string; onClick: () => void; children: string }) => (
  <button type="button" className="btn" onClick={onClick}>
    {children}
    <span className="sr-only"> {name}</span>
  </button>
);

export function Integrations({ status, params, refresh, signedIn }: Props & { params: URLSearchParams; signedIn: boolean }) {
  const isAdmin = status.user.role === 'admin';
  const whoop = params.get('whoop');
  return (
    <>
      {whoop === 'connected' && <Notice icon="check">WHOOP connected. Your last year is syncing now.</Notice>}
      {whoop === 'error' && (
        <Notice tone="error" icon="alert">
          {/* The reason can be WHOOP's own technical wording, so only admins see it. */}
          {isAdmin || !status.hosted ? `WHOOP connection failed: ${(params.get('message') ?? 'no reason given').replace(/\.$/, '')}. Try connecting again.` : "WHOOP didn't connect. Try connecting again."}
        </Notice>
      )}
      {whoop === 'not-configured' && (
        <Notice tone="error" icon="alert">
          {!status.hosted
            ? 'Add your WHOOP client ID and secret to .env first. The steps are under Set up, next to WHOOP.'
            : isAdmin
              ? "WHOOP isn't set up yet. Add WHOOP_CLIENT_ID and WHOOP_CLIENT_SECRET to the Vercel project, then redeploy."
              : "WHOOP isn't available here yet."}
        </Notice>
      )}

      <Panel title="Where your readings come from">
        <div className="rows">
          <Whoop status={status} refresh={refresh} />
          <Apple status={status} refresh={refresh} signedIn={signedIn} />
          <Export from="noop" status={status} refresh={refresh} />
          <Export from="fitbit" status={status} refresh={refresh} />
        </div>
        <p className="small quiet">
          Every reading keeps its source and date. Disconnecting stops access; previously imported measurements stay in your records. Nutrition logs do not measure glucose,
          inflammation or water retention.
        </p>
      </Panel>

      {/* Demo rows are seeded only in a local database, for the owner. */}
      {!status.hosted && status.user.id === 'owner' && <Demo status={status} refresh={refresh} />}
    </>
  );
}

// ---------- WHOOP ----------

function Whoop({ status, refresh }: Props) {
  const w = status.whoop;
  const [open, setOpen] = useState(false);
  const action = useAction();
  const post = (path: string, body?: unknown) => action.run(() => sendJson('POST', path, body).finally(refresh));
  const waiting = w.syncing || action.busy;

  const failed = w.lastError && `Last sync failed: ${w.lastError}`;
  const synced = w.syncing
    ? 'Syncing now…'
    : `${w.lastSync ? `Synced ${ago(w.lastSync)}` : 'Not synced yet'}. Syncs every hour${status.hosted ? '' : ' while healthOS is running'}.`;
  const [state, when] = w.connected
    ? ['Connected', synced]
    : w.configured
      ? ['Not connected', "You'll sign in on WHOOP's site and come straight back."]
      : !status.hosted
        ? ['Not set up', 'Needs a WHOOP developer app.']
        : status.user.role === 'admin'
          ? ['Not set up', 'Add WHOOP_CLIENT_ID and WHOOP_CLIENT_SECRET to the Vercel project, then redeploy.']
          : ['Not available yet', "WHOOP isn't turned on here yet. Ask the admin if you'd like to use it."];

  return (
    <>
      <Source
        name="WHOOP"
        state={state}
        when={when}
        brings={`Recovery, strain, sleep, heart rate, heart rate variability, breathing rate, blood oxygen, skin temperature, steps and workouts.${
          w.configured && !w.connected ? ' Imports your last year right away, then the rest of your history.' : ''
        }`}
        problem={failed}
      >
        {w.connected ? (
          <Open name="WHOOP" onClick={() => setOpen(true)}>
            Manage
          </Open>
        ) : w.configured ? (
          <a className="btn" href="/api/whoop/connect">
            Connect<span className="sr-only"> WHOOP</span>
          </a>
        ) : (
          !status.hosted && (
            <Open name="WHOOP" onClick={() => setOpen(true)}>
              Set up
            </Open>
          )
        )}
      </Source>

      {open && w.connected && (
        <Sheet title="WHOOP" onClose={() => setOpen(false)}>
          <div role="status">
            <p>{synced}</p>
            <Problem>{failed}</Problem>
          </div>
          <div className="rows">
            <Row
              title="Get the latest readings"
              value={
                <button type="button" className="btn" disabled={waiting} onClick={() => void post('/sync')}>
                  Sync now
                </button>
              }
            />
            <Row
              title="Get the last year again"
              note="If days are missing or look wrong"
              value={
                <button type="button" className="btn" disabled={waiting} onClick={() => void post('/whoop/sync', { full: true })}>
                  Re-sync full year
                </button>
              }
            />
            <Row
              title="Stop reading from WHOOP"
              note="Measurements already imported stay in your records"
              value={
                <button type="button" className="btn" disabled={action.busy} onClick={() => void post('/whoop/disconnect')}>
                  Disconnect
                </button>
              }
            />
          </div>
          <Problem>{action.error}</Problem>
        </Sheet>
      )}

      {open && !w.configured && (
        <Sheet title="Set up a WHOOP developer app" onClose={() => setOpen(false)}>
          <ol className="steps">
            <li>
              Sign in at{' '}
              <a href="https://developer.whoop.com" target="_blank" rel="noreferrer">
                developer.whoop.com
              </a>{' '}
              with your WHOOP account and create an app.
            </li>
            <li>
              Add this redirect URL to the app:
              <CopyField value={w.redirectUri} />
            </li>
            <li>Select every read scope (recovery, cycles, sleep, workout, profile, body measurement).</li>
            <li>
              Copy <code>.env.example</code> to <code>.env</code>, paste the client ID and secret, then restart <code>npm run dev</code>.
            </li>
          </ol>
        </Sheet>
      )}
    </>
  );
}

// ---------- exports from NOOP and Fitbit ----------

const EXPORTS = {
  noop: {
    name: 'WHOOP strap with NOOP',
    brings: 'Recovery, strain, sleep, heart rate, heart rate variability, breathing rate, blood oxygen and workouts, with no WHOOP account.',
    remove: 'Remove NOOP data',
    ask: 'Remove all imported NOOP data from healthOS? NOOP, your strap and the export file are not affected.',
  },
  fitbit: {
    name: 'Fitbit / Google Health',
    brings: 'Sleep, steps, heart rate, heart rate variability, breathing rate, blood oxygen, weight and body fat, from your data export.',
    remove: 'Remove Fitbit data',
    ask: 'Remove all imported Fitbit data from healthOS? Your Fitbit account and the export file are not affected.',
  },
};

/** Why the last import stopped. Kept outside the page: one that's sending carries on after you leave it. */
const stops: { noop?: string | null; fitbit?: string | null } = {};

function Export({ from, status, refresh }: Props & { from: 'noop' | 'fitbit' }) {
  const { name, brings, remove, ask } = EXPORTS[from];
  const [open, setOpen] = useState(false);
  const [stopped, setStopped] = useState(stops[from] ?? null);
  // Missing from servers older than these imports; there's nothing imported then.
  const last = status[from]?.lastImport ?? null;
  const workouts = (from === 'noop' && status.noop?.lastImport?.workouts) || 0;
  // The iPhone app reads the strap too, and sends what it finds.
  const sync = (from === 'noop' && status.noop?.lastSync) || null;
  const synced = sync && `Synced from iPhone ${ago(sync.syncedAt)}`;

  return (
    <>
      <Source
        name={name}
        state={sync ? 'Connected' : last ? 'Imported' : 'Not connected'}
        when={synced ?? (last && ago(last.importedAt))}
        brings={brings}
        problem={stopped && `The import stopped: ${stopped} The days already sent are saved. Import the same export again to send the rest.`}
      >
        <Open name={name} onClick={() => setOpen(true)}>
          {last || sync ? 'Manage' : 'Import'}
        </Open>
      </Source>
      {open && (
        <ImportSheet from={from} title={name} status={status} refresh={refresh} onStop={(why) => setStopped((stops[from] = why))} onClose={() => setOpen(false)}>
          {(last || sync) && (
            <Held
              title={last ? `Imported ${ago(last.importedAt)}` : synced}
              note={last && `${count(last.days, 'day')}${span(last.firstDate, last.lastDate)}${workouts ? `, with ${count(workouts, 'workout')}` : ''}`}
            >
              <Remove from={from} label={remove} refresh={refresh}>
                {ask}
                {sync && ' This also removes what the iPhone app sent, and it may not send the older days again.'}
              </Remove>
            </Held>
          )}
        </ImportSheet>
      )}
    </>
  );
}

/** What's here from a source already, with the way to remove it. */
const Held = ({ title, note, children }: { title: ReactNode; note?: ReactNode; children?: ReactNode }) => (
  <div className="rows">
    <Row title={title} note={note} value={children} />
  </div>
);

function Remove({ from, label, refresh, children }: { from: 'apple' | 'noop' | 'fitbit'; label: string; refresh: () => void; children: ReactNode }) {
  const [asking, setAsking] = useState(false);
  return (
    <>
      <button type="button" className="btn" aria-label={label} onClick={() => setAsking(true)}>
        Remove
      </button>
      {asking && (
        <Confirm
          title={label}
          action={label}
          onClose={() => setAsking(false)}
          run={async () => {
            await sendJson('POST', `/${from}/clear`);
            refresh();
            notifyDataChanged();
          }}
        >
          {children}
        </Confirm>
      )}
    </>
  );
}

// ---------- Apple Health ----------

const TERMINAL = (
  <code>
    npm run import:apple <span className="nowrap">--</span> ~/Downloads/export.zip
  </code>
);

function Apple({ status, refresh, signedIn }: Props & { signedIn: boolean }) {
  const { job, lastImport, lastSync, iphoneToken } = status.apple;
  const [open, setOpen] = useState(false);
  // How much of a chosen export has reached this Mac's server. Kept here, so closing the sheet doesn't lose it.
  const [sent, setSent] = useState<number | null>(null);
  const upload = useAction();

  const running = sent !== null || job.state === 'uploading' || job.state === 'parsing';
  const wasRunning = useRef(false);
  // Poll while an export is read here (sheet open or not), and tell the dashboard when it's done. (A WHOOP sync is
  // watched by the dashboard itself, on every page.)
  useEffect(() => {
    if (wasRunning.current && !running) notifyDataChanged();
    wasRunning.current = running;
    if (!running) return;
    const t = setInterval(refresh, 1000);
    return () => clearInterval(t);
  }, [running, refresh]);

  function take([file]: File[]) {
    if (!/\.(zip|xml)$/i.test(file.name)) return upload.setError('Choose the export.zip (or export.xml) from the Health app.');
    setSent(0);
    void upload
      .run(() => uploadFile(file, (n, total) => setSent(total ? n / total : 0)))
      .finally(() => {
        setSent(null);
        refresh();
      });
  }

  // The iPhone app is the automatic way in. With accounts it needs a token of its own, so without one it has stopped.
  const phone = signedIn ? iphoneToken : lastSync !== null;
  const waiting = signedIn && phone && (!lastSync || Date.now() - Date.parse(lastSync.syncedAt) > 86_400_000);
  const problem = upload.error ?? (job.state === 'error' ? `The last import failed: ${job.error}` : null);
  const progress = job.state === 'parsing' ? `Reading records… ${fmt(job.records)}` : `Uploading your export…${sent === null ? '' : ` ${Math.round(sent * 100)}%`}`;

  return (
    <>
      <Source
        name="Apple Health"
        state={running ? 'Importing' : phone && lastSync ? 'Connected' : lastImport ? 'Imported' : phone ? 'Not connected yet' : 'Not connected'}
        when={
          running
            ? progress
            : [lastSync ? `Synced from iPhone ${ago(lastSync.syncedAt)}.` : lastImport && `${ago(lastImport.importedAt)}.`, waiting && 'Open the healthOS app on your iPhone to send Apple Health.']
                .filter(Boolean)
                .join(' ')
        }
        brings={`Sleep, steps, workouts, heart rate, heart rate variability, breathing rate, blood oxygen, temperature, weight, blood pressure, glucose and cycle records, ${
          status.hosted ? 'through the healthOS iPhone app, which syncs on its own' : "from your iPhone's Health export"
        }.`}
        problem={problem}
      >
        <Open name="Apple Health" onClick={() => setOpen(true)}>
          {running || phone || lastSync || lastImport ? 'Manage' : status.hosted ? 'Set up' : 'Import'}
        </Open>
      </Source>

      {open && (
        <Sheet title="Apple Health" onClose={() => setOpen(false)}>
          {(lastImport || lastSync) && (
            <Held
              title={lastImport ? `Imported ${ago(lastImport.importedAt)}` : `Synced from iPhone ${ago(lastSync!.syncedAt)}`}
              note={lastImport && `${count(lastImport.records, 'record')} across ${count(lastImport.days, 'day')}${span(lastImport.firstDate, lastImport.lastDate)}`}
            >
              {!running && (
                <Remove from="apple" label="Remove Apple Health data" refresh={refresh}>
                  This removes everything healthOS has from Apple Health. Your iPhone is not affected.
                  {lastSync && " To send it again, choose Upload all history again in the iPhone app's Profile."}
                </Remove>
              )}
            </Held>
          )}
          {!status.hosted && (
            <section className="stack-tight">
              <h3>Import an export file</h3>
              <ol className="steps">
                <li>
                  On your iPhone, open <b>Health</b>, tap your profile picture, then <b>Export All Health Data</b>.
                </li>
                <li>
                  AirDrop or save the <b>export.zip</b> to this Mac.
                </li>
                <li>Choose it here. A new import replaces the previous one.</li>
              </ol>
              {running ? (
                <>
                  <Progress value={job.state === 'parsing' ? job.bytesRead : (sent ?? 0)} max={job.state === 'parsing' ? job.totalBytes : 1}>
                    {progress}
                  </Progress>
                  <p className="small quiet">You can close this. It carries on in the background.</p>
                </>
              ) : (
                <DropZone button="Choose file" hint="Or drop export.zip here" accept=".zip,.xml" onFiles={take} />
              )}
              {job.state === 'done' && !running && (
                <div role="status">
                  <Notice icon="check">Import finished.</Notice>
                </div>
              )}
              <Problem>{problem}</Problem>
              <p className="small quiet">
                Very large exports (several GB) are quicker from the terminal: {TERMINAL}
              </p>
            </section>
          )}
          {signedIn ? (
            <IphoneApp status={status} refresh={refresh} />
          ) : (
            <p className="small quiet">
              The healthOS iPhone app can send Apple Health here on its own. The README's part on the iPhone app says how to set it up.
            </p>
          )}
          {status.hosted && (
            <p className="small quiet">
              Importing an export file works from healthOS on your Mac.
              {status.user.role === 'admin' && (
                <>
                  {' '}
                  To import a full export.zip into your own account, run healthOS on your Mac against this database (<code>vercel env pull .env.local</code>, then {TERMINAL}).
                </>
              )}
            </p>
          )}
        </Sheet>
      )}
    </>
  );
}

/** A personal token for the iPhone app. Shown once; the server keeps only its hash. */
function IphoneApp({ status, refresh }: Props) {
  const has = status.apple.iphoneToken;
  const [token, setToken] = useState<string | null>(null);
  const [asking, setAsking] = useState<'new' | 'revoke' | null>(null);
  const action = useAction();
  async function create() {
    setToken((await sendJson<{ token: string }>('POST', '/me/ingest-token')).token);
    refresh();
  }
  async function revoke() {
    await sendJson('DELETE', '/me/ingest-token');
    setToken(null);
    refresh();
  }

  return (
    <section className="stack-tight">
      <h3>The iPhone app</h3>
      <p>{has ? 'Token set. The app can send your Apple Health data here.' : 'No token yet.'}</p>
      {token ? (
        <>
          <p>In the healthOS iPhone app, open Profile and paste these. The token is shown only now.</p>
          <dl className="stack-tight inset">
            <div>
              <dt className="small quiet">Server</dt>
              <dd>
                <CopyField value={location.origin} label="Copy server address" />
              </dd>
            </div>
            <div>
              <dt className="small quiet">Token</dt>
              <dd>
                <CopyField value={token} label="Copy token" />
              </dd>
            </div>
          </dl>
        </>
      ) : (
        <p className="quiet">The token lets the app write to your account only. It can't read anything back or sign in to the dashboard.</p>
      )}
      <div className="line">
        <button type="button" className="btn" disabled={action.busy} onClick={() => (has ? setAsking('new') : void action.run(create))}>
          {has ? 'Create a new token' : 'Create token'}
        </button>
        {has && (
          <button type="button" className="btn" onClick={() => setAsking('revoke')}>
            Revoke
          </button>
        )}
      </div>
      <Problem>{action.error}</Problem>
      {asking === 'new' && (
        <Confirm title="Create a new token" action="Create token" run={create} onClose={() => setAsking(null)}>
          Create a new token? The iPhone app stops syncing until you paste the new one.
        </Confirm>
      )}
      {asking === 'revoke' && (
        <Confirm title="Revoke the token" action="Revoke" run={revoke} onClose={() => setAsking(null)}>
          Revoke the iPhone app token? The app stops syncing until you create a new one.
        </Confirm>
      )}
    </section>
  );
}

export function CopyField({ value, label = 'Copy redirect URL' }: { value: string; label?: string }) {
  const [copied, setCopied] = useState(false);
  const copy = useAction();
  return (
    <span className="copy-field">
      <code>{value}</code>
      <button
        type="button"
        className="icon-btn"
        aria-label={copied ? 'Copied' : label}
        onClick={() =>
          void copy.run(async () => {
            await copyText(value);
            setCopied(true);
            setTimeout(() => setCopied(false), 1500);
          })
        }
      >
        <Icon name={copied ? 'check' : 'copy'} size={16} />
      </button>
      {copy.error && (
        <small className="is-error" role="alert">
          {copy.error}
        </small>
      )}
    </span>
  );
}

// ---------- demo data ----------

function Demo({ status, refresh }: Props) {
  const save = useAction();
  const set = (demo: Settings['demo']) =>
    void save.run(async () => {
      await sendJson('PUT', '/settings', { demo });
      refresh();
      notifyDataChanged();
    });
  return (
    <Panel
      title="Demo data"
      action={
        <Segmented
          label="Demo data"
          value={status.settings.demo}
          onChange={set}
          options={[
            { value: 'auto', label: 'Automatic' },
            { value: 'on', label: 'Always' },
            { value: 'off', label: 'Off' },
          ]}
        />
      }
    >
      <p className="quiet">{status.demo ? 'Showing made-up data. ' : 'Showing your data. '}On automatic, the demo turns off once your own readings arrive.</p>
      <Problem>{save.error}</Problem>
    </Panel>
  );
}
