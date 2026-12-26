// Adding blood results, in one dialog: typed in as printed, or read by Claude from a report that's kept first. Reading
// is offered, never started by itself, and what's read is a draft: the person checks every row, and nothing is saved
// until they press Save. The same fields correct a result that's already saved.
import { type ChangeEvent, useId, useState } from 'react';
import { BIOMARKERS, type LabDocument, type LabDraft, type LabReader, type LabResult, biomarker, draftGroups, isOther, markerKey, markerUnits, specimenOf } from '../../../shared/labs.ts';
import { REPORT_ACCEPT, prepareReport, readDocument, reportName, uploadDocument } from '../../labsUpload.ts';
import { fullDate, notifyDataChanged, sendJson } from '../../lib.ts';
import { Confirm, DropZone, Field, Notice, Problem, Row, SAVING, Segmented, Sheet, type Unsaved, useAction } from '../../ui/ui.tsx';
import { Icon } from '../Icon.tsx';
import { printed } from '../LabRange.tsx';

type Fields = { name: string; valueText: string; unit: string; refText: string; panel: string };
type Line = Fields & { id: number };
/**
 * One collection's rows. dateDropped is there only for what was read from a report: whether a date was read but couldn't
 * be used, so it's left to fill in.
 */
type Group = { id: number; collected: string; lab: string; dateDropped?: boolean; rows: Line[] };

let ids = 0;
const line = (f?: Fields): Line => ({ name: '', valueText: '', unit: '', refText: '', panel: '', ...f, id: ++ids });
const blank = (today: string): Group[] => [{ id: ++ids, collected: today, lab: '', rows: [line(), line(), line()] }];
const isBlank = (r: Fields) => !(r.name + r.valueText + r.unit + r.refText).trim();
const filled = (groups: Group[]) => groups.flatMap((g) => g.rows).filter((r) => !isBlank(r)).length;
/** What was read, one group per collection date and lab, a missing date left for the person to fill in. */
const toCheck = (rows: LabDraft[]): Group[] =>
  draftGroups(rows).map((g) => ({ ...g, id: ++ids, rows: g.rows.map((r) => line({ name: r.name, valueText: r.valueText, unit: r.unit ?? '', refText: r.refText ?? '', panel: r.panel ?? '' })) }));

const dayOf = (ms: number) => fullDate(new Date(ms).toLocaleDateString('en-CA'));
const TYPE: Record<LabDocument['mime'], string> = { 'application/pdf': 'PDF', 'image/jpeg': 'JPEG', 'image/png': 'PNG', 'image/webp': 'WebP' };
/** "PDF, 1.2 MB, added Dec 3, 2026, results read Dec 4, 2026" */
export const aboutReport = (d: LabDocument) =>
  [TYPE[d.mime], d.size < 1024 * 1024 ? `${Math.max(1, Math.round(d.size / 1024))} KB` : `${(d.size / 1024 / 1024).toFixed(1)} MB`, `added ${dayOf(d.uploadedAt)}`, d.readAt !== null && `results read ${dayOf(d.readAt)}`]
    .filter(Boolean)
    .join(', ');

/** What a field is called when the server says something's wrong with it ("results[3].unit: at most 30 characters"). */
const FIELD: Record<string, string> = { collected: 'the date', name: 'the marker', valueText: 'the result', unit: 'the unit', refText: 'the range', lab: 'the lab', panel: 'the panel', refLow: 'the range', refHigh: 'the range' };

