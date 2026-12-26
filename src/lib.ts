import { createContext, useCallback, useContext, useEffect, useState } from 'react';
import { cardShown } from '../shared/cards.ts';
import type { FoodEntry, Page, Settings, Units } from '../shared/types.ts';

// ---------- API ----------

const WRITE_HEADERS = { 'X-HealthOS': '1', 'Content-Type': 'application/json' };

async function parse<T>(res: Response): Promise<T> {
  if (res.status === 401) window.dispatchEvent(new Event('healthos:signin'));
  if (!res.ok) {
    const body = (await res.json().catch(() => null)) as { error?: string } | null;
    // A reply without our { error } (a proxy or platform error page) gets plain words, not "Bad Gateway".
    throw new Error(body?.error ?? 'Something went wrong. Try again in a moment.');
  }
  return (await res.json()) as T;
}

/** fetch, with a network failure ("Failed to fetch", "Load failed") put in plain words. */
const request = (path: string, init?: RequestInit) =>
  fetch(`/api${path}`, init).catch(() => {
    throw new Error("Couldn't reach healthOS. Check your connection and try again.");
  });

export const getJson = <T,>(path: string) => request(path).then((r) => parse<T>(r));

export const sendJson = <T,>(method: 'POST' | 'PUT' | 'PATCH' | 'DELETE', path: string, body?: unknown) =>
  request(path, { method, headers: WRITE_HEADERS, body: body === undefined ? undefined : JSON.stringify(body) }).then((r) => parse<T>(r));

export function uploadFile(file: File, onProgress: (sent: number, total: number) => void): Promise<void> {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    xhr.open('POST', '/api/apple/upload');
    xhr.setRequestHeader('X-HealthOS', '1');
    xhr.setRequestHeader('Content-Type', 'application/octet-stream');
    xhr.upload.onprogress = (e) => onProgress(e.loaded, e.total);
    xhr.onload = () => (xhr.status < 300 ? resolve() : reject(new Error(JSON.parse(xhr.responseText || '{}').error ?? 'Upload failed')));
    xhr.onerror = () => reject(new Error('Upload failed'));
    xhr.send(file);
  });
}

/** Sign out on this device: what was loaded for this person is forgotten, and the page starts again at sign-in. */
export async function signOut() {
  await sendJson('POST', '/auth/logout').catch(() => {});
  clearLoadedData();
  window.location.reload();
}

/** Tell every view to refetch (after an import, sync or settings change): those on screen now, the others when they're next opened. */
export function notifyDataChanged() {
  changes += 1;
  for (const c of cache.values()) c.at = 0;
  window.dispatchEvent(new Event('healthos:data'));
}

// ---------- loaded data and background freshness ----------
// Views keep what they've loaded, in memory and keyed by path, so switching pages shows it at once without
// a download. A light check of GET /api/version (every minute while the tab is visible, and when it comes
// back into view) tells every view to refetch only when this person's data actually changed.

type Cached = { data: unknown; version: string | null | undefined; at: number; day: string };
const cache = new Map<string, Cached>();
/** Counts the changes made here. An answer asked for before the last one may be out of date, so it isn't kept. */
let changes = 0;
/** The last /api/version seen; undefined until the first check (or on a server without it). */
let dataVersion: string | null | undefined;
/** Loaded data is reused for at most this long, even when nothing changed. */
const MAX_AGE_MS = 5 * 60_000;
/** Today by this browser's clock, as YYYY-MM-DD. */
export const localDay = () => new Date().toLocaleDateString('en-CA');

/** Forget everything loaded (signing out, or another person signing in on this tab). */
export function clearLoadedData() {
  changes += 1;
  cache.clear();
  dataVersion = undefined;
}

const fresh = (c: Cached) => c.version !== undefined && c.version === dataVersion && Date.now() - c.at < MAX_AGE_MS && c.day === localDay();

/**
 * Keeps the dashboard current in the background: checks the data version every minute while the tab is
 * visible and whenever it's shown again, and refetches every view when the version moves or the day rolls
 * over. Each check is one tiny request; nothing is re-downloaded unless something changed.
 */
