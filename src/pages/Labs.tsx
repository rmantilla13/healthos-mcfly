// Blood records (#/labs): each marker's latest result on the range its lab printed, and how it changed since the test
// before; then every test as printed, and the original reports, kept in the person's account. Results are typed in as
// printed, or read from a kept report by Claude, only when the person asks, and checked by them before anything is
// saved (?tab=add opens that). A status only says where a number sits on a range; nothing here is a diagnosis.
import '../styles/records.css';
import { type ReactNode, useEffect, useState } from 'react';
import { type LabDocument, type LabDocuments, type LabMarker, type LabPanel, type LabReader, type LabResult, type LabsData, rangeLabel, statusHint, undrawnReasons, unitKey } from '../../shared/labs.ts';
import type { Status } from '../../shared/types.ts';
import { Explain } from '../body/Explain.tsx';
import { Legend, TrendChart } from '../charts/Charts.tsx';
import { stepDigits } from '../charts/core.tsx';
import { Icon } from '../components/Icon.tsx';
import { LabStatus, LabStrip, isOut, num, printed, sinceLast } from '../components/LabRange.tsx';
import { AddResults, EditResult, aboutReport } from '../components/labs/AddResults.tsx';
import { fmt, fullDate, href, notifyDataChanged, useApi } from '../lib.ts';
import { Empty, Loading, Notice, Panel, Row, Segmented, Sheet, Unit } from '../ui/ui.tsx';

const NOT_SET_UP = "Reading reports isn't set up on this server yet. You can still type results in.";
const TURNED_OFF = 'Reading reports uses Ask McFly, which is turned off right now. You can still type results in.';

/** "Dec 3, 2026 at Quest" */
const from = (r: { collected: string; lab: string }) => fullDate(r.collected) + (r.lab && ` at ${r.lab}`);
const count = (n: number, word: string) => `${n.toLocaleString()} ${word}${n === 1 ? '' : 's'}`;

/** In the order each key first appears. */
function groupBy<T>(items: T[], keyOf: (item: T) => string): T[][] {
  const groups = new Map<string, T[]>();
  for (const item of items) groups.set(keyOf(item), [...(groups.get(keyOf(item)) ?? []), item]);
  return [...groups.values()];
}

export function Labs({ params }: { status: Status; params: URLSearchParams }) {
  const { data, error, loading } = useApi<LabsData>('/labs');
  const docs = useApi<LabDocuments>('/labs/documents');
  const reader = useApi<LabReader>('/labs/reader');
  // What's open: adding results (with a kept report, `doc`, or without), a marker, or a test as printed.
  const [adding, setAdding] = useState<{ doc?: LabDocument } | null>(null);
  const [marker, setMarker] = useState<string | null>(null);
  const [test, setTest] = useState<string | null>(null);
  const [added, setAdded] = useState('');

  useEffect(() => {
    if (params.get('tab') !== 'add') return;
    setAdding({});
    // Used up, so the same link opens the form again after it's closed.
    history.replaceState(null, '', href('labs'));
  }, [params]);

  if (!data) return <Loading error={error} what="your blood results" />;
  const opened = data.markers.find((m) => m.key === marker);
  const tests = groupBy(data.panels, from);
  const openTest = tests.find(([p]) => from(p) === test);
  const add = (
    <button type="button" className="btn btn-primary" onClick={() => setAdding({})}>
      <Icon name="plus" size={16} />
      Add results
    </button>
  );
  return (
    <>
      {/* Always there, so the words are read out when they arrive. */}
      <div role="status" className={added ? undefined : 'sr-only'}>
        {added && <Notice icon="check">{added}</Notice>}
      </div>

      {data.count === 0 ? (
        <Panel>
          <Empty title="No blood results yet" action={add}>
            Type them in, or add the report. Each one shows on the range your lab printed, with how it changes from test to test.
          </Empty>
        </Panel>
      ) : (
        <Markers data={data} loading={loading} add={add} open={setMarker} />
      )}

      <div className="cols">
        {tests.length > 0 && (
          <Panel title="Each test, as printed">
            <div className="rows">
              {tests.map((t) => (
                <Row key={from(t[0])} title={fullDate(t[0].collected)} note={[t[0].lab, count(t.flatMap((p) => p.results).length, 'result')].filter(Boolean).join(', ')} onClick={() => setTest(from(t[0]))} />
              ))}
            </div>
          </Panel>
        )}
        <Panel title="Lab reports">
          {!docs.data ? (
            <Loading error={docs.error} what="your lab reports" />
          ) : docs.data.documents.length ? (
            <div className="rows">
              {docs.data.documents.map((doc) => (
                <Row key={doc.id} icon={doc.mime === 'application/pdf' ? 'file-text' : 'image'} title={doc.name} note={aboutReport(doc)} onClick={() => setAdding({ doc })} />
              ))}
            </div>
          ) : (
            <p className="quiet">The reports you add are kept here. Only you can open them.</p>
          )}
        </Panel>
      </div>

      <Panel title="What a blood test shows">
        <Explain of="blood_tests" />
      </Panel>

      {opened && <MarkerSheet m={opened} today={data.today} onClose={() => setMarker(null)} />}
      {openTest && <TestSheet test={openTest} onClose={() => setTest(null)} />}
      {adding && (
        <AddResults
          kept={adding.doc}
          today={data.today}
          reader={reader}
          unavailable={reader.data?.source === null ? (reader.data.reason === 'off' ? TURNED_OFF : NOT_SET_UP) : undefined}
          onReports={() => {
            docs.reload();
            reader.reload();
          }}
          onSaved={(n) => {
            setAdded(`Added ${count(n, 'result')}.`);
            notifyDataChanged();
          }}
          onClose={() => setAdding((now) => (now === adding ? null : now))}
        />
      )}
    </>
  );
}

