// Profile (#/profile, and #/settings from before), in five tabs, each with its own address: You (your figure, about you
// and your photo), What shows (units, step goal, cycle, nutrition and the parts of each page), Sharing (family, and the
// comparison with people your age), AI (src/components/ai/AiSheets.tsx) and Data (sources, export, deleting, account).
// Everything is changed where it's shown: a switch or a choice is saved as it's made, a form with its own button.
import '../styles/profile.css';
import { type FormEvent, type ReactNode, useEffect, useRef, useState } from 'react';
import { CARD_PAGES } from '../../shared/cards.ts';
import { PEER_BANDS, PEER_MIN_DAYS, PEER_MIN_OTHERS, type PeerBand, type PeerData, type PeerMetric, peerPair } from '../../shared/peers.ts';
import type { FamilyBoard, Gender, NutritionNumbers, NutritionTargets, Settings, Sex, Status } from '../../shared/types.ts';
import { BodyMap, figureOf, showsBody } from '../body/BodyMap.tsx';
import { AiSettings } from '../components/ai/AiSheets.tsx';
import { CardChoices, hiddenHere, useOwnCardEditor } from '../components/CardChoices.tsx';
import { Icon } from '../components/Icon.tsx';
import { PhotoPanel } from '../components/portraits/PhotoPanel.tsx';
import { fmt, fmtDate, hoursMinutes, href, localDay, notifyDataChanged, sendJson, signOut, useApi } from '../lib.ts';
import { signalOfMetric, SIGNALS } from '../signals.ts';
import { Confirm, Field, Loading, PageTools, Panel, Problem, Row, Segmented, SwitchRow, Tabs, Unit, useAction } from '../ui/ui.tsx';
import { nameOf, perUnit, unitOf } from './FoodLog.tsx';
import { canJoinPeers, parseAge } from './onboardingFlow.ts';

const TABS = [
  { id: 'you', label: 'You' },
  { id: 'show', label: 'What shows' },
  { id: 'sharing', label: 'Sharing' },
  { id: 'ai', label: 'AI' },
  { id: 'data', label: 'Data' },
];

export function Profile({ status, refresh, signedIn, params }: { status: Status; refresh: () => void; signedIn: boolean; params?: URLSearchParams }) {
  // A link to one of the AI dialogs (#/profile?connect=openai) opens it on its tab.
  const connect = params?.get('connect') ?? null;
  const asked = connect ? 'ai' : params?.get('tab');
  const tab = TABS.find((t) => t.id === asked)?.id ?? 'you';
  return (
    <>
      <PageTools tabs={<Tabs label="Profile" tabs={TABS} current={tab} hrefOf={(id) => (id === 'you' ? '#/profile' : `#/profile?tab=${id}`)} />} />
      {tab === 'you' && (
        <div className="split">
          <div className="stack">
            <YourFigure status={status} />
            <AboutYou status={status} />
          </div>
          <PhotoPanel status={status} />
        </div>
      )}
      {tab === 'show' && (
        <div className="split">
          <div className="stack">
            <UnitsAndGoal status={status} />
            <CycleTracking status={status} />
            <NutritionTracking status={status} />
          </div>
          <PageParts status={status} refresh={refresh} asked={params?.get('page')} />
        </div>
      )}
      {tab === 'sharing' && (
        <>
          <FamilySharing status={status} signedIn={signedIn} />
          <AgeGroup status={status} />
        </>
      )}
      {tab === 'ai' && <AiSettings connect={connect} />}
      {tab === 'data' && (
        <div className="split">
          <div className="stack">
            <YourData />
            <DeleteData signedIn={signedIn} />
          </div>
          <Account status={status} signedIn={signedIn} />
        </div>
      )}
    </>
  );
}

// ---------- saving ----------