export function useBackgroundRefresh() {
  useEffect(() => {
    let day = localDay();
    const check = async () => {
      if (document.visibilityState !== 'visible') return;
      if (localDay() !== day) {
        day = localDay();
        notifyDataChanged();
      }
      try {
        const res = await fetch('/api/version');
        if (res.status === 401) return void window.dispatchEvent(new Event('healthos:signin'));
        if (!res.ok) return; // An older server: views fetch when they open, as before.
        const { version } = (await res.json()) as { version: string | null };
        if (dataVersion === undefined) {
          // First check: what's on screen was loaded moments ago, so it counts as this version.
          dataVersion = version;
          for (const c of cache.values()) if (c.version === undefined) c.version = version;
        } else if (version !== dataVersion) {
          dataVersion = version;
          notifyDataChanged();
        }
      } catch {
        // Offline: try again at the next check.
      }
    };
    check();
    const timer = setInterval(check, 60_000);
    const onShow = () => void check();
    document.addEventListener('visibilitychange', onShow);
    window.addEventListener('focus', onShow);
    return () => {
      clearInterval(timer);
      document.removeEventListener('visibilitychange', onShow);
      window.removeEventListener('focus', onShow);
    };
  }, []);
}

/**
 * Fetches JSON and keeps the previous result on screen while a new one loads. Opening a view reuses what
 * was loaded for the same path if the data hasn't changed since; a data change or reload() refetches.
 * `current` is true once `data` is this path's as it is now (a fresh copy, or the answer to this path's latest
 * request), and false while it's an older copy kept on screen: for decisions that mustn't be made on stale data.
 */
export function useApi<T>(path: string | null) {
  const [data, setData] = useState<T | undefined>(() => (path ? (cache.get(path)?.data as T | undefined) : undefined));
  const [error, setError] = useState<Error>();
  const [loading, setLoading] = useState(false);
  const [version, setVersion] = useState(0);
  // The path whose data is current; null while a request for it is out.
  const [currentFor, setCurrentFor] = useState<string | null>(() => {
    const hit = path ? cache.get(path) : undefined;
    return hit && fresh(hit) ? path : null;
  });

  useEffect(() => {
    const bump = () => setVersion((v) => v + 1);
    window.addEventListener('healthos:data', bump);
    return () => window.removeEventListener('healthos:data', bump);
  }, []);

  // Another path: the last one's failure isn't its.
  useEffect(() => setError(undefined), [path]);

  useEffect(() => {
    if (!path) return;
    const hit = cache.get(path);
    if (hit) setData(hit.data as T);
    if (version === 0 && hit && fresh(hit)) {
      setError(undefined);
      setCurrentFor(path);
      // A request for the path before may have been cut off before it cleared this.
      setLoading(false);
      return;
    }
    let alive = true;
    const asked = changes;
    setLoading(true);
    setCurrentFor(null);
    getJson<T>(path)
      .then((d) => {
        if (asked === changes) cache.set(path, { data: d, version: dataVersion, at: Date.now(), day: localDay() });
        if (alive) {
          setData(d);
          setError(undefined);
          setCurrentFor(path);
        }
      })
      .catch((e: Error) => alive && setError(e))
      .finally(() => alive && setLoading(false));
    return () => {
      alive = false;
    };
  }, [path, version]);

  const reload = useCallback(() => setVersion((v) => v + 1), []);
  return { data, error, loading, reload, current: path !== null && currentFor === path };
}

// ---------- routing ----------

// 'settings' and 'activity' stay as addresses (bookmarks, the iPhone app's links): App.tsx opens Profile and Body for them.
const PAGES: Page[] = ['home', 'family', 'vitals', 'sleep', 'activity', 'body', 'nutrition', 'journal', 'labs', 'cycle', 'mcfly', 'integrations', 'profile', 'settings', 'welcome', 'admin'];

