// Ask McFly: a chat about your own data. Answers stream in from /api/mcfly/chat (server-sent events), with the charts
// McFly drew and what it read. The conversation lives only in this browser tab. It runs on the server's shared Claude
// key, within its daily limit, or on the person's own key.
import { Fragment, useEffect, useRef, useState } from 'react';
import type { AiStatus } from '../../shared/ai.ts';
import type { McflyStatus, McflyTurn, McflyVisual as Visual, SessionUser, Trends } from '../../shared/types.ts';
import { ChatbotSheet } from '../components/ai/AiSheets.tsx';
import { Icon } from '../components/Icon.tsx';
import { McflyVisual, visualNote } from '../components/McflyVisual.tsx';
import { useMcflyDraft } from '../components/Search.tsx';
import { Logo } from '../components/shell/Logo.tsx';
import { href, useApi } from '../lib.ts';
import '../styles/mcfly.css';
import { Loading, Notice, Panel, Row } from '../ui/ui.tsx';

/** An answer in the order it arrived: text, and the charts McFly drew between it. */
type Part = { type: 'text'; text: string } | { type: 'visual'; visual: Visual };
type Question = { role: 'user'; content: string };
/** `steps`: what McFly read. `doing`: the one it's on. `note`: why it ended early, when nothing went wrong. */
type Reply = { role: 'assistant'; parts: Part[]; steps: string[]; doing?: string; pending?: boolean; note?: string; error?: string };
type Msg = Question | Reply;

const empty = (m: Reply) => !m.parts.some((p) => p.type === 'visual' || p.text.trim());
/** What McFly reads back next time: its words, with a one-line note where each chart was. */
const spoken = (m: Reply) =>
  m.parts.map((p) => (p.type === 'text' ? p.text : `\n\n${visualNote(p.visual)}\n\n`)).join('').replace(/\n{3,}/g, '\n\n').trim();

/** Questions to start with, and the readings each one is about: a question shows only when there are some. */
const STARTERS = [
  { ask: 'How did I sleep this week compared with last week?', about: ['sleep_hours'] },
  { ask: 'Is my resting heart rate trending up or down?', about: ['resting_hr'] },
  { ask: 'What does my HRV say about my recovery lately?', about: ['hrv_rmssd', 'hrv_sdnn'] },
  { ask: 'How active was I this month?', about: ['steps', 'active_energy'] },
  { ask: 'When do I usually go to bed and wake up?', about: ['sleep_hours'] },
];

const PROVIDER = { anthropic: 'Claude', openai: 'OpenAI', gemini: 'Gemini' } as const;

const storageKey = (userId: string) => `healthos-mcfly:${userId}`;
const touch = () => matchMedia('(pointer: coarse)').matches;

function load(userId: string): Msg[] {
  try {
    const msgs = JSON.parse(sessionStorage.getItem(storageKey(userId)) ?? '[]') as Msg[];
    // An answer that was still streaming when the page closed can't resume.
    return msgs.map((m) => (m.role === 'user' ? m : { ...m, parts: m.parts ?? [], steps: m.steps ?? [], doing: undefined, pending: false, note: m.pending ? 'Interrupted.' : m.note }));
  } catch {
    return [];
  }
}

function save(userId: string, msgs: Msg[]) {
  try {
    sessionStorage.setItem(storageKey(userId), JSON.stringify(msgs));
  } catch {
    // Storage full or blocked: the chat still works, it just won't survive a reload.
  }
}

/** The history the server needs: question and answer pairs that completed, then the new question. */
function historyFor(msgs: Msg[], question: string): McflyTurn[] {
  const out: McflyTurn[] = [];
  msgs.forEach((m, i) => {
    const asked = msgs[i - 1];
    if (m.role === 'assistant' && asked?.role === 'user' && !m.error && spoken(m)) out.push(asked, { role: 'assistant', content: spoken(m) });
  });
  return [...out, { role: 'user', content: question }];
}

