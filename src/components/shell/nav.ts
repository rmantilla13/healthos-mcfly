// The app's pages: each one's title (the bar's h1) and the main menu, with Family and Cycle only for people who have
// them. Route ids never change ('labs' is Blood records; 'activity' opens Body and 'settings' opens Profile).
import type { Page } from '../../../shared/types.ts';
import type { IconName } from '../Icon.tsx';

export const PAGE_TITLE: Record<Page, string> = {
  home: 'Home',
  family: 'Family',
  vitals: 'Vitals',
  sleep: 'Sleep',
  activity: 'Body',
  body: 'Body',
  nutrition: 'Nutrition',
  journal: 'Journal',
  labs: 'Blood records',
  cycle: 'Cycle',
  mcfly: 'Ask McFly',
  integrations: 'Integrations',
  profile: 'Profile',
  settings: 'Profile',
  welcome: 'Welcome',
  admin: 'Admin',
};

const NAV: { page: Page; icon: IconName; only?: 'family' | 'cycle' }[] = [
  { page: 'home', icon: 'home' },
  { page: 'family', icon: 'family', only: 'family' },
  { page: 'vitals', icon: 'vitals' },
  { page: 'body', icon: 'body' },
  { page: 'cycle', icon: 'cycle', only: 'cycle' },
  { page: 'sleep', icon: 'sleep' },
  { page: 'nutrition', icon: 'nutrition' },
  { page: 'labs', icon: 'records' },
  { page: 'journal', icon: 'journal' },
  { page: 'mcfly', icon: 'message-square-text' },
];
export type NavItem = (typeof NAV)[number];

export const mainNav = (has: { family: boolean; cycle: boolean }) => NAV.filter((n) => !n.only || has[n.only]);

/** On a phone, the tab bar holds these four; the rest are under More. */
export const TAB_PAGES: Page[] = ['home', 'vitals', 'body', 'nutrition'];

/** Sleep's second tab, by this name or the two it had before. It looks at weeks, so the day picker isn't there. */
export const isOverTime = (params: URLSearchParams) => ['trends', 'stages', 'coaching'].includes(params.get('tab') ?? '');