/** Saves new results (`to` is where they came from), or a correction of the one with this id. Says what's wrong by the row it's in. */
async function send(groups: Group[], today: string, to: 'manual' | 'report' | { id: string }): Promise<number> {
  const sent: { where: string; row: Fields & { collected: string; lab: string } }[] = [];
  for (const g of groups) {
    const rows = g.rows.filter((r) => !isBlank(r));
    if (!rows.length) continue;
    // Two collections on one day are from different labs, so the lab is named too.
    const sameDay = g.lab && groups.some((o) => o !== g && o.collected === g.collected) ? ` from ${g.lab}` : '';
    const on = groups.length > 1 ? ` for ${g.collected ? fullDate(g.collected) : 'the undated results'}${sameDay}` : '';
    if (!g.collected) throw new Error(`Add the date the sample was collected${on}.`);
    if (g.collected > today) throw new Error("The collection date can't be in the future.");
    for (const { id, ...fields } of rows) {
      const where = typeof to === 'object' ? '' : ` in row ${g.rows.findIndex((r) => r.id === id) + 1}${on}`;
      if (!fields.name.trim() || !fields.valueText.trim()) throw new Error(`Add both a marker and a result${where}.`);
      sent.push({ where, row: { ...fields, collected: g.collected, lab: g.lab } });
    }
  }
  if (!sent.length) throw new Error(typeof to === 'object' ? 'Add both a marker and a result.' : 'Add at least one result.');
  try {
    if (typeof to === 'object') await sendJson('PATCH', `/labs/${encodeURIComponent(to.id)}`, sent[0].row);
    else return (await sendJson<{ added: number }>('POST', '/labs', { results: sent.map((s) => s.row), source: to })).added;
    return 1;
  } catch (e) {
    const m = /^results?(?:\[(\d+)\])?\.(\w+): (.*)$/.exec((e as Error).message);
    throw m ? new Error(`Check ${FIELD[m[2]] ?? m[2]}${sent[Number(m[1] ?? 0)]?.where ?? ''}: ${m[3]}.`) : e;
  }
}

/** One collection: when and where, then its results. `only`: a saved result being corrected, so no rows come or go. */
function Collection({ g, title, today, set, only }: { g: Group; title?: string; today: string; set: (g: Group) => void; only?: boolean }) {
  return (
    <section className="stack">
      <div className="stack-tight">
        {title && <h3>{title}</h3>}
        {g.dateDropped !== undefined && !g.collected && (
          <Notice tone="watch" icon="calendar">
            {g.dateDropped ? "The date read from the report doesn't look right. Check it and add it." : "The report didn't show when these were collected. Add the date before saving."}
          </Notice>
        )}
        <div className="fields">
          <Field label="Collected on">
            <input type="date" max={today} value={g.collected} onChange={(e) => set({ ...g, collected: e.target.value })} />
          </Field>
          <Field label="Lab (optional)">
            <input value={g.lab} maxLength={80} placeholder="e.g. Quest" onChange={(e) => set({ ...g, lab: e.target.value })} />
          </Field>
        </div>
      </div>
      {g.rows.map((r, i) => (
        <ResultFields
          key={r.id}
          r={r}
          n={only ? undefined : i + 1}
          set={(patch) => set({ ...g, rows: g.rows.map((o) => (o.id === r.id ? { ...o, ...patch } : o)) })}
          remove={() => set({ ...g, rows: g.rows.filter((o) => o.id !== r.id) })}
        />
      ))}
      {!only && (
        <div>
          <button type="button" className="btn btn-small" onClick={() => set({ ...g, rows: [...g.rows, line()] })}>
            <Icon name="plus" size={16} />
            Add a row
          </button>
        </div>
      )}
    </section>
  );
}

