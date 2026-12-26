// Journal (#/journal): your private health journal. A check-in is a few words and, if you like, a mood, kept for you
// alone (server/journal.ts): never on the Family board, in peer comparisons, with Ask McFly or on the admin screens.
// What you're writing stays in this tab (sessionStorage, per person) until it's saved, so a failed save never loses it.
// Mood is drawn here and nowhere else.
import '../styles/journal.css';
import { type KeyboardEvent, type Ref, useEffect, useRef, useState } from 'react';
import { JOURNAL_MAX_CHARS, MOODS, type JournalData, type JournalEntry, type Mood } from '../../shared/journal.ts';
import type { Status } from '../../shared/types.ts';
import { ChartPanel, M, XAxis, YAxis, useDayAxis } from '../charts/Charts.tsx';
import { Tooltip, TooltipRow, useScrub, useWidth } from '../charts/core.tsx';
import { clockTime, daysBetween, href, longDate, notifyDataChanged, sendJson, shiftDate, useApi, useRoute } from '../lib.ts';
import { Confirm, Loading, Notice, Panel, Problem, Row, SAVING, Segmented, Sheet, goOn, useAction } from '../ui/ui.tsx';

/** Past this many characters, the box says how many are left. */
const COUNT_FROM = 3500;
/** The first load: the last 90 days. "Show earlier check-ins" loads the rest (ten years, the server's most). */
const RECENT_DAYS = 90;
const ALL_DAYS = 3650;

type Draft = { text: string; mood: Mood | null };
const EMPTY: Draft = { text: '', mood: null };
const isMood = (v: unknown): v is Mood => typeof v === 'number' && MOODS.some((m) => m.value === v);
const moodLabel = (m: number) => MOODS.find((x) => x.value === m)?.label ?? '';

// Kept per person, so someone else signing in on this tab never sees another's words. Storage can be unavailable
// (a private window, blocked site data): the composer then just works without it.
const draftKey = (userId: string) => `healthos:journal-draft:${userId}`;
function readDraft(userId: string): Draft {
  try {
    const d = JSON.parse(sessionStorage.getItem(draftKey(userId)) ?? 'null') as Partial<Draft> | null;
    if (d && typeof d.text === 'string') return { text: d.text.slice(0, JOURNAL_MAX_CHARS), mood: isMood(d.mood) ? d.mood : null };
  } catch {
    // Nothing kept, or nothing readable.
  }
  return EMPTY;
}
function writeDraft(userId: string, d: Draft) {
  try {
    if (!d.text && d.mood === null) sessionStorage.removeItem(draftKey(userId));
    else sessionStorage.setItem(draftKey(userId), JSON.stringify(d));
  } catch {
    // Not kept: the words stay on screen.
  }
}

/** Today, Yesterday, or "Mon, Oct 19" (with the year when it isn't this year). */
function dayLabel(date: string, today: string) {
  const d = daysBetween(date, today);
  if (d === 0) return 'Today';
  if (d === 1) return 'Yesterday';
  return longDate(date);
}
/** A check-in inside a sentence: "today at 21:05", "Mon, Oct 19 at 21:05". */
const whenOf = (e: JournalEntry, today: string) => `${dayLabel(e.date, today).replace(/^(Today|Yesterday)$/, (d) => d.toLowerCase())} at ${clockTime(e.time)}`;

export function Journal({ status }: { status: Status }) {
  const [days, setDays] = useState(RECENT_DAYS);
  const { data, error, loading, current, reload } = useApi<JournalData>(`/journal?days=${days}`);
  const [editing, setEditing] = useState<JournalEntry | null>(null);
  const [clearing, setClearing] = useState(false);
  if (!data) return <Loading error={error} what="your journal" />;

  // The rest was asked for and isn't here yet: the 90 days stay on screen meanwhile, and the button until they arrive.
  const awaiting = days === ALL_DAYS && !current && Boolean(data.older);
  const loadingMore = awaiting && loading;
  const byDay = new Map<string, JournalEntry[]>();
  for (const e of data.entries) byDay.set(e.date, [...(byDay.get(e.date) ?? []), e]);
  return (
    <>
      <div className="split journal">
        <NewCheckIn userId={status.user.id} onSaved={notifyDataChanged} />
        <Moods entries={data.entries} today={data.today} />
        <Panel title="Earlier check-ins" className={loading ? 'is-refreshing' : ''}>
          {byDay.size === 0 && <p className="quiet">{data.older ? `No check-ins in the last ${RECENT_DAYS} days.` : 'Your journal is empty. Write your first check-in above.'}</p>}
          {[...byDay].map(([date, entries]) => (
            <div key={date} className="journal-day">
              <h3>{dayLabel(date, data.today)}</h3>
              <div className="rows">
                {entries.map((e) => {
                  const when = whenOf(e, data.today);
                  return (
                    <Row key={e.id} title={<span className="journal-text">{e.text}</span>} note={`${clockTime(e.time)}${e.mood ? `, ${moodLabel(e.mood)}` : ''}`}>
                      <button type="button" className="btn btn-small btn-plain" aria-label={`Edit the check-in from ${when}`} onClick={() => setEditing(e)}>
                        Edit
                      </button>
                    </Row>
                  );
                })}
              </div>
            </div>
          ))}
          <Problem>{awaiting && error && "Couldn't load your earlier check-ins. Try again."}</Problem>
          {data.older && (days < ALL_DAYS || awaiting) && (
            // aria-disabled, not disabled, while they load: a disabled button would drop the focus of whoever pressed it.
            <button ref={goOn} type="button" className="btn" aria-disabled={loadingMore || undefined} onClick={() => !loadingMore && (days < ALL_DAYS ? setDays(ALL_DAYS) : reload())}>
              {loadingMore ? 'Loading…' : 'Show earlier check-ins'}
            </button>
          )}
        </Panel>
      </div>

      <Notice
        icon="shield"
        action={
          (byDay.size > 0 || data.older) && (
            <button ref={goOn} type="button" className="btn btn-danger" onClick={() => setClearing(true)}>
              Delete all check-ins
            </button>
          )
        }
      >
        Your journal is private. It isn't shared on the Family board, in peer comparisons, or with Ask McFly.
      </Notice>

      {editing && <EditCheckIn entry={editing} when={whenOf(editing, data.today)} onChanged={notifyDataChanged} onClose={() => setEditing((now) => (now === editing ? null : now))} />}
      {clearing && (
        <Confirm title="Delete every check-in in your journal?" action="Delete all check-ins" run={() => sendJson('POST', '/journal/delete').then(notifyDataChanged)} onClose={() => setClearing(false)}>
          This can't be undone.
        </Confirm>
      )}
    </>
  );
}

