// Admin panel: accounts, invite codes and platform settings, each on its own tab. It shows how much data each account
// has and whether its syncs are healthy, never the health values themselves (the server doesn't send them).
import { type ReactNode, useState } from 'react';
import type { AdminInvite, AdminOverview, AdminUser, PlatformSettings, Role, SessionUser } from '../../shared/types.ts';
import { CardChoices, hiddenHere, useCardEditor } from '../components/CardChoices.tsx';
import { Icon } from '../components/Icon.tsx';
import { compact, copyText, fmt, fmtDate, href, notifyDataChanged, sendJson, useApi, useRoute } from '../lib.ts';
import { Confirm, Field, Loading, Notice, PageTools, Panel, Problem, Row, Segmented, Sheet, Tabs, useAction } from '../ui/ui.tsx';

const TABS = [
  { id: 'people', label: 'People' },
  { id: 'invites', label: 'Invites' },
  { id: 'settings', label: 'Settings' },
];
const hrefOf = (tab: string) => (tab === 'people' ? href('admin') : `${href('admin')}?tab=${tab}`);

/** An email is one long word: it wraps rather than run past its row. */
const ANY_EMAIL = { overflowWrap: 'anywhere' } as const;

const count = (n: number, what: string) => `${fmt(n)} ${what}${n === 1 ? '' : 's'}`;
const digits = (text: string) => text.replace(/\D/g, '');

// Local dates: these are moments (sign-ins, link times), not the wearer's recorded days. A date never breaks across lines.
const shortDate = (ms: number, year = false) =>
  new Date(ms).toLocaleDateString(undefined, { month: 'short', day: 'numeric', ...(year && { year: 'numeric' }) }).replaceAll(' ', '\u00a0');

/** As it reads after a verb: "2 h ago", or "on Mar 3, 2026". */
function ago(when: number | string) {
  const ms = typeof when === 'number' ? when : Date.parse(when);
  const mins = Math.round((Date.now() - ms) / 60_000);
  if (mins < 1) return 'just now';
  if (mins < 60) return `${mins} min ago`;
  if (mins < 48 * 60) return `${Math.round(mins / 60)} h ago`;
  return `on ${shortDate(ms, true)}`;
}

type Props = { data: AdminOverview; reload: () => void };

export function Admin({ me }: { me: SessionUser }) {
  const { params } = useRoute();
  const { data, error, reload } = useApi<AdminOverview>('/admin/overview');
  const tab = TABS.find((t) => t.id === params.get('tab'))?.id ?? 'people';
  return (
    <>
      <PageTools tabs={<Tabs label="Admin" tabs={TABS} current={tab} hrefOf={hrefOf} />} />
      {!data ? (
        <Loading error={error} what="the accounts" />
      ) : (
        <>
          <Problem>{error && `This may be out of date. ${error.message}`}</Problem>
          {tab === 'people' && <People data={data} reload={reload} me={me} />}
          {tab === 'invites' && <Invites data={data} reload={reload} />}
          {tab === 'settings' && <Settings data={data} reload={reload} />}
        </>
      )}
    </>
  );
}

// ---------- people ----------

function People({ data, reload, me }: Props & { me: SessionUser }) {
  const [open, setOpen] = useState<string | null>(null);
  const person = data.users.find((u) => u.id === open);
  return (
    <Panel title={data.users.length === 1 ? '1 person' : `${data.users.length} people`} note="How much data each has and whether it’s syncing, never the values.">
      <div className="rows" style={ANY_EMAIL}>
        {data.users.map((u) => (
          <Row
            key={u.id}
            icon="user"
            title={
              <>
                {u.name || 'No name yet'} {u.id === me.id && <span className="chip">You</span>} {u.role === 'admin' && <span className="chip">Admin</span>}{' '}
                {u.status === 'disabled' && <span className="chip">Disabled</span>}{' '}
                {u.whoop.lastError && (
                  <span className="chip" data-tone="error">
                    WHOOP sync failed
                  </span>
                )}
              </>
            }
            note={`${u.email}, ${u.lastLoginAt === null ? 'never signed in' : `signed in ${ago(u.lastLoginAt)}`}`}
            onClick={() => setOpen(u.id)}
          />
        ))}
      </div>
      {person && <Person key={person.id} u={person} self={person.id === me.id} reload={reload} onClose={() => setOpen(null)} />}
    </Panel>
  );
}

type PersonProps = { u: AdminUser; self: boolean; reload: () => void; onClose: () => void };

