// The full-screen frame of the way in: sign-in, an invite's "Create your account" and the first-run steps share it, so
// joining reads as one flow. The healthOS mark sits where the sidebar has it, with an optional button top right (Sign
// out, Close). No sidebar: none of these pages is inside the dashboard yet.
import type { ReactNode } from 'react';
import '../styles/onboarding.css';
import { Logo } from './shell/Logo.tsx';

export function WelcomeShell({ end, children }: { end?: ReactNode; children: ReactNode }) {
  return (
    <>
      <header className="welcome-top line">
        <span className="brand">
          <Logo />
          healthOS
        </span>
        {end && <div className="push">{end}</div>}
      </header>
      {children}
    </>
  );
}