/** Each marker's latest result, under the test it came from, newest first. A row opens every result of that marker. */
function Markers({ data, loading, add, open }: { data: LabsData; loading: boolean; add: ReactNode; open: (key: string) => void }) {
  const [show, setShow] = useState<'all' | 'out'>('all');
  const all = data.markers;
  const out = all.filter((m) => isOut(m.latest));
  // Newest first, then by panel, with what was on none at the end.
  const groups = groupBy(show === 'out' && out.length ? out : all, ({ latest: l }) => `${from(l)}\n${l.panel}`).sort(
    ([{ latest: a }], [{ latest: b }]) => b.collected.localeCompare(a.collected) || Number(!a.panel) - Number(!b.panel) || a.panel.localeCompare(b.panel),
  );
  // When one test is behind them all, it's named once, above the list.
  const one = all.every((m) => from(m.latest) === from(all[0].latest));
  const finding = out.length ? `${out.length} of ${count(all.length, 'marker')} ${out.length === 1 ? 'is outside its' : 'are outside their'} range` : all.some((m) => m.latest.status) ? 'Nothing is outside its range' : 'Latest results';
  return (
    <Panel title={finding} note={one && `Tested ${from(all[0].latest)}`} className={loading ? 'is-refreshing' : ''}>
      {data.demo && <Notice>These are demo results. Add your own and they take their place.</Notice>}
      <div className="line">
        {out.length > 0 && out.length < all.length && (
          <Segmented
            label="Markers to show"
            value={show}
            onChange={setShow}
            options={[
              { value: 'all', label: 'All' },
              { value: 'out', label: 'Outside range' },
            ]}
          />
        )}
        <div className="push">{add}</div>
      </div>
      <div>
        <div className="lab-line lab-head small quiet" aria-hidden="true">
          <span>Marker</span>
          <span>Latest</span>
          <span>Lab's range</span>
          <span>Since the last test</span>
        </div>
        {groups.map((markers) => {
          const { latest } = markers[0];
          return (
            <section key={`${from(latest)}\n${latest.panel}`} className="lab-group">
              <h3 className="line">
                {latest.panel || 'Results'}
                {!one && <span className="small quiet">{from(latest)}</span>}
              </h3>
              <div className="rows">
                {markers.map((m) => (
                  <button key={m.key} type="button" className="row lab-line" onClick={() => open(m.key)}>
                    <div className="lab-name">
                      {m.name} <LabStatus r={m.latest} />
                    </div>
                    <div className="lab-value">
                      {m.latest.valueText}<Unit>{m.latest.unit ?? undefined}</Unit>
                    </div>
                    <div className="lab-range">
                      <LabStrip r={m.latest} past={m.points.filter((p) => p.id !== m.latest.id).map((p) => p.value)} />
                    </div>
                    <div className="lab-since small quiet">{sinceLast(m, data.today)}</div>
                    <Icon name="chevron-right" size={16} />
                  </button>
                ))}
              </div>
            </section>
          );
        })}
      </div>
      <p className="small quiet">Each result is compared with the range printed on its own report, or with a typical adult range when the report had none. The small lines on a range are earlier results.</p>
    </Panel>
  );
}

