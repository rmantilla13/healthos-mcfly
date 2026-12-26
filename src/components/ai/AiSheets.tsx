// Profile's AI tab, and its two dialogs: who answers Ask McFly, and your OpenAI key for meals, voice notes and
// portraits. A key is sent once, to be checked with its provider and stored encrypted (server/ai/routes.ts); nothing
// here keeps it, and the server only ever sends back its last 4 characters.
import { type ReactNode, useEffect, useId, useState } from 'react';
import { AI_PROVIDERS, type AiKeyInfo, type AiProvider, type AiStatus, type ChatChoice } from '../../../shared/ai.ts';
import { localDay, notifyDataChanged, relativeDay, sendJson, useApi } from '../../lib.ts';
import { Confirm, Field, Loading, Notice, Panel, Problem, Row, Sheet, useAction } from '../../ui/ui.tsx';

const LABEL = Object.fromEntries(AI_PROVIDERS.map((p) => [p.provider, p.label])) as Record<AiProvider, string>;
/** Who receives the questions, by name. */
const COMPANY: Record<AiProvider, string> = { openai: 'OpenAI', anthropic: 'Anthropic', gemini: 'Google' };

const NOT_HERE = "Storing your own AI keys isn't set up on this server.";
const ASK = 'Ask whoever runs this healthOS to set it up.';

/** What the server last saw of a stored key, as a kind (keys.ts noteKeyUse). */
const PROBLEM: Record<string, string> = {
  auth: "This key didn't work the last time it was used. Replace it, or check it with the provider.",
  quota: 'Its account was out of credit the last time it was used.',
  unreadable: "This key can't be read any more, because the server's data key changed. Paste it again.",
};

const keyOf = (s: AiStatus | undefined, p: AiProvider) => s?.keys.find((k) => k.provider === p);
/** The one that answers Ask McFly now, if any does. */
const inUse = (s: AiStatus | undefined): ChatChoice | undefined => (s?.chat?.source === 'shared' ? 'shared' : s?.chat?.provider);

/** What Ask McFly uses right now. */
function usingLine(s: AiStatus) {
  if (!s.chat) return s.byok ? 'Ask McFly needs a key before it can answer.' : "Ask McFly isn't set up on this server yet.";
  if (s.chat.source === 'shared') return "Using healthOS's shared Claude";
  const last4 = keyOf(s, s.chat.provider)?.last4;
  return `Using your ${LABEL[s.chat.provider]} key${last4 ? ` ending ${last4}` : ''}`;
}

/** Where a question goes on each choice. */
const whereLine = (pick: ChatChoice) =>
  pick === 'shared'
    ? "Your questions, and the data McFly reads to answer them, go to Anthropic on healthOS's key, within the daily question limit."
    : `Your questions, and the data McFly reads to answer them, go to ${COMPANY[pick]} on your key, under your own agreement with them. They don't count toward healthOS's daily limit.`;

/** What reads meals, and what voice notes and portraits run on, in a few words each. */
function runsOn(s: AiStatus) {
  const none = s.byok ? 'Needs an OpenAI key' : 'Not set up';
  const openai = (on: boolean) => (!on ? none : keyOf(s, 'openai') ? 'Your OpenAI key' : "This server's OpenAI key");
  return {
    meals: !s.estimate ? (s.byok ? 'Needs an OpenAI or Claude key' : 'Not set up') : s.estimate.source === 'shared' ? "healthOS's shared Claude" : `Your ${LABEL[s.estimate.provider]} key`,
    voice: openai(s.voice),
    portraits: openai(s.portraits),
  };
}

/** Inside a sentence: "today", "3 days ago", "Dec 3". */
const ago = (ms: number) => relativeDay(new Date(ms).toLocaleDateString('en-CA'), localDay()).replace(/^(Today|Yesterday)$/, (w) => w.toLowerCase());

// ---------- the AI tab ----------

