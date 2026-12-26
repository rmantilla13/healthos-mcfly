/** How long the example runs. */
export const SECONDS = 6;
/** Longer and shorter by turns, as breathing makes the gaps between beats. */
const SWAY = [0.2, 0.9, 0.1, -0.8, -0.3, 0.8, 0.4, -0.7, 0, 0.7];
const rms = (all: number[]) => Math.sqrt(all.reduce((a, v) => a + v * v, 0) / all.length);
const MEAN = SWAY.reduce((a, v) => a + v, 0) / SWAY.length;
/** How much those differ from the next one (as RMSSD measures) and from their average (as SDNN does). */
const STEP = rms(SWAY.slice(1).map((v, i) => v - SWAY[i]));
const SPREAD = rms(SWAY.map((v) => v - MEAN));

/** When each beat falls, in seconds. `vary`: the variability, in milliseconds, as `kind` of device measures it. */
export function beatTimes(bpm: number, vary = 0, kind: 'rmssd' | 'sdnn' = 'rmssd') {
  const by = vary / 1000 / (kind === 'sdnn' ? SPREAD : STEP);
  const times = [30 / bpm];
  for (let i = 0; times[i] < SECONDS; i++) times.push(times[i] + 60 / bpm + by * (SWAY[i % SWAY.length] - MEAN));
  return times.slice(0, -1);
}