/** The settings, and the way to change them. A choice shows at once, and goes back if it couldn't be saved. */
function useSettings(status: Status) {
  const { run, busy, error } = useAction();
  const [mine, setMine] = useState<Partial<Settings>>({});
  const saving = useRef(0);
  // The stored settings were read again, with every change in them.
  useEffect(() => {
    if (!saving.current) setMine({});
  }, [status]);
  async function put(patch: Partial<Settings>) {
    saving.current++;
    setMine((m) => ({ ...m, ...patch }));
    const next = await run(() => sendJson<Status>('PUT', '/settings', patch));
    saving.current--;
    if (next) notifyDataChanged();
    else setMine({});
    return Boolean(next);
  }
  return { s: { ...status.settings, ...mine }, put, busy, error };
}

/** The end of a form: its button, which keeps the focus once there's nothing left to save, and how the last save went. */
function Save({ label = 'Save changes', ready, busy, done, error }: { label?: string; ready: boolean; busy: boolean; done: string; error: string | null }) {
  const off = busy || !ready;
  return (
    <div className="line">
      <button type="submit" className="btn" aria-disabled={off || undefined} onClick={(e) => off && e.preventDefault()}>
        {busy ? 'Saving…' : label}
      </button>
      <Said>{done}</Said>
      <Problem>{error}</Problem>
    </div>
  );
}

/** What was just done, read out as it appears. It takes no room before that. */
const Said = ({ children }: { children: string }) => (
  <p className={children ? 'small' : 'sr-only'} role="status">
    {children}
  </p>
);

type Range = [low: number, high: number];
const within = (n: number, [low, high]: Range) => n >= low && n <= high;
const between = ([low, high]: Range) => `whole number between ${fmt(low)} and ${fmt(high)}`;
/** A whole number, with or without a mark at its thousands. NaN for the rest, so "12.5" is asked about, not read as 125. */
const whole = (text: string) => {
  const n = Number(text.trim().replace(/[.,\s](?=\d{3}(?!\d))/g, ''));
  return Number.isInteger(n) ? n : NaN;
};

// ---------- You ----------

function YourFigure({ status }: { status: Status }) {
  const { s, put, error } = useSettings(status);
  const body = showsBody(s);
  const figure = figureOf(s);
  return (
    <Panel title="Your figure">
      <div className="figure-pick">
        <div className="figure-box">
          {body ? (
            <BodyMap variant={figure} points={[]} />
          ) : (
            <ul className="rows">
              {SIGNALS.slice(0, 5).map((r) => (
                <li key={r.id} className="row">
                  {r.name}
                </li>
              ))}
            </ul>
          )}
        </div>
        <div className="stack">
          {/* 'portrait' is the body here, and in the iPhone app your photo when there is one. */}
          <div className="choices" role="group" aria-label="Your figure">
            <button type="button" className="choice" aria-pressed={body} onClick={() => body || put({ perspective: 'portrait', figure })}>
              <Icon name="person-standing" />
              <span>
                3D body
                <small>Your readings where they're taken</small>
              </span>
            </button>
            <button type="button" className="choice" aria-pressed={!body} onClick={() => body && put({ perspective: 'stats' })}>
              <Icon name="table" />
              <span>
                Numbers only
                <small>Your readings as a list</small>
              </span>
            </button>
          </div>
          {body && (
            <div>
              <Segmented
                label="Which body"
                value={figure}
                onChange={(v) => put({ figure: v })}
                options={[
                  { value: 'woman', label: "Woman's body" },
                  { value: 'man', label: "Man's body" },
                ]}
              />
            </div>
          )}
          <Problem>{error}</Problem>
        </div>
      </div>
    </Panel>
  );
}