/** Apart from the page, so typing doesn't draw every earlier check-in again. */
function NewCheckIn({ userId, onSaved }: { userId: string; onSaved: () => void }) {
  const { params } = useRoute();
  const [draft, setDraft] = useState(() => readDraft(userId));
  const [saved, setSaved] = useState(false);
  const saving = useAction();
  const box = useRef<HTMLTextAreaElement>(null);

  useEffect(() => writeDraft(userId, draft), [userId, draft]);

  // #/journal?new=1 (Home's "Write a check-in"): straight to the words.
  useEffect(() => {
    if (params.get('new') !== '1') return;
    box.current?.focus();
    history.replaceState(null, '', href('journal'));
  }, [params]);

  const save = async () => {
    const text = draft.text.trim();
    if (!text || saving.busy) return;
    setSaved(false);
    if (!(await saving.run(() => sendJson('POST', '/journal', { text, mood: draft.mood })))) return;
    // Words added while it was saving stay.
    setDraft((now) => (now === draft ? EMPTY : now));
    setSaved(true);
    onSaved();
    box.current?.focus();
  };
  return (
    <Panel title="How are you feeling today?">
      <p className="quiet">A few words, and a mood if you like. Only you can see your journal.</p>
      <CheckIn
        draft={draft}
        onChange={(next) => {
          setSaved(false);
          setDraft(next);
        }}
        onSave={save}
        box={box}
        mood="How you feel, if you'd like to say"
        words="Your check-in"
      />
      <div className="line">
        <button type="button" className="btn btn-primary" disabled={saving.busy || !draft.text.trim()} onClick={save}>
          {saving.busy ? 'Saving…' : 'Save check-in'}
        </button>
        {/* Always there, so the words are read out when they arrive. */}
        <span role="status" className="quiet">
          {saved && 'Saved. Only you can see this.'}
        </span>
      </div>
      <Problem>{saving.error && `${saving.error} Your check-in is still here.`}</Problem>
    </Panel>
  );
}

/** A mood, if they like, and the words: for a new check-in and for changing one. `mood` and `words` name the two for a screen reader. */
function CheckIn({ draft, onChange, onSave, box, mood, words }: { draft: Draft; onChange: (d: Draft) => void; onSave: () => void; box?: Ref<HTMLTextAreaElement>; mood: string; words: string }) {
  const left = JOURNAL_MAX_CHARS - draft.text.length;
  return (
    <>
      <div>
        {/* Pressing the chosen one again takes it back. */}
        <Segmented<number> label={mood} value={draft.mood ?? 0} onChange={(m) => onChange({ ...draft, mood: isMood(m) && m !== draft.mood ? m : null })} options={MOODS} />
      </div>
      <textarea
        ref={box}
        className="input"
        rows={5}
        maxLength={JOURNAL_MAX_CHARS}
        aria-label={words}
        placeholder="A thought, a feeling, a little context."
        value={draft.text}
        onChange={(e) => onChange({ ...draft, text: e.target.value })}
        onKeyDown={(e: KeyboardEvent) => {
          // Enter alone is a new line.
          if (e.key !== 'Enter' || !(e.metaKey || e.ctrlKey)) return;
          e.preventDefault();
          onSave();
        }}
      />
      {draft.text.length >= COUNT_FROM && (
        <p className="hint" aria-live="polite">
          {left.toLocaleString()} {left === 1 ? 'character' : 'characters'} left
        </p>
      )}
    </>
  );
}

