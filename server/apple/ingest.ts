// Incremental Apple Health pushes from the iOS companion app (ios/). The app aggregates
// HealthKit samples on the phone into the same per-day rows the export importer writes,
// and posts the days that changed. Unlike an import, a push never clears earlier data.

import { createHash, timingSafeEqual } from 'node:crypto';
import express, { type NextFunction, type Request, type Response } from 'express';
import {
  type DailyRow,
  type Db,
  type EventRow,
  HOURLY_FOLD,
  type HourlyRow,
  OWNER_ID,
  type Scope,
  type SleepStageRow,
  type WorkoutRow,
  bumpDataVersion,
  getUserSetting,
  replaceSleepStages,
  setUserSetting,
  upsertDaily,
  upsertEvents,
  upsertHourly,
  upsertWorkouts,
} from '../db.ts';
import type { CycleDay, NutritionDayIn } from '../../shared/types.ts';
import { parseCycleDay, replaceCycleDays } from '../cycle/index.ts';
import { NUTRIENTS, parseNutritionDay, replaceNutritionDays } from '../nutrition.ts';
import { SOURCE } from './import.ts';
// A cycle (noop.ts uses ingestAuth from here), safe because neither module uses the other while loading.
import { noopIngestRouter } from '../noop.ts';

/** Daily metrics the importer produces (server/apple/import.ts). Anything else is a client bug. */
export const APPLE_METRICS = new Set([
  'steps',
  'active_energy',
  'exercise_min',
  'distance_km',
  'hr_avg',
  'hr_min',
  'hr_max',
  'resting_hr',
  'hrv_sdnn',
  'hrv_rmssd_watch',
  'spo2',
  'resp_rate',
  'wrist_temp',
  'body_temp',
  'weight',
  'body_fat',
  'lean_mass',
  'vo2max',
  'sleep_hours',
  'sleep_in_bed',
  'sleep_deep',
  'sleep_rem',
  'sleep_light',
  'sleep_awake',
  'blood_pressure_systolic',
  'blood_pressure_diastolic',
  'glucose',
  'walking_speed',
  'walking_steadiness',
  'walking_asymmetry',
  'daylight_min',
  'flights',
  'stand_hours',
  'breathing_disturbances',
  'caffeine_mg',
  'water_ml',
  'resting_energy',
  'hr_recovery',
]);

/**
 * Sent back with every push, an empty one included, so a newer app can leave out metrics an older server
 * would reject (one unknown name fails the whole request).
 */
const METRICS = [...APPLE_METRICS].sort();

/** Hourly metrics the app may send for the Day view: sums per hour, and heart rate's average, low and high. */
export const HOURLY_METRICS = new Set(Object.keys(HOURLY_FOLD));

const MAX_ROWS = 100_000;
const DATE = /^\d{4}-\d{2}-\d{2}$/;
const ISO = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?(?:Z|[+-]\d{2}:\d{2})$/;
const EVENT_KINDS = new Set(['sleep', 'nap', 'mindful']);
const SLEEP_STAGES = new Set(['in_bed', 'awake', 'asleep', 'light', 'rem', 'deep']);
/** A night is a few dozen stretches; this is far beyond any real one. */
const MAX_STAGES_PER_NIGHT = 1000;
const MAX_STAGE_NIGHTS = 400;
const MAX_STRETCH_MS = 20 * 3_600_000;

export type IngestPayload = {
  daily: DailyRow[];
  /** Local wall-clock hours. Each (date, metric) sent is that day's complete set of hours and replaces it. */
  hourly: HourlyRow[];
  workouts: WorkoutRow[];
  events: EventRow[];
  /** Ids of workouts and mindful sessions the app sent earlier that were since deleted in Health. */
  deleted: { workouts: string[]; events: string[] };
  /**
   * Cycle tracking records by day (server/cycle/records.ts). Each day sent is that day's complete set from Health and
   * replaces it; a day with only its date clears it. Stored whether or not the person has tracking on.
   */
  cycle: CycleDay[];
  /**
   * The stages through each night (wake date), from the source the night's totals came from. Each night sent is that
   * night's complete timeline and replaces it; an empty list clears it.
   */
  sleepStages: { date: string; segments: SleepStageRow[] }[];
  /** Stretches left out because they were empty, too long, or overlapped the one before. */
  sleepStagesDropped: number;
  /**
   * Food apps' daily totals by app (server/nutrition.ts). Each day sent is that day's complete set from Health and
   * replaces it; a day with no apps clears it. Stored only while the person has nutrition on, and dropped otherwise.
   */
  nutrition: NutritionDayIn[];
};
export type IngestResult = { daily: number; hourly: number; workouts: number; events: number; deleted: number; cycle: number; sleepStages: number; nutrition: number };