function AboutYou({ status }: { status: Status }) {
  const { s, put, busy, error } = useSettings(status);
  const stored = { name: s.name, age: s.age == null ? '' : String(s.age), gender: s.gender ?? '', sex: s.sex ?? '' };
  const [draft, setDraft] = useState<Partial<typeof stored>>({});
  const [done, setDone] = useState('');
  const now = { ...stored, ...draft };
  const age = parseAge(now.age);
  const badAge = now.age.trim() !== '' && age === null;
  const changed = (Object.keys(stored) as (keyof typeof stored)[]).some((k) => now[k] !== stored[k]);
  const edit = (key: keyof typeof stored) => (e: { target: { value: string } }) => {
    setDraft({ ...draft, [key]: e.target.value });
    setDone('');
  };
  async function submit(e: FormEvent) {
    e.preventDefault();
    if (badAge || !changed) return;
    // The server turns the comparison off by itself for someone without an adult age.
    const leaves = s.peerComparison && !canJoinPeers(age);
    if (!(await put({ name: now.name.trim(), age, gender: (now.gender || null) as Gender | null, sex: (now.sex || null) as Sex | null }))) return;
    setDraft({});
    setDone(leaves ? 'Saved. The comparison with people your age is off now: it needs an age of 18 or over.' : 'Saved.');
  }
  return (
    <Panel title="About you">
      <form className="stack" onSubmit={submit}>
        <div className="fields">
          <Field label="Name" hint="Your family sees this, and nothing else here.">
            <input value={now.name} maxLength={40} autoComplete="given-name" onChange={edit('name')} />
          </Field>
          <Field label="Age" hint="Only for comparing with people your age." error={badAge && 'Enter your age in whole years, from 1 to 120.'}>
            <input inputMode="numeric" value={now.age} maxLength={3} aria-invalid={badAge} onChange={edit('age')} />
          </Field>
        </div>
        <div className="fields">
          <Field label="How do you describe yourself?" hint="Only for the body you see, until you pick one.">
            <select value={now.gender} onChange={edit('gender')}>
              {!stored.gender && <option value="">Choose one</option>}
              <option value="woman">Woman</option>
              <option value="man">Man</option>
              <option value="nonbinary">Non-binary</option>
              <option value="unsaid">Prefer not to say</option>
            </select>
          </Field>
          <Field label="Sex, for blood results" hint="Some have a different typical range for women and men.">
            <select value={now.sex} onChange={edit('sex')}>
              {!stored.sex && <option value="">Choose one</option>}
              <option value="female">Female</option>
              <option value="male">Male</option>
              <option value="unspecified">Prefer not to say</option>
            </select>
          </Field>
        </div>
        <Save ready={changed && !badAge} busy={busy} done={done} error={error} />
      </form>
    </Panel>
  );
}

// ---------- What shows ----------

// shortcut: these limits are the server's (server/app.ts and TARGET_RANGE in server/query.ts), copied; move them to shared/ if they change.
const STEP_GOAL: Range = [500, 100_000];
const TARGETS: [key: keyof NutritionTargets, range: Range][] = [
  ['energy_kcal', [500, 10_000]],
  ['protein_g', [10, 500]],
  ['water_ml', [250, 8_000]],
];

function UnitsAndGoal({ status }: { status: Status }) {
  const units = useSettings(status);
  const { s, put, busy, error } = useSettings(status);
  const [draft, setDraft] = useState<string | null>(null);
  const [done, setDone] = useState('');
  const goal = draft ?? String(s.stepGoal);
  const allowed = within(whole(goal), STEP_GOAL);
  return (
    <Panel title="Units and step goal">
      <div className="fields">
        <div className="stack-tight">
          <span className="strong">Units</span>
          <div>
            <Segmented
              label="Units"
              value={units.s.units}
              onChange={(v) => units.put({ units: v })}
              options={[
                { value: 'metric', label: 'Metric' },
                { value: 'imperial', label: 'Imperial' },
              ]}
            />
          </div>
          <small className="quiet">{units.s.units === 'imperial' ? 'Pounds, °F and miles.' : 'Kilograms, °C and kilometers.'}</small>
          <Problem>{units.error}</Problem>
        </div>
        <form
          className="stack-tight"
          onSubmit={async (e) => {
            e.preventDefault();
            if (allowed && (await put({ stepGoal: whole(goal) }))) {
              setDraft(null);
              setDone('Saved.');
            }
          }}
        >
          <Field label="Steps a day" hint={`Any ${between(STEP_GOAL)}.`} error={!allowed && `Choose a ${between(STEP_GOAL)}.`}>
            <input
              inputMode="numeric"
              value={goal}
              aria-invalid={!allowed}
              onChange={(e) => {
                setDraft(e.target.value);
                setDone('');
              }}
            />
          </Field>
          <Save label="Save goal" ready={allowed && whole(goal) !== s.stepGoal} busy={busy} done={done} error={error} />
        </form>
      </div>
    </Panel>
  );
}