function readRoute() {
  const [p, q] = location.hash.replace(/^#\/?/, '').split('?');
  const page = (PAGES.includes(p as Page) ? p : 'home') as Page;
  return { page, params: new URLSearchParams(q ?? '') };
}

const address = () => location.hash || '#/';
let held: { ask: () => void; here: string; entry?: string } | null = null;
/**
 * While something here isn't saved, a new address (the browser's Back, a swipe, Search) calls `ask` and the page stays.
 * What this returns lets go. When what was held has closed, the page goes on to the address asked for meanwhile, if
 * there was one; when it's still open (its save failed), the page stays.
 */
export function holdPage(ask: () => void) {
  const mine = { ask, here: address(), entry: window.navigation?.currentEntry?.key };
  held = mine;
  return (closed: boolean) => {
    if (!closed) stayHere();
    if (held === mine) held = null;
    if (closed && address() !== mine.here) window.dispatchEvent(new Event('hashchange'));
  };
}
/** They chose to stay: back to this page's own entry in the history, so Back doesn't lead to the one they turned down. */
export function stayHere() {
  if (!held || address() === held.here) return;
  if (held.entry) window.navigation.traverseTo(held.entry).finished?.catch(() => {});
  else history.pushState(null, '', held.here);
}

export function useRoute() {
  const [route, setRoute] = useState(readRoute);
  useEffect(() => {
    const on = () => {
      if (!held) setRoute(readRoute());
      else if (address() !== held.here) held.ask();
    };
    window.addEventListener('hashchange', on);
    return () => window.removeEventListener('hashchange', on);
  }, []);
  return route;
}

export const href = (page: Page) => `#/${page === 'home' ? '' : page}`;

/** An invite or password-reset link (#/invite/<token>, #/reset/<token>). The token stays in the fragment,
 * so it never reaches a server log. */
function readAccountLink(): { kind: 'invite' | 'reset'; token: string } | null {
  const m = /^#\/(invite|reset)\/([A-Za-z0-9_-]{8,})$/.exec(location.hash);
  return m ? { kind: m[1] as 'invite' | 'reset', token: m[2] } : null;
}

export function useAccountLink() {
  const [link, setLink] = useState(readAccountLink);
  useEffect(() => {
    const on = () => setLink(readAccountLink());
    window.addEventListener('hashchange', on);
    return () => window.removeEventListener('hashchange', on);
  }, []);
  return link;
}

export async function copyText(text: string) {
  if (!navigator.clipboard) throw new Error('Copy is unavailable here. Select the text instead.');
  await navigator.clipboard.writeText(text);
}

// ---------- units & formatting ----------

/** An amount as typed: "1.5", "1,5", or "1,200" with a comma at its thousands. 0 for nothing, NaN when it isn't one. */
export function typedNumber(text: string) {
  const t = text.trim();
  return Number(/^[1-9]\d{0,2}(,\d{3})+(\.\d+)?$/.test(t) ? t.replaceAll(',', '') : t.replace(',', '.'));
}

export const UnitsContext = createContext<Units>('metric');
export const useUnits = () => useContext(UnitsContext);

/** The cards this person hid, and the optional ones they turned on (shared/cards.ts). */
export type CardLists = { hidden: string[]; shown: string[] };
/** The person's card lists (from Home, or in Profile under What shows); null until their settings have loaded. */
export const CardListsContext = createContext<CardLists | null>({ hidden: [], shown: [] });
/**
 * Whether a card shows: an optional one once turned on, any other unless hidden (cardShown). None until the settings
 * are known, so a hidden card never flashes up.
 */
export function useCardShown() {
  const lists = useContext(CardListsContext);
  return useCallback((id: string) => lists !== null && cardShown(id, lists.hidden, lists.shown), [lists]);
}
/** Both lists from the settings (shownCards is missing from older servers). */
export const cardListsOf = (s: Pick<Settings, 'hiddenCards' | 'shownCards'>): CardLists => ({ hidden: s.hiddenCards ?? [], shown: s.shownCards ?? [] });
/** The person's settings have loaded, so a card that isn't shown was hidden on purpose. */
export const useCardsKnown = () => useContext(CardListsContext) !== null;

export function fmt(value: number, digits = 0) {
  return value.toLocaleString(undefined, { minimumFractionDigits: digits, maximumFractionDigits: digits });
}

export function compact(value: number) {
  return Math.abs(value) >= 1000 ? `${fmt(value / 1000, value % 1000 === 0 ? 0 : 1)}K` : fmt(value);
}

export const temp = (c: number, u: Units) => (u === 'imperial' ? { value: (c * 9) / 5 + 32, unit: '°F' } : { value: c, unit: '°C' });
export const mass = (kg: number, u: Units) => (u === 'imperial' ? { value: kg / 0.45359237, unit: 'lb' } : { value: kg, unit: 'kg' });
export const distance = (m: number, u: Units) => (u === 'imperial' ? { value: m / 1609.344, unit: 'mi' } : { value: m / 1000, unit: 'km' });

const dateFormats = new Map<string, Intl.DateTimeFormat>();
/** The year, for a date that would be taken for a nearer one without it: "Dec 22" a year on reads as two days ago. */
const yearOf = (date: string) => (Number(date.slice(0, 4)) === new Date().getFullYear() || Math.abs(Date.parse(date) - Date.now()) < 180 * 86_400_000 ? undefined : 'numeric');
/** "Dec 23", unless told otherwise. */
export function fmtDate(date: string, opts: Intl.DateTimeFormatOptions = { month: 'short', day: 'numeric', year: yearOf(date) }) {
  const key = JSON.stringify(opts);
  let f = dateFormats.get(key);
  if (!f) dateFormats.set(key, (f = new Intl.DateTimeFormat(undefined, { timeZone: 'UTC', ...opts })));
  return f.format(new Date(`${date}T00:00:00Z`));
}

/** "Dec 23, 2026", for something that's kept. */
export const fullDate = (d: string) => fmtDate(d, { month: 'short', day: 'numeric', year: 'numeric' });
/** "Wed, Dec 23". */
export const longDate = (d: string) => fmtDate(d, { weekday: 'short', month: 'short', day: 'numeric', year: yearOf(d) });
/** A day in a table: with its year over a long range, else with its weekday, so a phone has room for the rest. */
export const tableDate = (d: string, long: boolean) => (long ? fullDate(d) : fmtDate(d, { weekday: 'short', month: 'short', day: 'numeric' }));

export function daysBetween(a: string, b: string) {
  return Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / 86_400_000);
}