/** Everything about one account, with what can be changed beside it. The server refuses to leave no active admin. */
function Person({ u, self, reload, onClose }: PersonProps) {
  const { busy, error, run } = useAction();
  const [asking, setAsking] = useState<'disable' | 'delete' | 'cards' | null>(null);
  const [typed, setTyped] = useState('');
  const [created, setCreated] = useState<New | null>(null);
  const name = u.name || u.email;
  const admin = u.role === 'admin';
  const active = u.status === 'active';
  const path = `/admin/users/${u.id}`;
  const change = (body: { role: Role } | { status: AdminUser['status'] }) => sendJson('PATCH', path, body).finally(reload);
  const hidden = hiddenHere(u.hiddenCards);
  const done = () => setAsking(null);

  const reset = () =>
    run(async () => {
      const r = await sendJson<{ url: string; expiresInDays: number }>('POST', `${path}/reset`);
      setCreated({
        title: 'Password reset link',
        url: r.url,
        note: `Send it to them privately. It works once, for ${count(r.expiresInDays, 'day')}, and signs them out everywhere else.`,
      });
      reload();
    });

  return (
    <Sheet
      title={name}
      onClose={onClose}
      footer={
        !self && (
          <button type="button" className="btn btn-danger" onClick={() => setAsking('delete')}>
            Delete account
          </button>
        )
      }
    >
      {u.name && (
        <p className="quiet" style={ANY_EMAIL}>
          {u.email}
        </p>
      )}
      <div className="rows">
        <Row title={admin ? 'Admin' : 'Member'} note={admin ? 'Can manage people, invites and settings' : 'Can’t open this page'}>
          {!self && (
            <button type="button" className="btn btn-small" disabled={busy} onClick={() => run(() => change({ role: admin ? 'user' : 'admin' }))}>
              {admin ? 'Make member' : 'Make admin'}
            </button>
          )}
        </Row>
        <Row title={active ? 'Active' : 'Disabled'} note={u.lastLoginAt === null ? 'Never signed in' : `Signed in ${ago(u.lastLoginAt)}`}>
          {!self && (
            <button type="button" className="btn btn-small" disabled={busy} onClick={() => (active ? setAsking('disable') : run(() => change({ status: 'active' })))}>
              {active ? 'Disable' : 'Enable'}
            </button>
          )}
        </Row>
        <Row title="Password" note={self ? undefined : active ? 'They choose a new one with a link you send' : 'Enable the account to reset it'}>
          {self ? (
            <a className="btn btn-small" href={`${href('profile')}?tab=data`}>
              Change it in your profile
            </a>
          ) : (
            <button type="button" className="btn btn-small" disabled={busy || !active} onClick={reset}>
              Create reset link
            </button>
          )}
        </Row>
      </div>
      <Problem>{error}</Problem>
      {created && <Created {...created} onDone={() => setCreated(null)} />}

      <div className="rows">
        <Row
          title="Data"
          note={u.data.first && u.data.last && `${fmtDate(u.data.first, { month: 'short', year: 'numeric' })} to ${fmtDate(u.data.last, { month: 'short', day: 'numeric', year: 'numeric' })}`}
          value={u.data.days ? count(u.data.days, 'day') : 'None yet'}
        />
        <Row
          title="Apple Health"
          note={u.apple.iphoneToken ? 'App token set' : 'No app token'}
          value={u.apple.lastSync ? `iPhone synced ${ago(u.apple.lastSync)}` : u.apple.lastImport ? `Imported ${ago(u.apple.lastImport)}` : 'Off'}
        />
        <Row
          title="WHOOP"
          note={u.whoop.lastError ? <span className="is-error">Last sync failed. {u.whoop.lastError}</span> : u.whoop.connected && (u.whoop.historyComplete ? 'All history loaded' : 'History still loading')}
          value={!u.whoop.connected ? 'Off' : u.whoop.lastSync ? `Synced ${ago(u.whoop.lastSync)}` : 'Connected'}
        />
        <Row
          title="Ask McFly"
          note={[
            'Last 30 days',
            u.mcfly.tokens30d > 0 && `${compact(u.mcfly.tokens30d)} tokens`,
            u.mcfly.voiceNotes30d && `${count(u.mcfly.voiceNotes30d, 'voice note')} on the server’s key`,
          ]
            .filter(Boolean)
            .join(', ')}
          value={u.mcfly.questions30d ? count(u.mcfly.questions30d, 'question') : 'None'}
        />
        <Row title={`What ${self ? 'your' : 'their'} pages show`} value={hidden ? `${hidden} hidden` : 'Nothing hidden'} onClick={() => setAsking('cards')} />
      </div>

      {asking === 'cards' && <Cards u={u} self={self} reload={reload} onClose={done} />}
      {asking === 'disable' && (
        <Confirm title={`Disable ${name}?`} action="Disable" run={() => change({ status: 'disabled' })} onClose={done}>
          They’re signed out now and can’t sign in until you enable them. Their data stays.
        </Confirm>
      )}
      {asking === 'delete' && (
        <Confirm
          title={`Delete ${name}?`}
          action="Delete account"
          run={async () => {
            if (typed.trim().toLowerCase() !== u.email.toLowerCase()) throw new Error('That isn’t their email, so nothing was deleted.');
            await sendJson('DELETE', path);
            reload();
            onClose();
          }}
          onClose={done}
        >
          <div className="stack-tight">
            <p>This removes the account and all of its health data, and can’t be undone.</p>
            <Field label={`Type ${u.email} to confirm`}>
              <input type="email" autoComplete="off" value={typed} onChange={(e) => setTyped(e.target.value)} />
            </Field>
          </div>
        </Confirm>
      )}
    </Sheet>
  );
}