export function McFly({ me }: { me: SessionUser }) {
  const { data: status, error, reload } = useApi<McflyStatus>('/mcfly');
  // Whether people can connect their own key here.
  const { data: ai, reload: reloadAi } = useApi<AiStatus>('/ai');
  const [chatbot, setChatbot] = useState(false);
  const [msgs, setMsgs] = useState<Msg[]>(() => load(me.id));
  const [draft, setDraft] = useState('');
  // A question handed over from search ("Ask McFly about …") fills the box.
  useMcflyDraft(me.id, setDraft);
  const [busy, setBusy] = useState(false);
  const abort = useRef<AbortController | null>(null);
  const input = useRef<HTMLTextAreaElement>(null);
  // Follow new text only while the reader is at the end; scrolling up to reread stops it.
  const following = useRef(true);
  const ready = Boolean(status);

  useEffect(() => save(me.id, msgs), [me.id, msgs]);
  useEffect(() => {
    if (msgs.length && following.current) window.scrollTo(0, document.documentElement.scrollHeight);
  }, [msgs, ready]);
  useEffect(() => {
    const onScroll = () => {
      following.current = document.documentElement.scrollHeight - innerHeight - scrollY < 80;
    };
    window.addEventListener('scroll', onScroll, { passive: true });
    return () => {
      window.removeEventListener('scroll', onScroll);
      abort.current?.abort();
    };
  }, []);

  const update = (fn: (last: Reply) => Reply) => setMsgs((ms) => [...ms.slice(0, -1), fn(ms[ms.length - 1] as Reply)]);

  async function ask(question: string) {
    const q = question.trim();
    if (!q || busy) return;
    const history = historyFor(msgs, q);
    setDraft('');
    setBusy(true);
    following.current = true;
    // On phones, put the keyboard away while the answer comes in.
    if (touch()) input.current?.blur();
    setMsgs((ms) => [...ms, { role: 'user', content: q }, { role: 'assistant', parts: [], steps: [], pending: true }]);
    const controller = new AbortController();
    abort.current = controller;
    try {
      const res = await fetch('/api/mcfly/chat', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'X-HealthOS': '1' },
        body: JSON.stringify({ messages: history }),
        signal: controller.signal,
      });
      if (res.status === 401) window.dispatchEvent(new Event('healthos:signin'));
      if (!res.ok || !res.body) {
        const body = (await res.json().catch(() => null)) as { error?: string } | null;
        throw new Error(body?.error ?? 'McFly could not answer right now.');
      }
      const reader = res.body.getReader();
      const decoder = new TextDecoder();
      let buf = '';
      for (;;) {
        const { value, done } = await reader.read();
        if (done) break;
        buf += decoder.decode(value, { stream: true });
        const chunks = buf.split('\n\n');
        buf = chunks.pop()!;
        for (const chunk of chunks) {
          const event = /^event: (.+)$/m.exec(chunk)?.[1];
          const data = /^data: (.+)$/m.exec(chunk)?.[1];
          if (event && data) update((m) => take(m, event, JSON.parse(data)));
        }
      }
    } catch (e) {
      if (controller.signal.aborted) update((m) => ({ ...m, note: 'Stopped.' }));
      else {
        // fetch says only "Failed to fetch" when it couldn't reach the server or the connection dropped.
        update((m) => ({ ...m, error: e instanceof TypeError ? "Couldn't reach McFly. Check your connection, then ask again." : (e as Error).message }));
        setDraft((d) => d || q);
      }
    } finally {
      update((m) => ({ ...m, pending: false, doing: undefined, error: m.error ?? (empty(m) && !m.note ? 'McFly had no answer. Try asking another way.' : undefined) }));
      abort.current = null;
      setBusy(false);
      reload();
      // Ready for a follow-up on a computer; on a phone, don't pop the keyboard back up uninvited.
      if (!touch()) input.current?.focus();
    }
  }

  if (!status) return <Loading error={error} what="Ask McFly" />;

  // Questions left today are the shared key's; a person's own key has only a high cap, shown once it's reached.
  const own = status.source === 'own';
  const left = own ? (status.usedToday >= status.limit ? 0 : null) : Math.max(status.limit - status.usedToday, 0);
  const byok = Boolean(ai?.byok);
  const sheet = chatbot && (
    <ChatbotSheet
      onClose={() => {
        setChatbot(false);
        reload();
        reloadAi();
      }}
    />
  );

  if (!status.configured || (!own && status.limit <= 0)) {
    const off = status.configured;
    return (
      <Panel title={off ? 'Ask McFly is turned off' : "Ask McFly isn't set up yet"}>
        <p className="quiet">
          {me.role === 'admin'
            ? off
              ? 'Set a daily question limit above 0 in Admin → Settings.'
              : 'Connect the Vercel project to Claude with Workload Identity Federation (see the README), or add ANTHROPIC_API_KEY, then redeploy.'
            : byok
              ? off
                ? 'The shared assistant is off right now.'
                : "There's no shared assistant on this server."
              : 'Ask the admin to turn it on.'}
          {byok && ' You can connect your own AI key: OpenAI, Claude or Gemini.'}
        </p>
        {byok && (
          <button type="button" className="btn btn-primary" onClick={() => setChatbot(true)}>
            Connect your own key
          </button>
        )}
        {sheet}
      </Panel>
    );
  }

  const last = msgs.at(-1);
  const reply = last?.role === 'assistant' ? last : undefined;
  return (
    <div className="mcfly">
      {msgs.length > 0 ? (
        <div className="mcfly-thread">
          {msgs.map((m, i) =>
            m.role === 'user' ? (
              <p key={i} className="mcfly-q">
                <span className="sr-only">You asked: </span>
                {m.content}
              </p>
            ) : (
              <div key={i} className="mcfly-a">
                {m.parts.map((p, j) => (p.type === 'text' ? <Answer key={j} text={p.text} /> : <McflyVisual key={j} visual={p.visual} />))}
                {m.note && <p className="quiet">{m.note}</p>}
                {m.error && (
                  <Notice tone="error" icon="alert">
                    {m.error}
                  </Notice>
                )}
                {!m.pending && m.steps.length > 0 && (
                  <details className="small quiet">
                    <summary>What McFly looked at</summary>
                    <ul>
                      {m.steps.map((s, j) => (
                        <li key={j}>{s}</li>
                      ))}
                    </ul>
                  </details>
                )}
              </div>
            ),
          )}
        </div>
      ) : (
        left !== 0 && <Starters onAsk={ask} />
      )}
      <p className="mcfly-busy quiet" role="status">
        {busy ? (
          <>
            {/* Once its words are coming in, the mark alone says there's more. */}
            <Logo size={22} /> {reply?.doing ?? (reply?.parts.at(-1)?.type === 'text' ? '' : 'McFly is thinking…')}
          </>
        ) : (
          reply && !reply.error && !reply.note && <span className="sr-only">McFly has answered.</span>
        )}
      </p>

      <form
        className="mcfly-ask"
        onSubmit={(e) => {
          e.preventDefault();
          ask(draft);
        }}
      >
        <textarea
          ref={input}
          className="input"
          rows={2}
          maxLength={4000}
          placeholder={left === 0 ? "You've reached today's question limit." : 'Ask about your health data…'}
          value={draft}
          disabled={left === 0}
          onChange={(e) => setDraft(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) {
              e.preventDefault();
              ask(draft);
            }
          }}
          aria-label="Your question"
        />
        {busy ? (
          <button type="button" className="btn" onClick={() => abort.current?.abort()}>
            Stop
          </button>
        ) : (
          <button type="submit" className="btn btn-primary" disabled={!draft.trim() || left === 0}>
            Ask
          </button>
        )}
      </form>
      <div className="small quiet">
        <p>Questions about your own readings, workouts and blood results, and your food and cycle while those are on. McFly reads your data to answer. It isn't a doctor.</p>
        <div className="line">
          {left === null
            ? `Answers come from your ${status.provider ? `${PROVIDER[status.provider]} ` : ''}key.`
            : own
              ? "You've reached today's limit on your own key."
              : `${left} question${left === 1 ? '' : 's'} left today.`}
          {(own || byok) && (
            <button type="button" className="btn btn-plain btn-small" onClick={() => setChatbot(true)}>
              {own ? 'Change AI' : 'Use your own key'}
            </button>
          )}
          {msgs.length > 0 && (
            <button
              type="button"
              className="btn btn-plain btn-small push"
              disabled={busy}
              onClick={() => {
                setMsgs([]);
                input.current?.focus();
              }}
            >
              <Icon name="plus" size={15} />
              New chat
            </button>
          )}
        </div>
      </div>
      {sheet}
    </div>
  );
}

