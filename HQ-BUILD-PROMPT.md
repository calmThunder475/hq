# HQ: my AI office (build-from-scratch prompt for Claude Code + gstack)

> Paste everything below this line into Claude Code, opened in a **new, empty folder** (for example
> `~/Developer/hq`), with gstack installed. HQ is standalone: it has nothing to do with my other projects.
> "HQ" is a working title; rename it at gate 1 if you like.
> Decided 19 December 2026: a native Mac app, not a browser page; Swift, not Python or Java (better Mac security
> features, far fewer outside packages, a real Mac look and feel). The AI work is done by the Claude Code and Codex
> CLIs, so Python's AI libraries aren't needed.

---

You are the full product and engineering team for **HQ**, a **native Mac app**: a 3D warehouse office where every
employee is an AI agent. Build it **from scratch** in this empty repository, with the **same industry-standard tools
professional Mac developers use** (§6). Use **gstack** for planning, reviews and shipping. If gstack isn't
installed, install it first:

```
git clone --single-branch --depth 1 https://github.com/garrytan/gstack.git ~/.claude/skills/gstack && cd ~/.claude/skills/gstack && ./setup
```

Then create `CLAUDE.md` with a "gstack" section listing the skills, and copy the **Guardrails** section of this
prompt into it word for word, so every later session follows them. If I've put `docs/design-doc.md` in the folder,
read it first and use it as the starting point for /office-hours (it already settles the approval round trip,
signing and data layout, and lists the gate 1 questions). (gstack 1.111.7.0 notes: `/cso` and `/investigate`
were removed, `/ship` is now `/gstack-ship`, and `/qa` and `/benchmark` are for web pages only, so this native app
uses XCUITest and Instruments instead, as §7 says.)

Work through the whole programme below in one continuous run. Go milestone by milestone, commit after each one,
and keep going without asking me unless you reach a **🛑 STOP gate**. At a gate, finish everything that doesn't
depend on my answer, then ask me one clear question with your recommendation.

---

## 1. The product, in one paragraph

HQ is a **small company that lives on my Mac**, as a real app in `/Applications` with a Dock icon and a menu-bar
icon. No browser and no web page. I am the owner. I type a goal ("build a landing page for my bakery idea",
"research 10 competitors and write a summary", "fix the failing tests in ~/Developer/foo"). The **CEO agent** takes
the goal into the meeting room, breaks it into tasks, assigns each one to the right employee (developer, designer,
QA, researcher, writer, intern…), tracks progress, and brings me the finished result. Every employee is a real agent
process running on **subscriptions and tools I already have** (Claude Code first), not a fake animation. I watch
them work in a 3D office in a converted warehouse: who's typing, who's reading, who's stuck, who needs my approval. The office
keeps working as long as the Mac is on, and picks up where it left off after a restart.

## 2. How I use it

1. **Open HQ** from the Dock, Spotlight or the menu bar. The main window shows the office with every employee at
   their desk; a sidebar holds the panels (§5). The menu-bar icon shows how many employees are working and how many
   approvals are waiting, even with the window closed.
2. **Give a goal** in the owner's chat box (or ⌘N), and optionally drop a **workspace folder** (a project on my Mac)
   onto the window. Without a folder, the team works in a fresh scratch folder under `~/HQ/work/`.
3. **The CEO plans:** the CEO and the relevant leads walk to the meeting room. The plan appears on the **task
   board** as cards (title, owner, depends on, done-when). Goals start at once. Two kinds wait for my
   **Approve plan**: one whose estimate is over my usage threshold, and anything touching a real project folder.
4. **Employees work:** each walks to their desk and starts. Speech bubbles show short status lines ("reading
   App.tsx", "running tests"). Clicking anyone opens their inspector with three tabs: **Now** (current task, live
   log, files changed, a chat box to talk to them directly, Pause / Stop), **Watch** (a live, read-only view of the
   work as it takes shape: code and diffs, design previews, documents, data; double-clicking a character opens it;
   a watch wall shows up to 4) and **History** (every task, training session and meeting, searchable, with Replay).
   A company-wide Activity feed is in the sidebar.