export class IngestError extends Error {}

function fail(path: string, message: string): never {
  throw new IngestError(`${path}: ${message}`);
}

function record(v: unknown, path: string): Record<string, unknown> {
  if (typeof v !== 'object' || v === null || Array.isArray(v)) fail(path, 'expected an object');
  return v as Record<string, unknown>;
}

function list(body: Record<string, unknown>, key: string): unknown[] {
  const v = body[key];
  if (v === undefined) return [];
  if (!Array.isArray(v)) fail(key, 'expected an array');
  if (v.length > MAX_ROWS) fail(key, `at most ${MAX_ROWS} rows per request`);
  return v;
}

function text(v: unknown, path: string, max = 100): string {
  if (typeof v !== 'string' || v.length === 0 || v.length > max) fail(path, `expected a string of 1-${max} characters`);
  return v;
}

function date(v: unknown, path: string): string {
  const ms = typeof v === 'string' && DATE.test(v) ? Date.parse(v + 'T00:00:00Z') : NaN;
  // Date.parse rolls 2026-02-30 over to March; the round trip catches that.
  if (Number.isNaN(ms) || new Date(ms).toISOString().slice(0, 10) !== v) fail(path, 'expected a date as YYYY-MM-DD');
  return v as string;
}

function iso(v: unknown, path: string): string {
  if (typeof v !== 'string' || !ISO.test(v) || Number.isNaN(Date.parse(v))) fail(path, 'expected an ISO timestamp with offset, e.g. 2026-10-14T06:45:00-07:00');
  return v;
}

function num(v: unknown, path: string): number {
  if (typeof v !== 'number' || !Number.isFinite(v)) fail(path, 'expected a finite number');
  return v;
}

function optNum(v: unknown, path: string): number | null {
  return v === undefined || v === null ? null : num(v, path);
}