/** The cards a person sees, which an admin can change for them: only the layout, never their data. */
function Cards({ u, self, reload, onClose }: PersonProps) {
  // A server older than optional cards sends no shownCards: then they aren't offered.
  const cards = useCardEditor({ hidden: u.hiddenCards, shown: u.shownCards ?? [] }, async (body) => {
    const r = await sendJson<{ hiddenCards: string[]; shownCards?: string[] }>('PATCH', `/admin/users/${u.id}`, body).finally(reload);
    // Your own pages pick it up now, not at the next background check.
    if (self) notifyDataChanged();
    return { hidden: r.hiddenCards, shown: r.shownCards ?? [] };
  });
  return (
    <Sheet title={self ? 'What your pages show' : `What ${u.name || u.email} sees`} onClose={onClose}>
      <p className="quiet">{self ? 'You can change these in your profile too.' : 'What’s on their pages, not their data. They can change it in their profile too.'}</p>
      <Problem>{cards.error}</Problem>
      <CardChoices lists={cards.lists} onToggle={cards.toggle} idPrefix={`admin-${u.id}`} optional={u.shownCards !== undefined} />
    </Sheet>
  );
}

// ---------- codes and links ----------

type New = { title: string; code?: string; url: string; note: string };

/** A new code or link. The server shows a code only this once, so it stays in the page until it's closed. */
function Created({ title, code, url, note, onDone }: New & { onDone: () => void }) {
  return (
    <div className="inset stack-tight">
      <h3 tabIndex={-1} ref={focus}>
        {title}
      </h3>
      {code && <Copy value={code} what="code" />}
      <Copy value={url} what="link" />
      <p className="small quiet">{note}</p>
      <div>
        <button type="button" className="btn btn-small" onClick={onDone}>
          Done
        </button>
      </div>
    </div>
  );
}

/** Moves to what just appeared, so it's in view and read out. */
const focus = (el: HTMLElement | null) => el?.focus();

function Copy({ value, what }: { value: string; what: string }) {
  const { error, run } = useAction();
  const [copied, setCopied] = useState(false);
  return (
    <div className="stack-tight">
      <div className="line">
        <input className="input" style={{ flex: '1 1 160px', width: 'auto' }} readOnly aria-label={`The ${what}`} value={value} onFocus={(e) => e.target.select()} />
        <button
          type="button"
          className="btn"
          onClick={() =>
            run(async () => {
              await copyText(value);
              setCopied(true);
              setTimeout(() => setCopied(false), 2000);
            })
          }
        >
          <Icon name={copied ? 'check' : 'copy'} size={16} />
          <span role="status">{copied ? 'Copied' : 'Copy'}</span>
          <span className="sr-only">the {what}</span>
        </button>
      </div>
      <Problem>{error}</Problem>
    </div>
  );
}

function stateOf(i: AdminInvite) {
  if (i.revokedAt) return 'Revoked';
  if (i.usedAt) return 'Used';
  if (i.expiresAt < Date.now()) return 'Expired';
  return 'Pending';
}

