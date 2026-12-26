// Sign-in, joining with an invite code, and the page an invite or reset link opens. They share the first-run steps'
// frame (WelcomeShell), so a new member's way in reads as one flow: invite code, Create your account, the three steps
// (Onboarding.tsx), their dashboard.
import { useEffect, useId, useState, type FormEvent, type ReactNode } from 'react';
import { WelcomeShell } from '../components/WelcomeShell.tsx';
import { Field, Problem, useAction } from '../ui/ui.tsx';

const MIN_PASSWORD = 10;
const OFFLINE = "Couldn't reach healthOS. Check your connection and try again.";

/** Not sendJson: there, a 401 (a wrong password here) sends the person back to sign-in. */
async function post(path: string, body: unknown) {
  const res = await fetch(`/api${path}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-HealthOS': '1' },
    body: JSON.stringify(body),
  }).catch(() => {
    throw new Error(OFFLINE);
  });
  const json = (await res.json().catch(() => ({}))) as { error?: string };
  if (!res.ok) throw new Error(json.error ?? 'Something went wrong. Try again.');
  return json;
}

/** One form in the welcome frame, under its title, which is the window's too: a session that ended leaves another page's name there. */
function Card({ title, lede, children, onSubmit }: { title: string; lede?: ReactNode; children?: ReactNode; onSubmit?: (e: FormEvent) => void }) {
  const id = useId();
  useEffect(() => void (document.title = title.endsWith('healthOS') ? title : `${title} | healthOS`), [title]);
  return (
    <main>
      <WelcomeShell>
        <form className="panel sign-in" onSubmit={onSubmit ?? ((e) => e.preventDefault())} aria-labelledby={id}>
          <h1 id={id}>{title}</h1>
          {lede && <p className="quiet">{lede}</p>}
          {children}
        </form>
      </WelcomeShell>
    </main>
  );
}

/** An invite code as typed: ABCD-EFGH, abcd efgh or a pasted link, ready for #/invite/<code>. */
const cleanCode = (raw: string) => {
  const t = raw.trim().replace(/^.*#\/invite\//, '');
  const compact = t.replace(/[\s-]/g, '').toUpperCase();
  return /^[A-Z2-9]{8}$/.test(compact) ? compact : t;
};

export function Login({ misconfigured, setup, onSignedIn }: { misconfigured: boolean; setup: boolean; onSignedIn: () => void }) {
  const [mode, setMode] = useState<'signin' | 'code'>('signin');
  const [code, setCode] = useState('');
  const [notCode, setNotCode] = useState(false);
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const { busy, error, run } = useAction();

  function submit(e: FormEvent) {
    e.preventDefault();
    void run(async () => {
      await post('/auth/login', { email, password });
      setPassword('');
      onSignedIn();
    });
  }

  // Anyone can land here, before we know who they are. The fix (scripts/setup-vercel.sh) is in the server logs.
  if (misconfigured) return <Card title="Sign in to healthOS" lede="Sign-in isn't available right now. Please try again later." />;

  if (mode === 'code') {
    return (
      // Keyed apart from the sign-in form, so its field mounts afresh and takes the focus.
      <Card
        key="code"
        title="Join with an invite code"
        lede="Enter the code the admin gave you, like ABCD-EFGH."
        onSubmit={(e) => {
          e.preventDefault();
          const clean = cleanCode(code);
          const whole = /^[A-Z2-9]{8}$/.test(clean);
          setNotCode(!whole);
          if (whole) location.hash = `#/invite/${clean}`;
        }}
      >
        <Field label="Invite code" error={notCode && "That isn't a whole code. It has eight letters and numbers, like ABCD-EFGH."}>
          <input autoFocus autoCapitalize="characters" autoComplete="off" spellCheck={false} value={code} onChange={(e) => setCode(e.target.value)} />
        </Field>
        <div className="line">
          <button className="btn btn-primary" type="submit" disabled={!cleanCode(code)}>
            Continue
          </button>
          <button type="button" className="btn btn-plain" onClick={() => setMode('signin')}>
            Back to sign-in
          </button>
        </div>
      </Card>
    );
  }

  return (
    <Card
      key="signin"
      title={setup ? 'Create your admin account' : 'Sign in to healthOS'}
      lede={setup && 'First sign-in: enter your email and the password you set with the setup script. This creates your admin account.'}
      onSubmit={submit}
    >
      <Field label="Email">
        <input type="email" autoComplete="username" autoFocus value={email} onChange={(e) => setEmail(e.target.value)} />
      </Field>
      <Field label="Password">
        <input type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} />
      </Field>
      <Problem>{error}</Problem>
      <div className="line">
        <button className="btn btn-primary" type="submit" disabled={busy || !email || !password}>
          {busy ? 'Signing in…' : 'Sign in'}
        </button>
        {!setup && (
          <button type="button" className="btn btn-plain" onClick={() => setMode('code')}>
            Have an invite code?
          </button>
        )}
      </div>
      {!setup && <p className="hint">Forgot your password? Ask the admin for a reset link.</p>}
    </Card>
  );
}

