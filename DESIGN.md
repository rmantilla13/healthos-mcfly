# healthOS design system

One idea runs through the app: **show each reading against the person's own usual.** Colour means "outside your usual" and nothing else. The one bold thing is the 3D body. Everything around it stays quiet.

One exception, chosen by Ricky: **blood oxygen is held against everyone's normal range, 95 to 100%**, not the person's usual. Higher is better, and a reading that sits low every night is still low. Only below the range is coloured, in its own words ("Slightly low", then "Low" from 92%).

Everything lives in two places:

- `src/ui/ui.css`: every colour, size, space and shared class.
- `src/ui/ui.tsx`: every shared component. Charts are in `src/charts/`, the usual range in `src/ui/Usual.tsx`.

A page's own file in `src/styles/` may lay things out. It never adds a colour, a font size, a corner or a shadow.

## Colour

| Token | Use |
| --- | --- |
| `--page`, `--surface`, `--hover`, `--line`, `--mark` | ground, panels, quiet blocks, hairlines, borders of controls |
| `--ink`, `--muted` | text. There is no third grey |
| `--accent` | the main button, links, the current tab, the only series of a chart |
| `--usual` | someone's usual range, and only that |
| `--watch` | outside their usual. Always with words, and never a verdict: it can be good news |
| `--error` | something failed, or needs help now |
| `--data-2`, `--data-3` | the second and third series of a chart, in that order |
| `--stage-*` | sleep stages, one hue, deeper is stronger, each at least 3:1 on a panel |
| `--body-*`, `--shadow` | the light on the 3D body, and what a dialog dims |

Twenty colours are chosen; `--hover` and the grounds of the two warnings are mixed from them. Each is written once with `light-dark()`, so dark mode needs nothing extra. Food, weight, cardio fitness and cycle data never use `--watch` or `--error`.

## Type and space

Five sizes: `--headline`, `--reading`, `--title`, `--text`, `--small`, and `--display` for one thing only, Home's sentence. Weights 400, 500 and 600. No capitals for labels, no small label above a heading. Line heights are in rem, so they grow with someone's text size. Panels are `--gap` apart; `.stack` does it.

The page narrows three times: at 1080px panels side by side go one under the other, at 820px the side menu becomes a tab bar, and at 560px rows of readings close up. All three are written in em, so a larger text size in the browser narrows the page sooner. The body map goes by its own width instead (28rem). Look at 1100px too: that's where columns are tightest.

Nothing is cut short to fit: a button's words wrap, and a row's value goes under its name, with whatever else is at that end.

## Which piece

| To show | Use |
| --- | --- |
| A titled block | `<Panel title note action>` |
| One number | `<p class="stat">72<Unit>ms</Unit></p>`; several with labels, `.stats`. `<Unit>` spaces it: "72 ms", but "97%" and "35.8°C" |
| A reading against the usual | `<UsualStrip>`, then `<UsualChip>` (it stays silent inside the usual) |
| A value on a range printed by someone else (a lab) | `<RangeStrip>` |
| A list of things | `<div class="rows">` with `<Row>` or `<SwitchRow>` |
| A level over time | `<TrendPanel>` (the line, the usual band, the table) |
| An amount per day | `<ChartPanel>` with `<BarChart>`, or `<StackedBars>` for its parts, three at most. More kinds than that go in words under a single bar, never lumped into an "Other". A goal is a dashed line, named in the legend ("Your goal, 10,000"), never on top of the bars |
| A day by the hour | `<DayChart>` |
| Parts of a whole | `.share` with a `<Legend>`. No rings, no pies |
| A message in the page | `<Notice>`; nothing yet, `<Empty>`; loading or failed, `<Loading error>` (it offers "Try again") |
| A form | `<Field>`, `.fields`, `.choice`, `<Segmented>`, `<DropZone>` |
| A dialog | `<Sheet>`; with `unsaved` it asks before what someone typed is lost. Before something that can't be undone, `<Confirm>` |
| Tabs, a day, a range | `<PageTools tabs={<Tabs/>}>` with `<DayNav>` (pressing the day opens a calendar) or `<RangePicker>`. To go back and forth, `<Arrow>`: at the end it's off but keeps the focus |
| A date or a time | `fmtDate`, `longDate` (with the year when it would be taken for a nearer date without it), `clock`, `clockTime`, `hourLabel`. Never cut one out of a string: the reader's own style decides between 5:57 PM and 17:57 |
| Parts someone chose to hide | `<HiddenHere ids>` at the end of the page, so nothing goes missing without a word |
| What a measurement means | `<Explain of at>` |
| What a heart rate or its variability looks like | `<Beats bpm vary>` |

## Rules

1. One place per number. A page doesn't repeat what another shows; it links there.
2. Compare with the usual by `against(point, format)` and its words in `shared/usual.ts`, on the `low` and `high` the server sends (`usual=1`). Blood oxygen's are its normal range, marked `normal`, so `against` answers `low`, `slightly_low` or `normal`. Never work out a range in the browser. A total that isn't finished (today's steps, strain, energy) is never compared or averaged: say "so far today". Without one it's "No usual yet", never "learning": a reading taken once a week never gets one.
3. Every chart has a table and one y-axis, and its scale doesn't exaggerate: with no usual or lab range to show, it spans at least 5% of the value, so 0.3 kg isn't a cliff. Text is never in a series' colour.
4. Every save goes through `useAction()`, so a failure is always said. A dialog with something to lose passes `unsaved`: true only when what's there differs from what was saved, and `SAVING` while a save is on its way.
5. When a section has one finding, its heading says it ("You slept 7h 12m") instead of naming the section. Anything within the usual is said once at most.
6. A button says what it does ("Save changes", "Delete entry"). Sentence case, plain words, no arrows on links, no "·" lists.
7. Motion shows what changed (a chart draws once, a sheet rises, a reading's dot moves out from the middle of the usual to its place) or how the body works (it breathes and its heart beats at the person's own pace). Nothing else moves by itself, and `prefers-reduced-motion` stops it all.
8. 44px to press on a phone, a visible focus ring, and nothing that only a mouse can reach. A tint that means something (a day in the calendar) has an edge in its full colour, since a tint alone is too faint to see for some. When what someone pressed goes away, the focus goes on to what's next (`goOn`, or the new title), never to nothing.
9. Health words explain what's possible, never what someone has. No scores, no praise, no blame.
