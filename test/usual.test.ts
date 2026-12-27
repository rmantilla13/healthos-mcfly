// Your usual: the range each day is judged against (GET /api/trends?usual=1), and the one set of words for it.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { addDays, todayLocal } from '../server/dates.ts';
import { OWNER_ID, setUserSetting, upsertDaily } from '../server/db.ts';
import { trends } from '../server/query.ts';
import { openStore } from '../server/store.ts';
import { type Against, against, daySentence, usualText } from '../shared/usual.ts';

test('each day carries the range of the 30 days before it', async (t) => {
  const db = await openStore();
  t.after(() => db.close());
  await setUserSetting(db, OWNER_ID, 'timezone', 'UTC');
  await setUserSetting(db, OWNER_ID, 'demo', 'off');
  const today = todayLocal('UTC');
  // 40 quiet nights at 13.9 and 14.1, then a fast one.
  const nights = Array.from({ length: 41 }, (_, i) => ({ date: addDays(today, i - 40), metric: 'resp_rate', source: 'apple', value: i === 40 ? 14.8 : i % 2 ? 13.9 : 14.1 }));
  await upsertDaily(db, OWNER_ID, nights);
  const scope = { db, userId: OWNER_ID };

  const plain = await trends(scope, false, ['resp_rate'], 41);
  assert.deepEqual(Object.keys(plain.resp_rate[40]), ['date', 'value'], 'the range comes only when asked for');

  const { resp_rate: all } = await trends(scope, false, ['resp_rate'], 41, undefined, true);
  assert.equal(all[6].low, undefined, 'six days before it: none yet');
  assert.ok(all[7].low !== undefined && all[7].high !== undefined, 'seven days before it');
  assert.ok(Math.abs(all[40].low! - 13.25) < 0.01 && Math.abs(all[40].high! - 14.75) < 0.01, 'at least one and a half times half a breath either side');

  // A short window still has the month before it to go by.
  const { resp_rate: week } = await trends(scope, false, ['resp_rate'], 7, undefined, true);
  assert.equal(week.length, 7);
  assert.deepEqual(week, all.slice(-7));

  assert.equal(against(week[6]), 'above');
});

test('a usual never goes past what can be measured', async (t) => {
  const db = await openStore();
  t.after(() => db.close());
  await setUserSetting(db, OWNER_ID, 'timezone', 'UTC');
  await setUserSetting(db, OWNER_ID, 'demo', 'off');
  const today = todayLocal('UTC');
  // Days that swing from nothing to a lot, and recovery at the top of its scale; blood oxygen sits low every night.
  const days = Array.from({ length: 31 }, (_, i) => [
    { date: addDays(today, i - 30), metric: 'steps', source: 'apple', value: i % 2 ? 0 : 20_000 },
    { date: addDays(today, i - 30), metric: 'recovery', source: 'whoop', value: i % 2 ? 99 : 100 },
    { date: addDays(today, i - 30), metric: 'spo2', source: 'apple', value: i % 2 ? 91 : 92 },
  ]).flat();
  await upsertDaily(db, OWNER_ID, days);
  const { steps, recovery, spo2 } = await trends({ db, userId: OWNER_ID }, false, ['steps', 'recovery', 'spo2'], 1, undefined, true);
  assert.equal(steps[0].low, 0);
  assert.ok(steps[0].high! > 20_000);
  assert.equal(recovery[0].high, 100);
  assert.ok(recovery[0].low! < 99);
  // Blood oxygen's range is everyone's normal one, not its own usual, so a low that's usual is still low.
  assert.deepEqual(spo2[0], { date: today, value: 92, low: 95, high: 100, normal: true });
  assert.equal(against(spo2[0]), 'low');
});

test('where a reading sits: in the band, past it, or past twice it', () => {
  const at = (value: number) => against({ date: '2026-12-24', value, low: 50, high: 54 });
  assert.equal(at(50), 'within');
  assert.equal(at(54), 'within');
  assert.equal(at(54.1), 'above');
  assert.equal(at(56.1), 'well_above');
  assert.equal(at(49), 'below');
  assert.equal(at(47.9), 'well_below');
  assert.equal(against({ date: '2026-12-24', value: 52 }), null, 'no range yet');

  // 51.2 against 51.3 to 55.3 is written "51" against "51 to 55": inside, as anyone reading it would say.
  const whole = (v: number) => v.toFixed(0);
  assert.equal(against({ date: '2026-12-24', value: 51.2, low: 51.3, high: 55.3 }, whole), 'within');
  assert.equal(against({ date: '2026-12-24', value: 50.4, low: 51.3, high: 55.3 }, whole), 'below');
  assert.equal(usualText({ date: '2026-12-24', value: 51.2, low: 51.3, high: 55.3 }, whole), '51 to 55');
});

