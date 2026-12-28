# HQ

A native Mac app: a 3D warehouse office where every employee is an AI agent. You give the company a goal; it plans, builds, reviews and
writes a report, and asks you before anything that matters. It works with the AI subscription you already have.

**HQ is unofficial.** It isn't made, checked or supported by Anthropic, OpenAI or Google. It starts their own command-line programs on
your Mac, signed in as you, so each provider's terms and limits apply to what you do with it. Everybody uses their own account: HQ has one per
service, and no way to add a second. There is no ready-made app to download; you build it yourself.

## What you need

- A Mac with Apple silicon and macOS 26 or later
- Xcode 26 or later, opened once and selected: `sudo xcode-select -s /Applications/Xcode.app`
- Homebrew (https://brew.sh), which gets XcodeGen and SwiftLint for you
- At least one of these, with your own subscription. HQ can install it and start its sign-in:
  - **Claude Code** (recommended: HQ can check each of its steps before it happens)
  - **Codex**
  - **Gemini CLI**, with a Google work or school account; it stopped taking personal ones in June 2026
- Optional: [gstack](https://github.com/garrytan/gstack), whose planning and review skills the employees then use

## Install it

```sh
scripts/bootstrap        # gets XcodeGen and SwiftLint if they are missing, and makes HQ.xcodeproj
scripts/doctor           # says what is still missing, and how to get it
scripts/install          # builds HQ and puts it in /Applications
```

Open HQ. It asks which brain you use mainly and who takes over when its plan is used up, and takes you through installing, signing in and a
short self-test. Then press **Run demo goal**: it uses recorded employees and none of your plan.

To update, get the new files and run `scripts/install` again.

## What it does with your things

- **Your data stays on your Mac,** in `~/HQ` and `~/Library/Application Support/HQ`. HQ has no server, no account and no telemetry.
  What an employee reads for a task goes to the provider of its brain, as when you use that program yourself.
- **Employees work in copies.** Nothing is merged into your project, pushed, sent, posted or bought without you.
- **HQ never sees your password or sign-in token,** never uses a paid API key and never pays to go on.

HQ is under the MIT licence: you may use, change and share it if you keep the notice in `LICENSE`; it comes without a warranty.

The rules are in `CLAUDE.md` ("Guardrails"), the plan in `docs/plan.md`, the look in `DESIGN.md` and the licences in `LICENSES.md`. Some of
these mention the first owner's own briefs and pictures of earlier rounds, which aren't in a shared copy.

## Working on HQ

```sh
open HQ.xcodeproj        # then press ⌘R
```

`HQ.xcodeproj` is generated from `project.yml` and is not committed; re-run `scripts/bootstrap` (or
`xcodegen generate`) after pulling. `scripts/install` does it by itself.

## Build and test from the terminal

```sh
xcodebuild -project HQ.xcodeproj -scheme HQ -sdk macosx -destination 'platform=macOS,arch=arm64' test
swift test --package-path Packages/HQEngine     # the engine alone, fastest
swift test --package-path Packages/HQScene       # the 3D office, drawn without a window
swiftlint lint --strict && xcrun swift-format lint --strict -r App Tools Packages/HQEngine
```

### The demo goal

The demo goal runs on recorded employees, so it needs no `claude` sign-in and uses no quota. The first launch's
readiness sheet offers **Run demo goal** first; it plans, holds on an approval (answer it in the Inbox or from the
notification), fails QA once, fixes it and writes a Report. The same run as a test:

```sh
swift test --package-path Packages/HQEngine --filter DemoGoalTests
```

### Live checks (use your Claude subscription)

```sh
swift run --package-path Packages/HQEngine hq-canary run --confirm   # the CLI self-test: two short haiku runs
HQ_LIVE_CLAUDE=1 swift test --package-path Packages/HQEngine --filter LiveClaudeTests   # a tiny real goal, and one with two dependent build tasks
```

Both run only in HQ's scratch folders or a fresh temporary root, never in one of your projects.

## Controls

| Control | Where | What it does |
|---|---|---|
| **⌘N** | File menu, toolbar | a new goal: its project, priority and, if you like, a budget |
| **⌘1 to ⌘8** | View menu | the pages: Office, Task board, Inbox, Reports, Usage, Office items, Activity, Meetings, even with the sidebar hidden (⌃⌘S) |
| A goal in the sidebar | sidebar | only that goal's tasks, or its Report when Reports is open |
| **⌘[**, **⌘]** | View menu, toolbar | back and forward |
| **⌘I** | View menu | what waits for you |
| **⌥⌘1 to ⌥⌘9**, **⌥⌘I** | View menu | the first nine desks of the floor you see; the inspector |
| **⇧⌘S**, **⌥⌘W**, **⌘,** | Window and HQ menus | Staff, the watch wall, Settings |
| **⌘O** | Reports | the Report in its own window. Open in Xcode, VS Code or Cursor shows only what is installed |
| **Pause everyone** | toolbar, View menu, menu bar | pauses every unfinished task; grants are kept |
| **Let everyone carry on** | the same places, after it | resumes the tasks that were paused together, each in its own session; one you had paused before stays paused |
| **Emergency stop** (⇧⌘.) | menu bar | pauses every task, ends every running process, and revokes every grant, single-use and "always" |
| **Allow once / Always for this employee / Allow <domain> for this run / Deny** | Inbox | answers a held call; "always" makes a grant for that one simple command, listed for revoking later |
| **Copy diagnostics** | Help menu | puts a redacted bundle (versions, readiness, banners, recent log lines) on the clipboard |

## The office

| Control | What it does |
|---|---|
| **V**, **F** | walk into the hall and back; fly through it |
| W A S D or arrows, Shift, Q and E | move, faster, down and up (while flying) |
| **⌘K**, **M**, **⌘D** | go to a place or a person by name; the map; save this view |
| Tab, then Return | place by place, and go there; **?** shows all controls |
| **B** | hides or shows the badges |
| Click a person | glides to an employee and opens their card; **Follow** stays with the task through every hand-over |
| **Space** (overview) | pauses the chosen person, or lets them go on |
| **Esc**, **⌘0** | one step back (stop following, leave the room, the overview); straight to the overview |
| Drag, two fingers, pinch | turn, move and zoom; a double-click goes there |
| Click a parcel by the door, or a card on the brick wall | opens the item in the Inbox, or that goal's Report |

Office hours, the chime, the celebration and the opening view are in Settings → Office. To remake the models after changing
`Art/blender`, get Blender with `scripts/bootstrap --art` and run it on `Art/blender/app/export.py`.

### Sharing it

```sh
scripts/share-check                    # the tracked files and the whole history: your details, keys, screenshots, licences
scripts/share-copy ../hq-share --author "Name <address>"   # a copy with a history of its own; nothing is pushed
scripts/share-update                   # that copy, brought up to date with main as one new commit; nothing is pushed
scripts/tests/share-test               # tries all three on a small made-up repository
```

## Runbook

- **Installing and updating.** `scripts/install` puts HQ in `/Applications`; run it again for each update. It never replaces an
  HQ that is running: press Pause everyone and quit first. The installed HQ and one started from Xcode share the same office,
  so only one can be open at a time (HQ-LAUNCH-001).
- **An update is worse.** Quit HQ, then `scripts/install --back`. Your goals and history stay as they are. If an older HQ can't
  open newer data, it says so and changes nothing; install the newer one again.
- **A banner says the CLI self-test failed (HQ-CANARY-004).** New work waits; running work carries on. Stay on
  the previous version (`npm install -g @anthropic-ai/claude-code@<previous>`) or wait for the next update; HQ runs
  the self-test again when the version changes. **HQ-CANARY-006** means a new version hasn't been tested yet:
  press Run self-test.
- **The listener is down (HQ-LISTENER-001).** Press Restart listener. Runs that needed it end as Blocked (hooks)
  and resume afterwards.
- **HQ quit or crashed mid-goal.** On the next launch the recovery table stops anything left running, and
  Working tasks resume their session; nothing restarts from scratch. Every goal under way then moves on by itself,
  and cards waiting for you are still in the Inbox. `scripts/live-restart` checks this on a small live goal.
- **A goal is stuck or unwanted.** Its row on the Task board says what it's doing or waiting for. Discard… stops it
  and moves its worktrees to the Trash; a copy of its history stays in `~/HQ/history`.
- **Something is going wrong right now.** Emergency stop. Then look at the Inbox and the Report before resuming.
- **Brains.** HQ asks at first launch which brain you use mainly and who takes over when its plan is used up; Settings (⌘,) → Models →
  Brains changes both. HQ shows the command before it installs one, the program opens its own sign-in page in your browser, and a
  self-test must pass. You can also pick a brain per role in the Staff window, or per goal in New goal. Gemini CLI needs a Google
  work or school account since June 2026.
- **Without Claude Code** the CEO and the reviewers only read, nobody looks things up on the web, and nobody trains at night.
- **A local model** is free and optional: install [Ollama](https://ollama.com/download) and a model that can use tools yourself, then
  press Turn on. It is slower and less capable. HQ refuses it if other computers can reach it.
- **Models.** HQ picks a model size and effort for each run; the task's row on the Task board says which and why.
  Settings (⌘,) → Models changes the sizes, floors and pins; right-click a task to pin it. Near a usage limit the
  Inbox says that everyday work moved to smaller models.
- **Usage limit.** Every employee on the same brain sleeps until the reset time ("zzz"), then continues by itself.
- **The lid.** Work runs only while the Mac is awake (lid open, or closed with an external display and power). HQ keeps
  the Mac awake while someone works, but nothing can stop a closed lid from sleeping it. On wake, HQ checks the CLI and the
  listener again and every unfinished goal goes on.
- **You were away.** After an hour or more, one notification says what happened: Reports, what waits, what is stuck, and what
  the CEO decided.
- **Who decides.** Settings → Approvals lists what is always yours, what you may hand to the CEO, and what the CEO decides. The
  Inbox's second list shows each CEO decision with its reason; Overturn undoes one, and "Next time ask me" keeps it yours.
- **Project priorities.** Each project is High, Normal or Low, set in New goal or in the Staff window. High gets three working
  slots for every two of Normal and one of Low, and nobody waits longer than 30 minutes for a turn.
- **Hiring and letting go.** HQ hires a temporary copy when a role has two or more tasks waiting over 10 minutes and a slot is
  free, and lets it go after 30 quiet minutes. By hand: Staff (⇧⌘S), a person, Hire another or Let them go. At most 3 per
  role and 60 people; never below one per role. Hiring never raises the number that work at once.
- **Training.** Off until you turn on the night shift in Settings. The report comes on Monday morning. You answer changes
  to permissions and safety rules one by one; the CEO answers wording and skills. See `STAFF.md`.
- **Watching work.** Click someone, then Watch; or double-click them. The watch wall (⌥⌘W) shows up to four at once. Previews
  never run what they show. History has Replay, step by step.
- **Deciding a meeting.** The card in the Inbox has the options, who is for what, and a recommendation. Pick one, write
  something else, or Ask another round. The whole talk is under Meetings.
- **Budgets.** Set in New goal or on the Task board. At the limit the goal stops and a card lets you raise it or stop the goal.
- **Your share of the usage.** Settings → Usage keeps the last 20% of a usage window for you. "Work anyway" lifts it until the reset.
- **History.** Finished goals are kept for a year (Settings → General). After that their records and logs go to the
  Trash with an export.

### No override, on purpose

Four things have no setting: the CLI self-test before new work, the list of actions that are always refused, the
restricted mode employees run in, and the limit of 3 working at once (until gate 4).

## Other scripts

| Script | What it does |
|---|---|
| `scripts/doctor [--prereqs]` | checks this Mac; changes nothing, never reads sign-in tokens |
| `scripts/reset [--yes]` | moves HQ's data folders to the Trash so it starts fresh; your projects are never touched |
| `scripts/install [--dry-run]` | builds Release into `/Applications`, keeping the previous build in `~/HQ/releases/` |
| `scripts/install --back` | puts the previous build back; the one it replaces is kept too |

Every script takes `--help`, exits 0 / 1 / 2 (ok / failure / usage), and prints errors as `HQ-<AREA>-<NNN>` with
a `Fix:` line. The catalog is `docs/errors.md`.

## Where things live

`ARCHITECTURE.md` starts with the table of every folder, environment variable and flag. Short version: the app's
data is in `~/Library/Application Support/HQ`, the employees' work is in `~/HQ`, and `HQ_DATA_ROOT` /
`HQ_WORK_ROOT` move both (every test uses temporary roots).

## Evals

`scripts/eval --smoke` shows what the 5-goal smoke eval would use; add `--confirm-quota` to run it on your Claude
subscription (no money, no API key). `--full` runs all 20. See `Evals/README.md`.