/** The page an invite or reset link opens: set a password (and, for an invite, your name and email). */
export function AccountLinkPage({ kind, token, onDone }: { kind: 'invite' | 'reset'; token: string; onDone: () => void }) {
  const [check, setCheck] = useState<{ state: 'checking' } | { state: 'bad'; error: string } | { state: 'ok'; email: string | null }>({ state: 'checking' });
  const [email, setEmail] = useState('');
  const [name, setName] = useState('');
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const [tried, setTried] = useState(false);
  const { busy, error, run } = useAction();

  useEffect(() => {
    post('/auth/link', { token })
      .then((r) => {
        const link = r as { kind: 'invite' | 'reset'; email: string | null };
        if (link.kind !== kind) throw new Error('This link is invalid, expired or already used.');
        setCheck({ state: 'ok', email: link.email });
        if (link.email) setEmail(link.email);
      })
      .catch((err: Error) => setCheck({ state: 'bad', error: err.message }));
  }, [kind, token]);

  const tooShort = password.length < MIN_PASSWORD;
  const mismatch = confirm !== password;

  function submit(e: FormEvent) {
    e.preventDefault();
    setTried(true);
    if (tooShort || mismatch) return;
    void run(async () => {
      if (kind === 'invite') await post('/auth/invite', { token, email, name, password });
      else await post('/auth/reset', { token, password });
      onDone();
    });
  }

  const title = kind === 'invite' ? 'Create your account' : 'Choose a new password';

  if (check.state === 'checking') return <Card title={title} lede={<span role="status">Checking your link…</span>} />;
  if (check.state === 'bad') {
    // Without a connection nothing is known about the link: look again rather than ask for a new one.
    const offline = check.error === OFFLINE;
    return (
      <Card title={title}>
        <Problem>{check.error}</Problem>
        {!offline && <p className="quiet">Ask the admin for a new link.</p>}
        <button type="button" className="btn btn-primary" onClick={() => (offline ? location.reload() : location.assign('#/'))}>
          {offline ? 'Try again' : 'Go to sign-in'}
        </button>
      </Card>
    );
  }

  return (
    <Card
      title={title}
      lede={
        kind === 'invite'
          ? `Invite code ${token.length === 8 ? `${token.slice(0, 4)}-${token.slice(4)}` : 'accepted'}. Your full dashboard is private to you. Members who share, the admin included, see your daily tile and your last 30 days of sleep, recovery or HRV, steps, resting heart rate and training load on the Family board; you can turn that off in your Profile.`
          : 'Setting a new password signs you out everywhere else.'
      }
      onSubmit={submit}
    >
      {kind === 'invite' && (
        <div className="fields">
          <Field label="Email">
            <input type="email" autoComplete="username" required value={email} readOnly={Boolean(check.email)} onChange={(e) => setEmail(e.target.value)} autoFocus={!check.email} />
          </Field>
          <Field label="Name">
            <input autoComplete="given-name" value={name} maxLength={60} onChange={(e) => setName(e.target.value)} autoFocus={Boolean(check.email)} />
          </Field>
        </div>
      )}
      <div className="fields">
        <Field label="Password" hint={`At least ${MIN_PASSWORD} characters.`} error={tried && tooShort && `Use at least ${MIN_PASSWORD} characters.`}>
          <input type="password" autoComplete="new-password" value={password} onChange={(e) => setPassword(e.target.value)} autoFocus={kind === 'reset'} />
        </Field>
        <Field label="Confirm password" error={tried && !tooShort && mismatch && "The passwords don't match."}>
          <input type="password" autoComplete="new-password" value={confirm} onChange={(e) => setConfirm(e.target.value)} />
        </Field>
      </div>
      <Problem>{error}</Problem>
      <div className="line">
        <button className="btn btn-primary" type="submit" disabled={busy}>
          {busy ? 'Saving…' : kind === 'invite' ? 'Create account' : 'Set password'}
        </button>
        {kind === 'invite' && <span className="hint">Next, three short steps to make this space yours.</span>}
      </div>
    </Card>
  );
}
