// The 3D body, with a point where each reading is taken or comes from. Drag it sideways, or use the arrow keys, to
// turn it; choosing a point turns and leans in to it. It breathes at the person's own rate and its heart beats at
// theirs; with the heart or the wrist chosen, the beat travels down the arm, which is what a watch reads.
import { type MouseEvent, type PointerEvent, useEffect, useRef, useState } from 'react';
import type { FigureVariant, Settings } from '../../shared/types.ts';
import type { Tone } from '../ui/ui.tsx';
import { type BodyMesh, type Glow, type Paint, type Spot, type Vec3, type View, createScene, place, readBody } from './scene.ts';
import './body.css';

export type SpotName = 'head' | 'heart' | 'lungLeft' | 'lungRight' | 'shoulder' | 'upperArm' | 'elbow' | 'wrist' | 'otherWrist' | 'thigh' | 'foot' | 'otherFoot';
export type BodyPoint = {
  id: string;
  /** Without a place of its own (a score made from several readings) it has no point, and lights up `from`. */
  spot?: SpotName;
  from?: SpotName[];
  label: string;
  /** What it reads now, beside its label. */
  note?: string;
  tone?: Tone;
};

/** Which body to draw: the one chosen in Profile, or else the one that goes with how the person describes themselves. */
export const figureOf = (s: Settings | undefined): FigureVariant => s?.figure ?? (s?.gender === 'woman' ? 'woman' : 'man');
/** Whether to draw a body at all: not for someone who chose just the numbers. */
export const showsBody = (s: Settings | undefined) => s?.perspective !== 'stats';

const files = new Map<string, Promise<BodyMesh>>();
/** Each body is downloaded once, however many pages show it. A download that failed can be tried again. */
function load(variant: FigureVariant) {
  let file = files.get(variant);
  if (!file) {
    file = fetch(`/body/${variant}.glb`).then(async (r) => {
      if (!r.ok) throw new Error('body');
      return readBody(await r.arrayBuffer());
    });
    file.catch(() => files.delete(variant));
    files.set(variant, file);
  }
  return file;
}

/** A design token as the shader wants it. The browser resolves it, so light and dark follow the page. */
function tokenOf(el: HTMLElement, token: string): Vec3 {
  el.style.color = `var(${token})`;
  const [r, g, b] = getComputedStyle(el).color.match(/[\d.]+/g)!.map(Number);
  el.style.color = '';
  return [r / 255, g / 255, b / 255];
}

const mix = (a: number, b: number, t: number) => a + (b - a) * t;
const mix3 = (a: Vec3, b: Vec3, t: number): Vec3 => [mix(a[0], b[0], t), mix(a[1], b[1], t), mix(a[2], b[2], t)];

/** The whole body, or its upper or lower part turned so the spot faces you: close enough to see, never so close that it stops being a person. */
function viewOf(body: BodyMesh, spot: Spot | undefined, aspect: number): View {
  const tall = body.mid[1] + body.half;
  const whole: View = { yaw: 0, pitch: 0.04, look: [0, tall * 0.5, 0], span: Math.max(tall * 1.1, (tall * 0.56) / aspect) };
  if (!spot) return whole;
  const span = Math.max(tall * 0.7, 0.7 / aspect);
  const y = span > tall ? whole.look[1] : spot.at[1] > tall * 0.44 ? tall * 1.05 - span / 2 : span / 2 - tall * 0.07;
  return { yaw: Math.atan2(-spot.facing[0], spot.facing[2]) * 0.8, pitch: 0.06, look: [spot.at[0] * 0.5, y, spot.at[2] * 0.5], span };
}

/** One heartbeat, from 0 to 1 and back: a strong beat and the softer one after it. */
const beatAt = (t: number) => Math.exp(-(((t - 0.06) / 0.06) ** 2)) + 0.45 * Math.exp(-(((t - 0.3) / 0.07) ** 2));
/** What moves together: both lungs for a breath, one foot and then the other for a step. */
const TOGETHER: Partial<Record<SpotName, SpotName[]>> = { lungLeft: ['lungLeft', 'lungRight'], foot: ['foot', 'otherFoot'] };

