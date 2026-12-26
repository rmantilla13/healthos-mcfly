import { Component, type ReactNode, Suspense, lazy, useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import type { AuthMe, Page, Status, SyncResult } from '../shared/types.ts';
import { CommandPalette } from './components/Search.tsx';
import { MenuContext } from './components/shell/Menu.tsx';
import { Shell } from './components/shell/Shell.tsx';
import { PAGE_TITLE, isOverTime, mainNav } from './components/shell/nav.ts';
import { CardListsContext, UnitsContext, cardListsOf, clearLoadedData, href, notifyDataChanged, sendJson, useAccountLink, useApi, useBackgroundRefresh, useRoute } from './lib.ts';
import { AccountLinkPage, Login } from './pages/Login.tsx';
import { Empty, Loading, Notice, Panel, Problem, useAction } from './ui/ui.tsx';

// Each page is its own download, fetched when it's first opened.
const Admin = lazy(() => import('./pages/Admin.tsx').then((m) => ({ default: m.Admin })));
const Body = lazy(() => import('./pages/Body.tsx').then((m) => ({ default: m.Body })));
const Cycle = lazy(() => import('./pages/Cycle.tsx').then((m) => ({ default: m.Cycle })));
const Family = lazy(() => import('./pages/Family.tsx').then((m) => ({ default: m.Family })));
const Home = lazy(() => import('./pages/Home.tsx').then((m) => ({ default: m.Home })));
const Integrations = lazy(() => import('./pages/Integrations.tsx').then((m) => ({ default: m.Integrations })));
const Journal = lazy(() => import('./pages/Journal.tsx').then((m) => ({ default: m.Journal })));
const Labs = lazy(() => import('./pages/Labs.tsx').then((m) => ({ default: m.Labs })));
const McFly = lazy(() => import('./pages/McFly.tsx').then((m) => ({ default: m.McFly })));
const Nutrition = lazy(() => import('./pages/Nutrition.tsx').then((m) => ({ default: m.Nutrition })));
const Onboarding = lazy(() => import('./pages/Onboarding.tsx').then((m) => ({ default: m.Onboarding })));
const Profile = lazy(() => import('./pages/Profile.tsx').then((m) => ({ default: m.Profile })));
const Sleep = lazy(() => import('./pages/Sleep.tsx').then((m) => ({ default: m.Sleep })));
const Vitals = lazy(() => import('./pages/Vitals.tsx').then((m) => ({ default: m.Vitals })));

/**
 * Where a page goes. What's around it stays while the page's code arrives, and when it can't: there's no connection, or a
 * newer version is live and this one's files are gone. Trying again starts the app over, as a newer version needs.
 */
class PageArea extends Component<{ children: ReactNode }, { failed: boolean }> {
  state = { failed: false };
  static getDerivedStateFromError = () => ({ failed: true });
  render() {
    if (!this.state.failed) return <Suspense fallback={<Loading />}>{this.props.children}</Suspense>;
    return (
      <Notice
        tone="error"
        icon="alert"
        action={
          <button type="button" className="btn btn-small" onClick={() => location.reload()}>
            Try again
          </button>
        }
      >
        Couldn't load this page. Check your connection and try again.
      </Notice>
    );
  }
}

/** From an older server without the settings: nothing hidden, nothing optional on. One object, so the context stays stable. */
const NO_CHOICES = { hidden: [], shown: [] };

type AuthState = { state: 'checking' } | { state: 'signin' | 'misconfigured'; setup: boolean } | { state: 'open'; signedIn: boolean; arrived?: boolean };

/** The hosted app asks you to sign in first; locally (no sign-in configured) it opens straight away. */
export function App() {
  const [auth, setAuth] = useState<AuthState>({ state: 'checking' });
  const link = useAccountLink();

  const check = useCallback((arrived = false) => {
    fetch('/api/auth/me')
      .then((r) => r.json() as Promise<AuthMe>)
      .then((me) =>
        setAuth(
          me.mode === 'misconfigured'
            ? { state: 'misconfigured', setup: false }
            : me.authenticated
              ? { state: 'open', signedIn: me.mode === 'required', arrived }
              : { state: 'signin', setup: me.setup },
        ),
      )
      .catch(() => setAuth({ state: 'open', signedIn: false }));
  }, []);

  useEffect(() => {
    // On phones, close the keyboard once a form is sent (tapping elsewhere already does).
    const onSubmit = () => {
      const on = document.activeElement as HTMLElement | null;
      if (matchMedia('(pointer: coarse)').matches && on?.matches('input, textarea')) on.blur();
    };
    document.addEventListener('submit', onSubmit, true);
    return () => document.removeEventListener('submit', onSubmit, true);
  }, []);

  useEffect(() => {
    check();
    // Any API call that comes back 401 (e.g. the session expired) returns to the sign-in screen.
    const onSignin = () => {
      // Whoever signs in next on this tab mustn't see what was loaded for the last person.
      clearLoadedData();
      setAuth({ state: 'signin', setup: false });
    };
    window.addEventListener('healthos:signin', onSignin);
    return () => window.removeEventListener('healthos:signin', onSignin);
  }, [check]);

  // An invite or reset link opens its own page, signed in or not.
  if (link) {
    return (
      <AccountLinkPage
        key={link.token}
        kind={link.kind}
        token={link.token}
        onDone={() => {
          // Drop the used token from the address bar and history, then load the (now signed-in) dashboard.
          history.replaceState(null, '', location.pathname + location.search);
          window.location.reload();
        }}
      />
    );
  }
  if (auth.state === 'checking') return null;
  if (auth.state !== 'open') return <Login misconfigured={auth.state === 'misconfigured'} setup={auth.setup} onSignedIn={() => check(true)} />;
  return <Dashboard signedIn={auth.signedIn} arrived={auth.arrived} />;
}

function Dashboard({ signedIn, arrived }: { signedIn: boolean; arrived?: boolean }) {
  const { page: route, params } = useRoute();
  // Activity is a tab of Body now, and Settings is Profile; their old addresses still open them.
  const page: Page = route === 'activity' ? 'body' : route === 'settings' ? 'profile' : route;
  const { data: status, error: statusError, reload } = useApi<Status>('/status');
  const [date, setDate] = useState<string | null>(null);
  // Which shell menu is open (the account menu from one of its buttons, or More on a phone): one at a time.
  const [menu, setMenu] = useState<string | null>(null);
  // Only meaningful when sign-in is on; the server enforces it either way.
  const isAdmin = signedIn && status?.user.role === 'admin';
  // The board needs accounts: without sign-in there's only you.
  const family = signedIn && Boolean(status?.settings.familySharing);
  useAutoSync(status, reload);
  useBackgroundRefresh();

  // The hosted server runs in UTC; tell it this browser's time zone so "today" is your today.
  useEffect(() => {
    if (!status) return;
    const tz = Intl.DateTimeFormat().resolvedOptions().timeZone;
    if (tz && status.settings.timeZone !== tz) {
      sendJson('PUT', '/settings', { timeZone: tz }).then(() => {
        reload();
        notifyDataChanged();
      });
    }
  }, [status, reload]);

  // A menu left open doesn't follow you to the next page.
  useEffect(() => setMenu(null), [page]);

  // A new page opens at its top, not at the last page's scroll position, with the focus on its title, so a screen reader
  // says where it is. Not on the first load (the browser's own restore) unless they just signed in here (`arrived`), and
  // not for a change within a page (?tab= and the other queries). Instant, never smooth, for reduced motion. A layout
  // effect runs before the page's own effects, so one that focuses a field (Nutrition's composer) still wins. The window's
  // title is only ever the page's name: it's kept in the browser's history.
  const shownPage = useRef(arrived ? null : page);
  const ready = Boolean(status || statusError);
  useLayoutEffect(() => {
    document.title = page === 'home' ? 'healthOS' : `${PAGE_TITLE[page]} | healthOS`;
    if (!ready || shownPage.current === page) return;
    shownPage.current = page;
    window.scrollTo({ top: 0, left: 0, behavior: 'instant' });
    document.querySelector('h1')?.focus({ preventScroll: true });
  }, [page, ready]);

  const settings = status?.settings;
  // Until the settings load, no card shows (so a hidden one never flashes up); if they can't load, all do.
  const cards = useMemo(() => (settings ? cardListsOf(settings) : statusError ? NO_CHOICES : null), [settings, statusError]);
  const menus = useMemo(() => ({ open: menu, setOpen: setMenu }), [menu]);
  const nav = mainNav({ family, cycle: Boolean(settings?.cycleTracking) });

  // Nothing until the status is known: a new account goes straight to onboarding, without the dashboard flashing first.
  if (!ready) return null;
  // A new account sees onboarding, full screen, until it's done; #/welcome runs it again for anyone.
  const onboarding = status && (settings?.onboarding != null ? 'new' : page === 'welcome' ? 'edit' : null);

  return (
    <UnitsContext.Provider value={settings?.units ?? 'metric'}>
      <CardListsContext.Provider value={cards}>
        <MenuContext.Provider value={menus}>
          {status && onboarding ? (
            <main>
              <PageArea>
                <Onboarding status={status} reload={reload} signedIn={signedIn} mode={onboarding} arrived={arrived} />
              </PageArea>
            </main>
          ) : (
            <>
              <CommandPalette />
              <Shell page={page} nav={nav} account={{ status, signedIn, isAdmin }} dated={page === 'home' || (page === 'sleep' && !isOverTime(params))} date={date} setDate={setDate}>
                {page === 'home' && status && noSources(status) && (
                  <Notice
                    icon="link"
                    action={
                      <a className="btn btn-primary" href={href('integrations')}>
                        Connect a device
                      </a>
                    }
                  >
                    Your pages fill in once healthOS has readings: from WHOOP, the healthOS iPhone app, or a NOOP or Fitbit export.
                  </Notice>
                )}
                {page === 'home' && status && family && !status.settings.familyNoticeSeen && <FamilyNotice refresh={reload} />}
                <PageArea key={page}>
                  {!status && !['home', 'vitals', 'sleep'].includes(page) && <Loading error={statusError} what="your settings" />}
                  {page === 'home' && <Home date={date} setDate={setDate} status={status} />}
                  {page === 'family' && (family ? <Family isAdmin={isAdmin} refreshStatus={reload} params={params} /> : status && <FamilyOff signedIn={signedIn} />)}
                  {page === 'vitals' && <Vitals params={params} />}
                  {page === 'sleep' && <Sleep params={params} date={date} setDate={setDate} />}
                  {page === 'body' && status && <Body params={route === 'activity' ? new URLSearchParams('tab=activity') : params} status={status} />}
                  {page === 'nutrition' && status && <Nutrition status={status} params={params} refresh={reload} />}
                  {page === 'journal' && status && <Journal status={status} />}
                  {page === 'labs' && status && <Labs status={status} params={params} />}
                  {page === 'cycle' && status && <Cycle status={status} />}
                  {page === 'mcfly' && status && <McFly key={status.user.id} me={status.user} />}
                  {page === 'integrations' && status && <Integrations status={status} params={params} refresh={reload} signedIn={signedIn} />}
                  {page === 'profile' && status && <Profile status={status} refresh={reload} signedIn={signedIn} params={params} />}
                  {page === 'admin' && status && (isAdmin ? <Admin me={status.user} /> : <NotAllowed />)}
                </PageArea>
              </Shell>
            </>
          )}
        </MenuContext.Provider>
      </CardListsContext.Provider>
    </UnitsContext.Provider>
  );
}

/** How old WHOOP data may get before opening the dashboard syncs it. */
const STALE_MS = 30 * 60_000;

/**
 * Keeps WHOOP fresh without a button press: opening the dashboard syncs it when the last sync is over
 * half an hour old, and while any sync runs (from here, Integrations or the iPhone app) the status is
 * re-read until it finishes, then every view refetches. Apple Health arrives on its own from the iPhone.
 */
function useAutoSync(status: Status | undefined, reload: () => void) {
  const tried = useRef(false);
  const wasSyncing = useRef(false);
  useEffect(() => {
    if (!status || tried.current) return;
    tried.current = true;
    const w = status.whoop;
    const last = w.lastSync ? Date.parse(w.lastSync) : 0;
    if (w.connected && !w.syncing && Date.now() - last > STALE_MS) {
      sendJson<SyncResult>('POST', '/sync')
        .then(reload)
        .catch(() => {});
    }
  }, [status, reload]);
  const syncing = Boolean(status?.whoop.syncing);
  useEffect(() => {
    if (wasSyncing.current && !syncing) notifyDataChanged();
    wasSyncing.current = syncing;
    if (!syncing) return;
    const t = setInterval(reload, 3000);
    return () => clearInterval(t);
  }, [syncing, reload]);
}

/** Once, for everyone: sharing is on by default, so say so where people will see it. */
function FamilyNotice({ refresh }: { refresh: () => void }) {
  const save = useAction();
  return (
    <Notice
      icon="family"
      action={
        <button type="button" className="btn" disabled={save.busy} onClick={() => save.run(() => sendJson('PUT', '/settings', { familyNoticeSeen: true })).then(refresh)}>
          Got it
        </button>
      }
    >
      Your family can see your daily status and your last 30 days on the <a href={href('family')}>Family</a> page. You can turn that off in <a href="#/profile?tab=sharing">Profile</a>.
      <Problem>{save.error}</Problem>
    </Notice>
  );
}

const FamilyOff = ({ signedIn }: { signedIn: boolean }) => (
  <Panel>
    {signedIn ? (
      <Empty title="Family is off" action={<a className="btn" href="#/profile?tab=sharing">Open Profile</a>}>
        You don't see anyone, and nobody sees you. Turn on Share with family in Profile to change that.
      </Empty>
    ) : (
      <Empty title="Family needs sign-in">Each person has their own account, so this page works once sign-in is set up.</Empty>
    )}
  </Panel>
);

const noSources = (s: Status) => !s.demo && !s.apple.lastImport && !s.apple.lastSync && !s.whoop.connected && !s.noop?.lastImport && !s.noop?.lastSync && !s.fitbit?.lastImport;

const NotAllowed = () => (
  <Panel>
    <Empty title="Admins only">This page is for the people who run this healthOS.</Empty>
  </Panel>
);