test('the day in a sentence', () => {
  const day = (...signals: [string, Against | null][]) => daySentence(signals.map(([name, at]) => ({ name, at, value: '51 bpm', usual: at ? '52 to 55' : '' })));
  const rhr = 'resting heart rate';
  assert.equal(day(), 'No readings for this day.');
  assert.equal(day([rhr, null], ['sleep', null]), 'No usual yet. It takes seven readings within 30 days.');
  assert.equal(day([rhr, 'within']), 'Your resting heart rate is within your usual.');
  assert.equal(day([rhr, 'within'], ['sleep', 'within']), 'Everything here is within your usual.');
  // Readings too new to have a usual are never called as usual, or left out of the count.
  assert.equal(day(['sleep', 'within'], [rhr, null], ['recovery', null]), 'Your sleep is within your usual. The rest have no usual yet.');
  assert.equal(day([rhr, 'within'], ['sleep', 'within'], ['recovery', null]), 'Your resting heart rate and sleep are within your usual. The rest have no usual yet.');
  assert.equal(day([rhr, 'within'], ['sleep', 'within'], ['steps', 'within'], ['strain', 'within'], ['recovery', null]), '4 of your 5 readings are within your usual. The rest have no usual yet.');
  assert.equal(day([rhr, 'below'], ['sleep', 'within'], ['recovery', null]), 'Your resting heart rate is 51 bpm, below your usual 52 to 55. Some of the others have no usual yet.');
  assert.equal(day([rhr, 'below'], ['recovery', null]), 'Your resting heart rate is 51 bpm, below your usual 52 to 55. The rest have no usual yet.');
  assert.equal(day([rhr, 'above'], ['sleep', 'above'], ['recovery', 'above'], ['steps', 'above'], ['strain', null]), '4 of your 5 readings are above your usual.');
  assert.equal(day([rhr, 'below'], ['sleep', 'within']), 'Your resting heart rate is 51 bpm, below your usual 52 to 55. Everything else here is as usual.');
  assert.equal(day([rhr, 'well_below']), 'Your resting heart rate is 51 bpm, well below your usual 52 to 55.');
  assert.equal(day([rhr, 'above'], ['sleep', 'well_above']), 'Your resting heart rate and sleep are above your usual.');
  assert.equal(day([rhr, 'above'], ['sleep', 'below'], ['recovery', 'within']), 'Your resting heart rate is above your usual and your sleep is below it. Everything else here is as usual.');
  assert.equal(day([rhr, 'above'], ['sleep', 'below'], ['recovery', 'below']), 'Your resting heart rate, sleep and recovery are outside your usual.');
  assert.equal(day([rhr, 'above'], ['sleep', 'above'], ['recovery', 'well_above'], ['steps', 'above'], ['strain', 'within']), '4 of your 5 readings are above your usual.');
  assert.equal(day([rhr, 'above'], ['sleep', 'below'], ['recovery', 'below'], ['steps', 'above']), 'All 4 of your readings are outside your usual.');
  const before = { name: rhr, at: 'below' as const, value: '51 bpm', usual: '52 to 55' };
  assert.equal(daySentence([before, { ...before, name: 'sleep', at: 'within' }], true), 'Your resting heart rate was 51 bpm, below your usual 52 to 55. Everything else here was as usual.');
  // Older readings are on the page too, so it says which ones it means.
  const calm = { ...before, at: 'within' as const };
  assert.equal(daySentence([calm, { ...calm, name: 'sleep' }], false, true), 'Everything here from today is within your usual.');
  assert.equal(daySentence([before, { ...calm, name: 'sleep' }], true, true), 'Your resting heart rate was 51 bpm, below your usual 52 to 55. Everything else here from that day was as usual.');
  // Blood oxygen goes by everyone's normal range: below it is said first, by itself; within it is as usual.
  const spo2 = { name: 'blood oxygen', at: 'slightly_low' as Against, value: '93%', usual: '95 to 100' };
  const fine = { ...spo2, at: 'normal' as const, value: '97%' };
  assert.equal(daySentence([spo2]), 'Your blood oxygen is 93%, slightly low; normal is 95 to 100.');
  assert.equal(daySentence([calm, spo2, { ...calm, name: 'sleep' }]), 'Your blood oxygen is 93%, slightly low; normal is 95 to 100. Everything else here is within your usual.');
  assert.equal(daySentence([before, { ...spo2, at: 'low', value: '91%' }], true), 'Your blood oxygen was 91%, low; normal is 95 to 100. Your resting heart rate was 51 bpm, below your usual 52 to 55.');
  assert.equal(daySentence([calm, fine]), 'Everything here is within your usual.');
  // Normal from the first night, when nothing has a usual yet.
  assert.equal(daySentence([{ ...calm, at: null }, fine]), 'No usual yet. It takes seven readings within 30 days.');
  assert.equal(daySentence([fine]), 'Your blood oxygen is 97%, which is normal.');
});