/** The moods noted in the last 90 days, each a mark on its day. No line joins them: it would speak for the days without one. */
function Moods({ entries, today }: { entries: JournalEntry[]; today: string }) {
  const [ref, width] = useWidth<HTMLDivElement>();
  const from = shiftDate(today, 1 - RECENT_DAYS);
  const noted = entries.flatMap((e) => (e.mood && e.date >= from ? [{ ...e, mood: e.mood }] : [])).reverse();
  const axis = useDayAxis([], width, from, today, 4);
  const xAt = (i: number) => axis.xOf(axis.at(noted[i].date));
  const { index, here, handlers } = useScrub(noted.length, xAt);

  const title = `Your mood, last ${RECENT_DAYS} days`;
  if (!noted.length) {
    return (
      <Panel title={title}>
        <p className="quiet">Choose a mood when you write, and it shows here day by day.</p>
      </Panel>
    );
  }
  const counts = MOODS.map((m) => noted.filter((e) => e.mood === m.value).length);
  const most = Math.max(...counts);
  const top = MOODS.filter((_, i) => counts[i] === most).map((m) => m.label);
  const height = 190;
  const yOf = (mood: number) => M.top + 10 + (5 - mood) * ((height - M.top - M.bottom - 20) / 4);
  // Everything said on the day pointed at.
  const on = index === null ? [] : noted.filter((e) => e.date === noted[index].date);
  return (
    <ChartPanel title={title} table={{ columns: ['Day', 'Mood'], rows: noted.map((e) => [`${dayLabel(e.date, today)}, ${clockTime(e.time)}`, moodLabel(e.mood)]) }}>
      {/* "Rough" is a little wider than the space the axis keeps for numbers. */}
      <div className="chart" ref={ref} style={{ height, marginLeft: 4 }}>
        {width > 0 && (
          <svg width={width} height={height} {...handlers} role="img" aria-label={title}>
            <YAxis ticks={MOODS.map((m) => m.value)} yOf={yOf} width={width} format={moodLabel} />
            <XAxis from={axis.start} span={axis.span} xOf={axis.xOf} width={width} height={height} />
            <path d={noted.map((e, i) => `M${xAt(i)},${yOf(e.mood) - 7}v14`).join('')} className="data-line" />
            {on.map((e) => (
              <circle key={e.id} cx={xAt(index!)} cy={yOf(e.mood)} r={5} className="data-dot" />
            ))}
            <rect width={width} height={height} fill="transparent" />
          </svg>
        )}
        {here && on.length > 0 && (
          <Tooltip x={xAt(index!)} y={Math.min(...on.map((e) => yOf(e.mood)))} width={width}>
            <TooltipRow value={on.map((e) => moodLabel(e.mood)).join(', ')} label={dayLabel(on[0].date, today)} />
          </Tooltip>
        )}
      </div>
      <p className="hint">
        Each mark is one check-in{most > 1 && top.length < 3 && `, most often ${top.join(' and ')}`}.
      </p>
    </ChartPanel>
  );
}

/** One check-in, to change or delete. */
function EditCheckIn({ entry, when, onChanged, onClose }: { entry: JournalEntry; when: string; onChanged: () => void; onClose: () => void }) {
  const [draft, setDraft] = useState<Draft>({ text: entry.text, mood: entry.mood });
  const [deleting, setDeleting] = useState(false);
  const saving = useAction();
  const url = `/journal/${encodeURIComponent(entry.id)}`;
  const changed = draft.text !== entry.text || draft.mood !== entry.mood;
  const save = async () => {
    if (saving.busy || !changed) return;
    const done = await saving.run(async () => {
      if (!draft.text.trim()) throw new Error('Write a few words, or delete the check-in instead.');
      return sendJson('PATCH', url, { text: draft.text.trim(), mood: draft.mood });
    });
    if (!done) return;
    onChanged();
    onClose();
  };
  return (
    <Sheet
      title={`Check-in from ${when}`}
      unsaved={saving.busy ? SAVING : changed}
      onClose={onClose}
      footer={
        <>
          <button type="button" className="btn btn-danger" onClick={() => setDeleting(true)}>
            Delete check-in
          </button>
          <button type="button" className="btn btn-primary" disabled={saving.busy || !changed} onClick={save}>
            {saving.busy ? 'Saving…' : 'Save changes'}
          </button>
        </>
      }
    >
      <CheckIn draft={draft} onChange={setDraft} onSave={save} mood={`Mood for the check-in from ${when}`} words={`The check-in from ${when}`} />
      <Problem>{saving.error}</Problem>
      {deleting && (
        <Confirm
          title={`Delete the check-in from ${when}?`}
          action="Delete check-in"
          run={async () => {
            await sendJson('DELETE', url);
            onChanged();
            onClose();
          }}
          onClose={() => setDeleting(false)}
        >
          It can't be undone.
        </Confirm>
      )}
    </Sheet>
  );
}
