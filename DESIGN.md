---
# gstack: design-md-format=spec
name: HQ
description: A quiet, well-made Mac app wrapped around one tall, daylit 3D warehouse where the company works; the panels are paper, the warehouse is the place.
colors:
  # Panel tokens (light appearance). Dark values are in the Colors section.
  primary: "#3F7A47"        # "fern": selection, primary buttons, focus accents (from leaf-mid)
  on-primary: "#FFFFFF"
  surface: "#F6F4F0"        # window background, warmed 2% toward wall
  surface-raised: "#FFFFFF" # inspector, sheets, text fields
  text: "#1E1A1D"           # ink
  text-muted: "#6E6660"
  separator: "#E2DDD5"
  accent: "#9A6110"         # "lamp" darkened for text/icons on panels (4.6:1); needs-you only, never decoration
  success: "#3F7A47"
  warning: "#9A6110"
  error: "#A63A2C"          # "brick" darkened for panels (5.3:1 on its banner): stuck, failed, blocked
  info: "#3E6E99"           # "window": neutral system notices
  # The warehouse (owner change 9). Paint and materials, not light; the chosen direction's overrides are in Art/blender/warehouse
  hall-concrete: "#A5A39D"      # polished floor
  hall-white: "#F0EEE9"         # painted inner walls, offices, sign boards
  hall-brick: "#9A5C46"
  hall-black-steel: "#232527"   # staircase, railings, glazing bars, desk legs
  hall-old-paint: "#41574C"     # the steel's old bottle-green paint
  hall-rust: "#87583F"          # steel where the paint has gone
  hall-crane: "#C9952A"
  hall-wood: "#B98754"
  hall-sofa: "#4B4C4F"
  hall-mustard: "#C8962E"       # cushions only
  hall-terracotta: "#B5694C"    # planters
  hall-pendant: "#FFD3A0"       # warm lamplight at night
  # One painted accent per department: sign band, column band, one or two cushions or planters. Never a light
  dept-leadership: "#33415C"
  dept-product: "#5F8A5B"
  dept-design: "#82639E"
  dept-engineering: "#3F6C94"
  dept-data: "#3C8983"
  dept-business: "#85873F"
  dept-marketing-sales: "#B2587A"
  dept-people-admin: "#86A2BA"
  # Status marks over a head, drawn in the overlay; no department may use the first two
  sign-waiting: "#FFAE2E"
  sign-stuck: "#F0523E"
  sign-asleep: "#8FB6E8"
  sign-done: "#6FD08A"
typography:
  title:
    fontFamily: SF Pro
    fontWeight: 600
    fontSize: 22pt
    letterSpacing: -0.01em
  section:
    fontFamily: SF Pro
    fontWeight: 600
    fontSize: 15pt
  headline:
    fontFamily: SF Pro
    fontWeight: 600
    fontSize: 13pt
  body:
    fontFamily: SF Pro
    fontSize: 13pt
    lineHeight: 1.38
  label:
    fontFamily: SF Pro
    fontWeight: 500
    fontSize: 11pt
    letterSpacing: 0.01em
  mono:
    fontFamily: SF Mono
    fontSize: 11pt
    fontFeature: tnum
rounded:
  sm: 4px
  md: 6px
  lg: 10px
spacing:
  xs: 4px
  sm: 8px
  md: 12px
  lg: 16px
  xl: 24px
  2xl: 32px
components:
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    rounded: "{rounded.sm}"
  list-row-selected:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    rounded: "{rounded.md}"
  needs-you-row:
    backgroundColor: "#FBF1DF"
    textColor: "{colors.text}"
    rounded: "{rounded.md}"
  banner-error:
    backgroundColor: "#F7E4E0"
    textColor: "{colors.error}"
    rounded: "{rounded.md}"
  input:
    borderColor: "{colors.separator}"
    rounded: "{rounded.sm}"
  sheet:
    backgroundColor: "{colors.surface-raised}"
    rounded: "{rounded.lg}"
---

# HQ

## Overview

**Creative North Star:** a company at work in a restored industrial warehouse, tall and full of daylight, seen through
the window of a calm, exact Mac app. The hall carries the character: old steel, concrete, wood and light. The panels
around it are quiet paper that never competes with it.

**Product context:** a personal Mac app for one owner. A CEO agent plans goals, employees (`claude` CLI agents)
work in isolated worktrees, QA checks, and the owner approves and merges. Peers in polish, never in look: Things,
Linear, Panic's apps (Nova, Transmit, Playdate's tools), plus photographs of real converted warehouses.
Two photographs of converted halls (skylit roof, yellow crane, riveted steel, black stair, sofas on concrete) are the owner's references for
mood, materials and layout, and one screenshot for one idea only, department zones, signs and screens that read from above. They are kept locally, not in the repository. Nothing is copied
from them or used as a texture: every model, material, icon and letter is made for HQ.

**Mode per surface:**
- Office scene: **Experience** + monitor. It is truthful: a character types only while a tool call runs.
- Task board, Inbox, inspector, Usage: **Operate**.
- Reports, handbook editor, role cards: **Read**.
- Menu bar extra and notifications: **Operate**, at a glance.

**The memorable thing:** one glance at the office tells you the truth: who's working, who's stuck, and who needs
you. Every rule below serves that sentence.

**Key characteristics:**
- Colour means state. Fern is "yours to act on", lamp amber is "someone needs you", brick is "stuck". Nothing is
  coloured for decoration.