/** Validates a request body. Rows are re-tagged with source 'apple' whatever the client sent. */
export function parseIngest(body: unknown): IngestPayload {
  const b = record(body, 'body');
  const daily = list(b, 'daily').map((raw, i): DailyRow => {
    const p = `daily[${i}]`;
    const r = record(raw, p);
    const metric = text(r.metric, `${p}.metric`, 40);
    if (!APPLE_METRICS.has(metric)) fail(`${p}.metric`, `unknown metric "${metric}"`);
    return { date: date(r.date, `${p}.date`), metric, source: SOURCE, value: num(r.value, `${p}.value`) };
  });
  const hourly = list(b, 'hourly').map((raw, i): HourlyRow => {
    const p = `hourly[${i}]`;
    const r = record(raw, p);
    const metric = text(r.metric, `${p}.metric`, 40);
    if (!HOURLY_METRICS.has(metric)) fail(`${p}.metric`, `unknown hourly metric "${metric}"`);
    const hour = r.hour;
    if (typeof hour !== 'number' || !Number.isInteger(hour) || hour < 0 || hour > 23) fail(`${p}.hour`, 'expected a whole hour from 0 to 23');
    const value = num(r.value, `${p}.value`);
    if (value < 0) fail(`${p}.value`, 'must not be negative');
    return { date: date(r.date, `${p}.date`), hour, metric, source: SOURCE, value };
  });
  const workouts = list(b, 'workouts').map((raw, i): WorkoutRow => {
    const p = `workouts[${i}]`;
    const r = record(raw, p);
    const duration = num(r.duration_min, `${p}.duration_min`);
    if (duration < 0) fail(`${p}.duration_min`, 'must not be negative');
    // Sent by builds since workout effort (iOS 18 and later); older ones leave it out.
    const effort = optNum(r.effort, `${p}.effort`);
    if (effort !== null && (effort < 1 || effort > 10)) fail(`${p}.effort`, 'expected a score from 1 to 10');
    return {
      id: text(r.id, `${p}.id`),
      source: SOURCE,
      sport: text(r.sport, `${p}.sport`),
      start: iso(r.start, `${p}.start`),
      end: iso(r.end, `${p}.end`),
      date: date(r.date, `${p}.date`),
      duration_min: duration,
      energy_kcal: optNum(r.energy_kcal, `${p}.energy_kcal`),
      distance_m: optNum(r.distance_m, `${p}.distance_m`),
      avg_hr: optNum(r.avg_hr, `${p}.avg_hr`),
      max_hr: optNum(r.max_hr, `${p}.max_hr`),
      strain: optNum(r.strain, `${p}.strain`),
      effort,
    };
  });
  const events = list(b, 'events').map((raw, i): EventRow => {
    const p = `events[${i}]`;
    const r = record(raw, p);
    if (typeof r.kind !== 'string' || !EVENT_KINDS.has(r.kind)) fail(`${p}.kind`, 'expected sleep, nap or mindful');
    return {
      id: text(r.id, `${p}.id`),
      source: SOURCE,
      kind: r.kind as EventRow['kind'],
      title: text(r.title, `${p}.title`),
      start: iso(r.start, `${p}.start`),
      end: iso(r.end, `${p}.end`),
      date: date(r.date, `${p}.date`),
    };
  });
  const gone = b.deleted === undefined ? {} : record(b.deleted, 'deleted');
  const deletedIds = (key: 'workouts' | 'events') =>
    list(gone, key).map((raw, i) => {
      const id = text(raw, `deleted.${key}[${i}]`);
      // The app can only remove what it sent itself, never imported or WHOOP rows.
      if (!id.startsWith('hk-')) fail(`deleted.${key}[${i}]`, 'only ids starting with hk- can be deleted');
      return id;
    });
  const cycle = list(b, 'cycle').map((raw, i) => parseCycleDay(raw, `cycle[${i}]`, fail));
  const nutrition = list(b, 'nutrition').map((raw, i) => parseNutritionDay(raw, `nutrition[${i}]`, fail));
  const { nights: sleepStages, dropped: sleepStagesDropped } = parseSleepStages(list(b, 'sleepStages'));
  return { daily, hourly, workouts, events, deleted: { workouts: deletedIds('workouts'), events: deletedIds('events') }, cycle, sleepStages, sleepStagesDropped, nutrition };
}

/**
 * Nights of sleep stages. A wrong shape fails the request like any other field; a stretch that's merely bad (empty,
 * longer than any night, or overlapping the one before it) is left out, so one odd sample can't hold up the day's
 * other rows.
 */
function parseSleepStages(raw: unknown[]): { nights: IngestPayload['sleepStages']; dropped: number } {
  if (raw.length > MAX_STAGE_NIGHTS) fail('sleepStages', `at most ${MAX_STAGE_NIGHTS} nights per request`);
  let dropped = 0;
  const seen = new Set<string>();
  const nights = raw.map((rawNight, i) => {
    const p = `sleepStages[${i}]`;
    const n = record(rawNight, p);
    const d = date(n.date, `${p}.date`);
    if (seen.has(d)) fail(`${p}.date`, `${d} appears twice`);
    seen.add(d);
    if (!Array.isArray(n.segments)) fail(`${p}.segments`, 'expected an array');
    if (n.segments.length > MAX_STAGES_PER_NIGHT) fail(`${p}.segments`, `at most ${MAX_STAGES_PER_NIGHT} per night`);
    const segments = n.segments
      .map((rawSeg, j) => {
        const sp = `${p}.segments[${j}]`;
        const g = record(rawSeg, sp);
        if (typeof g.stage !== 'string' || !SLEEP_STAGES.has(g.stage)) fail(`${sp}.stage`, 'expected in_bed, awake, asleep, light, rem or deep');
        return { start: iso(g.start, `${sp}.start`), end: iso(g.end, `${sp}.end`), stage: g.stage };
      })
      .sort((a, b) => Date.parse(a.start) - Date.parse(b.start));
    const kept: SleepStageRow[] = [];
    for (const g of segments) {
      const span = Date.parse(g.end) - Date.parse(g.start);
      const prev = kept.at(-1);
      if (span <= 0 || span > MAX_STRETCH_MS || (prev && Date.parse(g.start) < Date.parse(prev.end))) dropped++;
      else kept.push(g);
    }
    return { date: d, segments: kept };
  });
  return { nights, dropped };
}