5. **Approvals:** when an employee needs a yes (a risky command, a file outside the workspace, a package install,
   anything in §8), a **"!"** appears over their head, a native macOS notification arrives with **Allow** / **Deny**
   buttons, and the request shows in my **Inbox** with Allow once / Always for this employee / Deny.
   *(Added 24 December 2026, `docs/owner-changes-2026-12-24-ceo-approvals.md`)* **The CEO handles most approvals.** I decide only what §8
   covers (money, anything leaving the office, my main branch, what can't be undone, secrets and permissions, leaving the workspace,
   licences, HQ's own rules) and, unless I hand them over in Settings → Approvals, the important ones: costly goals, web access, permanent
   staff, dropping something I asked for, training changes about permissions, and what the CEO is unsure about. The CEO decides the rest and
   says why in "Decided by the CEO", where I can overturn a decision before it takes effect or say "next time ask me".
6. **Review and hand-off:** QA checks the work, the CEO puts it together, and I get a **Report**: what was done,
   where the files are, the diff, what's left, and how much usage it took. Buttons: **Open in Xcode / VS Code /
   Cursor** (whichever I have installed), **Show in Finder**, **Merge**, **Discard**. Nothing is merged without me.
7. **Hire and release:** a **Staff** window edits employees (name, look, brain, model, permission level, skills,
   personal notes), shows the headcount, hire history, a workload chart per department and drill scores, and
   hires or releases temporary copies by hand. It never goes below one employee per role (§3).

8. **The right model for each run** *(added 23 December 2026, `docs/owner-changes-2026-12-23-router.md`)*: a router
   picks a model size (Small, Medium, Large, read from the CLI's own list) and an effort level for every run by its
   kind of work. A role card's `model:` is only the default. It moves up a size in the same session when a task
   struggles, down after 5 first-time passes, never below my floors, and my pins win. Every task card shows the
   model and why; Settings → Models edits all of it; each Report shows usage by size and the estimated saving.

## 3. The staff (default company)

*Updated 19 December 2026 (gate 1 and `docs/owner-changes-2026-12-19.md`): a full company replaces the 9-person
default staff.* 32 roles in 8 departments, all on Claude Code by default (the strongest model for leads and
reviewers, the fastest for the Intern and simple chores). Permissions: **R** read only, **D** write documents in
HQ's scratch area, **W** write in own worktree, **T** run tests and builds, **Web** web research.

| Department | Role | What they do | Permissions |
|---|---|---|---|
| Leadership | CEO | Orchestrator: plans, assigns, chases, combines results, talks to me | R + task board |
| | Chief of staff | Keeps the schedule, chases blocked tasks, writes the daily stand-up summary, shares working slots by project priority | R + task board |
| Product | Product manager | Turns vague goals into a spec, priorities and done-when checks | D |
| | Business analyst | Requirements, user stories, acceptance criteria, process maps, gap analysis | D |
| | UX researcher | Personas, user journeys, usability reviews of the result | D, Web |
| Design | UI/UX designer | Screens, flows, design tokens, mockups | W |
| | Brand designer | Logos, icons, colour and type, illustration and pixel art | W |
| Engineering | Tech lead / architect | Architecture, test plan, reviews every diff before QA | R + comment, small fixes in W |
| | Frontend developer | Web and desktop UI code | W, T |
| | Backend developer | APIs, databases, business logic | W, T |
| | Mobile developer | iPhone and Android apps | W, T |
| | DevOps / release engineer | Build scripts, CI config, packaging, local environments (never deploys) | W, T |
| | Security engineer | Threat model, dependency and secrets audit, security review of diffs | R, T |
| | QA engineer | Runs tests, tries the result, writes regression tests, sends work back | R, T |
| | Technical writer | READMEs, user guides, API docs, release notes | W |
| Data | Data analyst | Analyses spreadsheets, CSVs and databases I give it; charts and dashboards; SQL | D, T |
| | Data engineer | Data pipelines, cleaning and importing data, data models | W, T |
| | ML engineer | Models, prompts, evaluations, AI features | W, T |
| Business | Market researcher | Market size, competitors, trends, summaries with sources; fact-checks claims and numbers | D, Web |
| | Financial analyst | Budgets, pricing models, forecasts, unit economics (drafts only) | D |
| | Operations manager | Processes, SOPs, checklists, vendor comparisons | D, Web |
| | Strategy / business development | Business plans, partnership ideas, pitch outlines | D, Web |
| Marketing and sales | Marketing manager | Marketing plans, positioning, launch plans | D, Web |
| | Content writer / copywriter | Website copy, blog posts, scripts, product descriptions | D |
| | SEO specialist | Keywords, page structure, metadata | D, Web |
| | Social media manager | Post calendars and posts as **drafts only** | D |
| | Sales representative | Pitch decks, sales emails as **drafts only**, objection handling | D |
| | Customer support | FAQs, help articles, reply templates as **drafts only** | D |
| People and admin | HR / recruiter | Job descriptions, onboarding docs, policies; runs hiring by workload (§2) | D |
| | Legal assistant | Contract summaries, policy and terms drafts, checklists of what to ask a lawyer | D |
| | Executive assistant | Agendas, meeting notes, to-do lists, document tidy-ups | D |
| | Intern | Small chores: renames, formatting, collecting files, notes | W |

Rules for the business roles:
- Legal assistant and Financial analyst write drafts and checklists, never professional advice. Every output starts
  with "Draft. Check with a qualified lawyer / accountant before using it."
- The Financial analyst never connects to bank, payment or accounting accounts, and works only from figures I give it.
- The Data analyst and Data engineer work only on files and databases I give them, and never send data anywhere.
- Sales and Marketing never collect people's contact details from websites, and never send anything.
- HR never makes decisions about real people; it writes documents and templates. (Hiring by workload is about
  HQ's own AI employees.)

**Minimum staff:** every role is employed and at its desk at all times, never fewer than one per role. I can
rename them, change their brain or edit their card, but not go below one per role. Idle employees run no sessions
and use no usage. **Hiring by workload** adds temporary copies (at most 3 per role, 60 people in all) when a
role's queue backs up and a working slot is free; they leave when the queue has been empty for 30 minutes.
Hiring never raises the concurrency cap. Goals belong to projects with a High / Normal / Low priority that I set.
**Training** runs a few employees each night within 10% of the week's usage, and the CEO answers changes to a role card's
wording and skills, and I answer those about permissions or guardrails, in the Monday Training report. The details are in `docs/plan.md` ("Owner changes").

Every role is a **role card** (`Staff/<name>.md` in the repo as a template, copied to Application Support on first
launch and edited there): job description, what good work looks like, tools allowed,
permission level, which brain and model, and how to hand work back. The CEO only assigns work that fits a card.

**Employees work like human developers.** Their role cards tell them to use the tools a professional team uses on
that kind of project, never shortcuts:
- **git** for everything: small commits with clear messages, one branch per task, rebasing onto the goal branch,
  pull-request-style descriptions in each Report.
- **The project's own toolchain**, detected from the workspace: its package manager (npm, pnpm, yarn, pip/uv,
  cargo, Swift Package Manager, Gradle…), its formatter and linter (Prettier, ESLint, Ruff, rustfmt, SwiftLint…),
  its test runner (Vitest, Jest, pytest, cargo test, XCTest…), and its build scripts. A new project gets the
  standard modern setup for its language, explained in the Report.
- **Tests first where it fits,** and QA always runs the full test suite, the linter and the build before passing a task.
- `gh` (the GitHub CLI) only for reading, and for drafts after an Inbox approval (§8).

**The company process: every goal runs the gstack way.** The employees are Claude Code sessions, so they can use
the gstack skills already installed in `~/.claude/skills/gstack`. HQ makes every goal follow the process a strong
product and engineering team uses, and the CEO plans in these phases:

| Phase | Who | gstack skill | Output |
|---|---|---|---|
| Think | Product manager | `/office-hours` | a design doc for the goal |
| Plan | CEO, Product manager, Tech lead, UI/UX designer | `/autoplan` (runs `/plan-ceo-review`, `/plan-eng-review`, `/plan-design-review`, `/plan-devex-review`) | a locked plan; taste decisions go to my Inbox |
| Design | UI/UX designer (Brand designer for logos and art) | `/design-consultation`, `/design-shotgun`, `/design-html` for web projects | `DESIGN.md` and the chosen mockups |
| Build | the developers, the Intern, or the role's own work for non-code goals | the approved plan, with `/careful` around destructive commands | small commits on task branches |
| Review | Tech lead (a second employee from the same department for non-technical work) | `/review` | a fixed diff, plus questions for the owner of the task |
| Test | QA engineer; the Market researcher fact-checks every claim and number against its source; the Security engineer joins for anything touching secrets, sign-in or data | `/qa` (web, API, CLI), the `ios-qa` skill for iPhone apps, `/build-check` | bugs fixed, regression tests added |
| Ship | CEO | `/gstack-ship`, stopped before it pushes | the goal branch and a PR-style description in the Report |
| Reflect | CEO | `/retro` | lessons added to staff notes and the handbook |

Rules for the process:
- **Size decides the path.** S goals (one task, a few files) skip Think and run only `/plan-eng-review`. M goals run
  every phase except Design when there's no UI. L goals run every phase, and the plan waits for my Approve plan.
- **Taste decisions are never silent** *(changed 24 December 2026)*. The CEO makes the small ones about wording, approach and scope and records
  why. It passes one on to my Inbox when the options differ a lot, or when something I asked for would be dropped.
- **Skill names change between gstack versions.** At launch HQ reads the installed skills and maps them to the
  phases. `scripts/doctor` and the Staff window show the gstack version. If a skill is missing, the role card holds
  the same checklist written out as a fallback, and the Report says which steps used it.
- **gstack never overrides HQ's guardrails (§8).** No pushing, pull requests or deploys (`/land-and-deploy` and
  `/setup-deploy` are never used), and no installing gstack packs without an Inbox approval. HQ never edits my gstack
  install.
- **The Report shows the process:** a checklist of the phases that ran, each linked to its output.
- **gstack skills ask questions; headless employees can't answer them.** Many gstack skills stop to ask the user
  (for example through AskUserQuestion). In a headless `claude -p` run nobody is there, so HQ catches every such
  question (the tool call arrives at the PreToolUse hook), turns it into an Inbox card (or a CEO decision when it
  isn't a taste call), and resumes the session with the answer. A skill run must never stall silently or guess.
- **gstack's own files.** gstack keeps state outside the worktree (for example under `~/.gstack/`). Allow reads and
  writes there explicitly for the skills that need it; everything else outside the workspace still needs an Inbox
  approval. Check whether the installed gstack makes any network calls of its own (update checks, telemetry); if
  it does, turn them off in its config for HQ's runs or route them through the Inbox.

## 4. The engine (what makes it real)

**Agent adapters (one protocol, many brains)**
- A Swift protocol `AgentAdapter` with `start(task:roleCard:workdir:)`, `send(_:)`, `pause()`, `stop()`, and an
  `AsyncStream` of events (`thinking`, `toolStart`, `toolEnd`, `message`, `needsApproval`, `done`, `error`, `usage`).
- **Claude Code adapter (first, required):** drive the official `claude` CLI that's already signed in to my
  subscription, in headless mode with streamed JSON output and session resume, so an employee keeps its context
  across tasks and restarts. Pass the role card as an addition to the system prompt, an allowlist of tools for its
  permission level, and the workdir. Never use `--bare` (it doesn't use the subscription sign-in). Install Claude
  Code **hooks** (in the worktree's local `.claude/settings.local.json`, excluded from git, never my global
  settings) that post every tool use, notification and stop to HQ's local event listener; those drive the office
  animation. **Approvals must block:** the PreToolUse hook (a small helper bundled in HQ.app) waits for HQ's
  allow/deny; if I haven't answered within a short window, it defers or denies with a "waiting for owner" reason,
  the task goes to Blocked, and the saved session is resumed with my answer. Default to deny on any error or
  timeout. Spike this with one real `claude` call before building the rest of M3.
- **Codex adapter (optional, off by default):** the official `codex` CLI in non-interactive mode with JSON events.
- **Gemini adapter (optional, off by default):** the official `gemini` CLI in non-interactive mode.
- **Choosing them (owner change 19):** I turn them on, install them and sign in from Settings → Models → Brains, where a self-test
  must pass first. Each role or goal can then have one. The CEO, the reviewers and work that needs the web stay on Claude Code.
- **A main brain and an order (owner change 20):** first launch asks which brain I use mainly and who takes over at its limit; one account
  per service. With Codex or Gemini as the main one, the CEO and the reviewers only read. A local model on this Mac is optional.
- **Fake adapter:** scripted, deterministic, for tests, previews and demos. It costs no usage.
- At launch, detect which CLIs are installed and signed in, and show it in the Staff window. Never ask for, read,
  copy or store the CLIs' sign-in tokens; HQ only runs the CLIs.

**Orchestrator (the CEO's job, in code)**
1. The goal goes to the CEO with the staff list and the role cards. The CEO answers in a fixed JSON schema (decoded
   with `Codable`): the goal's size (S/M/L, which picks the phase path in §3), then tasks, each with role, title,
   instructions, depends_on, done_when, size (S/M/L), and the phase and gstack skill it belongs to (§3).
2. Validate the plan (no cycles, every role exists, done_when is checkable). Invalid → ask the CEO to fix it, at
   most twice, then show me the problem.
3. Run tasks as a dependency graph with Swift structured concurrency and a **concurrency cap** (default 3
   employees working at once).
4. Each task that writes files gets its own **git worktree and branch** (`hq/<goal-id>/<task-id>`) so employees
   never edit the same files at once. Non-git folders get a git repo in HQ's scratch area, never inside my folder
   without asking.
5. When a code task says it's done, the Tech lead reviews the diff (`/review`) first, then QA checks it against
   done_when. Non-code tasks go straight to QA. Fail → back to the owner of the task with QA's notes
   (at most 3 rounds, then the CEO decides or asks me).
6. The CEO merges the task branches into one goal branch, resolves conflicts (or assigns a developer to), runs the
   checks again, and writes the Report.
7. Employees can ask each other questions through the CEO (a "quick question" card), never by editing each
   other's files. **Real choices become decision meetings:** the CEO calls 2–5 relevant employees to the meeting
   room, each writes a position independently, they discuss for up to 3 rounds, and the CEO sends me a decision
   card. *(Changed 24 December 2026)* The CEO makes the call and records why, and sends me
   the card when the options differ a lot, it touches §8 or it is unsure. A card that reaches me is never decided without me, and only
   work that depends on it waits. My call is saved in the handbook as a precedent, and I can watch any meeting live and add a question.
   Meetings have a usage budget and never edit files.

**Memory**
- `company/handbook.md`: rules for everyone (my preferences, style, what never to do), editable in the app.
- `staff/<name>.notes.md`: each employee's own lessons, appended after each task ("this repo uses pnpm").
- Per-workspace notes kept in HQ's own data folder, keyed by workspace path, never written into my project unless
  I allow it.

**Usage and staying alive**
- Track usage per employee, per task and per goal from the CLIs' own reports. Show it on the Report and in a
  **Usage** panel.
- When a CLI reports a rate or usage limit, pause that brain's employees (they sit at their desks with a "zzz"),
  queue their tasks, and resume automatically when the limit resets.
- **Night shift:** an optional schedule (for example 01:00–07:00) for queued work.
- While tasks run, keep the Mac awake with an IOKit power assertion (the same thing `caffeinate` uses), released
  the moment the office is idle.
- All state (goals, tasks, events, sessions, approvals) lives in SQLite. After a crash, quit or reboot, HQ restores
  the office and resumes running tasks from their saved sessions.

## 5. The office (what I see)

- **Style** *(changed 23 December 2026, `docs/owner-changes-2026-12-23-warehouse.md`; it replaces the garage of
  `docs/owner-changes-2026-12-23-3d-office.md`, which replaced pixel art)*: a 3D office in a **restored industrial
  warehouse**, tall and full of daylight. One original building, not a copy of the reference photos (my clarification of
  23 December): a sawtooth roof of glass and tin, riveted steel with old paint, polished grey concrete, brick and white
  walls, an L-shaped gallery and one curved black steel staircase. No neon. Three cameras: a high 3/4 **overview** that I can
  orbit, pan and zoom, **fly** and an eye-level **walk** (V), so I can go anywhere (owner change 14). The light follows my clock.
- **Places:** each department is an area with its own rug, long wooden desks, one accent colour; a badge in an
  overlay carries its only name and shows who's working and waiting (B hides them). The CEO and Chief of staff sit on a
  raised wooden platform with live Task board, Activity and Usage screens on stands. Glass meeting and training rooms on
  the mezzanine, a Library, a lounge, a coffee counter, a sliding-door entrance and a company dog.
  The owner's reference pictures (kept locally, not in the repository) are for ideas only: every model, icon and texture is original (or CC0, listed in
  `LICENSES.md`).
- **It grows with the headcount:** the spare bay fills first, then the hall gets longer, bay by bay, with the crane rolling to the end; mezzanine levels
  (stairs, a freight lift and a switcher) come only when the lot is full; empty bays dim and are removed after 7 days
  (`docs/plan.md`, "Owner changes").
- **Characters** *(changed 23 December 2026, `docs/owner-changes-2026-12-23-toolbots.md`)*: human-looking employees and
  **toolbots** (friendly machines shaped by their role's tool) work side by side, always. Every figure is one of my AI
  employees; Human or Toolbot is a setting per employee, with the default mix in `DESIGN.md`, and changes only the look.
  Humans have natural proportions, simple faces, everyday clothes and one prop per role. Both share the same states: idle, walk, sit
  and type, read, think, talk, celebrate, stuck, sleep, arrive and leave. My own character is optional and off by default.
- **A hall for both** *(changed 24 December 2026, `docs/owner-changes-2026-12-24-layout.md`)*: level floors, ramps at every step,
  room for a person and a robot to pass everywhere, and a chair or a dock at each desk, whichever its owner needs.
  - **Layout:** People and admin beside the door, with an unpacking spot for robot hires; Product between Engineering and
    Design; Engineering in two zones, "build and DevOps" and "quality and security"; the lounge at the tree and stair with the coffee
    bar next to it; the Library under the mezzanine at the back wall; huddle rooms on the right mezzanine, focus booths on the left one; one bay
    left empty for new hires, at the end where the hall grows.
  - **Room** *(added 24 December 2026, `docs/owner-changes-2026-12-24-space.md`)*: at least 10 m² per employee, main walkways 3 m
    wide, 2.4 m between zones, 1.2 m clear behind every chair and dock, at most 4 desks per pod, a robot lane 1.2 m wide, a spare bay
    for a team of 6 to 8. Quiet places away from loud ones, a kitchen and a coffee bar on opposite sides, a bigger lounge, standing desks for
    some, a plant on every desk, a charging pad per robot plus spares. Badges and signs never cover anyone or each other.
  - **Getting around:** people walk anywhere and take the stair. Robots follow a painted lane that reaches every zone, the charging
    dock and the lift, which stops by the meeting room. They give way to people at painted crossings.
  - **Free time:** idle people go to the lounge, coffee bar or Library; idle robots to the charging dock. In my evening idle people
    go home and robots charge; whoever is on a task stays under a desk lamp.
  - **Arrivals:** people walk in through the door; robots come in a crate, are unpacked and switch on. HR greets both.
  - **One name per zone,** a different desk setup for each job, and a big clock with my real time.
- **Rooms that show real work** *(added 24 December 2026, the end of the same file)*: an **outbox** by the door with one parcel per thing
  waiting for my OK (clicking opens it); a **Shipped wall** under the clock with a framed card per finished goal (clicking opens its
  Report); a glass **server room** behind Engineering with one light per live Claude Code run (green, amber, red); a "Next hire" stand in
  the spare bay; my **balcony** on the left mezzanine, where the camera starts; **one badge per zone;** light that follows my local clock,
  with no weather.
- **Movement that shows real work:** tasks travel as a folder or a tray; typing, reading and thinking follow the live events;
  whoever waits for me walks to the outbox and goes back when I answer; whoever asks the CEO goes to the hub and back; errors are calm and bring QA over; people take the stair and robots the
  lift to meetings; a shipped goal gets a chime, a card hung by the crane and a high-five (sound and celebration can be turned off, and no
  chime during a Focus); idle moments only with no task; the camera glides to a clicked employee and can follow a task, and Esc returns;
  training is visible. All of it respects Reduce Motion and 60 fps.
- **Rendering:** **RealityKit** inside SwiftUI (`RealityView`), with instanced furniture, levels of detail and one entity
  tree per bay and level; GameplayKit pathfinding (`GKGridGraph`, per bay, joined by the stairs and lift) and a
  GameplayKit state machine (`GKStateMachine`) per character driven only by real engine events. Nothing pretends: if an
  agent is idle, its character is idle, and every screen shows real state. A lower frame rate when nothing moves, and no
  rendering while the window is hidden.
- **Status:** speech bubbles with the last short status line; a **"!"** for approvals; a red cloud for errors or
  "stuck for 5+ minutes"; "zzz" for paused by usage limits; a wave when done. People have these as small floating icons; robots
  show theirs on their face screen (focused, happy, sleepy, X, "!"), plus a floating "!" while I hide the badges.
- **Windows and panels (SwiftUI):** a `NavigationSplitView` with the office in the middle, a sidebar (Task board
  with Planned / Working / In review / Done / Blocked, Inbox, Reports, Usage) and an inspector for the selected
  employee. Separate Staff and Settings windows. A `MenuBarExtra` with status, the Inbox and Pause everyone.
- **Feel like a real Mac app:** keyboard shortcuts for everything (⌘N new goal, ⌘I Inbox, ⌘1–⌘9 jump to an
  employee, Space to pause the selected one), standard menus, light and dark mode for the panels, VoiceOver labels
  on every control, a day/night window in the office that follows my clock, pinch and scroll to zoom, and optional
  quiet office sounds (off by default).
- **Looks made by a human designer, not generated.** The windows follow Apple's Human Interface Guidelines and should
  feel like a carefully made indie Mac app (the polish of Things, Linear or Panic's apps), not a generic AI dashboard:
  - a real design system in `DESIGN.md`: a 4/8-point spacing grid, a type scale in SF Pro, a small palette that agrees
    with the office, SF Symbols for icons, consistent corner radii;
  - none of the usual AI tells: no emoji used as icons, no purple-blue gradients, no glassy cards everywhere, no
    sparkle "AI" decoration, no everything-centred layouts;
  - real copy written like a person: short, specific labels and helpful empty states ("No approvals waiting.
    Your team is working."), never lorem ipsum or "Unlock the power of…";
  - in the 3D office: a limited palette, one consistent light direction, real materials and proportions, characters and badges
    readable at the default zoom, no neon, and nothing that looks like a toy or generated stock 3D;
  - the details people notice: aligned edges, proper focus rings and hover states, remembered window sizes, and
    animations under 250 ms that respect Reduce Motion.

## 6. Tools and architecture (industry standard, from scratch)

**The toolchain (what professional Apple developers use)**
| Job | Tool |
|---|---|
| Language | **Swift 6** with strict concurrency checking on |
| UI | **SwiftUI** (AppKit only where SwiftUI can't do something) |
| Office rendering | **RealityKit** (`RealityView`) + **GameplayKit** |
| IDE and build | **Xcode** (latest stable), a normal `.xcodeproj` that opens and runs with ⌘R. Generate it from `project.yml` with **XcodeGen** so it never gets merge conflicts. The generated project is not committed (gate 1); `scripts/bootstrap` regenerates it |
| Modules | **Swift Package Manager**: the engine is a local package the app depends on |
| Database | SQLite through **GRDB.swift** (migrations, observation for live UI updates) |
| Running the CLIs | Foundation `Process` (or Apple's **swift-subprocess** once stable) with async line-by-line output |
| Hook listener | Network.framework `NWListener` on a private Unix domain socket that only my user account can open (0600 in a 0700 folder under `~/Library/Application Support/HQ/`), with a per-launch token |
| Logging | Apple's unified logging (`os.Logger`), readable in Console.app |
| Tests | **Swift Testing** for units, **XCTest/XCUITest** for UI, **swift-snapshot-testing** for the office and panels |
| Performance | **Instruments** (Time Profiler, RealityKit trace, Metal System Trace, Allocations) |
| Code style | **SwiftLint** + **swift-format**, run in a git pre-commit hook and in CI |
| 3D art | **Blender** (free, installed by `scripts/bootstrap`) driven by Python scripts in background mode, exported to USDZ; **Reality Composer Pro** (comes with Xcode) for materials, lighting and the scene |
| Updates | `scripts/install` (rebuild and replace, keeping the previous build) until there's a Developer ID (gate 1); **Sparkle** with a private feed only after that |
| CI | `xcodebuild test` locally first; **GitHub Actions** on a macOS runner only after gate 2 |

**Repository layout**
```
hq/
  project.yml            XcodeGen spec → HQ.xcodeproj
  HQ/                    the Mac app: SwiftUI windows, menu bar, notifications, RealityKit office scene
  HQTests/               Swift Testing + snapshot tests for the app layer
  HQUITests/             XCUITest end-to-end tests (run with the fake adapter)
  Packages/HQEngine/     Swift package: adapters, orchestrator, task graph, worktrees, approvals,
                         memory, usage, GRDB store — pure, no UI, fully unit tested
  Art/                   Blender scripts and .blend sources, exported USDZ models, the Reality Composer Pro project
  Staff/                 default role cards
  Company/               default handbook
  scripts/               bootstrap (installs XcodeGen, SwiftLint, swift-format and Blender via Homebrew), doctor, reset
```

- macOS 26 or later, Apple Silicon. The app is sandbox-free (it must run CLIs and git) but uses the hardened runtime.
- Data lives in `~/Library/Application Support/HQ/` (database, logs, notes) and `~/HQ/` (worktrees, scratch work).
- `scripts/bootstrap` gets a fresh Mac from zero to ⌘R in one command.

## 7. Milestones

**M0: think and plan (gstack)**
1. **/office-hours** on this prompt: design doc (problem, user, wedge, risks, what "great" looks like).
2. **/autoplan:** CEO, design, DX and eng reviews. Lock the architecture; surface only taste decisions.
3. **/design-consultation:** `DESIGN.md` (the 3D warehouse's direction, palette, panel typography with SF Pro, the warehouse's
   rules, how it fits macOS's look, and the "made by a human" rules in §5). Start from a reference board of
   well-made human-designed Mac apps and low-poly games, described in words, never copied.
4. **/plan-design-review** on the plan, raising every design score to at least 8/10 before any UI code.
5. **/design-shotgun** for the office, an employee inspector, the task board, the Inbox, a Report and the Staff
   window, then build the chosen ones as SwiftUI **previews** (`#Preview`) I can open in Xcode.

**M1: project skeleton.** XcodeGen project, HQEngine package, SwiftLint, swift-format, pre-commit hook,
`scripts/bootstrap`, an empty window and menu-bar icon that build and launch. All green.

**M2: engine core with the fake adapter.** Plan schema, validation, task graph, concurrency cap, worktrees, QA
loop, merge, Report, GRDB store and migrations, crash recovery. Full Swift Testing coverage. A whole goal runs end
to end with fake employees.

**M3: Claude Code adapter + hooks.** Headless runs with streamed events, session resume, tool allowlists per
permission level, hooks posting to the listener, approval requests routed to the Inbox and to notifications,
usage capture, limit detection and auto-resume.

**M4: the CEO for real.** Prompts and role cards (including the "work like human developers" rules and the gstack
company process in §3, with the skill-to-phase mapping and the written-out fallbacks), the plan schema with a real
model, re-planning when a task fails, quick-question cards, decision meetings with decision cards, memory files, the model router (step 8 in §2). An eval set of 20
goals (code, research, writing, mixed) scored on plan quality, done-when passed, and rounds needed.

**M5: the office.** Started 24 December 2026: I approved the new layout, `docs/gate-warehouse/round-4/`; my trial re-run goes on in parallel. It includes the room and animation additions in §5. 3D art, the growing warehouse (layout engine, bays, mezzanine levels, dimmed bays), two cameras, light that follows the clock, characters, pathfinding, state machines driven by real events, bubbles and icons.
Snapshot tests of each state, and an XCUITest that runs a fake goal and checks the right characters move through
the right states.

**M6: every panel and day-to-day use.** Task board, Inbox, Reports with Open in Xcode / VS Code / Cursor, Staff
and Settings windows, handbook editor, Usage panel, menu-bar extra, night shift, keep-awake while working,
keyboard shortcuts, VoiceOver. The full company (32 roles, minimum staff), hiring by workload, projects with
priorities, training and the Training report, and the building's panels and settings. The inspector's Now /
Watch / History tabs, the watch wall, Replay, the Activity feed and the Meetings section. The CEO's approvals, with "Decided by the CEO" and
Settings → Approvals (owner change 13). Going anywhere in the office: Fly, Walk, Go to, the map and saved views (owner change 14). After my yes to
`docs/gate-warehouse/round-6/`: the wing with the garage, gym and play zone (owner change 15), with every item there from the start and a switch for each on the Office items page (owner change 18, which replaces the office levels).

**M7: more brains.** Codex and Gemini adapters behind the same protocol, off by default, with the same tests
against the fake event format.

**M8: ship it to myself.** A signed `.app` in `/Applications`, an optional Login Item (`SMAppService`) so HQ starts
at login, `scripts/install` for updates (gate 1), and a README with setup from zero. Optional later: an iPhone companion
app (SwiftUI, sharing HQEngine's models) for the Inbox and Reports over my private network.

**After every milestone**
- **/review**, **/verify**, **/gstack-ship** (PR with evidence), **/document-release**, **/retro**. Until gate 2
  allows a GitHub remote, `/gstack-ship` stops before pushing: commit locally and write the PR description into
  `docs/releases/` instead.
- `xcodebuild test` green (units, snapshots, UI tests); SwiftLint and swift-format clean.
- **After M5 and M6: /design-review** on screenshots of every window and the office in light and dark mode. If the
  skill only works on web pages, apply its checklist by hand to the screenshots. Fix everything below 8/10.
- **Instruments:** the office holds 60 fps with 60 employees in a fully grown building with 3 floors on a 16 GB
  Mac, and the app idles under 1% CPU.
- **/careful** or **/guard** around worktree deletion, merges, and anything that runs shell commands.

## 8. Guardrails (non-negotiable; copy into CLAUDE.md)

- **Each person's own use, on their own Mac, with their own accounts.** No App Store release, no ready-made download, no hosted
  version, and nobody shares a subscription with anyone else. HQ drives the official CLIs as they are; it never reads, copies or
  reuses their sign-in tokens. *(Changed by owner change 20; it was "Personal use only".)*
- **Never spend money without my explicit yes.** No paid accounts, API keys, plan upgrades, paid apps or services.
  Subscriptions I already have are the default brains.
- **Nothing leaves the office without me.** Employees never send emails or messages, post anywhere, push to a
  remote, open pull requests, deploy, or buy anything. Those become drafts or Inbox requests.
- **Never merge into my main branch** or change my files outside a worktree: only by the owner's own click on Merge. HQ works
  only in folders the owner added in Projects, at the access they chose there. *(Changed by owner change 23, gate 3.)*
- **Stay in the workspace.** Employees work only in their worktree or HQ's scratch area. Reading or writing anywhere
  else, installing global packages, or changing system settings needs an Inbox approval.
- **No skipping permissions.** Never run any agent with its "skip all permission checks" mode. Use allowlists per
  permission level instead.
- **Never delete my work.** Worktrees and branches are removed only after the goal is merged or I discard it, and
  deleting a goal moves it to the Trash first.
- **Secrets** live in the macOS Keychain, never in the repo, logs or role cards. Redact anything that looks like a
  key from logs and the office bubbles.
- **Local only.** The hook listener is a private local socket that only my user account can open, with a
  per-launch token. Nothing listens on the network.
- **Licences:** only assets and libraries whose licences allow this use, listed in `LICENSES.md`.

## 9. 🛑 STOP gates (ask me, with your recommendation, then wait)

1. After **/autoplan**: the taste decisions, the name, the default staff, and the art direction (show 2–3
   office samples; since 23 December 2026 this is the mini gate before M5, with rendered 3D samples). Also: whether to commit the generated `HQ.xcodeproj` (committing it
   brings back the merge conflicts XcodeGen avoids), and whether to use Sparkle before there's a Developer ID or a
   `scripts/install` rebuild instead.
2. **Before anything that costs money or reaches outside the Mac,** listed with its cost: an Apple Developer
   membership for notarizing ($99 a year; until then sign with a local certificate), any paid
   3D asset pack, GitHub Actions macOS minutes, Tailscale for the phone app.
3. **Before the first real run in one of my existing project folders** (show the plan and the permission levels).
   *(Answered yes on 27 December 2026, under the rules of owner change 23: `docs/owner-changes-2026-12-27-existing-projects.md`.)*
4. **Before turning on Codex or Gemini** (pressing Turn on in HQ is my yes for that tool, owner change 19), before raising the concurrency cap above 3 (hiring never raises it), and
   before raising the training budget above 10%.
5. **Before HQ is added as a Login Item.**

Anything else (code, tests, refactors, local builds, art, docs, fake-adapter runs): just do it.

## 10. Definition of done

1. **A real Mac app:** HQ.app launches from `/Applications`, has a Dock icon, a menu-bar icon, standard menus and
   shortcuts, and opens in Xcode and runs with ⌘R after `scripts/bootstrap` on a fresh Mac.
2. **End to end:** I type "build a one-page site for a coffee shop with a menu and a contact form". The CEO plans
   it; the product manager, tech lead, UI/UX designer, frontend developer and QA engineer do their parts in separate worktrees using the
   project's standard tools (formatter, linter, tests) and the gstack phases in §3; QA passes it; and I get a Report
   with the phase checklist and a goal branch that builds and opens in my editor with one click.
3. **Non-code goal:** "research 5 project-management apps and write a comparison" ends with a document with
   sources, written by the market researcher and the content writer, fact-checked against its sources, checked by
   QA.
4. **Truthful office:** every animation comes from a real engine event (snapshot and XCUITest with the fake adapter).
5. **Approvals:** a task that needs a package install raises a "!", a notification and an Inbox card; Deny stops it
   cleanly, Allow lets it continue.
6. **Survives restarts:** force-quit HQ mid-goal; on relaunch, the office comes back and the goal finishes.
7. **Usage limits:** a simulated limit puts the right employees to sleep and wakes them up after the reset.
8. **Quality:** all gstack reviews pass, `xcodebuild test` is green, lint is clean, 60 fps with 60 employees
   in a 3-level warehouse in Instruments.
9. **Human-made look:** the last `/design-review` scores every window at 8/10 or higher, and none of the AI tells
   listed in §5 appear anywhere.
10. **Docs:** `README` (setup from zero), `DESIGN.md`, `ARCHITECTURE.md`, `STAFF.md` (how to write a role card,
   and drills), `LICENSES.md`, and an owner's runbook (give a goal, approve, merge, project priorities, hire and
   release by hand, read the Training report, pause everyone, reset).
11. **Hiring (fake adapter):** three projects at once make HR hire temporary copies up to the cap, then release
   them back to exactly one per role. The cap is never raised without me, and a cap-limited queue produces the
   Inbox card.
12. **Training (fake adapter):** 15 simulated nights train every permanent employee exactly once (and 5 nights do,
   after changing the setting to 5), within the budget; a tool update moves the right employee to the next night;
   nothing in a role card changes until I approve it in the Training report.
13. **Building:** growing in area, then adding floors when the lot is full; wings and floors going dark; removal
   after 7 simulated days (never below the starting size); and the layout surviving a restart. The layout
   engine's rules (departments together, walkable paths to the meeting room, coffee and door, no overlaps) have
   property tests.
14. **More non-code goals:** "Analyse this sales CSV and tell me what's working" goes to the Data analyst and ends
   with charts and a summary; "Plan the launch of my app" brings in the Marketing manager, Social media manager and
   Financial analyst.
15. **Watch and History:** Watch updates within a second for a fake developer, writer and analyst; the watch wall
   shows 4 at once; History links work; Replay steps commit by commit; no extra CPU when nobody is watched.
16. **Decision meetings:** a goal with a real choice triggers a meeting with the right attendees, independent
   positions, at most 3 rounds, a decision card in my Inbox, dependent work waiting while other work continues, my
   mid-meeting question answered next round, my call saved as a precedent, and the transcript in Meetings, History
   and the Report. The CEO decides a routine one with a record; a card that reaches me is never decided for me.
17. **The 3D warehouse** (owner changes 8 to 11, and my additions of 24 December 2026):
    - A new company starts in the starting hall. Hiring past a department's desks first fills the spare bay (the crane
      lowers the desks), then makes the hall one bay longer at that end, then adds a mezzanine level once the lot is full, all built from the 3D modules with a valid layout;
      empty bays dim their lights and are removed after 7 simulated days.
    - The overview and the walk-in camera both render every department, and V switches between them with an eased move.
    - B hides and shows the badge overlay; the scene itself has no glowing signs.
    - The light follows the clock: a morning, a noon, a golden-hour and a night snapshot each differ as expected.
    - The dog's visits and naps follow its rule from real events.
    - Every character state (including talk, arrive and leave, with the sliding door) has an offscreen-render snapshot, and
      the XCUITest's fake goal drives the right characters through the right states.
    - The hub's screens and the desk monitors match the real state: the same numbers as the Task board, Activity and Usage
      panels, and each monitor's colour matches its employee's state. Clicking a screen, a hexagon badge or the Library opens
      the right place.
    - The parcel count always equals what's waiting for me; rack lights equal live runs; a shipped goal adds exactly one card; nobody with a task
      plays an idle animation; a waiting employee is at the outbox and goes back once I answer. The full list is in `docs/plan.md`, part 12.
    - Every role card maps to exactly one toolbot design and one human look; the line-up has 32 distinct, labelled silhouettes.
    - Switching an employee's appearance changes only its look, never its work, permissions or history.
    - Toolbots never use the stair; every desk, dock, room and the charging bay can be reached on a level or ramped path, tested
      for humans and toolbots separately. Idle toolbots park in the charging bay; working ones are docked at their desks.
    - Every zone, the lift, the charging dock and the unpacking spot are on the robot lane, which never crosses the lounge rug.
      Where a walkway meets it there is a painted crossing, and robots wait there for people.
    - Product shares an edge with Engineering's side and with Design; People and admin is next to the door.
    - Idle people go to the lounge, coffee bar or Library. In the evening they leave by the door while idle robots charge; anyone on
      a task stays; everyone is back in the morning.
    - A robot hire arrives in a crate at the unpacking spot; a human hire walks in through the door.
    - Changing a role's look swaps its desk between a chair and a dock, and a person and a robot open the same employee card.
    - Each zone shows exactly one name, on its badge, in every view; nothing is painted on the floor and no sign stands there.
    - A person and a robot can pass each other between any two zones, also when the spare bay is full.
    - With Reduce Motion on, figures fade between places instead of walking or rolling.
    - My character, when I turn it on, appears only while I'm active in HQ and goes to the Inbox desk, a meeting or a watched
      department from real events; it never appears when I'm away.
    - The signs of life (cups, night-shift lamp, bell, stuck flicker) appear only from real events, and Reduce Motion turns
      the animated ones off.
    - Instruments: 60 fps with 60 employees in a fully grown 3-level warehouse on a 16 GB Mac, and under 1% CPU at idle with
      the window open and nothing moving.

Start now with **/office-hours**.
18. **The CEO's approvals** (owner change 13, 24 December 2026):
    - No item that is always mine can be approved by the CEO, whatever its output says.
    - With default settings, a routine question, a retry or re-plan, a step-up and a temporary hire make no card for me and one record each.
    - Web access for a goal asks me by default; handed to the CEO, it decides, and only reading is allowed.
    - An escalated card has the CEO's recommendation as its first button.
    - Overturning a CEO decision before it takes effect restores the state from before it.
    - A missing research input ends in a re-plan by the CEO, with no card for me.
19. **Go anywhere in the office** (owner change 14, 24 December 2026):
    - Every named place in the floor plan can be reached in Walk and in Fly, and Go to reaches each of them.
    - Walk and Fly never end up inside a wall, desk, railing, floor or roof, and never pass through a figure (many random paths).
    - The stair and the lift take Walk between every floor.
    - The mini-map's position matches the camera's, and a bookmark comes back to the same view.
    - Reduce Motion turns every glide into a fade.
    - With the keyboard only, Tab and Return reach every place, the arrows and W A S D move, and ⌘0 goes home.
    - W moves the camera in Walk and in Fly from the start, after the office has been at rest, and after every panel over it closes (owner change 16).
    - Walking into the stair from 8 directions leads over it; Fly passes every door; Go to never holds up a picture.
20. **Perks and office items** (owner change 15, 24 December 2026; `docs/owner-changes-2026-12-24-office-perks.md`; levels removed by owner change 18, 25 December 2026; `docs/owner-changes-2026-12-25-no-levels.md`):
    - 4 parked cars are always present and never move; employees never use them, and no lane or path enters the garage.
    - Idle people use the lounge, gym or play zone; idle robots charge.
    - No perk plays while work waits for that employee, and no perk starts a Claude run.
    - A new install and an older office both open with every item. No level is shown anywhere, and no upgrade card is ever made.
    - Switching an item off removes it from the office and from Go to; switching it on brings it back.
    - With 60 employees and every item on: 60 fps on a 16 GB Mac, under 1% CPU at idle.
    - 60 fps while walking through the busiest zone.
21. **Pop-ups that look like macOS** (owner change 21, 27 December 2026; `docs/owner-changes-2026-12-27-native-popups.md`):
    - Every sheet, card, banner and panel is made of system parts, in light and dark, and with Reduce Transparency on.
    - Every sheet closes with Esc and does what it asks for with Return.
    - Teal, as in the icon, is the only accent. Green means done, orange waits for me, red is stuck.
22. **A clean UI and a more spacious office** (owner change 22, 27 December 2026; `docs/owner-changes-2026-12-27-clean-ui.md`):
    - Every page has one main button and shows only what matters now; an empty page has one line and one button.
    - Main aisles are at least 4 m, side aisles 2.5 m, and zones 3 m apart, also after the office has grown.
    - Robot lanes are thin paint that lights up only beside a moving robot, and can be hidden.
    - Each department is named once, zero is never shown, and names of places and people appear only when they matter.
    - "Needs you" over someone's head opens that very card.
    - 60 pictures a second with 60 employees, and under 1% CPU when nothing happens.
    - `scripts/native-check` finds no hand-drawn outline, border or shadow.
23. **My existing projects** (owner change 23, 27 December 2026; `docs/owner-changes-2026-12-27-existing-projects.md`):
    - HQ reads only folders I added; Read only never changes one, and Work on a branch changes one only when I click Merge.
    - Private files, build folders and files over 50 MB never reach an employee, a log, a prompt or a brief; one can be asked for in
      the Inbox, for that file and that task.
    - A code project and a folder of documents each get a brief, refreshed after a merged goal and after commits of my own.
    - "Continue where I left off" says what it understood and fixes failing tests first.
    - Merge backs up what it replaces, Discard leaves the folder exactly as it was, and uncommitted changes survive both.