/** Who answers what, and the way to change it. `connect` is a link to one of the dialogs (#/profile?connect=openai). */
export function AiSettings({ connect }: { connect: string | null }) {
  const { data: status, error } = useApi<AiStatus>('/ai');
  const [open, setOpen] = useState<string | null>(null);
  useEffect(() => {
    if (!connect) return;
    setOpen(connect);
    // The address keeps only the tab, so a refresh or Back doesn't open the dialog again.
    location.replace('#/profile?tab=ai');
  }, [connect]);
  const on = status && runsOn(status);
  const now = inUse(status);
  return (
    <>
      {status && on ? (
        <div className="stack">
          <Panel title="Ask McFly">
            <p>
              {usingLine(status)}
              {status.chat && <span className="quiet"> ({status.chat.model})</span>}
            </p>
            {now && <p className="small quiet">{whereLine(now)}</p>}
            {status.byok && (
              <button type="button" className="btn" onClick={() => setOpen('chatbot')}>
                Change who answers
              </button>
            )}
          </Panel>
          <Panel title="Meals, voice notes and portraits">
            <div className="rows">
              <Row icon="nutrition" title="Meal photos and descriptions" note="Estimates what's in a meal" value={on.meals} />
              <Row icon="mic" title="Voice notes" note="Turns what you say into words" value={on.voice} />
              <Row icon="image" title="Portraits" note="Makes a picture of you from your photo" value={on.portraits} />
            </div>
            {status.byok && (
              <button type="button" className="btn" onClick={() => setOpen('openai')}>
                {keyOf(status, 'openai') ? 'Change your OpenAI key' : 'Connect your OpenAI key'}
              </button>
            )}
          </Panel>
          {!status.byok && <p className="quiet">{NOT_HERE}</p>}
        </div>
      ) : (
        <Loading error={error} what="your AI settings" />
      )}
      {open === 'chatbot' && <ChatbotSheet onClose={() => setOpen(null)} />}
      {open === 'openai' && <OpenAIKeySheet onClose={() => setOpen(null)} />}
    </>
  );
}

// ---------- what both dialogs share ----------

/** The AI status as it changes, and the key being typed. Every change is answered with the new status. */
function useKeys() {
  const { data, error, reload } = useApi<AiStatus>('/ai');
  const [status, setStatus] = useState(data);
  useEffect(() => void (data && setStatus(data)), [data]);
  const save = useAction();
  const [key, setKey] = useState('');
  const [replacing, setReplacing] = useState(false);
  const [done, setDone] = useState('');

  /** Back to how it opens, saying `said`. */
  const settle = (said = '') => {
    setKey('');
    setReplacing(false);
    setDone(said);
    save.setError(null);
  };
  const saved = (said: string, next: AiStatus) => {
    setStatus(next);
    settle(said);
    notifyDataChanged();
  };
  const change = (said: string, work: () => Promise<AiStatus>) =>
    save.run(async () => {
      setDone('');
      try {
        saved(said, await work());
      } catch (e) {
        // The key can be in even when the choice after it wasn't: show what's stored.
        reload();
        throw e;
      }
    });
  return { status, loadError: error, busy: save.busy, problem: save.error, done, key, setKey, replacing, setReplacing, settle, saved, change };
}
type Keys = ReturnType<typeof useKeys>;

/** A dialog about a key: how the last change went, and the one button that saves. */
function KeySheet({ ai, title, action, instead, onClose, children }: { ai: Keys; title: string; action: { label: string; ready: boolean; run: () => void } | null; instead: string; onClose: () => void; children: ReactNode }) {
  const form = useId();
  const { status, busy } = ai;
  const save = status?.byok ? action : null;
  return (
    <Sheet
      title={title}
      onClose={onClose}
      footer={
        <>
          <Problem>{ai.problem}</Problem>
          <p className="small" role="status">
            {ai.done}
          </p>
          <button type="button" className="btn push" onClick={onClose}>
            {save ? 'Close' : 'Done'}
          </button>
          {save && (
            <button type="submit" form={form} className="btn btn-primary" disabled={busy || !save.ready}>
              {save.label}
            </button>
          )}
        </>
      }
    >
      {!status ? (
        <Loading error={ai.loadError} what="your AI settings" />
      ) : !status.byok ? (
        <Notice icon="shield">
          <p className="strong">{NOT_HERE}</p>
          <p>{instead}</p>
        </Notice>
      ) : (
        <form
          id={form}
          className="stack"
          onSubmit={(e) => {
            e.preventDefault();
            if (!busy && save?.ready) save.run();
          }}
        >
          {children}
        </form>
      )}
    </Sheet>
  );
}

