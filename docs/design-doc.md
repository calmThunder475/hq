# HQ — design doc (M0 / office-hours)

*Written 19 December 2026, before any code. Input for `/office-hours` and `/autoplan` in Claude Code. Check
against `hq-ai-office-build-prompt.md`; where they disagree, the build prompt wins unless a 🛑 gate answer says
otherwise.*

---

## 1. Problem

I already pay for capable coding agents (Claude Code, optionally Codex and Gemini). Each one is a single terminal
session: one task at a time, nothing to look at, nothing that keeps going while I'm away, and nothing that remembers
how my projects work. Splitting a goal into parallel pieces, keeping them out of each other's way, checking the
work and putting it back together is still done by me, by hand, in several terminal tabs.

**HQ turns "one agent in a terminal" into "a small team I manage".** The CEO plans, employees work in parallel in
their own worktrees, QA checks, and I approve and merge. The 3D warehouse office is the dashboard, not decoration: it
shows at a glance who is working, who is stuck and who needs me.

## 2. User

One person: me, on one Apple Silicon Mac with macOS 26 or later, already signed in to Claude Code. Technical, uses
git, and comfortable reading a diff. I want to hand off a goal, walk away, and come back to a Report I can merge
or throw away. There is no second user, no team account and no server. Every design choice can assume this.

## 3. The wedge (what has to be great first)

**One goal, end to end, on the fake adapter, and then on Claude Code, with approvals that actually block.**

In order:
1. A goal becomes a valid plan → tasks in a graph → worktrees → done → QA → merge → Report. (M2, fake adapter.)
2. The same flow with real `claude` processes, where a risky tool call **stops and waits for me** in the Inbox and
   continues or stops cleanly. (M3.)
3. Only then, the office that shows it. (M5.)

If 1 and 2 are solid, HQ is useful even with grey boxes for people. If they aren't, the office is a toy. So the
art waits until the engine is real, and the fake adapter is a first-class citizen, not just a test stub.

## 4. What "great" looks like

- I type a goal at 23:00 and close the lid on the charger. At 08:00 there's a notification: "Report ready, 2
  approvals waited overnight". The approvals are still waiting (not auto-allowed), and everything that didn't
  depend on them is done.
- The Report reads like a good pull request: what changed and why, how it was checked, what's left, the usage it
  took, and one click to open the goal branch in my editor.
- Nothing in my real project changes until I press Merge. A Discard leaves no trace except the Trash.
- The office never lies. If a character is typing, a tool call is running right now.
- Force-quitting HQ in the middle of a goal costs me nothing but the minutes it was closed.
- It feels like a Mac app: ⌘N, ⌘I, ⌘1–9, the menu bar extra, notifications with buttons, VoiceOver, dark mode,
  and under 1% CPU when idle.

## 5. Architecture decisions to lock at /autoplan

### 5.1 Approvals must block, not just notify (most important)

The build prompt says hooks "post every tool use, permission request … to HQ's local event listener". Posting is
right for the office animation, but **approvals need a round trip**: in headless `claude -p` there's no terminal to
answer a prompt, so the tool call has to be held until HQ answers.

Recommended design:
- **Observation hooks** (PostToolUse, Notification, Stop, SubagentStop and the rest) are async and only post events.
  They never slow the agent down.
- **A decision path for PreToolUse.** A small signed helper binary bundled in HQ.app (`hq-hook`) is the hook
  command. It sends the tool call to the listener and waits for the decision; HQ returns `allow` / `deny` (with a
  reason the agent sees) from the employee's permission level, the handbook rules and "Always for this employee"
  grants. Anything not settled by those rules becomes an Inbox card.
- **Long waits.** Hooks have a timeout, and I may not answer for hours. Don't hold a hook open overnight. If the
  decision isn't back within a short window (for example 30 s), the helper returns the headless **defer**
  decision (or denies with a "waiting for owner approval, stop here" reason if defer isn't available in the
  installed version), the session ends cleanly, and the task goes to *Blocked: waiting for you*. When I answer,
  the orchestrator **resumes the saved session** with the decision. This also makes approvals survive restarts
  for free.
- Evaluate `--permission-prompt-tool` (an MCP tool HQ serves locally) as the alternative at M3, and pick whichever
  the installed CLI version supports best. Write a spike test for both before building the Inbox.

*(Owner change 13, 24 December 2026, `docs/owner-changes-2026-12-24-ceo-approvals.md`.)* **Who answers.** A held tool call always waits
for me: it is held because the guardrails didn't already allow it. Everything else that used to become a card (employees' questions,
re-plans, what a meeting ends in, temporary hires, training's wording) is the CEO's, recorded with its reason and the rule that allowed it.
HQ, not the prompt, keeps the CEO away from money, anything leaving the office, my main branch, what can't be undone, secrets and
permissions, the workspace's edge, licences and HQ's own rules.

### 5.2 How the CLIs are run

- `claude -p --output-format stream-json --verbose`, with `--resume <session>` for continuity,
  `--append-system-prompt` for the role card, and an allowlist and denylist per permission level. **Never
  `--bare`**: bare mode doesn't use the subscription sign-in, and HQ must not need an API key. Never any
  skip-permissions mode (guardrail).