/** One marker: how it changed on its lab's range, and every result as printed, each of which can be corrected or deleted. */
function MarkerSheet({ m, today, onClose }: { m: LabMarker; today: string; onClose: () => void }) {
  const [editing, setEditing] = useState<LabResult | null>(null);
  const { latest, points, history: all } = m;
  const { range, unit } = latest;
  const placed = range && (range.low !== null || range.high !== null);
  const hint = statusHint(latest);
  const reasons = undrawnReasons(m).join(' ');
  const converted = [...new Set(all.filter((h) => unitKey(h.unit) !== unitKey(unit) && points.some((p) => p.id === h.id)).map((h) => h.unit))];
  return (
    <Sheet title={m.name} size="lg" onClose={onClose}>
      <div className="stack-tight">
        <div className="line">
          <p className="stat">
            {latest.valueText}<Unit>{unit}</Unit>
          </p>
          <LabStatus r={latest} />
        </div>
        <p className="quiet">
          {from(latest)}. {sinceLast(m, today)}.
        </p>
        {hint && <p>{hint}</p>}
      </div>

      {points.length > 1 ? (
        <div className="stack-tight">
          {placed && <Legend items={[{ label: `${range.kind === 'lab' ? "Lab's range" : 'Typical adult range'}, ${range.text}`, color: 'var(--usual)' }]} />}
          <TrendChart
            points={points.map((p) => ({ date: p.date, value: p.value }))}
            range={placed ? range : undefined}
            format={(v) => `${num(v)} ${unit}`.trim()}
            tickFormat={(v, step) => fmt(v, stepDigits(step))}
            periodLabel={fullDate}
            gapDays={Infinity}
            dots
            label={`${m.name} over time`}
          />
          <p className="small quiet">
            {placed && all.some((h) => h.range && h.range.text !== range.text) && 'The range shown is the latest one. Earlier reports printed others, listed below. '}
            {converted.length > 0 && `Results in ${converted.join(' and ')} are shown in ${unit}. `}
            {reasons}
          </p>
        </div>
      ) : (
        <p className="quiet">{all.length === 1 ? 'One result so far. A chart shows here once there are two to compare.' : `A chart needs two results on one scale. ${reasons}`}</p>
      )}

      <section>
        <h3>Every result</h3>
        <div className="rows">
          {all.toReversed().map((h) => {
            const why = statusHint(h);
            const details = [h.panel, h.name !== m.name && `printed as “${h.name}”`, { report: 'read from a report', manual: 'typed in' }[h.source]].filter(Boolean).join(', ');
            return (
              <Row
                key={h.id}
                title={
                  <>
                    {printed(h)} <LabStatus r={h} />
                  </>
                }
                note={
                  <>
                    {from(h)}
                    {h.range && `, range ${rangeLabel(h)}`}
                    {details && (
                      <>
                        <br />
                        {details[0].toUpperCase() + details.slice(1)}
                      </>
                    )}
                    {why && why !== hint && (
                      <>
                        <br />
                        {why}
                      </>
                    )}
                  </>
                }
              >
                <button type="button" className="btn btn-small" aria-label={`Edit the result from ${fullDate(h.collected)}`} onClick={() => setEditing(h)}>
                  Edit
                </button>
              </Row>
            );
          })}
        </div>
      </section>
      {editing && <EditResult r={editing} today={today} onClose={() => setEditing((now) => (now === editing ? null : now))} />}
    </Sheet>
  );
}

/** One day's results from one lab, by panel, with every name and range as the report printed it. */
function TestSheet({ test, onClose }: { test: LabPanel[]; onClose: () => void }) {
  return (
    <Sheet title={from(test[0])} onClose={onClose}>
      <table>
        <thead>
          <tr>
            <th scope="col">Marker</th>
            <th scope="col">Result</th>
            <th scope="col">Range</th>
          </tr>
        </thead>
        {/* What was on no panel comes first: under another panel's name it would look like part of it. */}
        {test.toSorted((a, b) => Number(Boolean(a.panel)) - Number(Boolean(b.panel))).map((p) => (
          <tbody key={p.panel}>
            {p.panel && (
              <tr>
                <th colSpan={3} scope="rowgroup" className="lab-panel">
                  {p.panel}
                </th>
              </tr>
            )}
            {p.results.map((r) => (
              <tr key={r.id}>
                <td>
                  {r.name} <LabStatus r={r} />
                </td>
                <td className={r.value === null ? undefined : 'nowrap'}>{printed(r)}</td>
                <td>{rangeLabel(r)}</td>
              </tr>
            ))}
          </tbody>
        ))}
      </table>
    </Sheet>
  );
}