function ResultFields({ r, n, set, remove }: { r: Line; n?: number; set: (patch: Partial<Fields>) => void; remove: () => void }) {
  const id = useId();
  // Matched as the server will store it: a row on a urine or stool panel is never a blood marker.
  const found = r.name.trim() ? markerKey(r.name, r.panel) : null;
  const known = found && !isOther(found) ? biomarker(found) : undefined;
  const specimen = found && !known ? specimenOf(r.name, r.panel) : null;
  const units = known ? markerUnits(known.key) : [];
  const hint = known ? (known.name === r.name.trim() ? 'A marker healthOS knows' : `Read as ${known.name}`) : found && `Kept as printed${specimen ? `, as a ${specimen} result` : ''}`;
  const input = (key: keyof Fields, maxLength: number, placeholder: string) => ({ value: r[key], maxLength, placeholder, onChange: (e: ChangeEvent<HTMLInputElement>) => set({ [key]: e.target.value }) });
  return (
    <div className="lab-fields" role="group" aria-label={n ? `Row ${n}` : 'Result'}>
      <Field label={n ? `Marker ${n}` : 'Marker'} hint={hint}>
        <input list="lab-markers" {...input('name', 120, 'e.g. Vitamin D')} />
      </Field>
      <Field label="Result">
        <input {...input('valueText', 60, '32 or <0.5')} />
      </Field>
      <Field label="Unit">
        <input list={id} {...input('unit', 30, units[0] ?? 'mg/dL')} />
      </Field>
      <Field label="Lab's range">
        <input {...input('refText', 80, '30-100 or <200')} />
      </Field>
      <Field label="Panel (optional)">
        <input {...input('panel', 80, 'Lipid panel')} />
      </Field>
      {n && (
        <button type="button" className="icon-btn" onClick={remove} aria-label={`Remove row ${n}`}>
          <Icon name="x" size={16} />
        </button>
      )}
      <datalist id={id}>
        {units.map((u) => (
          <option key={u} value={u} />
        ))}
      </datalist>
    </div>
  );
}

const MarkerNames = () => (
  <datalist id="lab-markers">
    {BIOMARKERS.map((b) => (
      <option key={b.key} value={b.name} />
    ))}
  </datalist>
);

/** What closing the dialog now would lose. */
const LEAVING = {
  typed: ["Discard the results you've typed?", "They haven't been saved.", 'Discard'],
  read: ['Discard the results read from your report?', "They haven't been saved. The report stays in Lab reports, but reading it again counts as a new read.", 'Discard'],
  reading: ['Close while Claude is reading?', 'What it reads will be lost, and reading the report again counts as a new read.', 'Close anyway'],
  sending: ['Close while your report is uploading?', "It may still arrive, but you won't be told if something goes wrong.", 'Close anyway'],
  saving: SAVING,
} satisfies Record<string, Unsaved>;