- The panels are a standard Mac app (HIG, system controls, sidebar/content/inspector), so the office can be loud.
- Rows and hairlines, not cards. Content of unequal weight gets unequal space.
- The warehouse is a believable building: real proportions, real materials, and daylight that does the work. It is never
  a toy, a board game or a neon sign.

## Colors

**Strategy:** the panels are restrained: neutral, with three state colours (fern, lamp, brick) and one info blue.
The warehouse is mostly its materials: grey concrete, white paint, black steel, old cream paint and rust, warm wood. One
painted accent per department is used sparingly, and the crane's yellow is the one loud colour. The four states keep the
same meanings as in the panels, so "waiting" and "stuck" look the same in both.

**Light or dark:** follows the system appearance. The owner uses HQ at a desk by day and leaves it running
overnight, so both matter. The office has its own day/night (from the clock) whatever the panel appearance is.

**Panel tokens in dark appearance** (same names, used through an asset catalog with Any/Dark variants):
- `surface` #1F1C1B, `surface-raised` #2A2624, `text` #F2EDE6, `text-muted` #A39A92, `separator` #3A3431;
- `primary` #6FAE63 (fern brightened for dark surfaces). Its fills carry ink #1E1A1D text (6.5:1), where light
  mode puts white text on #3F7A47 fills (5.1:1);
- `accent` / `warning` #E8A33D, `error` #EE8172, `info` #7FA9D1;
- `needs-you-row` #3A2E1C, `banner-error` #3D2421.

**Increase Contrast:** `separator` becomes #6E6660 (dark #A39A92), and the two tinted rows, `needs-you-row` and
`banner-error`, become plain `surface`; their icon and words carry the meaning.

Neutrals lean 2–4% warm instead of pure grey, so the panels sit well beside the warehouse's wood and brick. Dark surfaces keep hierarchy by lifting `surface-raised` one step, not by inverting.

**Contrast:** the panel state colours are darker than the status marks (waiting #FFAE2E becomes #9A6110 on light
panels, stuck #F0523E becomes #A63A2C), because the bright ones fail on light surfaces. Over the scene, every badge and
status mark sits on its own opaque plate with a 1px edge, so it reads on white wall, concrete and night alike. Names on
the floors are dark letters on wool; standing boards have pale letters on a band of the department's colour (ink on People & admin's light blue). Every text pair meets WCAG AA (4.5:1 for body, 3:1 for 15pt+ semibold). `text-muted` is never used
for anything the owner must act on. Status is never colour alone: each state also has an SF Symbol and a word.

**Status map** (panels, office and menu bar agree):

| State | Colour | SF Symbol | Office |
|---|---|---|---|
| Working | text | `circle.fill` (small, `primary`) | typing / reading at desk |
| Needs approval or answer | lamp | `exclamationmark.circle.fill` | "!" over the head, lamp-amber |
| In review | text-muted | `eye` | at QA's corner or the Tech lead's desk |
| Stuck / failed | brick | `exclamationmark.triangle.fill` | red cloud |
| Asleep (limit) | info | `moon.zzz.fill` | "zzz" |
| Paused | text-muted | `pause.circle` | sits back, hands off keyboard |
| Done | fern | `checkmark.circle.fill` | wave |
| Unknown event | text-muted | `questionmark.circle` | grey "?" |

## Typography

SF Pro and SF Mono, from the system, because the brief asks for an SF Pro scale and HIG behaviour. **Tradeoff,
stated once:** SF Pro gives HQ nothing of its own. Every Mac app shares it, so HQ's character must come from the
warehouse itself. That's deliberate: the panels should feel like they
came with the Mac.

- **Scale** (macOS points, a pruned version of the system text styles so levels differ by more than weight):
  title 22 semibold (window and Report titles), section 15 semibold, headline 13 semibold (row titles), body 13
  regular, label 11 medium (metadata, column headers, badges), mono 11 (logs, branch names, commands, counts).
- Use SwiftUI text styles mapped to these sizes so Dynamic Type and accessibility sizes in Settings still scale.
- Numbers that change (usage, counts, durations) use `monospacedDigit()` so they don't jitter.
- Sentence case everywhere. No all-caps labels and no letter-spaced kickers.
- **Painted lettering:** the signs in the hall and the stencilled bay numbers use HQ's own plain capitals
  (`Art/blender/warehouse/letters.py`), painted flat like real wayfinding. Department and room names and bay numbers only,
  never in a panel and never for status text.
- **Speech bubbles** are billboards in SF Pro 13pt at the default zoom. Their size on screen never goes below 11pt,
  however far the camera is; when there's no room they fold into the status sign. Bubbles hold at most 28 characters
  and truncate with `…`. The full text is in the inspector, where it's also exposed to VoiceOver.

## Layout

- **Main window:** `NavigationSplitView`. Sidebar (Task board, Inbox, Reports, Usage) 220pt by default, the office
  as content, the employee inspector trailing at 300pt. The office never sits in a card; it fills its pane edge to
  edge on a plain backdrop: #E4E3DF by day, #14171D at night, easing between them at dusk.
- **Grid:** 4pt base, 8pt rhythm. Row padding 8×12, section gaps 24, window margins 16 (20 in sheets). Rows are
  28pt (compact lists) or 44pt (Inbox and Reports, two lines). Everything aligns to a shared leading edge; text
  is left-aligned, never centred except single-line empty states.
- **Task board:** five columns of rows (not cards) with a 1px `separator` between items. The column header is
  label style with a count in mono.
- **Density:** compact by default, matching Finder and Mail list densities. The owner scans; nothing needs to be
  big.
- **Window sizes** are remembered. The minimum main window is 900×600; below that the inspector collapses first.