/** What one event of the stream does to the answer it's part of. */
function take(m: Reply, event: string, data: { text?: string; label?: string; error?: string; visual?: Visual }): Reply {
  const last = m.parts.at(-1);
  if (event === 'text' && last?.type === 'text') return { ...m, doing: undefined, parts: [...m.parts.slice(0, -1), { type: 'text', text: last.text + (data.text ?? '') }] };
  if (event === 'text') return { ...m, doing: undefined, parts: [...m.parts, { type: 'text', text: data.text ?? '' }] };
  if (event === 'visual' && data.visual) return { ...m, doing: undefined, parts: [...m.parts, { type: 'visual', visual: data.visual }] };
  if (event === 'tool' && data.label) return { ...m, doing: data.label, steps: [...m.steps, data.label] };
  // A refusal can arrive after some text: drop the partial answer.
  if (event === 'refusal') return { ...m, parts: [], error: data.error };
  if (event === 'error') return { ...m, error: data.error };
  return m;
}

function Starters({ onAsk }: { onAsk: (question: string) => void }) {
  const { data } = useApi<Trends>(`/trends?metrics=${[...new Set(STARTERS.flatMap((s) => s.about))].join(',')}&days=30`);
  // All of them until it's known what there is, so the box below doesn't jump.
  const about = STARTERS.filter((s) => !data || s.about.some((metric) => data[metric]?.length));
  if (!about.length) {
    return (
      <Panel title="No sleep, heart or activity readings yet">
        <p className="quiet">McFly answers from your own data. Connect a watch, WHOOP or another source to ask about it.</p>
        <a className="btn" href={href('integrations')}>
          Connect a device
        </a>
      </Panel>
    );
  }
  return (
    <Panel title="Try one of these, or ask your own.">
      <div className="rows">
        {about.map((s) => (
          <Row key={s.ask} title={s.ask} onClick={() => onAsk(s.ask)} />
        ))}
      </div>
    </Panel>
  );
}