- Version-pin the event parser: record `claude --version` at launch, keep a fixture set of real stream-json and
  hook payloads per version in `Packages/HQEngine/Tests/Fixtures/`, and show a clear "CLI updated, parser untested"
  banner rather than misreading events.
- Stopping: SIGINT first, then SIGTERM after a grace period; the session ID is saved before the first event is
  processed so a stop never loses context.

### 5.3 Worktrees and scratch

- Task worktrees live under `~/HQ/worktrees/<goal-id>/<task-id>`, not inside my project folder, so my editor,
  Spotlight and file watchers don't see them.
- The hook settings file goes in each worktree's `.claude/settings.local.json`, which is excluded through that
  worktree's `info/exclude` so it can never be committed or merged.
- Heavy dependency folders (`node_modules`, `.build`, `DerivedData`) are per worktree. Accept the disk cost for
  now; add a "share package cache" optimisation only if Instruments or disk use says so.

### 5.4 Data

- GRDB database in `~/Library/Application Support/HQ/hq.sqlite`. Tables: goals, tasks, task_edges, sessions,
  events (append-only), approvals, grants, usage. The office and panels are pure views over observed queries.
- Defaults in the repo (`Staff/`, `Company/`) are **templates**. On first launch they're copied into Application
  Support, and the app edits those copies. (The build prompt mixes `staff/` and `Staff/`; this resolves it.)

### 5.5 Usage and limits

- Usage comes from the CLIs' own result events (tokens, turns, duration; the CLI's cost figure is shown as
  "equivalent API cost", not money spent, since the brains run on subscriptions).
- Limit detection is the most fragile part: it relies on error text and reset times that can change. Keep it in
  one parser with fixtures, fall back to "retry every 15 min" when no reset time can be read, and never retry
  faster than that.

### 5.6 Signing and updates without a paid account

- Until gate 2, build with **Sign to Run Locally** (ad-hoc) plus the hardened runtime. An app built and installed
  on the same Mac isn't quarantined, so Gatekeeper doesn't block it.
- **Recommend dropping Sparkle until there's a Developer ID.** Sparkle checks that each update is signed the same
  way as the installed app, which ad-hoc builds don't do reliably, and with one user building from source,
  `scripts/install` (build Release → copy to `/Applications` → relaunch) does the same job with no feed to host.
  Revisit Sparkle at gate 2 if the Apple Developer membership is bought.

### 5.6b Moving about in the 3D office
*(Owner change 14, 24 December 2026, `docs/owner-changes-2026-12-24-free-roam.md`.)* I can go anywhere in the building: overview, fly or
walk, by name (⌘K), on a small map, with Tab and Return, or with a double-click. The floor plan's own numbers decide where feet can go; the
drawn models decide where the camera can be in the air. So neither can end up inside anything, and new furniture is covered without extra
work. Where I am is never sent or logged; saved views stay in this Mac's preferences.
*(Owner change 16, the same day.)* The office takes the keys whenever nothing else has them, says so when it can't move yet, and ⌥⌘M shows why a
step isn't taken. Ways are looked for off the main thread.

