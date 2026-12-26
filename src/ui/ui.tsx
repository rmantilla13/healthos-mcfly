// The shared pieces every page is built from. DESIGN.md says when to use which. Anything that's only a class (.btn,
// .chip, .stat, .rows, .stats, .cols) lives in ui.css and has no component here.
import { type CSSProperties, type DragEvent, type MouseEvent, type ReactNode, useCallback, useEffect, useId, useLayoutEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { Icon, type IconName } from '../components/Icon.tsx';
import { fmtDate, holdPage, localDay, notifyDataChanged, shiftDate, stayHere } from '../lib.ts';

/** `watch`: outside your usual. `error`: something failed, or needs help now. */
export type Tone = 'quiet' | 'watch' | 'error';

// ---------- blocks ----------

/** A titled block of a page. `note` is a short line beside the title; `action` sits at the far end. */
export function Panel({ title, note, action, className = '', children }: { title?: ReactNode; note?: ReactNode; action?: ReactNode; className?: string; children?: ReactNode }) {
  const id = useId();
  return (
    <section className={`panel ${className}`} aria-labelledby={title ? id : undefined}>
      {title && (
        <header className="panel-head">
          <div>
            <h2 id={id}>{title}</h2>
            {note && <p className="small">{note}</p>}
          </div>
          {action}
        </header>
      )}
      {children}
    </section>
  );
}

/** A ref for a row, or a button that goes once it's pressed. When the one someone is on goes, they go on from what's after it, or from the title. */
export const goOn = (row: HTMLElement | null) => () => {
  if (!row?.contains(document.activeElement)) return;
  const list = row.parentElement!;
  const panel = row.closest('.panel');
  const at = [...list.children].indexOf(row);
  requestAnimationFrame(() => {
    if (document.activeElement !== document.body) return;
    const next = list.isConnected && list.children[Math.min(at, list.children.length - 1)];
    const control = next && (next.matches('a, button') ? next : next.querySelector('a, button'));
    const title = panel?.isConnected ? panel.querySelector('h2') : document.querySelector('h1');
    title?.setAttribute('tabindex', '-1');
    ((control || title) as HTMLElement | null)?.focus({ preventScroll: true });
  });
};

/** One line of a list (inside .rows). With `href` or `onClick` the whole row opens something and shows an arrow, which stays beside what's at that end. */
export function Row({ icon, title, note, value, href, onClick, children }: { icon?: IconName; title: ReactNode; note?: ReactNode; value?: ReactNode; href?: string; onClick?: () => void; children?: ReactNode }) {
  const end = (
    <>
      {value !== undefined && <span className="row-value">{value}</span>}
      {children}
    </>
  );
  const inside = (
    <>
      {icon && <Icon name={icon} />}
      <span className="row-text">
        <span>{title}</span>
        {note && <small>{note}</small>}
      </span>
      {href || onClick ? (
        <span className="row-end">
          {end}
          <Icon name="chevron-right" size={16} />
        </span>
      ) : (
        end
      )}
    </>
  );
  if (href) return <a ref={goOn} className="row" href={href}>{inside}</a>;
  if (onClick) return <button ref={goOn} type="button" className="row" onClick={onClick}>{inside}</button>;
  return <div ref={goOn} className="row">{inside}</div>;
}

/** A message in the page: `tone` colours it, and the words always say what the colour means. */
export function Notice({ tone, icon, action, children }: { tone?: Tone; icon?: IconName; action?: ReactNode; children: ReactNode }) {
  return (
    <div className="notice" data-tone={tone} role={tone === 'error' ? 'alert' : undefined}>
      {icon && <Icon name={icon} />}
      <div>{children}</div>
      {action}
    </div>
  );
}

/** Nothing here yet: what will show, and the way to get it. */
export function Empty({ title, children, action }: { title: string; children?: ReactNode; action?: ReactNode }) {
  return (
    <div className="empty">
      <h3>{title}</h3>
      {children && <p>{children}</p>}
      {action}
    </div>
  );
}

/** While something loads, or when it couldn't. Every page uses this one line for both. */
export function Loading({ error, what = 'this' }: { error?: Error; what?: string }) {
  // The failure that's being tried again: the next one is another.
  const [again, setAgain] = useState<Error>();
  return error ? (
    <Notice
      tone="error"
      icon="alert"
      action={
        <button
          type="button"
          className="btn btn-small"
          // aria-disabled, not disabled: a disabled button would drop the focus of whoever pressed it.
          aria-disabled={again === error || undefined}
          onClick={() => {
            if (again === error) return;
            setAgain(error);
            notifyDataChanged();
          }}
        >
          Try again
        </button>
      }
    >
      Couldn't load {what}. {error.message}
    </Notice>
  ) : (
    <p className="quiet" role="status">
      Loading…
    </p>
  );
}

/** The unit after a number, set smaller: "51 bpm", but "97%" and "35.8°C". */
export const Unit = ({ children }: { children?: string }) => (children ? <>{/^[%°]/.test(children) ? '' : ' '}<small>{children}</small></> : null);

/** What went wrong with the thing just above it. Nothing when nothing did. */
export const Problem = ({ children }: { children?: ReactNode }) =>
  children ? (
    <p className="small is-error" role="alert">
      {children}
    </p>
  ) : null;

/**
 * Runs a save: `busy` while it runs, and `error` in words if it failed, so no save fails silently. A button that's
 * disabled while it's busy drops the focus it had, so the focus is put back once it's on again.
 */
export function useAction() {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const run = useCallback(async <T,>(save: () => Promise<T>): Promise<T | undefined> => {
    const pressed = document.activeElement as HTMLElement | null;
    setBusy(true);
    setError(null);
    try {
      return await save();
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
      requestAnimationFrame(() => document.activeElement === document.body && pressed?.focus({ preventScroll: true }));
    }
  }, []);
  return { busy, error, run, setError };
}

// ---------- the top of a page ----------

/** Under the page's title: its tabs on the left, its day or range on the right. */
export function PageTools({ tabs, children }: { tabs?: ReactNode; children?: ReactNode }) {
  return (
    <div className="page-tools">
      {tabs}
      {children && <div className="line">{children}</div>}
    </div>
  );
}

/** A page's tabs. They're links, so each has its own address and the back button works. */
export function Tabs({ tabs, current, hrefOf, label }: { tabs: { id: string; label: string }[]; current: string; hrefOf: (id: string) => string; label: string }) {
  const nav = useRef<HTMLElement>(null);
  // Where they don't all fit, the one that's on is in view.
  useLayoutEffect(() => {
    const on = nav.current!.querySelector<HTMLElement>('[aria-current]');
    if (on) nav.current!.scrollLeft = on.offsetLeft - (nav.current!.clientWidth - on.offsetWidth) / 2;
  }, [current]);
  // Some pages draw their tabs again with each tab: whoever pressed one stays on it.
  useLayoutEffect(() => {
    const was = nav.current!;
    return () => {
      if (was.contains(document.activeElement)) requestAnimationFrame(() => document.activeElement === document.body && document.querySelector<HTMLElement>('.tabs [aria-current]')?.focus({ preventScroll: true }));
    };
  }, []);
  return (
    <nav ref={nav} className="tabs" aria-label={label}>
      {tabs.map((t) => (
        <a key={t.id} href={hrefOf(t.id)} aria-current={t.id === current ? 'page' : undefined}>
          {t.label}
        </a>
      ))}
    </nav>
  );
}

/** A step back or forward: a day, a month, a cycle. At the end (`off`) it's aria-disabled: a disabled button would drop the focus of whoever pressed it. */
export const Arrow = ({ to, label, off, onClick }: { to: 'left' | 'right'; label: string; off?: boolean; onClick: () => void }) => (
  <button type="button" className="icon-btn" aria-label={label} aria-disabled={off || undefined} onClick={() => !off && onClick()}>
    <Icon name={`chevron-${to}`} />
  </button>
);

/** The day being shown, which opens a calendar, with the one before and after it. Null is today. `long`: "Tuesday, December 22", where there's room. */
export function DayNav({ date, setDate, today = localDay(), long }: { date: string | null; setDate: (d: string | null) => void; today?: string; long?: boolean }) {
  const day = date ?? today;
  const next = shiftDate(day, 1);
  const near = day === today ? 'Today' : day === shiftDate(today, -1) ? 'Yesterday' : null;
  // Not tied to its value: a year that's half typed would be put back at every key.
  const pick = useRef<HTMLInputElement>(null);
  useEffect(() => {
    pick.current!.value = day;
  }, [day]);
  return (
    <div className="days" role="group" aria-label="Day">
      <span className="day-pick" title="Go to a day">
        <time dateTime={day} aria-live="polite">
          {long ? `${near ?? fmtDate(day, { weekday: 'long' })}, ${fmtDate(day, { month: 'long', day: 'numeric' })}` : (near ?? fmtDate(day, { weekday: 'short', month: 'short', day: 'numeric' }))}
        </time>
        <input
          ref={pick}
          type="date"
          aria-label="Go to a day"
          min="2000-01-01"
          max={today}
          onClick={(e) => e.currentTarget.showPicker?.()}
          onChange={(e) => e.target.value && e.target.validity.valid && setDate(e.target.value === today ? null : e.target.value)}
        />
      </span>
      <Arrow to="left" label="Previous day" onClick={() => setDate(shiftDate(day, -1))} />
      <Arrow to="right" label="Next day" off={day >= today} onClick={() => setDate(next >= today ? null : next)} />
    </div>
  );
}

/** One of a few, side by side. An option with an icon shows only that; its label is read out. */
export function Segmented<T extends string | number>({ label, value, onChange, options }: { label: string; value: T; onChange: (v: T) => void; options: { value: T; label: string; icon?: IconName }[] }) {
  return (
    <div className="seg" role="group" aria-label={label}>
      {options.map((o) => (
        <button key={o.value} type="button" aria-pressed={o.value === value} onClick={() => onChange(o.value)} aria-label={o.icon && o.label} title={o.icon && o.label}>
          {o.icon ? <Icon name={o.icon} size={15} /> : o.label}
        </button>
      ))}
    </div>
  );
}

const RANGES = [
  { value: 7, label: '7 days' },
  { value: 30, label: '30 days' },
  { value: 90, label: '90 days' },
  { value: 365, label: '1 year' },
];

/** How far back a page looks, shared by every page in this tab. */
export function useRange() {
  const [days, setDays] = useState(() => {
    try {
      const kept = Number(sessionStorage.getItem('healthos-range'));
      return RANGES.some((r) => r.value === kept) ? kept : 30;
    } catch {
      return 30;
    }
  });
  const set = (d: number) => {
    setDays(d);
    try {
      sessionStorage.setItem('healthos-range', String(d));
    } catch {
      // Storage can be blocked (private windows): the choice lasts until the page closes.
    }
  };
  return [days, set] as const;
}

export const RangePicker = ({ days, setDays }: { days: number; setDays: (d: number) => void }) => <Segmented label="How far back" value={days} onChange={setDays} options={RANGES} />;

// ---------- forms ----------

/** A label over one input, select or textarea, with its hint or what's wrong with it underneath. */
export function Field({ label, hint, error, children }: { label: ReactNode; hint?: ReactNode; error?: ReactNode; children: ReactNode }) {
  return (
    <label className="field">
      <span>{label}</span>
      {children}
      {error ? (
        <small className="is-error" role="alert">
          {error}
        </small>
      ) : (
        hint && <small>{hint}</small>
      )}
    </label>
  );
}

/** A setting that's on or off, as a row (inside .rows). */
export function SwitchRow({ title, note, checked, onChange, disabled }: { title: ReactNode; note?: ReactNode; checked: boolean; onChange: (on: boolean) => void; disabled?: boolean }) {
  const id = useId();
  return (
    <label className="row">
      <span className="row-text">
        <span id={`${id}-t`}>{title}</span>
        {note && <small id={`${id}-n`}>{note}</small>}
      </span>
      <input type="checkbox" role="switch" className="switch" aria-labelledby={`${id}-t`} aria-describedby={note ? `${id}-n` : undefined} checked={checked} onChange={(e) => onChange(e.target.checked)} disabled={disabled} />
    </label>
  );
}

/** Drop files here, or choose them. The same file can be chosen twice. */
export function DropZone({ button, hint, accept, multiple, folder, disabled, onFiles }: { button: string; hint?: ReactNode; accept?: string; multiple?: boolean; folder?: boolean; disabled?: boolean; onFiles: (files: File[]) => void }) {
  const [over, setOver] = useState(false);
  const input = useRef<HTMLInputElement>(null);
  const take = (list: FileList | null) => list?.length && !disabled && onFiles([...list]);
  const onDrag = (e: DragEvent) => {
    e.preventDefault();
    setOver(e.type === 'dragover' && !disabled);
  };
  return (
    <div
      className={`drop${over ? ' is-over' : ''}`}
      onDragOver={onDrag}
      onDragLeave={onDrag}
      onDrop={(e) => {
        onDrag(e);
        take(e.dataTransfer.files);
      }}
    >
      <Icon name="upload" size={20} />
      <button type="button" className="btn" disabled={disabled} onClick={() => input.current?.click()}>
        {button}
      </button>
      {hint && <p className="small">{hint}</p>}
      <input
        ref={input}
        type="file"
        hidden
        accept={accept}
        multiple={multiple}
        {...(folder ? { webkitdirectory: '' } : {})}
        onChange={(e) => {
          take(e.target.files);
          e.target.value = '';
        }}
      />
    </div>
  );
}

// ---------- dialog ----------

/** What closing would lose, asked first: the question, what goes, and the button that goes on. */
export type Unsaved = [question: string, lost: string, action: string];
const CHANGES: Unsaved = ['Discard your changes?', "They haven't been saved.", 'Discard'];
/** While a save is on its way. */
export const SAVING: Unsaved = ["Close while it's saving?", "It may still save, but you won't be told if something goes wrong.", 'Close anyway'];

/**
 * A dialog over the page (the browser's own <dialog>, which keeps focus inside, holds the page behind still, and gives
 * focus back when it closes). Escape, the close button and a click outside all call onClose, once the person has agreed
 * to lose what's `unsaved`; so does leaving the page. From the bottom on a phone.
 */
export function Sheet({ title, onClose, unsaved, children, footer, size = 'md' }: { title: ReactNode; onClose: () => void; unsaved?: Unsaved | boolean | null; children: ReactNode; footer?: ReactNode; size?: 'sm' | 'md' | 'lg' }) {
  const dialog = useRef<HTMLDialogElement>(null);
  const heading = useRef<HTMLHeadingElement>(null);
  const id = useId();
  const pressedOutside = useRef(false);
  const [asking, setAsking] = useState(false);
  const [question, lost, action] = Array.isArray(unsaved) ? unsaved : CHANGES;
  if (asking && !unsaved) setAsking(false);
  const close = () => {
    if (!unsaved) return onClose();
    // The browser may have closed it already: shown again first, so the question is in front of it.
    if (!dialog.current!.open) dialog.current!.showModal();
    setAsking(true);
  };
  const outside = (e: MouseEvent) => e.target === e.currentTarget;
  const holds = Boolean(unsaved);
  useEffect(() => {
    if (!holds) return;
    const letGo = holdPage(() => setAsking(true));
    return () => letGo(!dialog.current);
  }, [holds]);

  useLayoutEffect(() => {
    const d = dialog.current!;
    const opener = document.activeElement as HTMLElement | null;
    d.showModal();
    heading.current?.focus({ preventScroll: true });
    return () => {
      // Closed while still on the page, so the browser can put focus back on what opened it. When two close together it
      // tries the one that's gone, and focus would be lost.
      d.close();
      requestAnimationFrame(() => document.activeElement === document.body && opener?.focus());
    };
  }, []);

  const sheet = createPortal(
    <dialog
      ref={dialog}
      className="sheet"
      style={{ '--wide': { sm: '460px', md: '620px', lg: '880px' }[size] } as CSSProperties}
      aria-labelledby={id}
      // Escape is taken at the key: pressed again and again, the browser closes a dialog whatever the page says.
      onKeyDown={(e) => {
        if (e.key !== 'Escape' || e.defaultPrevented || e.nativeEvent.isComposing) return;
        e.preventDefault();
        close();
      }}
      // A phone's back gesture. One that can't be stopped goes on to onClose.
      onCancel={(e) => {
        if (!outside(e as unknown as MouseEvent) || !e.cancelable) return;
        e.preventDefault();
        close();
      }}
      // The browser closed it by itself. Not while it's open: that's React's own remount.
      onClose={() => !dialog.current?.open && close()}
      // A press that starts inside (selecting text, a drag) and ends outside doesn't close it.
      onMouseDown={(e) => {
        pressedOutside.current = outside(e);
      }}
      onClick={(e) => {
        if (pressedOutside.current && outside(e)) close();
      }}
    >
      <header className="sheet-head">
        <h2 id={id} ref={heading} tabIndex={-1}>
          {title}
        </h2>
        <button type="button" className="icon-btn" onClick={close} aria-label="Close">
          <Icon name="x" />
        </button>
      </header>
      <div className="sheet-body">{children}</div>
      {footer && <footer className="sheet-foot">{footer}</footer>}
    </dialog>,
    document.body,
  );
  return (
    <>
      {sheet}
      {asking && unsaved && (
        <Confirm
          title={question}
          action={action}
          run={async () => onClose()}
          onClose={() => {
            stayHere();
            setAsking(false);
          }}
        >
          {lost}
        </Confirm>
      )}
    </>
  );
}

/** Asks before something that can't be undone. `run` may fail: what went wrong shows in the dialog, which stays open. */
export function Confirm({ title, children, action, run, onClose }: { title: string; children: ReactNode; action: string; run: () => Promise<unknown>; onClose: () => void }) {
  const save = useAction();
  const alive = useRef(true);
  useEffect(() => {
    alive.current = true;
    return () => void (alive.current = false);
  }, []);
  return (
    <Sheet
      title={title}
      size="sm"
      onClose={onClose}
      footer={
        <>
          <button type="button" className="btn" onClick={onClose}>
            Cancel
          </button>
          <button
            type="button"
            className="btn btn-danger"
            disabled={save.busy}
            onClick={() =>
              save.run(async () => {
                await run();
                if (alive.current) onClose();
              })
            }
          >
            {action}
          </button>
        </>
      }
    >
      <div>{children}</div>
      <Problem>{save.error}</Problem>
    </Sheet>
  );
}
