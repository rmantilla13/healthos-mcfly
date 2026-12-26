// The heartbeat example on Body: its beats must be what its caption says they are.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { beatTimes } from '../src/body/beats.ts';

const gapsOf = (times: number[]) => times.slice(1).map((t, i) => t - times[i]);
const rms = (all: number[]) => Math.sqrt(all.reduce((a, v) => a + v * v, 0) / all.length);
const mean = (all: number[]) => all.reduce((a, v) => a + v, 0) / all.length;
const people = [[51, 72], [60, 20], [90, 45], [45, 150], [110, 15]];

test('without variability, beats fall evenly at the pace given', () => {
  assert.equal(beatTimes(60).length, 6);
  for (const gap of gapsOf(beatTimes(50))) assert.ok(Math.abs(gap - 1.2) < 1e-9);
});

test('RMSSD: one gap differs from the next by about the number given', () => {
  for (const [bpm, vary] of people) {
    const gaps = gapsOf(beatTimes(bpm, vary));
    const drawn = 1000 * rms(gaps.slice(1).map((g, i) => g - gaps[i]));
    assert.ok(Math.abs(drawn - vary) < vary * 0.2, `${bpm} bpm, ${vary} ms: drew ${drawn.toFixed(1)}`);
  }
});

test('SDNN: the gaps differ from their average by about the number given', () => {
  for (const [bpm, vary] of people) {
    const gaps = gapsOf(beatTimes(bpm, vary, 'sdnn'));
    const drawn = 1000 * rms(gaps.map((g) => g - mean(gaps)));
    assert.ok(Math.abs(drawn - vary) < vary * 0.25, `${bpm} bpm, ${vary} ms: drew ${drawn.toFixed(1)}`);
  }
});
