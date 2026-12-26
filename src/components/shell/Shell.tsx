// What's around every page. On a computer, a sidebar with the menu and your account; on a phone, a tab bar whose More
// holds the rest. Above the page, one bar: its title, the day it shows, and search.
import type { ReactNode } from 'react';
import type { Page, Status } from '../../../shared/types.ts';
import { href, signOut } from '../../lib.ts';
import { DayNav } from '../../ui/ui.tsx';
import { Icon, type IconName } from '../Icon.tsx';
import { openSearch } from '../Search.tsx';
import { AvatarFace } from './Avatar.tsx';
import { Logo } from './Logo.tsx';
import { MenuButton } from './Menu.tsx';
import { type NavItem, PAGE_TITLE, TAB_PAGES } from './nav.ts';

export type Account = { status: Status | undefined; signedIn: boolean; isAdmin: boolean };

const MenuLink = ({ to, icon, children, ...rest }: { to: string; icon: IconName; children: ReactNode; 'aria-current'?: 'page'; target?: string; rel?: string }) => (
  <a role="menuitem" tabIndex={-1} className="menu-item" href={to} {...rest}>
    <Icon name={icon} />
    {children}
  </a>
);

/** Yours rather than the app's: Profile, Integrations, Admin for admins, the privacy page, and signing out. */
function AccountItems({ signedIn, isAdmin }: Account) {
  return (
    <>
      <MenuLink to={href('profile')} icon="person-standing">
        Profile
      </MenuLink>
      <MenuLink to={href('integrations')} icon="link">
        Integrations
      </MenuLink>
      {isAdmin && (
        <MenuLink to={href('admin')} icon="users">
          Admin
        </MenuLink>
      )}
      <MenuLink to="/privacy.html" icon="shield" target="_blank" rel="noopener">
        Privacy
      </MenuLink>
      {signedIn && (
        <button role="menuitem" tabIndex={-1} type="button" className="menu-item" onClick={signOut}>
          <Icon name="log-out" />
          Sign out
        </button>
      )}
    </>
  );
}

const current = (n: NavItem, page: Page) => (n.page === page ? ('page' as const) : undefined);

function Sidebar({ page, nav, account }: { page: Page; nav: NavItem[]; account: Account }) {
  return (
    <aside className="side">
      <div className="side-in">
        <a className="brand" href={href('home')}>
          <Logo />
          healthOS
        </a>
        <nav aria-label="Main">
          {nav.map((n) => (
            <a key={n.page} className="nav-item" href={href(n.page)} aria-current={current(n, page)}>
              <Icon name={n.icon} />
              {PAGE_TITLE[n.page]}
            </a>
          ))}
        </nav>
        <MenuButton id="account" className="who" label="Your account" placement="up" menu={<AccountItems {...account} />}>
          <span className="avatar">
            <AvatarFace status={account.status} />
          </span>
          {account.status?.settings.name?.trim() || account.status?.user.name || 'You'}
          <Icon name="chevron-up" size={16} />
        </MenuButton>
      </div>
    </aside>
  );
}

function TabBar({ page, nav, account }: { page: Page; nav: NavItem[]; account: Account }) {
  const more = nav.filter((n) => !TAB_PAGES.includes(n.page));
  return (
    <nav className="tabbar" aria-label="Main">
      {nav
        .filter((n) => TAB_PAGES.includes(n.page))
        .map((n) => (
          <a key={n.page} className="tab" href={href(n.page)} aria-current={current(n, page)}>
            <Icon name={n.icon} size={22} />
            {PAGE_TITLE[n.page]}
          </a>
        ))}
      <MenuButton
        id="more"
        className={TAB_PAGES.includes(page) ? 'tab' : 'tab is-on'}
        label="More pages"
        placement="up"
        menu={
          <>
            {more.map((n) => (
              <MenuLink key={n.page} to={href(n.page)} icon={n.icon} aria-current={current(n, page)}>
                {PAGE_TITLE[n.page]}
              </MenuLink>
            ))}
            <hr />
            <AccountItems {...account} />
          </>
        }
      >
        <Icon name="more-horizontal" size={22} />
        More
      </MenuButton>
    </nav>
  );
}

/** `dated`: the page follows the shared day, which the bar's arrows change. */
export function Shell({ page, nav, account, dated, date, setDate, children }: { page: Page; nav: NavItem[]; account: Account; dated: boolean; date: string | null; setDate: (d: string | null) => void; children: ReactNode }) {
  return (
    <div className="app">
      <Sidebar page={page} nav={nav} account={account} />
      <main className="main">
        <div className="main-in">
          <header className="bar">
            {/* Home opens with the day, and the sentence about it is the title you see. */}
            <h1 tabIndex={-1} className={page === 'home' ? 'sr-only' : undefined}>{PAGE_TITLE[page]}</h1>
            {dated && <DayNav date={date} setDate={setDate} long={page === 'home'} />}
            {account.status?.demo && (
              <div className="bar-demo">
                <a className="chip" data-tone="quiet" href={href('integrations')}>
                  Demo data
                </a>
              </div>
            )}
            <button type="button" className="icon-btn" onClick={openSearch} aria-label="Search" aria-haspopup="dialog">
              <Icon name="search" />
            </button>
          </header>
          {children}
          <footer className="foot">healthOS shows your own measurements. It doesn't diagnose.</footer>
        </div>
      </main>
      <TabBar page={page} nav={nav} account={account} />
    </div>
  );
}