function CycleTracking({ status }: { status: Status }) {
  const { s, put, error } = useSettings(status);
  return (
    <Panel title="Cycle">
      <div className="rows">
        <SwitchRow
          title="Track my cycle"
          note="Adds a Cycle page for periods, ovulation tests, symptoms and temperature, with estimates of your next period and fertile window. It finds ovulation from the temperature your Apple Watch or WHOOP takes at night. Ask McFly can read it while this is on."
          checked={s.cycleTracking}
          onChange={(cycleTracking) => put({ cycleTracking })}
        />
      </div>
      <p className="small quiet">
        {s.cycleTracking
          ? 'Only you can see it, except the phase if you choose to share it with family.'
          : 'While this is off, cycle data from Apple Health is still saved, but hidden from every page and from Ask McFly.'}
      </p>
      <Problem>{error}</Problem>
    </Panel>
  );
}

const NUMBERS: { value: NutritionNumbers; label: string; note: string }[] = [
  { value: 'all', label: 'Everything', note: 'Calories, protein, carbs, fat, fiber, sugar, sodium and drinks' },
  { value: 'no_energy', label: 'Everything except calories', note: 'The same, with no calories anywhere, Ask McFly included' },
  { value: 'none', label: 'No amounts', note: 'Only what you logged, and when' },
];

function NutritionTracking({ status }: { status: Status }) {
  const { s, put, error } = useSettings(status);
  /** Switched on, but it isn't until they've chosen how much to see. */
  const [choosing, setChoosing] = useState(false);
  const on = s.nutrition;
  return (
    <Panel title="Nutrition">
      <div className="rows">
        <SwitchRow
          title="Show my nutrition"
          note="Log food here, or read the daily totals a food app (MyFitnessPal, Cronometer, Lose It!, MacroFactor, Yazio) puts in Apple Health. Only you can see it, never your family or an admin. Ask McFly can read as much of it as you choose to see."
          checked={on || choosing}
          onChange={(v) => {
            setChoosing(v);
            if (!v && on) void put({ nutrition: false });
          }}
        />
      </div>
      {(on || choosing) && (
        <div className="stack-tight">
          <h3 id="numbers">{on ? 'What you see' : 'First, choose what you want to see'}</h3>
          <div className="choices" role="group" aria-labelledby="numbers">
            {NUMBERS.map((n) => (
              <button
                key={n.value}
                type="button"
                className="choice"
                aria-pressed={on && s.nutritionNumbers === n.value}
                onClick={async () => {
                  if (await put(on ? { nutritionNumbers: n.value } : { nutrition: true, nutritionNumbers: n.value })) setChoosing(false);
                }}
              >
                <span>
                  {n.label}
                  <small>{n.note}</small>
                </span>
              </button>
            ))}
          </div>
        </div>
      )}
      <Problem>{error}</Problem>
      {on && s.nutritionNumbers !== 'none' && <Targets status={status} energy={s.nutritionNumbers === 'all'} />}
      <p className="small quiet">
        {!on
          ? "While this is off, healthOS doesn't read or keep your food logs."
          : status.hosted
            ? 'What a food app logs comes in from the healthOS iPhone app (1.1, build 16 or later) at its next sync.'
            : 'What a food app logs comes in with your next Health export, or from the healthOS iPhone app at its next sync.'}
      </p>
    </Panel>
  );
}