function Invites({ data, reload }: Props) {
  const [email, setEmail] = useState('');
  const [role, setRole] = useState<Role>('user');
  const [days, setDays] = useState(data.settings.invite_days);
  const [created, setCreated] = useState<New | null>(null);
  const [revoking, setRevoking] = useState<AdminInvite | null>(null);
  const { busy, error, run } = useAction();
  const emailOf = (id: string | null) => data.users.find((u) => u.id === id)?.email;
  const whose = (i: AdminInvite) => (i.kind === 'reset' ? (emailOf(i.userId) ?? 'A deleted account') : (i.email ?? 'Anyone'));

  const create = () =>
    run(async () => {
      const to = email.trim();
      const r = await sendJson<{ code: string; url: string; expiresInDays: number }>('POST', '/admin/invites', { email: to || undefined, role, days: Number(days) });
      setCreated({
        title: to ? `Invite code for ${to}` : 'Invite code',
        code: r.code,
        url: r.url,
        note: `Share either one privately: the link carries the same code. They enter the code under “Have an invite code?” on the sign-in page or in the iPhone app. It creates one account${to && ' for that email'}, works for ${count(r.expiresInDays, 'day')}, and is shown only now.`,
      });
      setEmail('');
      setRole('user');
      reload();
    });

  return (
    <>
      {data.settings.registration === 'closed' && (
        <Notice tone="watch" icon="alert">
          <p>
            Sign-ups are closed, so invite codes won’t create accounts until you reopen them in <a href={hrefOf('settings')}>Settings</a>.
          </p>
        </Notice>
      )}
      <Panel title="Invite someone">
        <form
          className="stack"
          onSubmit={(e) => {
            e.preventDefault();
            void create();
          }}
        >
          <div className="fields">
            <Field label="Only for this email (optional)" hint="Leave it empty for a code anyone can use once.">
              <input type="email" autoComplete="off" placeholder="Anyone with the code" value={email} onChange={(e) => setEmail(e.target.value)} />
            </Field>
            <Field label="Role">
              <select value={role} onChange={(e) => setRole(e.target.value as Role)}>
                <option value="user">Member</option>
                <option value="admin">Admin</option>
              </select>
            </Field>
            <Field label="Expires after (days)">
              <input inputMode="numeric" required value={days} onChange={(e) => setDays(digits(e.target.value))} />
            </Field>
          </div>
          <div className="line">
            <button className="btn btn-primary" disabled={busy}>
              Create code
            </button>
            <span className="small quiet">Nothing is emailed: you share the code yourself.</span>
          </div>
          <Problem>{error}</Problem>
        </form>
        {created && <Created key={created.url} {...created} onDone={() => setCreated(null)} />}
      </Panel>

      <Panel title="Codes and reset links">
        {data.invites.length === 0 && <p className="quiet">None yet.</p>}
        <div className="rows" style={ANY_EMAIL}>
          {data.invites.map((i) => {
            const state = stateOf(i);
            const joined = i.kind === 'invite' && emailOf(i.usedBy);
            return (
              <Row
                key={i.id}
                title={
                  <>
                    {whose(i)}{' '}
                    <span className="chip" data-tone={state === 'Pending' ? undefined : 'quiet'}>
                      {state}
                    </span>
                  </>
                }
                note={[
                  i.kind === 'reset' ? 'Password reset link' : i.role === 'admin' ? 'Invite code for an admin' : 'Invite code for a member',
                  `created ${shortDate(i.createdAt)}`,
                  state === 'Pending' && `expires ${shortDate(i.expiresAt)}`,
                  state === 'Expired' && `expired ${shortDate(i.expiresAt)}`,
                  joined && `joined as ${joined}`,
                ]
                  .filter(Boolean)
                  .join(', ')}
              >
                {state === 'Pending' && (
                  <button type="button" className="btn btn-small" onClick={() => setRevoking(i)}>
                    Revoke
                  </button>
                )}
              </Row>
            );
          })}
        </div>
      </Panel>
      {revoking && (
        <Confirm
          title={revoking.kind === 'reset' ? 'Revoke this reset link?' : 'Revoke this invite code?'}
          action="Revoke"
          run={() => sendJson('POST', `/admin/invites/${revoking.id}/revoke`).finally(reload)}
          onClose={() => setRevoking(null)}
        >
          It’s for {whose(revoking) === 'Anyone' ? 'anyone' : whose(revoking)}. It stops working now, and you can create a new one any time.
        </Confirm>
      )}
    </>
  );
}

// ---------- settings ----------

