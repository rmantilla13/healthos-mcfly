# healthOS for iPhone

The healthOS dashboard as a native SwiftUI app. It also sends your iPhone's Apple Health data to the server automatically, so you don't need the manual `export.zip` import.

## Dashboard

The app reads the same API as the website (`/api/summary`, `/api/trends`, `/api/workouts`, `/api/status`). It shows the same numbers, including WHOOP recovery and strain, which only the server has.

**Layout:** the web's phone layout (`src/components/shell/Shell.tsx`), in `Shell/`.
- **Tabs:** Home, Vitals, Body, Nutrition and More. Each tab keeps its own pages pushed over it.
- **More** (`Shell/MoreScreen.swift`) lists the rest, in the web's order: Family (signed in on a server with accounts, while you share), Cycle (while cycle tracking is on), Sleep, Blood records, Journal, Ask McFly, then the weekly digest, which only the iPhone has. Under them is what's yours: Profile, Integrations, Admin for admins, Privacy (the server's `privacy.html`, shown in the app) and Sign out. Signed out, the sign-in screen covers Home with no tab bar, and its **Change server** is the way to More: it opens Profile there, for the server address, and from there More's other pages ask for sign-in.
- **The page's bar** (`.pageBar()`, `Shell/PageBar.swift`) has its title, Search and, while demo data shows, a chip that opens Integrations. There's no account menu any more: what it held is under More.
- **Pages by the web's ids** (`AppRoute`): every button, card, insight, pattern and flag opens its page with `dashboard.open(_:)`, where the web's phone layout has it. A tab's page opens on its tab, at its top; everything else is pushed under More. The web's old addresses still work: `settings` is Profile and `activity` is Body's Activity tab. Links carry the web's query (`body?tab=activity`, `family?member=<id>`, `profile?connect=openai`). The app's own text links are `healthos://<page>?<query>`; no URL scheme is registered, so only the app's text opens them.
- **`dashboard.tab = .settings`** (Change server) opens Profile under More, as the web's `#/settings` does.
- **Nothing outlives what it showed:** a session that ends without Sign out (a 401), the server unreachable or another server, every pushed page goes except Profile. Sign out goes back to Home with nothing pushed on any tab. A tab whose pages are taken away like this has its navigation built again from nothing. A page opened while signed out (a tapped digest's Insights) stays through the sign-in. A Family member's page goes with the board, Family closes when the server has no board and Cycle when tracking is turned off; with sharing off, More stops listing Family but an open Family page stays and says so.

**Pages**, one bullet each, in the web's order: a page's own work edits only its bullet. Each page is its own file or folder, so building one changes only that.

- **Home** (`Dashboard/TodayScreen.swift`, `Home/`), from `src/pages/Home.tsx`:
  - **The day in a sentence or two**, from where each reading sits against your own usual (`Usual.daySentence`), under the day with previous and next. Pull down to refresh.
  - **Your readings:** each on its own usual range, with the 30 days before as small lines. What's outside your usual comes first; a reading from an earlier day says which day and is never marked. A press opens the metric's sheet. Active energy stands in for strain only without strain, and a temperature shows only on a day it's outside your usual.
  - **The body**, with a point where each reading is taken, green or amber by the same rule. It's not there with "Just the statistics".
  - **Logging:** food (only what was logged and, only while you chose to see every number, its calories), the journal (that something was written, never what) and live heart rate, which only the iPhone has. The cycle's phase follows while tracking is on.
  - **Off until you turn them on** in "Choose what Home shows" (or Profile): strain or active energy, steps, the day's timeline, the week so far and recent insights. Insights the week's own figures already say are left out beside it.
  - **Notices:** "Connect a device" while nothing is connected, the one-time family note, and the summary's heads-ups (only the iPhone shows these).
  - `Home/HomeDay.swift` holds one read of the day (`/api/summary` and `/api/trends?usual=1`); Home asks for the food log, journal and cycle only when it shows them.
- **Family** (`Dashboard/FamilyScreen.swift`; under More, signed in with sharing on), from `src/pages/Family.tsx`: everyone who shares, a line each, against their own usual and never each other's, and a person's page over the board. Only what the server sends for someone who shares.
- **Vitals** (`Vitals/`), from `src/pages/Vitals.tsx`: every nightly reading in a lane of its own over the same days (point at a day in one and it's marked in all), any two against each other, and what else is recorded. A reading hidden on Body is hidden here too.
- **Body** (`Body/`, `Body3D/`), from `src/pages/Body.tsx`, in three tabs:
  - **Explore:** the 3D body as a map of what's measured. Choosing a point turns the body to it and says how it's measured, what can move it and when to talk to a doctor (`Shared/Learn.swift`, the web's `shared/learn.ts`). `body?about=hrv` opens on a point. The body is the web's own model drawn with Metal; with Reduce Motion it doesn't move.
  - **Activity:** the day by the hour, then steps, energy, exercise, strain and workouts over the range. Today's totals are "so far" and never held against a usual.
  - **Measurements:** weight, body fat, lean body mass and cardio fitness, never marked or coloured, and what you added yourself.
- **Cycle** (`Cycle/`, and Home's card in `Dashboard/CycleViews.swift`; only while cycle tracking is on), from `src/pages/Cycle.tsx`: where this cycle is, in words, then its days and estimates and what they rest on, logging, a calendar, and the cycles before. Its data is read for this page only. Every estimate is worded as one, and no day is ever shown as safe.
- **Nutrition** (`Dashboard/NutritionScreen.swift`, `Nutrition/`), from `src/pages/Nutrition.tsx` and `NutritionChat.tsx`, in two tabs. A link's `?tab=` opens one, and `compose=1` opens Log with the keyboard up. Each link applies once (`NutritionLink`).
  - **Off:** what it shows and what stays private, and turning it on by choosing what you want to see (nothing chosen in advance). Nothing is read from Health or kept until then.
  - **Log:** one day, with one field for what you had, typed or spoken, a photo of it, or a barcode's digits (scanned where there's a camera). McFly estimates the amounts, and nothing counts until you've checked them. The food databases are searched on request, or when there's no AI key. Under it: what was logged, what it comes to, and water.
  - **Voice notes** (`Nutrition/VoiceNote.swift`): hold to talk (with VoiceOver, activate to start and again to stop), at most a minute. The words fill the field and are never sent on their own. The recording is AAC in a temporary file for as long as it records, read into memory and deleted before it's sent once to `POST /api/ai/transcribe`; it's never kept. One a crash left behind goes at the next launch, a sign-out or another sign-in. Leaving the page or the app going to the background ends a note.
  - **Photos** are turned upright, shrunk on the phone to 1,280 px on the long edge and re-encoded, which drops the location and other metadata (`PhotoPipeline`), and are sent only for that estimate.
  - **Kept in memory only:** what's typed, the photo and the estimate go with the page when you sign out, someone else signs in, or the server changes.
  - **Over time:** each amount in a lane of its own, then protein, carbs and fat together, which days have anything, patterns worded as associations, and which app counts on days two logged. Every chart also reads as a table.
  - **No judgement:** a day with nothing logged is a gap, never a zero. A target you set is a plain line. No score, no "remaining", no suggested target, nothing marked.
  - **Saved to Apple Health:** see Apple Health sync below.
- **Sleep** (`Sleep/`), from `src/pages/Sleep.tsx`, in two tabs: one night (its hours, stages and heart rate, all from the one device the server picked for it) and nights over time. A night counts on the day you wake up.
- **Journal** (`Journal/`), from `src/pages/Journal.tsx`: a check-in (a few words, and a mood if you like), the moods of the last 90 days, and the earlier check-ins by day, each opened to change or delete. Held in memory for this page only, never kept on disk or logged.
- **Blood records** (`Labs/`), from `src/pages/Labs.tsx`: each marker's latest result on the range its lab printed and how it changed, then every test as printed, and the original reports. Results are typed in, or read by Claude from a report you choose to have read: what's read is a draft, and nothing is saved until you press Save.
- **Ask McFly** (`AI/McFlyPage.swift`, `Dashboard/McFly.swift`), from `src/pages/McFly.tsx`: questions to start with or the conversation (`/api/mcfly/chat`, streamed), and the box to ask in pinned at the bottom, with the questions left today or whose key answers under it. Signed out it asks for sign-in.
  - **Where McFly can't answer** (no assistant on the server, or the admin turned it off): the reason in the web's words, and connecting your own key where the server can store keys.
  - **Your own AI keys** (`AI/AISheets.swift`, opened from Profile's AI tab): the chatbot's (OpenAI, Claude or Gemini on your own key, or healthOS's shared Claude) and OpenAI's (meal photos, descriptions, voice notes and portraits). A key is sent once to `PUT /api/ai/keys/:provider`, for the server to check and store; the phone never keeps, caches or logs it, and shows only its last four characters.
  - The conversation stays in memory only, and is forgotten on sign-out, another person's sign-in or another server; a question still on its way never lands in the next person's. A 401 (the session ended elsewhere) brings up the sign-in screen at once.
  - **In the Simulator only**, for scripted screenshots: `-aiSheet chatbot` or `-aiSheet openai` opens that sheet once signed in, and `-mcflyPreview <state>` (with `-mcflyOpen YES` to open the page) puts a made-up conversation and status in memory.
- **Search** (`Search/`), from `src/components/Search.tsx`: pages, their tabs, where each reading is shown and a few actions, from the magnifying glass on every page. The catalogue holds only places in the app, no data, and what's typed goes nowhere, but into Ask McFly's box when that's what was chosen. Cycle, food logging, Family and Admin are listed only for someone who has them.
- **Profile** (`SettingsScreen.swift`, `Profile/`), from `src/pages/Profile.tsx`, in five tabs: You, What shows, Sharing, AI and Data. `?tab=` opens one, `?tab=show&page=body` that page's parts, and `?connect=openai` or `?connect=chatbot` that key sheet once. What's off stays off and a failed save goes back, saying so. `ProfileTests` checks its words against the web's files.
  - **You:** your figure, about you (name, age and how you describe yourself) and your photo.
    - **Your photo** (`Portraits/PhotoPanel.swift`): cut out on the phone with Apple Vision, shown before it's saved, then uploaded.
    - **The portrait studio** (`Portraits/PortraitStudio.swift`): up to five reference photos, shrunk to 1,600 px and re-encoded without metadata on the phone, kept private in your account. One goes to OpenAI only when you make a portrait from it, one portrait at a time. Nothing made is used until **Use this portrait**. Images are fetched into memory, never written to disk.
  - **What shows:** units and step goal, cycle tracking, Nutrition and how much of it you see, each page's parts, and **Show all** while one that shows by default is hidden.
  - **Sharing:** the Family board, your cycle's phase on it, and **People your age** (`Peers/AgeGroupPanel.swift`): where your 30-day averages sit among people your age who also take part. Only a quarter (never a rank), the group's rounded median and middle half, and its size as a range ever come back.
  - **AI:** the key sheets above.
  - **Data:** connected sources, **Export your data**, the privacy page, deleting data after asking, your account (**Password**: the server signs every other device out and sends this phone a new session, which it keeps) and **This iPhone** (`Profile/ProfileThisIPhone.swift`): the server address, **Sync now**, the ingest token and Test connection, Health access, background sync and the first upload's reach, the weekly digest reminder, the simulator's sample data and **Upload all history again**. Signed out, This iPhone is the whole page, so the server can be changed before sign-in.
  - **Export your data:** `GET /api/me/export`, downloaded straight into a file of its own under the app's temporary files (complete file protection), named as the server names it and handed to the share sheet. One at a time for the app (`ProfileExportJob`). Never in Documents or a cache, never logged, and deleted once the share sheet has gone, before the next export, at launch, and the moment nobody's signed in, another server is set or someone else signs in. A broken download is never a short file.
  - Every change goes through `dashboard.save(settings:)`, and a setting shows only where the server's status names it.
- **Integrations** (`Integrations/`), from `src/pages/Integrations.tsx`: a row a source (WHOOP, Apple Health, a WHOOP strap with NOOP, Fitbit and Google Health), each with one button that opens its sheet; then, on a local server for its owner, the demo data. Connecting WHOOP and importing an export open the website in Safari.
- **Admin** (`Admin/`): the web dashboard's Admin page, shown in the app, until it's built here (`AdminScreen.native`).
- **Weekly digest** (`Dashboard/InsightsScreen.swift`; only the iPhone has it): McFly's short recap of last week, also what the Monday notification opens.
- **Live heart rate** (`Live/`; only the iPhone has it): opened from Home, streaming only while it's open and the app is in front.
- **Metric sheet** (`MetricSheet/`; over any page, from a reading): the web's sheet (`src/components/MetricSheet.tsx`, `GET /api/metric/:key`).
  - The numbers that matter over a day, week, month or year; the days themselves over your usual, with a table of every value; what it means (bundled from `shared/metrics.ts`); and the page it's on.
  - An empty window moves to the longest range and says so, until you press a range yourself (the one already chosen too). Never measured, it says "No measurement yet." with Manage connections.
  - A server without the sheet, or without this metric's, gets one built on the phone from `GET /api/trends` and `GET /api/day`, without the parts only the server can say (the status, the sentence, the devices).
  - **Memory only:** the sheet's own answers go when it closes, and a sign-out closes it. Built on the phone, its trends and day reads share the Dashboard's in-memory caches with every page, which sign-out clears.
  - **Every text size:** everything grows with the text, the chart and table switch and Manage connections included, and nothing breaks a word; the range and switch buttons take taps over 44 by 44 points.
  - `MetricSheetTests` checks the bundled words and rules against the web's files; `MetricSheetSnapshotTests` and `MetricSheetLiveTests` draw its states when `TEST_RUNNER_METRIC_SHEET_SHOTS` is set.

Cards hide or switch to fit your sources, as on the web: no WHOOP means VO₂ max instead of recovery, active energy instead of strain, and HRV labelled SDNN.

**Sign-in:** the same account as the website. On servers with per-person accounts the app asks for email and password; older single-user servers need only the password. The app works with either.
- **The way in** (`Dashboard/SignInView.swift`, `JoinView.swift`, `Auth/`, `Onboarding/`) is the web's (`src/pages/Login.tsx`, `Onboarding.tsx`), full screen in its welcome frame with no tab bar: the healthOS mark, then one column. **Change server** at the top right is the iPhone's own; it opens Profile. A page opened from More while signed out asks for sign-in under its own Back and the tab bar.
  - **Sign-in:** "Sign in to healthOS", or on a brand-new server "Create your admin account", whose first sign-in makes the admin. The server's own words for a wrong password or too many tries.
  - **Invites:** **Have an invite code?** takes the code or the whole invite link. The link is checked first ("Checking your link…"); then name, email (locked when the invite is for one) and password, with what the Family board shows of you. No email is ever sent.
  - **Reset links:** the admin's link (`…/#/reset/…`) is pasted under **Have a reset link?** (only the iPhone has it: the web opens the link in the browser). A new password signs out every other session.
  - **The lockout:** a failed link check counts toward the same lockout as a wrong password, which a household on one network shares. So a code or link that can't be one (a letter a code never has, a code where a reset link goes) is turned down on the phone and never sent. A server older than the check, asked while signed out, answers 401: the form opens unchecked.
  - **The welcome:** after any sign-in, while the server says a new account's onboarding isn't done (an invite's, or a brand-new server's owner), the web's three steps cover the app. A sign-in shows nothing of the dashboard until that person's own status is read, so a new account goes straight to its welcome. The steps: the body or numbers only; about you (how you describe yourself and your age, which can stay empty); and anonymous comparisons with people your age, off until you turn them on and only with an adult age. Each step saves as you leave it, so the app resumes where you were. **Sign out** is the only other way past it, as on the web. `dashboard.open(.welcome)` (the web's `#/welcome`) runs the same steps again without touching onboarding. Only where the server's status names `perspective`.
- **Session:** the 30-day session cookie lives in the Keychain.
- **Sign out** (under More, or Profile) forgets what's on the phone of that person: the cached summary and loaded data, the Family board and its photos, the profile photo kept in Caches and Ask McFly's conversation. Then it's back to Home, with nothing open on any tab.
- **A session that ends without Sign out** (it ran out, or was ended on the web or by an admin): the next request's 401 brings the sign-in screen, and everything loaded for that person goes from memory as with Sign out, so More and Ask McFly show nothing of theirs. Only the summary kept on disk stays, for their next launch.
- **Local servers:** one with no password set needs no sign-in.
- **A server whose sign-in isn't set up** (`/auth/me` says "misconfigured") says what the web's sign-in page says: sign-in isn't available right now, try again later. No server, the sign-in screen and this state are drawn by `PhaseGate` (`Shell/PhaseGate.swift`) on every page, from the sign-in screens' own files.
- **Time zone:** after each status read, if the server's `settings.timeZone` isn't this iPhone's, the app sends it (`PUT /api/settings {timeZone}`), as the web does, so the hosted server's "today" is yours. A zone is sent once per session: a server that keeps its own, or refuses it, isn't asked again, and one that couldn't be reached or failed (a 5xx) is asked on the next read.
- **Sign out pauses the Apple Health sync.** The ingest token belongs to one account, whoever is signed in, so the app remembers which account it was set under (or, for a token from an older build, the first account seen signed in). That record lives in the Keychain beside the token, so the two outlive a reinstall together.
  - **Sign out:** nothing is read or sent, in the app or in the background, until someone signs in; a sync already running stops before its next upload. The same account resumes the sync.
  - **A session that ran out or was ended elsewhere, or none at launch:** while the token's owner is known, the sync goes on, as it did before owners were kept. A token whose owner can't be told (pasted while signed out, or from an older build after a reinstall) waits for a sign-in, and the sign-in screen says that this iPhone's Apple Health uploads wait until you sign in.
  - **Someone else signs in,** or a new account from an invite: the token is removed and Profile asks to set this iPhone up again in Integrations, so a phone that changes hands never sends the new person's data to the last account once they sign in. The next token starts the upload from the beginning.
  - **The same account** is the same id on the same server, or the same id and email on a server reached at another address (a Mac server at home and on the LAN).
  - **A token from an older build** first seen while nobody is signed in is taken to be the email that build last signed in with here: that email signing in keeps it, any other removes it. With no email to go by (a reinstall), it can't be told whose, so the next sign-in removes it.
  - A token pasted while signed out is the next person's to sign in.
  - Servers without sign-in work as before, unless the token belongs to an account on another server: then a pause from Sign out stays until that server's account signs in.
- **Errors:** when the server refuses something with a message written for people (400, 403, 409, 413 or 429), the app shows that message as it is, as the web does; otherwise it says "Server answered" with the code. A sign-in, an invite, a password change, and an invite or reset link's check show theirs too, a used-up link's 404 included. A feature the server hasn't set up answers 503 in its own words ("Connecting your own key isn't set up on this server."), shown as they are.
- **Offline:** the last summary is cached on the phone, so the app opens with numbers even offline.
- **Fresh data without re-downloading:** the app checks `GET /api/version` on open, on return, after syncs and every minute while open. It downloads the summary and trends again only when the version changed or the day rolled over, or on pull to refresh. Servers without `/api/version` get a reload on open, on return and after syncs.

## Look

The app takes the web's look from `src/ui/ui.css`, light and dark, and follows the same `DESIGN.md`: each reading against the person's own usual, colour only for what's outside it, and the 3D body as the one bold thing.

- **Tokens** (`Dashboard/Tokens.swift`): the CSS's colours and corner radii by their CSS names. `Palette` (`Dashboard/Theme.swift`) names them for the views. `ThemeTests` reads `ui.css` and fails if a value here differs, or if the CSS gains a token the app doesn't have.
- **Your usual** (`Shared/Usual.swift`, `Shared/Signals.swift`): the 30 days before, give or take one and a half standard deviations, which the server sends with `usual=1`. One rule and one set of words for every page; `UsualTests` holds them to the web's `shared/usual.ts`. Food, weight, cardio fitness and the cycle are never marked.
- **Forms and lists:** no page uses the system's Form or List. Rows are `PanelRow`s on a `Panel`.
- **Font:** DM Sans, the web's face, for all text. It's bundled as `Fonts/DMSans-Variable.ttf` with its licence (`Fonts/OFL.txt`) and registered in `UIAppFonts`.
  - `Font.app(.small, weight: .medium)` (`Dashboard/AppFont.swift`) is one of the web's sizes: small, text, title, reading and display, in weights 400, 500 and 600. It picks a point on the font's wght axis and scale with Dynamic Type, also when the text size changes while the app is open. `Font.app(fixedSize:)` is for text drawn to fit a shape, such as an avatar's initial. Views use these, never the system text styles.
  - Text without its own font (Form rows, fields) takes the app's default, `Font.app(.body)`. Bar titles, tab labels and segmented pickers are UIKit's, and are set at launch (`AppFont.styleBars()`). Bar titles follow the text size. Tab labels and segmented pickers stay at one size, as the system's do: their bars don't grow, so a scaled font would be cut off. The tab bar takes its font only from a `UITabBarAppearance`; UITabBarItem's own appearance is ignored.
  - Some system views set their own system fonts, whatever the app's. The app has its own version of each: `Unavailable` (`Components/Unavailable.swift`) for ContentUnavailableView's empty and error states, `ChartLegend` for a chart's legend, and `Font.axis` on every `AxisValueLabel`: DM Sans at 11pt whatever the text size, as the web's `.axis-label`, so the ticks never pile up or run off a card at the largest sizes (VoiceOver reads a chart's values).
  - SF Symbols keep the system font, so their weights match. Alerts, confirmation dialogs and date pickers stay in the system face too, since the system draws them. Toolbar buttons ("Done", "Save") take the app font on iOS 27, where SwiftUI draws them.
  - `AppFontTests` reads the app's sources and fails on a system text style or `.system(` font outside those cases, a ContentUnavailableView, a legend that isn't `ChartLegend`, an axis label without `Font.axis`, or a `.borderedProminent` button.
  - It's the web's latin subset: other scripts fall back to the system face. It has no tabular figures, so digits are proportional, as on the web, and `.monospacedDigit()` doesn't change them. The web's own file (`@fontsource-variable/dm-sans`) has none either, so its `font-variant-numeric: tabular-nums` changes nothing there.
- **Shared pieces** (`Components/`), the web's `src/ui/`: `Panel`, `PanelRow`, `Notice`, `Empty`, `Loading`, `Stats`, `Segmented`, `RangeFilters`, `PageTabs`, `DayNav`, `UsualStrip`, `UsualChip`, the button styles (`.btn`, `.btnPrimary`, `.btnPlain`, `.btnDanger`) and `SheetScaffold`, which asks before losing typed text and while something is saving. Charts are `ChartPanel` with a table for each, in `Charts/`.

## Building a page

What every page uses, so each page's work stays in its own files.

- **What the server can do** (`Shell/Availability.swift`, `dashboard.availability`): own AI keys (`GET /api/ai`), meal estimates and voice notes (the food log's `can`), portraits (`PortraitList.canGenerate`), reading lab reports (`GET /api/labs/reader`) and Ask McFly (its status, McFlyChat's). Each flag is the server's own answer, never an assumption about a server, since keys come and go.
  - A flag is nil until the server says, and nothing is shown about it until then: never "not on this server" because a read failed.
  - The shell reads `GET /api/ai` after every load while signed in. A page that needs it sooner calls `dashboard.loadAI()`, and one that gets an AiStatus back (saving a key) passes it to `availability.heard(ai:)`. Each newer AiStatus also brings the food log's estimate and voice flags up to date, as the server works them out from it, so a key connected or removed shows on Nutrition at once.
  - The web's own sentences for a feature that isn't there are `ServerWords`, quoted from the web files they're in (a test checks them).
  - It's forgotten with a sign-out, another person's sign-in or another server, and never kept on disk.
- **Older servers:** "Change server" can point the phone at an older Mac or LAN server. A route it doesn't have answers its catch-all 404 `{"error": "Not found"}` (or, older still, a 404 with no JSON): `APIError.routeMissing`. `APIClient.optional` (a GET) and its write form (`POST /nutrition/log/day`) return nil then, so the page hides or falls back. A route's own 404s ("No such entry") aren't that. A route for one item by id (an image) answers the same "Not found" when that item is gone, so use it only on routes that answer a list or a state.
- **Settings:** `dashboard.save(settings:)` (`PUT /api/settings`) shows the status the server answers with and keeps it with today's summary; `reload: true` reads the summary again after units, name, step goal or demo data change. An older server ignores keys it doesn't know and still answers, so a feature shows only where the status names its setting (onboarding only where `settings.perspective` is present), never because the save went through. Another write that answers with the status goes through `dashboard.showChanged(_:)`. An answer that lands after a Sign out, a 401, going offline, someone else's sign-in or another server shows nothing and throws `CancellationError`, for the caller to stay quiet about; `changeCards` and `followTimeZone` do the same.
- **One person's reads:** a read whose answer only means something for the person who asked goes through `dashboard.fetchForThisSession { … }`: GET /api/ai and the lab reader, the key sheets' saves, every portrait call, the food log and its day (`loadFoodLog`, `loadFoodLogDay`), whose `can` feeds `availability`, and the reads Dashboard keeps for the person (`trends`, `workouts`, `day`, `cycle`, `nutrition`, `sleepTiming`, `patterns`, `digest`). An answer that lands for another session (a Sign out, a 401, someone else's sign-in, another server) throws `CancellationError`. A 401 for the last person's request never signs out whoever signed in since, whatever it went through: `fetch` asks for sign-in only for the session it was asked under, and `APIClient.checked` (and `stream`) drops the stored session cookie only while it's the one the request carried, and only then keeps a new one (a password change's). A sign-in, an invite and a reset link keep theirs whatever was stored.
- **A link opened again under More:** a page under More gets its query in its init, from the route it's pushed with. Opened again while it's still up (Home's journal card a second time), `open(_:)` leaves the path as it is, so the page isn't made again and only `dashboard.request(for: page)` changes. A page whose query does something (Journal's `new=1`, Sleep's and Labs' `tab=`, Integrations' own) also watches `dashboard.request(for: page)?.id` and applies the query again when the route is its own, as Profile does for `?connect=` (`SettingsScreen.linkRequest`).
- **Names already taken:** the app's types share one namespace, so even a `private` type can't reuse another file's internal name. A page's own piece takes the page's prefix (`HomeDay`, `SleepNight`, `LabRows`).
- **Endpoints:** each page adds its own as an `APIClient` extension in its own folder (`Portraits/PortraitsAPI.swift`), with `request` (a raw body takes its `contentType` and extra `headers`, such as X-Filename), `get`, `sendJSON` and `optional`. An upload that shows progress, or a download read as it arrives, builds its request with `urlRequest` and checks the answer with `checked`, on `APIClient.session`. Tests can answer in the server's place with URLProtocol classes, `APIClient.answering(with:)`; the app never calls it.
- **Cards:** which page shows each card (`AppPage`) is in that page's own table: `Home/HomeCards.swift`, `Sleep/SleepCards.swift`, `Body/BodyCards.swift` and `Nutrition/NutritionCards.swift`. A card in no table was only in older iPhone apps, so Profile doesn't offer it, as on the web (`CardPlacesTests`).
- **Photos** (`Photos/PhotoPipeline.swift`): a photo from Photos, the camera or a file is turned upright first, since the server never turns one (it reads the JPEG's own pixels). Then it's shrunk and re-encoded as a JPEG with no metadata: no location, time or camera. `PhotoPipeline.reference` shrinks a portrait reference as the web does: 1,600 px on the long side, then a quarter smaller each time until it's under the server's 4.4 million base64 characters. `addReference` (`Portraits/PortraitsAPI.swift`) sends it.
- **Over the app** (the shell presents them, so any page can ask):
  - `dashboard.showMetric(.hrv, page: .vitals)`: a metric's detail sheet (`MetricRequest`: key, section, the card's page for "Open {Page}", range, date), drawn by `MetricSheetView(request:)` (`MetricSheet/`).
  - The welcome (`dashboard.onboarding`, `Shell/Welcome.swift`): full screen whenever the server says a new account's onboarding isn't done, after any sign-in, and for `open(.welcome)`, drawn by `OnboardingView(mode:)` (`Onboarding/`). Only signed in, and only where the status names `perspective`.
  - Search (`dashboard.searchOpen`), and the key sheets Profile and Ask McFly present: `ChatbotSheet` and `OpenAIKeySheet` (`AI/`).
- **Tests:** a test that needs someone signed in calls `dashboard.signedIn()` (Debug builds only): the two halves of a sign-in with no server, so no status or summary is read. The app signs in only through `sessionStarted`, which reads the person's status and summary first; a test of signing in itself drives that against `AIStubServer`, as `SessionTests` does. A page's tests are in a file of its own, so a page's changes edit only its file, with its drawings on the iPhone Duo in a `…DuoTests` file. `MadeUp` (`MadeUp.swift`) answers a page's reads with made-up data. The shell's and the shared models' are `ShellTests`, `SharedModelsTests` and the rest.
- **Shared reads and constants** (decoded once, so two pages never define the same type):
  - The journal (`Journal/JournalAPI.swift`): `dashboard.journal(days:)` (nil on a server without it), add, change and delete, `JournalEntry`, `JournalData` and the web's five moods. Home's card and the Journal page both use it.
  - Lab results (`Labs/LabsModel.swift`): `dashboard.labs()`, `LabsData` and its markers and panels, the web's words for a result against its range (`LabWords`), for Blood records.
  - Cycle days carry each source's part (`CycleLogDay`: `apple` and `manual`), for the log sheet; a day's fields read as before.
  - `dashboard.deletePortrait(id:)` beside `addReference` (`Portraits/PortraitsAPI.swift`).
  - Ports of the web's `shared/` constants in `Shared/`: `Peers` (the minimums, age groups, measurement pairs and quarters, from `shared/peers.ts`), `Perspective` (portrait, digital or stats, read from `settings.perspective` for the welcome, Home and Profile; `Settings.perspective` stays the server's string, so a value this build doesn't know still counts as named) and `FigureVariant.of(settings)` (the digital human: the one chosen, else by gender, else the man). Their tests read the web's files.
  - The chart pages' controls (`Components/ChartPageControls.swift`): `RangeFilters` (7 days to a year, and Day), bound to `dashboard.rangeDays` so the range follows from page to page, `PageTabs` and `DayNav`.
- **Permissions:** the camera's purpose covers meals, barcodes, portrait reference photos and paper lab reports, and names no provider; the microphone's is for voice notes (`project.yml`, which writes `Info.plist`).
- **Shared views:** `CameraPicker` and `BarcodeScanner` (`Components/`).

### iPhone Duo

The shared rules for the Duo's two displays (the design is `duo/design.md` in the work folder; the blocks' exact signatures are `duo/blocks.md`). The blocks are in `Shell/Duo/`, which is the foundation's, with `Components/SheetScaffold.swift` and `Dashboard/Keyboard.swift`.

- **The displays.** Folded, the outer display is the phone layout: 466×678 pt with the system's vertical bar (status bar, tabs, toolbar image items) in an 84 pt column on the trailing edge, so content is 382 wide. Open, healthOS gets the inner display's whole 951×669 window in landscape, portrait lock or not, regular by regular, the bar still trailing. The fold is a 40 pt `.division` region at x 455.5–495.5, inactive while flat, active when partly open (measured, `duo/gates.md` G2). The same scene resizes: nothing relaunches.
- **Bands and splits.** Each scope (a page, a pane of `DuoPanes`, a sheet) measures its own content width: ≤528 compact, 529–799 medium, ≥800 wide, a step lower at the accessibility text sizes. Separately, a scope splits when a vertical fold crosses it with at least 300 pt on each side. Every iPhone and the outer display are compact and never split.
- **The open Duo held sideways** (the user's answer, Q5): the page's picture or lead on the leading side of the fold, which doesn't scroll (`DuoStillPane`: a lead must fit it below the accessibility text sizes, where it scrolls rather than cut anything off; the drawn tests fail a page whose lead doesn't fit); everything else on the trailing side, in two columns that scroll together. Anything that grows without bound (a list, a long card) goes on the trailing side. Small cards go two to a row there (`DuoGrid(paneColumns: 2)`, `DuoPair(paneSideBySide: true)`); what needs the width (a chart you scrub, week and trend charts, insights, long forms, tables) takes a row across both (`.duoSpans()`). The shape is `DuoPage { _ in DuoPanes(anchor: .secondary) { lead } secondary: { the rest } single: { today's column } }`. Pages with nothing for a second side (sign-in, the welcome, Ask McFly, Nutrition's Log, More) keep to the leading side with `DuoPage(side: .leadingOfFold)`. Upright (the inner display in portrait) pages keep the web's counts at 637 pt; folded they're the phone's.
- **Where a page may read the fold.** Only in a view *inside* a scope: `@Environment(\.duoFold)`, `\.duoBand`, `\.duoContentWidth`, `\.duoScopeHeight`, `\.duoTableWindow`, `\.duoInPane`. The struct whose body builds the `DuoPage` (or a `SheetScaffold`) sees the defaults: no fold, compact. `DuoPage`'s closure hands over the band only. Never read size classes, orientation, `UIScreen`, the idiom or the hinge in a page.
- **The rules (P1–P14):**
  1. No iOS 27.x API, hinge, size class, orientation, `UIScreen` or idiom in a page; pages use `Shell/Duo/`. Only `Shell/Duo/` has `#available(iOS 27…)` checks (the one older exception is `HealthTypes.swift`'s Watch RMSSD check; `ios-seams.md`'s Duo section has the grep).
  2. No fixed horizontal page padding: the page's root is `DuoPage`, its scroll is `DuoScroll` (16 pt each side on a phone, the system's container margins beside a vertical bar), and its content pads only top and bottom.
  3. Layout comes from `duoBand` and `duoFold`, never from widths written into the page.
  4. Model state, `.sheet`, `.fullScreenCover`, loaders (`.task`, `.onAppear`) and `.refreshable` attach at the `DuoPage` or above, never inside `DuoPanes`: a fold swaps the one column for two panes and rebuilds what's inside.
  5. Card rows use `DuoGrid`, the web's pairs `DuoPair`, a still lead beside a scrolling pane `DuoPanes`; grids and pairs are full-width children of the page's (or a pane's) content. No `LazyVGrid(.adaptive)` for page-level rows.
  6. Nothing tappable on a vertical fold (its frame ±12 pt), flat or active, at any text size: lone tappable full-width blocks use `duoOneSide()`, header rows put controls in leading and trailing groups, charts you drag sit in one column. A row that really scrolls sideways is exempt.
  7. Pinned composers sit in a one-side scope (a pane, or a `.leadingOfFold` page).
  8. Toolbar items are a `Label` with a symbol and a title; Close is `.cancellationAction`; page actions get a `duoVisibilityPriority`. The demo chip is the only custom-view item.
  9. Charts use `.duoChartHeight(base)` (base tall in compact, 1.3 × in medium and wide) and `chartScrub`'s drag pattern.
  10. A confirmation dialog or popover is attached to the control that opens it.
  11. Every page adds drawn tests in the Duo's states (`DuoSnapshot`, `DuoFoldAssertions`; `HealthOSSyncTests/DuoShellTests.swift` has the foundation's own pages as an example).
  12. Widths are capped only as the design's §2.8 says; sheets pick a `SheetSize` (`.sm` 460, `.md` 620, `.lg` 880).
  13. Scripts and UI tests select tabs by `type: button` and label, and read "same tab" from the Selected trait: in the vertical bar tabs are plain buttons named after their symbol, and More's symbol changes there (`square.grid.2x2`).
  14. Branch on `duoBand` or `duoFold` only inside the page's `DuoScroll` (or `DuoPanes`' builders), never around it, so a fold never rebuilds the scroll view, its loaders or its sheets.
- **The keyboard.** `keyboardDismissal()` puts Done above the keyboard. On iOS 27.1 (only the Duo runs it) Done stands alone, centred by the system. Of the shapes tried for a trailing Done, the Spacer groups hung the app when the accessibility tree was read, the spacers and wide frames still came out centred, and the one that reached the trailing end (an item as wide as the window) drew the keyboard bar's pill across what's behind it and sizes itself once, so it can't follow a fold (`duo/gates.md` G0). On a sheet's view, outside its `SheetScaffold`, it also asks the scaffold to put the Done inside its own navigation stack on 27.1, where the sheet's fields reach it.
- **Debug launch arguments** (Debug builds only): `-duoTestPage YES` (the blocks' test page in place of the app), `-duoLogDisplay YES` (the window, orientation, size classes, bar edge, reserved regions and hinge, as JSON lines in Documents/duo-display.jsonl), `-duoShowFold YES` (an active fold in red), `-duoVerticalBar disabled` and `-duoKeyboardShape <shape>` (G0's control runs).

## Apple Health sync

- **Reads** steps, active and resting energy, exercise minutes, walking + running distance, heart rate, resting HR, heart rate recovery (the drop a minute after a workout), HRV (SDNN), blood oxygen, respiratory rate, sleeping wrist temperature, body temperature, weight, body fat, lean mass, VO₂ max, sleep stages, mindful sessions and workouts, with each workout's effort score on iOS 18 and later (Health's most relevant one: your own rating, else the Watch's estimate; `Health.efforts`).
- **Finds what changed** with one HealthKit anchored query per type. Only the local days touched by new samples are re-read.
- **Aggregates on the phone** into the same per-day rows as `server/apple/import.ts`:
  - Sum metrics keep the best single source per day.
  - Steps WHOOP writes into Health compete too (iPhone, Watch or WHOOP; the highest total wins, never the sum), and the hours follow the winner. WHOOP's other records stay skipped, because healthOS reads WHOOP's API.
  - Sleep counts toward the wake day (6 h rollover). Overlapping segments are merged, and the source with the most sleep wins.
  - Each night's stages also go up as a timeline (`sleepStages`) for the Sleep page: one stage at a time, the main sleep only (a same-day nap counts in the totals but isn't drawn), from the source that won the night. A night with no sleep is sent empty, which clears it, but only when the window had any sleep at all, so a phone without sleep access never erases nights from an export import. The first sync with a server that stores stages sends the last month again once, so recent nights have them; older nights get theirs with "Upload all history".
  - Days use each record's own time zone (`HKMetadataKeyTimeZone`, or the device's).
- **Uploads** a week of days per request to `POST /api/apple/ingest` with the bearer token, newest week first. A day whose upload fails stays queued for the next sync. Nothing goes up after Sign out, or while signed out with a token whose owner isn't known (see Sign-in above).
  - Every sync sends today, plus any changed day in the last 30.
  - Older days (the first upload, or the one-time hourly backfill) wait in a saved queue. They go up newest first, four weeks per pass, only while the app is open and not in Low Power Mode. Profile shows how many are left.
- **Cycle tracking:** menstrual flow, spotting, ovulation tests, cervical mucus, sexual activity, basal body temperature and Health's cycle symptoms (cramps, bloating, headache and the rest; one logged as "not present" is left out). The app reads these only after you turn cycle tracking on in healthOS settings and the server answers that it stores cycle days. Each day sent replaces that day on the server.
- **Nutrition** (food totals from the apps you log meals in): energy, protein, carbs, fat, fiber, sugar, saturated fat, sodium and alcoholic drinks.
  - **Off by default.** The app reads, asks Health about and watches these types only while the server's ingest reply says you turned Nutrition on (`nutritionOn`) and lists the nutrients it takes (`nutrients`). Off, it reads none of them.
  - **Turning it on:** the sync that hears it asks Health about the food types and then reads their whole history. Turning it off forgets where reading stopped, so turning it on again sends the history again.
  - **Per app, never summed:** each day goes up as each app's own totals, and the server shows one app a day, because apps copy each other's logs through Health. A meal saved as a Food correlation counts once. Each day sent replaces that day.
  - **Deletions:** a food sample deleted in Health re-sends the last month, and a day left with no food goes up as `apps: []`, which clears it. An empty day is never sent otherwise: Health reads as empty when food access is off.
  - **Late writes:** food apps often write late, so the last three days are read again on every sync. Food energy alone wakes the app in the background.
  - **Values the server would refuse stay on the phone:** a total above its cap (a unit mix-up) is left out, so one bad log can't block a sync. Caffeine and water stay daily metrics, as before.
- **Food logged on this iPhone is written to Health** (`FoodHealth.swift`), so other apps see it. Only saved entries made here are written, never ones from the web or McFly drafts still waiting for review.
  - **One Food correlation per entry** (water included), plus a separate alcoholic-drinks sample, which a correlation can't hold. Every object carries `HKMetadataKeyFoodType`, `HKMetadataKeySyncIdentifier` `healthos.food.<entry id>` and `HKMetadataKeySyncVersion`, so a changed entry replaces its copy, and `HealthOSFoodLogEntry` = the entry id, which queries can leave out.
  - **Only the amounts you see:** with "No calories" no energy is written; with "No amounts" nothing is, and copies already written are removed.
  - **Asked once, when you save your first entry** (after the Add sheet closes), not at launch. From then on every Health request includes the food write types: on iOS 27 a request that leaves them out resets them.
  - **Reconciled** when Nutrition opens and after each sync, against the last 7 days of the log: changed entries are rewritten, deleted ones (here or on the web) removed. `food-health.json` in Application Support remembers what was written.
  - **Never counted twice:** the server already has the log itself. The water, caffeine and food queries leave out `HealthOSFoodLogEntry` with a NOT predicate, and adding up skips anything marked as ours again (key or `healthos.food.` sync identifier). Our own rewrites and removals don't count as changes either, so an edit never re-sends or clears a month of food.
- **Sleeping wrist temperature** counts toward the morning the night ends, like sleep, so it lines up with WHOOP's skin temperature for the cycle engine. Builds before this dated it by the evening the night began: the first sync after updating reads its history again once and re-sends every day it moved from or to, and the server drops a wrist reading from any day sent without one.
- **Syncs in the background:**
  - **HealthKit wakes:** an `HKObserverQuery` per type plus `enableBackgroundDelivery`. Wakes are hourly for heart rate, steps, energy, distance, exercise and breathing, and immediate for everything else.
  - **Backstop:** a `BGAppRefreshTask` (`health.mcfly.sync.refresh`).
  - **On a wake:** the app pushes changed recent days, then sends `POST /api/sync` so the server refreshes WHOOP, at most every 15 minutes.
  - **Skipped in Low Power Mode.** Health data also can't be read while the phone is locked.

Workouts and mindful sessions are keyed by their HealthKit UUID. If an earlier `export.zip` import holds the same one (same start instant and type), the server replaces the imported copy, so nothing is duplicated.

## Server setup

The app pushes to `https://health.mcfly.bot/api/apple/ingest` by default. Set the shared secret on the server, as a Vercel environment variable or in `.env` locally:

```bash
HEALTHOS_INGEST_TOKEN=paste-the-output-of-openssl-rand-hex-24
```

Without it, the endpoint answers 503 and accepts nothing.

## Install on your iPhone

Needs iOS 17 or later. Built and tested with Xcode 27. Bundle ID `health.mcfly.sync`, team `92X9CP6C6D`.

1. Install the latest build from **TestFlight**. In App Store Connect → TestFlight, add yourself to an internal testing group once; new builds then appear in the TestFlight app. For a quick local install instead, run the `HealthOSSync` scheme on your phone from Xcode.
2. Open the app and sign in, or join with an invite code. It already points at `https://health.mcfly.bot`.
3. In **Profile** (More → Profile, or your avatar), paste your ingest token, then tap **Test connection**. Each person gets their own on the dashboard under Integrations → Apple Watch / Health → Set up the iPhone app; the owner can also use the `HEALTHOS_INGEST_TOKEN` value set on Vercel.
4. Tap **Sync now**. When the Health sheet asks how much history to share, pick **All Recorded Data** if you want a full backfill. The **First upload covers** setting can limit it further.
5. For background sync, leave **Background App Refresh** on for the app (Settings → General).

### Shipping a new TestFlight build

```bash
ios/testflight.sh
```

The script bumps the build number in `project.yml`, archives a Release build, and uploads it with the Apple account signed in to Xcode. Apple then processes the build, usually in 5–30 minutes, before it shows up in TestFlight. Change `MARKETING_VERSION` in `project.yml` for a new version number.

### Syncing to a Mac instead

To keep data on your Mac, run the server there with `HEALTHOS_LAN=1` as well as the token. It logs a LAN address such as `http://192.168.1.20:8788`, which you enter in the app instead. That port serves only the ingest endpoint. The phone must be on the same network, and iOS asks once for Local Network access.

## Simulator

Simulator builds have an extra **Add sample Health data** button. It writes two weeks of plausible data into the simulator's Health store, so the whole flow can be tried without a phone. Device builds ask for write access only for the food you log in the app. The live barcode scanner needs a real camera, so in the simulator type the barcode's number instead.

**Point the simulator only at a scratch server.** Whatever is in its Health store is uploaded as real Apple Health data. Never use the hosted site. Avoid `localhost:8787` too: with `DATABASE_URL` in `.env.local`, that server writes to the hosted database. Simulator builds start with no server address for this reason. The simulator shares the Mac's network, so a scratch server on the Mac is reachable at localhost:

```bash
env -u DATABASE_URL HEALTHOS_DATA_DIR=/tmp/healthos-scratch PORT=8790 HEALTHOS_INGEST_TOKEN=any-test-token-16chars node server/index.ts
```

Then enter `http://localhost:8790` and that token in the app's Profile.

Build and test from the terminal:

```bash
xcodebuild -project ios/HealthOSSync.xcodeproj -scheme HealthOSSync -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
```

For scripted runs, `xcrun simctl launch booted health.mcfly.sync -healthosToken <token>` sets the token (simulator builds only), as if pasted while signed out: whoever signs in next is its owner.

## Project file

`HealthOSSync.xcodeproj` is generated from `project.yml`. After adding files or changing settings, run `xcodegen generate` (`brew install xcodegen`).

## Known limits

- Deleted workouts and mindful sessions are removed on the server too. For other deleted samples, the app re-checks the last 30 days of daily values; for older edits, use **Upload all history again**.
- If every sample of a metric on a day is deleted, the server keeps the old value: a sync only adds and updates.
- Types you don't allow in the Health sheet read as empty. Those metrics just stop updating, and earlier values stay.