/** Your own targets, each left out unless you set one. */
function Targets({ status, energy }: { status: Status; energy: boolean }) {
  const { s, put, busy, error } = useSettings(status);
  const [draft, setDraft] = useState<Partial<Record<keyof NutritionTargets, string>>>({});
  const [done, setDone] = useState('');
  // In the person's own units, as Nutrition says them. One that isn't touched is sent back exactly as it was.
  const fields = TARGETS.filter(([key]) => energy || key !== 'energy_kcal').map(([key, [low, high]]) => {
    const per = perUnit(key, s.units);
    const range: Range = [Math.ceil(low / per), Math.floor(high / per)];
    const stored = s.nutritionTargets[key];
    const now = stored === null ? null : Math.round(stored / per);
    const text = draft[key] ?? String(now ?? '');
    const typed = text.trim() === '' ? null : whole(text);
    const changed = typed !== now;
    const value = changed ? typed && typed * per : stored;
    return { key, label: `${nameOf(key)} (${unitOf(key, s.units)})`, range, text, value, changed, bad: changed && typed !== null && !within(typed, range) };
  });
  const ready = fields.some((f) => f.changed) && !fields.some((f) => f.bad);
  return (
    <form
      className="stack-tight"
      onSubmit={async (e) => {
        e.preventDefault();
        if (ready && (await put({ nutritionTargets: { ...s.nutritionTargets, ...Object.fromEntries(fields.map((f) => [f.key, f.value])) } }))) {
          setDraft({});
          setDone('Saved.');
        }
      }}
    >
      <h3>Your own targets</h3>
      <p className="small quiet">Leave one blank for none. A target shows as a plain line on your charts, nothing more, and healthOS never suggests one.</p>
      <div className="fields">
        {fields.map((f) => (
          <Field key={f.key} label={f.label} error={f.bad && `Choose a ${between(f.range)}, or leave it blank.`}>
            <input
              inputMode="numeric"
              placeholder="None"
              value={f.text}
              aria-invalid={f.bad}
              onChange={(e) => {
                setDraft({ ...draft, [f.key]: e.target.value });
                setDone('');
              }}
            />
          </Field>
        ))}
      </div>
      <Save label="Save targets" ready={ready} busy={busy} done={done} error={error} />
    </form>
  );
}

function PageParts({ status, refresh, asked }: { status: Status; refresh: () => void; asked?: string | null }) {
  const cards = useOwnCardEditor(status.settings, refresh);
  const { nutrition } = status.settings;
  const pages = CARD_PAGES.filter((p) => nutrition || p.page !== 'nutrition');
  const [page, setPage] = useState(asked);
  const shown = pages.find((p) => p.page === page)?.page ?? 'home';
  return (
    <Panel
      title="What each page shows"
      action={
        hiddenHere(cards.lists.hidden) > 0 && (
          <button type="button" className="btn btn-plain btn-small" onClick={cards.showAll}>
            Show all
          </button>
        )
      }
    >
      <p className="small quiet">Turning a part off only hides it. Your data stays.</p>
      <Segmented label="Page" value={shown} onChange={setPage} options={pages.map((p) => ({ value: p.page, label: p.label }))} />
      <Problem>{cards.error}</Problem>
      <CardChoices lists={cards.lists} onToggle={cards.toggle} idPrefix="me" nutrition={nutrition} page={shown} />
    </Panel>
  );
}

// ---------- Sharing ----------

function FamilySharing({ status, signedIn }: { status: Status; signedIn: boolean }) {
  const { s, put, error } = useSettings(status);
  const { data } = useApi<FamilyBoard>(signedIn && status.settings.familySharing ? '/family' : null);
  const others = s.familySharing && data?.sharing ? data.members.filter((m) => !m.isYou).map((m) => m.name) : [];
  return (
    <Panel title="Family">
      {signedIn ? (
        <>
          <div className="rows">
            <SwitchRow
              title="Share with family"
              note="Everyone who shares sees each other. While it's off, you see no one and no one sees you."
              checked={s.familySharing}
              onChange={(familySharing) => put({ familySharing })}
            />
            {s.familySharing && s.cycleTracking && (
              <SwitchRow
                title="Show my cycle phase to family"
                note="One word on your tile (period, follicular or luteal), never dates or logs, and hidden as your next period approaches. They'll know you track your cycle, and looking day after day shows roughly when your period starts."
                checked={s.shareCyclePhase}
                onChange={(shareCyclePhase) => put({ shareCyclePhase })}
              />
            )}
          </div>
          <Problem>{error}</Problem>
          {others.length > 0 && <p>You share with {others.length === 1 ? others[0] : `${others.slice(0, -1).join(', ')} and ${others.at(-1)}`}.</p>}
          <p className="small quiet">
            What family sees: last night's sleep, recovery or heart rate variability, today's steps, resting heart rate and training load, the last 30 days of each, and how they compare with your usual.
          </p>
        </>
      ) : (
        <p className="quiet">Sharing needs an account for each person, and this healthOS runs on this Mac without accounts.</p>
      )}
    </Panel>
  );
}