function Settings({ data, reload }: Props) {
  const { settings, mcfly, whoop } = data;
  return (
    <div className="cols">
      <div className="stack">
        <Group title="Sign-ups" stored={settings} reload={reload}>
          {(s, set) => (
            <>
              <Choice label="New accounts" hint="There’s no open sign-up. Closed also stops codes you’ve already shared.">
                <Segmented
                  label="New accounts"
                  value={s.registration}
                  onChange={(registration) => set({ registration })}
                  options={[
                    { value: 'invite', label: 'By invite code' },
                    { value: 'closed', label: 'Closed' },
                  ]}
                />
              </Choice>
              <Field label="Invite codes last (days)" hint="1 to 30.">
                <input inputMode="numeric" required value={s.invite_days} onChange={(e) => set({ invite_days: digits(e.target.value) })} />
              </Field>
            </>
          )}
        </Group>

        <Group title="Defaults" note="For anyone who hasn’t picked their own in their profile." stored={settings} reload={reload}>
          {(s, set) => (
            <>
              <Choice label="Units">
                <Segmented
                  label="Default units"
                  value={s.default_units}
                  onChange={(default_units) => set({ default_units })}
                  options={[
                    { value: 'metric', label: 'Metric' },
                    { value: 'imperial', label: 'Imperial' },
                  ]}
                />
              </Choice>
              <Field label="Steps a day" hint="500 to 100,000.">
                <input inputMode="numeric" required value={s.default_step_goal} onChange={(e) => set({ default_step_goal: digits(e.target.value) })} />
              </Field>
            </>
          )}
        </Group>
      </div>
      <div className="stack">
        <Group title="Ask McFly" action={<SetUp ok={mcfly.configured} />} stored={settings} reload={reload}>
          {(s, set) => (
            <>
              {mcfly.configured ? (
                <p>
                  Each person can ask McFly about their own data. It reads only that person’s data, and their questions aren’t stored.{' '}
                  {mcfly.auth === 'federation' ? 'Signs in to Claude with Workload Identity Federation (no stored key).' : 'Signs in to Claude with ANTHROPIC_API_KEY.'}
                </p>
              ) : (
                <p>Connect the Vercel project to Claude with Workload Identity Federation (see the README), or add ANTHROPIC_API_KEY, then redeploy.</p>
              )}
              <Field label="Model">
                <input required autoCapitalize="none" spellCheck={false} value={s.mcfly_model} onChange={(e) => set({ mcfly_model: e.target.value.trim() })} />
              </Field>
              <Field label="Questions per person a day" hint="On the shared key. 0 turns it off, but people with their own key can still ask.">
                <input inputMode="numeric" required value={s.mcfly_daily_limit} onChange={(e) => set({ mcfly_daily_limit: digits(e.target.value) })} />
              </Field>
            </>
          )}
        </Group>

        <Panel title="WHOOP" action={<SetUp ok={whoop.configured} />}>
          {whoop.configured ? (
            <>
              <p>The WHOOP developer app is set up. Each person connects their own WHOOP from Integrations.</p>
              <div className="stack-tight">
                <span className="strong">Redirect URL</span>
                <Copy value={whoop.redirectUri} what="URL" />
              </div>
            </>
          ) : (
            <p>Add WHOOP_CLIENT_ID and WHOOP_CLIENT_SECRET to the Vercel project, then redeploy.</p>
          )}
        </Panel>
      </div>
    </div>
  );
}

const SetUp = ({ ok }: { ok: boolean }) => (
  <span className="chip" data-tone={ok ? undefined : 'watch'}>
    {ok ? 'Set up' : 'Not set up'}
  </span>
);

const Choice = ({ label, hint, children }: { label: string; hint?: string; children: ReactNode }) => (
  <div className="stack-tight">
    <span className="strong">{label}</span>
    <div>{children}</div>
    {hint && <small className="hint">{hint}</small>}
  </div>
);

/** Settings that belong together: what's changed in them is saved with one button, and it says so here. */
function Group({
  title,
  note,
  action,
  stored,
  reload,
  children,
}: {
  title: string;
  note?: string;
  action?: ReactNode;
  stored: PlatformSettings;
  reload: () => void;
  children: (s: PlatformSettings, set: (change: Partial<PlatformSettings>) => void) => ReactNode;
}) {
  const [draft, setDraft] = useState<Partial<PlatformSettings>>({});
  const [saved, setSaved] = useState(false);
  const { busy, error, run } = useAction();
  const changed = (Object.keys(draft) as (keyof PlatformSettings)[]).some((k) => draft[k] !== stored[k]);
  const off = busy || saved || !changed;
  return (
    <Panel title={title} note={note} action={action}>
      <form
        className="stack"
        onSubmit={(e) => {
          e.preventDefault();
          void run(async () => {
            await sendJson('PUT', '/admin/settings', draft);
            setSaved(true);
            reload();
          });
        }}
      >
        {children({ ...stored, ...draft }, (change) => {
          setDraft({ ...draft, ...change });
          setSaved(false);
        })}
        <div className="line">
          <button className="btn" aria-disabled={off || undefined} onClick={(e) => off && e.preventDefault()}>
            Save changes
          </button>
          <span className="small quiet" role="status">
            {saved && 'Saved'}
          </span>
        </div>
        <Problem>{error}</Problem>
      </form>
    </Panel>
  );
}