## Elevation & Depth

Panels are flat: system window chrome, sidebar vibrancy only where macOS provides it (the sidebar material),
nothing else translucent. Depth comes from `surface` vs `surface-raised` and 1px separators. Sheets and popovers
use the system shadow. In the panels there is no glow, and no zero-offset coloured shadow anywhere.

In the warehouse, depth is real: baked light and ambient occlusion for the building, one real-time sun that follows the
clock and falls in shafts through the ridge skylight, soft shadows, and soft reflections on the polished floor. Only
screens, bulbs and the sky are light sources. A little air down the length of the hall is fine; bloom, fog over
everything and glowing objects are not.

## Shapes

- 4pt: buttons, text fields, badges, the status pill in the menu bar.
- 6pt: selected or tinted list rows, banners.
- 10pt: sheets and popovers (inner elements follow inner radius = outer radius − padding).
- Warehouse: real sizes in metres, with only the small bevel a real edge has (2–10 mm on furniture, more on cushions).
  Speech bubbles use the 6pt corner.

## Components

- **Buttons:** system `.bordered` and `.borderedProminent` with `primary` as the app accent. One prominent button
  per view at most. Verbs name the outcome: "Approve plan", "Merge into main", "Allow once", never "OK" or
  "Continue".
- **Needs-you row** (Inbox approvals and questions): a `needs-you-row` tint, a lamp-amber
  `exclamationmark.circle.fill`, a small render of the employee's head or toolbot face (24pt) as the avatar, the exact command or
  question in mono, and Allow once / Always for this employee / Deny inline. No modal.
- **Inbox lists** (owner change 13): a segmented control at the top, "Waiting for you" and "Decided by the CEO". Only the first has a count
  and lamp rows. A CEO decision is a plain row on `surface`: what it chose in `headline`, the question under it, then why and the rule in
  `label`, with the goal and the time. "Overturn" shows only while it still can; "Next time ask me" always. No colour, no badge: nothing
  here needs the owner. Empty: "The CEO hasn't decided anything yet."
- **An escalated card** starts with the CEO's recommendation as its one prominent button ("Do what the CEO suggests: …"), then the other
  options, then the owner's own words.
- **Settings → Approvals:** three groups in the owner's words. "Always you" has a lock symbol and no control. "You, unless you hand it over"
  has a picker per row (Ask me / The CEO decides). "The CEO decides" is a list, with the owner's "ask me" rules under it, each with Remove.
- **Settings → Models → Brains:** a row per brain: its name, then where it stands in `label` with a symbol (circle for off, tick in fern for
  Ready, triangle in brick for Failed), and one button for the next step. Turning on and installing open a sheet first; the command to be
  run is in `mono`. The installer's words show in a small box only while it runs or after it failed. No logos and no provider colours.
  The ones in use come first with a drag handle and "Main" or "Then" in `label`; the "…" menu has Move up, Move down, Check again and Turn
  off, so dragging is never the only way.
- **Your brains (first launch):** two steps in the readiness sheet before anything else: one question with three radio buttons and a plain
  note on what that choice means, then the same rows as in Settings. Back and Done at the bottom.
- **Banners** (listener down, canary failed, store failed): full-width under the toolbar, with the code, one
  sentence, a "last checked" time in label style and one fix button. They never cover the office.
- **Empty states:** one plain sentence and, when useful, one action. "No approvals waiting. Your team is working." While work is paused, every empty state and the menu bar say so ("Work is paused: …")
  "Nothing in review." "No goals yet. Press ⌘N to give the CEO one."
- **States:** every control has hover (system), a visible focus ring (system `focusable` with the accent), pressed,
  and disabled (50% opacity plus the reason in a help tag). Loading shows the real step ("Cloning repo…"), never a
  bare spinner for more than 1 s.
- **Appearance** (Staff window, per employee): Human or Toolbot, side by side as two live previews; for Human also hair, skin
  tone and clothes. It changes at once and never asks for approval, because it changes nothing but the look.
- **Staff window:** rows grouped by department under section headers (department name and headcount in
  `label` style), permanent before temporary. The level is a text badge ("Junior", "Mid", "Senior", "New") in
  `label` style on `surface-raised`, never a colour. The workload chart (Swift Charts) uses `primary` for
  working and `text-muted` for ready, with no other colours; the training-score history is a small line in
  `primary`.
- **Watch:** a read-only pane, never a second editor. Code and the live diff in `mono` with system diff colours
  (added lines on a faint `primary` tint, removed on a faint `error` tint, always with +/− in the gutter); command
  output in a terminal-style pane on `surface-raised`, `mono`, latest line pinned. Previews sit on `surface` with
  a 1px `separator` frame and a label-style caption ("Saved 10:42 · index.html"). The watch wall is a 2×2 grid
  of these panes, each headed by the employee's head and name.
- **Meeting view:** rows, not chat bubbles: the agenda first, then each position as a section (avatar, name,
  recommendation in `headline`, pros / cons / risks / cost / effort as short labelled lines), then the discussion
  as dated rows. The decision card in the Inbox is a needs-you row with one line per option and its supporters;
  its buttons name the outcome ("Choose Vite", "Something else…", "Ask another round").
- **Long content:** Report Markdown wraps at 72 characters for reading; logs scroll and keep the latest line
  pinned; long branch names truncate in the middle.

### The app's icon (owner change 17)