const QUARTER: Record<PeerBand, string> = {
  below_p25: 'Lowest quarter',
  p25_median: 'Second lowest quarter',
  median_p75: 'Second highest quarter',
  above_p75: 'Highest quarter',
};
const SOURCE: Record<string, string> = { whoop: 'WHOOP', apple: 'Apple Health', demo: 'Sample' };

/** The comparison with people your age who also take part (server/peers.ts): only ever a group's figures, never a person's. */
function AgeGroup({ status }: { status: Status }) {
  const { s, put, error } = useSettings(status);
  const { data, error: failed } = useApi<PeerData>('/peers');
  const adult = canJoinPeers(s.age ?? null);
  const title = 'People your age';
  if (data && !data.participating && data.reason === 'no_accounts') {
    return (
      <Panel title={title}>
        <p className="quiet">There's no one to compare with here: this healthOS runs on this Mac without accounts.</p>
      </Panel>
    );
  }
  return (
    <Panel title={title}>
      <div className="rows">
        <SwitchRow
          title="Compare me with people my age"
          note="Your 30-day averages count toward your age group's figures. Your name, photo and readings are never shown to anyone else: others see only the group's figures."
          checked={adult && Boolean(s.peerComparison)}
          disabled={!adult}
          onChange={(peerComparison) => put({ peerComparison })}
        />
      </div>
      <Problem>{error}</Problem>
      {!adult && (
        <p>
          {s.age == null ? (
            <>
              This needs your age. <a href={href('profile')}>Add your age</a>
            </>
          ) : (
            'This is for people aged 18 and over.'
          )}
        </p>
      )}
      {adult && s.peerComparison && (data?.participating ? <AgeGroupResults data={data} /> : <Loading error={failed} what="your comparison" />)}
    </Panel>
  );
}

function AgeGroupResults({ data }: { data: Extract<PeerData, { participating: true }> }) {
  const ready = data.metrics.some((m) => m.status === 'ready');
  const waiting = !ready && data.metrics.some((m) => m.status === 'gathering');
  return (
    <>
      <p>
        Ages {data.ageBand}, with your averages from {fmtDate(data.window.from)} to {fmtDate(data.window.to)}.{data.demo && " This is a sample group: in this preview the people you're compared with are made up."}
      </p>
      {waiting && (
        <p>
          There aren't enough people in your age group yet. Results show once at least {PEER_MIN_OTHERS} others have {PEER_MIN_DAYS} days of readings.
        </p>
      )}
      {data.metrics.length ? (
        <ul className="cols-3">
          {data.metrics.map((m) => (
            <AgeGroupResult key={`${m.metric}|${m.source}`} m={m} waiting={waiting} />
          ))}
        </ul>
      ) : (
        <p>No readings from WHOOP or Apple Health in the last 30 days to compare yet.</p>
      )}
      {ready && (
        <p className="small quiet">
          Each bar is the group in four equal quarters, with yours filled in. The numbers under it are where one quarter ends and the next begins. Sitting higher in the group doesn't have to mean better health.
        </p>
      )}
    </>
  );
}

