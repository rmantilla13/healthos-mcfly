// What a measurement means: what it is, how it's taken, what can move it above or below the person's usual, what's
// typical, and when to get help. The body map and every metric's sheet show this same panel. The words are in
// shared/learn.ts and shared/metrics.ts.
import { LEARN, type LearnKey, learnKeyOf } from '../../shared/learn.ts';
import { METRIC_INFO, type MetricKey, isMetricKey } from '../../shared/metrics.ts';
import type { Against } from '../../shared/usual.ts';
import { Icon } from '../components/Icon.tsx';
import './body.css';

/** What the two sides are called, where "your usual" isn't what a reading is compared with. */
const SIDES: Partial<Record<LearnKey, [string, string]>> = {
  blood_tests: ["Above the lab's range", "Below the lab's range"],
  body_composition: ['If it goes up', 'If it goes down'],
  spo2: ['If it runs high', 'If it runs low'],
};

/** `of`: the measurement, or a metric it covers. `at`: where the latest reading sits, so the side it's on comes first and says so. */
export function Explain({ of, at = null }: { of: LearnKey | MetricKey; at?: Against | null }) {
  const about = isMetricKey(of) ? METRIC_INFO[of].about : undefined;
  const id = isMetricKey(of) ? learnKeyOf(of) : of;
  const l = id ? LEARN[id] : undefined;
  const sources = [...(l?.sources ?? []), ...(about ? [about.source] : [])].filter((s, i, all) => all.findIndex((x) => x.href.split('?')[0] === s.href.split('?')[0]) === i);
  const [above, below] = (id && SIDES[id]) ?? ['If it runs higher than usual', 'If it runs lower than usual'];
  const side = at?.endsWith('above') ? 'above' : at?.endsWith('below') || at?.endsWith('low') ? 'below' : null;
  const sides = l ? [{ key: 'above', title: above, ...l.above }, { key: 'below', title: below, ...l.below }] : [];
  if (side === 'below') sides.reverse();
  return (
    <div className="explain">
      {about && <p>{about.what}</p>}
      {l && (
        <section>
          <h3>How it's measured</h3>
          <p>{l.where}</p>
        </section>
      )}
      {l && (
        <div className="explain-sides">
          {sides.map((s) => (
            <section key={s.key} className="inset">
              <h3>
                {s.title}
                {s.key === side && (
                  <span className="chip" data-tone="watch">
                    You now
                  </span>
                )}
              </h3>
              <p>{s.says}</p>
              <p className="small quiet">It can go with</p>
              <ul>
                {s.causes.map((c) => (
                  <li key={c}>{c}</li>
                ))}
              </ul>
            </section>
          ))}
        </div>
      )}
      {l?.adults && (
        <section>
          <h3>What's typical for adults</h3>
          <p>{l.adults}</p>
        </section>
      )}
      {l && (
        <section>
          <h3>When to talk to a doctor</h3>
          <p>{l.check}</p>
        </section>
      )}
      {l?.urgent && (
        <div className="notice" data-tone="error">
          <Icon name="alert" />
          <p>{l.urgent}</p>
        </div>
      )}
      <p className="small quiet">
        {about ? `${about.caveat} ` : 'General information, not a diagnosis. '}
        Read more:{' '}
        {sources.map((s, i) => (
          <span key={s.href}>
            {i > 0 && ', '}
            <a href={s.href} target="_blank" rel="noopener noreferrer">
              {s.label.replace(' · ', ': ')}
            </a>
          </span>
        ))}
        .
      </p>
    </div>
  );
}