/** One provider's key: the one that's stored, or the field to paste one into. */
function KeyPart({ ai, provider, info, removing }: { ai: Keys; provider: AiProvider; info: AiKeyInfo | undefined; removing: string }) {
  const [asking, setAsking] = useState(false);
  if (info && !ai.replacing) {
    const problem = info.lastError && PROBLEM[info.lastError];
    return (
      <div className="rows">
        <Row title={`Your key ending ${info.last4}`} note={problem ? <span className="is-error">{problem}</span> : `Added ${ago(info.addedAt)}${info.lastUsedAt ? `, last used ${ago(info.lastUsedAt)}` : ''}`}>
          <button type="button" className="btn btn-small" aria-label={`Replace your ${LABEL[provider]} key`} onClick={() => ai.setReplacing(true)}>
            Replace
          </button>
          <button type="button" className="btn btn-small btn-danger" aria-label={`Remove your ${LABEL[provider]} key`} onClick={() => setAsking(true)}>
            Remove
          </button>
        </Row>
        {asking && (
          <Confirm
            title={`Remove your ${LABEL[provider]} key?`}
            action="Remove key"
            run={async () => ai.saved(`Your ${LABEL[provider]} key is removed.`, await sendJson<AiStatus>('DELETE', `/ai/keys/${provider}`))}
            onClose={() => setAsking(false)}
          >
            {removing} You can connect it again any time.
          </Confirm>
        )}
      </div>
    );
  }
  return (
    <div className="stack-tight">
      <Field label={`Your ${LABEL[provider]} API key`}>
        {/* Never remembered by the browser or a password manager. */}
        <input
          type="password"
          name={`ai-key-${provider}`}
          autoComplete="off"
          autoCapitalize="off"
          autoCorrect="off"
          spellCheck={false}
          data-1p-ignore=""
          data-lpignore="true"
          placeholder="Paste your key"
          value={ai.key}
          autoFocus={ai.replacing}
          onChange={(e) => ai.setKey(e.target.value)}
        />
      </Field>
      {ai.replacing && (
        <div>
          <button type="button" className="btn btn-plain btn-small" onClick={() => ai.settle()}>
            Keep the key you have
          </button>
        </div>
      )}
    </div>
  );
}

// ---------- who answers Ask McFly ----------