/** `waiting`: every result is, which the line above them says once. */
function AgeGroupResult({ m, waiting }: { m: PeerMetric; waiting: boolean }) {
  const signal = signalOfMetric(m.metric);
  // The group's values can be a decimal apart, so its own digits, not the signal's.
  const write = (v: number) => (m.metric === 'sleep_hours' ? hoursMinutes(v) : fmt(v, peerPair(m.metric, m.source)?.digits ?? 0));
  const unit = signal?.unit;
  const { band, group } = m;
  return (
    <li className="stack-tight">
      <div className="line">
        <h3>{signal?.name ?? m.metric}</h3>
        <span className="small quiet">{SOURCE[m.source] ?? m.source}</span>
      </div>
      {m.you !== null && (
        <p className="stat">
          {write(m.you)}
          <Unit>{unit}</Unit>
        </p>
      )}
      {m.status === 'ready' && band && group ? (
        <>
          <div aria-hidden="true">
            <div className="share">
              {PEER_BANDS.map((b) => (
                <i key={b} style={{ flex: 1, background: `var(${b === band ? '--accent' : '--line'})` }} />
              ))}
            </div>
            <div className="quarters small quiet">
              <span>{write(group.p25)}</span>
              <span>{write(group.median)}</span>
              <span>{write(group.p75)}</span>
            </div>
          </div>
          <p>
            {QUARTER[band]}
            <span className="small quiet"> of {group.size} people</span>
          </p>
          <p className="sr-only">
            Half the group is between {write(group.p25)} and {write(group.p75)}, with the middle at {write(group.median)}.
          </p>
        </>
      ) : m.status === 'not_enough_days' ? (
        <p className="small quiet">
          {m.yourDays} of {PEER_MIN_DAYS} days so far. Your result shows after {PEER_MIN_DAYS}.
        </p>
      ) : (
        !waiting && <p className="small quiet">Waiting for enough people in your age group.</p>
      )}
    </li>
  );
}

// ---------- Data ----------

function YourData() {
  const save = useAction();
  const [done, setDone] = useState('');

  /** Fetched rather than linked to, so the button can say it's preparing, and a failure can say so. */
  const download = () =>
    save.run(async () => {
      setDone('');
      const res = await fetch('/api/me/export').catch(() => {
        throw new Error("Couldn't reach healthOS. Check your connection and try again.");
      });
      if (res.status === 401) window.dispatchEvent(new Event('healthos:signin'));
      if (!res.ok) throw new Error(((await res.json().catch(() => null)) as { error?: string } | null)?.error ?? "Couldn't prepare your export. Try again in a moment.");
      // The server stops part-way rather than send half a file, which fails here.
      const blob = await res.blob().catch(() => {
        throw new Error('The download stopped before it finished. Try again in a minute.');
      });
      const name = /filename="([^"]+)"/.exec(res.headers.get('content-disposition') ?? '')?.[1] ?? `healthos-export-${localDay()}.json`;
      const url = URL.createObjectURL(blob);
      const a = Object.assign(document.createElement('a'), { href: url, download: name });
      document.body.append(a);
      a.click();
      a.remove();
      setTimeout(() => URL.revokeObjectURL(url), 60_000);
      setDone(`Saved ${name}.`);
    });

  return (
    <Panel title="Your data">
      <div className="rows">
        <Row icon="integrations" title="Integrations" note="Where your readings come from, and adding more" href={href('integrations')} />
        <Row icon="download" title="Export your data" note="Your readings and everything you've logged, in one JSON file. Photos and reports are listed, not included.">
          <button type="button" className="btn btn-small" disabled={save.busy} onClick={download}>
            {save.busy ? 'Preparing…' : 'Download'}
          </button>
        </Row>
        <Row icon="shield" title="Privacy" note="How files, food descriptions and recordings are handled">
          <a className="btn btn-small" href="/privacy.html" target="_blank" rel="noopener" aria-label="Open the privacy page in a new tab">
            Open
          </a>
        </Row>
      </div>
      <Said>{done}</Said>
      <Problem>{save.error}</Problem>
    </Panel>
  );
}

const DELETIONS = [
  {
    path: '/cycle/delete',
    what: 'cycle data',
    note: 'Every cycle entry healthOS keeps for you',
    more: "This removes every cycle entry healthOS keeps for you, and it can't be undone. Entries from Apple Health come back with your next import or iPhone sync, unless you delete them in the Health app or turn off healthOS's access to cycle data in iPhone Settings. Your Watch and WHOOP temperatures stay with your other health data.",
  },
  {
    path: '/nutrition/delete',
    what: 'nutrition data',
    note: 'Every food total, and everything you logged here',
    more: "This removes every food total healthOS keeps for you and everything you logged here, whether nutrition is on or off, and it can't be undone. With nutrition on, your next import or iPhone sync brings back what's still in Apple Health.",
  },
];