/** One breath: in over two fifths of it, out over the rest. */
const breathAt = (t: number) => (t < 0.4 ? 0.5 - 0.5 * Math.cos((t / 0.4) * Math.PI) : 0.5 + 0.5 * Math.cos(((t - 0.4) / 0.6) * Math.PI));

export function BodyMap({
  variant,
  points,
  chosen = null,
  lit = null,
  onChoose,
  onPoint,
  bpm = 60,
  breaths = 14,
  onPlace,
}: {
  variant: FigureVariant;
  points: BodyPoint[];
  chosen?: string | null;
  /** The point whose reading is pointed at elsewhere on the page. */
  lit?: string | null;
  /** Left out for a body with no points, as a preview. */
  onChoose?: (id: string) => void;
  onPoint?: (id: string | null) => void;
  /** Beats and breaths a minute. */
  bpm?: number;
  breaths?: number;
  /**
   * For a page with a label of its own for each point: where the point is now in pixels, and how much of it can be
   * seen (0 behind the body, null outside the picture). Its labels are the buttons then; the points are for the mouse.
   */
  onPlace?: (id: string, x: number, y: number, seen: number | null) => void;
}) {
  const host = useRef<HTMLDivElement>(null);
  const buttons = useRef(new Map<string, HTMLButtonElement>());
  // What the drawing loop reads: always the latest, without starting it again.
  const now = useRef({ points, chosen, lit, bpm, breaths, onPlace });
  now.current = { points, chosen, lit, bpm, breaths, onPlace };
  /** How far the person has turned it from the view chosen for them, and whether it needs drawing again. */
  const turn = useRef({ by: 0, dirty: true });
  const [state, setState] = useState<'loading' | 'ready' | 'none'>('loading');
  const [lost, setLost] = useState(0);

  // Choosing a point turns to it; pointing at one, or new readings, leaves the body as the person turned it.
  useEffect(() => {
    turn.current = { by: 0, dirty: true };
  }, [chosen]);
  useEffect(() => {
    turn.current.dirty = true;
  }, [lit, points, bpm, breaths]);

  useEffect(() => {
    const el = host.current;
    if (!el) return;
    const canvas = document.createElement('canvas');
    canvas.setAttribute('aria-hidden', 'true');
    el.prepend(canvas);
    const still = matchMedia('(prefers-reduced-motion: reduce)');
    const dark = matchMedia('(prefers-color-scheme: dark)');
    let stop = () => {};
    let gone = false;

    load(variant).then(
      (body) => {
        if (gone) return;
        const scene = createScene(canvas, body);
        if (!scene) return setState('none');
        let paint: Paint;
        let tones: Record<'good' | Tone, Vec3>;
        const colors = () => {
          paint = { light: tokenOf(canvas, '--body-light'), shade: tokenOf(canvas, '--body-shade'), rim: tokenOf(canvas, '--body-rim'), line: [0, 0, 0], fill: 1, lines: 0, gap: 1, fade: [-1, -0.9] };
          tones = { good: tokenOf(canvas, '--accent'), quiet: tokenOf(canvas, '--mark'), watch: tokenOf(canvas, '--watch'), error: tokenOf(canvas, '--error') };
          turn.current.dirty = true;
        };
        colors();
        dark.addEventListener('change', colors);

        let aspect = 1;
        let width = 0;
        let height = 0;
        /** How wide each label is on one line, measured once for each size of the picture. */
        const widths = new Map<string, number>();
        const size = new ResizeObserver(([entry]) => {
          ({ width, height } = entry.contentRect);
          const sharp = Math.min(devicePixelRatio || 1, 2);
          canvas.width = Math.max(1, Math.round(width * sharp));
          canvas.height = Math.max(1, Math.round(height * sharp));
          aspect = canvas.width / canvas.height;
          widths.clear();
          turn.current.dirty = true;
        });
        size.observe(el);
        let seen = true;
        const sight = new IntersectionObserver(([entry]) => {
          seen = entry.isIntersecting;
        });
        sight.observe(el);

        const { spots } = body;
        const tall = body.mid[1] + body.half;
        // The way a beat goes from the heart to where a watch sits.
        const arm = (['heart', 'shoulder', 'elbow', 'wrist'] as const).map((n) => spots[n].at);
        // It arrives turned a little and settles, once.
        let view: View = { ...viewOf(body, undefined, 0.5), yaw: still.matches ? 0 : -0.7 };
        let last = performance.now();
        let beat = 0;
        let breath = 0;
        let frame = requestAnimationFrame(function tick(time) {
          frame = requestAnimationFrame(tick);
          if (!seen || document.hidden) return void (last = time);
          const seconds = Math.min(0.1, (time - last) / 1000);
          const { points, chosen, lit, bpm, breaths, onPlace } = now.current;
          const spotOf = (id: string | null) => points.find((p) => p.id === id)?.spot;
          const target = viewOf(body, spots[spotOf(chosen) ?? ''], aspect);
          target.yaw += turn.current.by;
          // Leaned in, the body goes on past the picture: that edge fades out rather than cutting it off.
          const near = target.span > tall ? '' : target.look[1] > tall / 2 ? 'upper' : 'lower';
          if (el.dataset.near !== near) el.dataset.near = near;
          const left = Math.abs(target.yaw - view.yaw) + Math.abs(target.span - view.span) + Math.hypot(...target.look.map((v, i) => v - view.look[i]));
          const moving = left > 0.0005;
          // Breathing alone needs half the frames; without motion, only a change draws at all.
          if (!moving && !turn.current.dirty && (still.matches || time - last < 30)) return;
          last = time;
          turn.current.dirty = false;
          const t = still.matches ? 1 : 1 - Math.exp(-seconds * 5.5);
          view = { yaw: mix(view.yaw, target.yaw, t), pitch: mix(view.pitch, target.pitch, t), look: mix3(view.look, target.look, t), span: mix(view.span, target.span, t) };
          if (!still.matches) {
            beat = (beat + (seconds * bpm) / 60) % 1;
            breath = (breath + (seconds * breaths) / 60) % 1;
          }

          const glows: Glow[] = [];
          const on = points.find((p) => p.id === (lit ?? chosen));
          const heart = points.find((p) => p.spot === 'heart');
          if (heart) glows.push({ at: spots.heart.at, color: tones[heart.tone ?? 'good'], size: 0.075, strength: 0.28 + (still.matches ? 0.2 : 0.42 * beatAt(beat)) });
          // Lit the way it's measured: the lungs and a sleeper's head with each breath, the feet by turns, the rest steadily.
          const parts = on ? (on.from ?? TOGETHER[on.spot!] ?? [on.spot!]) : [];
          for (const spot of parts) {
            if (spot === 'heart') continue;
            const swell = still.matches || on!.from ? 0.6 : /lung|head/.test(spot) ? breathAt(breath) : on!.spot === 'foot' ? Math.sin(time / 260 + (spot === 'foot' ? 0 : Math.PI)) * 0.5 + 0.5 : 0.7;
            glows.push({ at: spots[spot].at, color: tones[on!.tone ?? 'good'], size: 0.07, strength: 0.2 + 0.6 * swell });
          }
          if (!still.matches && (on?.spot === 'heart' || on?.spot === 'wrist') && beat < 0.6) {
            const along = (beat / 0.6) * (arm.length - 1);
            const leg = Math.min(arm.length - 2, Math.floor(along));
            glows.push({ at: mix3(arm[leg], arm[leg + 1], along - leg), color: tones[heart?.tone ?? 'good'], size: 0.045, strength: 0.75 * Math.sin((beat / 0.6) * Math.PI) });
          }
          scene.draw(view, paint, still.matches ? 0 : 0.007 * breathAt(breath), glows);

          for (const p of points) {
            const button = buttons.current.get(p.id);
            if (!button || !p.spot) continue;
            const at = place(view, spots[p.spot], aspect);
            button.style.left = `${at.x * 100}%`;
            button.style.top = `${at.y * 100}%`;
            // A point behind the body, or out of the picture once it leans in, isn't there to press or to tab to.
            const inside = at.x > 0.01 && at.x < 0.99 && at.y > 0.01 && at.y < 0.99;
            const shown = inside ? Math.min(1, Math.max(0, (at.facing + 0.25) / 0.3)) : 0;
            button.style.opacity = String(shown);
            button.style.visibility = shown < 0.3 ? 'hidden' : '';
            onPlace?.(p.id, at.x * width, at.y * height, inside ? shown : null);
            const name = button.lastElementChild as HTMLElement;
            const words = name.textContent!;
            if (!widths.has(words)) {
              name.style.maxWidth = '';
              widths.set(words, name.offsetWidth);
            }
            // On the left where it doesn't fit on the right and there's more room; on more than one line where it fits on neither.
            const x = at.x * width;
            const left = x > width / 2 && widths.get(words)! > width - x - 18;
            button.dataset.side = left ? 'left' : 'right';
            name.style.maxWidth = `${(left ? x : width - x) - 18}px`;
          }
        });
        canvas.addEventListener('webglcontextlost', () => !gone && setLost((n) => n + 1));
        setState('ready');
        stop = () => {
          cancelAnimationFrame(frame);
          dark.removeEventListener('change', colors);
          size.disconnect();
          sight.disconnect();
          scene.dispose();
        };
      },
      () => !gone && setState('none'),
    );
    return () => {
      gone = true;
      stop();
      canvas.remove();
    };
  }, [variant, lost]);

  /** Points can lie closer together than a fingertip, so the one meant is the nearest, not the one on top. A key press has no place. */
  const meant = (e: MouseEvent, own: string) => {
    if (!e.detail && e.type === 'click') return own;
    const away = (b: HTMLElement) => {
      const { left, top, width, height } = b.getBoundingClientRect();
      return b.style.visibility === 'hidden' ? Infinity : Math.hypot(e.clientX - left - width / 2, e.clientY - top - height / 2);
    };
    return [...buttons.current].reduce((a, b) => (away(b[1]) < away(a[1]) ? b : a))[0];
  };

  // Sideways only: a phone still scrolls the page through it (touch-action).
  const drag = useRef<{ x: number; by: number } | null>(null);
  const onPointerDown = (e: PointerEvent<HTMLDivElement>) => {
    if ((e.target as Element).closest('button')) return;
    drag.current = { x: e.clientX, by: turn.current.by };
    e.currentTarget.setPointerCapture(e.pointerId);
  };
  const onPointerMove = (e: PointerEvent) => {
    if (drag.current) turn.current.by = drag.current.by + (e.clientX - drag.current.x) * 0.011;
  };
  const release = () => {
    drag.current = null;
  };

  if (state === 'none') return <p className="body-none quiet">This browser can't draw the 3D body.{points.length > 0 && ' Every reading is listed beside it.'}</p>;
  return (
    <div
      ref={host}
      className="body-map"
      data-ready={state === 'ready' || undefined}
      role="group"
      aria-label="Body. Use the left and right arrow keys to turn it."
      tabIndex={0}
      onPointerDown={onPointerDown}
      onPointerMove={onPointerMove}
      onPointerUp={release}
      onPointerCancel={release}
      onKeyDown={(e) => {
        if (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight') return;
        e.preventDefault();
        // From a point too, which may be about to turn away.
        e.currentTarget.focus();
        turn.current.by += e.key === 'ArrowLeft' ? -0.4 : 0.4;
      }}
    >
      {points.filter((p) => p.spot).map((p) => (
        <button
          key={p.id}
          ref={(b) => {
            if (b) buttons.current.set(p.id, b);
            else buttons.current.delete(p.id);
          }}
          type="button"
          className="body-point"
          data-tone={p.tone}
          data-lit={p.id === (lit ?? chosen) || undefined}
          tabIndex={onPlace && -1}
          aria-hidden={onPlace && true}
          onClick={(e) => onChoose?.(meant(e, p.id))}
          onPointerMove={(e) => onPoint?.(meant(e, p.id))}
          onPointerLeave={() => onPoint?.(null)}
          onFocus={() => onPoint?.(p.id)}
          onBlur={() => onPoint?.(null)}
        >
          <i className="dot" data-tone={p.tone ?? 'good'} />
          <span>
            {p.label} {p.note && <small>{p.note}</small>}
          </span>
        </button>
      ))}
    </div>
  );
}