The company as a network of seven people in the shape of a house, on a deep teal tile: white dots, pale mint lines, and the CEO's
dot on top in amber, a third larger. `Art/icon/make-icon` draws it and holds its colours, which are the icon's alone and not
panel tokens. The menu bar shows the same house without the cross-brace, in the menu bar's own colour; a problem or a pause
replaces it with its symbol. Don't redraw it by hand, put it on another tile, or use it as a button.

## The warehouse (owner changes 9 to 12 and the owner's additions; replaces the garage)

**The design:** one original building, the **honeycomb hall**, in `docs/gate-warehouse/`. The reference photos are
inspiration, not a target: no matching camera angles, layouts or recognisable details. **The owner approved the hall on
23 December 2026.** Owner change 10 makes it work for human-looking employees and toolbots together; that look, in
`docs/gate-warehouse/round-3/`, was **approved on 24 December 2026.** Owner change 11 rearranges the hall; the new layout is in
`docs/gate-warehouse/round-4/` and was **approved on 24 December 2026,** with the rooms and movement added below. **Owner change 12** gives it more room: half as large again, wider ways, pods
of four, a bigger lounge and a kitchen; the pictures are in `docs/gate-warehouse/round-5/`. Two lighter variants show the same hall raw (block walls, worn grey steel, trestles,
painted outlines instead of rugs) and at golden hour (brick all round, darker wood). The first round (`first-round/`
there) was too close to the photos; the garage directions in `docs/gate-3d/` were **rejected by the owner**. Both are
kept only as a record.

- **Building:** a hall 39.7 m wide, 54.4 m long and 13 m at its highest, in eight bays of 6.8 m. The roof is a sawtooth: each bay is one tooth,
  tin on the slope and glass on the steep side. Bottle-green riveted steel with old paint, laced columns on concrete feet
  with stencilled bay numbers, white-washed side walls with arched steel windows, and a brick far wall with a round window
  that is a working clock.
- **Gallery:** L-shaped, along the two walls farthest from the overview camera, never along the near ones. Oak floor, thin
  cable railings, the glass meeting and training rooms.
- **The stair** is the landmark: curved black steel with oak treads, around a living tree. It stands in the middle, against the
  far gallery, right behind the lounge, with the coffee bar on one side and the robots' lift on the other.
- **Layout,** seen from the entrance, far to near (`Art/blender/warehouse/floorplan.py` has the numbers):

  | Row | Left, door side | Middle | Right |
  |---|---|---|---|
  | Far gallery, upstairs | Meeting room | Lift stop, stair head | Huddle rooms |
  | Under it | Library | Lift, tree and stair | Coffee bar |
  | 4 | Engineering, quality and security | Lounge (between 3 and 4) | Marketing and sales |
  | 3 | Engineering, build and DevOps | Leadership hub (between 2 and 3) | Business |
  | 2 | Product | Design (between 1 and 2) | Data |
  | 1 | People and admin; the door and unpacking spot beside it | Charging dock | Spare bay |

- **Left gallery,** from the door end: the owner's balcony, the training room, the focus booths, armchairs by the windows. Under it: the
  kitchen, two phone booths, the server room. The gallery begins behind the entrance, which is open up to the roof.
- **The robot lane:** 1.2 m wide, at least 60 cm from any desk, dark grey between two yellow lines, always in curves. A loop round the hub, a second round
  Design past the dock and the spare bay, and branches to the rest. Only the lane and the dock's outline are yellow on the floor.
  Nothing stands on the lane.
- **Walkways** for people: plain concrete between two thin white lines, 3 m wide (1.6 m for the last steps to a floor), from the door along the gallery to the Library, to the hub,
  to the lounge, and on to the stair and coffee bar. People may walk anywhere; these are the usual ways. Where one meets the lane
  there is a white-striped **crossing,** and robots give way.
- **The spare bay:** a dashed white outline and its name, nothing else. It says "room to grow", so it never gets furniture for looks.
- **Floors:** each department stands on a six-sided floor 9.2 m across, set out as a honeycomb with 3 m between them (never
  less than 2.4 m), enough for a person and a robot to pass easily. That is only the space they keep: what lies there is a **rug with round corners** (7.3 by 6.4 m) in the
  department's colour calmed with wool, with no outline and no name on it, flush, so there is no edge to roll over. Desks stand in two pods of at most four places: in each, two oak
  tables meet at an angle, with at least 1.2 m clear behind every chair and dock. Chair backs face a shelf, a board or plants, not a walkway. Every
  taken desk has a small plant, and four desks are standing desks with a stool. A desk has a chair if a person sits there, a dock if a robot does, and neither while it's free.
- **Each job has its own setup:** Engineering has two screens a desk, server racks (build) or a shelf of test devices (quality); Design a
  pin-up wall; Data a wall of charts; Marketing and sales phone booths and the leaderboard; People and admin a welcome desk by the
  door; Product and Business one board. Racks and boards never hide the name of the floor behind.
- **Under the galleries** the concrete is darker, so the edge reads from above. The roof's beams throw faint shadows on the floor.
- **Level everywhere toolbots go:** a ramp of at most 1:12 wherever there is a step (the hub has two), the freight lift with its
  stop right by the meeting room, no sill at the door. Humans take the stair or the lift; toolbots never take the stair.
- **Docks:** a charging pad and a low post at the desk. A docked toolbot rises about 27 cm on its
  column, so its face and hands clear the desk; it sinks again before it drives off. The **charging dock** (or charging bay) at the entrance end has a pad for
  every toolbot and spare ones, with a small maintenance corner beside it (a bench, tools, a stool); idle toolbots park there in a neat row, and at night the pads under them glow softly (`hall-pendant`). The lounge
  sofas, Library and coffee bar are for humans, so who is free reads at a glance.