### 5.6c Perks and office items
*(Owner change 15, 24 December 2026, `docs/owner-changes-2026-12-24-office-perks.md`; I said yes to the round 6 pictures the same day, with rugs and a wood platform instead of hexagon floors, and each zone's name on its badge only.)* A wing beside
the hall holds four parked cars, a play zone and a gym. People on a real break use them; robots charge. Everything is
in the office from the first day, and each item has a switch on the Office items page (owner change 18, 25 December 2026: there are no office levels). Breaks are worked out on this Mac from the
state HQ already has, so they use no Claude quota. The tests are in the plan, parts 16 and 17.

### 5.7 Repo hygiene

- XcodeGen: **don't commit `HQ.xcodeproj`**. `scripts/bootstrap` generates it, and committing it brings back the
  merge conflicts XcodeGen is there to remove. (This contradicts the build prompt; settle it at gate 1.)

## 6. Risks

| Risk | Impact | Mitigation |
|---|---|---|
| CLI output or hook formats change between versions | Office and Inbox misread events | Fixtures per CLI version; banner on unknown version; parser in one module |
| Approvals hang, time out or auto-allow | Guardrails broken | Decision path in §5.1; default deny on any error, timeout or crash of HQ |
| Usage limits hit quickly with 3 parallel employees | Goals stall | Concurrency cap 3, night shift, and (23 December 2026) the model router: a size and effort per run by kind of work, smaller near a limit, never below the owner's floors (`docs/owner-changes-2026-12-23-router.md`) |
| The CEO decides something that was mine (owner change 13) | A guardrail or my taste is passed over | HQ checks every question and answer for my topics and the database refuses the rest; the CEO must name a rule; every decision is listed, can be overturned until it takes effect, and "next time ask me" makes it mine |
| CEO plans are vague or too big | Wasted usage, poor results | Strict Codable schema, validation, 8-task approval threshold, the M4 eval set |
| Merge conflicts between task branches | Goal never finishes | Plan validation flags tasks that touch the same paths; CEO serialises them |
| Disk use from many worktrees | Full disk | Cleanup after Merge/Discard (to Trash), a Usage panel row for disk |
| Art takes over the schedule | Engine late | A plain list until M5; engine milestones never wait for art |
| The 3D warehouse is too heavy for a 16 GB Mac (owner changes 8 and 9): glass, reflections, four times of day | Dropped frames, a busy idle | M5 starts with a RealityKit test of two joined bays, the hub and 60 people, at noon and at night, from both cameras; instancing, levels of detail, baked light, no drawing while hidden; a plain list if 3D can't start |
| HQ crashes while holding Mac awake | Battery drain | Power assertion tied to the process; released automatically when it exits |
| Hook helper used as a way in by other local processes | Unauthorised approvals | 127.0.0.1 only, per-launch token in the hook env, constant-time token check, reject unknown session IDs |

## 7. Not in scope (for now)

No App Store, public download, hosted version or multi-user mode (guardrail). No iPhone app before M8. No
API-key brains. No agent-to-agent free chat (questions go through the CEO; since 19 December 2026, real choices go
to structured decision meetings, see `docs/owner-changes-2026-12-19-b.md`; since 24 December the CEO decides them and passes the big ones to me). No editing my main branch.

## 8. Open questions for 🛑 gate 1

1. Name: keep "HQ"?
2. Commit the generated Xcode project or not (recommend not)?
3. Sparkle now, or `scripts/install` until there's a Developer ID (recommend `scripts/install`)?
4. Default staff: the 9 in the build prompt, or start leaner (CEO, 1 developer, QA, researcher, writer) and hire
   later? Fewer employees means fewer parallel sessions using up the subscription limits.
5. Art direction: 16×16 tiles (more retro, faster to draw) or 32×32 (more expressive faces and states)?
   *(Superseded 23 December 2026 by the 3D office, `docs/owner-changes-2026-12-23-3d-office.md`, whose garage look was
   replaced the same day by a real converted warehouse, `docs/owner-changes-2026-12-23-warehouse.md`; the owner
   approved its hall on 23 December, and owner change 10, `docs/owner-changes-2026-12-23-toolbots.md`, fills it with
   human-looking employees and toolbots side by side. The owner approved that look on 24 December, and owner change 11,
   `docs/owner-changes-2026-12-24-layout.md`, rearranges the hall: a robot lane, a spare bay for new hires, and desks and break
   places that fit whoever uses them. The owner approved that layout on 24 December (`docs/gate-warehouse/round-4/`) and added
   rooms and movement that show real work: an outbox with a parcel per waiting item, a Shipped wall, a server room with a light per
   live run, and work carried from desk to desk. Owner change 12,
   `docs/owner-changes-2026-12-24-space.md`, then made the hall roomier (`docs/gate-warehouse/round-5/`). M5 has started; the owner's trial re-run goes on beside it.)*

## 9. Milestone order check

M0 → M1 → M2 → **M3 spike first** (approval round trip with one real `claude` call and one PreToolUse hook,
before the rest of M3) → M3 → M4 → M5 → M6 → M7 → M8. The spike is the riskiest unknown in the project, so it
should fail early if it's going to.

## Pop-ups and panels (owner change 21, 27 December 2026)

Everything over or beside the office is made of macOS's own parts, with the icon's teal as the only colour of HQ's: `DESIGN.md`, "Components".

## A clean UI and a spacious office (owner change 22, 27 December 2026)

Pages show what matters now and keep the rest one step away. The office is larger, higher and quieter: names and lights appear when they mean
something. Numbers and rules: `DESIGN.md`, "The warehouse"; the brief: `docs/owner-changes-2026-12-27-clean-ui.md`.

## The owner's own projects (owner change 23, 27 December 2026; gate 3)

The owner adds a folder in Projects with the macOS picker or by dropping it on HQ, as Read only (the default) or Work on a branch.
`project_folders` in HQ's database holds its path, bookmark, access and brief; nothing of it is in this repository.

- **One door.** `HQGit` asks for a folder's access before every read and every merge, so a folder without a grant can't be opened by any path
  through the code.
- **HQ's own clone.** Goals work in `~/HQ/repos/<goal>` with worktrees. The owner's `.git` changes only at Merge, which brings the work in
  as `hq/<goal>/main`, or into the branch they are on when they choose that. Newer commits are brought in on HQ's side first.
- **Two locks on private files.** They are never written into HQ's copy (a sparse checkout; the commits keep them), and the hook stops
  any call that names one until the owner allows that file for that task. Its contents are left out of the run's log.
  git's object store in HQ's clone does hold them, as the owner's does; the hook stops git commands that name one.
- **The brief** comes from two small tasks (documents: one) with a budget of twice the estimate shown before. Looking for changes is local and uses no model.
- **Plain folders** have no branches: HQ works in a copy, and Merge copies the changed files back after a three-way check and a backup.
