// What a resting heart rate and its variability look like: a few heartbeats at the person's own pace, with gaps that
// differ by as much as theirs do. It's drawn from the two numbers, not from a recording, and says so.
import { fmt } from '../lib.ts';
import { SECONDS, beatTimes } from './beats.ts';
import './body.css';

const WIDTH = 600;
const at = (seconds: number) => (seconds / SECONDS) * WIDTH;

export function Beats({ bpm, vary, kind }: { bpm: number; vary?: number; kind?: 'rmssd' | 'sdnn' }) {
  const times = beatTimes(bpm, vary, kind);
  // The rise and fall of one pulse as a watch sees it, narrower when they come fast.
  const w = Math.min(1, 60 / bpm);
  const pulse = (x: number) => `H${x - 6 * w} C${x},40 ${x + w},8 ${x + 7 * w},8 S${x + 12 * w},27 ${x + 18 * w},27 S${x + 26 * w},40 ${x + 40 * w},40`;
  const line = `M0,40 ${times.map((t) => pulse(at(t))).join(' ')} H${WIDTH}`;
  return (
    <figure className="beats">
      <div aria-hidden="true">
        {/* The whole line, and over it the same one written at the pace it would be. */}
        {['whole', 'now'].map((k) => (
          <svg key={k} className={k} viewBox={`0 0 ${WIDTH} 44`} preserveAspectRatio="none">
            <path d={line} />
          </svg>
        ))}
        {vary !== undefined &&
          times.slice(1).map((t, i) => (
            <small key={i} style={{ left: `${(at((t + times[i]) / 2) / WIDTH) * 100}%` }}>
              {fmt(t - times[i], 2)}
            </small>
          ))}
      </div>
      <figcaption className="small quiet">
        {vary === undefined
          ? `${fmt(bpm)} beats a minute, over ${SECONDS} seconds.`
          : `${fmt(vary)} ms means ${kind === 'sdnn' ? 'the gaps between beats differ from their average' : 'one gap between beats differs from the next'} by about that much. These are in seconds.`}{' '}
        An example, not a recording.
      </figcaption>
    </figure>
  );
}