export function relativeDay(date: string, today: string) {
  const d = daysBetween(date, today);
  if (d === 0) return 'Today';
  if (d === 1) return 'Yesterday';
  if (d > 1 && d < 7) return `${d} days ago`;
  return fmtDate(date);
}

export function shiftDate(date: string, days: number) {
  return new Date(Date.parse(`${date}T00:00:00Z`) + days * 86_400_000).toISOString().slice(0, 10);
}

const clockFormat = new Intl.DateTimeFormat(undefined, { hour: 'numeric', minute: '2-digit', timeZone: 'UTC' });
/** "17:57" the way the reader's own clock writes it: "5:57 PM" in the US. */
export function clockTime(time: string) {
  const at = Date.parse(`2000-01-01T${time}:00Z`);
  return Number.isNaN(at) ? time : clockFormat.format(at);
}
/** Wall-clock time as recorded (the ISO strings carry the wearer's own offset). */
export const clock = (iso: string) => clockTime(iso.slice(11, 16));

/** "1h 05m" or "45m": whole minutes first, so 59.6 reads 1h 00m, never 60m or 1h 60m. */
export function duration(minutes: number) {
  const t = Math.round(minutes);
  const h = Math.floor(t / 60);
  const m = t % 60;
  return h ? `${h}h ${String(m).padStart(2, '0')}m` : `${m}m`;
}

export function hoursMinutes(hours: number) {
  return duration(hours * 60);
}

/** Only water, so it's listed under Water. Never so for someone who hid the amounts: nothing says what it is. */
export const isWater = (e: FoodEntry) => e.values.water_ml !== undefined && Object.keys(e.values).length === 1;