- **One name per zone, on its badge only,** in every view: nothing painted on the floor, no low signs, no hanging signs. Engineering's
  second line says which half it is. A zone where nobody has a desk (lounge, spare bay, charging dock, unpacking spot, maintenance
  corner, garage, play zone, gym) has a small white plate with its name. Fly and walk show the names within 20 m on the same floor.
  A glass room keeps the one word on its own wall.
- **The unpacking spot** by the door: an open crate whose front folds down into a small ramp. HR stands there when someone new comes.
- **The outbox** by the door: an oak shelf along the wall with one brown-paper parcel on it for each thing waiting for the owner. A parcel opens its card. Whoever
  waits stands there with the item in hand. An empty shelf is good news, so it carries no decoration.
- **The Shipped wall:** framed cards on the brick under the clock, name and date, in even rows, newest first. Thin oak frames, white mats.
- **The server room:** glass, under the left gallery behind Engineering. One small light per live run: `leaf-mid` running, `sign-waiting`
  waiting, `sign-stuck` on an error. Dark racks when nothing runs. These lights are state, so they may glow, faintly.
- **Next hire:** white floor tape and a small stand in the spare bay. The tape lights up (`hall-pendant`) when HR opens a role.
- **The owner's balcony** at the door end of the left gallery: a sofa, a lamp, a plant. The window opens on its view, then eases to the overview.
- **The crane** is one slim yellow lattice girder with a hoist, parked over the far gallery. It moves only to
  lower new desks into the spare bay or while a new bay is being built. The overview doesn't draw its rails over the entrance.
- **Cameras:** three, in the office bar's Move control: overview, fly (**F**) and walk (**V** goes in and back), easing over about 900 ms (a
  fade with Reduce Motion).
  - *Overview* (default): high 3/4 from the entrance corner. The roof and the two walls nearest the camera are
    not drawn, so the floor and people are always in sight. The
    hidden roof still shades the hall, so the light is the same in both views.
  - *Walk:* eye level (1.65 m), a wider lens, the whole building drawn, a soft shadow at the owner's feet. Drag looks round, and right is right; W A S D or the
    arrows walk at 2.5 m a second, Shift at 5. Walls, desks and railings stop the owner gently; walking into the stair anywhere leads over it, the lift
    asks for a floor.
  - *Fly:* anywhere inside, at any height, at least 20 cm from everything (12 cm in doorways and rooms), 8 m a second, Shift 20. Q and E go down and up, pinch forward and back.
  - Starts and stops are eased and the horizon stays level. "Comfort" in Settings, Office, slows everything to about half; "Speed" goes from half to double.
  - *Mouse-look:* a click on an empty place in Walk or Fly hides the pointer, and moving the mouse looks round. A small caption says that Esc lets go.
  - *Never silent:* "Press V to walk or F to fly" for W A S D in the overview, "Getting the office ready…" while Fly can't start. ⌥⌘M shows a plain
    table at the top left with what the keys and the camera do; it is off by default.
  - In the overview, drag orbits, two fingers pan, pinch and scroll zoom. A double-click goes to that place in every view.
- **The east wing** (owner change 15): 14 m wide behind a glass wall, in the hall's own steel, glass and brick. Garage with four parked cars, play
  zone, gym, a mezzanine on the outer side. Everything is there from the first day (owner change 18). At night the garage has two showroom
  lamps and the aquarium glows; the rest is dark. On the roof terrace, and only there, a flat made-up skyline in three paler rows stands behind the rail.
- **An item switched on again** is carried in under the roof, by the crane or from the garage's door, and let down on its place in 3.6 s. With Reduce
  Motion it is simply there. One that is switched off is gone at once.
- **Office items page:** one section each for Furniture, Tech, Gym, Play zone and Rooms; per item its name, a `label` line on what or where it is, and a
  small switch. No levels, numbers or cards.
- **Finding the way:** Go to (⌘K) and the map (M) are panels in the app's own style, on `surface-raised` with a `separator` edge, never part of the
  scene. The map is 172 pt wide at the bottom left: department accents at 40%, rooms as thin outlines, the owner as a fern dot with a wedge
  for where they look. One caption at the bottom middle says where the owner is, or the place Tab has stopped at, or the lift's floors.
- **Doors:** the glass rooms have black-framed sliding doors that open within 1.5 m of anyone, in about 450 ms.
- **Manners:** whoever the owner walks up to turns their head and nods once; their hands go on working. Nobody walks through the owner.
- **Light follows the owner's local clock,** never the weather: morning (low, cool, through the east windows), noon (high and white, in bands through
  the roof's glass), golden hour (low and warm through the west windows) and night (dark blue glass overhead, pendants only where someone
  works, desk lamps, the charging pads, the clock lit from inside). The clock always shows the owner's real time. It eases between them.
- **Departments** are areas of the hall, not rooms: a floor, its desks and one accent colour in a few places (the edge band,
  the board, a planter). A department is
  recognised by its name, place and furniture, never by colour alone.
- **Department badges:** hexagons in the overlay, in the app's own style: a white plate, the department's icon and name, the number
  busy there, and in the same plate a lamp-amber part with how many of them wait for the owner, shown only when it isn't zero. One plate per zone, never two stacked. They sit beside the floor. In every camera
  and window size, badges and floating marks never cover anyone at their place or each other: they step aside, and a mark that moved keeps a thin line to its owner. Engineering has one for each half. **B** hides and shows
  them. V and B do nothing while a text field has the focus, and both are in the View menu.
