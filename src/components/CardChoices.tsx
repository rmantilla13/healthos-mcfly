// What each page shows (Home, Sleep, Body and, with it on, Nutrition): a switch for each part of it. In Profile for
// yourself, in "Choose what Home shows", and on the Admin page for anyone. Nutrition's parts are offered only to
// someone with it on, so the Admin page, which doesn't know who has, never shows them. The optional ones (off until
// turned on) are left out there too: the admin endpoint only knows the hidden list.
import { useEffect, useRef, useState } from 'react';
import { CARD_PAGES, CARDS, type CardPage, OPTIONAL_CARDS, cardShown, hiddenDefaults } from '../../shared/cards.ts';
import type { Settings, Status } from '../../shared/types.ts';
import { type CardLists, cardListsOf, sendJson, useCardShown, useCardsKnown } from '../lib.ts';
import { SwitchRow } from '../ui/ui.tsx';
import '../styles/profile.css';

/** Nothing on the web's pages is behind these any more; the iPhone app still has them. */
const ON_THE_IPHONE = new Set(['home.food', 'body.story', 'body.metrics', 'body.energy', 'body.workout']);
/** How many of the parts offered here are hidden. */
export const hiddenHere = (hidden: string[]) => hiddenDefaults(hidden.filter((id) => !ON_THE_IPHONE.has(id)));

/** Says so when parts of a page are hidden by choice, so nothing is missing without a word. `ids`: the choices the page follows. */
export function HiddenHere({ ids }: { ids: string[] }) {
  const shown = useCardShown();
  const known = useCardsKnown();
  const off = ids.filter((id) => !shown(id)).length;
  if (!known || !off) return null;
  const page = CARDS.find((c) => c.id === ids[0])!.page;
  return (
    <p className="small quiet">
      {off === 1 ? '1 part of this page is' : `${off} parts of this page are`} hidden. <a href={`#/profile?tab=show&page=${page}`}>Choose what shows</a>
    </p>
  );
}

export function CardChoices({
  lists,
  onToggle,
  idPrefix,
  nutrition = false,
  optional = true,
  page,
}: {
  lists: CardLists;
  onToggle: (id: string, shown: boolean) => void;
  idPrefix: string;
  nutrition?: boolean;
  /** Offer the optional ones (false on the Admin page). */
  optional?: boolean;
  /** Only this page's, with the ones that are off until you add them at the end. */
  page?: CardPage;
}) {
  const offered = CARDS.filter((c) => !ON_THE_IPHONE.has(c.id) && (nutrition || !c.nutrition) && (optional || !c.defaultHidden));
  const on = (p: CardPage) => offered.filter((c) => c.page === p);
  const groups = page
    ? [
        { id: page, title: '', cards: on(page).filter((c) => !c.defaultHidden) },
        { id: 'more', title: 'More you can add', cards: on(page).filter((c) => c.defaultHidden) },
      ]
    : CARD_PAGES.map((p) => ({ id: p.page, title: p.label, cards: on(p.page) }));
  return (
    <div className="card-choices">
      {groups
        .filter((g) => g.cards.length > 0)
        .map((g) => (
          <div key={g.id} role="group" aria-label={g.title ? undefined : CARD_PAGES.find((p) => p.page === page)!.label} aria-labelledby={g.title ? `${idPrefix}-${g.id}` : undefined}>
            {g.title && <h3 id={`${idPrefix}-${g.id}`}>{g.title}</h3>}
            <div className="rows">
              {g.cards.map((c) => (
                <SwitchRow
                  key={c.id}
                  title={c.label}
                  note={!page && c.defaultHidden ? 'Off unless turned on' : undefined}
                  checked={cardShown(c.id, lists.hidden, lists.shown)}
                  onChange={(shown) => onToggle(c.id, shown)}
                />
              ))}
            </div>
          </div>
        ))}
    </div>
  );
}

export type CardChange = { cardShown: { id: string; shown: boolean } } | { hiddenCards: string[] };

/**
 * Card choices edited one card at a time. Each click shows at once and goes to the server in order, as that one
 * card's change, which the server applies to the lists as stored then, so nothing changed elsewhere meanwhile
 * (another tab, or an admin) is undone. Whenever nothing is on its way, the boxes follow the stored lists.
 * `send` returns the lists the server stored. An optional card moves in or out of `shown` (and the other way in `hidden`, for the
 * iPhone), any other in or out of `hidden`.
 */
export function useCardEditor(saved: CardLists, send: (body: CardChange) => Promise<CardLists>) {
  const [lists, setLists] = useState(saved);
  const [error, setError] = useState<string | null>(null);
  const pending = useRef(0);
  const queue = useRef<Promise<void>>(Promise.resolve());
  const latest = useRef(saved);
  latest.current = saved;
  const key = `${saved.hidden.join(',')}|${saved.shown.join(',')}`;
  useEffect(() => {
    if (pending.current === 0) setLists(latest.current);
  }, [key]);

  function apply(body: CardChange, next: (l: CardLists) => CardLists) {
    setError(null);
    setLists(next);
    pending.current++;
    queue.current = queue.current.then(async () => {
      try {
        const stored = await send(body);
        if (pending.current === 1) setLists(stored);
      } catch (e) {
        setError((e as Error).message);
        if (pending.current === 1) setLists(latest.current);
      } finally {
        pending.current--;
      }
    });
  }

  const flip = (list: string[], id: string, on: boolean) => (on ? [...list.filter((x) => x !== id), id] : list.filter((x) => x !== id));
  return {
    lists,
    error,
    toggle: (id: string, shown: boolean) =>
      // As withCardToggled does on the server: an optional card moves in or out of `shown`, and the other way in `hidden`.
      apply({ cardShown: { id, shown } }, (l) =>
        OPTIONAL_CARDS.has(id) ? { shown: flip(l.shown, id, shown), hidden: flip(l.hidden, id, !shown) } : { ...l, hidden: flip(l.hidden, id, !shown) },
      ),
    /** Every default card offered here back on; the optional ones (in `hidden` too while they're off) and the iPhone's stay as they are. */
    showAll: () => {
      const kept = (hidden: string[]) => hidden.filter((id) => OPTIONAL_CARDS.has(id) || ON_THE_IPHONE.has(id));
      return apply({ hiddenCards: kept(lists.hidden) }, (l) => ({ ...l, hidden: kept(l.hidden) }));
    },
  };
}

/** Your own choices (Profile, and Home's own dialog): saved with PUT /api/settings, then the status reloads. */
export function useOwnCardEditor(settings: Settings, refresh: () => void) {
  return useCardEditor(cardListsOf(settings), async (body) => {
    const next = await sendJson<Status>('PUT', '/settings', body);
    refresh();
    return cardListsOf(next.settings);
  });
}