/** Upserts a validated push. Each daily row is a complete recomputed day, so it replaces the stored value. */
export async function ingestApple(scope: Scope, p: IngestPayload): Promise<IngestResult> {
  const { db, userId } = scope;
  // The app ids workouts and mindful sessions by HealthKit UUID ("hk-..."). The same record from an
  // earlier export.zip import has a hashed id instead, so match it by start instant and replace it.
  // Compare instants, not text: the export writes every date with one fixed UTC offset.
  const sameInstant = 'abs(extract(epoch from (start::timestamptz - $3::timestamptz))) < 1';

  let deleted = 0;
  // Food totals only for people who turned nutrition on; a phone that sends them anyway has them dropped here.
  const nutrition = p.nutrition.length && (await getUserSetting(db, userId, 'nutrition')) === 'on' ? p.nutrition : [];
  await db.tx(async (q) => {
    for (const id of p.deleted.workouts) {
      deleted += (await q.query('DELETE FROM workouts WHERE user_id = $1 AND source = $2 AND id = $3 RETURNING 1', [userId, SOURCE, id])).length;
    }
    for (const id of p.deleted.events) {
      deleted += (await q.query('DELETE FROM events WHERE user_id = $1 AND source = $2 AND id = $3 RETURNING 1', [userId, SOURCE, id])).length;
    }
    await upsertDaily(q, userId, p.daily);
    // Sleeping wrist temperature counts toward the morning a night ends; older builds dated it by the evening it began.
    // A day the phone sends without one has none, so a row left there by the old dating goes. Only when the push
    // carries wrist readings at all: a phone that can't read them (access never granted) sees none anywhere, and
    // mustn't clear what an export import stored.
    const withWrist = new Set(p.daily.filter((d) => d.metric === 'wrist_temp').map((d) => d.date));
    const noWrist = withWrist.size ? [...new Set(p.daily.map((d) => d.date))].filter((d) => !withWrist.has(d)) : [];
    if (noWrist.length) await q.query("DELETE FROM daily WHERE user_id = $1 AND source = $2 AND metric = 'wrist_temp' AND date = ANY($3)", [userId, SOURCE, noWrist]);
    // Each (date, metric) is the phone's complete set of hours for that day: clear it, then write, so an
    // hour that no longer has data (a deleted sample) doesn't linger.
    const days = [...new Set(p.hourly.map((h) => `${h.date}|${h.metric}`))].map((k) => k.split('|'));
    if (days.length) {
      await q.query(
        'DELETE FROM hourly WHERE user_id = $1 AND source = $2 AND (date, metric) IN (SELECT * FROM unnest($3::text[], $4::text[]))',
        [userId, SOURCE, days.map((d) => d[0]), days.map((d) => d[1])],
      );
    }
    await upsertHourly(q, userId, p.hourly);
    for (const w of p.workouts) {
      if (w.id.startsWith('hk-')) {
        await q.query(
          `DELETE FROM workouts WHERE user_id = $1 AND source = $2 AND id NOT LIKE 'hk-%' AND sport = $4 AND ${sameInstant}`,
          [userId, SOURCE, w.start, w.sport],
        );
      }
    }
    await upsertWorkouts(q, userId, p.workouts);
    for (const e of p.events) {
      // Like the importer, keep one Apple sleep event per night: if another source now wins the night, drop the old one.
      if (e.kind === 'sleep') {
        await q.query("DELETE FROM events WHERE user_id = $1 AND source = $2 AND kind = 'sleep' AND date = $3 AND id <> $4", [userId, SOURCE, e.date, e.id]);
      } else if (e.kind === 'mindful' && e.id.startsWith('hk-')) {
        await q.query(`DELETE FROM events WHERE user_id = $1 AND source = $2 AND kind = 'mindful' AND id NOT LIKE 'hk-%' AND ${sameInstant}`, [userId, SOURCE, e.start]);
      }
    }
    await upsertEvents(q, userId, p.events);
    await replaceCycleDays(q, userId, SOURCE, p.cycle);
    await replaceSleepStages(q, userId, SOURCE, p.sleepStages);
    await replaceNutritionDays(q, userId, SOURCE, nutrition);
  });
  // sleepStages counts nights, and is always there (0 for none): it tells the app this server stores them.
  const result = {
    daily: p.daily.length,
    hourly: p.hourly.length,
    workouts: p.workouts.length,
    events: p.events.length,
    deleted,
    cycle: p.cycle.length,
    sleepStages: p.sleepStages.length,
    nutrition: nutrition.length,
  };
  if (result.daily + result.hourly + result.workouts + result.events + deleted + result.cycle + result.sleepStages + result.nutrition > 0) {
    // The saved sync summary leaves out the cycle, stage and nutrition counts: it's shown in places those aren't.
    const { cycle: _cycle, sleepStages: _stages, nutrition: _nutrition, ...shown } = result;
    await setUserSetting(db, userId, 'apple_last_sync', JSON.stringify({ ...shown, syncedAt: new Date().toISOString() }));
    await bumpDataVersion(db, userId);
  }
  return result;
}