function DeleteData({ signedIn }: { signedIn: boolean }) {
  const [asking, setAsking] = useState<(typeof DELETIONS)[number] | null>(null);
  const [done, setDone] = useState('');
  return (
    <Panel title="Delete data">
      <div className="rows">
        {DELETIONS.map((d) => (
          <Row key={d.path} title={`Delete all ${d.what}`} note={d.note}>
            <button type="button" className="btn btn-small btn-danger" aria-label={`Delete all ${d.what}`} onClick={() => setAsking(d)}>
              Delete
            </button>
          </Row>
        ))}
      </div>
      <Said>{done}</Said>
      <p className="small quiet">
        Check-ins are deleted in <a href={href('journal')}>Journal</a>, results in <a href={href('labs')}>Blood records</a>, measurements in <a href="#/body?tab=metabolism">Body</a>, and what Apple Health, NOOP or Fitbit sent in{' '}
        <a href={href('integrations')}>Integrations</a>. WHOOP's readings stay until your account is deleted.{signedIn && ' To delete it, ask your admin.'}
      </p>
      {asking && (
        <Confirm
          title={`Delete all ${asking.what}?`}
          action={`Delete all ${asking.what}`}
          run={async () => {
            const { deleted } = await sendJson<{ deleted: number }>('POST', asking.path);
            setDone(deleted ? `Your ${asking.what} is deleted.` : 'There was nothing to delete.');
            notifyDataChanged();
          }}
          onClose={() => setAsking(null)}
        >
          {asking.more}
        </Confirm>
      )}
    </Panel>
  );
}

function Account({ status, signedIn }: { status: Status; signedIn: boolean }) {
  const [changing, setChanging] = useState(false);
  if (!signedIn) {
    return (
      <Panel title="Account">
        <p className="quiet">This healthOS runs on this Mac without accounts, so there's nothing to sign in to.</p>
      </Panel>
    );
  }
  return (
    <Panel title="Account">
      <div className="rows">
        <Row icon="user" title={status.user.email} note={status.user.role === 'admin' ? "You're an admin" : undefined} />
        <Row icon="shield" title="Password">
          <button type="button" className="btn btn-small" aria-expanded={changing} onClick={() => setChanging(!changing)}>
            Change password
          </button>
        </Row>
        {changing && <PasswordForm />}
        <Row icon="log-out" title="This device">
          <button type="button" className="btn btn-small" onClick={signOut}>
            Sign out
          </button>
        </Row>
      </div>
    </Panel>
  );
}

function PasswordForm() {
  const save = useAction();
  const [typed, setTyped] = useState({ current: '', next: '', again: '' });
  const [done, setDone] = useState('');
  const short = typed.next.length < 10;
  const differs = typed.again !== typed.next;
  const input = (key: keyof typeof typed, label: string, hint?: ReactNode, error?: ReactNode) => (
    <Field label={label} hint={hint} error={error}>
      <input
        type="password"
        autoComplete={key === 'current' ? 'current-password' : 'new-password'}
        value={typed[key]}
        onChange={(e) => {
          setTyped({ ...typed, [key]: e.target.value });
          setDone('');
        }}
      />
    </Field>
  );
  return (
    <form
      className="stack-tight"
      onSubmit={(e) => {
        e.preventDefault();
        void save.run(async () => {
          await sendJson('POST', '/auth/password', { current: typed.current, next: typed.next });
          setTyped({ current: '', next: '', again: '' });
          setDone('Password changed. Other devices are signed out.');
        });
      }}
    >
      {input('current', 'Current password')}
      {input('next', 'New password', 'At least 10 characters.')}
      {input('again', 'New password again', undefined, typed.again && differs && "The passwords don't match.")}
      <Save label="Change password" ready={Boolean(typed.current) && !short && !differs} busy={save.busy} done={done} error={save.error} />
    </form>
  );
}