- **The hub:** an oak platform with round corners (8.6 by 7 m) one low step up in the middle of the hall, with two ramps, the CEO and Chief of staff at one long desk, and three
  screens on real stands with the live Task board, Activity and Usage. From far away they show shapes and one large
  number each; close up, the real rows.
- **Rooms:** a glass meeting room (a long table, chairs on one side and docks on the other, the decision card on the screen), a glass
  training room, two huddle rooms and three felt-lined focus booths on the gallery, the Library (cubby-shelf wall and reading
  chairs) and a long wooden coffee counter under it, a kitchen on the door side, the lounge (three sofas, two armchairs, two poufs) on its own floor at the tree, and the entrance: a big
  sliding door with a welcome mat that opens when temporary hires arrive or leave.
- **The company dog** follows the owner's figure when it is there. Otherwise it visits whoever has been working longest without a break, wanders between the desks on the way, and
  sleeps on a rug when the office is idle. It never stands for a state, so nobody has to watch it to know something.
- **Hierarchy:** the building is the largest thing, then the hub, stair and crane, then furniture, then the team, then
  small things. Leave floor empty on purpose; a quiet area is not a gap to fill.
- **The team** (owner change 10): human-looking employees and toolbots work side by side, always. Every figure is one of
  HQ's AI employees; the look is a setting per employee and says nothing about its work. Both looks share the same states:
  idle, walk (or roll), type, read, think, talk, celebrate, stuck, sleep, arrive and leave.
- **Humans:** natural proportions (about seven and a half heads tall), simple faces, calm everyday clothes, with the top in a
  muted form of the department's colour. Each role has one prop. They sit in chairs. Hair, skin tone and clothes are the
  owner's to change in the Staff window; by default no two permanent employees look alike.
- **Toolbots:** the role's tool on wheels, 0.9 to 1.4 m high, one family. The same round wheel base, cream enamel, brushed
  metal and oak, the department's accent as a band round the base, two slim arms, and the same face screen.
  It is the state: two level dots (focused), two raised dots (thinking), two arcs (happy), a dark "!" on a lit `sign-waiting` screen
  (needs you; a floating "!" joins it only while B hides the badges), two `sign-stuck` crosses (an error, or stuck), two dim `sign-asleep` dashes (asleep or idle). The tool must read as a silhouette, from above too.
- **Coming and going:** a new person walks in through the door; a new toolbot comes in a crate and switches on. In the owner's evening
  idle people go home and idle toolbots charge; whoever is on a task stays, under a desk lamp.