function tokenMatches(given: string, expected: string) {
  // Hash both sides so the comparison is constant-time regardless of length.
  const digest = (s: string) => createHash('sha256').update(s).digest();
  return timingSafeEqual(digest(given), digest(expected));
}

/**
 * Which account an ingest token belongs to. Each person creates their own token in Settings (only its
 * hash is stored); the server-wide HEALTHOS_INGEST_TOKEN, from before healthOS was multi-user, is the owner's.
 */
async function tokenUser(db: Db, given: string, ownerToken: string | undefined): Promise<string | null> {
  if (ownerToken && tokenMatches(given, ownerToken)) return OWNER_ID;
  const [row] = await db.query<{ id: string }>("SELECT id FROM users WHERE ingest_token_hash = $1 AND status = 'active'", [
    createHash('sha256').update(given).digest('hex'),
  ]);
  return row?.id ?? null;
}

/**
 * Middleware: the account a request's `Authorization: Bearer <token>` belongs to, as res.locals.ingestUser; else 401.
 * The token is a person's own from Settings, or the server-wide HEALTHOS_INGEST_TOKEN for the owner.
 */
export function ingestAuth(db: Db, ownerToken: string | undefined) {
  return async (req: Request, res: Response, next: NextFunction) => {
    try {
      const m = /^Bearer (.+)$/.exec(req.headers.authorization ?? '');
      const userId = m ? await tokenUser(db, m[1].trim(), ownerToken) : null;
      if (!userId) {
        return void res.status(401).set('WWW-Authenticate', 'Bearer').json({ error: 'Missing or wrong ingest token' });
      }
      res.locals.ingestUser = userId;
      next();
    } catch (err) {
      next(err);
    }
  };
}

/**
 * POST /apple/ingest. Always requires an ingest token (ingestAuth). Mounted on the server and, in LAN mode, on its
 * own listener (see lanIngestApp).
 */
export function ingestRouter(db: Db, ownerToken: string | undefined) {
  const router = express.Router();
  const auth = ingestAuth(db, ownerToken);

  // A first sync sends years of history in chunks; each chunk can be well over express.json's 100 kB default.
  router.post('/apple/ingest', auth, express.json({ limit: '25mb' }), async (req, res) => {
    let payload: IngestPayload;
    try {
      payload = parseIngest(req.body);
    } catch (err) {
      if (err instanceof IngestError) return void res.status(400).json({ error: err.message });
      throw err;
    }
    const userId = res.locals.ingestUser as string;
    const result = await ingestApple({ db, userId }, payload);
    // nutrients: what this server accepts in `nutrition`, so an app leaves it out against an older one.
    // nutritionOn: whether to read food from Health at all. Off, the app neither asks for access nor sends any.
    const nutritionOn = (await getUserSetting(db, userId, 'nutrition')) === 'on';
    res.json({ ok: true, ...result, metrics: METRICS, nutrients: NUTRIENTS, nutritionOn });
  });

  router.use((err: Error & { status?: number }, _req: Request, res: Response, _next: NextFunction) => {
    const status = err.status && err.status >= 400 && err.status < 500 ? err.status : 500;
    if (status === 500) console.error(err);
    res.status(status).json({ error: status === 413 ? 'Request too large' : err.message });
  });

  return router;
}

/** The LAN listener: only the ingest endpoint, nothing that reads health data. */
export function lanIngestApp(db: Db, token: string) {
  const app = express();
  app.disable('x-powered-by');
  app.use('/api', ingestRouter(db, token));
  app.use('/api', noopIngestRouter(db, token));
  app.use((_req, res) => void res.status(404).json({ error: 'Not found' }));
  return app;
}