export function AddResults({ kept, today, reader, unavailable, onReports, onSaved, onClose }: {
  /** A report already kept, to open, read or delete. */
  kept?: LabDocument;
  today: string;
  reader: { data?: LabReader; error?: Error };
  /** Why reports can't be read here, if they can't. */
  unavailable?: string;
  /** The kept reports changed, or one was read. */
  onReports: () => void;
  onSaved: (n: number) => void;
  onClose: () => void;
}) {
  const [from, setFrom] = useState<'typed' | 'report'>(kept ? 'report' : 'typed');
  const [typed, setTyped] = useState(() => blank(today));
  const [doc, setDoc] = useState(kept);
  const [read, setRead] = useState<{ count: number; note: string | null; groups: Group[] } | null>(null);
  // How much of the file has been sent; null while it's being prepared.
  const [share, setShare] = useState<number | null>(null);
  const [deleting, setDeleting] = useState(false);
  const sending = useAction();
  const reading = useAction();
  const saving = useAction();

  const review = from === 'report' ? read : null;
  const groups = review ? review.groups : typed;
  const setGroups = (next: Group[]) => (review ? setRead({ ...review, groups: next }) : setTyped(next));
  const n = filled(groups);
  const leaving = saving.busy ? 'saving' : reading.busy ? 'reading' : read ? 'read' : filled(typed) ? 'typed' : sending.busy ? 'sending' : null;

  /** Kept first: prepared on this device, then sent. Reading it is a separate choice. */
  const keep = async ([file]: File[]) => {
    const sent = await sending.run(async () => {
      setShare(null);
      const blob = await prepareReport(file);
      setShare(0);
      return (await uploadDocument(blob, reportName(file, blob), setShare)).document;
    });
    if (!sent) return;
    setDoc(sent);
    onReports();
  };
  const readResults = async () => {
    const got = await reading.run(async () => {
      const r = await readDocument(doc!.id);
      if (!r.rows.length) throw new Error(r.note ?? 'No results could be read from that file.');
      return r;
    });
    onReports();
    if (got) setRead({ count: got.rows.length, note: got.note, groups: toCheck(got.rows) });
  };
  const save = async () => {
    const saved = await saving.run(() => send(groups, today, review ? 'report' : 'manual'));
    if (saved === undefined) return;
    onSaved(saved);
    // Rows still waiting in the other way of adding stay open, to be saved too.
    if (review && filled(typed)) {
      setRead(null);
      setFrom('typed');
    } else if (!review && read) {
      setTyped(blank(today));
      setFrom('report');
    } else onClose();
  };

  const form = review || from === 'typed';
  return (
    <Sheet
      title={review ? 'Check what was read' : kept ? 'Lab report' : 'Add results'}
      size="lg"
      unsaved={leaving && LEAVING[leaving]}
      onClose={onClose}
      footer={
        form && (
          <>
            <Problem>{saving.error}</Problem>
            <button type="button" className="btn btn-primary" disabled={saving.busy || !n} onClick={save}>
              {saving.busy ? 'Saving…' : n ? `Save ${n} ${n === 1 ? 'result' : 'results'}` : 'Save results'}
            </button>
          </>
        )
      }
    >
      {!kept && (
        <div>
          <Segmented
            label="How to add results"
            value={from}
            onChange={(v) => {
              setFrom(v);
              saving.setError(null);
            }}
            options={[
              { value: 'typed', label: 'Type them in' },
              { value: 'report', label: 'From a report' },
            ]}
          />
        </div>
      )}
      {form ? (
        <>
          {review ? (
            <p>
              Claude read {review.count} {review.count === 1 ? 'result' : 'results'} from <strong>{doc!.name}</strong>. Compare each row with{' '}
              <a href={reportUrl(doc!)} target="_blank" rel="noopener noreferrer">
                the report (opens in a new tab)
              </a>
              . Correct anything that's off, or remove it. Nothing is saved until you press Save.
            </p>
          ) : (
            <p className="quiet">Type each result as it's printed on your report, with the range printed beside it. Leave a row empty to skip it.</p>
          )}
          {review?.note && <Notice icon="alert">{review.note}</Notice>}
          <MarkerNames />
          {groups.map((g, i) => (
            <Collection key={g.id} g={g} title={groups.length > 1 ? `Collection ${i + 1} of ${groups.length}` : undefined} today={today} set={(next) => setGroups(groups.map((o) => (o.id === g.id ? next : o)))} />
          ))}
        </>
      ) : (
        <>
          <div className="stack-tight">
            {doc ? (
              <div className="rows">
                <Row icon={doc.mime === 'application/pdf' ? 'file-text' : 'image'} title={doc.name} note={aboutReport(doc)}>
                  <a className="btn btn-small" href={reportUrl(doc)} target="_blank" rel="noopener noreferrer" aria-label={`Open ${doc.name} in a new tab`}>
                    Open
                  </a>
                  <button type="button" className="btn btn-small btn-danger" onClick={() => setDeleting(true)} aria-label={`Delete ${doc.name}`}>
                    Delete
                  </button>
                </Row>
              </div>
            ) : (
              <DropZone button="Choose a report" hint="A PDF, or a photo or screenshot of the results. It's kept in your account, and only you can open it." accept={REPORT_ACCEPT} disabled={sending.busy} onFiles={keep} />
            )}
            {/* Always there, so what happens is read out. */}
            <div role="status" className="stack-tight">
              {sending.busy && <p>{share === null ? 'Preparing your file…' : `Uploading… ${Math.round(share * 100)}%`}</p>}
              {doc && !kept && <p>Your report is kept in Lab reports.</p>}
            </div>
            {sending.busy && <progress value={share ?? 0} aria-label="Upload" />}
            <Problem>{sending.error}</Problem>
          </div>
          <Reading doc={doc} r={reader.data} unknown={!reader.data && !reader.error} unavailable={unavailable} action={reading} read={readResults} />
        </>
      )}
      {deleting && doc && (
        <Confirm
          title={`Delete ${doc.name}?`}
          action="Delete report"
          run={async () => {
            await sendJson('DELETE', `/labs/documents/${encodeURIComponent(doc.id)}`);
            onReports();
            onClose();
          }}
          onClose={() => setDeleting(false)}
        >
          It can't be undone. Results you saved from it stay.
        </Confirm>
      )}
    </Sheet>
  );
}

