// First run: three steps a new account goes through once, full screen, before the dashboard. Settings.onboarding is the
// step it's on and each Continue or Skip saves it, so a refresh resumes there. #/welcome runs the same steps again,
// prefilled and without the onboarding marker, and goes back to where it was opened. Nothing on the server waits for
// it: the API and the iPhone app work the same before, during and after.
import { useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react';
import { PEER_MIN_AGE, PEER_MIN_DAYS, PEER_MIN_OTHERS, PEER_WINDOW_DAYS } from '../../shared/peers.ts';
import type { FigureVariant, Gender, OnboardingStep, Status } from '../../shared/types.ts';
import { BodyMap } from '../body/BodyMap.tsx';
import { Icon } from '../components/Icon.tsx';
import { WelcomeShell } from '../components/WelcomeShell.tsx';
import { href, notifyDataChanged, sendJson, signOut } from '../lib.ts';
import { Field, Problem, Segmented, SwitchRow, useAction } from '../ui/ui.tsx';
import { type Answers, type Mode, answersFrom, canJoinPeers, choosesFigure, figureOf, forwardSave, parseAge, startStep, stepsLeft } from './onboardingFlow.ts';

const STEPS: { label: string; title: string; lede: string }[] = [
  { label: 'Your figure', title: 'How would you like to see yourself?', lede: 'This is what Home and Body show. You can change it anytime in Profile.' },
  { label: 'About you', title: 'A little about you', lede: 'You can change these anytime in Profile.' },
  { label: 'Comparisons', title: 'Compare with people your age', lede: "Taking part is up to you. It's off until you turn it on." },
];

/** Back to the page that opened the steps, or to Profile when they were opened from a link. */
function leave() {
  if (window.navigation?.canGoBack) history.back();
  else location.hash = href('profile');
}

export function Onboarding({ status, reload, signedIn, mode, arrived }: { status: Status; reload: () => void; signedIn: boolean; mode: Mode; arrived?: boolean }) {
  const [step, setStep] = useState<OnboardingStep>(() => startStep(status.settings, mode));
  // The furthest step reached: every one up to it opens again. Editing has every answer already.
  const [furthest, setFurthest] = useState<OnboardingStep>(mode === 'edit' ? 3 : step);
  const [saved, setSaved] = useState(status.settings);
  const [answers, setAnswers] = useState<Answers>(() => answersFrom(saved));
  const [ageError, setAgeError] = useState(false);
  // Finished: the button stays busy until the dashboard replaces this page.
  const [done, setDone] = useState(false);
  const { busy, error, run, setError } = useAction();
  const heading = useRef<HTMLHeadingElement>(null);
  const ageInput = useRef<HTMLInputElement>(null);
  // Sent back to step 2 for its age: the field gets focus once it's there, not the heading.
  const focusAge = useRef(false);
  const shown = useRef(arrived ? null : step);
  const { title, lede } = STEPS[step - 1];
  const next = step < 3 ? ((step + 1) as OnboardingStep) : null;
  const set = (patch: Partial<Answers>) => setAnswers((a) => ({ ...a, ...patch }));

  // A new step is announced and starts at its top: focus moves to its heading (not on the first render, unless they just signed in).
  useEffect(() => {
    if (shown.current === step) return;
    shown.current = step;
    window.scrollTo({ top: 0 });
    if (focusAge.current) {
      focusAge.current = false;
      ageInput.current?.focus();
    } else heading.current?.focus();
  }, [step]);

  /** Saves, then opens `to`, or finishes when there's no step left. */
  const save = (body: Record<string, unknown>, to: OnboardingStep | null, then: Partial<Answers> = {}) =>
    run(async () => {
      const { settings } = await sendJson<Status>('PUT', '/settings', body);
      setSaved(settings);
      set(then);
      if (to) {
        setStep(to);
        return setFurthest((f) => (to > f ? to : f));
      }
      setDone(true);
      // A new account lands on Home, whatever address it signed up on.
      if (mode === 'edit') leave();
      else location.hash = href('home');
      reload();
      notifyDataChanged();
    });

  /**
   * Going back keeps what's chosen here (saved when the person moves forward again); going forward saves every step it
   * leaves behind in one go, so one opened from the line at the top still saves step 2's answers. With an age that can't
   * be read, or one that was saved and is now empty, it gets no further than step 2, which asks for it.
   */
  function go(to: OnboardingStep | null) {
    setError(null);
    if (to && to < step) return setStep(to);
    if (stepsLeft(step, to).includes(2) && parseAge(answers.age) === null && (answers.age || saved.age != null)) {
      setAgeError(true);
      if (step === 2) return ageInput.current?.focus();
      focusAge.current = true;
      to = 2;
    }
    void save(forwardSave(step, answers, mode, to), to);
  }

  /** On without saving this step: what was chosen on it goes back to what's saved. */
  function skip() {
    setAgeError(false);
    const { perspective, gender, figure, age, peer } = answersFrom(saved);
    void save({ onboarding: next }, next, step === 1 ? { perspective } : step === 2 ? { gender, figure, age } : { peer });
  }

  function onAge(text: string) {
    const age = text.replace(/\D/g, '').slice(0, 3);
    const n = parseAge(age);
    if (n !== null || (!age && saved.age == null)) setAgeError(false);
    // Under 18, taking part is off: the switch on the next step starts off if the age goes back up.
    set(n !== null && n < PEER_MIN_AGE ? { age, peer: false } : { age });
  }

  const waiting = busy || done;
  return (
    <WelcomeShell
      end={
        mode === 'edit' ? (
          <button type="button" className="btn btn-plain" onClick={leave}>
            Close
          </button>
        ) : (
          signedIn && (
            <button type="button" className="btn btn-plain" onClick={signOut}>
              Sign out
            </button>
          )
        )
      }
    >
      <div className="first-run" data-step={step}>
        <nav aria-label="Steps">
          <ol>
            {STEPS.map(({ label }, i) => {
              const n = (i + 1) as OnboardingStep;
              return (
                <li key={n}>
                  {n !== step && n <= furthest ? (
                    <button type="button" data-reached onClick={() => go(n)} disabled={waiting}>
                      {label}
                    </button>
                  ) : (
                    <span data-reached={n === step || undefined} aria-current={n === step ? 'step' : undefined}>
                      {label}
                    </span>
                  )}
                </li>
              );
            })}
          </ol>
        </nav>

        <form
          className="panel"
          aria-labelledby="step-title"
          noValidate
          onSubmit={(e: FormEvent) => {
            e.preventDefault();
            if (!waiting) go(next);
          }}
        >
          <h1 id="step-title" ref={heading} tabIndex={-1}>
            {title}
          </h1>
          <p className="quiet">{lede}</p>

          {step === 1 && (
            <>
              <div className="choices" role="group" aria-labelledby="step-title">
                <Choice on={answers.perspective !== 'stats'} onChoose={() => set({ perspective: saved.perspective === 'digital' ? 'digital' : 'portrait' })}>
                  <Icon name="person-standing" />
                  <span>
                    3D body
                    <small>Your readings where they're taken</small>
                  </span>
                </Choice>
                <Choice on={answers.perspective === 'stats'} onChoose={() => set({ perspective: 'stats' })}>
                  <Icon name="table" />
                  <span>
                    Numbers only
                    <small>Your readings as a list</small>
                  </span>
                </Choice>
              </div>
              <p className="hint">You can add a photo later, in Profile. It becomes your picture in the app.</p>
            </>
          )}
          {step === 2 && (
            <>
              <div className="field" role="group" aria-labelledby="gender-label" aria-describedby="gender-note">
                <span id="gender-label">How do you describe yourself?</span>
                <div className="choices two-up">
                  {GENDERS.map(({ id, label }) => (
                    <Choice key={id} on={answers.gender === id} onChoose={() => set({ gender: id })}>
                      {label}
                    </Choice>
                  ))}
                </div>
                <small id="gender-note">Used for your profile and to pick the body you see. It never changes a reading.</small>
              </div>
              {choosesFigure(answers.gender) && answers.perspective !== 'stats' && (
                <div className="line">
                  <span>Show me as</span>
                  <Segmented<FigureVariant>
                    label="Show me as"
                    value={figureOf(answers)}
                    onChange={(figure) => set({ figure })}
                    options={[
                      { value: 'woman', label: 'Woman' },
                      { value: 'man', label: 'Man' },
                    ]}
                  />
                </div>
              )}
              <Field
                label="Your age"
                hint={`${saved.age == null ? 'You can leave this empty. ' : ''}It's kept private, and only people aged ${PEER_MIN_AGE} and over can compare with people their age.`}
                error={ageError && 'Enter your age in whole years.'}
              >
                <input ref={ageInput} inputMode="numeric" pattern="[0-9]*" maxLength={3} autoComplete="off" value={answers.age} onChange={(e) => onAge(e.target.value)} aria-invalid={ageError || undefined} />
              </Field>
            </>
          )}
          {step === 3 && <Comparisons answers={answers} onJoin={(peer) => set({ peer })} />}

          <Problem>{error}</Problem>
          <div className="line">
            <button type="submit" className="btn btn-primary" disabled={waiting}>
              {waiting ? 'Saving…' : next ? 'Continue' : mode === 'edit' ? 'Save changes' : 'Finish'}
            </button>
            {step > 1 && (
              <button type="button" className="btn btn-plain" onClick={() => go((step - 1) as OnboardingStep)} disabled={waiting}>
                Back
              </button>
            )}
            {mode === 'new' && (
              <button type="button" className="btn btn-plain push" onClick={skip} disabled={waiting}>
                Skip
              </button>
            )}
          </div>
        </form>

        <div className="first-run-figure">{answers.perspective === 'stats' ? <Example /> : <BodyMap variant={figureOf(answers)} points={[]} />}</div>
      </div>
    </WelcomeShell>
  );
}

const GENDERS: { id: Gender; label: string }[] = [
  { id: 'woman', label: 'Woman' },
  { id: 'man', label: 'Man' },
  { id: 'nonbinary', label: 'Non-binary' },
  { id: 'unsaid', label: 'Prefer not to say' },
];

const Choice = ({ on, onChoose, children }: { on: boolean; onChoose: () => void; children: ReactNode }) => (
  <button type="button" className="choice" aria-pressed={on} onClick={onChoose}>
    {children}
  </button>
);

/** What "Numbers only" looks like, with made-up readings. */
const Example = () => (
  <div className="panel">
    <p className="small quiet">An example, not your readings</p>
    <dl className="rows">
      {[
        ['Sleep', '7 h 42 min'],
        ['Resting heart rate', '58 bpm'],
        ['Steps', '8,214'],
      ].map(([name, value]) => (
        <div key={name} className="row">
          <dt className="row-text">{name}</dt>
          <dd className="row-value strong">{value}</dd>
        </div>
      ))}
    </dl>
  </div>
);

function Comparisons({ answers, onJoin }: { answers: Answers; onJoin: (on: boolean) => void }) {
  const age = parseAge(answers.age);
  const adult = canJoinPeers(age);
  return (
    <>
      <p>
        Compare {PEER_WINDOW_DAYS}-day averages within your age group, using the same measurement and source. In comparisons, your name, photo and individual readings
        are never shown to anyone else: others see only group figures.
      </p>
      <div className="rows">
        {/* Off until the person turns it on: sharing in a comparison is their choice, never a default. */}
        <SwitchRow
          title="Compare me with people my age"
          note={
            <>
              {!adult && <b>{age === null ? 'Add your age on step 2 to take part.' : `This is for people aged ${PEER_MIN_AGE} and over.`} </b>}
              Your {PEER_WINDOW_DAYS}-day averages count toward the group's median and quartiles. Results need at least {PEER_MIN_OTHERS} other participating people and{' '}
              {PEER_MIN_DAYS} recorded days per person. You can leave anytime in Profile.
            </>
          }
          checked={adult && answers.peer}
          disabled={!adult}
          onChange={onJoin}
        />
      </div>
      <p className="hint">
        You see which quarter of this healthOS group your average sits in. Sitting higher in the group does not necessarily mean better health. No public profiles or
        global health scores.
      </p>
    </>
  );
}