- **In the overview only,** every figure is drawn 15% larger. The walk-in view has true sizes.
- **Temporary hires** copy their role's look, with their number on the nameplate; a toolbot also carries a small "new" tag.
- **The owner's own figure** is separate and off by default (Settings). When it's on, it appears only while the owner is
  using HQ: at the Inbox desk by the hub when something waits, in a meeting they joined, or by a department they watch. It
  leaves by the door.

  | Role | Default look | Toolbot | Human's prop |
  |---|---|---|---|
  | CEO | human | conductor, with a baton | baton |
  | Chief of staff | human | clock and planner | planner |
  | Product manager | human | signpost | tablet |
  | Business analyst | toolbot (not in the owner's list) | rotary card index | index cards |
  | UX researcher | human | reel-to-reel recorder | notebook |
  | UI/UX designer | human | drawing tablet and stylus | stylus and tablet |
  | Brand designer | human | paint palette | palette |
  | Tech lead | human | drafting board | rolled blueprint |
  | Frontend developer | toolbot | monitor on an arm | laptop |
  | Backend developer | toolbot | server rack | mug |
  | Mobile developer | toolbot | phone | phone |
  | DevOps engineer | toolbot | conveyor with crates | wrench |
  | Security engineer | toolbot | padlock | padlock |
  | QA engineer | toolbot | magnifier | magnifier |
  | Technical writer | toolbot | open manual | manual |
  | Data analyst | toolbot | chart easel | printed chart |
  | Data engineer | toolbot | pipes and a valve | tool belt |
  | ML engineer | toolbot | light bulb | light bulb |
  | Market researcher | toolbot | telescope | newspaper |
  | Financial analyst | toolbot | adding machine | calculator |
  | Operations manager | toolbot | cogs | keyring |
  | Strategy | human | globe | rolled map |
  | Marketing manager | human | stage spotlight | poster |
  | Content writer | toolbot | typewriter | pen and pad |
  | SEO specialist | toolbot | radar dish | compass |
  | Social media manager | toolbot | megaphone | megaphone |
  | Sales representative | human | sample case | briefcase |
  | Customer support | human | switchboard with a headset | headset |
  | HR / recruiter | human | clipboard and badge | folder and badge |
  | Legal assistant | human | stamp on a ledger | law book |
  | Executive assistant | human | desk bell and calendar | diary |
  | Intern | toolbot | little cart | backpack |
- **Status marks** are for humans; a toolbot's face carries its state, and the zone's badge counts both. They sit over the head in the overlay, flat and in the app's style: "!" in ink on a `sign-waiting` disc; the
  red cloud, "zzz", the wave and "?" on a white plate. They keep a size of at least 18pt on screen in both cameras, they
  stay when B hides the department badges, and they never glow. Only a status mark may be amber or red in the overlay.
  The pose says the same thing: hands forward is typing, hands on head is stuck, head on the desk is asleep.
- **Movement shows real work** (owner's additions, 24 December): a folder or a tray travels with a handed-over task; hands type while a tool
  runs, eyes read while it reads, a hand goes to the chin (a slow blink on a robot) while it thinks. A waiting robot bobs 2 cm, slowly. An
  error is one small grey puff and then QA walking over; nothing flashes. A shipped goal gets one chime, one card hung by the crane and one
  high-five. With no task, and only then: a stretch, a sip, a tidied desk, a polished tool.
- **Asking the CEO** (owner change 13): while the CEO thinks about an employee's question, that employee walks or rolls to the CEO's desk on
  the hub, talks, and goes back. No mark and no parcel: the owner isn't needed. Only the owner's items go to the outbox.
- **Camera manners:** a click glides to the employee, "Follow" stays with a task as it changes hands, Esc goes back to the overview; inside, it first
  stops following, then leaves the room.
- **Monitors** show the real state, simplified: lines filling in, green for passing tests, red for errors, dark when
  nobody works there.
- **Signs of life,** only from real events: cups pile up during a long task and go when it's done; the night shift
  brings a desk lamp and a pizza box; a celebrating person rings the wall bell.
  Reduce Motion turns the animated ones off.
- **Growing:** the crane first lowers new desks into the spare bay. When that is full, the hall gets longer at the entrance end: the
  crane rolls there, a bay with its tooth of roof goes up, then the desks arrive (about 3 s, or a fade with Reduce Motion), and the camera eases out to fit. A new mezzanine floor comes
  only when the lot is full, with the switcher at the pane's top left ("Floor 2 · 3 working · 1 waiting"). An empty bay
  dims its lights and keeps its shape; it is removed after 7 days, never below the starting hall.
- **Materials and light in the app:** physically based materials for concrete, steel, wood, glass, fabric and leaves;
  lightmaps and ambient occlusion baked in Blender for the building; one real-time sun and image-based light on top.
- **Animation:** 60 fps while something moves, a lower rate when nothing does, and nothing drawn while the window is
  hidden. Walking is about 1.4 m a second. A Report's celebration plays once.
- **Truth rule:** humans, toolbots, screens and signs change only from engine events, through the tested `EngineEvent` → state
  mapping. When nothing happens, they idle. A sample or a preview may invent numbers; the app never does.
- **Making it:** Python scripts in `Art/blender/`, run by Blender in the background, make every model; `.blend` sources
  and USDZ exports live in `Art/` with the Reality Composer Pro project. Repeated furniture is instanced. Everything is
  made for HQ or is CC0 and listed in `LICENSES.md`. Nothing may look like generated stock 3D.

## Do's and Don'ts

- Do give every state an icon and a word as well as a colour.
- Do write labels as a person would, short and specific: "Waiting for you: npm install", not "Action required".
- Do keep one prominent button per view, and name its outcome.
- Do test every window in light and dark appearance, at the largest accessibility text size, and with Reduce
  Motion on.
- Do check every badge, painted sign and pose in the overview and the walk-in view, in the morning, at noon, at golden
  hour and at night.
- Don't use emoji as icons, sparkle or "AI" decoration, purple or blue-to-purple gradients, glass panels
  everywhere, or centred layouts.
- Don't put content in cards, and never nest a card in a card. Use rows, separators and sections.
- Don't colour anything that isn't a state. Fern isn't a brand colour to splash; it means "selected or yours".
- Don't add "fake busy" motion, progress rings or sparklines without real data behind them.
- Don't put neon, glowing strips or floating holograms anywhere, and don't let department colours into a panel.
- Don't make anything look like a toy: no big heads, no candy colours, no low box floating in empty space.

## Motion

- **Approach:** minimal-functional in the panels; the office is the only expressive surface.
- **Easing:** enter ease-out, exit ease-out, move ease-in-out.
- **Duration:** micro 80 ms (hover, press), short 150–200 ms (rows appearing, banners), never over 250 ms in the
  panels.
- **Reduce Motion:** panels cross-fade instead of sliding. In the warehouse, people and toolbots fade from place to
  place instead of walking or rolling, hold one still pose per state, bubbles appear without popping, and the camera fades out and in (0.4 s) instead of travelling. The
  state is still shown; only the motion is reduced.
- **The one authored moment:** when a Report lands, the team stands and waves, once, together. It plays
  once per Report, and never loops.

## Copy rules

- Sentence case. No exclamation marks except the "!" sign. No "Unlock", "seamless", "supercharge" or "AI-powered".
- Name people and things: "Dev is waiting for you to allow `npm install`" rather than "An agent requires
  approval".
- Errors say what happened, then what to do, with the code in mono: "HQ-GIT-002: the clone failed because the disk
  is full. Free 2 GB and press Retry."
- Times are relative under a day ("4 min ago") and absolute after that.

## Decisions Log
| Date | Decision | Rationale |
|------|----------|-----------|
| 2026-12-19 | Initial design system created | /design-consultation from the brief (§5), the design doc and design knowledge; no web research; outside voices skipped (Codex not installed) |
| 2026-12-19 | SF Pro and SF Mono from the system | the brief asks for an SF Pro scale and HIG; character comes from the office instead (tradeoff stated in Typography) |
| 2026-12-19 | Panel state colours borrowed from the 16-colour office palette | one object, not an app with art pasted in; colour always means state |
| 2026-12-19 | Rows and hairlines, no cards | Things and Mail density; avoids the generated-dashboard look |
| 2026-12-19 | HQ Pixel, our own 5×7 bitmap font for bubbles | keeps bubbles pixel-true with no font licence; full text stays accessible in the inspector |
| 2026-12-19 | 16×16 tiles, 16×24 characters (provisional) | settled at gate 1 Q5 with the /design-shotgun samples |
| 2026-12-19 | Gate 1: art direction A (studio pods, 16×24) with C as the night look | owner's choice from the `docs/gate1/previews` samples |
| 2026-12-19 | Layered sprites: outfit per department, accessory per role | 32 roles and up to 60 people must stay distinct inside the 16-colour palette (owner changes) |
| 2026-12-19 | The office is a growing building of wings and floors | owner change 4; replaces the fixed 32×20 map |
| 2026-12-23 | Owner change 8: a 3D garage replaces the pixel office. The four pixel-art rows above are superseded (16-colour palette, HQ Pixel, 16×16 tiles, layered sprites) | owner's decision; /design-consultation steps applied to the change file, which answers its questions; no web research |
| 2026-12-23 | Amber and red glow only on status signs; every sign has a dark plate | the first renders put amber on the hub and the Library, and lost the red cloud against brick |
| 2026-12-23 | Hexagon signs above the neon, not over the bay | in the first renders they covered two people in every bay |
| 2026-12-23 | Three directions rendered; A recommended | mini gate before M5; the owner chooses |
| 2026-12-23 | Owner change 9: a real converted warehouse replaces the garage. All three garage directions are rejected, and the four rows above are superseded | owner's decision: the samples looked like a toy, with neon everywhere, no daylight, no height and too much clutter at one scale |
| 2026-12-23 | Badges and status marks are drawn in an overlay in the app's own style; B hides the department badges, but a person's status mark stays | the scene has no glowing signs, and "waiting for you" must never be hidden by a view setting |
| 2026-12-23 | Painted signs are dark letters on white with a band of the department's colour | muted accents aren't readable as lettering on every wall |
| 2026-12-23 | Three warehouse directions rendered in `docs/gate-warehouse/`; A recommended | second mini gate before M5; the owner chooses |
| 2026-12-23 | Owner's clarification: the photos are inspiration, not a target. One original design, the honeycomb hall, leads the mini gate; raw and golden hour are variants of it; the three rows above about directions and white sign boards are superseded | the first round matched the photos too closely |
| 2026-12-23 | The owner approved the honeycomb hall as it is in the main design; raw and golden hour are not used | owner's answer at the mini gate |
| 2026-12-23 | Owner change 10: human-looking employees and toolbots work side by side; the look is a setting per employee. The people in the earlier renders are superseded | owner's decision, with the correction of 23:54 |
| 2026-12-23 | A toolbot's body is its tool, not a robot with a tool in its hand; everything else is one family | the role has to read from above, where hands are a few pixels |
| 2026-12-24 | A toolbot rises on its column at a desk dock | at driving height the desk and its screens hid its face |
| 2026-12-23 | Hanging signs hang over a floor's back left corner | over the middle they would cover the woven name of the floor behind |
| 2026-12-24 | The owner approved the round 3 look, with a toolbot Business analyst, figures 15% larger in the overview, and no low signs there | owner's answer at the mini gate |
| 2026-12-24 | Owner change 11: a new layout, a robot lane, a spare bay, break places by look, one name per zone. The hanging signs and the painted hexagon paths are superseded | owner's decision; the paths looked like a board game and each zone had four or five labels |
| 2026-12-24 | The tree, stair and lift move to the middle of the far gallery | the lounge can then be at the tree, the lift at the meeting room, and Product between Engineering and Design |
| 2026-12-24 | The lane is the one yellow line on the floor, in curves | straight pieces drew the honeycomb again |
| 2026-12-24 | A robot's status is on its face screen, not over its head | owner's decision; the badge's amber count covers the view from far away |
| 2026-12-24 | The owner approved the round 4 layout as rendered, and a floating "!" over a waiting robot while the badges are hidden | owner's answer at the mini gate |
| 2026-12-24 | Added the outbox, Shipped wall, server room, next-hire stand, owner's balcony, one badge per zone, and movement tied to real events | owner's decision; every object stands for something real |
| 2026-12-24 | Owner change 12: about 1.75 times the floor, 3 m walkways, pods of four, a kitchen, a bigger lounge, standing desks, desk plants, a maintenance corner | owner's decision: round 4 felt crowded |
| 2026-12-24 | Owner change 13: the Inbox shows only the owner's decisions; the CEO's are a second, quiet list | owner's decision: too many cards reached the Inbox |
| 2026-12-24 | Owner change 16: faster walking and flying, right looks right, mouse-look, the stair leads the owner, ⌥⌘M | owner's decision after not being able to move (trial finding 26) |
| 2026-12-24 | Owner change 14: fly and walk anywhere, Go to, a map, saved views and glass doors that open | owner's decision: "I should be able to go anywhere in the office" |
| 2026-12-24 | Owner change 15: an east wing (garage with four parked cars, play zone, gym) in the hall's own steel, glass and brick, and five office levels; drawn in round 6, built after the owner's yes | owner's decision; perks show real breaks only, cars are HQ's own designs, arcade games are made up |
| 2026-12-24 | The owner approved round 6. Rugs and one wood platform replace the hexagon floors, and each zone's only name is on its badge | owner's answer: "the badge only, no painted floor names" |
| 2026-12-24 | The focus booths move to the left gallery, and the outbox to the wall beside the door | quiet stays away from the lounge and coffee bar, and nothing hides the parcels |
| 2026-12-25 | Owner change 18: no office levels. Every item stands in the office from the first day, with a switch each; extra building floors are called "Floor 2", not "Level 2" | owner's decision: "remove all the upgrades or levels in the office and just update all of them now" |
