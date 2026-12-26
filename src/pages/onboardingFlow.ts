// The rules behind "Make this space yours" (Onboarding.tsx), kept apart from the page so they can be tested without a
// browser: where a person starts, and what each step saves.
import { PEER_MIN_AGE } from '../../shared/peers.ts';
import type { FigureVariant, Gender, OnboardingStep, Perspective, Settings } from '../../shared/types.ts';

export type Mode = 'new' | 'edit';
/** Everything the three steps ask, held by the page while the person moves between them. */
export type Answers = { perspective: Perspective; gender: Gender | null; figure: FigureVariant | null; age: string; peer: boolean };

/** A new account resumes at the step it reached (a refresh keeps its place); editing always starts at the first. */
export function startStep(s: Pick<Settings, 'onboarding'>, mode: Mode): OnboardingStep {
  if (mode === 'edit') return 1;
  const step = s.onboarding ?? 1;
  return step === 2 || step === 3 ? step : 1;
}

/** What the steps show first: the person's settings as they are (a new account has the server's defaults). */
export const answersFrom = (s: Settings): Answers => ({
  perspective: s.perspective ?? 'portrait',
  gender: s.gender ?? null,
  figure: s.figure ?? null,
  age: s.age != null ? String(s.age) : '',
  peer: Boolean(s.peerComparison),
});

/** The age as typed, when it's a whole number of years the server takes (1–120); otherwise null. */
export function parseAge(text: string): number | null {
  const t = text.trim();
  if (!/^\d{1,3}$/.test(t)) return null;
  const n = Number(t);
  return n >= 1 && n <= 120 ? n : null;
}

export const canJoinPeers = (age: number | null) => age !== null && age >= PEER_MIN_AGE;

/** Woman and Man show their own digital human; anyone else picks one (the man until they do). */
export const choosesFigure = (g: Gender | null) => g === 'nonbinary' || g === 'unsaid';
export const figureOf = (a: Pick<Answers, 'gender' | 'figure'>): FigureVariant =>
  a.gender === 'woman' || a.gender === 'man' ? a.gender : (a.figure ?? 'man');

/**
 * PUT /api/settings for leaving a step forward: that step's answers and, for a new account, the step it moves on to
 * (null finishes). Editing from Profile never touches the onboarding marker.
 */
export function stepSave(step: OnboardingStep, a: Answers, mode: Mode, to: OnboardingStep | null): Record<string, unknown> {
  const body: Record<string, unknown> = {};
  if (step === 1) body.perspective = a.perspective;
  if (step === 2) {
    // Woman and Man follow their gender, so a figure picked for another answer earlier doesn't stick. No answer
    // leaves both as they are.
    if (a.gender) {
      body.gender = a.gender;
      body.figure = choosesFigure(a.gender) ? a.figure : null;
    }
    // The page asks again for an age it can't read. One left empty isn't sent: a null would delete the one that's saved.
    const age = parseAge(a.age);
    if (age !== null) body.age = age;
  }
  // Only ever on with an adult age: someone who went back and changed it never sends a switch the server refuses.
  if (step === 3) body.peerComparison = a.peer && canJoinPeers(parseAge(a.age));
  if (mode === 'new') body.onboarding = to;
  return body;
}

/** The steps a move forward leaves behind: from the one open up to the one it opens (all of them, to finish). */
export function stepsLeft(from: OnboardingStep, to: OnboardingStep | null): OnboardingStep[] {
  const steps: OnboardingStep[] = [];
  for (let k = from; k < (to ?? 4); k++) steps.push(k as OnboardingStep);
  return steps;
}

/**
 * The one PUT for moving forward, by Continue or a step tab: every step left behind, merged. A tab can jump past a step
 * whose answers were changed and not saved (Back saves nothing), and they'd be lost, or a stale age would switch peer
 * comparisons off. The page checks the age first whenever step 2 is among them.
 */
export function forwardSave(from: OnboardingStep, a: Answers, mode: Mode, to: OnboardingStep | null): Record<string, unknown> {
  return Object.assign({}, ...stepsLeft(from, to).map((k) => stepSave(k, a, mode, to)));
}