export function ChatbotSheet({ onClose }: { onClose: () => void }) {
  const ai = useKeys();
  const { status, busy } = ai;
  const [picked, setPicked] = useState<ChatChoice | null>(null);
  const [typed, setTyped] = useState<string | null>(null);

  const now = inUse(status);
  const pick = picked ?? now ?? 'openai';
  const provider = pick === 'shared' ? null : pick;
  const info = provider ? keyOf(status, provider) : undefined;
  const entering = provider !== null && (!info || ai.replacing);
  const model = typed ?? info?.model ?? '';
  const isCurrent = pick === now;

  const choose = (p: ChatChoice) => {
    setPicked(p);
    setTyped(null);
    ai.settle();
  };
  const useIt = (p: ChatChoice) => sendJson<AiStatus>('PUT', '/ai/chat', { provider: p });
  const save = () =>
    ai.change(provider ? (isCurrent && !entering ? 'Saved.' : `Ask McFly now uses your ${LABEL[provider]} key.`) : "Ask McFly now uses healthOS's shared Claude.", async () => {
      const chosen = { ...(entering && { key: ai.key.trim() }), model: model.trim() || null };
      if (provider && (entering || chosen.model !== (info?.model ?? null))) await sendJson('PUT', `/ai/keys/${provider}`, chosen);
      return useIt(pick);
    });

  const choices: { id: ChatChoice; name: string; note: string }[] = AI_PROVIDERS.map(({ provider: p, label }) => {
    const key = keyOf(status, p);
    return { id: p, name: label, note: key ? `Your key ending ${key.last4}` : 'Needs your own key' };
  });
  if (status?.shared) choices.push({ id: 'shared', name: "healthOS's shared Claude", note: 'No key needed, with a daily question limit' });

  return (
    <KeySheet
      ai={ai}
      title="Who answers Ask McFly"
      onClose={onClose}
      instead={status?.shared ? "Ask McFly answers with healthOS's shared Claude, within its daily question limit." : ASK}
      action={
        entering
          ? { label: busy ? `Checking with ${LABEL[provider]}…` : 'Check and save key', ready: Boolean(ai.key.trim()), run: save }
          : !isCurrent
            ? { label: provider ? `Use ${LABEL[provider]}` : 'Use the shared Claude', ready: true, run: save }
            : provider
              ? { label: 'Save changes', ready: model.trim() !== (info?.model ?? ''), run: save }
              : null
      }
    >
      <div className="choices" role="group" aria-label="Who answers Ask McFly">
        {choices.map((c) => (
          <button key={c.id} type="button" className="choice" aria-pressed={c.id === pick} disabled={busy} onClick={() => choose(c.id)}>
            <span>
              {c.name}
              <small>{c.note}</small>
            </span>
            {c.id === now && <span className="chip push">In use</span>}
          </button>
        ))}
      </div>
      {provider && (
        <>
          <KeyPart
            key={provider}
            ai={ai}
            provider={provider}
            info={info}
            removing={!isCurrent ? '' : status?.shared ? "Ask McFly goes back to healthOS's shared Claude." : 'Ask McFly stops until you connect a key.'}
          />
          <Field label="Model (optional)">
            <input value={model} maxLength={100} spellCheck={false} autoCapitalize="off" placeholder="The default model" onChange={(e) => setTyped(e.target.value)} />
          </Field>
        </>
      )}
      <div className="inset stack-tight">
        <p className="small">{whereLine(pick)}</p>
        {provider === 'gemini' && <p className="small">Use a paid-tier key: Google may use free-tier content to improve its products.</p>}
      </div>
    </KeySheet>
  );
}

// ---------- your OpenAI key ----------

export function OpenAIKeySheet({ onClose }: { onClose: () => void }) {
  const ai = useKeys();
  const { status, busy } = ai;
  const info = keyOf(status, 'openai');
  const on = status && runsOn(status);
  // What already works without this key, so nobody thinks they need it for that.
  const now = [status?.estimate && `meals use ${on!.meals}`, status?.voice && `voice notes and portraits use ${on!.voice}`].filter(Boolean).join(', and ');
  const meanwhile = now && `For now, ${now.replace(/(Your|This)\b/g, (w) => w.toLowerCase())}.`;
  return (
    <KeySheet
      ai={ai}
      title="Your OpenAI key"
      onClose={onClose}
      instead={meanwhile || ASK}
      action={
        !info || ai.replacing
          ? {
              label: busy ? 'Checking with OpenAI…' : 'Check and save key',
              ready: Boolean(ai.key.trim()),
              run: () => ai.change('Connected. Meals, voice notes and portraits now use your OpenAI key.', () => sendJson<AiStatus>('PUT', '/ai/keys/openai', { key: ai.key.trim() })),
            }
          : null
      }
    >
      <p>For meal photos and descriptions, voice notes and portraits.</p>
      <KeyPart
        ai={ai}
        provider="openai"
        info={info}
        removing={inUse(status) !== 'openai' ? '' : status?.shared ? "Ask McFly goes back to healthOS's shared Claude too." : 'Ask McFly stops too, until you connect a key.'}
      />
      {!info && meanwhile && <p>{meanwhile}</p>}
      <div className="inset stack-tight">
        <p className="small">
          Meal photos, descriptions and voice notes go to OpenAI on your key, for that one request, and aren't kept by healthOS. On your key they don't count toward healthOS's daily limits.
        </p>
        <p className="small">
          Portrait photos stay in your account, where only you can see them. One goes to OpenAI only when you make a portrait
          {info || !status?.portraits ? ', on your key.' : ": on this server's key until you connect yours."}
        </p>
      </div>
      {inUse(status) !== 'openai' && (
        <p className="small quiet">
          {info ? 'To use this key for Ask McFly too, choose OpenAI under "Change who answers".' : 'You can use the same key for Ask McFly afterwards.'}
        </p>
      )}
    </KeySheet>
  );
}