const reportUrl = (doc: LabDocument) => `/api/labs/documents/${encodeURIComponent(doc.id)}`;

/** What reading a report means, said before anything is sent: where it goes, what it counts as, and that rows are checked. */
function Reading({ doc, r, unknown, unavailable, action, read }: { doc?: LabDocument; r?: LabReader; unknown: boolean; unavailable?: string; action: { busy: boolean; error: string | null }; read: () => void }) {
  if (unavailable) return <p className="quiet">{unavailable}</p>;
  const own = r?.source === 'own';
  const left = r ? Math.max(0, r.limit - r.usedToday) : null;
  return (
    <section className="inset stack-tight">
      <h3>{doc ? 'Read the results from this report?' : 'Then Claude can read the results for you'}</h3>
      <p>
        The report is sent to <strong>Claude, Anthropic's AI</strong>, to read the results, only if you ask. The original stays here in Lab reports.
      </p>
      <p>{own ? "It runs on your own Claude key, so it doesn't use the shared daily questions." : `Reading a report counts as one of your Ask McFly questions today${left === null ? '' : ` (you have ${left} left)`}.`}</p>
      <p>You check every row before anything is saved.</p>
      {left === 0 && (
        <p className="is-watch">
          {own ? "You've used your own Claude key the most it takes in a day." : "You've used today's Ask McFly questions."} Try again tomorrow, or type the results in.
        </p>
      )}
      {doc && (
        // Until it's known what reading would use, the button waits; if that can't be found out, the server decides.
        <div>
          <button type="button" className="btn btn-primary" disabled={action.busy || unknown || left === 0} onClick={read}>
            {action.busy ? 'Reading…' : 'Read results'}
          </button>
        </div>
      )}
      <p role="status" className="small quiet">
        {action.busy && 'Claude is reading your report. This can take up to a minute.'}
      </p>
      <Problem>{action.error}</Problem>
    </section>
  );
}

/** A saved result, to correct or delete. */
export function EditResult({ r, today, onClose }: { r: LabResult; today: string; onClose: () => void }) {
  // Only a printed range is the person's to correct; a typical one isn't on their report.
  const [start] = useState<Group>({ id: 0, collected: r.collected, lab: r.lab, rows: [line({ name: r.name, valueText: r.valueText, unit: r.unit, refText: r.range?.kind === 'lab' ? r.range.text : '', panel: r.panel })] });
  const [g, setG] = useState(start);
  const changed = JSON.stringify(g) !== JSON.stringify(start);
  const [deleting, setDeleting] = useState(false);
  const saving = useAction();
  const done = () => {
    notifyDataChanged();
    onClose();
  };
  return (
    <Sheet
      title="Edit result"
      size="lg"
      unsaved={saving.busy ? SAVING : changed}
      onClose={onClose}
      footer={
        <>
          <button type="button" className="btn btn-danger" onClick={() => setDeleting(true)}>
            Delete result
          </button>
          <Problem>{saving.error}</Problem>
          <button
            type="button"
            className="btn btn-primary"
            disabled={saving.busy || !changed}
            onClick={async () => {
              if ((await saving.run(() => send([g], today, { id: r.id }))) !== undefined) done();
            }}
          >
            {saving.busy ? 'Saving…' : 'Save changes'}
          </button>
        </>
      }
    >
      <MarkerNames />
      <Collection g={g} today={today} set={setG} only />
      {deleting && (
        <Confirm
          title="Delete this result?"
          action="Delete result"
          run={async () => {
            await sendJson('DELETE', `/labs/${encodeURIComponent(r.id)}`);
            done();
          }}
          onClose={() => setDeleting(false)}
        >
          {r.name} from {fullDate(r.collected)}, {printed(r)}. It can't be undone.
        </Confirm>
      )}
    </Sheet>
  );
}