const BULLET = /^\s*[-*•]\s+/;
const NUMBER = /^\s*\d+[.)]\s+/;

/** McFly's answers use a little Markdown: paragraphs, "- " and "1. " lists, and **bold**. Rendered as elements, never HTML. */
function Answer({ text }: { text: string }) {
  const blocks: { tag: 'p' | 'ul' | 'ol'; lines: string[] }[] = [];
  let gap = true;
  for (const line of text.split('\n')) {
    const last = blocks.at(-1);
    const tag = BULLET.test(line) ? 'ul' : NUMBER.test(line) ? 'ol' : 'p';
    // A list goes on past an empty line, so its numbers do too; a paragraph ends there.
    if (!line.trim()) gap = true;
    else {
      if (last?.tag === tag && (tag !== 'p' || !gap)) last.lines.push(line);
      else blocks.push({ tag, lines: [line] });
      gap = false;
    }
  }
  return blocks.map(({ tag: Tag, lines }, i) => (
    // A list cut in two by another list goes on counting.
    <Tag key={i} {...(Tag === 'ol' && { start: parseInt(lines[0]!) })}>
      {lines.map((l, j) =>
        Tag === 'p' ? (
          <Fragment key={j}>
            {j > 0 && <br />}
            <Inline text={l.replace(/^#+\s+/, '')} />
          </Fragment>
        ) : (
          <li key={j}>
            <Inline text={l.replace(Tag === 'ul' ? BULLET : NUMBER, '')} />
          </li>
        ),
      )}
    </Tag>
  ));
}

const Inline = ({ text }: { text: string }) =>
  text.split(/(\*\*[^*]+\*\*)/g).map((part, i) => (/^\*\*[^*]+\*\*$/.test(part) ? <strong key={i}>{part.slice(2, -2)}</strong> : part));
