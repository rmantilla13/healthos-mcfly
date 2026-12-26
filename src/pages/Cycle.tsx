// Cycle tracking, shown only when it's on: where this cycle is, logging today, the calendar, and the cycles before.
// The data comes from GET /api/cycle on its own, never from the summary, so nothing else on the dashboard (or Ask
// McFly's summary tool) carries it. Every estimate here is worded as one: no day is ever shown as safe, and nothing is
// fit to use as contraception.
import { useState } from 'react';
import type { CycleData, CycleEstimate, Status } from '../../shared/types.ts';
import { Calendar } from '../components/cycle/Calendar.tsx';
import { Lengths, Patterns, Temperature } from '../components/cycle/History.tsx';
import { DaySheet, LogToday } from '../components/cycle/LogDay.tsx';
import { Strip } from '../components/cycle/Strip.tsx';
import { DAYS, LOG, PHASE, READINGS, estimateOf, headline, plural, span } from '../components/cycle/words.ts';
import { fmtDate, href, shiftDate, useApi } from '../lib.ts';
import { Loading, Panel } from '../ui/ui.tsx';
import '../components/cycle/cycle.css';

const SETTINGS = `${href('profile')}?tab=show`;

export function Cycle({ status }: { status: Status }) {
  const on = status.settings.cycleTracking;
  const { data, error } = useApi<CycleData>(on ? LOG : null);
  const [open, setOpen] = useState<string | null>(null);

  if (!on || data?.enabled === false) {
    return (
      <Panel title="Cycle tracking is off">
        <p>Turn it on to log periods, symptoms and temperature, and to see when your next period is likely to start. Only you can see it.</p>
        <a className="btn" href={SETTINGS}>
          Turn it on in your profile
        </a>
      </Panel>
    );
  }
  if (!data) return <Loading error={error} what="your cycle" />;

  return (
    <>
      <ThisCycle data={data} />
      <div className="cols">
        <LogToday data={data} onMore={() => setOpen(data.today)} />
        <Calendar data={data} oldest={shiftDate(data.today, 1 - DAYS)} onOpen={setOpen} />
      </div>
      {data.history?.length ? (
        <>
          <div className="cols">
            <Lengths data={data} />
            <Patterns insights={data.insights} />
          </div>
          <Temperature data={data} />
        </>
      ) : null}
      <p className="small quiet">
        Only you can see this page. In your profile you can <a href={SETTINGS}>turn tracking off</a>, choose whether <a href={`${href('profile')}?tab=sharing`}>family sees your phase</a>, or{' '}
        <a href={`${href('profile')}?tab=data`}>delete your cycle data</a>.
      </p>
      {open && <DaySheet key={open} date={open} data={data} onClose={() => setOpen((now) => (now === open ? null : now))} />}
    </>
  );
}

function ThisCycle({ data }: { data: CycleData }) {
  const { current, phase } = data;
  const estimate = estimateOf(data);
  if (!current || !estimate) {
    return (
      <Panel className="cycle-lead" title={headline(data)}>
        <p className="quiet">
          {current ? (
            'Log your most recent one to see estimates again.'
          ) : (
            <>
              Log the first day of your next one below, or bring in your history from Apple Health in <a href={href('integrations')}>Integrations</a>.
            </>
          )}
        </p>
      </Panel>
    );
  }
  const now = data.history?.at(-1);
  const best = data.fertility?.reduce((a, b) => (b.chance > a.chance ? b : a), data.fertility[0]);
  return (
    <Panel className="cycle-lead" title={headline(data)}>
      {estimate.nextPeriod.latest < data.today && <p className="quiet">If it has started, log its first day in the calendar below.</p>}
      <Strip data={{ ...data, current }} estimate={estimate} />
      <dl className="stats">
        {phase && (
          <div>
            <dt>Now</dt>
            <dd className="stat">{PHASE[phase.name].name}</dd>
            <dd>{PHASE[phase.name].note}</dd>
          </div>
        )}
        <div>
          <dt>Fertile days</dt>
          <dd className="stat">{span(estimate.fertile.start, estimate.fertile.end)}</dd>
          {best && (
            <dd>
              The most fertile day {best.date < data.today ? 'was' : 'is'} around {fmtDate(best.date)}.
            </dd>
          )}
        </div>
        <div>
          <dt>Ovulation</dt>
          <dd className="stat">Around {fmtDate(now?.ovulation?.date ?? estimate.ovulation)}</dd>
          <dd>{ovulationNote(data, estimate)}</dd>
        </div>
      </dl>
      <p className="small quiet">
        {estimate.confidence === 'low' ? 'These are early estimates' : 'These dates are estimates'}, based on {basis(estimate)}. Ovulation tests, cervical mucus and your temperature on waking make them more exact. They can still be wrong, so don’t use them as contraception: a day outside the fertile days isn’t a safe day.
      </p>
    </Panel>
  );
}

function basis({ cycles, basis }: CycleEstimate) {
  if (cycles < 2) return 'typical cycles until you have logged a few of your own';
  if (basis === 'calendar') return `your last ${plural(Math.min(cycles, 12), 'cycle')}`;
  return `this cycle’s ${basis === 'bbt' ? 'temperature rise' : 'LH test'} and your past cycles`;
}

/** How the ovulation day is known, or what would tell. */
function ovulationNote(data: CycleData, estimate: CycleEstimate) {
  const now = data.history?.at(-1);
  if (now?.status === 'confirmed') return `Found by a lasting rise in your ${READINGS[now.ovulation?.tempSource ?? 'bbt']}.`;
  if (now?.status === 'lh_test') return 'The day after your positive LH test.';
  if (now?.temperature && data.today <= shiftDate(estimate.ovulation, 3)) return `Watching your ${READINGS[now.temperature.source]} for the rise that follows it.`;
  return 'No test or temperature rise has shown it yet.';
}
