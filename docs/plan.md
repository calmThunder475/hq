<!-- /autoplan restore point: ".gstack/tmp/autoplan/main-autoplan-restore-20261219-010031.md" -->
# HQ implementation plan (M0–M8)

Source of requirements: `HQ-BUILD-PROMPT.md` (the brief). Design decisions and the approval/safety contract:
`docs/designs/hq.md`. Owner-written input: `docs/design-doc.md`. This file turns them into an ordered build
with deliverables and checks per milestone. Gate questions are listed in `docs/designs/hq.md` → Open Questions.

## Implementation plan

### Architecture at a glance

- `Packages/HQEngine` (Swift package, no UI, Swift 6 strict concurrency). Modules:
  - `HQModel`: Codable types for goals, tasks, plan schema, events, approvals, grants, usage, role cards.
  - `HQStore`: GRDB database, migrations, and observation streams for the UI.
  - `HQAdapters`: the `AgentAdapter` protocol, `FakeAdapter`, `ClaudeCodeAdapter` (M3), and Codex and Gemini
    (M7).
  - `HQOrchestrator`: plan validation, the task graph, the concurrency cap, the review/QA loop, merge, Report,
    and recovery.
  - `HQGit`: worktree, branch, merge and diff operations through the `git` CLI.
  - `HQApprovals`: rule evaluation (role permission level, handbook rules, grants), the Bash decision table, and
    the approval/question records.
  - `HQListener`: an `NWListener` on a private Unix domain socket (`~/Library/Application Support/HQ/run/hook.sock`,
    mode 0600 in a 0700 folder; gate 1, d5) with the `/event` and `/decide` endpoints, the per-launch token and
    per-session tokens.
  - `HQMemory`: handbook, staff notes, role shared notes, onboarding packs, and per-workspace notes.
  - `HQCompany` (M6, owner changes): departments, roles, minimum staff, temporary hires, projects and their
    priorities, the slot share, the training rota and drills. Pure logic over `HQStore`, driven by the same
    `Clock`, so hiring and training run in fake-time tests.
  - `HQBuilding` (M5 rendering, M6 settings): the layout engine for floors, wings and desks, as pure value types
    with property tests; the RealityKit scene only draws what it returns.
  - `HQUsage`: usage aggregation, limit detection, the sleep/wake scheduler, night shift, and the power
    assertion.
- `hq-hook`: a small Swift command-line target, bundled into `HQ.app/Contents/Helpers/`. It reads hook JSON
  from stdin, posts it to the listener, and prints the decision. It denies on every error.
- `HQ` (the app): SwiftUI windows, `MenuBarExtra`, notifications with actions, and the RealityKit warehouse
  (`RealityView`) driven only by `HQStore` observations.
- `HQTestSupport` (linked only by test and preview targets): the `DecisionInjector`, fakes and the shared
  `Clock`/`Timeouts` test doubles. `hq-engine-testhost`: an executable target the kill-per-state tests spawn,
  SIGKILL and relaunch on the same temporary roots.
- `HQTests` / `HQUITests`: Swift Testing, swift-snapshot-testing, and XCUITest on the fake adapter.
- Data: `~/Library/Application Support/HQ/` (hq.sqlite, logs, copies of staff/company) and `~/HQ/` (repos,
  worktrees, scratch).

### Gate 1 decisions (2026-12-19, binding)

The owner answered every gate 1 question (`docs/gate1/owner-answers.md`) and added a full company, hiring,
training and a growing building (`docs/owner-changes-2026-12-19.md`). This section wins over anything older in
this file. The accepted-obligation blocks further down and the Review record are kept unchanged as the record of
the reviews; where they still say 127.0.0.1, a new port, two `HookInstaller` methods, "provisional", or the
9-role roster, read them through this section.

| # | Decision | Answer |
|---|---|---|
| Q1 | Name | HQ |
| Q2 | Commit `HQ.xcodeproj` | No; `scripts/bootstrap` runs XcodeGen and `.gitignore` lists the project |
| Q3 | Updates | `scripts/install` until there's a Developer ID |
| Q4 | Default staff | Superseded: 32 roles, one of each always employed (owner changes 0–1) |
| Q5 | Art direction | A (studio pods, 16×24 characters), C as the night look; the 10-desk layout becomes the growing building |
| Q6 | Hook delivery | Per-run `--settings` only |
| Q7 | Unanswered approval | Deny and end, resumed through the resume contract |
| Q8 | If the spike fails | (b) every toolchain command becomes an Inbox approval until a sandbox works |
| Q9, d1 | Per-goal usage budget | Built, off by default |
| Q10 | E1 replay, E2 digest | Both kept |
| Q10 | How the Mac is used | All three (desk, external display, laptop). Night shift and training run only while the Mac is awake. After sleep, recover on wake with the recovery table; the morning digest and the Training report say what was skipped. Nothing beyond the IOKit assertion tries to stop sleep |
| Q11, d2 | Spike before M2 | Yes, at the end of M1 |
| Q12, d3 | Trial run after M4 | Yes |
| Q13, d4 | Non-git folders | Scratch copy with backups |
| Q14, E8 | Quota reserve | On |
| Q15, d5 | Listener | **Changed:** a private Unix domain socket only the owner's user can open (0600 socket in a 0700 folder under `~/Library/Application Support/HQ/`), still with the per-launch token. The Local-only guardrail is reworded in `CLAUDE.md` and the brief |
| Q16, uc1 | Agents' git work | (a) HQ's own clone per goal in `~/HQ/repos/<goal>` |
| Q17 | The look | Kept as `DESIGN.md` has it (fern accent, rows not cards). The pixel art itself (Q5) is superseded by owner change 8 |
| p1 | This plan and the design doc | Approved with the owner changes added; no further review stop |
| — | gstack | Upgrade 1.104 → 1.113.1 before M1 |
| — | gstack telemetry | Off, for HQ's runs and this build |

Gate 4 now also covers raising the training budget above 10% (owner change 5). Hiring never raises the
concurrency cap.

### M0: think and plan
1. /office-hours → `docs/designs/hq.md` (done; approved at gate 1 with the owner changes).
2. /autoplan on this file → locked architecture, test plan, Decision Audit Trail.
3. /design-consultation → `DESIGN.md`: palette from the office art, SF Pro type scale, 4/8 pt grid, radii, SF
   Symbols, sprite rules, and the "made by a human" rules.
4. /plan-design-review on this plan → every design dimension at least 8/10 before any UI code.
5. /design-shotgun for the office, inspector, task board, Inbox, Report and Staff window. The chosen directions
   become `#Preview`s, including 2–3 art-direction samples for gate 1.
6. **🛑 Gate 1** (answered 2026-12-19: `docs/gate1/owner-answers.md`, with `docs/owner-changes-2026-12-19.md`).
   See "Gate 1 decisions" below.

### M1: project skeleton
- `project.yml` (XcodeGen; the generated `HQ.xcodeproj` is **not** committed, gate 1 Q2: `.gitignore` lists it and
  `scripts/bootstrap` regenerates it): targets HQ (app), hq-hook (tool, embedded), HQTests, HQUITests. The local package is
  `Packages/HQEngine`. Swift 6 language mode with strict concurrency, macOS 26 deployment target, arm64,
  hardened runtime, no sandbox.
- `scripts/bootstrap`: runs `scripts/doctor --prereqs` first and stops if anything is missing. Then Homebrew
  installs `xcodegen`, `swiftlint` and `swift-format`, and it runs `xcodegen generate`, installs the pre-commit
  hook, and resolves packages. It is idempotent and safe to re-run. Each step prints `[n/5] <step>`. On failure,
  it names the step that failed, the command that failed, and the command to re-run.
- `scripts/doctor`: checks for macOS 26 or later and Xcode 26 or later, Homebrew, the tool versions, the resolved path and
  version of `claude` and its sign-in status (read only, no tokens), the gstack version, and free disk space
  under `~/HQ`. Each missing prerequisite is printed with its install command. With `--prereqs`, it checks only
  what bootstrap needs.
- `scripts/reset`: prints the exact folders it will move to the Trash, then asks for confirmation. With `--yes`,
  it skips the prompt. With no terminal and no `--yes`, it exits 2 with "re-run with --yes".
- `scripts/install` (gate 1 Q3: chosen instead of Sparkle until there's a Developer ID): builds Release, keeps the
  previous build in `~/HQ/releases/`, and replaces `/Applications/HQ.app` only when no task is Working. It is an
  addition to the brief's `scripts/` layout; M1 ships its skeleton and M8 finishes it.
- **Script contract** (bootstrap, doctor, reset, install, eval, record-fixtures): exit 0 on success, 1 on
  failure, 2 on usage errors. Errors go to stderr as `HQ-<AREA>-<NNN>: what happened`, then a `Fix:` line and a
  `Docs: docs/errors.md#<code>` line. `--help` is available on every script, and nothing prompts without a
  terminal.
- **Docs from day one:**
  - `README.md` has copy-paste blocks for the prerequisites, `scripts/bootstrap`, `scripts/doctor`, build and
    test, and (from M2/M3) running the demo goal;
  - `ARCHITECTURE.md` starts with one **Paths and flags** table listing every folder, environment variable and
    flag. Its casing is final: `Staff/`, `Company/`, `~/HQ/{repos,worktrees,scratch,work,backups,releases}`, and
    `~/Library/Application Support/HQ/{hq.sqlite,logs,backups}`;
  - `docs/errors.md` is the error catalog, started with the first error path.
- **Data-root override:** `HQ_DATA_ROOT` and `HQ_WORK_ROOT` replace `~/Library/Application Support/HQ` and
  `~/HQ`. Every test uses temporary roots, and a guard test fails if any test touches the real paths. M4's eval
  path refusal is built on the same mechanism.
- `.swiftlint.yml`, `.swift-format`, and a pre-commit hook running both on staged Swift files.
- The app: an empty `NavigationSplitView` window, a `MenuBarExtra` with the status line "Office is quiet" (its
  full contents come in M6), and standard menus.
- **Spike placement (taste d2, accepted at gate 1):** the `Spikes/claude-headless/` spike described in M3 runs at the
  end of M1, before M2, so the FakeAdapter scenarios are written from real fixtures and M2 doesn't build on an
  unproven contract. It uses only `~/HQ/work/` scratch folders and the existing subscription.
- **Eng review of the gate 1 changes:** after the spike and before M2, /plan-eng-review runs on "Gate 1
  decisions" and "Owner changes" (the Unix-socket listener, the company, hiring, training and the building),
  auto-deciding and recording its fixes here. The owner waived another review stop at gate 1, not the review.
- `LICENSES.md` started, listing GRDB (MIT) and swift-snapshot-testing (MIT).
- Check: `xcodebuild -scheme HQ build test` is green, lint is clean, and the app launches. The time from
  bootstrap to the app launching is measured once on this Mac, with warm Homebrew, and recorded in `docs/tthw.md`.

### M2: the engine core on the fake adapter
- The plan schema, as Codable JSON:
  - `size` (S/M/L);
  - `tasks[]` with `id`, `role`, `title`, `instructions`, `depends_on`, `done_when[]`, `size`, `phase`, `skill`,
    `touches[]` (path globs, used to catch conflicts).
- Validation:
  - no cycles, and every role exists and is hired;
  - every `done_when` item is checkable: it names a command, a file, or a reviewer check;
  - tasks that touch overlapping paths are serialised;
  - more than 8 tasks, or a real workspace, means the plan needs approval;
  - the size decides the phase path (brief §3):
    - S runs one task with only `/plan-eng-review` and no Think phase;
    - M runs every phase except Design when nothing has a UI;
    - L runs every phase, and the plan always waits for **Approve plan**.

    A plan whose phases don't match its size is invalid.
- Repair loop: up to 2 re-asks of the CEO, then the plan surfaces as a problem card. Each re-ask lists every
  error as `<json path>: <bad value>: <rule>; <valid example>`, for example `tasks[3].depends_on: "t9": unknown
  task; valid ids: t1..t5`. The problem card shows the same list to the owner.
- The plan schema is published as `Packages/HQEngine/Schemas/plan.schema.json`, with an annotated example plan.
  The CEO prompt includes it, and a test checks that the example validates. Role cards get the same treatment:
  a front-matter schema, one full example card, and validation at load time with errors per field.
- Task graph runner: structured concurrency, a cap of 3 (from settings), and states Planned → Working →
  InReview → Done or Blocked/Paused/Failed.
- Worktrees:
  - for a git workspace, each goal first gets an **HQ-owned clone** of the owner's repo at `~/HQ/repos/<goal>`
    (`git clone --no-hardlinks`, with `core.hooksPath` set to an empty HQ folder, so the owner's git hooks never
    run on agent commits). Nothing in the owner's `.git` is written until Merge. The sandbox write allowlist for
    a run is exactly its worktree, that clone's `.git` and HQ's scratch folder; a spike item shows a commit works
    with it;
  - `~/HQ/worktrees/<goal>/<task>` on the branch `hq/<goal>/<task>`, made from the clone's goal branch
    `hq/<goal>/main`;
  - non-git folders (taste d4, accepted at gate 1: scratch copy with backups) get a git repo in
    `~/HQ/scratch/<goal>/repo` (a copy), never inside the owner's folder.
    With the scratch copy, **Merge** copies the goal branch's changed files back into the owner's folder. Every file it would
    overwrite is first copied to `~/HQ/backups/<goal>/`, and the Inbox card lists the files before the owner
    confirms. The copy is a transaction: a manifest is written first, and if the copy fails partway, the card
    lists the files copied and not copied, and offers **Restore from backup** using the manifest. Retry is
    allowed only after that is reconciled. A test injects a failure at file N;
  - a goal with no workspace works in `~/HQ/work/<goal>/` (a fresh git repo). There, Merge only marks the goal
    done, and the folder stays in place.
- The review loop: the Tech lead reviews code tasks, then QA checks against `done_when`. A failure goes back to
  the task's owner with notes, up to 3 rounds, then the CEO decides or asks the owner (brief §4.5).
  **Verdicts (decided in M2, owner confirmed):** a review or QA run ends its turn with a fenced `hq-verdict`
  block, `{"verdict": "pass"|"fail", "notes": "…"}`, the same pattern as `hq-question`. A missing or unreadable
  block counts as a fail with a note. HQ still checks every `done_when` itself: files exist, and commands run in
  the sandboxed runner from M3 (until then they are listed in the Report as not checked). A review or test
  *task* (the goal-level ones) that fails has no single owner to send it back to, so it becomes a decision card
  for the CEO (M4) or the owner.
- Merge: task branches go into the goal branch and the checks run again. A conflict only in files the task
  declared in `touches[]` goes back once to that task's owner. Any other conflict becomes a card listing the
  files, both branches and a suggested owner. Merges and worktree deletion are wrapped in the same guard /careful uses: nothing outside
  `~/HQ/` is touched, and a dry run is logged first. Worktrees and branches are removed only after the owner's
  Merge or Discard. Discard moves them to the Trash.
- Report: a Codable model and a Markdown renderer covering the phase checklist, the diff stats, files changed,
  usage, what's left, and the branch.
- Store: GRDB migrations v1 for goals, tasks, task_edges, sessions, events (append-only), approvals, grants,
  questions, usage and settings.
- **Failure handling (CEO review, Sections 1–2)**, each with a unit test on the fake adapter:
  - a CEO plan that is a refusal, or empty, goes straight to a problem card showing the reply, not into the
    repair loop. Malformed or invalid JSON uses the repair loop;
  - any `HQGit` error (disk full, bad ref, locked index) fails that task. Its card shows the code, the git
    command and exit code, and the redacted git message, with **Retry** (at most 2 times) and **Open worktree in
    Finder**. On recovery, a `.git/index.lock` inside an HQ worktree is removed only when no `git` process holds it;
  - a database write failure shows a banner with the SQLite result code, the free disk space, the database path
    and **Open HQ data folder**. New starts pause. HQ probes for a successful write every 30 s, backing off to
    every 5 min;
  - before any migration runs, `hq.sqlite` is backed up with SQLite's online backup API (GRDB's
    `backup(to:)`, never a plain file copy, which can miss the WAL) and the copy passes `PRAGMA integrity_check`. It goes to `~/Library/Application Support/HQ/backups/`. If that
    copy fails, the migration doesn't run. If the migration fails, the backup is restored, new starts stay
    paused, and a banner names the failed migration version. Both paths have tests.
- **Demo goal (the DX magical moment):** a bundled demo scenario on the FakeAdapter that runs in
  `$HQ_WORK_ROOT/demo/`. It covers plan → work → an approval that really holds → QA fail then pass → Report, and
  needs no `claude` and no quota. A test checks it reaches a Report.
- Process bookkeeping: each `claude` child's PID and start time is stored in `sessions` before its first event.
  On relaunch, HQ first finds any surviving child with a matching PID and start time, sends SIGINT and then
  SIGTERM, and waits for it to exit. Only then does it resume, so two processes never share one session.
- Recovery on launch, one rule per stored state:

  | Stored state | On relaunch |
  |---|---|
  | Planned | stays Planned; the scheduler picks it up |
  | Working | `--resume <session>` with "HQ restarted; continue where you left off." |
  | InReview | the review or QA run is resumed the same way |
  | Paused | stays Paused |
  | Blocked, approval unanswered | stays Blocked; the Inbox card is still there |
  | Blocked, question unanswered | stays Blocked; the question card is still there |
  | Blocked, safety hooks didn't load | stays Blocked with the error; the owner chooses Retry (at most 2 automatic retries before that, then an Inbox card) |
  | Asleep on a usage limit, reset time stored | stays asleep; the wake timer is re-armed from the stored reset, or the retry backoff (15, 30, then 60 min; after 4 tries an Inbox card) |
  | Goal paused by its budget (E3) | stays paused; the budget card is still there |
  | New starts paused by the quota reserve (E8) | stays paused until the window resets or the owner resumes |
  | Task `Blocked(.budget)` (E3) | stays Blocked; when the owner picks Raise budget, it resumes through the resume contract |
  | Blocked, approval answered while HQ was closed | impossible: answers come only from the app's UI |
  | Allow grant written but not yet used | the resume contract runs now; the grant keeps its original 30-min expiry |
  | Done / Failed | unchanged |

  Each row has a test that kills the process at that state. The test also leaves an orphaned fake child running,
  and checks that it is stopped before the resume.
- `FakeAdapter`: scripted event timelines loaded from JSON scenarios (happy, qa-fail-then-pass,
  needs-approval, question, rate-limit, crash), with a deterministic clock. With d2 accepted, each scenario is
  derived from a recorded spike fixture, and a test checks every scenario event type exists in the fixtures.
- Goal replay (CEO E1, see "Accepted CEO obligations" at the end of this plan): in M2 it replays the task state
  sequences; in M5 it drives the office in snapshot tests. The release-build replay viewer is deferred to after
  M8 (TODOS.md).
- Per-goal usage budget (CEO E3, accepted at gate 1: built, off by default): the
  counting and the pause on the fake adapter in M2, the hook deny in M3, and its UI in M6. See "Accepted CEO
  obligations".
- Secrets (API keys and similar, if any are ever approved at gate 2) go in the macOS Keychain, never in the
  database, logs or role cards. Everything that's logged or shown in a bubble goes through one `Redactor`.
- **Engine robustness (eng review):**
  - **Merge into the owner's repo:** after the Inbox approval, HQ fetches `hq/<goal>/main` from the clone into the
    owner's repo and merges there. The Merge card first shows a preflight: a clean working tree, no rebase or
    merge in progress, and how far ahead or behind `main` is. A dirty tree or an operation in progress refuses
    the Merge with the reason. The owner's `main` changes only through this approved step;
  - **Non-git copy-back:** content hashes are recorded at copy time. At Merge, a three-way check (the file at copy
    time, the owner's current file, the goal's result) turns every file the owner changed into a conflict list on
    the card, never a silent overwrite. Copies have limits (2 GB, 50,000 files) and skip `node_modules`, `.build`,
    `DerivedData` and `.git`;
  - **`touches[]`:** overlap is checked conservatively (literal path prefixes; anything ambiguous serialises).
    After each task, its actual diff is compared with `touches[]`, and undeclared files go on the review notes;
  - **Plan size and UI:** each plan has an explicit `ui: true|false` field, which decides the Design phase;
  - **Concurrency slots:** every live `claude` process counts against the cap (CEO planning, work, Tech-lead
    review, QA). The canary blocks new starts while it runs. A held `/decide` keeps its slot for at most the 30 s
    hold, then the run ends and frees it;
  - **Process groups:** each run is spawned in its own process group (`posix_spawn` with
    `POSIX_SPAWN_SETPGROUP`). Its PGID is stored with the PID and start time. Stop, orphan cleanup and
    **Emergency stop** use `killpg` (SIGINT, then SIGTERM after 5 s), so `npm test`, dev servers and watchers
    started by an agent stop too. Emergency stop ends the running process groups as well as pausing and revoking
    grants. Test: a fake child forks a grandchild, and both are gone before any resume;
  - **Event volume:** the raw stream goes to a per-session log file, redacted before writing. Only coarse engine
    events go into SQLite. UI observation is throttled to 200 ms. Raw session logs are deleted 30 days after their
    goal is merged or discarded; coarse events are kept. The stream reader handles lines over 1 MB and UTF-8
    split across reads;
  - **Session identity:** the session ID from each run's init event is stored, not only the one HQ chose. If
    `--resume` fails or the session isn't found, HQ starts one fresh run with a context summary, then shows a
    card. Every resume prompt includes `git status` and a diff summary, and QA runs on resumed work regardless;
  - **Clock and timeouts:** every sleep, timeout, backoff and watchdog takes an injected `Clock`. All durations
    come from one `Timeouts` value (also passed to `hq-hook` in test builds). A lint rule bans `Task.sleep` and
    `Date()` inside `HQEngine`. One real-duration test of each timeout runs only under a slow tag;
  - **Paths:** every path goes through one `HQPaths` type, which traps in test builds when `HQ_DATA_ROOT` or
    `HQ_WORK_ROOT` is unset. A suite-level check confirms the real `~/HQ` and
    `~/Library/Application Support/HQ` are unchanged after the tests;
  - **Orchestrator edges:** `HQOrchestrator` depends on narrow protocols (`WorkspaceProvider`, `DecisionGate`,
    `UsageMeter`, `Clock`), so the kill and recovery tests run in-process with fakes;
  - **Plan schema:** the Swift validator is authoritative. `plan.schema.json` is checked against it by a shared
    corpus of valid and invalid plans, which must give the same JSON-path errors; a disagreement fails the test;
  - **Kill tests:** the per-state recovery tests spawn `hq-engine-testhost`, wait for the state checkpoint it
    prints, SIGKILL it and relaunch it on the same temporary roots;
  - **Release isolation:** `DecisionInjector` lives in `HQTestSupport`. A dependency check fails the build if the
    release app target links it; this replaces the symbol check.
- Check: Swift Testing covers every module, and one end-to-end test runs a full goal on fake employees to a
  Report.

### M3: the Claude Code adapter and hooks
- **The spike comes first** (`Spikes/claude-headless/`, a throwaway). Its first step is the gstack network audit
  and the per-run overrides (design doc → "gstack's network calls"), so no real gstack run happens before them.
  It also records exactly what the CLI does when a PreToolUse hook times out under
  `-p --permission-mode dontAsk --restricted`. It must pass every [spike] item in
  `docs/designs/hq.md` → "Approval and safety contract" before the M3 adapter work starts. It saves stream-json,
  hook payload and `--help` fixtures to `Packages/HQEngine/Tests/Fixtures/claude-<version>/`.
- `ClaudeCodeAdapter` builds the argument list:
  - `-p --output-format stream-json --verbose --session-id <uuid> --restricted`;
  - `--tools`, `--allowedTools` and `--disallowedTools` per role;
  - `--permission-mode dontAsk`, `--strict-mcp-config`, `--append-system-prompt <role card + handbook>`;
  - hooks and sandbox delivered as per-run `--settings` JSON (gate 1 Q6). It loads under `--restricted` and writes
    nothing into the worktree. The brief's `settings.local.json` method is not built;
  - `--add-dir` per the outside-path table;
  - `--model` per role;
  - `--resume <uuid>` for continuations.
- It parses the stream line by line against per-version fixtures; a version without fixtures goes through the
  CLI canary below. Stopping uses SIGINT, then SIGTERM.
- The SessionStart handshake has a 10 s watchdog.
- **Hold and timeout bounds:** `/decide` holds for at most 30 s. `hq-hook` has a 2 s connect timeout and a 45 s
  read timeout, and denies when either expires. The hook timeout in the per-run settings is 60 s, above both.
  Anything longer than the hold goes through deny-and-end and the Blocked/resume path, never an open-ended hold.
  Test: the listener accepts but never answers, and `hq-hook` denies within 45 s.
- **Deny messages for agents:** each deny class has a fixed, tested template with its code, the reason and the
  allowed alternative, plus "do not retry this command". The classes are deny-outright, outside the workspace,
  network, no handshake, Pause, budget and Inbox denied. For example: `HQ-HOOK-004: writing outside your worktree
  is not allowed. Write under <worktree>, or ask for access through the Inbox. Do not retry this command.`
- **Crash or parse failure:** the card shows the session ID, the log path
  (`~/Library/Application Support/HQ/logs/<session>.log`) and the last 20 redacted lines. **Copy diagnostics**
  puts a redacted bundle (versions, `doctor` output, recent log lines) on the clipboard.
- **Finding the CLI:** a GUI app gets a minimal PATH, so HQ resolves `claude` from the login shell
  (`command -v claude`), then from the known install paths (`~/.local/bin`, `/opt/homebrew/bin`, npm global). A
  Settings override wins. `doctor` and the Staff window show the resolved path and version.
- **First-launch readiness sheet:** it runs the `doctor` checks and the CLI canary, and offers **Run demo goal**
  first, so the first thing the owner does costs no quota. The time from clone to a finished demo Report is
  measured once against the 5-minute target and recorded in `docs/tthw.md`. The owner's runbook starts here
  (canary failures, the recovery table, Emergency stop, limit sleep, the lid).
- **Banners** (listener down, canary failed, store failed) show their code and a "last checked" time.
- If the listener stops, HQ shows a banner and pauses new starts until it is back. It restarts the listener as
  "Listener restart" below says (same socket path and reloaded tokens first). Only sessions that lose the listener end
  through the blocked-session path with `Blocked(.hooks)`.
- A held `/decide` re-checks Pause, the kill switch and the budget just before it answers Allow. If any has
  changed, it answers deny instead. The quota reserve is not re-checked here, because it only stops new starts
  and lets running tasks finish their turn.
- Every decision event records the step and rule that decided it (for example `grant:persistent#12` or
  `bash-table:deny-outright`). The Report and the inspector show it.
- If notification permission is denied, approvals stay in the Inbox and menu bar, and Settings shows that
  notifications are off.
- The approval round trip, resume contract, question path and Pause follow the contract exactly. **M3 acceptance
  tests**, one each, on the fixtures:
  - **CLI version canary** (replaces a hard pin): on any `claude` version without fixtures, HQ runs a short
    self-test in a scratch folder before new starts: handshake arrives, a hook deny is honoured, the sandbox
    blocks a write outside the worktree, and `--restricted` still refuses `bypassPermissions`. If all pass, work
    continues in tolerant parsing mode (unknown events show as the grey "?", and a banner says the version is
    unrecorded). If any fails, new starts pause with a banner naming the failed check. Its fix line says: stay on
    the previous version (with the pin command), or wait; HQ runs the canary again on the next CLI update.
    `scripts/record-fixtures --confirm` re-records the fixtures for a new version. It's separate from `doctor`,
    prints its expected quota use first, writes only under `Tests/Fixtures/claude-<version>/`, and **refuses
    unless the canary passed** for that version;
  - **Fixture redaction:** every recorded fixture goes through the `Redactor` and a path normaliser (`$HOME`
    becomes `~`, and the username becomes `<user>`). The pre-commit hook fails on key-shaped strings under
    `Tests/Fixtures/`, and a test runs the `Redactor` over every fixture and expects no change;
  - a PreToolUse payload that can't be parsed is denied;
  - `/decide` denies until the SessionStart handshake arrives;
  - a single-use grant is used once, expires after 30 min, and the Report notes "granted but unused";
  - `/event` and `/decide` from an unknown session, or with a wrong token, are rejected;
  - Pause denies new tool calls while it is pending;
  - every [spike] item becomes a regression test.
- **"Always for this employee"** creates a persistent grant keyed by (employee, tool, normalised pattern), for
  example `Bash(npm run lint)`.
  - It works only through the hook, so it never goes on the static `--allowedTools` list.
  - It is listed, and can be revoked, in the Staff window.
  - It is never available for the hook's "deny outright" class, or for paths outside the outside-path table.
- **Per-run network grants**: an Inbox card type "Allow network: <domain> for this run" (for example the npm
  registry for an approved install). It adds the domain to that run's sandbox allowlist only, and never persists.
  Acceptance test: a run with a granted domain reaches it, and the next run doesn't.
- **Lean-on-the-CLI audit** (part of the spike): for each subsystem (worktrees, review/QA loop, hook transport,
  sub-tasks), record whether a first-party `claude` feature can replace HQ code, in the Decision Audit Trail.
  HQ keeps the orchestrator thin behind `AgentAdapter`, so a later swap touches one module.
- **Kill switch from M3:** the menu bar's **Emergency stop** pauses every task (the Pause contract) and revokes
  every grant, single-use and persistent, in one action. It is in the menu bar from M3, not only in M6. It's
  distinct from **Pause everyone**, which only pauses and keeps grants. The README's controls table defines both.
- **Notification answered while HQ isn't running:** the Allow/Deny action launches HQ and goes through the same
  approval entry point as the Inbox; a UI test covers it.
- **If the spike fails** on P7 (sandbox) or P8 (permission-prompt tool), M3 stops. The plan is re-written around
  the gate 1 Q8 answer (b): every toolchain command becomes an Inbox approval until a sandbox works. The owner
  sees the re-plan before M3 continues.
- **Listener and decision security (eng review):**
  - **Agents can't reach the listener:** the listener is a Unix domain socket in a 0700 folder outside every
    agent's readable paths, and the per-run sandbox gives agent Bash no Unix-socket access and no network. A
    deny-outright rule covers `curl --unix-socket`, `nc -U`, `socat`, `python` and similar aimed at the socket
    path. Nothing listens on TCP at all. Session tokens are never written to any file under a worktree. `/decide` accepts a call only when
    the caller's process (checked with `LOCAL_PEERPID` on the socket) is inside the session's stored
    process group. [spike] Hooks run outside the Bash sandbox and can still reach the listener;
  - **[spike]** PreToolUse hooks fire for tools already on `--allowedTools`. If they don't, those tools are
    removed from the static list so every call goes through the hook (budget counting and Pause depend on it);
  - **One decision owner:** a `DecisionEngine` actor in `HQApprovals` owns all decision state. It evaluates the
    `/decide` order as a pure function over a snapshot, then commits atomically. Single-use grants are consumed in
    one GRDB write transaction (`used_at IS NULL` compare-and-set). `HQListener` is transport only and never
    imports the orchestrator. The held-`/decide` race test runs through this actor;
  - **Grant matching:** commands are split with a POSIX shell lexer. A persistent grant matches only a simple
    command: no `&&`, `;`, `|`, `$(…)`, backticks, env prefixes, or redirections outside the worktree. Anything
    compound goes to the Inbox. Covered by a table-driven test corpus;
  - **Listener restart (gate 1, d5: the private Unix socket):** on launch HQ checks the folder is 0700 and owned
    by the owner's user (else it recreates it), removes a stale `hook.sock` only after confirming no live HQ
    process holds it, binds the same path with mode 0600 and reloads session tokens from the database, so
    running sessions keep working through a restart. If binding fails, those sessions end through
    `Blocked(.hooks)` without using their automatic retries, and the listener-down banner shows Retry. Tests: a
    restart with 3 live sessions keeps them working; a stale socket is replaced; a folder or socket with wrong
    permissions or owner is refused and recreated; a TCP connect to any port finds nothing;
  - **Notifications:** the Allow action is `.authenticationRequired`, so it can't be used from the lock screen,
    and "Always for this employee" is never a notification action;
  - **Redaction happens before writing:** the `Redactor` runs before anything reaches the events table, session
    logs, the diagnostics bundle or a scenario export. Its patterns include HQ's own launch and session tokens;
  - **Awaiting approval:** a deny class `awaiting-approval` says "End your turn; you will be resumed if the owner
    approves." The resume message then names the exact command that is now allowed;
  - **Tolerant parsing:** an unknown permission or result event is never treated as success;
  - **Finding the CLI:** the login-shell lookup runs `$SHELL -l -c` with a 3 s timeout, stdin from `/dev/null` and
    a sentinel around the output. The result is cached until the Settings path or the CLI version changes.
- Notifications: `UNUserNotificationCenter` with an Allow/Deny category, wired to the same approval action as
  the Inbox.
- Usage comes from the `result` events: tokens, turns, duration, and equivalent cost.
- Limit detection: one parser with fixtures, the reset time when it can be read, else a 15 min retry. Limits are
  account-wide, so every employee using the same brain and model sleeps, on one shared wake timer.
- Check: replay tests on the fixtures, plus a gated live test (`HQ_LIVE_CLAUDE=1`) that runs one tiny real task.

### M4: the CEO for real
- Role cards in `Staff/*.md`, with YAML front matter (`role`, `brain`, `model`, `permission_level`, `tools`,
  `skills`, `phases`) and a body (the job, what good looks like, how to hand work back). Each card includes the
  "work like a human developer" rules and the gstack phase checklist written out as a fallback.
- `Company/handbook.md` holds the default rules.
- gstack skill discovery maps phases to the installed skill names (from the gstack `VERSION`) and falls back to
  the written checklist. The Report lists the steps that used the fallback.
- CEO prompts: one for the plan, one for re-planning on failure, one for classifying questions, one for
  quick-question cards.
- Memory: notes appended to `Staff/<name>.notes.md` after each task, and per-workspace notes.
- Any change to the CEO prompts or the role cards offers the 5-goal smoke eval before it's committed. The owner
  can skip it, because it uses quota.
- **🛑 Gate 3** (answered yes on 27 December 2026, owner change 23) comes before the first run in one of the owner's existing project folders. The M4 eval and the
  live tests use only `~/HQ/work/` scratch goals. This is enforced, not a convention: `HQGit` refuses any
  workspace outside `~/HQ/` while an `evalMode` or live-test flag is set, with a unit test.
- **Trial run (taste d3, accepted at gate 1):** M4 ends with a deliberately plain SwiftUI list: an Inbox with Allow/Deny,
  a Report view and Merge. The owner runs 5 real scratch goals through it before M5. The bar: at least 4 of 5
  reach a Report the owner would merge, with no guardrail bypassed. If it misses, the CEO prompts and role cards
  get fixed before any office art.
- Role cards in M4 cover the roles the phase table uses (owner change 0): CEO, Product manager, Tech lead, UI/UX
  designer, Brand designer, Frontend and Backend developer, QA engineer, Security engineer, Market researcher,
  Technical writer, Content writer and Intern, so the trial run and evals use the new names. The other cards,
  minimum staff, hiring, projects and training come in M6.
- **Decision meetings** (owner changes b, item 6): see "Owner changes", part 8. Built in M4 on the fake adapter
  and used by the trial run; the office's meeting-room animation and the live meeting view come in M5/M6.
- **The model router** (owner change 7): see "Owner changes", part 7. Built before the trial is re-run.
- Eval set: `Evals/goals/*.json`, run by `scripts/eval --smoke|--full --confirm-quota`, which prints the expected
  quota first and writes results to `Evals/results/<date>/`. 20 goals across code, research, writing and mixed. A 5-goal smoke subset runs
  first; the full 20 run only when plan quality is the open question. A scorer covers plan
  validity, `done_when` passed, rounds needed and usage. It runs only on demand, because it uses subscription
  quota.

### M5: the office
**Started on 24 December 2026,** when the owner approved the round 4 layout (`docs/gate-warehouse/round-4/`). The owner does the trial
re-run in parallel and passes on findings; M5 no longer waits for it. **Built;** what is left to run needs an unlocked screen and
the owner's approval of UI automation (`docs/releases/m5-the-office.md`). Part 12 of "Owner changes" adds rooms and movement.
- Art (owner changes 8 and 9): models made by Python scripts in `Art/blender/`, run by Blender in the background, exported to
  USDZ; a Reality Composer Pro project in `Art/` holds materials, baked light and the scene. The mini gate's scripts are
  the starting point, not the final models: M5 lowers their polygon count, adds the shared skeleton and bakes the light.
- **The growing warehouse** (owner changes 4, 8 and 9, rendering): RealityKit in a `RealityView`, one entity tree per
  bay and level, instanced furniture, levels of detail for distant bays. The sliding-door entrance, the glass rooms on
  the mezzanine, the crane that rolls out to build a bay, dimmed bays and levels, the level switcher's cut-away, and
  the camera easing out to fit.
- **Two cameras** (V) and the **badge overlay** (B), both in the View menu, and **light that follows the clock**: baked
  lightmaps, one real-time sun, image-based light (owner change 9).
- **The dog:** a small state machine (wander, visit, nap) driven by the event log: it visits whoever has worked longest
  without a break and naps when nobody works.
- **The layout** (part 11): `Art/blender/warehouse/floorplan.py` is the approved floor plan as numbers, with its tests in
  `test_floorplan.py`. `HQBuilding` starts from it and keeps those tests, written again in Swift.
- Characters (part 10): one state machine for both looks, human and toolbot. A `GKStateMachine` per employee, with states Idle, Walk, Type, Read, Think, Talk, Celebrate,
  Stuck, Sleep, Arrive, Leave, Unknown and Away. **Only** `EngineEvent` → state mapping functions drive it, and those functions are
  unit tested.
- Pathfinding: a `GKGridGraph` per wing, rebuilt when a wing is added or removed, joined across floors by the
  stairs and lift nodes, between desks, the meeting room, the coffee machine, the training room, QA's corner and
  the door.
- Bubbles, "!", the red cloud (an error, or stuck for 5+ min), "zzz", a wave, and "?" for unknown. Text is
  redacted before it's shown.
- Day/night follows the clock. Pinch and scroll zoom. Reduce Motion is respected.
- The demo goal plays in the office, so the first-launch demo shows the characters working, waiting and
  celebrating.
- Office replay (CEO E1, second half): a recorded goal drives the office scene in a snapshot test, through the
  same `EngineEvent` → state mapping. The owner-facing read-only viewer is deferred to after M8 (TODOS.md).
- Check:
  - snapshot tests for each state;
  - an XCUITest that runs a fake goal and asserts the character state sequence;
  - snapshots are offscreen renders with a small tolerance;
  - Instruments (RealityKit and Metal System Trace): 60 fps with **60 employees in a fully
    grown warehouse with 3 levels** on a 16 GB Mac (replaces "60 fps with 10 employees"), and under 1% CPU at idle with the window open and the office still;
  - the building tests in "Owner changes" (layout property tests, growth, dark wings, removal, restart).
  - the office accessibility elements and the office rows of the "UI specification" state table.

### M6: every panel and day-to-day use
- **Employee inspector**, opened by clicking a character or pressing ⌘1–⌘9: the current task, the live log
  (redacted), files changed, a chat box (`send(_:)`, which resumes the session with the owner's message), and
  Pause / Stop.
- Task board (five columns, and **Approve plan** on plans that wait for approval; Paused tasks show in Working
  with a pause badge, and Failed tasks show in Blocked with a red badge), Inbox (Allow once / Always for this employee / Deny, and question cards), Reports
  (Open in Xcode / VS Code / Cursor, shown only when installed; Show in Finder; Merge; Discard to the Trash;
  rendered as Markdown with no HTML, scripts or remote images; links open only on click, and only `https` links
  and `file` links under `~/HQ` are allowed),
  Usage, Staff window (rename, edit card and brain, hire and release temporary copies by hand, CLI detection,
  gstack version; never below one per role), Settings (concurrency cap, night shift, sounds, editor, Training,
  Building), and the handbook editor. The concurrency-cap setting tops out at 3 until **🛑 gate 4**, and the
  training budget at 10%.
- **Now / Watch / History, the watch wall and the Activity feed** (owner changes b, item 5): see "Owner
  changes", part 7.
- **The company** (owner changes 0–3): 32 roles in 8 departments (Leadership counts as its own), minimum staff, hiring by workload, projects
  with priorities, training, and the building's panels and settings. See "Owner changes" below.
- Menu bar extra: the number working and the number of approvals waiting (as the icon badge and the title), the
  Inbox list with Allow/Deny, Pause everyone, Emergency stop, and Open HQ.
- **No override on purpose:** the CLI canary, the deny-outright class, `--restricted` mode, and the cap of 3
  before gate 4 have no Settings override. The README says so.
- **Who decides what** (owner change 13): the CEO handles routine approvals, the Inbox shows only the owner's decisions, and Settings →
  Approvals lists both. See "Owner changes", part 14, with its tests.
- Morning digest (CEO E2, see "Accepted CEO obligations"), with what the CEO decided, grouped: one notification after each unattended period, with or
  without the night shift.
- **Quota reserve (CEO E8):** see "Accepted CEO obligations". Its setting lives in Settings → Usage.
- Keep-awake: an IOKit power assertion held while any task is Working, released when the office is idle.
  Known limit: closing the lid without an external display still sleeps the Mac, and no power assertion stops
  that. This goes in the runbook, along with a recover-on-wake test (tasks resume, using the recovery table).
- Check: idle CPU stays under 1% with every window open, measured in Instruments.
- Shortcuts: ⌘N, ⌘I, ⌘1–⌘9 (the first nine desks of the current floor), ⌘↑ / ⌘↓ (floors), Space. VoiceOver labels everywhere. Remembered window frames.
- Check: XCUITest flows for goal → approve → merge on the fake adapter, and /design-review screenshots in light
  and dark mode.
- Check: the design checks in "UI specification" (token test, state snapshots, keyboard-only and accessibility
  XCUITests, /design-review at 8/10 or higher per window).

### M7: more brains
- `CodexAdapter` and `GeminiAdapter` behind the same protocol and fake-format tests, off by default (gate 4).

### M8: shipping it to the owner
- A Release build, signed with a local certificate or ad hoc (until gate 2), installed in `/Applications`.
- An optional `SMAppService` Login Item (gate 5).
- `scripts/install` (gate 1 Q3; Sparkle only after a Developer ID, which is a gate 2 item). An update never
  replaces the app while a task is Working; it offers Pause everyone first. The previous build is kept in
  `~/HQ/releases/` for rollback.
- README, ARCHITECTURE.md, STAFF.md, LICENSES.md, `docs/errors.md` and the owner's runbook are finished (all
  started earlier: M1 and M3).

### Owner changes: the company, hiring, training and the growing building

Sources: `docs/owner-changes-2026-12-19.md` (parts 0–6 below are its 0–4 plus gate 4 and done) and
`docs/owner-changes-2026-12-19-b.md` (parts 7 and 8). The work is in **M6**, except the building's rendering
(**M5**) and decision meetings (**M4**). Every guardrail stays. Each part ends with the tests that prove it; they
join the definition of done (below).

**Note:** the owner's table lists **8** department headings (Leadership, Product, Design, Engineering, Data,
Business, Marketing and sales, People and admin), although its heading says 7. The plan follows the table: 32
roles in 8 departments.

#### 0. A full company: 32 roles
- One role card per role in `Staff/roles/<role-slug>.md`, with new front-matter fields: `department`,
  `permissions` (a set of R, D, W, T, Web), `lead` (the department lead), `brain`, `model`, `accessory`. Leads
  and reviewers (CEO, Chief of staff, Tech lead, Security engineer, every department lead) default to the
  strongest model; the Intern and simple chores to the fastest. All default to Claude Code.
- Permission letters map onto the existing permission levels: **R** read-only tools; **D** Write/Edit only under
  `~/HQ/scratch/<goal>/docs/`; **W** write in the employee's own worktree; **T** run the workspace toolchain
  through the Bash allowlist; **Web** WebSearch/WebFetch, read only. "R + task board" (CEO, Chief of staff) and
  "R + comment, small fixes in W" (Tech lead) keep their current meaning.
- Default department leads, who review and score drills: CEO (Leadership; the Chief of staff scores the CEO),
  Product manager, UI/UX designer, Tech lead (Engineering), Data engineer (Data), Strategy / business
  development (Business), Marketing manager (Marketing and sales), HR / recruiter (People and admin). The owner
  can change `lead` on any card.
- **Rules for the business roles**, enforced in code as well as on the cards:
  - Legal assistant and Financial analyst outputs must start with "Draft. Check with a qualified lawyer /
    accountant before using it." QA fails the task otherwise.
  - The Financial analyst has no network tools and no `--add-dir` beyond files the owner attached.
  - The Data analyst and Data engineer work only on files and databases the owner attached, with no network
    tools; their sandbox denies all network.
  - Sales and Marketing have no form-filling or posting tools; QA flags any email address or phone number in
    their outputs that the owner didn't supply.
  - HR writes documents and templates only. Hiring by workload is engine logic about HQ's own employees.
- **Non-code goals use the same phases.** Build is the role's own work. Review is a second employee from the
  same department (the Tech lead for anything technical). Test is QA checking `done_when`, plus the Market
  researcher fact-checking every claim and number against its source. Ship is the Report. The phase table
  renames: Product lead → Product manager; Designer → UI/UX designer (Brand designer for logos and art). The
  Security engineer joins Test when the plan marks a goal `touches_sensitive` (secrets, sign-in or data).
- Tests: card validation for all 32 cards; a permission-letter → allowlist table test; the disclaimer check; the
  contact-detail flag; plan validation rejects a reviewer from another department for non-technical work.

#### 1. Minimum staff, always there
- Invariant in `HQCompany`, backed by a database check: every role has at least one **permanent** employee.
  Renaming, changing the brain or editing the card is allowed; removing the last permanent employee of a role
  isn't (the Staff window shows why).
- Idle employees run no sessions and use no usage. First launch seeds all 32; an existing store migrates the old
  roster onto the new roles by name.
- Tests: the invariant holds under every Staff action; a migration test from the M2 roster.

#### 2. Hiring by workload
- The workload check is deterministic engine code on a 3-minute tick of the shared `Clock`. It is shown as HR and
  the Chief of staff looking at the board, and it uses no model usage.
- **Hire** when a role has 2 or more ready tasks that have waited over 10 minutes **and** a working slot is free
  under the cap: HR hires "<Role> 2" (then 3). At most 3 per role and 60 people in the company.
- **Onboarding pack:** the role card, the handbook, the role's shared notes (`Staff/notes/<role-slug>.md`) and the
  project's notes, put into the copy's first prompt. The copy walks in through the entrance door to a free desk
  in its department (adding a wing if there is none).
- **Release** when the copy's tasks are done and its role's queue has been empty for 30 minutes: one short final
  turn writes its lessons into the role's shared notes, then it leaves through the door and its desk goes dark.
  The company returns to exactly one per role.
- **Projects:** every goal belongs to a project with a High / Normal / Low priority set by the owner (default
  Normal; the New goal sheet picks the project). The Chief of staff shares the working slots by weighted fair
  share (High 3, Normal 2, Low 1) among projects with ready tasks, and a project that has waited 30 minutes gets
  the next free slot, so none starves.
- **Hiring never raises the concurrency cap.** When work is queued because of the cap (ready tasks above the cap
  for 10 minutes), the Inbox gets one card, at most every 2 hours: "6 tasks waiting. Raising the cap from 3 to 5
  would finish about 2 hours sooner but uses your plan's usage faster." The time comes from the queued tasks'
  median durations and the usage from per-task history. Before gate 4 its actions are "Keep 3" and "Remind me
  later", and it says that raising the cap needs gate 4.
- **Staff window:** the headcount (32 minimum + temporary), hire and release history, a workload chart per
  department (Swift Charts: ready and working tasks over 24 h), and Hire / Release by hand within the same
  limits. Releasing a copy mid-task asks to pause it first.
- Tests (fake adapter, fake clock): three projects at once hire copies up to the cap and the per-role limit,
  then release back to exactly one per role; the cap never changes without the owner; a cap-limited queue makes
  the Inbox card once; the fair share holds for 3/2/1 weights and the 30-minute rule.

#### 3. Training
*(Owner change 13, part 14: the CEO answers changes to wording and skills. The Monday report shows them; only changes about permissions or
guardrails wait for the owner.)*
- **Rota:** each permanent employee trains every N days (Settings → Training → Every N days, default 15, range
  1–60), so with 32 people about 2–3 a night. The rota is ordered by last training date.
- A night's training runs only inside the night shift, while the Mac is awake, when no real work is ready, within
  a **training budget of at most 10% of the week's usage** (rolling 7 days, from `result` events), and it stops
  at the first usage-limit warning. If the budget can't cover the night's group, the rota **stretches** (the
  rest move to the next night in order) and no one is skipped; the Training report says so. A night lost to
  sleep slides the rota the same way. Raising the budget above 10% is gate 4.
- An employee whose tools get a new version (the Swift, Node or gstack version recorded per workspace, or a CLI
  version) moves to the front of the next night.
- **A session**, in `~/HQ/scratch/training/<date>/<employee>/`:
  1. tidy its notes and recent retros (merge duplicates, drop out-of-date lessons);
  2. read the official release notes and docs for its tools (an allowlist of official domains per tool in
     `Staff/drills/sources.yml`, links kept);
  3. run 3–5 drills from `Staff/drills/<role-slug>/` (each a task, a fixture and a rubric), scored 0–10 by its
     department lead;
  4. propose role-card changes.
- **Every Monday morning** a Training report in the Inbox: drill scores, what each employee learned, and every
  proposed role-card or handbook change as a before/after diff with its own Approve / Reject. **Nothing changes
  until the owner approves that item**; each approved change gets a new drill, drafted by the lead and listed in
  the next report.
- Temporary hires don't train; their lessons go into the role's shared notes for the permanent employee's next
  session.
- **Levels:** Junior / Mid / Senior badges from the mean of the last 5 drill scores (below 6, 6–8, 8 and up;
  "New" until 3 drills). The Staff window shows the score history. The CEO gives the hardest tasks (size L, or
  tagged hard) to the highest-scoring copy of a role.
- **gstack:** a weekly read-only check for a newer release. Upgrading needs the owner's Inbox approval; then HQ
  re-reads the skill map and re-runs the affected drills.
- The office gets a small **training room** (a whiteboard and two desks); trainees sit there.
- Tests (fake clock): 15 simulated nights train every permanent employee exactly once, and 5 nights do after
  the setting changes to 5, within the budget; a budget shortfall stretches the rota and is reported; a tool
  update moves the right employee to the next night; a slept night slides the rota; nothing in a role card or
  the handbook changes until its item is approved.

#### 4. The building grows with the headcount (rendering M5; panels and settings M6)
- `HQBuilding` is a pure layout engine. Input: departments with desk counts and the settings. Output: floors →
  wings → rooms → desks, with walkable tiles. The starting building is **one floor** with an area per department
  sized for its minimum staff plus one spare desk, a meeting room, the coffee machine, the training room and the
  entrance door.
- *(Owner change 9 changes how it grows: the hall gets longer, bay by bay; see part 9.)*
- When a department runs out of desks it gets a **new wing beside it** (a pod of 4 desks): a short scaffolding
  animation (a fade with Reduce Motion), then furniture, and the camera eases out until it all fits. **Area first.**
- Only when the lot reaches its **maximum width** (default 2× the starting width) does HQ add a **floor**, with
  stairs and a lift, a floor switcher (tabs, ⌘↑ / ⌘↓), a cut-away view of all floors, and per-floor counts of
  working employees and waiting approvals.
- When temporary hires leave, empty wings and floors **go dark** (lights off, chairs pushed in). A dark wing is
  reused first by the next hire. Wings and floors dark for **7 days** are removed, never below the starting size.
- Rules with property tests (random hire/release sequences): departments stay together; every desk has a walkable
  path to the meeting room, the coffee machine and the door (through the stairs or lift on other floors);
  nothing overlaps; removal never goes below the starting building.
- One entity tree per bay and level, assembled from 3D modules (owner change 8); a `GKGridGraph` per bay rebuilt on change, joined by stairs and lift
  nodes. The layout is saved in `HQStore` (a versioned `building_layout` row) and survives restarts.
- **Settings → Building:** grow by area or floors first (default area), maximum lot width, days before dark wings
  are removed.
- **Characters** look human or are toolbots, by a setting per employee (part 10); DESIGN.md has the list.
- **Performance:** 60 fps with 60 employees in a fully grown 3-floor building on a 16 GB Mac, and under 1% CPU at
  idle (Instruments). Only the visible floor is in the scene graph; other floors are summarised in the switcher.
- Tests: growth in area, then floors when the lot is full; wings and floors going dark; removal after 7
  simulated days, never below the start; the layout surviving a restart; snapshot tests of a dark wing, the
  scaffolding frames, the cut-away and the floor switcher.

#### 7. Seeing each employee's work: Now, Watch and History (M6; owner changes b, item 5)
- The employee inspector gets three tabs: **Now** (today's inspector: task, live log, files changed, chat, Pause /
  Stop), **Watch** and **History**. Double-clicking a character opens Watch.
- **Watch** is a live, read-only view of the work as it takes shape:
  - code: the file being edited with changes highlighted as they appear, a live diff of the task branch, and
    command output (tests, builds) in a terminal-style pane;
  - design: mockups, screens, images and 3D renders previewed as saved. HTML opens in a `WKWebView` of the local
    file with **JavaScript off, every non-file URL load blocked, and read access only to that employee's worktree
    or scratch folder**; other files use Quick Look with read access only;
  - documents and research: rendered as written (Markdown through the safe renderer, PDF with PDFKit), with the
    source links the employee opened listed beside it (as text; clicking one asks before opening it in the
    browser);
  - data: sortable tables and charts as drawn.
- **Watch never runs what it previews**, never interrupts or changes the work, costs no usage, and passes every
  line through the `Redactor`.
- A **watch wall** shows up to 4 employees in a grid and can be pinned to a second display (its own window,
  remembered frame).
- Plumbing: `FSEvents` on the watched employee's worktree or scratch folder plus its event stream, coalesced to
  at most 4 updates a second, and only while someone is watched. With nobody watched there are no streams and no
  timers.
- **History:** a per-employee timeline of every task (date, project, goal, what they did, time, usage, QA verdict,
  links to the diff, document and Report), searchable and filterable, including training sessions, drill scores
  and meetings. **Replay** steps through a finished task event by event, with the files as they were at each
  commit (read from the goal clone's git objects, which are kept as long as the history).
- A company-wide **Activity** feed joins the sidebar.
- History is kept 1 year by default (Settings → History). Pruning or deleting moves the records, as an export,
  to the Trash first.
- Tests: Watch updates within 1 s for a fake developer, writer and analyst; the watch wall shows 4 at once;
  History links open the right diff, document and Report; Replay steps commit by commit; the WKWebView loads no
  non-file URL and runs no script (a fixture page tries both); no extra CPU when nobody is watched (Instruments
  and a timer-count unit test).

#### 8. Decision meetings: employees discuss, the owner decides (M4; owner changes b, item 6)
*(Owner change 13, part 14: the CEO now decides what a meeting ends in, and passes it on when the options differ a lot, it touches an owner's
topic or it is unsure. "The final call" below holds for what reaches the owner.)*
- Replaces "no agent-to-agent free chat" with structured meetings. Employees still never edit each other's
  files, and quick-question cards stay for small questions.
- **When:** a goal reaches a real choice with more than one reasonable answer (framework, design direction,
  pricing, build or buy, two approaches to a bug). The employee raises it; the CEO calls a meeting with the 2–5
  relevant employees, who walk to the meeting room. Small reversible choices inside one task are not meetings:
  the employee decides and the Report lists them.
- **Format:** (1) the CEO's brief: question, constraints, known facts; (2) each attendee writes a position
  **independently**, without seeing the others (recommendation, pros, cons, risks, cost, effort); (3) up to 3
  discussion rounds replying to each other, challenging facts with sources and changing minds with reasons;
  (4) the CEO writes a **decision card**: options, who supports each and why, remaining disagreements, and the
  team's recommendation.
- **The final call is always the owner's.** The card goes to the Inbox with a notification; the owner picks an
  option, chooses something else, or sends it back with a question for another round. **There is never an
  automatic decision**, however long the owner takes, and no timeout applies to it (unlike approvals). Only work
  that depends on it waits (`Blocked(.decision)`, a new recovery row: stays Blocked; the card is still there);
  everything else continues. The call and its reason are saved in the handbook as a precedent.
- **Seeing it:** a live meeting view (agenda, positions as written, discussion as it happens, the speaker's
  character talking in the room), opened by clicking the meeting room or the notification; a chat box where the
  owner adds a fact or question mid-meeting, answered in the next round; every transcript, decision card and
  final call saved in a **Meetings** sidebar section, in each attendee's History, and linked from the goal's
  Report.
- **Limits:** a per-meeting usage budget (Settings → Meetings, small by default), at most 3 rounds, and no file
  edits. Meeting sessions run with the same hooks and sandbox as task sessions, under each attendee's role card
  (only Web roles fetch sources), with every file-writing tool denied. If the budget runs out, the CEO sends the
  owner what was said so far. Meeting and History usage counts toward the per-goal budget (when on), the quota
  reserve and the Usage panel.
- Positions are written in separate sessions started from the brief alone, and the transcript is shown to
  attendees only from round 1, so independence is structural, not a prompt request.
- Tests (fake adapter): a goal with a real choice triggers a meeting with the right attendees; positions are
  independent (no attendee's position prompt contains another's text); at most 3 rounds; a decision card in the
  Inbox; dependent work waits while other work continues; the owner's mid-meeting question is answered in the
  next round; the call is saved as a precedent; the transcript is in Meetings, History and the Report; a
  file-write attempt in a meeting is denied; budget exhaustion sends the partial transcript; and no code path
  resolves a decision card without the owner's input (a test waits 30 simulated days).

#### UI specification additions (binding, extends "UI specification" below)
- Main window: the floor switcher sits at the office pane's top-left (tabs "Floor 1 · 4 working · 1 waiting");
  ⌘↑ / ⌘↓ change floor; ⌘1–⌘9 address the first nine desks of the current floor. The accessibility elements
  cover the current floor's employees plus one element per other floor ("Floor 2: 3 working, 1 waiting").
- Staff window: grouped by department, permanent then temporary rows, each with level badge, brain and status;
  a Workload tab with the chart; a History tab. Empty Workload: "No work this week."
- Inbox: the Training report card (per-item Approve / Reject, collapsed diffs) and the cap card.
- Settings: Training (Every N days, budget shown read-only at 10%), Building, History (keep for, default 1
  year) and Meetings (per-meeting usage budget) tabs.
- Sidebar: Activity and Meetings join Office, Task board, Inbox, Reports and Usage. Inbox gets the decision card
  (options with supporters, disagreements, the recommendation; Pick / Something else / Ask another round).
- Inspector: Now / Watch / History tabs; ⌘⌥W opens the watch wall.

#### 5. Gate 4 additions
Gate 4 also covers raising the concurrency cap above 3 (hiring never does it) and raising the training budget
above 10%. Neither has a Settings override before gate 4.

#### 6. Definition of done additions (fake adapter unless stated)
1. **Hiring:** three projects at once make HR hire copies up to the cap, then release them back to exactly one
   per role; the cap is never raised without the owner; a cap-limited queue produces the Inbox card.
2. **Training:** 15 simulated nights train every permanent employee exactly once (5 nights after setting 5),
   within the budget; a tool update moves the right employee to the next night; no role card changes until
   approved in the Training report.
3. **Building:** growth in area, then floors; dark wings and floors; removal after 7 simulated days, never below
   the start; the layout surviving a restart; property tests for the layout rules.
4. **Non-code goals:** "Analyse this sales CSV and tell me what's working" goes to the Data analyst and ends with
   charts and a summary; "Plan the launch of my app" brings in the Marketing manager, Social media manager and
   Financial analyst.
5. **Performance:** 60 fps with 60 employees across 3 floors, in Instruments.
6. **Docs:** `STAFF.md` also covers drills; the owner's runbook also covers project priorities, hiring and
   releasing by hand, reading the Training report, watching work, and deciding meetings.
7. **Watch and History:** Watch updates within a second for a fake developer, writer and analyst; the watch wall
   shows 4 at once; History links work; Replay steps commit by commit; no extra CPU when nobody is watched.
8. **Decision meetings:** a goal with a real choice triggers a meeting with the right attendees, independent
   positions, at most 3 rounds, a decision card in the Inbox, dependent work waiting while other work continues,
   the owner's mid-meeting question answered next round, the call saved as a precedent, and the transcript in
   Meetings, History and the Report. Nothing is ever decided for the owner.

#### 7. The model router (owner change 7, 23 December 2026; built in M4 before the trial re-run)
Full text: `docs/owner-changes-2026-12-23-router.md`. Every run gets a model size and an effort level, not just a
role's fixed model. The card's `model:` is now only its default size.
- **Sizes** Small, Medium and Large come from the CLI's own model list, read at launch (`ModelProbe`: the start-up
  handshake, no prompt, no quota) and sorted by alias, then by the CLI's description. An alias HQ can't sort stays
  out until the owner uses it. No version names are in the code. Settings → Models shows and edits all of it.
- **Rules** (`WorkKind.rule`, `RoutingRules`): chores on Small with low effort; S planning, everyday code, tests,
  writing, research, data, positions, small reviews and training on Medium; M/L planning, architecture, large or
  risky reviews, security reviews, final reviews, re-plans, meeting summaries and decision cards on Large. Risk (a
  real project; security, legal, money or personal-data words) and size raise the effort. A very long prompt never
  goes to Small.
- **Step up** one size, in the same session, after two QA failures, a stuck run (two errors, or no change handed
  back) or an `hq-beyond` block. From Large, the CEO re-plans or the owner decides, as before.
- **Step down** after 5 first-time QA passes in a row for a role, project and kind of work; back up when fewer
  than 4 of the last 5 pass. Risky work never steps down.
- **Floors** (security reviews, final reviews, decision cards: Large) hold against pins, learning and a tight
  usage window. A pin below a floor is refused with HQ-ROUTE-001; where a pinned employee or project does mixed
  work, the floor wins for those runs and the task card says so.
- **Pins:** task, then employee, then project. They win over everything but floors, with a hint when less would do.
- **Usage limit:** past 80% of a usage window (or a CLI warning), everyday work goes one size down until the
  reset, and the Inbox says so once. When the quota reserve (E8) is built it uses the same switch.
- **Fewer tokens:** a task that's sent back continues its session; long check logs and earlier meeting rounds are
  shortened by rule, not by another model run.
- **Shown** on every task card (model, size, effort, reason), and as usage by size with an estimated saving
  against all-Large in the Usage panel and each Report.
- **Later milestones:** training sessions (M6) call the router with `WorkKind.training`; new kinds of run must name
  their work.

Definition of done: the tests in `RoutingRulesTests`, `RouterTests`, `WorkClassifierTests`, `ModelCatalogTests`,
`ModelProbeTests` and `ModelsPageTests`, and the eval comparison: 20 goals with the router against all-Large, the
router at most 5 points behind and using at least 40% less. **The comparison is prepared and not run; it needs the
owner's yes** (`scripts/eval --full --compare`, and the smoke version first).

#### 8. The 3D garage office (owner change 8, 23 December 2026; its look is replaced by part 9)
**Part 9 replaces this part's look, its mini gate and its design review rows on neon, glow and signs.** What stays:
RealityKit, Blender scripts exported to USDZ, live screens and badges from real data, growth by bays and then levels,
the performance and idle targets, and the tests below with "garage" read as "warehouse".

Full text: `docs/owner-changes-2026-12-23-3d-office.md`. The office is a converted garage in 3D, seen from a 3/4 view.
It **replaces the gate 1 art direction** (Q5: pixel art, A with C as the night look). The engine, the trial run and M6's
panels are unaffected, and every guardrail stays.
- **Look:** `DESIGN.md`, "The garage". Department bays with glowing strips and neon names, hexagon signs, the hub on a
  car turntable with live screens, the container meeting room, the mezzanine training room, the Library, the lounge, the
  coffee bar and the roller-door entrance.
- **Growth** is change 4 in garage form: a wing is a garage bay, a floor is a steel mezzanine level. `HQBuilding` keeps
  its rules; its pieces become 3D modules.
- **Tech:** RealityKit in SwiftUI instead of SpriteKit; GameplayKit's pathfinding and state machines stay. Blender,
  installed by `scripts/bootstrap`, makes the models from scripts. Aseprite, Pixelorama and Tiled are gone, with their
  cost at gate 2. CC0 packs are allowed if `LICENSES.md` lists them; a paid pack needs gate 2.
- **Mini gate:** three rendered directions in `docs/gate-3d/`. **All three were rejected by the owner** on 23 December
  2026; part 9 has the new gate.

Definition of done:
- A new company starts in the single garage. Hiring past a bay's workbenches adds a new garage bay beside it, then a
  mezzanine level once the lot is full, all built from the 3D modules with a valid layout; empty bays close their
  doors, go dark and are removed after 7 simulated days.
- Every character state (including talk, arrive and leave, with the roller door) has an offscreen-render snapshot, and
  the XCUITest's fake goal drives the right characters through the right states.
- The hub's screens and the desk monitors match the real state: the same numbers as the Task board, Activity and Usage
  panels, and each monitor's colour matches its employee's state. Clicking a screen, a hexagon sign or the Library opens
  the right place.
- The signs of life (cups, night-shift lamp, bell, stuck flicker) appear only from real events, and Reduce Motion turns
  the animated ones off.
- Instruments: 60 fps with 60 employees in a fully grown 3-level garage on a 16 GB Mac, and under 1% CPU at idle with
  the window open and nothing moving.

**Design review of change 8** (/plan-design-review steps, 23 December 2026, against `DESIGN.md` and the first renders).
One reviewer, the session that made the renders; no outside voice. Scores are before → after the rules below, which are
binding for M5:

| Pass | Score | Found | Rule |
|---|---|---|---|
| 1 Information | 6 → 9 | From the home view a person is only about 25pt tall, so a "!" was easy to miss | Status signs never go below 18pt on screen; a bay's hexagon also shows its waiting count; clicking a sign or person focuses the camera |
| 2 States | 4 → 9 | Nothing said what loading, a model failure, a quiet hub or a dark bay look like | The state table below |
| 3 Journey | 7 → 8 | Growth and hiring could steal the camera while the owner reads something | The camera moves by itself only from the home view; otherwise a "Show" button appears in the level switcher |
| 4 Looks made, not generated | 7 → 8 | Neon on dark navy is a common generated look | Daylight is the default by day, no bloom, glow only where listed, hand-drawn lettering and icons, a real garage's clutter |
| 5 Design system | 5 → 9 | No colour tokens for the garage; amber was used for fittings as well as "waiting" | `garage-*`, `dept-*` and `sign-*` tokens; amber and red glow only on status signs; dark plates behind every sign |
| 6 Sizes and accessibility | 5 → 8 | An orbiting camera had no keyboard or VoiceOver path; eight colours can't all be told apart by everyone | The access rules below; bays are named, not only coloured |
| 7 Open decisions | — | One | The direction (A, B or C): the owner's, at the mini gate |

| Garage state | What the owner sees |
|---|---|
| Loading | the floor and walls at once, then bays as their models load; people last. No splash, no spinner |
| A model won't load | a plain block in the department's colour with the name sign, and HQ keeps working; the banner names the file |
| 3D can't start | the same bays and people as a plain list in the pane, with status icons and words |
| Quiet | everyone idle, monitors dark, hub screens at zero with "No goals yet" or "Nothing running" |
| Usage unreadable | the hub's Usage screen says "Couldn't read usage", never an old number |
| Empty bay | door down, strip and neon off, shape still visible |
| Everyone paused | people sit back, strips dim to half, the hub says "Paused by you" |

Access: arrow keys orbit, ⌥ with arrows pans, ⌘+ / ⌘− zoom, ⌘0 goes home, Tab moves bay by bay and then person by
person, Return opens. VoiceOver reads bays as groups ("Engineering, 3 working, 1 waiting for you") with their people inside,
and the hub screens as buttons. Below 1000pt wide the hub screens show one number each. Increase Contrast gives every
person and sign a thin outline.

**Risk to settle first in M5:** the samples are Blender renders, made offline in seconds per picture. RealityKit has to
come close at 60 fps, with baked light standing in for Blender's. M5 therefore starts with one bay, the hub and 60 people
in RealityKit, measured in Instruments, before any other model is made. Samples A and B hold about 3 million
triangles and C 240,000; the target is under 600,000 on screen.

#### 9. The warehouse office (owner change 9, 23 December 2026; built in M5, after a second mini gate)
Full text: `docs/owner-changes-2026-12-23-warehouse.md`. The office is a real converted warehouse, not a toy garage. It
**replaces the look of part 8** and nothing else; every guardrail stays.
- **Look:** `DESIGN.md`, "The warehouse". One original building, the honeycomb hall: a sawtooth roof, riveted steel,
  polished concrete, six-sided department floors, an L-shaped gallery, a curved stair around a tree, a clock window. Daylight
  does the work; there is no neon. People have natural proportions.
- **Departments** are marked by their floor, its woven name, one accent and a standing board. The hexagon badges become an
  overlay in the app's own style (B hides them).
- **Places:** the hub on a wooden platform with screens on stands; glass meeting and training rooms on the gallery; the
  Library under it; the lounge; the coffee counter; the sliding-door entrance. And the company dog.
- **Cameras:** the overview (default) and the walk-in view, switched with V.
- **Growth** (this replaces "a new wing beside it" and "maximum width" in part 4): the hall gets **longer**, one bay at
  a time, up to a maximum length (default 2× the starting length); then a **mezzanine level** is added. Departments past
  the one that grew move along by a bay, so each stays together. Empty bays dim, and go after 7 days, never below the
  starting hall. `HQBuilding` keeps its other rules and property tests.
- **Rendering:** physically based materials, lightmaps and ambient occlusion baked in Blender, one real-time sun that
  follows the clock, image-based light, soft shadows, reflections on the concrete, a little air down the hall.
- **🛑 Mini gate before M5:** the owner approves or changes the one design in `docs/gate-warehouse/` (the photos are
  inspiration only, by the owner's clarification of 23 December). Raw and golden hour are lighter variants of it.
  **Approved on 23 December: the main design.** Part 10 changes who works in it.

Definition of done, with part 8's:
- The overview and the walk-in camera both render every department, and V switches between them with an eased move.
- B hides and shows the badge overlay; the scene itself has no glowing signs.
- The light follows the clock: a morning, a noon, a golden-hour and a night snapshot each differ as expected.
- The dog's visits and naps follow its rule from real events.
- Growing makes the hall longer (with the crane moving), then adds a mezzanine level, with a valid layout.

What part 8's design review rules become: sizes, camera manners, loading, errors, access and the plain-list fallback
stay. "Dark plates behind every sign" becomes opaque plates in the overlay; an "empty bay" dims its pendants and desk
lamps; "strips dim to half" becomes the pendants dimming to half; a missing model is a plain grey block with the name
on a sign board. The two cameras add one rule: V keeps the selected person in view.

**Risks to settle first in M5,** beyond part 8's: baked light must work with four times of day (bake sky, sun and lamps
apart and blend them), glass and floor reflections must fit the frame budget, and a hall that grows needs lightmaps per
module that join without seams. M5's first test therefore uses two joined bays, the hub and 60 people, at noon and at
night, from both cameras.

#### 10. Humans and toolbots, in a hall for both (owner change 10, 23 December 2026; look in M5, Staff settings in M6)
Full text: `docs/owner-changes-2026-12-23-toolbots.md`; its last section, the owner's correction, wins where the two differ.
The hall, light, growth, guardrails and performance targets of part 9 stay.
- **Appearance** is data: `human` or `toolbot`, plus hair, skin tone and clothes for the human look. It is stored per employee
  in `HQStore`, set in the Staff window, and defaults from a table of 32 roles (`DESIGN.md`). Temporary hires copy their role's.
  It is never in the role card's permissions, the prompt, the router or an event, so it can't change work.
- **32 toolbot designs and 32 human looks**, one of each per role, whatever the default. A new role needs both before it ships.
- **One state machine, two bodies:** the same `EngineEvent` → state functions drive both; only the animation differs (sit or
  dock, walk or roll). Where a state shows on a toolbot's face, the overlay's mark still shows it too.
- **Where they go when idle:** toolbots park in the charging bay; humans sit back at their desk, or use the lounge, Library or
  coffee bar. An employee asleep on a usage limit stays at its desk or dock; one waiting for the owner goes to the outbox (part 12).
- **Layout engine:** every desk cluster has 3 chairs and 3 docks; the charging bay has a dock for every toolbot and grows with
  them. `HQBuilding` gives each tile a floor kind (level, ramp, stair, lift), and pathfinding builds two graphs: humans may use
  all four, toolbots all but stairs. If a department has more of one look than places for it, the layout swaps a chair and
  a dock before it adds a bay.
- **Paths** are 2.2 m wide, ramps at most 1:12, floors flush.
- **The owner's figure** is off by default (Settings → Office). On, it follows the app's own state: HQ in front and the owner
  active in the last 2 minutes. Its place comes from what is open: approvals waiting, a joined meeting, or a watched department.
  Nothing about the owner is recorded for it.
- **Mini gate before M5:** `docs/gate-warehouse/round-3/`: overview, walk-in, a mixed desk, night, and all 32 roles in both looks.
  **The look was approved on 24 December 2026,** with recommendations 2 to 4 and the default mix. Part 11 changes the layout, and
  wins over this part on desks, breaks, paths, signs and status marks.

Definition of done, with part 9's:
- Every role card maps to exactly one toolbot design and one human look; the line-up has 32 distinct, labelled silhouettes.
- Switching an employee's appearance changes only its look: a test compares its tasks, permissions, prompt and history.
- Property tests on random hires and looks: every desk, dock, room and the charging bay is reachable on a level or ramped
  path (or the lift) for toolbots, and for humans on their own graph; no toolbot path has a stair tile.
- Idle toolbots park in the charging bay; working ones are docked at their desks; idle humans never take a dock.
- The owner's figure appears only when it is turned on and the owner is active, goes to the right place from real events, and
  leaves when they are away. By default it never appears.

#### 11. The hall's layout, and people and robots together (owner change 11, 24 December 2026; built in M5)
Full text: `docs/owner-changes-2026-12-24-layout.md`, additions 1 to 12 included; the sketch is kept locally.
The building, roof, light, materials, growth rules, targets and guardrails of parts 9 and 10 stay.
- **The grid** (columns from the door side, rows from the entrance): People and admin, Product, Engineering · build and DevOps,
  Engineering · quality and security; then Design, the hub, the lounge; then the spare bay, Data, Business, Marketing and sales.
  Product shares an edge with Engineering · build and with Design. The tree and the stair stand behind the lounge, against the far
  gallery, with the coffee bar beside them and the Library under the gallery at the back wall.
- **Upstairs:** the meeting room, huddle rooms and focus booths on the far gallery, the training room on the left one. The lift
  stands between the tree and the meeting room and stops at the meeting room's side.
- **The robot lane** replaces the hexagon paths: a loop round the hub, a second loop round Design past the charging dock and the spare
  bay, and branches to Marketing and sales, to both Engineering zones and the lift, and to People and admin and the unpacking spot.
  Robots path-find on the lane and leave it only for a desk, dock or room. Where a painted walkway meets it there is a crossing, and
  robots wait there while a person is on it or about to step on it.
- **Room to pass:** at least 1.8 m clear between any two floors, also with the spare bay full (a robot, a person and 20 cm around each).
- **Desks** follow the look: a chair for a person, a dock for a robot. Changing the look swaps it. A free desk has neither. This
  replaces part 10's "3 chairs and 3 docks" per cluster.
- **Breaks:** an employee with no task goes to the lounge, the coffee bar or the Library (person) or the charging dock (robot).
  "Idle" means only that: stuck or asleep on a usage limit stays at the desk, and waiting for the owner stands at the outbox (part 12).
- **Evening:** from the owner's evening to their morning (Settings → Office, default 19:00 and 08:00), idle people leave through the
  door and idle robots charge, on softly glowing pads. Anyone on a task stays, under a desk lamp. They come back in the morning. It
  is only a picture: nobody away is any slower to get work, and an employee who gets a task comes in.
- **Arrivals:** a temporary hire who is a person walks in through the door; a robot comes in a crate, is unpacked at the unpacking
  spot and switches on. HR greets both, if HR has no task.
- **Status:** a robot's state is on its face screen (focused, happy, sleepy, X, "!"); a person keeps the floating icon. The zone's
  badge counts both, so a waiting robot also shows from far away.
- **Meetings:** people sit at the table, robots dock beside it.
- **Growth:** new desks go into the spare bay first, lowered by the crane. When it is full, the hall gets longer at that same
  entrance end, with a new spare bay, then a level is added. The door, dock and lane keep their places; the lane gets a branch.
- **One name per zone:** on its badge only, in every view (the owner's words with the yes to round 6, part 16). The painted names, the low
  signs and the hanging signs are gone. Everyone is drawn 15% larger in the overview only.
- **Reduce Motion:** figures fade between places; the crane, the crate and the lift cut to their end state.
- **Smooth overview:** 60 fps on the owner's Mac, with simpler distant figures and desks and shared materials.
- **One employee card** for a person and a robot; the look is a setting on it.
- **Mini gate before M5:** `docs/gate-warehouse/round-4/`: the overview by day and by night, and the door close-up. **Approved on
  24 December 2026 as rendered.** Part 12 wins over this part on who waits where, badges and the robots' "!".

Definition of done, with part 10's (its "docked at their desks", "park in the charging bay" and "reachable" tests stay):
- Every zone, the lift, the charging dock and the unpacking spot are on the robot lane; the lane is one connected piece and never
  crosses the lounge rug or any other floor. *(sample: tested)*
- Product shares an edge with Engineering's side and with Design; People and admin is next to the door. *(sample: tested)*
- Idle people go to a human break place, idle robots to the charging dock, and working employees are at their desks (or in the
  meeting they are part of). *(sample: tested)*
- A robot hire arrives in a crate at the unpacking spot; a human hire walks in through the door. *(sample: tested)*
- Changing an employee's look swaps its desk between a chair and a dock. *(sample: the rule is tested; the swap itself is M5's)*
- Each zone shows exactly one name in the overview. *(sample: checked by the scene script at every render)*
- Every place where a walkway meets the lane has a painted crossing, and a robot waits there for a person. *(sample: the first half)*
- At least 1.8 m clear between floors for random hires, up to and past a full spare bay. *(sample: the starting hall)*
- The lift's nearest room upstairs is the meeting room. *(sample: tested)*
- With a fake clock, in the evening idle people leave by the door and idle robots charge, anyone on a task stays, and all are back
  in the morning. *(sample: the places are tested, the walking is M5's)*
- With Reduce Motion on, no figure is drawn between two places except while fading.
- Instruments: the overview holds 60 fps with 60 employees on the owner's Mac.
- Clicking a person and clicking a robot open the same card, and changing the look there changes nothing else.

"Sample" is `python3 Art/blender/warehouse/test_floorplan.py`, which checks the floor plan the pictures are drawn from. M5 writes all
of these in Swift against the live layout, pathfinding and state machines, with random hires and looks where that fits.

#### 12. Rooms and movement that show real work (owner's answer to round 4, 24 December 2026; built in M5)
Full text: the last three sections of `docs/owner-changes-2026-12-24-layout.md`. The round 4 layout is **approved as rendered**.
Where this part and parts 10 or 11 differ, this one wins.

**Rooms**
- **R1, the outbox:** a shelf by the door, with one parcel for each thing waiting for the owner: a held call, a question or
  decision card, a plan to approve, a Report to merge. The parcels, the Inbox count and the menu bar read one list
  (`OwnerItem`), so they can't disagree. Clicking a parcel opens its card. The shelf draws 12; the last then reads "+n".
- **R2, the Shipped wall:** brick, under the clock. A goal gets one framed card (name, date) when its work is merged; a discarded goal
  or the demo gets none. Clicking it opens the Report. The wall shows the newest 24.
- **R3, the server room:** glass, under the gallery behind Engineering. One rack light per live Claude Code run: green running,
  amber waiting for the owner, red on an error. The demo is recorded, so it lights nothing.
- **R4, the next hire:** floor tape and a small "Next hire" stand in the spare bay. When HR opens a role the outline lights up, then the
  crane lowers the desk.
- **R5, the owner's balcony:** a sofa and a reading lamp at the door end of the left gallery. The window opens on the view from there,
  then eases once to the approved overview (with Reduce Motion it opens on the overview).
- **R6, one badge per zone:** one plate with one combined count, and an amber part for how many need the owner. Nothing stacks.
- **R7, light:** the sun rises in the east windows and sets in the west ones, by the owner's local clock. No weather.

**Movement**
- **A1, hand-overs:** when a task that depends on another starts, the first task's employee carries it over: a folder in a person's hands,
  a tray on a robot, which keeps to the lane.
- **A2, live actions:** from the run's stream events, never random. A tool that reads: looks at the screen. Any other tool, or
  writing: types. Thinking: hand on chin, or a slow blink. A run that is quiet does nothing new, and work that is paused shows nobody
  working (trial finding 22).
- **A3, waiting for the owner:** the employee walks to the outbox and waits there with the item. A robot bobs gently with "!" on its
  face. When the owner answers, it goes back to its desk. This replaces "stays at its desk" in parts 10 and 11 (decisions 241 and
  251); stuck and asleep still stay at the desk.
- **The "!" on robots:** the face, plus a floating "!" only while B hides the badges.
- **A4, errors:** the X face or red-cloud icon and one small puff, then the QA engineer comes over if QA has no task. No flashing.
- **A5, meetings:** people take the stair, robots the lift; the decision card is on the room's screen.
- **A6, shipping:** the clock chimes once, the crane hangs the card, and one person and one robot who worked on the goal high-five (two
  of a kind, or one alone, just celebrate). Settings → Office turns the sound and the celebration off separately. The chime is the
  sound of HQ's own "Shipped" notification, so macOS keeps it quiet during a Focus.
- **A7, idle moments:** only with no task: people stretch or sip coffee; robots tidy a desk or polish their tool.
- **A8, camera:** it glides to a clicked employee. "Follow" keeps it on one task through every hand-over. Esc returns to the overview.
- **A9, training:** the trainee walks into the training room and leaves with a new skill badge on the employee card.
- Everything fades instead of moving under Reduce Motion, and keeps to 60 fps.

**Split with M6:** M5 builds the rooms, the movement and the `EngineEvent` → state functions, tested with made-up events. Hiring (R4)
and training (A9) send those events in M6, when they exist. The office never plays them before that.

Definition of done, with part 11's:
- Parcels = waiting items = the Inbox count, for random mixes of the four kinds, before and after each answer. *(sample: the shelf's place)*
- Rack lights = live runs, each with its run's colour; none when nothing runs, and none for the demo.
- A merged goal adds exactly one card, also after a restart; a discarded goal adds none; the card opens its Report.
- No idle moment is ever played by an employee with a task (random event sequences).
- Every action at a desk follows from the run's last event; with work paused nobody works.
- A waiting employee goes to the outbox, holding its item, and back to its desk once answered. A robot gets there on the lane.
  *(sample: the lane reaches it)*
- A robot has a floating "!" exactly when it waits and the badges are hidden.
- One badge per zone; its count is everyone busy there, and its amber part is those who wait.
- A hand-over goes from the finished task's desk to the next one's, once per dependency; a robot's path stays on the lane.
- An error brings QA only when QA is free. No light or mark changes faster than 3 times a second.
- In a meeting people arrive by stair and robots by lift, and the room's screen shows the open decision card.
- Turning off sound or celebration removes exactly that one.
- Follow moves to the next employee when the task does; Esc always ends in the overview.
- A trainee enters the training room and leaves with one badge more.
- The sun is east of the hall before noon and west after it, for any time zone.
- With Reduce Motion, all of these end in the same places, with no travel drawn.

#### 13. More room, less crowding (owner change 12, 24 December 2026; built in M5)
Full text: `docs/owner-changes-2026-12-24-space.md`. The layout, zone order, honeycomb look and guardrails of parts 9 to 12 stay. Where
sizes differ, this part wins (part 11's 1.8 m between floors is now 2.4 m).
- **The hall** is 39.7 × 54.4 m in eight bays: about 1.75 times round 4's floor. Half as large again wasn't enough for 3 m gaps
  round floors with eight places.
- **Ways:** main walkways 3 m, 1.6 m for the last steps to a floor; 3 m between floors; the lane is 1.2 m wide, in the middle of the gaps.
- **Desks:** each floor has two pods of at most four places, at least 1.2 m clear behind each chair and dock. The spare bay takes 8.
- **Quiet and loud:** the focus booths moved to the left gallery; the lounge, coffee bar, kitchen and sales booths keep away from Engineering
  and the Library.
- **Comfort:** three sofas, armchairs and poufs in the lounge; a kitchen by the door side and the coffee bar at the far end; two phone
  booths; four standing desks; a plant on every taken desk; 20 charging pads for the 17 robots; a maintenance corner; a wider stair and lift; ten
  places in the meeting room.
- **The outbox** stands along the wall beside the door, so nothing hides its parcels.
- **Badges and marks** are laid out together: each steps clear of desks, of everyone at their place and of one another.
- **A building saved with the older plan** moves into the new one with everyone's looks and the owner's growth rules.

Definition of done, in Swift against the live layout and in `test_floorplan.py` for the plan:
- At least 1.5 times round 4's floor area, and at least 10 m² per employee for the default 32, without the spare bay.
- Main walkways at least 3 m wide and free of furniture; at least 2.4 m between floors; at least 1.2 m clear behind every chair and
  dock, also with 60 random hires; at most 4 places per pod; the spare bay fits at least 6.
- The lane is 1.2 m wide and at least 0.6 m from every desk, also when the hall has grown.
- No badge or mark covers a figure at its place or another sign: overview by day and by night and the walk-in view, badges on and
  off, two window sizes, everyone working, resting or partly waiting, 32 and 62 staff.
- 60 fps with 60 employees.

#### 14. The CEO handles most approvals (owner change 13, 24 December 2026; built in M6)
Full text: `docs/owner-changes-2026-12-24-ceo-approvals.md`. Where this part and older ones differ, this one wins. It replaces "the final
call is always the owner's" for decision meetings (part 8), "nothing changes until the owner approves" for training's wording and skills
(part 3), and "more than 8 tasks wait for Approve plan" (M2). The guardrails in `CLAUDE.md` don't change.

**Who decides.** One table in code, `DecisionTopic`, with three groups:
- **Always the owner,** with no setting: money; anything leaving the office; merging into the main branch; what can't be undone; secrets and
  permissions; leaving the workspace (a real project folder included, so gate 3 stays); unclear licences; HQ's own rules.
- **The owner by default,** each one movable to the CEO in Settings → Approvals: a goal over the usage threshold or into the quota
  reserve; web reading; hiring or letting go a permanent employee; a plan change that drops something or changes what "done" means;
  training changes about permissions or guardrails; whatever the CEO is unsure about.
- **The CEO:** plans and re-plans, retries, model sizes, employees' questions, what a decision meeting ends in, temporary copies,
  training's wording and skills.

**Kept by HQ, not by a prompt:**
- A held tool call has one way to an answer, the owner's. No CEO run can reach an approval or a grant.
- HQ reads every question, option and CEO answer for the owner's topics. One that touches them goes to the owner whatever the CEO replied;
  its reply becomes the card's recommendation. The database refuses a CEO decision on such a topic.
- The CEO has to name the rule that lets it decide: the goal, the plan, the handbook, or an earlier answer of the owner's. No rule, no
  decision.

**How it decides:** on Medium. When it is unsure, it looks once more on Large before the owner hears. Plan-wide changes run on Large. An
escalated card has the CEO's recommendation as its first button.

**What is kept:** a `ceo_decisions` row with the question, the options, the choice, why, the topic and the rule, and the state from before.
- **Overturn** works until the decision's effect starts: the task's next run, a hired copy's first task. It puts the state back and
  hands the question to the owner. Starting and overturning are one database write each, so they can't cross.
- **Next time ask me** writes a note for the CEO and a rule in Settings → Approvals, which the owner can take away again.

**Seen:** the Inbox has two lists, "Waiting for you" and "Decided by the CEO". The morning digest groups yesterday's decisions. In the
office the employee goes to the CEO's desk while the CEO thinks, and back; only the owner's items go to the outbox.

Definition of done:
- No "always the owner" item can be approved by the CEO, whatever its output says: held calls, questions, plans, training.
- With default settings a routine question, a retry or re-plan, a step-up and a temporary hire make no owner card and one record each.
- Web access asks the owner by default. Handed to the CEO, the CEO decides, and only reading is allowed.
- An escalated card has the CEO's recommendation as its first button.
- Overturning before the effect starts restores the task, the plan and the staff as they were; after that it is refused.
- Finding 25's writer, with its research missing, ends in a re-plan and no card.
- A missing input or permission is never answered with a retry.

#### 15. Go anywhere in the office (owner change 14, 24 December 2026; an M5 follow-up built in M6)
Full text: `docs/owner-changes-2026-12-24-free-roam.md`. It adds to M5's two cameras and replaces three details of them: Tab goes place by
place instead of employee by employee, double-click goes to the place instead of home, and Reduce Motion fades instead of cutting.

- **Three ways to move,** in the office bar's Move control and the View menu: Overview, Fly (F) and Walk (V).
- **One plan for the floor, one reading of the models for the air.** `HQBuilding` holds the doors, a `Walker` (a body 0.24 m wide that slides
  along walls, climbs the stair and rides the lift) and every place by name (`Destination`). `HQScene` reads every triangle that is drawn
  into cubes of 20 cm (`Air`), so Fly and every glide keep clear of what is really there, whatever the models look like. It takes about
  half a second after the models load, off the main thread.
- **Figures** are given half a metre. Whoever would walk into the owner waits; after a second the owner is stepped aside.
- **Glides** follow open space. Where there is no way (another level), and always with Reduce Motion, the picture fades out and in.
- **Go to** (⌘K), the map (M), saved views (⌘D, kept in the preferences on this Mac), Tab and Return, the controls on one card (?).
- **Rooms** have real door openings, and glass doors that slide for whoever is near.

Definition of done (tests: `WalkerTests`, `FreeRoamTests`, `LensTests`, `OfficeMovesTests`):
- Go to reaches every named place in Walk and in Fly, a grown level included.
- Random ways on foot and in the air never end in a wall, desk, railing, floor, roof or figure.
- The stair and the lift take the owner between every floor.
- The map's mark is the camera's place, and a click on it is the place it shows.
- A saved view comes back the same.
- With Reduce Motion every way is a fade.
- Tab and Return reach every place; arrows and W A S D move; ⌘0 goes home (the key presses themselves are in the window and UI tests).
- A picture takes less than 16.7 ms while walking through the busiest zone with everyone moving.

**Corrected by trial finding 26 and owner change 16** (24 December 2026; `docs/owner-changes-2026-12-24-movement.md`; decisions 342 to 351):
- The model holds the canvas that is in the window, and the office takes the keys whenever nobody has them.
- Walking 2.5 m/s, flying 8 m/s (5 and 20 with Shift), a speed slider; Comfort still slows all of it.
- Ways through the air are looked for off the main thread; after 150 ms the picture fades instead.
- Walking into the stair anywhere leads over it (`Climb`). Near doors and in rooms, Fly needs only 12 cm.
- Dragging right looks right, "Invert look", mouse-look with a click, ⌥⌘M for what the keys do.
- Tests: `MovementTests`, `OfficeKeysTests` (one per panel, and an office at rest), and `testTheKeysMoveTheOwner` in the UI tests.

#### 16. The office's perks and levels (owner change 15, 24 December 2026; the owner said yes to round 6 the same day)

**The owner's answer (24 December):** yes to round 6 and the four choices. Also: rugs or wood platforms instead of the hexagon outlines,
and one name per zone, on the badge only (decisions 338 to 341).
Full text: `docs/owner-changes-2026-12-24-office-perks.md`; its correction of 12:59 (the cars are just parked) replaces the garage's
showroom, turntable, lift, cards and morning drive. Pictures at level 1 and 5: `docs/gate-warehouse/round-6/`. The rugs and the
badge names came first, then the wing.

- **Layout (A)** is changes 11 and 12, already built. What still differs is fixed in this change: idle people also go to the gym and the play zone.
- **One east wing,** 14 m wide, under the same sawtooth roof and behind a glass wall: the garage at the entrance end, the play zone, then the
  gym by the far wall, with a mezzanine on its outer side. The work floor keeps every number of change 12, and the hall still grows at the
  entrance end. Numbers: `Art/blender/warehouse/wingplan.py`; in the app they go into `HQBuilding` beside `FloorPlan`.
- **Garage:** four painted bays, four original parked cars at every level, a car-sized roller door. The cars are static models. No lane, employee
  path or destination of an employee goes in; the owner's camera can.
- **Breaks (C)** come from real state only: idle, paused, or just done with a long task. `Whereabouts` picks the place from the employee's
  state and hours since the last break, on this Mac, without a Claude run. A task that starts ends the break at once. Robots charge.
- **Levels (E): replaced by owner change 18, part 17 below. There are none any more.** They were counted from HQ's own records: goals finished, QA first-time pass rate, training scores, days run. A level is kept once
  reached. Each sends one Inbox card "Office upgrade ready" (accept, choose, skip), which only the owner can answer, never the CEO. What is
  accepted arrives by crane or through the roller door. The Office page shows the numbers, how they are counted, and a switch for each upgrade.

| Level | It brings |
|---|---|
| 1 Startup | standard desks; two treadmills, a rower, weights and yoga; three arcade cabinets; the four cars |
| 2 Growing | the rest of the machines, a boxing bag, five more cabinets, pool, foosball, a pantry, a phone-booth row |
| 3 Scale-up | sit-stand desks, curved ultrawides, robot barista, table tennis, putting green, climbing wall, nap pods, roof terrace |
| 4 HQ | LED wall, frosting meeting glass, coffee drone, half court, aquarium, karaoke, podcast booth |
| 5 Campus | VR pods, the slide, a second floor of desks over the spare bay |

- **Sound** is off by default; when on, quiet, only near the owner in Walk or Fly, and silent during Focus.
- **Night:** the garage dims, the aquarium glows, the gym and play zone are dark unless someone is on a break.

Definition of done:
- Zones, names and labels are as in A; a desk swaps between chair and dock with its role's default.
- Four parked cars are always present and never move; no employee's path, lane or place is in the garage.
- Idle people use the lounge, gym or play zone; idle robots charge and never use the gym.
- No perk plays while work waits for that employee, and a break never starts a Claude run.
- (The two level tests are replaced by part 17.)
- Every perk's place is in Go to and can be reached in Walk and in Fly; the slide is ridden, or fades with Reduce Motion.
- With 60 employees and every perk on: 60 pictures a second on a 16 GB Mac, and under 1% CPU at rest.
- The numbers hold (`Art/blender/warehouse/test_wingplan.py`): nothing overlaps, doors are free, loud and quiet are 20 m apart.

#### 17. No office levels, everything now (owner change 18, 25 December 2026)

Full text: `docs/owner-changes-2026-12-25-no-levels.md`. It replaces part E of owner change 15 (part 16 above).

- `Building` stores what is switched **off**, so an office that knows nothing about items has all of them. The second floor of desks is there too.
- The Office items page (it was Upgrades) lists every item under Furniture, Tech, Gym, Play zone and Rooms, with a switch each.
- Data step 17 removes the setting `office.level` and the two counters that finished goals kept for levels. Pending cards go with them.
- What a new item brings is solid only once it has been let down; the milky film of the meeting glass is never solid.

Definition of done:
- A new office and one from level 1 both open with every item; nothing makes an "Office upgrade ready" card; no level is shown in the app.
- A switch takes an item out of the scene and Go to, and brings it back.
- 60 employees and everything on: 60 pictures a second, under 1% CPU at rest.

#### 18. Choosing the brain (owner change 19, 25 December 2026)

Full text: `docs/owner-changes-2026-12-25-choose-brain.md`. Pressing Turn on is the owner's yes of 🛑 gate 4 for that one tool.

- `BrainSettings` (HQModel) holds what is on and each role's brain; `BrainDesk` (HQOrchestrator) decides the brain of each run from it, the
  goal's choice, what is Ready and whose plan is used up. Data step 18 keeps the brain with goals, tasks and sessions.
- `BrainTool`, `BrainInstall` and `BrainTest` (HQCanary) are the official tools' own version, sign-in, sign-out and install commands and the
  self-test. Only a subscription sign-in counts: an API key found in a tool is refused, because it costs money.
- The CEO, the reviewers, roles that read the web, meetings and training stay on Claude Code.
- A task doesn't resume another brain's session; it starts a new one with the notes of the last.
- A used-up plan makes a card under "a bigger or smaller model": go on with Claude Code, or wait for the reset. The CEO may answer it.

Definition of done:
- Nothing is installed, run or signed in before the owner's button; every step is tested with stand-in tools.
- A brain that isn't Ready, or whose new version hasn't passed the self-test, can't be chosen and gets no work.
- The usage page shows each brain's runs separately.

#### 19. A main brain, an order, and HQ for friends (owner change 20, 25 December 2026)

Full text: `docs/owner-changes-2026-12-25-sharing-and-brains.md`.

- `BrainSettings.order` is the whole choice: the main brain first, then who takes over. Each service is in it once, and nothing can add a
  second account. What change 19 stored gets the order Claude Code, then what was on.
- `BrainDesk` picks the first brain in the order that can work now. A used-up plan is skipped until its reset, so new work goes back to the
  main brain by itself. A task under way moves on by a card the CEO may answer; planning and meetings move on without one.
- With Codex or Gemini as the main brain, `StaffLibrary.fitted` gives the CEO and the reviewers cards that only read. `BrainFence` checks the
  tools again at every run, and Codex starts without its command tool; `ReadingPack` puts the changes and documents in its prompt instead.
- `LocalRunner`, `LocalTools` and `LocalAdapter` (HQAdapters) run a local model. It has five file tools, which HQ carries out itself after the
  folder fence and the usual approval gate. A runner that other computers can reach, and a model that runs on a server, are refused.
- "Your brains" comes first in the first-launch sheet until it is answered; Settings → Models → Brains has the same list.
- Without Claude Code nobody reads the web and nobody trains at night, and its readiness lines are gone.
- Sharing: `scripts/share-check`, `scripts/share-copy` and `scripts/share-update`, tried by `scripts/tests/share-test`. What a copy leaves out is in
  `scripts/share-leave-out`. The owner pushes; HQ and Claude Code never do.

Definition of done:
- First launch asks for the main brain and the order, and Settings changes both.
- At the main brain's limit its tasks go to the next Ready one, and new ones come back after the reset.
- With Codex or Gemini as the main brain, the CEO and the reviewers have no tool that writes or runs a command.

### Owner change 21: pop-ups that look like macOS (27 December 2026)

`docs/owner-changes-2026-12-27-native-popups.md`; the four samples in `docs/gate-native` were approved on 27 December with teal as the
accent. Everything that opens over or inside a window is made of system parts: `SetupPage`, `AskSheet`, `NeedsYouCard` and
`InlineMessage` in `App/HQ/Native.swift`, the system inspector column, confirmation dialogs, notifications, and glass over the office.
Colours and text styles are the system's (`Theme`). `scripts/native-check` keeps hand-drawn boxes out. Tests: every sheet photographed
light and dark, glass with Reduce Transparency, Esc and Return on every sheet, the teal's contrast, pictures a second with glass.

### Owner change 22: a clean UI and a more spacious, calmer office (27 December 2026)

`docs/owner-changes-2026-12-27-clean-ui.md`. The owner approved `docs/gate-clean-ui` on 27 December 2026 with three fixes (decisions 478 to 480).

- **Pages:** one prominent button a page, the rest in a menu or disclosure; `EmptyPage` for every empty one; the office bar in two groups; the demo
  goal in the Help menu and on the readiness sheet.
- **Hall:** 48.1 by 61.2 m (1.36 times the floor), 17 m high. `floorplan.py` and `FloorPlan.swift` hold the same numbers and tests on both sides keep
  main aisles at 4 m, side aisles at 2.5 m and 3 m between zones, also after growing.
- **Lanes:** `LaneMarks.swift` works out the two lines and their dashes, `Lanes.swift` paints and lights them.
- **Names:** `Stage.Labels` says which are shown; `Stage.overlay` places them so that none overlap.
- **Speed** (Apple M4, 16 GB, 60 employees, a window of 1,440 by 900 points): 58.6 pictures a second while flying and changing views, and 0.35% of one
  core at rest. The heaviest view, the whole hall at night at 2,560 pixels wide, takes 15.7 ms a picture (18.0 ms for the slowest 5%).
- **Design review of the plan, by hand:** what shows first 9, states 9, the owner's way through it 9, looking generated 8, matches DESIGN.md 9,
  accessibility 8, open decisions 9. **Of the screenshots, by hand** (`/design-review` is for the web): hierarchy 9, type 9, spacing 8, colour 9, states 9,
  wording 9, office by day 9, office at night 8, light and dark 9. The review led to three fixes: the ground outside at night was a muddy
  olive, the Brains note was four lines long, and the empty Usage line wrapped.

### Owner change 23: work on the owner's existing projects (27 December 2026)

The owner's answer to gate 3 (`docs/owner-changes-2026-12-27-existing-projects.md`, with its review notes): yes, in folders they add, under rules.

- [x] Projects page, the folder picker and drop, bookmarks, Read only or Work on a branch, remove
- [x] Private files, build folders and files over 50 MB left out in code; an Inbox ask for one file and one task
- [x] The brief for code and for documents, its budget, and its refresh after a merge or outside commits
- [x] Goals in a project: what the CEO understood, one question, failing tests first
- [x] Merge as a branch or into the current one, backups, Trash, newer commits, conflicts; Discard
- [x] Tests for every line of part D
- [ ] The owner's yes to the Projects page, the access picker and a brief, then the merge into main

### Eng review of the gate 1 changes (2026-12-19, after the M1 spike; auto-decided, binding)

/plan-eng-review ran on "Gate 1 decisions", "Owner changes" (parts 0–8) and the spike results
(`Spikes/claude-headless/README.md`, runs 1–11). The owner waived the review stop at gate 1, so each finding
took the recommended fix. This section wins over older text in this file and in the design doc; the stale lines
it names were corrected in place.

**Spike changes (S-rows) that replace parts of the approval contract**
- **S1. HQ-owned gstack home.** Runs whose phase uses gstack get `GSTACK_HOME=~/HQ/scratch/projects/<project>/gstack-home`,
  seeded by HQ with `config.yaml` (`update_check: false`, `telemetry: off`, `artifacts_sync_mode: off`,
  `auto_upgrade: false`, `proactive: off`) and the onboarding marker files. One home per project keeps learnings
  shared across that project's goals and apart from other projects and from the owner's `~/.gstack`. Employees
  get **no** access to `~/.gstack`; that row of the outside-path table is removed. Test: a fake gstack run writes
  only under the project's home (run 8 fixture: the owner's `~/.gstack` gained nothing).
- **S2. Dead-hook residual.** A dead hook still leaves the CLI's built-in read-only Bash (`echo`, `ls`,
  `git status`) inside the worktree (runs 2–4). The adapter treats a `system/informational` event with
  `tag: "hook_no_verdict"` as fatal: SIGINT, then SIGTERM, and `Blocked(.hooks)` with "HQ's safety hooks stopped
  answering". The tool-call count is marked incomplete. Test: the run 2 fixture ends the run within one event.
- **S3. Structural handshake.** The handshake is a pure `HandshakeVerifier` over the stream before the first
  assistant message: a SessionStart `system/hook_response` with exit code 0 before `system/init`;
  `init.sandbox_enabled == true`; `init.tools` equal to the role's list; `permissionMode == "dontAsk"`;
  `mcp_servers` equal to HQ's list; plus the listener's SessionStart post. Any miss kills the run with
  `Blocked(.hooks)`. Tests: run 1 passes; run 5a (schema-invalid hooks dropped) and run 5b (syntax-invalid file,
  sandbox dropped too) fail on the named check.
- **S4. gstack through an HQ plugin dir.** `~/.claude/skills` doesn't load under `--restricted` (run 7). HQ builds
  `~/HQ/scratch/gstack-plugin/<gstack-version>/` (`.claude-plugin/plugin.json` plus `skills/<name>` symlinks into
  the installed gstack) and passes `--plugin-dir` for gstack-phase runs. Skills are named `hq-gstack:<skill>`; the
  phase table, role cards and the skill map use those names. The plugin dir is rebuilt when the gstack version
  changes (training part 3's upgrade path). The gstack install stays read-only through the sandbox's `allowRead`.
  Test: a skill-map test lists every phase skill under the namespaced name; run 8 is the fixture.
- **S5. Questions as an `hq-question` block.** `-p` removes `AskUserQuestion` even when `--tools` names it
  (run 9). It is dropped from every `--tools` list. `--append-system-prompt` asks for one fenced `hq-question`
  JSON block (`question`, `options[]`, `recommended`, `kind`) at the end of a turn that needs the owner. The
  adapter parses the final assistant text; a valid block makes the `question` record and the session ends as for
  an approval, then resumes through the resume contract (run 10). A turn that ends with no block, an unfinished
  task and text ending in a question becomes a question card showing that text verbatim, never a silent stall
  (run 9's prose question). An invalid block is the same card plus a parse note. Step 9 of the `/decide` order
  ("`AskUserQuestion` always takes the question path") is removed.
- **S6. Compound Bash.** Of 12 real gstack commands, 6 needed the Inbox only for `$(...)` or `cd` (run 8). The
  Bash table now allows `&&`, `;`, `||`, pipes (not into a shell), `$(...)` and backticks when **every** simple
  command, including those inside substitutions, is auto-allowed on its own and every path is allowed; `cd` to an
  allowed path is a read-only command. Still Inbox: `eval`, `source`/`.`, a pipe into `sh`/`bash`/`zsh`, `exec`,
  and a command the lexer can't split. Persistent grants still match only simple commands. Safety comes from the
  Seatbelt sandbox, which every Bash call runs in (run 1). Test: the run 8 `bash.log` corpus with an expected
  verdict per command, plus `eval`/`source`/`| sh` negatives.
- **S7. Listener transport.** `LOCAL_PEERPID` is a `getsockopt` on the socket descriptor (`sys/un.h`), and
  Network.framework exposes no descriptor for an `NWConnection` (no descriptor accessor in its swiftinterface).
  `HQListener` therefore uses a BSD `AF_UNIX` socket with `DispatchSource` read sources instead of `NWListener`,
  reads `LOCAL_PEERPID` and `getpeereid` per connection, and refuses a peer whose uid isn't the owner's or whose
  PID isn't in the session's process group. Run 11 confirmed agent Bash can't `connect()` to a Unix socket at
  all under the sandbox; hooks run outside it (run 1). Tests: a wrong-uid peer is refused (fake credential
  source), a peer outside the group is refused, and a TCP scan finds nothing.

**Owner-change findings (O-rows)**
- **O1. Agents never write HQ's own files.** Release lessons (part 2) and training notes and proposals (part 3)
  come back as fenced `hq-lessons` / `hq-proposal` blocks; HQ writes `Staff/notes/<role>.md` itself in one store
  transaction, so two copies releasing at once can't clobber each other. Training tidies a copy of the notes in
  its scratch folder; HQ applies the result and lists the diff in the Training report with a Revert. Role-card
  and handbook proposals stay Approve / Reject per item.
- **O2. Meetings get no write tools at all.** Meeting sessions (part 8) run with `--tools` of Read, Grep and Glob
  (plus WebSearch and WebFetch for Web roles), with cwd in a read-only checkout of the goal clone, so "every
  file-writing tool denied" holds structurally, not only by the hook. Test: a meeting session's `init.tools`
  contains no Write, Edit or Bash.
- **O3. History keeps its git objects after a goal is gone.** Replay reads the goal clone's objects (part 7), but
  the clone is removed after Merge or Discard. Before removing a clone, HQ writes `git bundle create
  ~/HQ/history/<goal>.bundle --all` and History reads from the bundle; pruning a bundle follows the 1-year
  History rule and goes to the Trash first. Test: Replay works after the clone is removed.
- **O4. Minimum staff in the database.** SQLite `CHECK` can't count rows, so the invariant is a pair of triggers
  (`BEFORE DELETE` and `BEFORE UPDATE OF permanent, role`) that raise when they would leave a role with no
  permanent employee, plus the `HQCompany` check that explains why in the Staff window. Test: a raw SQL delete of
  the last permanent employee fails.
- **O5. Watch's web view.** HTML previews use `loadFileURL(_:allowingReadAccessTo:)` on the employee's folder,
  `WKWebpagePreferences.allowsContentJavaScript = false`, and a `WKContentRuleList` that blocks every non-`file:`
  load (fonts, images and CSS imports included), with a non-persistent data store. The existing fixture test
  covers it.
- **O6. Usage unit.** The training budget, the meeting budget and the cap card's estimate use the Usage panel's
  unit: tokens from `result` events (input + output + cache writes), rolling 7 days. Test: the budget arithmetic
  on recorded `result` fixtures.
- **O7. History at scale.** History and Activity page by (employee, time) with an index on `events(employee_id,
  ts)` and `tasks(employee_id, finished_at)`; nothing loads a whole timeline. With 60 employees for a year the
  events table is large but unmeasured; the M6 performance check measures it.

**Test rows (T-rows)**
- **T1.** The CLI version canary also runs the structural handshake check (S3) and a kill-hook check that expects
  `hook_no_verdict` and the run's end (S2), so a CLI update that changes either is caught before new starts.
- **T2.** The planned test "`AskUserQuestion` reaches the hook and becomes a question record" is retired; the S5
  tests replace it. FakeAdapter scenarios for questions are derived from the run 9 and run 10 fixtures.

**Stale lines corrected:** M3's listener restart ("same port" → same socket path), the `/decide` order's
`AskUserQuestion` line, and "After every milestone" (gstack 1.113.1 still has no `/verify`; /build-check does its
job). In `docs/designs/hq.md`: "a dead hook means no Bash at all", the Bash `$(...)` rule, the question path, the
`~/.gstack` row and the `~/.claude/skills` row of the outside-path table.

### After every milestone
- /review, then `xcodebuild test`, lint, and /build-check. The installed gstack (1.113.1) has no `/verify` skill;
  /build-check does its job of running the checks until green.
- /gstack-ship, stopping before push: commit locally and write `docs/releases/Mn.md`.
- /document-release and /retro.
- After M5 and M6, also /design-review and Instruments.

### UI specification (design review, binding for M4–M6)
Tokens and components come from `DESIGN.md` (cited as `{colors.primary}` and so on). The UI is built in M4 (plain
trial list), M5 (office) and M6 (panels) against this section.

**Main window hierarchy** (what the owner sees first, second, third):
1. **First: who needs you.** Any waiting approval or question shows in three places at once: the "!" over the
   employee in the office, the Inbox count in the sidebar (`{colors.accent}` badge), and the menu bar badge. The
   Inbox row is the only lamp-tinted surface (`needs-you-row`).
2. **Second: what's happening.** The office pane, edge to edge, on a plain day or night backdrop.
   It's the default content when HQ opens.
3. **Third: details on demand.** The inspector for the selected employee, the Task board and Reports.

```
┌ HQ ─────────────────────────────────────────────────────────── [⏸ Pause everyone] [+ New goal ⌘N] ┐
│ Sidebar 220      │ Content (office by default)                         │ Inspector 300 (selected)  │
│  Office          │                                                     │  Dev · Developer          │
│  Task board   7  │      3D warehouse, orbit, pan and zoom              │  Current task, state      │
│  Inbox        1● │      (or the board/Inbox/Report list when chosen)   │  Live log (tail)          │
│  Reports      3  │                                                     │  Files changed            │
│  Usage           │                                                     │  Message Dev…  [Pause][Stop]│
│ ─ Goals ─        │                                                     │                           │
│  Coffee site  ●  │ banner row (only when a banner is up), under the toolbar                         │
└──────────────────┴─────────────────────────────────────────────────────┴───────────────────────────┘
```

- **Navigation:** the sidebar picks the content pane (Office, Task board, Inbox, Reports, Usage). A Goals section
  lists active goals, and picking one filters the board and Reports to it. Clicking a character or pressing ⌘1–⌘9
  selects that employee and opens the inspector; Esc closes it. ⌘I opens the Inbox. Standard back/forward
  (⌘[ ⌘]) moves through the content history.
- **Trunk test:** the window title names the current section and goal ("Task board · Coffee site"); the sidebar
  selection matches; the toolbar always carries New goal and Pause everyone.
- **Separate windows:** Staff (⌘⇧S), Settings (⌘,), and a Report can open in its own window (⌘O from the list).
  The handbook editor is a tab in Settings. New goal is a sheet: one text field, an optional workspace picker,
  the optional budget (if d1), and "Hand to the CEO".

**State coverage** (what the owner sees; copy is final unless noted):

| Surface | Loading | Empty | Error | Success | Partial |
|---|---|---|---|---|---|
| Office | the map at once; employees appear at their desks, no splash | everyone idle at desks; a line under the toolbar: "The office is quiet. Press ⌘N to give the CEO a goal." | banner (listener, canary, store) over the content, office still visible; affected employees show the red cloud | wave on Report | employees asleep on limits show "zzz"; the rest keep working |
| Task board | rows appear as the plan lands; the CEO's row says "Planning…" with the real step | "No goals yet. Press ⌘N to give the CEO one." | a failed plan shows as a problem row with the error list and Retry / Edit goal | Done column fills; a goal header turns fern with "Ready to merge" | Blocked column shows the reason per row ("Waiting for you", "Budget reached", "Hooks didn't load") |
| Inbox | — (instant, local) | "No approvals waiting. Your team is working." (or "…The office is quiet." with nobody working) | an answer that fails to deliver stays in the list with "Couldn't reach Dev's session. Try again." | the row slides out (150 ms) with a one-line note: "Allowed for this run." | expired items stay greyed with "Expired; Dev moved on." for 1 h |
| Inspector | "Starting…" with the real step | nobody selected: "Click someone in the office, or press ⌘1–⌘9." | crash card (session ID, log path, last 20 lines, Copy diagnostics) | "Done. Report ready." with Open Report | live log streams; files changed fills as tools run |
| Reports | renders progressively; headings first | "No reports yet. Finished goals land here." | Markdown that fails to render shows as plain text with a note | Merge preflight shown above Merge | a goal stopped early shows "Stopped by you" and what was finished |
| Merge card | "Checking your repo…" (preflight) | — | refusal with the reason ("Your repo has uncommitted changes in 3 files.") and Open in Finder | "Merged into main. Branch kept until you discard it." | non-git copy-back partial: copied / not copied lists and Restore from backup |
| Usage | — | "No usage yet today." | "Couldn't read usage for Writer's last run." on that row | per-employee rows, mono numbers, today and this week | an incomplete count shows "at least 1,204 tool calls (count incomplete)" |
| Staff | detecting CLIs: "Looking for claude…" per row | never empty (default roster) | "claude not found. Set its path in Settings." with Open Settings | hire/edit saves inline | a role card with errors lists each field error |
| Menu bar | — | "Office is quiet" | the icon gets a brick dot and the first item is the banner text | "3 working · 1 waiting" | — |
| Notifications | — | — | — | approval: title "Dev wants to run a command", body the command in plain text, actions Allow once / Deny | digest: "While you were away: 2 Reports ready, 1 waiting for you." |

**Journeys (storyboards):**

| Step | Owner does | Owner feels | Plan specifies |
|---|---|---|---|
| First launch 1 | opens HQ | curious, a little wary | readiness sheet (doctor + canary) over the quiet office |
| 2 | presses Run demo goal | "show me" | demo plays in the office: plan, typing, "!" |
| 3 | answers the held approval | in control | Inbox row + notification; the employee resumes visibly |
| 4 | sees QA fail then pass, the wave, the Report | trust | demo Report with the phase checklist; "This was a demo; nothing touched your files." |
| 5 | presses ⌘N for a real goal | ready | New goal sheet; scratch workspace by default until gate 3 |
| Morning 1 | wakes the Mac | "what happened?" | one digest notification (E2) |
| 2 | opens HQ | oriented in 5 s | Inbox first if anything waits, else the office with Report rows in the sidebar badge |
| 3 | reads the Report, presses Merge | confident | preflight, then merge; the team waves once |
| Stuck | sees a red cloud | concern, not panic | inspector shows the reason and one fix; Copy diagnostics |

Time horizons: in **5 seconds** the office answers "is anyone stuck or waiting for me?"; in **5 minutes** a goal
goes from ⌘N to a plan on the board; over **months** the Reports and Staff notes are a record the owner trusts.

**Window sizes:** minimum 900×600. Below 1200pt wide the inspector becomes an overlay sheet on the trailing edge;
below 1000pt the sidebar collapses to its toggle (standard `NavigationSplitView` behaviour). The warehouse's home
view fits the whole level; pinch, scroll and ⌘+ / ⌘− zoom smoothly from there. Frames and sidebar width are
remembered per window.

**Accessibility:**
- **The office is accessible:** the `RealityView` exposes one accessibility element per employee (label "Dev,
  Developer, typing in the coffee-site worktree"; value is the state; action opens the inspector), in desk order,
  plus a summary element ("4 working, 1 waiting for you"). State changes post an announcement only for "waiting
  for you", "stuck" and "done".
- **Keyboard:** full keyboard access in every window; focus order sidebar → content → inspector; Tab moves
  between Inbox actions; Space pauses the selected employee; every action has a menu item.
- **Text and contrast:** text styles map to Dynamic Type sizes; Increase Contrast swaps to darker separators and
  removes tints; Reduce Transparency drops the sidebar material; Differentiate Without Color is satisfied by the
  icon + word rule; all pairs meet WCAG AA (checked in `DESIGN.md`).
- **Pointer targets:** at least 24×24pt for controls in dense rows (macOS standard); Inbox actions are regular
  push buttons.

**Design checks (in M5/M6 Check lines):**
- a token test: the asset catalog colours and the `DesignTokens.swift` constants equal `DESIGN.md`'s front matter;
- snapshot tests of every state in the table above, in light, dark and Increase Contrast, at the default and the
  largest text size;
- an XCUITest that reaches every window by keyboard only, and one that reads the office with the accessibility
  inspector API;
- /design-review on screenshots, scoring every window 8/10 or higher with no `DESIGN.md` "Don't" present.

### Accepted CEO obligations
Binding requirements from the CEO review; /autoplan keeps the block below in step with the Review record.

<!-- autoplan-accepted:ceo -->
- E1 Goal replay: `HQOrchestrator` exports a goal as a scenario JSON file with two tracks:
  - `adapter_events`: the existing FakeAdapter timeline, per task. Real events are converted by one
    `ScenarioExporter.map(_ engineEvent:)`, which keeps the event type, the task, the tool name and the redacted
    summary. Unknown events become `.unknown` (the "?" state). Timestamps become offsets from the goal start
    (in ms), which the deterministic clock replays;
  - `owner_decisions`: the approvals, answers, Approve plan, merges and discards, each with its sequence number.

  Text fields go through the same `Redactor` as the logs. On replay, a **test-only `DecisionInjector`** applies
  `owner_decisions` at their sequence points through the same entry points the UI calls (state reproduction,
  for tests only). An owner-facing replay viewer is deferred to after M8 (TODOS.md). The injector is compiled only into
  test and preview builds, so the release app still takes answers only from its UI. Under the deterministic
  clock, replay must reproduce **each task's** state sequence and the goal's final state. Interleaving across
  tasks isn't compared, because the scheduler under the cap may order things differently.

  M2 is verified by a round-trip unit test (export, then replay, with equal sequences per task), a redaction test,
  and a test that the injector symbol is absent from the release build. M5 adds an office replay snapshot test.
  If taste d2 is accepted, scenarios come from recorded spike fixtures.
- E2 Morning digest: one notification after each **unattended period**: at least 60 min with no owner input in
  HQ, during which something happened, meaning any of:
  - a Report finished;
  - an approval or question waited;
  - a task Failed or was Blocked;
  - an employee slept on a usage limit.

  Answering a notification's Allow/Deny counts as owner input, so it ends the period. It fires on the first sign
  the owner is back, or when the night shift ends. Signs come from a `PresenceSource`
  protocol: the real one uses the screen-unlock distributed notification and app activation, and tests use a
  fake. At most one digest per period, and none if nothing happened.

  **Scope note:** the design doc's "lid closed on the charger" scenario works only with the lid open or an
  external display connected, because a closed lid sleeps the Mac (see M6). With the lid closed, the digest
  instead fires on wake and reports that the work paused while the Mac slept. This goes to the owner at gate 1,
  Q10.

  Verified by unit tests on the builder (nothing happened, approvals only, Reports and approvals, failures and
  limit sleeps) and on the trigger with a fake `PresenceSource` (fires exactly once; works with the night shift
  off).
- E3 Per-goal usage budget (**provisional, taste d1 = gate 1 Q9, built only if the owner accepts it**). It is
  off by default.
  - **Setting it:** the New Goal sheet, and the goal's header on the Task board. Two independent optional
    limits: tool calls and tokens.
  - **Counting:** tool calls are counted by HQ's own `/decide` handling, only for authenticated live sessions,
    and **never from `/event`** (which can be forged and never changes state). In M2 the FakeAdapter's
    tool-start events stand in. Tokens come from the `result` events between runs, plus the per-run bound
    below.
  - **Order in `/decide`:**
    1. the handshake check;
    2. unparseable means deny;
    3. Pause;
    4. deny-outright;
    5. **budget**;
    6. single-use and persistent grants;
    7. the role's rules;
    8. otherwise the Inbox.

    Questions don't go through `/decide`: they arrive as an `hq-question` block (eng review of the gate 1
    changes, S5).
  - **Goal versus task state:** the goal is `budgetPaused` (no new starts). The task whose run was ended is
    `Blocked(.budget)`. Other running tasks of that goal finish their current tool call and are ended the same
    way.
  - **Undercounting:** if a run ended with its hooks dead, or with no handshake, the tool-call count is marked
    **incomplete** on the card and in the Report.
  - **Per-run token bound:** the run is ended mid-way when the stream's per-message `usage` totals cross the
    remaining token budget. If the M3 fixtures show the stream carries no per-message usage, it uses
    `--max-budget-usd` with the remaining budget's equivalent cost as a ceiling instead. That flag is only a cap and never
    buys anything; the spike checks that it works on the subscription, and drops this fallback if it doesn't. Either way, one run can no longer overshoot without bound.
  - **When a limit is crossed:**
    - the hook denies with "Goal budget reached. End your turn.";
    - HQ ends the run through the shared blocked-session path, which records `Blocked(reason: .budget)`
      (reasons: approval, question, budget, hooks);
    - new task starts pause;
    - an Inbox card offers **Raise budget**, which resumes with "The owner raised this goal's budget to N.
      Continue.", or **Stop goal**, which stops the tasks and keeps the worktrees until Merge or Discard.
  - **Verified by:**
    - M2 fake-adapter tests: each limit crossed, then starts pause and the card appears; Raise resumes; Stop
      keeps the worktrees. The UI (the New Goal sheet field and the Task board header) is M6, tested with an
      XCUITest;
    - an M3 fixture test: the hook deny comes from `/decide`, and a forged `/event` flood doesn't move the
      count.
- E8 Quota reserve (from the independent CEO review): the owner's own Claude use comes first. **On by default.**
  - HQ stops **new** task starts, and lets the running ones finish their turn, when either happens:
    - the first usage-limit warning or limit event of the current window arrives, if the spike shows the stream
      carries one;
    - HQ's own `result` token total for the current night shift, or the rolling 5 hours, passes a ceiling set in
      Settings → Usage. The default is calibrated from the spike's observed usage and shown to the owner at
      gate 1, never guessed.
  - The morning digest and each Report show the usage consumed.
  - Verified by fake-adapter tests (a limit warning pauses starts; the ceiling pauses starts; running tasks
    aren't killed; the digest shows usage) and a recovery row (the reserve pause survives a relaunch).
- CLI version canary: replaces the hard pause on unknown versions (M3). Verified by fixture tests: a version
  without fixtures runs the canary; all checks pass → tolerant mode with a banner; any check fails → starts
  pause with the failed check named.
- Kill switch from M3, `HQGit` eval-path refusal (M4), notification-launch approvals (M3) and the 5-goal smoke
  eval subset (M4), each with the test stated in its milestone.
- Taste decisions for gate 1, adopted provisionally and each reversible there: d2 (spike before M2), d3 (trial
  run after M4), d4 (non-git folders: scratch copy, or `git init` in place after approval). The plan works
  either way: declining d2 or d3 restores the brief's order, and declining d4 keeps the scratch copy.
- CEO review Sections 1–10 fixes:
  - the failure handling in M2 (refusal or empty plan → problem card; git errors on the card; stale
    `index.lock`; database write failure; backup before migration);
  - the listener-down banner and restart (M3);
  - a held `/decide` re-checks Pause, the kill switch and the budget before Allow (M3);
  - decision provenance on every decision event (M3);
  - notifications denied → Inbox only (M3);
  - smoke eval offered on prompt or role-card changes (M4);
  - safe Markdown in Reports (M6);
  - no update while Working, and the previous build kept (M8).

  Each is verified by the test named in its milestone. The race test for the held `/decide`: hold a request,
  press Pause, release the owner's Allow, and assert deny.
- P7 and P8 stay [spike] items. The M3 spike confirms the sandbox settings keys work under `-p --restricted` and
  confirms `--permission-prompt-tool` before design (b) is chosen. If either fails, M3 is re-planned around gate 1
  Q8 before going further.
- Spec-review fixes (round 1, all accepted):
  - the employee inspector (M6);
  - 🛑 gate 3 (M4);
  - the concurrency cap tops out at 3 until gate 4 (M6);
  - the full menu bar extra (M6);
  - the M3 acceptance tests (version gate, unparseable deny, handshake deny, grants, tokens, Pause);
  - the recovery state table, with a kill test per state (M2);
  - idle CPU under 1% (M5/M6);
  - size-driven phase paths and Approve plan (M2/M6);
  - `HookInstaller` with both hook-delivery methods, chosen at gate 1 Q6 (M3);
  - the definition of "Always for this employee" (M3);
  - Merge for non-git folders and the no-workspace location (M2);
  - the lid-closed limit and the recover-on-wake test (M6).
- Spec-review fixes (round 2, all accepted):
  - orphaned processes are killed before resume, using stored PIDs (M2);
  - recovery rows for questions, hooks that didn't load, limit sleep and budget pause (M2);
  - E3 counts only from `/decide` (M2/M3);
  - E2 gets a scope note for the lid case and the broader definition of "happened";
  - E1 gets an owner-decision track with a test-only injector and per-task comparison;
  - the network audit is the spike's first step;
  - "or asks the owner" after 3 rounds;
  - the merge/delete guard and Trash on Discard;
  - Keychain and `Redactor`.

  The owner can veto E1 and E2, and decides E3, at gate 1 (Q9, Q10).
- Spec-review fixes (round 3, applied at the cap and verified against the text):
  - a release-build read-only replay viewer (M5), later deferred to after M8 by the independent CEO review;
  - the "Accepted CEO obligations" heading;
  - a `Blocked(.budget)` recovery row;
  - notification actions count as owner input;
  - `/verify` mapped to /build-check;
  - per-run network grant cards (M3);
  - M1 depends on Q2;
  - E3 milestones M2/M3/M6;
  - the budget's goal-versus-task states;
  - where Paused and Failed show on the board;
  - the event-to-scenario mapping;
  - the full `/decide` order;
  - incomplete-count marking;
  - the per-run token bound.
- Independent CEO review fixes (all accepted unless noted):
  - the CLI canary (finding 3);
  - the lean-on-the-CLI audit (finding 4);
  - the E1 viewer deferred (finding 5);
  - E8 quota reserve (finding 6);
  - Q10 asks how the Mac is used (finding 7);
  - d2, d3, d4 to gate 1 (findings 1, 2, 8);
  - the kill switch, the eval path check, notification launch and the 5-goal smoke subset (lower notes).
  - Rejected: moving panel design out of M0 (finding 9), because the brief's M0 asks for it; M6's /design-review
    revisits the panels with real data.
<!-- /autoplan-accepted:ceo -->

<!-- autoplan-accepted:dx -->
- **(DX review obligations; they sit after the CEO block in the Implementation plan.)**
- **Prerequisites and bootstrap:**
  - `scripts/bootstrap` runs `scripts/doctor --prereqs` first. It stops when the macOS or Xcode 26 version is
    wrong, or Homebrew, `claude` or disk space is missing, naming each item with its install command.
  - Bootstrap is idempotent and prints `[n/5] <step>`. On failure it names the step, the command that failed and
    the command to re-run.
  - Test: run bootstrap twice on a prepared tree; nothing changes the second time.
- **Script contract** for bootstrap, doctor, reset, install, eval and record-fixtures:
  - exit codes 0, 1 and 2 (usage);
  - errors on stderr as `HQ-<AREA>-<NNN>: …`, then a `Fix:` line and a `Docs: docs/errors.md#<code>` line;
  - `--help` on every script.
  - `scripts/reset` prints the exact folders first and takes `--yes`. With no terminal and no `--yes`, it exits
    2 with "re-run with --yes".
  - Tests: each script's `--help`, and reset with no terminal.
- **Docs from day one:**
  - `README.md` in M1 with copy-paste blocks (prerequisites, bootstrap, doctor, build/test, and the demo goal
    once it exists);
  - `ARCHITECTURE.md` with one Paths and flags table. Final casing: `Staff/`, `Company/`, the `~/HQ/…` and
    `~/Library/Application Support/HQ/…` folders;
  - `docs/errors.md`, started with the first error path;
  - the owner's runbook, started in M3;
  - all of them finished in M8.
- **Data roots:** `HQ_DATA_ROOT` and `HQ_WORK_ROOT` override the two data folders. Every test uses temporary roots,
  and a guard test fails if a test touches the real paths. The M4 eval path refusal uses the same mechanism.
- **Demo goal (the magical moment):**
  - a bundled FakeAdapter scenario in `$HQ_WORK_ROOT/demo/`: plan → work → an approval that really holds → QA
    fail then pass → Report, with no `claude` and no quota;
  - test (M2): it reaches a Report;
  - M5: the office plays it;
  - M3 first-launch readiness sheet: it runs the doctor checks and the canary, and offers **Run demo goal**
    first.
- **TTHW:**
  - target: 5 min or less, from clone (Xcode and Homebrew installed) to a finished demo Report, an estimate
    until measured;
  - measured once in M1 (bootstrap to launch) and once in M3 (clone to demo Report);
  - recorded in `docs/tthw.md`;
  - /devex-review after M3 compares the measurement with the target.
- **hq-hook bounds:**
  - `/decide` holds at most 30 s;
  - `hq-hook` has a 2 s connect timeout and a 45 s read timeout, and denies when either expires;
  - the hook timeout in the per-run settings is 60 s;
  - longer holds use deny-and-end and the Blocked/resume path;
  - the spike records the CLI's own PreToolUse-timeout behaviour under `-p --permission-mode dontAsk
    --restricted`;
  - test: the listener accepts and never answers, and `hq-hook` denies within 45 s.
- **Deny templates for agents:** one fixed template per deny class (deny-outright, outside the workspace,
  network, no handshake, Pause, budget, Inbox denied). Each has the code, the reason, the allowed alternative and
  "do not retry this command", and each is tested.
- **Fixtures:**
  - every recorded fixture goes through the `Redactor` and a path normaliser (`$HOME` becomes `~`, the
    username becomes `<user>`);
  - the pre-commit hook fails on key-shaped strings under `Tests/Fixtures/`;
  - a test runs the `Redactor` over every fixture and expects no change.
  - `scripts/record-fixtures --confirm` replaces `doctor --record`. It prints the expected quota use, writes only
    under `Tests/Fixtures/claude-<version>/`, and refuses unless the canary passed for that version.
  - The canary-failed banner's fix line is "stay on the previous version (pin command), or wait; HQ re-runs the
    canary on the next CLI update".
- **CEO plan repair:**
  - each re-ask lists `<json path>: <bad value>: <rule>; <valid example>`, and the problem card shows the same
    list;
  - the plan JSON Schema is published at `Packages/HQEngine/Schemas/plan.schema.json` with an annotated
    example, and a test checks that the example validates;
  - role cards get a front-matter schema, one full example and field-level load errors.
- **Recovery cards:**
  - **HQGit failure:** the code, the git command and exit code, and the redacted message, with Retry (at most 2)
    and Open worktree in Finder.
  - **Non-git Merge copy-back:** a transaction. A manifest is written first. On a partial failure, the card
    lists the files copied and not copied, and offers Restore from backup. Retry only after that is reconciled.
    Test: a failure injected at file N.
  - **Database write failure:** the banner shows the SQLite code, the free disk space, the database path and
    Open HQ data folder. A write probe runs every 30 s, backing off to 5 min.
  - **Migration:** if the backup copy fails, the migration doesn't run. If the migration fails, the backup is
    restored, starts stay paused, and the banner names the version. Both paths have tests.
  - **Crash or parse failure:** the card shows the session ID, the log path and the last 20 redacted lines.
    **Copy diagnostics** copies a redacted bundle.
  - **Retry bounds:**
    - safety hooks not loading: at most 2 automatic retries, then an Inbox card;
    - usage-limit wake: backoff of 15, 30, then 60 min, and after 4 tries an Inbox card.
  - **Merge conflicts:**
    - a conflict only in the task's own `touches[]` files goes back once to that task's owner;
    - any other conflict becomes a card with the files, both branches and a suggested owner.
  - **Banners:** each has its code and a "last checked" time.
- **Finding the CLI:** HQ resolves `claude` through the login-shell `command -v`, then `~/.local/bin`,
  `/opt/homebrew/bin` and the npm global path. A Settings override wins. `doctor` and the Staff window show the
  resolved path and version.
- **Names:**
  - the CEO block's "Stop everyone" kill switch is renamed **Emergency stop** (it pauses all and revokes all
    grants);
  - **Pause everyone** only pauses and keeps grants;
  - both are in the menu bar and defined in the README's controls table.
- **Evals:** `scripts/eval --smoke|--full --confirm-quota` prints the expected quota and writes to
  `Evals/results/<date>/`.
- **No override on purpose**, stated in the README: the CLI canary, the deny-outright class, `--restricted`, and
  the cap of 3 before gate 4.
<!-- /autoplan-accepted:dx -->

<!-- autoplan-accepted:eng -->
- **(Eng review obligations; they sit after the CEO and DX blocks in the Implementation plan.)**
- **Git isolation (A1):**
  - each git goal gets an HQ-owned clone at `~/HQ/repos/<goal>` (`--no-hardlinks`, with `core.hooksPath` set to
    an empty HQ folder), and worktrees come from that clone;
  - the sandbox write allowlist is the worktree, the clone's `.git` and HQ's scratch folder;
  - Merge fetches `hq/<goal>/main` into the owner's repo only after Inbox approval, with a preflight (clean
    tree, no operation in progress, ahead/behind) that refuses a dirty tree;
  - spike item: a commit works under that allowlist.
  - Tests: the preflight refuses dirty/rebase/merge states; the owner's `.git` is unchanged before Merge.
- **Listener security (S1):**
  - agent Bash is denied loopback and the listener port by the sandbox network policy;
  - a deny-outright rule covers `curl`, `nc`, `python` and similar aimed at 127.0.0.1;
  - tokens are never written under a worktree;
  - `/decide` requires the caller PID to be inside the session's stored process group.
  - Spike items: hooks run outside the Bash sandbox and still reach the listener; PreToolUse fires for tools on
    `--allowedTools` (if not, those tools leave the static list).
  - Tests: a forged call from a foreign PID is denied; an agent curl to 127.0.0.1 is denied (spike or live).
- **Process groups (E1):**
  - each run is spawned in its own process group, and its PGID is stored with the PID and start time;
  - stop, orphan cleanup and Emergency stop use `killpg` (SIGINT, then SIGTERM after 5 s);
  - Emergency stop also ends the running groups.
  - Test: the grandchild is gone before resume.
- **DecisionEngine (A2):** one actor in `HQApprovals` owns the decision state and the `/decide` order. Single-use
  grants are consumed by a compare-and-set inside one GRDB transaction. The race test runs through the actor.
  `HQListener` is transport only.
- **Grant matching (S2):** a POSIX shell lexer; only simple commands match a persistent grant; compound commands
  go to the Inbox. Covered by a table-driven corpus.
- **Listener restart (A4, taste d5, provisional, gate 1 Q15):** rebind the same 127.0.0.1 port and reload the
  tokens first; a new port only if that fails, and those sessions take `Blocked(.hooks)` without using automatic
  retries. The alternative, a Unix socket at `$HQ_DATA_ROOT/run/hook.sock`, needs the owner's yes. Test: a restart
  with 3 live sessions keeps them working.
- **Session identity (A5):** store each run's init-event session ID. If resume fails, run one fresh run with a
  context summary, then show a card. Resume prompts include `git status` and a diff summary, and QA always runs
  after a resume.
- **Event volume (E2):**
  - the raw stream goes to a per-session log, redacted before writing, and only coarse events go to SQLite;
  - a 200 ms observation throttle;
  - raw logs are deleted 30 days after the goal is merged or discarded;
  - the reader handles lines over 1 MB and split UTF-8;
  - indexes in migration v1: `events(goal_id, seq)`, `events(task_id, seq)`, `tasks(goal_id, state)`,
    `approvals(state, created_at)` and `grants(employee, tool, used_at)`.
  - The inspector tails the log file.
- **Backups (E3):** the migration backup uses GRDB's online backup plus `PRAGMA integrity_check`, never a file
  copy; this replaces the CEO block's "copied to". Test: an uncheckpointed WAL is preserved.
- **Non-git copy-back (E5):** content hashes at copy time and a three-way check at Merge, with owner-changed files
  shown as a conflict list. Limits of 2 GB and 50,000 files, and ignore patterns. Test: an owner-edited file
  becomes a conflict, never an overwrite.
- **Scheduling (E6, E7, E8, E10):**
  - a conservative `touches[]` overlap check, with the actual diff compared against it;
  - every live `claude` process counts against the cap, and the canary blocks starts while it runs;
  - limits sleep every employee sharing the brain and model, on one shared wake timer;
  - plans carry an explicit `ui` field.
- **CLI lookup (E9):** `$SHELL -l -c` with a 3 s timeout, stdin from `/dev/null`, a sentinel, and a cached result.
- **Test infrastructure (T1–T4, H2):**
  - `hq-engine-testhost` runs the kill-per-state tests;
  - an injected `Clock` and one `Timeouts` value, also passed to `hq-hook` in tests;
  - a lint ban on `Task.sleep` and `Date()` in `HQEngine`;
  - slow-tag real-duration tests;
  - `HQPaths` traps in tests when the roots are unset, and a suite check confirms the real folders are
    unchanged;
  - `DecisionInjector` lives in `HQTestSupport`, with a dependency check that the release target doesn't link it.
    This replaces the CEO block's symbol check.
- **Single sources (T5):**
  - the Swift plan validator is authoritative, and a shared corpus checks `plan.schema.json` against it;
  - the deny classes and the error codes come from one Swift enum, and a test fails if `docs/errors.md`
    disagrees.
- **Notifications (S3):** Allow is `.authenticationRequired`, and "Always for this employee" is never a
  notification action. Test: a UI test of the notification category.
- **Redaction (S4):** the `Redactor` runs before every write (events, logs, diagnostics, export), and its patterns
  include HQ's own tokens. Test: a planted token never reaches disk.
- **Report links (S5):** only `https` links, plus `file` links under `~/HQ`.
- **Deny templates (S7):** the `awaiting-approval` class says "End your turn; you will be resumed if the owner
  approves", and the resume message names the now-allowed command.
- **Tolerant parsing (H4):** an unknown permission or result event never counts as success.
- **Platform wording:** "macOS 26 or later, Xcode 26 or later".
<!-- /autoplan-accepted:eng -->
## Review record

<!-- autoplan-baseline-edits:eng {"sourceSha256":"16ff7b0df7130ff4c92325324082cf9d0a5299fd50d25a1a7c1d0621d18c708b","replacements":[{"oldText":"  (`SpriteView`) driven only by `HQStore` observations.\n","newText":"  (`SpriteView`) driven only by `HQStore` observations.\n- `HQTestSupport` (linked only by test and preview targets): the `DecisionInjector`, fakes and the shared\n  `Clock`/`Timeouts` test doubles. `hq-engine-testhost`: an executable target the kill-per-state tests spawn,\n  SIGKILL and relaunch on the same temporary roots.\n"},{"oldText":"- `HQTests` / `HQUITests`: Swift Testing, swift-snapshot-testing, and XCUITest on the fake adapter.\n- Data: `~/Library/Application Support/HQ/` (hq.sqlite, logs, copies of staff/company) and `~/HQ/` (worktrees,\n  scratch).\n","newText":"- `HQTests` / `HQUITests`: Swift Testing, swift-snapshot-testing, and XCUITest on the fake adapter.\n- Data: `~/Library/Application Support/HQ/` (hq.sqlite, logs, copies of staff/company) and `~/HQ/` (repos,\n  worktrees, scratch).\n"},{"oldText":"  it names the step that failed, the command that failed, and the command to re-run.\n- `scripts/doctor`: checks the macOS and Xcode 26 versions, Homebrew, the tool versions, the resolved path and\n","newText":"  it names the step that failed, the command that failed, and the command to re-run.\n- `scripts/doctor`: checks for macOS 26 or later and Xcode 26 or later, Homebrew, the tool versions, the resolved path and\n"},{"oldText":"  - `ARCHITECTURE.md` starts with one **Paths and flags** table listing every folder, environment variable and\n    flag. Its casing is final: `Staff/`, `Company/`, `~/HQ/{worktrees,scratch,work,backups,releases}`, and\n","newText":"  - `ARCHITECTURE.md` starts with one **Paths and flags** table listing every folder, environment variable and\n    flag. Its casing is final: `Staff/`, `Company/`, `~/HQ/{repos,worktrees,scratch,work,backups,releases}`, and\n"},{"oldText":"- Worktrees:\n  - `~/HQ/worktrees/<goal>/<task>` on the branch `hq/<goal>/<task>`, made from the goal branch\n","newText":"- Worktrees:\n  - for a git workspace, each goal first gets an **HQ-owned clone** of the owner's repo at `~/HQ/repos/<goal>`\n    (`git clone --no-hardlinks`, with `core.hooksPath` set to an empty HQ folder, so the owner's git hooks never\n    run on agent commits). Nothing in the owner's `.git` is written until Merge. The sandbox write allowlist for\n    a run is exactly its worktree, that clone's `.git` and HQ's scratch folder; a spike item shows a commit works\n    with it;\n  - `~/HQ/worktrees/<goal>/<task>` on the branch `hq/<goal>/<task>`, made from the clone's goal branch\n"},{"oldText":"    every 5 min;\n  - before any migration runs, `hq.sqlite` is copied to `~/Library/Application Support/HQ/backups/`. If that\n","newText":"    every 5 min;\n  - before any migration runs, `hq.sqlite` is backed up with SQLite's online backup API (GRDB's\n    `backup(to:)`, never a plain file copy, which can miss the WAL) and the copy passes `PRAGMA integrity_check`. It goes to `~/Library/Application Support/HQ/backups/`. If that\n"},{"oldText":"  database, logs or role cards. Everything that's logged or shown in a bubble goes through one `Redactor`.\n","newText":"  database, logs or role cards. Everything that's logged or shown in a bubble goes through one `Redactor`.\n- **Engine robustness (eng review):**\n  - **Merge into the owner's repo:** after the Inbox approval, HQ fetches `hq/<goal>/main` from the clone into the\n    owner's repo and merges there. The Merge card first shows a preflight: a clean working tree, no rebase or\n    merge in progress, and how far ahead or behind `main` is. A dirty tree or an operation in progress refuses\n    the Merge with the reason. The owner's `main` changes only through this approved step;\n  - **Non-git copy-back:** content hashes are recorded at copy time. At Merge, a three-way check (the file at copy\n    time, the owner's current file, the goal's result) turns every file the owner changed into a conflict list on\n    the card, never a silent overwrite. Copies have limits (2 GB, 50,000 files) and skip `node_modules`, `.build`,\n    `DerivedData` and `.git`;\n  - **`touches[]`:** overlap is checked conservatively (literal path prefixes; anything ambiguous serialises).\n    After each task, its actual diff is compared with `touches[]`, and undeclared files go on the review notes;\n  - **Plan size and UI:** each plan has an explicit `ui: true|false` field, which decides the Design phase;\n  - **Concurrency slots:** every live `claude` process counts against the cap (CEO planning, work, Tech-lead\n    review, QA). The canary blocks new starts while it runs. A held `/decide` keeps its slot for at most the 30 s\n    hold, then the run ends and frees it;\n  - **Process groups:** each run is spawned in its own process group (`posix_spawn` with\n    `POSIX_SPAWN_SETPGROUP`). Its PGID is stored with the PID and start time. Stop, orphan cleanup and\n    **Emergency stop** use `killpg` (SIGINT, then SIGTERM after 5 s), so `npm test`, dev servers and watchers\n    started by an agent stop too. Emergency stop ends the running process groups as well as pausing and revoking\n    grants. Test: a fake child forks a grandchild, and both are gone before any resume;\n  - **Event volume:** the raw stream goes to a per-session log file, redacted before writing. Only coarse engine\n    events go into SQLite. UI observation is throttled to 200 ms. Raw session logs are deleted 30 days after their\n    goal is merged or discarded; coarse events are kept. The stream reader handles lines over 1 MB and UTF-8\n    split across reads;\n  - **Session identity:** the session ID from each run's init event is stored, not only the one HQ chose. If\n    `--resume` fails or the session isn't found, HQ starts one fresh run with a context summary, then shows a\n    card. Every resume prompt includes `git status` and a diff summary, and QA runs on resumed work regardless;\n  - **Clock and timeouts:** every sleep, timeout, backoff and watchdog takes an injected `Clock`. All durations\n    come from one `Timeouts` value (also passed to `hq-hook` in test builds). A lint rule bans `Task.sleep` and\n    `Date()` inside `HQEngine`. One real-duration test of each timeout runs only under a slow tag;\n  - **Paths:** every path goes through one `HQPaths` type, which traps in test builds when `HQ_DATA_ROOT` or\n    `HQ_WORK_ROOT` is unset. A suite-level check confirms the real `~/HQ` and\n    `~/Library/Application Support/HQ` are unchanged after the tests;\n  - **Orchestrator edges:** `HQOrchestrator` depends on narrow protocols (`WorkspaceProvider`, `DecisionGate`,\n    `UsageMeter`, `Clock`), so the kill and recovery tests run in-process with fakes;\n  - **Plan schema:** the Swift validator is authoritative. `plan.schema.json` is checked against it by a shared\n    corpus of valid and invalid plans, which must give the same JSON-path errors; a disagreement fails the test;\n  - **Kill tests:** the per-state recovery tests spawn `hq-engine-testhost`, wait for the state checkpoint it\n    prints, SIGKILL it and relaunch it on the same temporary roots;\n  - **Release isolation:** `DecisionInjector` lives in `HQTestSupport`. A dependency check fails the build if the\n    release app target links it; this replaces the symbol check.\n"},{"oldText":"- **Banners** (listener down, canary failed, store failed) show their code and a \"last checked\" time.\n- If the listener stops, HQ shows a banner, restarts it on a new port with new tokens, and pauses new starts\n  until it is back. Running sessions are already denied by `hq-hook`, so they end through the blocked-session\n  path with `Blocked(.hooks)`.\n","newText":"- **Banners** (listener down, canary failed, store failed) show their code and a \"last checked\" time.\n- If the listener stops, HQ shows a banner and pauses new starts until it is back. It restarts the listener as\n  \"Listener restart\" below says (same port and reloaded tokens first). Only sessions that lose the listener end\n  through the blocked-session path with `Blocked(.hooks)`.\n"},{"oldText":"  gate 1 Q8, and the owner sees the re-plan before M3 continues.\n","newText":"  gate 1 Q8, and the owner sees the re-plan before M3 continues.\n- **Listener and decision security (eng review):**\n  - **Agents can't reach the listener:** the per-run sandbox network policy denies the agent's Bash access to\n    loopback and the listener port. A deny-outright rule covers `curl`, `nc`, `python` and similar aimed at\n    127.0.0.1. Session tokens are never written to any file under a worktree. `/decide` accepts a call only when\n    the caller's process (checked with `LOCAL_PEERPID` or the connection's PID) is inside the session's stored\n    process group. [spike] Hooks run outside the Bash sandbox and can still reach the listener;\n  - **[spike]** PreToolUse hooks fire for tools already on `--allowedTools`. If they don't, those tools are\n    removed from the static list so every call goes through the hook (budget counting and Pause depend on it);\n  - **One decision owner:** a `DecisionEngine` actor in `HQApprovals` owns all decision state. It evaluates the\n    `/decide` order as a pure function over a snapshot, then commits atomically. Single-use grants are consumed in\n    one GRDB write transaction (`used_at IS NULL` compare-and-set). `HQListener` is transport only and never\n    imports the orchestrator. The held-`/decide` race test runs through this actor;\n  - **Grant matching:** commands are split with a POSIX shell lexer. A persistent grant matches only a simple\n    command: no `&&`, `;`, `|`, `$(…)`, backticks, env prefixes, or redirections outside the worktree. Anything\n    compound goes to the Inbox. Covered by a table-driven test corpus;\n  - **Listener restart (taste d5, provisional, gate 1 Q15):** HQ first rebinds the same 127.0.0.1 port and reloads\n    session tokens from the database, so running sessions keep working. Only if that fails does it take a new\n    port, and those sessions end through `Blocked(.hooks)` without using their automatic retries. The d5\n    alternative is a Unix domain socket at `$HQ_DATA_ROOT/run/hook.sock` (mode 0600), which needs no port but\n    changes the guardrail's \"127.0.0.1\" wording, so only the owner can choose it;\n  - **Notifications:** the Allow action is `.authenticationRequired`, so it can't be used from the lock screen,\n    and \"Always for this employee\" is never a notification action;\n  - **Redaction happens before writing:** the `Redactor` runs before anything reaches the events table, session\n    logs, the diagnostics bundle or a scenario export. Its patterns include HQ's own launch and session tokens;\n  - **Awaiting approval:** a deny class `awaiting-approval` says \"End your turn; you will be resumed if the owner\n    approves.\" The resume message then names the exact command that is now allowed;\n  - **Tolerant parsing:** an unknown permission or result event is never treated as success;\n  - **Finding the CLI:** the login-shell lookup runs `$SHELL -l -c` with a 3 s timeout, stdin from `/dev/null` and\n    a sentinel around the output. The result is cached until the Settings path or the CLI version changes.\n"},{"oldText":"- Usage comes from the `result` events: tokens, turns, duration, and equivalent cost.\n- Limit detection: one parser with fixtures, the reset time when it can be read, else a 15 min retry. Affected\n  employees are put to sleep.\n","newText":"- Usage comes from the `result` events: tokens, turns, duration, and equivalent cost.\n- Limit detection: one parser with fixtures, the reset time when it can be read, else a 15 min retry. Limits are\n  account-wide, so every employee using the same brain and model sleeps, on one shared wake timer.\n"},{"oldText":"  (Open in Xcode / VS Code / Cursor, shown only when installed; Show in Finder; Merge; Discard to the Trash;\n  rendered as Markdown with no HTML, scripts or remote images, and links open only on click),\n","newText":"  (Open in Xcode / VS Code / Cursor, shown only when installed; Show in Finder; Merge; Discard to the Trash;\n  rendered as Markdown with no HTML, scripts or remote images; links open only on click, and only `https` links\n  and `file` links under `~/HQ` are allowed),\n"}]} -->

<!-- autoplan-baseline-edits:dx {"sourceSha256":"be8129d7f569b55b23306859d00123ec71b02a7fee768b0cdcc6652da6058a4b","replacements":[{"oldText":"  hardened runtime, no sandbox.\n- `scripts/bootstrap`: Homebrew installs `xcodegen`, `swiftlint` and `swift-format`, then runs\n  `xcodegen generate`, installs the pre-commit hook, and resolves packages.\n- `scripts/doctor`: tool versions, `claude --version` and sign-in status (read only, no tokens), the gstack\n  version, the Xcode version, and disk space under `~/HQ`.\n- `scripts/reset`: moves the HQ data folders to the Trash, after confirming.\n","newText":"  hardened runtime, no sandbox.\n- `scripts/bootstrap`: runs `scripts/doctor --prereqs` first and stops if anything is missing. Then Homebrew\n  installs `xcodegen`, `swiftlint` and `swift-format`, and it runs `xcodegen generate`, installs the pre-commit\n  hook, and resolves packages. It is idempotent and safe to re-run. Each step prints `[n/5] <step>`. On failure,\n  it names the step that failed, the command that failed, and the command to re-run.\n- `scripts/doctor`: checks the macOS and Xcode 26 versions, Homebrew, the tool versions, the resolved path and\n  version of `claude` and its sign-in status (read only, no tokens), the gstack version, and free disk space\n  under `~/HQ`. Each missing prerequisite is printed with its install command. With `--prereqs`, it checks only\n  what bootstrap needs.\n- `scripts/reset`: prints the exact folders it will move to the Trash, then asks for confirmation. With `--yes`,\n  it skips the prompt. With no terminal and no `--yes`, it exits 2 with \"re-run with --yes\".\n"},{"oldText":"- `scripts/install`: this depends on gate 1, question 3. It is an addition to the brief's `scripts/` layout.\n","newText":"- `scripts/install`: this depends on gate 1, question 3. It is an addition to the brief's `scripts/` layout.\n- **Script contract** (bootstrap, doctor, reset, install, eval, record-fixtures): exit 0 on success, 1 on\n  failure, 2 on usage errors. Errors go to stderr as `HQ-<AREA>-<NNN>: what happened`, then a `Fix:` line and a\n  `Docs: docs/errors.md#<code>` line. `--help` is available on every script, and nothing prompts without a\n  terminal.\n- **Docs from day one:**\n  - `README.md` has copy-paste blocks for the prerequisites, `scripts/bootstrap`, `scripts/doctor`, build and\n    test, and (from M2/M3) running the demo goal;\n  - `ARCHITECTURE.md` starts with one **Paths and flags** table listing every folder, environment variable and\n    flag. Its casing is final: `Staff/`, `Company/`, `~/HQ/{worktrees,scratch,work,backups,releases}`, and\n    `~/Library/Application Support/HQ/{hq.sqlite,logs,backups}`;\n  - `docs/errors.md` is the error catalog, started with the first error path.\n- **Data-root override:** `HQ_DATA_ROOT` and `HQ_WORK_ROOT` replace `~/Library/Application Support/HQ` and\n  `~/HQ`. Every test uses temporary roots, and a guard test fails if any test touches the real paths. M4's eval\n  path refusal is built on the same mechanism.\n"},{"oldText":"- `LICENSES.md` started, listing GRDB (MIT) and swift-snapshot-testing (MIT).\n- Check: `xcodebuild -scheme HQ build test` is green, lint is clean, and the app launches.\n","newText":"- `LICENSES.md` started, listing GRDB (MIT) and swift-snapshot-testing (MIT).\n- Check: `xcodebuild -scheme HQ build test` is green, lint is clean, and the app launches. The time from\n  bootstrap to the app launching is measured once on this Mac, with warm Homebrew, and recorded in `docs/tthw.md`.\n"},{"oldText":"    A plan whose phases don't match its size is invalid.\n- Repair loop: up to 2 re-asks of the CEO, then the plan surfaces as a problem card.\n","newText":"    A plan whose phases don't match its size is invalid.\n- Repair loop: up to 2 re-asks of the CEO, then the plan surfaces as a problem card. Each re-ask lists every\n  error as `<json path>: <bad value>: <rule>; <valid example>`, for example `tasks[3].depends_on: \"t9\": unknown\n  task; valid ids: t1..t5`. The problem card shows the same list to the owner.\n- The plan schema is published as `Packages/HQEngine/Schemas/plan.schema.json`, with an annotated example plan.\n  The CEO prompt includes it, and a test checks that the example validates. Role cards get the same treatment:\n  a front-matter schema, one full example card, and validation at load time with errors per field.\n"},{"oldText":"    overwrite is first copied to `~/HQ/backups/<goal>/`, and the Inbox card lists the files before the owner\n    confirms;\n","newText":"    overwrite is first copied to `~/HQ/backups/<goal>/`, and the Inbox card lists the files before the owner\n    confirms. The copy is a transaction: a manifest is written first, and if the copy fails partway, the card\n    lists the files copied and not copied, and offers **Restore from backup** using the manifest. Retry is\n    allowed only after that is reconciled. A test injects a failure at file N;\n"},{"oldText":"  the task's owner with notes, up to 3 rounds, then the CEO decides or asks the owner (brief §4.5).\n- Merge: task branches go into the goal branch, conflicts are detected (and assigned or surfaced), and the\n  checks run again. Merges and worktree deletion are wrapped in the same guard /careful uses: nothing outside\n","newText":"  the task's owner with notes, up to 3 rounds, then the CEO decides or asks the owner (brief §4.5).\n- Merge: task branches go into the goal branch and the checks run again. A conflict only in files the task\n  declared in `touches[]` goes back once to that task's owner. Any other conflict becomes a card listing the\n  files, both branches and a suggested owner. Merges and worktree deletion are wrapped in the same guard /careful uses: nothing outside\n"},{"oldText":"    repair loop. Malformed or invalid JSON uses the repair loop;\n  - any `HQGit` error (disk full, bad ref, locked index) fails that task with the git message, redacted, on its\n    card. On recovery, a `.git/index.lock` inside an HQ worktree is removed only when no `git` process holds it;\n  - a database write failure shows a banner, and new starts pause until a write succeeds;\n  - before any migration runs, `hq.sqlite` is copied to `~/Library/Application Support/HQ/backups/`.\n","newText":"    repair loop. Malformed or invalid JSON uses the repair loop;\n  - any `HQGit` error (disk full, bad ref, locked index) fails that task. Its card shows the code, the git\n    command and exit code, and the redacted git message, with **Retry** (at most 2 times) and **Open worktree in\n    Finder**. On recovery, a `.git/index.lock` inside an HQ worktree is removed only when no `git` process holds it;\n  - a database write failure shows a banner with the SQLite result code, the free disk space, the database path\n    and **Open HQ data folder**. New starts pause. HQ probes for a successful write every 30 s, backing off to\n    every 5 min;\n  - before any migration runs, `hq.sqlite` is copied to `~/Library/Application Support/HQ/backups/`. If that\n    copy fails, the migration doesn't run. If the migration fails, the backup is restored, new starts stay\n    paused, and a banner names the failed migration version. Both paths have tests.\n- **Demo goal (the DX magical moment):** a bundled demo scenario on the FakeAdapter that runs in\n  `$HQ_WORK_ROOT/demo/`. It covers plan → work → an approval that really holds → QA fail then pass → Report, and\n  needs no `claude` and no quota. A test checks it reaches a Report.\n"},{"oldText":"  | Blocked, question unanswered | stays Blocked; the question card is still there |\n  | Blocked, safety hooks didn't load | stays Blocked with the error; the owner chooses Retry |\n  | Asleep on a usage limit, reset time stored | stays asleep; the wake timer is re-armed from the stored reset (or the 15 min retry) |\n","newText":"  | Blocked, question unanswered | stays Blocked; the question card is still there |\n  | Blocked, safety hooks didn't load | stays Blocked with the error; the owner chooses Retry (at most 2 automatic retries before that, then an Inbox card) |\n  | Asleep on a usage limit, reset time stored | stays asleep; the wake timer is re-armed from the stored reset, or the retry backoff (15, 30, then 60 min; after 4 tries an Inbox card) |\n"},{"oldText":"- **The spike comes first** (`Spikes/claude-headless/`, a throwaway). Its first step is the gstack network audit\n  and the per-run overrides (design doc → \"gstack's network calls\"), so no real gstack run happens before them. It must pass every [spike] item in\n","newText":"- **The spike comes first** (`Spikes/claude-headless/`, a throwaway). Its first step is the gstack network audit\n  and the per-run overrides (design doc → \"gstack's network calls\"), so no real gstack run happens before them.\n  It also records exactly what the CLI does when a PreToolUse hook times out under\n  `-p --permission-mode dontAsk --restricted`. It must pass every [spike] item in\n"},{"oldText":"- The SessionStart handshake has a 10 s watchdog.\n","newText":"- The SessionStart handshake has a 10 s watchdog.\n- **Hold and timeout bounds:** `/decide` holds for at most 30 s. `hq-hook` has a 2 s connect timeout and a 45 s\n  read timeout, and denies when either expires. The hook timeout in the per-run settings is 60 s, above both.\n  Anything longer than the hold goes through deny-and-end and the Blocked/resume path, never an open-ended hold.\n  Test: the listener accepts but never answers, and `hq-hook` denies within 45 s.\n- **Deny messages for agents:** each deny class has a fixed, tested template with its code, the reason and the\n  allowed alternative, plus \"do not retry this command\". The classes are deny-outright, outside the workspace,\n  network, no handshake, Pause, budget and Inbox denied. For example: `HQ-HOOK-004: writing outside your worktree\n  is not allowed. Write under <worktree>, or ask for access through the Inbox. Do not retry this command.`\n- **Crash or parse failure:** the card shows the session ID, the log path\n  (`~/Library/Application Support/HQ/logs/<session>.log`) and the last 20 redacted lines. **Copy diagnostics**\n  puts a redacted bundle (versions, `doctor` output, recent log lines) on the clipboard.\n- **Finding the CLI:** a GUI app gets a minimal PATH, so HQ resolves `claude` from the login shell\n  (`command -v claude`), then from the known install paths (`~/.local/bin`, `/opt/homebrew/bin`, npm global). A\n  Settings override wins. `doctor` and the Staff window show the resolved path and version.\n- **First-launch readiness sheet:** it runs the `doctor` checks and the CLI canary, and offers **Run demo goal**\n  first, so the first thing the owner does costs no quota. The time from clone to a finished demo Report is\n  measured once against the 5-minute target and recorded in `docs/tthw.md`. The owner's runbook starts here\n  (canary failures, the recovery table, Emergency stop, limit sleep, the lid).\n- **Banners** (listener down, canary failed, store failed) show their code and a \"last checked\" time.\n"},{"oldText":"    continues in tolerant parsing mode (unknown events show as the grey \"?\", and a banner says the version is\n    unrecorded). If any fails, new starts pause with a banner naming the failed check. `scripts/doctor --record`\n    re-records the fixtures for the new version in one command;\n","newText":"    continues in tolerant parsing mode (unknown events show as the grey \"?\", and a banner says the version is\n    unrecorded). If any fails, new starts pause with a banner naming the failed check. Its fix line says: stay on\n    the previous version (with the pin command), or wait; HQ runs the canary again on the next CLI update.\n    `scripts/record-fixtures --confirm` re-records the fixtures for a new version. It's separate from `doctor`,\n    prints its expected quota use first, writes only under `Tests/Fixtures/claude-<version>/`, and **refuses\n    unless the canary passed** for that version;\n  - **Fixture redaction:** every recorded fixture goes through the `Redactor` and a path normaliser (`$HOME`\n    becomes `~`, and the username becomes `<user>`). The pre-commit hook fails on key-shaped strings under\n    `Tests/Fixtures/`, and a test runs the `Redactor` over every fixture and expects no change;\n"},{"oldText":"  HQ keeps the orchestrator thin behind `AgentAdapter`, so a later swap touches one module.\n- **Kill switch from M3:** the menu bar's \"Stop everyone\" pauses every task (the Pause contract) and revokes\n  every grant, single-use and persistent, in one action. It is in the menu bar from M3, not only in M6.\n","newText":"  HQ keeps the orchestrator thin behind `AgentAdapter`, so a later swap touches one module.\n- **Kill switch from M3:** the menu bar's **Emergency stop** pauses every task (the Pause contract) and revokes\n  every grant, single-use and persistent, in one action. It is in the menu bar from M3, not only in M6. It's\n  distinct from **Pause everyone**, which only pauses and keeps grants. The README's controls table defines both.\n"},{"oldText":"  quick-question cards.\n- Memory: notes appended to `staff/<name>.notes.md` after each task, and per-workspace notes.\n","newText":"  quick-question cards.\n- Memory: notes appended to `Staff/<name>.notes.md` after each task, and per-workspace notes.\n"},{"oldText":"  get fixed before any office art. If the owner declines d3, M4 ends as the brief has it.\n- Eval set: `Evals/goals/*.json`, 20 goals across code, research, writing and mixed. A 5-goal smoke subset runs\n","newText":"  get fixed before any office art. If the owner declines d3, M4 ends as the brief has it.\n- Eval set: `Evals/goals/*.json`, run by `scripts/eval --smoke|--full --confirm-quota`, which prints the expected\n  quota first and writes results to `Evals/results/<date>/`. 20 goals across code, research, writing and mixed. A 5-goal smoke subset runs\n"},{"oldText":"- Day/night follows the clock. Pinch and scroll zoom. Reduce Motion is respected.\n","newText":"- Day/night follows the clock. Pinch and scroll zoom. Reduce Motion is respected.\n- The demo goal plays in the office, so the first-launch demo shows the characters working, waiting and\n  celebrating.\n"},{"oldText":"- Menu bar extra: the number working and the number of approvals waiting (as the icon badge and the title), the\n  Inbox list with Allow/Deny, Pause everyone, and Open HQ.\n","newText":"- Menu bar extra: the number working and the number of approvals waiting (as the icon badge and the title), the\n  Inbox list with Allow/Deny, Pause everyone, Emergency stop, and Open HQ.\n- **No override on purpose:** the CLI canary, the deny-outright class, `--restricted` mode, and the cap of 3\n  before gate 4 have no Settings override. The README says so.\n"},{"oldText":"  `~/HQ/releases/` for rollback.\n- README, ARCHITECTURE.md, STAFF.md, LICENSES.md and an owner's runbook.\n","newText":"  `~/HQ/releases/` for rollback.\n- README, ARCHITECTURE.md, STAFF.md, LICENSES.md, `docs/errors.md` and the owner's runbook are finished (all\n  started earlier: M1 and M3).\n"}]} -->

<!-- autoplan-baseline-edits:ceo {"sourceSha256":"254446b6cd4bf7262a69dd733c79c545a062ce3afd7b62f364350e757b924129","replacements":[{"oldText":"### M1: project skeleton\n- `project.yml` (XcodeGen): targets HQ (app), hq-hook (tool, embedded), HQTests, HQUITests. The local package is\n","newText":"### M1: project skeleton\n- `project.yml` (XcodeGen; whether the generated `HQ.xcodeproj` is committed depends on gate 1 Q2): targets HQ (app), hq-hook (tool, embedded), HQTests, HQUITests. The local package is\n"},{"oldText":"- `scripts/reset`: moves the HQ data folders to the Trash, after confirming.\n- `scripts/install`: this depends on gate 1, question 3.\n","newText":"- `scripts/reset`: moves the HQ data folders to the Trash, after confirming.\n- `scripts/install`: this depends on gate 1, question 3. It is an addition to the brief's `scripts/` layout.\n"},{"oldText":"- `.swiftlint.yml`, `.swift-format`, and a pre-commit hook running both on staged Swift files.\n- The app: an empty `NavigationSplitView` window, a `MenuBarExtra` with the status line \"Office is quiet\", and\n  standard menus.\n","newText":"- `.swiftlint.yml`, `.swift-format`, and a pre-commit hook running both on staged Swift files.\n- The app: an empty `NavigationSplitView` window, a `MenuBarExtra` with the status line \"Office is quiet\" (its\n  full contents come in M6), and standard menus.\n- **Spike placement (taste d2, provisional):** the `Spikes/claude-headless/` spike described in M3 runs at the\n  end of M1, before M2, so the FakeAdapter scenarios are written from real fixtures and M2 doesn't build on an\n  unproven contract. It uses only `~/HQ/work/` scratch folders and the existing subscription. If the owner\n  declines d2 at gate 1, it stays at the start of M3 as the brief has it.\n"},{"oldText":"  - tasks that touch overlapping paths are serialised;\n  - more than 8 tasks, or a real workspace, means the plan needs approval.\n","newText":"  - tasks that touch overlapping paths are serialised;\n  - more than 8 tasks, or a real workspace, means the plan needs approval;\n  - the size decides the phase path (brief §3):\n    - S runs one task with only `/plan-eng-review` and no Think phase;\n    - M runs every phase except Design when nothing has a UI;\n    - L runs every phase, and the plan always waits for **Approve plan**.\n\n    A plan whose phases don't match its size is invalid.\n"},{"oldText":"    `hq/<goal>/main`;\n  - non-git folders get a git repo in `~/HQ/scratch/<goal>/repo` (a copy), never inside the owner's folder.\n","newText":"    `hq/<goal>/main`;\n  - non-git folders (taste d4 at gate 1; this is the provisional default) get a git repo in\n    `~/HQ/scratch/<goal>/repo` (a copy), never inside the owner's folder. The d4 alternative is to `git init` the\n    owner's folder in place after an Inbox approval, and then use the normal worktree path.\n    With the scratch copy, **Merge** copies the goal branch's changed files back into the owner's folder. Every file it would\n    overwrite is first copied to `~/HQ/backups/<goal>/`, and the Inbox card lists the files before the owner\n    confirms;\n  - a goal with no workspace works in `~/HQ/work/<goal>/` (a fresh git repo). There, Merge only marks the goal\n    done, and the folder stays in place.\n"},{"oldText":"- The review loop: the Tech lead reviews code tasks, then QA checks against `done_when`. A failure goes back to\n  the task's owner with notes, up to 3 rounds, then the CEO decides.\n","newText":"- The review loop: the Tech lead reviews code tasks, then QA checks against `done_when`. A failure goes back to\n  the task's owner with notes, up to 3 rounds, then the CEO decides or asks the owner (brief §4.5).\n"},{"oldText":"- Merge: task branches go into the goal branch, conflicts are detected (and assigned or surfaced), and the\n  checks run again.\n","newText":"- Merge: task branches go into the goal branch, conflicts are detected (and assigned or surfaced), and the\n  checks run again. Merges and worktree deletion are wrapped in the same guard /careful uses: nothing outside\n  `~/HQ/` is touched, and a dry run is logged first. Worktrees and branches are removed only after the owner's\n  Merge or Discard. Discard moves them to the Trash.\n"},{"oldText":"  questions, usage and settings.\n- Recovery: on launch, tasks that were Working get `--resume` with their stored session ID. Tasks that were\n  Blocked stay blocked.\n","newText":"  questions, usage and settings.\n- **Failure handling (CEO review, Sections 1–2)**, each with a unit test on the fake adapter:\n  - a CEO plan that is a refusal, or empty, goes straight to a problem card showing the reply, not into the\n    repair loop. Malformed or invalid JSON uses the repair loop;\n  - any `HQGit` error (disk full, bad ref, locked index) fails that task with the git message, redacted, on its\n    card. On recovery, a `.git/index.lock` inside an HQ worktree is removed only when no `git` process holds it;\n  - a database write failure shows a banner, and new starts pause until a write succeeds;\n  - before any migration runs, `hq.sqlite` is copied to `~/Library/Application Support/HQ/backups/`.\n- Process bookkeeping: each `claude` child's PID and start time is stored in `sessions` before its first event.\n  On relaunch, HQ first finds any surviving child with a matching PID and start time, sends SIGINT and then\n  SIGTERM, and waits for it to exit. Only then does it resume, so two processes never share one session.\n- Recovery on launch, one rule per stored state:\n\n  | Stored state | On relaunch |\n  |---|---|\n  | Planned | stays Planned; the scheduler picks it up |\n  | Working | `--resume <session>` with \"HQ restarted; continue where you left off.\" |\n  | InReview | the review or QA run is resumed the same way |\n  | Paused | stays Paused |\n  | Blocked, approval unanswered | stays Blocked; the Inbox card is still there |\n  | Blocked, question unanswered | stays Blocked; the question card is still there |\n  | Blocked, safety hooks didn't load | stays Blocked with the error; the owner chooses Retry |\n  | Asleep on a usage limit, reset time stored | stays asleep; the wake timer is re-armed from the stored reset (or the 15 min retry) |\n  | Goal paused by its budget (E3) | stays paused; the budget card is still there |\n  | New starts paused by the quota reserve (E8) | stays paused until the window resets or the owner resumes |\n  | Task `Blocked(.budget)` (E3) | stays Blocked; when the owner picks Raise budget, it resumes through the resume contract |\n  | Blocked, approval answered while HQ was closed | impossible: answers come only from the app's UI |\n  | Allow grant written but not yet used | the resume contract runs now; the grant keeps its original 30-min expiry |\n  | Done / Failed | unchanged |\n\n  Each row has a test that kills the process at that state. The test also leaves an orphaned fake child running,\n  and checks that it is stopped before the resume.\n"},{"oldText":"- `FakeAdapter`: scripted event timelines loaded from JSON scenarios (happy, qa-fail-then-pass,\n  needs-approval, question, rate-limit, crash), with a deterministic clock.\n- Goal replay (CEO E1): export a goal's ordered events as a FakeAdapter scenario. Replaying it reproduces the\n  same task state sequence.\n- Per-goal usage budget (CEO E3, taste d1): an optional maximum on turns or tokens. When it's crossed, new task\n  starts pause and an Inbox card appears. Off by default.\n","newText":"- `FakeAdapter`: scripted event timelines loaded from JSON scenarios (happy, qa-fail-then-pass,\n  needs-approval, question, rate-limit, crash), with a deterministic clock. With d2 accepted, each scenario is\n  derived from a recorded spike fixture, and a test checks every scenario event type exists in the fixtures.\n- Goal replay (CEO E1, see \"Accepted CEO obligations\" at the end of this plan): in M2 it replays the task state\n  sequences; in M5 it drives the office in snapshot tests. The release-build replay viewer is deferred to after\n  M8 (TODOS.md).\n- Per-goal usage budget (CEO E3, **provisional: built only if the owner accepts taste d1 at gate 1**): the\n  counting and the pause on the fake adapter in M2, the hook deny in M3, and its UI in M6. See \"Accepted CEO\n  obligations\".\n- Secrets (API keys and similar, if any are ever approved at gate 2) go in the macOS Keychain, never in the\n  database, logs or role cards. Everything that's logged or shown in a bubble goes through one `Redactor`.\n"},{"oldText":"### M3: the Claude Code adapter and hooks\n- **The spike comes first** (`Spikes/claude-headless/`, a throwaway). It must pass every [spike] item in\n","newText":"### M3: the Claude Code adapter and hooks\n- **The spike comes first** (`Spikes/claude-headless/`, a throwaway). Its first step is the gstack network audit\n  and the per-run overrides (design doc → \"gstack's network calls\"), so no real gstack run happens before them. It must pass every [spike] item in\n"},{"oldText":"  - `--permission-mode dontAsk`, `--strict-mcp-config`, `--append-system-prompt <role card + handbook>`;\n  - `--settings <json>` with the hooks and the sandbox;\n","newText":"  - `--permission-mode dontAsk`, `--strict-mcp-config`, `--append-system-prompt <role card + handbook>`;\n  - hooks and sandbox delivered through a `HookInstaller` protocol with two implementations: per-run `--settings`\n    JSON (proposed) and the brief's worktree `.claude/settings.local.json` plus `info/exclude` (brief §4). The\n    choice is gate 1, Q6. Note that the brief's way doesn't load under `--restricted`, so choosing it means giving\n    up restricted mode and accepting the gate 1 Q8 contingency;\n"},{"oldText":"  - `--resume <uuid>` for continuations.\n- It parses the stream line by line, pinned to a version with fixtures. Stopping uses SIGINT, then SIGTERM.\n","newText":"  - `--resume <uuid>` for continuations.\n- It parses the stream line by line against per-version fixtures; a version without fixtures goes through the\n  CLI canary below. Stopping uses SIGINT, then SIGTERM.\n"},{"oldText":"- The SessionStart handshake has a 10 s watchdog.\n- The approval round trip, resume contract, question path and Pause follow the contract exactly.\n","newText":"- The SessionStart handshake has a 10 s watchdog.\n- If the listener stops, HQ shows a banner, restarts it on a new port with new tokens, and pauses new starts\n  until it is back. Running sessions are already denied by `hq-hook`, so they end through the blocked-session\n  path with `Blocked(.hooks)`.\n- A held `/decide` re-checks Pause, the kill switch and the budget just before it answers Allow. If any has\n  changed, it answers deny instead. The quota reserve is not re-checked here, because it only stops new starts\n  and lets running tasks finish their turn.\n- Every decision event records the step and rule that decided it (for example `grant:persistent#12` or\n  `bash-table:deny-outright`). The Report and the inspector show it.\n- If notification permission is denied, approvals stay in the Inbox and menu bar, and Settings shows that\n  notifications are off.\n- The approval round trip, resume contract, question path and Pause follow the contract exactly. **M3 acceptance\n  tests**, one each, on the fixtures:\n  - **CLI version canary** (replaces a hard pin): on any `claude` version without fixtures, HQ runs a short\n    self-test in a scratch folder before new starts: handshake arrives, a hook deny is honoured, the sandbox\n    blocks a write outside the worktree, and `--restricted` still refuses `bypassPermissions`. If all pass, work\n    continues in tolerant parsing mode (unknown events show as the grey \"?\", and a banner says the version is\n    unrecorded). If any fails, new starts pause with a banner naming the failed check. `scripts/doctor --record`\n    re-records the fixtures for the new version in one command;\n  - a PreToolUse payload that can't be parsed is denied;\n  - `/decide` denies until the SessionStart handshake arrives;\n  - a single-use grant is used once, expires after 30 min, and the Report notes \"granted but unused\";\n  - `/event` and `/decide` from an unknown session, or with a wrong token, are rejected;\n  - Pause denies new tool calls while it is pending;\n  - every [spike] item becomes a regression test.\n- **\"Always for this employee\"** creates a persistent grant keyed by (employee, tool, normalised pattern), for\n  example `Bash(npm run lint)`.\n  - It works only through the hook, so it never goes on the static `--allowedTools` list.\n  - It is listed, and can be revoked, in the Staff window.\n  - It is never available for the hook's \"deny outright\" class, or for paths outside the outside-path table.\n- **Per-run network grants**: an Inbox card type \"Allow network: <domain> for this run\" (for example the npm\n  registry for an approved install). It adds the domain to that run's sandbox allowlist only, and never persists.\n  Acceptance test: a run with a granted domain reaches it, and the next run doesn't.\n- **Lean-on-the-CLI audit** (part of the spike): for each subsystem (worktrees, review/QA loop, hook transport,\n  sub-tasks), record whether a first-party `claude` feature can replace HQ code, in the Decision Audit Trail.\n  HQ keeps the orchestrator thin behind `AgentAdapter`, so a later swap touches one module.\n- **Kill switch from M3:** the menu bar's \"Stop everyone\" pauses every task (the Pause contract) and revokes\n  every grant, single-use and persistent, in one action. It is in the menu bar from M3, not only in M6.\n- **Notification answered while HQ isn't running:** the Allow/Deny action launches HQ and goes through the same\n  approval entry point as the Inbox; a UI test covers it.\n- **If the spike fails** on P7 (sandbox) or P8 (permission-prompt tool), M3 stops. The plan is re-written around\n  gate 1 Q8, and the owner sees the re-plan before M3 continues.\n"},{"oldText":"- Memory: notes appended to `staff/<name>.notes.md` after each task, and per-workspace notes.\n- Eval set: `Evals/goals/*.json`, 20 goals across code, research, writing and mixed. A scorer covers plan\n","newText":"- Memory: notes appended to `staff/<name>.notes.md` after each task, and per-workspace notes.\n- Any change to the CEO prompts or the role cards offers the 5-goal smoke eval before it's committed. The owner\n  can skip it, because it uses quota.\n- **🛑 Gate 3** comes before the first run in one of the owner's existing project folders. The M4 eval and the\n  live tests use only `~/HQ/work/` scratch goals. This is enforced, not a convention: `HQGit` refuses any\n  workspace outside `~/HQ/` while an `evalMode` or live-test flag is set, with a unit test.\n- **Trial run (taste d3, provisional):** M4 ends with a deliberately plain SwiftUI list: an Inbox with Allow/Deny,\n  a Report view and Merge. The owner runs 5 real scratch goals through it before M5. The bar: at least 4 of 5\n  reach a Report the owner would merge, with no guardrail bypassed. If it misses, the CEO prompts and role cards\n  get fixed before any office art. If the owner declines d3, M4 ends as the brief has it.\n- Eval set: `Evals/goals/*.json`, 20 goals across code, research, writing and mixed. A 5-goal smoke subset runs\n  first; the full 20 run only when plan quality is the open question. A scorer covers plan\n"},{"oldText":"- Day/night follows the clock. Pinch and scroll zoom. Reduce Motion is respected.\n- Check: snapshot tests for each state, an XCUITest that runs a fake goal and asserts the character state\n  sequence, and Instruments at 60 fps with 10 employees.\n","newText":"- Day/night follows the clock. Pinch and scroll zoom. Reduce Motion is respected.\n- Office replay (CEO E1, second half): a recorded goal drives the office scene in a snapshot test, through the\n  same `EngineEvent` → state mapping. The owner-facing read-only viewer is deferred to after M8 (TODOS.md).\n- Check:\n  - snapshot tests for each state;\n  - an XCUITest that runs a fake goal and asserts the character state sequence;\n  - Instruments: 60 fps with 10 employees, and under 1% CPU at idle with the window open and the office still.\n"},{"oldText":"### M6: every panel and day-to-day use\n- Task board (five columns), Inbox (Allow once / Always for this employee / Deny, and question cards), Reports\n  (Open in Xcode / VS Code / Cursor, shown only when installed; Show in Finder; Merge; Discard to the Trash),\n","newText":"### M6: every panel and day-to-day use\n- **Employee inspector**, opened by clicking a character or pressing ⌘1–⌘9: the current task, the live log\n  (redacted), files changed, a chat box (`send(_:)`, which resumes the session with the owner's message), and\n  Pause / Stop.\n- Task board (five columns, and **Approve plan** on plans that wait for approval; Paused tasks show in Working\n  with a pause badge, and Failed tasks show in Blocked with a red badge), Inbox (Allow once / Always for this employee / Deny, and question cards), Reports\n  (Open in Xcode / VS Code / Cursor, shown only when installed; Show in Finder; Merge; Discard to the Trash;\n  rendered as Markdown with no HTML, scripts or remote images, and links open only on click),\n"},{"oldText":"  Usage, Staff window (hire, edit, fire, CLI detection, gstack version), Settings (concurrency cap, night shift,\n  sounds, editor), and the handbook editor.\n- Morning digest (CEO E2): one notification per night shift summarising the Reports ready and the approvals\n  waiting. None if nothing happened.\n","newText":"  Usage, Staff window (hire, edit, fire, CLI detection, gstack version), Settings (concurrency cap, night shift,\n  sounds, editor), and the handbook editor. The concurrency-cap setting tops out at 3 until **🛑 gate 4**.\n- Menu bar extra: the number working and the number of approvals waiting (as the icon badge and the title), the\n  Inbox list with Allow/Deny, Pause everyone, and Open HQ.\n- Morning digest (CEO E2, see \"Accepted CEO obligations\"): one notification after each unattended period, with or\n  without the night shift.\n- **Quota reserve (CEO E8):** see \"Accepted CEO obligations\". Its setting lives in Settings → Usage.\n"},{"oldText":"- Keep-awake: an IOKit power assertion held while any task is Working, released when the office is idle.\n","newText":"- Keep-awake: an IOKit power assertion held while any task is Working, released when the office is idle.\n  Known limit: closing the lid without an external display still sleeps the Mac, and no power assertion stops\n  that. This goes in the runbook, along with a recover-on-wake test (tasks resume, using the recovery table).\n- Check: idle CPU stays under 1% with every window open, measured in Instruments.\n"},{"oldText":"- An optional `SMAppService` Login Item (gate 5).\n- Sparkle or `scripts/install`, as gate 1 decides.\n","newText":"- An optional `SMAppService` Login Item (gate 5).\n- Sparkle or `scripts/install`, as gate 1 decides. Either way, an update never replaces the app while a task is\n  Working; it offers Pause everyone first. With `scripts/install`, the previous build is kept in\n  `~/HQ/releases/` for rollback.\n"},{"oldText":"### After every milestone\n- /review, then `xcodebuild test`, lint, and /build-check.\n","newText":"### After every milestone\n- /review, then `xcodebuild test`, lint, and /build-check. The installed gstack (1.104) has no `/verify` skill;\n  /build-check does its job of running the checks until green.\n"},{"oldText":"- After M5 and M6, also /design-review and Instruments.\n\n","newText":"- After M5 and M6, also /design-review and Instruments.\n\n### Accepted CEO obligations\nBinding requirements from the CEO review; /autoplan keeps the block below in step with the Review record.\n"}]} -->

### CEO review: Step 0 (via /autoplan, 2026-12-19)

**System audit.** It's a greenfield repo with 2 commits (`f10cc5a`, `930126c`), no stashes, no TODOS.md and no
code. Inputs are `HQ-BUILD-PROMPT.md`, `docs/design-doc.md` and `docs/designs/hq.md`. There are no prior
reviews, decisions or CEO plans. One learning is loaded and applied: *claude-restricted-mode* (confidence 9/10,
2026-12-19), which shapes the containment design. The host is the same class of machine
as the brief's "60 fps on a 16 GB Mac" target.

**Taste calibration.** There is no code yet, so the reference patterns come from the design doc:
- worth copying: the fail-closed table in "Approval and safety contract" and the version-pinned fixtures;
- to avoid: event heuristics that guess state from timers. Pixel-office projects in the landscape check
  self-report misfires from exactly this.

**Landscape (WebSearch, generic terms only).**
- Layer 1: parallel agents in per-task git worktrees with diff review is now the standard pattern. Orca,
  Parallel Code, Maestro, FleetCode, Emdash, Ateam and VibeTree all ship it.
- Layer 2: pixel-office status displays for Claude Code are common too (Claude Office Visualizer, PixelFloor,
  Star Office UI, PixelHQ). At least one admits its status detection "is based on heuristics … and often
  misfires".
- Layer 3: worktrees and pixel art aren't what sets HQ apart, because both are commodities now. What does is
  (1) a truthful office driven by hook events, (2) approvals that really block, with a permission ceiling per
  employee, and (3) a planner plus review/QA loop that hands back a mergeable Report.

  **EUREKA:** spend the effort on the trust layer, not the art. This confirms the design doc's engine-first
  order.

**0A. Premise challenge.** The real problem is managing parallel agent work safely and unattended. The plan
solves it directly (orchestrator, worktrees, approvals), not through a proxy. Doing nothing costs manual
multi-tab coordination and no overnight work.

| Premise | Claim | Receipt | Verdict |
|---|---|---|---|
| P1 | The engine comes first and is useful with grey boxes | docs/designs/hq.md:39 | accepted |
| P2 | The fake adapter is part of the product | docs/designs/hq.md:41 | accepted |
| P3 | Approvals hold, then deny-and-end, then resume | docs/designs/hq.md:43 | accepted; `defer` goes to gate 1, Q7 |
| P4 | Worktrees live outside the owner's project | docs/designs/hq.md:47 | accepted |
| P5 | CLI formats are unstable, so pin a version and keep fixtures | docs/designs/hq.md:49 | accepted |
| P6 | `--session-id`, `--settings`, `--restricted`, `dontAsk` exist | `claude --help` (2.1.353) | verified |
| P7 | Claude Code's Bash sandbox (Seatbelt) can be set per run through `--settings` and works in `-p --restricted` | none (not in `--help`) | **unverified**: an M3 spike item |
| P8 | `--permission-prompt-tool` is a usable flag | it appears only inside the `--permission-prompts` description, not as a listed flag | **unverified**: an M3 spike item, design (b) only |
| P9 | Running 3 subscription sessions in parallel stays within personal-use terms and practical limits | the brief §8 (personal use) | **unverified** (usage limits are only partly known); the cap of 3 and the limit parser mitigate it |
| P10 | Building beats adopting an OSS orchestrator (Orca and others) | the landscape above; brief §1 | accepted. None of the products found offers blocking approvals plus a permission ceiling per employee, and the owner asked for a native Swift app. Recorded as context, not a challenge. |

unverified=3

**0B. Existing code.** Nothing exists in the repo. The pieces reused from platforms and libraries:

| Need | Reused |
|---|---|
| Database | GRDB |
| UI | SwiftUI and AppKit |
| Office rendering | SpriteKit and GameplayKit |
| Listener and logging | Network.framework and os.Logger |
| Git work | the `git` CLI |
| Agent containment | Claude Code's own `--restricted`, `dontAsk` and sandbox modes, rather than a containment layer of HQ's own |
| Review process | gstack skills, used by the employees |

Nothing is rebuilt.

**0C. Dream state.**
```
  CURRENT STATE                    THIS PLAN (M0–M8)                      12-MONTH IDEAL
  one claude session per tab, ---> a native office: CEO plans, 9 ---> goals run overnight; approvals on the
  manual splitting/merging,        employees in restricted worktrees,     phone; the CEO learns the owner's
  nothing overnight                blocking approvals, a mergeable        taste from past answers; replay of
                                   Report, survives restarts              any past goal; several brains, picked
                                                                          per role by cost and quality
```
The plan moves straight toward the ideal. The phone companion and multi-brain routing are already
milestones (M7, and M8 optional).

**0D.** No new approach decision was needed. Approach B (engine-first) was settled at /office-hours.

**0E. Mode.** SELECTIVE EXPANSION (fixed by the /autoplan override). It is greenfield, but the scope is already
fully specified by the brief, so the review hardens it and cherry-picks small additions instead of re-imagining
it.

**0F/0G. Cherry-picks.** Each was auto-decided under /autoplan's principles.

| # | Proposal | Effort | Decision | Reasoning |
|---|----------|--------|----------|-----------|
| E1 | **Goal replay**: export any goal's append-only event log as a FakeAdapter scenario, to replay it in the office and use it as a regression fixture | S | ACCEPTED (P2: in blast radius, under 1 day) | It reuses the events table and the scenario format. Real runs become test fixtures for free, and the M4 eval gets reproducible traces. |
| E2 | **Morning digest**: when the night shift ends, or the first time the Mac wakes after queued work, one notification: "Report ready · 2 approvals waited overnight" | S | ACCEPTED (P2) | The design doc's "great" scenario (§4) states it, but the plan didn't. It reuses the notifications from M3. |
| E3 | **Per-goal usage budget**: an optional cap on turns or tokens per goal; the CEO pauses the goal and asks when it is hit | S | ACCEPTED, **TASTE** (d1) | Protects subscription quota from a runaway re-plan loop. It adds a setting and a card, which is a product taste call. |
| E4 | iPhone companion for the Inbox and Reports | L | DEFERRED (already in the brief as optional M8; needs Tailscale at gate 2) | outside the blast radius |
| E5 | `hq` command-line tool (start a goal or list the Inbox from the terminal) | M | DEFERRED → TODOS.md | a new target outside the blast radius; DX nicety |
| E6 | Delight scan: (a) click a desk to open its worktree in Finder; (b) the coffee machine shows the queued-task count; (c) hover an employee to see their last 3 notes; (d) a celebration when a goal merges; (e) Quick Look on Reports; (f) the "office closes" summary at the end of the night shift | S each | DEFERRED to /plan-design-review (M0 step 4) as design inputs, listed in TODOS.md | these are UI detail calls; the design review owns them |
| E7 | Learning the owner's taste: the CEO reads past Inbox answers to pre-fill recommendations | M | DEFERRED → TODOS.md | needs real answer history first (after M6) |

**0I. Temporal interrogation (M2/M3, the riskiest part).**
```
  HOUR 1 (foundations):   plan JSON schema and its version field; GRDB migration v1; the task state enum is
                          closed, and impossible transitions are rejected in one place
  HOUR 2-3 (core logic):  the task-graph scheduler under a cap, with cancellation; the worktree naming and
                          cleanup rules; merging when two tasks touched the same file
  HOUR 4-5 (integration): stream-json lines that are partial or interleaved; a hook POST arriving before the
                          stream says the session started (fixed by the SessionStart handshake); SIGINT while a
                          tool call is mid-write
  HOUR 6+ (polish/tests): deterministic clocks in the fake adapter; Swift 6 Sendable friction across GRDB
                          observation and SpriteKit (main actor); snapshot flakiness from fonts and Retina scale
```
Effort: human ~3–4 weeks for M2+M3 / CC+gstack ~1–2 days. Feasibility blockers: P7 (sandbox), resolved by the M3
spike, with gate 1 Q8 as the contingency.

#### Accepted CEO obligations

<!-- autoplan-accepted:ceo -->
- E1 Goal replay: `HQOrchestrator` exports a goal as a scenario JSON file with two tracks:
  - `adapter_events`: the existing FakeAdapter timeline, per task. Real events are converted by one
    `ScenarioExporter.map(_ engineEvent:)`, which keeps the event type, the task, the tool name and the redacted
    summary. Unknown events become `.unknown` (the "?" state). Timestamps become offsets from the goal start
    (in ms), which the deterministic clock replays;
  - `owner_decisions`: the approvals, answers, Approve plan, merges and discards, each with its sequence number.

  Text fields go through the same `Redactor` as the logs. On replay, a **test-only `DecisionInjector`** applies
  `owner_decisions` at their sequence points through the same entry points the UI calls (state reproduction,
  for tests only). An owner-facing replay viewer is deferred to after M8 (TODOS.md). The injector is compiled only into
  test and preview builds, so the release app still takes answers only from its UI. Under the deterministic
  clock, replay must reproduce **each task's** state sequence and the goal's final state. Interleaving across
  tasks isn't compared, because the scheduler under the cap may order things differently.

  M2 is verified by a round-trip unit test (export, then replay, with equal sequences per task), a redaction test,
  and a test that the injector symbol is absent from the release build. M5 adds an office replay snapshot test.
  If taste d2 is accepted, scenarios come from recorded spike fixtures.
- E2 Morning digest: one notification after each **unattended period**: at least 60 min with no owner input in
  HQ, during which something happened, meaning any of:
  - a Report finished;
  - an approval or question waited;
  - a task Failed or was Blocked;
  - an employee slept on a usage limit.

  Answering a notification's Allow/Deny counts as owner input, so it ends the period. It fires on the first sign
  the owner is back, or when the night shift ends. Signs come from a `PresenceSource`
  protocol: the real one uses the screen-unlock distributed notification and app activation, and tests use a
  fake. At most one digest per period, and none if nothing happened.

  **Scope note:** the design doc's "lid closed on the charger" scenario works only with the lid open or an
  external display connected, because a closed lid sleeps the Mac (see M6). With the lid closed, the digest
  instead fires on wake and reports that the work paused while the Mac slept. This goes to the owner at gate 1,
  Q10.

  Verified by unit tests on the builder (nothing happened, approvals only, Reports and approvals, failures and
  limit sleeps) and on the trigger with a fake `PresenceSource` (fires exactly once; works with the night shift
  off).
- E3 Per-goal usage budget (**provisional, taste d1 = gate 1 Q9, built only if the owner accepts it**). It is
  off by default.
  - **Setting it:** the New Goal sheet, and the goal's header on the Task board. Two independent optional
    limits: tool calls and tokens.
  - **Counting:** tool calls are counted by HQ's own `/decide` handling, only for authenticated live sessions,
    and **never from `/event`** (which can be forged and never changes state). In M2 the FakeAdapter's
    tool-start events stand in. Tokens come from the `result` events between runs, plus the per-run bound
    below.
  - **Order in `/decide`:**
    1. the handshake check;
    2. unparseable means deny;
    3. Pause;
    4. deny-outright;
    5. **budget**;
    6. single-use and persistent grants;
    7. the role's rules;
    8. otherwise the Inbox.

    `AskUserQuestion` always takes the question path after step 5.
  - **Goal versus task state:** the goal is `budgetPaused` (no new starts). The task whose run was ended is
    `Blocked(.budget)`. Other running tasks of that goal finish their current tool call and are ended the same
    way.
  - **Undercounting:** if a run ended with its hooks dead, or with no handshake, the tool-call count is marked
    **incomplete** on the card and in the Report.
  - **Per-run token bound:** the run is ended mid-way when the stream's per-message `usage` totals cross the
    remaining token budget. If the M3 fixtures show the stream carries no per-message usage, it uses
    `--max-budget-usd` with the remaining budget's equivalent cost as a ceiling instead. That flag is only a cap and never
    buys anything; the spike checks that it works on the subscription, and drops this fallback if it doesn't. Either way, one run can no longer overshoot without bound.
  - **When a limit is crossed:**
    - the hook denies with "Goal budget reached. End your turn.";
    - HQ ends the run through the shared blocked-session path, which records `Blocked(reason: .budget)`
      (reasons: approval, question, budget, hooks);
    - new task starts pause;
    - an Inbox card offers **Raise budget**, which resumes with "The owner raised this goal's budget to N.
      Continue.", or **Stop goal**, which stops the tasks and keeps the worktrees until Merge or Discard.
  - **Verified by:**
    - M2 fake-adapter tests: each limit crossed, then starts pause and the card appears; Raise resumes; Stop
      keeps the worktrees. The UI (the New Goal sheet field and the Task board header) is M6, tested with an
      XCUITest;
    - an M3 fixture test: the hook deny comes from `/decide`, and a forged `/event` flood doesn't move the
      count.
- E8 Quota reserve (from the independent CEO review): the owner's own Claude use comes first. **On by default.**
  - HQ stops **new** task starts, and lets the running ones finish their turn, when either happens:
    - the first usage-limit warning or limit event of the current window arrives, if the spike shows the stream
      carries one;
    - HQ's own `result` token total for the current night shift, or the rolling 5 hours, passes a ceiling set in
      Settings → Usage. The default is calibrated from the spike's observed usage and shown to the owner at
      gate 1, never guessed.
  - The morning digest and each Report show the usage consumed.
  - Verified by fake-adapter tests (a limit warning pauses starts; the ceiling pauses starts; running tasks
    aren't killed; the digest shows usage) and a recovery row (the reserve pause survives a relaunch).
- CLI version canary: replaces the hard pause on unknown versions (M3). Verified by fixture tests: a version
  without fixtures runs the canary; all checks pass → tolerant mode with a banner; any check fails → starts
  pause with the failed check named.
- Kill switch from M3, `HQGit` eval-path refusal (M4), notification-launch approvals (M3) and the 5-goal smoke
  eval subset (M4), each with the test stated in its milestone.
- Taste decisions for gate 1, adopted provisionally and each reversible there: d2 (spike before M2), d3 (trial
  run after M4), d4 (non-git folders: scratch copy, or `git init` in place after approval). The plan works
  either way: declining d2 or d3 restores the brief's order, and declining d4 keeps the scratch copy.
- CEO review Sections 1–10 fixes:
  - the failure handling in M2 (refusal or empty plan → problem card; git errors on the card; stale
    `index.lock`; database write failure; backup before migration);
  - the listener-down banner and restart (M3);
  - a held `/decide` re-checks Pause, the kill switch and the budget before Allow (M3);
  - decision provenance on every decision event (M3);
  - notifications denied → Inbox only (M3);
  - smoke eval offered on prompt or role-card changes (M4);
  - safe Markdown in Reports (M6);
  - no update while Working, and the previous build kept (M8).

  Each is verified by the test named in its milestone. The race test for the held `/decide`: hold a request,
  press Pause, release the owner's Allow, and assert deny.
- P7 and P8 stay [spike] items. The M3 spike confirms the sandbox settings keys work under `-p --restricted` and
  confirms `--permission-prompt-tool` before design (b) is chosen. If either fails, M3 is re-planned around gate 1
  Q8 before going further.
- Spec-review fixes (round 1, all accepted):
  - the employee inspector (M6);
  - 🛑 gate 3 (M4);
  - the concurrency cap tops out at 3 until gate 4 (M6);
  - the full menu bar extra (M6);
  - the M3 acceptance tests (version gate, unparseable deny, handshake deny, grants, tokens, Pause);
  - the recovery state table, with a kill test per state (M2);
  - idle CPU under 1% (M5/M6);
  - size-driven phase paths and Approve plan (M2/M6);
  - `HookInstaller` with both hook-delivery methods, chosen at gate 1 Q6 (M3);
  - the definition of "Always for this employee" (M3);
  - Merge for non-git folders and the no-workspace location (M2);
  - the lid-closed limit and the recover-on-wake test (M6).
- Spec-review fixes (round 2, all accepted):
  - orphaned processes are killed before resume, using stored PIDs (M2);
  - recovery rows for questions, hooks that didn't load, limit sleep and budget pause (M2);
  - E3 counts only from `/decide` (M2/M3);
  - E2 gets a scope note for the lid case and the broader definition of "happened";
  - E1 gets an owner-decision track with a test-only injector and per-task comparison;
  - the network audit is the spike's first step;
  - "or asks the owner" after 3 rounds;
  - the merge/delete guard and Trash on Discard;
  - Keychain and `Redactor`.

  The owner can veto E1 and E2, and decides E3, at gate 1 (Q9, Q10).
- Spec-review fixes (round 3, applied at the cap and verified against the text):
  - a release-build read-only replay viewer (M5), later deferred to after M8 by the independent CEO review;
  - the "Accepted CEO obligations" heading;
  - a `Blocked(.budget)` recovery row;
  - notification actions count as owner input;
  - `/verify` mapped to /build-check;
  - per-run network grant cards (M3);
  - M1 depends on Q2;
  - E3 milestones M2/M3/M6;
  - the budget's goal-versus-task states;
  - where Paused and Failed show on the board;
  - the event-to-scenario mapping;
  - the full `/decide` order;
  - incomplete-count marking;
  - the per-run token bound.
- Independent CEO review fixes (all accepted unless noted):
  - the CLI canary (finding 3);
  - the lean-on-the-CLI audit (finding 4);
  - the E1 viewer deferred (finding 5);
  - E8 quota reserve (finding 6);
  - Q10 asks how the Mac is used (finding 7);
  - d2, d3, d4 to gate 1 (findings 1, 2, 8);
  - the kill switch, the eval path check, notification launch and the 5-goal smoke subset (lower notes).
  - Rejected: moving panel design out of M0 (finding 9), because the brief's M0 asks for it; M6's /design-review
    revisits the panels with real data.
<!-- /autoplan-accepted:ceo -->

### CEO review: dual voices and consensus

**Native CEO reviewer** (Claude subagent, input `ceo 45b96ac0…bf11`, matched): completed, with 10 findings plus
3 lower notes. **Codex:** unavailable, because it isn't installed (`npm install -g @openai/codex` would enable
it). The CEO phase is **[subagent-only]**.

| # | Finding (severity) | Disposition |
|---|---|---|
| 1 | M2 builds on the hook contract before the M3 spike proves it (CRITICAL, single voice) | TASTE d2: spike at the end of M1, provisional; gate 1 Q11 |
| 2 | No success metric; the first real use waits for M6 (HIGH) | TASTE d3: plain-UI trial run after M4, bar 4 of 5; gate 1 Q12 |
| 3 | A hard pin on the CLI version pauses the office on every update (HIGH) | ACCEPTED: launch canary plus tolerant parsing, and `scripts/doctor --record` |
| 4 | Claude Code may absorb the orchestration layer (HIGH) | ACCEPTED: lean-on-the-CLI audit in the spike; thin orchestrator behind `AgentAdapter` |
| 5 | Over-building: the E1 viewer, E2 presence detection, E3 machinery (MED-HIGH) | E1 viewer DEFERRED to after M8 (TODOS.md). E2 kept: `PresenceSource` is one small protocol, and the unlock signal is what makes "first sign you're back" work. E3 stays at gate 1 Q9 |
| 6 | The budget measures the wrong scarce resource; HQ could drain the owner's own plan (MEDIUM) | ACCEPTED as E8 quota reserve, on by default; gate 1 Q14 |
| 7 | A closed lid breaks the unattended premise (MEDIUM) | ACCEPTED: Q10 now asks how the Mac is used |
| 8 | Copy-back merge for non-git folders is the riskiest path (MEDIUM) | TASTE d4; gate 1 Q13; the scratch copy stays provisional |
| 9 | Panel design is front-loaded before data shapes are known (MEDIUM) | REJECTED: the brief's M0 requires it; M6's /design-review revisits it with real data |
| 10 | Alternatives dismissed without a record (MEDIUM) | Recorded below |
| n1 | A notification Allow while HQ is closed | ACCEPTED: launches HQ through the same entry point; UI test |
| n2 | Evals must not reach real workspaces by accident | ACCEPTED: `HQGit` path refusal in eval or live-test mode |
| n3 | A kill switch from M3 | ACCEPTED: "Stop everyone" pauses all and revokes grants |

**Alternatives record (finding 10):**
- **The Agent SDK instead of the CLI:** rejected. It needs an API key, which is a paid account under the
  guardrails, and the owner's subscription CLI is the default brain.
- **`--permission-prompt-tool` (an MCP approval server) versus PreToolUse hooks:** P8 stays a spike item. The
  spike compares the two on how they survive CLI changes, and the result goes into the gate 1 Q7 and Q8 evidence.
- **No custom orchestrator** (one lead session with native subagents): evaluated by the lean-on-the-CLI audit.
  It isn't adopted now, because it would lose the per-employee permission ceiling and the blocking approvals,
  which are HQ's whole reason to exist (Step 0, Layer 3).
- **The eval set:** a 5-goal smoke subset runs first, with the full 20 on demand.

```
CEO DUAL VOICES — CONSENSUS TABLE:  [subagent-only]
  Dimension                           Claude                         Codex  Consensus
  1. Premises valid?                   mostly; P5 pin, lid premise    —      N/A
  2. Right problem to solve?           yes; ship the team before art  —      N/A
  3. Scope calibration correct?        over-built for 1 user          —      N/A
  4. Alternatives sufficiently explored?no (SDK, MCP, no-orchestrator)—      N/A
  5. Competitive/market risks covered? no (platform absorption)       —      N/A
  6. 6-month trajectory sound?         risks: CLI pin, replay viewer  —      N/A
Outside voice unavailable: every Consensus cell is N/A, never CONFIRMED.
Single-voice critical flagged: #1 (spike order), which goes to gate 1 as taste d2.
```

### CEO review: Sections 1–10 (capability depth; the eng phase goes to codepaths)

**Current scope.** The mode is SELECTIVE EXPANSION (0E, /autoplan override).
- Accepted: E1 (fixture replay), E2, E8, the canary, the lean audit, the kill switch, the eval path check,
  notification launch, the smoke subset, and the round 1–3 spec fixes.
- Provisional taste: d1 (E3), d2, d3, d4.
- Deferred: E4, E5, E7, the E1 viewer, and E6 (handed to /plan-design-review).
- Rejected: finding 9, the Agent SDK, and adopting an OSS orchestrator (P10).

#### Section 1: Architecture Review
```
                 ┌──────────────────────── HQ.app (MainActor UI) ────────────────────────┐
                 │ SwiftUI panels  MenuBarExtra  Notifications  SpriteKit office (read-only)│
                 └───────────────┬───────────────────────────────▲──────────────────────────┘
                     owner actions│ (UI entry points only)        │ GRDB observations
                 ┌───────────────▼───────────────────────────────┴──────────────────────────┐
                 │ HQOrchestrator ── HQApprovals ── HQUsage ── HQMemory                      │
                 │      │   │              ▲                                                │
                 │      │   └── HQGit      │ /decide (asks only)     HQStore (GRDB, events)  │
                 │      ▼                  │                                                │
                 │ HQAdapters: Fake | ClaudeCode | (Codex, Gemini off) ◄── HQListener 127.0.0.1│
                 └──────┬───────────────────────────────────────────────▲──────────────────┘
                        │ spawn `claude -p --restricted …` per task        │ POST /event /decide
                        ▼                                                  │
                 claude CLI (subscription) ── PreToolUse/SessionStart ──► hq-hook (deny on error)
                        │ works only in ~/HQ/worktrees/<goal>/<task> (sandbox + --add-dir table)
```
- **Coupling:** the office reads only `HQStore`, so it can never cause state. The one deliberate coupling is
  `HQApprovals` ↔ `HQListener` (`/decide`). It's justified because it is the safety boundary, and it is tested
  as one unit.
- **Approval data flow, four paths:**
  - happy: hook JSON → `/decide` → ordered rules → allow or deny → the tool runs;
  - nil: empty stdin → `hq-hook` denies;
  - empty: a payload with no tool input → unparseable, deny;
  - error: the listener is unreachable → `hq-hook` denies → the run ends `Blocked(.hooks)`.

  All four fail closed.
- **Task state machine:**
  ```
  Planned ──start──► Working ──done──► InReview ──pass──► Done
     ▲                 │ │ ▲              │fail(<3)
     │ resume          │ │ └──resume──────┘ back to Working
     └──Paused◄─pause──┘ ├──approval/question/budget/hooks──► Blocked ──answer──► Working (resume contract)
                         └──crash/limit──► Failed | Asleep(limit) ──reset──► Working
  invalid: Done→*, Failed→Working without the owner's Retry, InReview→Planned. One transition function rejects
  them, with a unit test per invalid edge.
  ```
- **Scaling:** at 10x (30 tasks) the subscription limits break first, not the CPU, and E8 handles that. The
  cap stays at 3 until gate 4. 100x doesn't apply to a one-owner app.
- **Single points of failure:**
  - the listener. It now has a banner, a restart and paused starts (fix A1);
  - `hq.sqlite`. It is now backed up before each migration (A2).
- **Integration failures:**
  - `claude` crash → the crash scenario plus recovery;
  - git `index.lock` left after a kill → fix A3;
  - notifications denied → Inbox only (A4).
- **Rollback:** reinstall the previous build from `~/HQ/releases/` (A5). Data is forward-only, with a
  pre-migration backup.
- **Value test for artifacts:**
  - the Report is product, consumed by the Merge decision;
  - the Decision Audit Trail feeds gate 1 and retires once the plan is approved;
  - the eval scorer is on demand only.

  None of them is unconsumed.
- **Platform potential:** `AgentAdapter` and the scenario format are the seams for M7 and the deferred items.

#### Section 2: Error & Rescue Map (capability rows)
```
  CAPABILITY                 | WHAT CAN GO WRONG                    | FAILURE CLASS
  ---------------------------|--------------------------------------|---------------------------
  spawn claude               | not installed / signed out           | AdapterUnavailable
  stream parsing             | malformed line / unknown event       | StreamParse / UnknownEvent
  hook decision              | listener down / bad token / no handshake | HookUnreachable / Unauthorized
  CEO plan (LLM)             | malformed JSON / invalid graph       | PlanMalformed / PlanInvalid
                             | empty reply / refusal                | PlanEmpty / PlanRefused
  git operations             | conflict / disk full / index.lock    | MergeConflict / GitFailure
  usage limits               | limit hit mid-run                    | UsageLimited
  store                      | write fails / disk full              | StoreWriteFailed
  notifications              | permission denied                    | NotificationsDenied

  FAILURE CLASS      | RESCUED? | RESCUE ACTION                               | OWNER SEES
  -------------------|----------|---------------------------------------------|---------------------------
  AdapterUnavailable | Y        | starts paused; doctor banner                | "Sign in to claude" banner
  StreamParse        | Y        | event kept raw; grey "?"; canary on new CLI | "?" bubble, raw line in log
  HookUnreachable    | Y        | hq-hook denies; Blocked(.hooks); restart (A1)| card "safety hooks offline"
  PlanMalformed      | Y        | repair loop ×2, then problem card           | problem card with errors
  PlanEmpty/Refused  | Y (fixed)| problem card at once with the reply         | the CEO's reply, verbatim
  MergeConflict      | Y        | assign to the task owner, or surface        | conflict card with files
  GitFailure         | Y (fixed)| task Failed with git stderr; lock cleanup   | the redacted git message
  UsageLimited       | Y        | sleep to the reset time or 15 min; E8 reserve | "zzz", reset time
  StoreWriteFailed   | Y (fixed)| banner; new starts pause                    | "can't save" banner
  NotificationsDenied| Y (fixed)| Inbox and menu bar only                     | Settings note
```
Four gaps were found, PlanEmpty/Refused, GitFailure, StoreWriteFailed and NotificationsDenied, and all are now
fixed in M2 and M3. There are no catch-all handlers: each class above is its own `Error` case. Log lines carry
the goal, task and session IDs.

#### Section 3: Security & Threat Model
| Threat | Likelihood | Impact | Mitigated? |
|---|---|---|---|
| A local process forges `/event` | Low | Low (animation only) | Yes: events never change state |
| A local process calls `/decide` | Low | Medium | Yes: per-session token, handshake; `/decide` only asks, never grants |
| Prompt injection in repo files tells an employee to exfiltrate data or push | Medium | High | Yes: `--restricted`, the sandbox network allowlist, the Bash deny-outright class (push, curl to unknown hosts), no remote credentials |
| An injected Report (HTML or remote images) runs or tracks when viewed | Low | Medium | **Fixed (A6):** Markdown only, no HTML, no remote images |
| Secrets leak into logs or bubbles | Medium | High | Yes: one `Redactor` on every log and bubble path; Keychain only |
| HQ reads the CLI's sign-in tokens | none by design | High | Yes: never read; `doctor` uses `claude` status only |
| Dependency risk (GRDB, swift-snapshot-testing) | Low | Low | MIT, widely used, pinned in `Package.resolved` |

Audit trail: the append-only `events` table records every decision with its deciding rule (A7).

#### Section 4: Data Flow & Interaction Edge Cases
```
 hook JSON ─► VALIDATE (token, session, handshake, parse) ─► DECIDE (ordered rules) ─► PERSIST event ─► reply
   nil/empty ─► deny        bad token ─► 401 deny             rule error ─► deny        DB fail ─► deny + banner
   oversized (>1 MB) ─► deny  stale session ─► deny           hold 30 s ─► deny-and-end
```
**Async ordering. Invariant:** no tool runs after Pause, the kill switch or the budget says stop. The reserve
only stops new starts.
The schedule:
1. `/decide` holds an approval;
2. the owner presses Pause;
3. the owner clicks Allow;
4. the held request resumes.

Before the fix, step 4 answered Allow and broke the invariant. The fix (A8): a held request re-checks the stop
conditions just before it answers. The regression test uses controlled release points in both orders.

| Interaction | Edge case | Handled? | How |
|---|---|---|---|
| Allow / Deny | double click | Yes | idempotent by approval ID |
| Allow | card already expired (deny-and-end ran) | Yes | writes a single-use grant; the resume contract |
| Notification Allow | card already answered in the Inbox | Yes | no-op, with a "already answered" toast |
| Merge | a task is still Working | Yes | Merge is disabled until all tasks are Done or Discarded |
| Discard | during a run | Yes | stop (SIGINT, then SIGTERM), then Trash |
| Inbox | 50+ cards | Yes | a lazy list; "Deny all from this goal" is deferred to /plan-design-review |
| Pause everyone | an approval is pending | Yes | the pending approval is denied (A8) |

#### Section 5: Code Quality Review
- The module layout follows responsibilities, and nothing duplicates existing code, because there is none yet.
- **Risk:** `HQOrchestrator` holds five jobs: planning, scheduling, the review loop, merge and recovery.
  Pending for the eng phase: separate files or types inside the module.
- **Complexity:** `/decide` has 8 ordered steps, so it should be a table-driven ordered rule list, not nested
  branches. Pending for the eng phase.
- **Over-engineering check:** the `DecisionInjector` stays test-only, and the E1 viewer was cut.
- **Under-engineering:** none left after the Section 2 fixes.

#### Section 6: Test Review
```
 NEW THING                         | TYPE          | HAPPY                 | FAILURE                    | EDGE
 plan validation + size paths      | unit          | valid M plan          | cycle, unknown role        | 8 vs 9 tasks
 scheduler under cap               | unit          | 3 run, 4th waits      | crash mid-run              | cancel while queued
 recovery table (every row)        | integration   | resume Working        | orphan child alive         | kill during merge
 approval round trip (/decide)     | integration   | allow once            | hold timeout → deny-and-end| Pause vs held Allow race
 grants (single-use, persistent)   | unit          | used once             | expired 30 min             | revoked mid-hold
 listener auth                     | unit          | valid token           | wrong token, unknown session| handshake late
 CLI canary                        | fixture       | all checks pass       | sandbox check fails        | unknown event types
 E1 export/replay                  | unit          | equal per-task states | redaction                  | injector absent in Release
 E2 digest                         | unit          | fires once            | nothing happened → none    | night shift off
 E8 reserve                        | unit          | ceiling pauses starts | limit warning              | survives relaunch
 office mapping                    | snapshot+unit | each state            | unknown → "?"              | Reduce Motion
 UI flows                          | XCUITest      | goal→approve→merge    | notification while closed  | 50-card Inbox
```
- **Assertions:** each row asserts the exact observable state, for example "deny" and not "not allow". The
  `no_claim` for the fixture rows: they prove parser and contract behavior against a recorded CLI version, not
  against future versions, which is the canary's job.
- **Flakiness:** time comes from the deterministic clock. Snapshots pin the scale and fonts. Live tests are
  gated behind `HQ_LIVE_CLAUDE=1`.
- **The 2 am Friday test:** the race test plus the full recovery table on the fake adapter.
- **Chaos test:** kill HQ at random points 50 times during a fake goal, and assert there is no orphan, no
  double session, and the final state matches.
- **LLM or prompt changes:** CLAUDE.md lists no prompt patterns, so the eval set is the suite. Changes to CEO
  prompts or role cards offer the 5-goal smoke eval (A9).

#### Section 7: Performance Review
Performance items are pending for the eng phase. None blocks the CEO scope:
- an index on `events(goal_id, seq)` and `events(session_id)`;
- raw stream-json kept in per-run log files rather than in the database, with a retention period;
- an inspector live log as a bounded ring buffer (for example 5,000 lines);
- a single GRDB `DatabasePool`.

The slowest new paths are worktree creation on large repos (seconds), shown as a "setting up desk" state, and
the merge re-checks. The 60 fps and <1% idle CPU budgets already exist in M5 and M6.

#### Section 8: Observability & Debuggability Review
- Every module logs through `os.Logger`, with one subsystem per module.
- The `events` table is the per-goal timeline. With provenance on each decision (A7), "why was this allowed?"
  can be answered from the data alone, three weeks later.
- Health signals:
  - working: Reports finished, approvals answered;
  - broken: canary failures, `Blocked(.hooks)` counts, `StoreWriteFailed` banners.

  The Usage panel shows them, so no external dashboards are needed.
- The owner's runbook (M8) covers each failure class in the Section 2 table.
- A later nicety is a "decided by" line under each approval in the Report. It's already covered by A7.

#### Section 9: Deployment & Rollout Review
- **Migrations:** forward-only GRDB migrations with a backup before each one (A2). There are no table-lock
  issues, because there is a single process.
- **Feature flags:** Codex and Gemini are off. E3 is off by default. E8 is on. Tolerant parsing comes from the
  canary.
- **Old and new code at once:** an update while tasks are Working is refused, and Pause everyone is offered
  first (A5).
- **Rollback:** reinstall from `~/HQ/releases/` (with `scripts/install`). If the owner picks Sparkle at Q3, it
  can't downgrade, which is noted for Q3.
- **Post-install check:** `scripts/doctor`, then the canary on first launch.

#### Section 10: Long-Term Trajectory Review
- **Debt:**
  - operational: the per-version CLI fixtures, eased by `doctor --record`;
  - code: the two hook-delivery implementations until Q6. Delete the one that loses after gate 1.
- **Reversibility: 4/5.** Worktrees, branches and data folders are all recoverable. The database schema is
  forward-only.
- **Path dependency:** low, because `AgentAdapter` and the thin orchestrator keep a move to first-party CLI
  features to one module.
- **Next steps:** an iPhone companion (E4, gate 2), CEO taste learning (E7), and multi-brain routing (M7). The
  architecture supports all three.
- **Cherry-pick retrospective:** the E1 viewer was correctly cut back. E8 was the missing piece the others
  depended on: without it, E2 and the night shift could drain the owner's own plan.

#### Section 11: Design & UX Review
SKIPPED, because Phase 0's scope detector returned `uiRequired: false`. The plan clearly has UI (the office and
six panels). That is owned by the brief's M0 step 4, /plan-design-review, which must reach at least 8/10 on
every dimension, and by M6's /design-review. Running /plan-design-review is recommended, and it's already
scheduled.

### CEO review: required outputs

**Reality rows.** The P1–P10 premise table in Step 0 has 7 accepted or verified and 3 unverified (P7, P8, P9),
all owned by the spike.

REALITY: premise-table pass 10 premises with receipts; unverified=3 (P7 sandbox, P8 permission-prompt tool, P9 limits) docs/plan.md:499-510
REALITY: already-done pass no remote exists yet (gate 2); `git log` on main has only the 3 M0 planning commits, none of the planned code exists HQ-BUILD-PROMPT.md:1
REALITY: surface-check finding all 17 CLI flags the plan names are in `claude --help` 2.1.353 except `--permission-prompt-tool`, which is only mentioned inside `--permission-prompts` and is already P8 (spike); `scripts/doctor --record` is a planned HQ script, not an existing command .gstack/tmp/autoplan/claude-help-2.1.353.txt:158
REALITY: binding-decisions pass `gstack-decision-search --scope branch --recent 50` returned none and the plan has no "Binding decisions" section; the CLAUDE.md guardrails are honoured (no remote, no spend, no skip-permissions) CLAUDE.md:1
REALITY: numbers pass 16 GB RAM (the brief's target); the timings (30 s hold, 60 s hook timeout, 10 s handshake, 30 min grant, cap 3, 60 min unattended, 15 min retry) are design parameters [estimated]; 60 fps and <1% idle CPU are targets [re-measure before gate] in Instruments; effort figures [estimated] docs/designs/hq.md:146
REALITY: deferred-asks pass there's no linked issue; the brief's asks left out are the iPhone companion (optional M8, deferred, gate 2), the Sparkle vs install choice (gate 1 Q3), and `/verify` (not in installed gstack 1.104; /build-check stands in) HQ-BUILD-PROMPT.md:1
REALITY: pr-count pass no `.gstack/ship-policy.json`, so the default is one PR per wave; no remote until gate 2, so each wave's PR description goes to `docs/releases/Mn.md` CLAUDE.md:1

**NOT in scope.**
- Deferred (each in TODOS.md):
  - E4, the iPhone companion (gate 2, Tailscale);
  - E5, the `hq` CLI;
  - E7, CEO taste learning;
  - the E1 replay viewer;
  - E6's delight details, handed to /plan-design-review.
- Rejected (not in TODOS.md):
  - moving panel design out of M0 (finding 9; the brief requires it);
  - the Agent SDK (it needs a paid API key);
  - adopting an OSS orchestrator (P10; none has blocking approvals or a permission ceiling).

**What already exists.** There is no repository code. The reuse map is in 0B: GRDB, SwiftUI and AppKit,
SpriteKit and GameplayKit, Network.framework, the `git` CLI, Claude Code's own `--restricted`, `dontAsk` and
sandbox, and gstack skills for the employees.

**Dream state delta.** After M8, the owner has a trusted office that runs scratch and approved goals with
blocking approvals, survives restarts, and protects their own quota. Still missing against the 12-month ideal:
- approvals on the phone (E4);
- the CEO learning the owner's taste (E7);
- a replay viewer;
- multi-brain routing by cost (M7 adapters exist, routing doesn't);
- unattended work with the lid closed, which macOS doesn't allow.

**Error & Rescue Registry:** the 9 capability rows in Section 2, with 0 critical gaps after the fixes.

**Failure Modes Registry.**
```
  CODEPATH (capability) | FAILURE MODE                 | RESCUED? | TEST?        | USER SEES?            | LOGGED?
  approval round trip   | Pause vs held Allow race     | Y (A8)   | Y race test  | deny, task Paused     | Y
  approval round trip   | listener down                | Y (A1)   | Y            | banner, Blocked(.hooks)| Y
  recovery              | orphan claude after crash    | Y        | Y kill tests | nothing (cleaned)     | Y
  recovery              | stale git index.lock         | Y (A3)   | Y            | nothing (cleaned)     | Y
  CEO planning          | refusal / empty plan         | Y        | Y            | problem card          | Y
  CLI drift             | new version breaks contract  | Y canary | Y fixture    | banner naming check   | Y
  quota                 | night shift drains plan      | Y (E8)   | Y            | starts paused + digest| Y
  store                 | disk full                    | Y        | Y            | banner                | Y
  unattended            | lid closed → Mac sleeps      | N (OS)   | Y wake test  | digest on wake        | Y
```
0 critical gaps: no row is unrescued, untested and silent together. The lid row is an operating-system limit,
it is visible to the owner, and it goes to gate 1 Q10.

**Scope expansion decisions.**
- Accepted: E1 (fixture replay), E2, E8, and the review fixes A1–A9.
- Provisional taste: E3 (d1), d2, d3, d4.
- Deferred: E4, E5, E7, the E1 viewer, E6.
- Skipped: none.

**Diagrams:**
1. System architecture (Section 1).
2. Data flow with shadow paths (Sections 1 and 4).
3. The task state machine (Section 1).
4. Error flow (the Section 2 tables).
5. Deployment sequence: build → `scripts/install` refuses while Working → copy the old build to
   `~/HQ/releases/` → install → `doctor` → canary.
6. Rollback: a canary or launch failure → quit → reinstall from `~/HQ/releases/` → restore `hq.sqlite` from
   `backups/` if a migration ran.

**Stale diagram audit:** the only other diagram is the 0C dream-state sketch. It is still accurate, except
"replay of any past goal" is now a deferred viewer.

**Fix labels used above:**
- A1: listener restart;
- A2: backup before migration;
- A3: `index.lock` cleanup;
- A4: notifications denied;
- A5: update refused while Working, previous build kept;
- A6: safe Markdown;
- A7: decision provenance;
- A8: held `/decide` re-check;
- A9: smoke eval on prompt changes.

#### Implementation Tasks (CEO review)
Synthesized from this review's findings. Each task derives from a specific finding above.

- [ ] **T1 (P1, human: ~1d / CC: ~1h)** — Spike — run the CLI spike before M2 (if d2 is accepted): network audit, P7, P8, fixtures, `--max-budget-usd`, limit-event check, lean-on-the-CLI audit
  - Surfaced by: dual voices, finding 1; finding 4
  - Files: `Spikes/claude-headless/`, `Packages/HQEngine/Tests/Fixtures/claude-<version>/`
  - Verify: every [spike] item passes, or the M3 re-plan is triggered; the audit rows are in the Decision Audit Trail
- [ ] **T2 (P1, human: ~1d / CC: ~30min)** — HQApprovals — held `/decide` re-checks Pause, kill switch and budget before Allow (A8)
  - Surfaced by: Section 4, async ordering
  - Files: to be determined (`HQApprovals`)
  - Verify: the race test with controlled release points, in both orders, asserts deny
- [ ] **T3 (P1, human: ~1d / CC: ~30min)** — HQAdapters — CLI version canary and tolerant parsing; `scripts/doctor --record`
  - Surfaced by: finding 3
  - Files: `scripts/doctor`, to be determined (`HQAdapters`)
  - Verify: the fixture tests for pass, fail and unknown event types
- [ ] **T4 (P1, human: ~1d / CC: ~30min)** — HQUsage — E8 quota reserve, on by default, with the ceiling calibrated from the spike
  - Surfaced by: finding 6
  - Files: to be determined (`HQUsage`)
  - Verify: the fake-adapter tests and the recovery row
- [ ] **T5 (P2, human: ~1d / CC: ~30min)** — HQOrchestrator/HQGit/HQStore — failure handling A1–A4 (refusal card, git errors, `index.lock`, store write, backup before migration, listener restart, notifications denied)
  - Surfaced by: Sections 1–2
  - Files: to be determined
  - Verify: one unit test per failure class in the Section 2 table
- [ ] **T6 (P2, human: ~2h / CC: ~10min)** — HQApprovals — decision provenance on every decision event (A7)
  - Surfaced by: Section 8
  - Files: to be determined
  - Verify: an assertion that each decision event carries its step and rule ID
- [ ] **T7 (P2, human: ~2h / CC: ~10min)** — App — kill switch "Stop everyone" in the menu bar from M3; notification-launch approvals
  - Surfaced by: lower notes n1 and n3
  - Files: to be determined (`HQ` app)
  - Verify: an XCUITest for the kill switch and for a notification Allow while HQ is closed
- [ ] **T8 (P2, human: ~1h / CC: ~10min)** — HQGit — refuse workspaces outside `~/HQ/` in eval or live-test mode
  - Surfaced by: lower note n2
  - Files: to be determined (`HQGit`)
  - Verify: a unit test
- [ ] **T9 (P2, human: ~1d / CC: ~1h)** — M4 — plain-UI trial run with 5 scratch goals, bar 4 of 5 (if d3 is accepted)
  - Surfaced by: finding 2
  - Files: to be determined
  - Verify: the owner's run log, with the bar met
- [ ] **T10 (P3, human: ~1h / CC: ~10min)** — Reports and install — safe Markdown (A6); update refused while Working, previous build kept (A5); smoke eval on prompt changes (A9)
  - Surfaced by: Sections 3, 9 and 6
  - Files: `scripts/install`, to be determined
  - Verify: a snapshot test with an HTML payload rendered as text; the install refuses with a fake Working task

#### Completion Summary
```
  +====================================================================+
  |            MEGA PLAN REVIEW — COMPLETION SUMMARY                   |
  +====================================================================+
  | Mode selected        | SELECTIVE EXPANSION                         |
  | System Audit         | greenfield; brief + 2 design docs; 16 GB    |
  | Step 0               | engine-first kept; E1-E3 picked, E3 taste   |
  | Section 1  (Arch)    | 5 issues found (A1-A5), all fixed           |
  | Section 2  (Errors)  | 9 error paths mapped, 4 GAPS (fixed)        |
  | Section 3  (Security)| 1 issue found (A6), 0 High unmitigated      |
  | Section 4  (Data/UX) | 7 edge cases mapped, 1 unhandled (A8 fixed) |
  | Section 5  (Quality) | 2 issues found (pending eng)                |
  | Section 6  (Tests)   | Diagram produced, 3 gaps (race, canary, E8) |
  | Section 7  (Perf)    | 4 issues found (pending eng)                |
  | Section 8  (Observ)  | 1 gap found (A7 fixed)                      |
  | Section 9  (Deploy)  | 2 risks flagged (A2, A5 fixed)              |
  | Section 10 (Future)  | Reversibility: 4/5, debt items: 2           |
  | Section 11 (Design)  | SKIPPED (no UI scope per Phase 0 detector)  |
  +--------------------------------------------------------------------+
  | NOT in scope         | written (8 items)                           |
  | What already exists  | written                                     |
  | Dream state delta    | written                                     |
  | Error/rescue registry| 9 rows, 0 CRITICAL GAPS                     |
  | Failure modes        | 9 total, 0 CRITICAL GAPS                    |
  | TODOS.md updates     | 1 item added (E1 viewer); 4 carried         |
  | Scope proposals      | 8 proposed, 4 accepted (E1,E2,E8 + fixes)   |
  | CEO plan             | written (~/.gstack/projects/hq/ceo-plans/)  |
  | Outside voice        | codex unavailable (not installed); [subagent-only] |
  | Lake Score           | N/A (no scored questions asked; auto-decided)|
  | Diagrams produced    | 6 (arch, data flow, state, error, deploy, rollback)|
  | Stale diagrams found | 1 (0C mention of replay; noted)             |
  | Unresolved decisions | 5: d1-d4 taste, panel-design rejection to note |
  | Reality rows         | 10/10 rows, 3 unverified (P7, P8, P9)       |
  +====================================================================+
```
Unresolved decisions (for gate 1): d1 E3 (Q9), d2 spike order (Q11), d3 trial run (Q12), d4 non-git folders
(Q13), plus the record that finding 9 was rejected against a single-voice recommendation.

### Design review (Phase 2): SKIPPED
Phase 0's scope detector returned `uiRequired: false`, so /autoplan's design phase didn't run. This is a skip,
not a completed review. The brief's M0 step 4 (/plan-design-review, at least 8/10 on every dimension) owns the
design review of this plan's UI.

### DX review: Step 0 (via /autoplan, 2026-12-19)

**Product type:** a CLI tool and agent-driven platform for one owner. Its developer-facing surfaces are
`scripts/bootstrap`, `doctor`, `install` and `reset`, plus the `hq-hook` and listener contract that the AI
employees read. The decision is automatic, with no confirmation needed (/autoplan, P6).

**Mode:** DX POLISH (the /autoplan override). The scope is kept, and every touchpoint is examined with existing
capabilities only.

**0A. Persona.**
```
TARGET DEVELOPER PERSONA
========================
Who:       the owner, a solo Mac developer who knows Xcode and the claude CLI, building and running HQ for themselves
Context:   first clone of the repo, then daily use; later, after a macOS, Xcode or claude update
Tolerance: about 5 minutes and 3 commands before they open a terminal tab and do the work by hand instead
Expects:   one bootstrap command, the app launching, and something visibly working without spending quota
```
A second lens, used in Pass 3, is **the AI employee**. It reads `hq-hook` deny messages literally, can't ask
questions, and retries blindly, which costs the owner's quota.

**0B. Empathy narrative.** These are predictions from the plan, because no product exists yet:

> I clone HQ and run `scripts/bootstrap`. Homebrew pulls three tools, and then `xcodegen` runs. I open the
> project, wait for the first build, and the app launches to an empty window saying "Office is quiet". Now what?
> The plan gives me no demo. The fake employees exist only in the tests, so to see anything move I have to sign
> in to `claude`, write a real goal, and spend quota. If `claude` isn't signed in, I'm not told until something
> fails. If a hook denies something, I find out from a Blocked card, but I can't see where the logs are, because
> the README only arrives in M8. I'd trust the safety model more if I could watch an approval actually hold an
> employee *before* I point it at real work.

**0C. Competitive benchmark.** The clock runs from "repo cloned, Xcode and Homebrew installed" to "first
understood useful result".

| Tool | Start → result | Time + evidence | DX choice | Source |
|---|---|---|---|---|
| Parallel Code | download the release → open → point at a repo → dispatch a task | ~2 min, reported, not measured | a prebuilt download; real agents from the start | github.com/johannesjo/parallel-code README |
| Canopy | install the app → tabs of Claude Code sessions | unknown | a native Mac app | github.com/juliensimon/canopy |
| `claude --worktree` | one command → an isolated session | <1 min, reported | built into the CLI; you manage cleanup | betterstack and mindstudio guides |
| **HQ (this plan)** | bootstrap → first build → launch → real goal | ~12–20 min [estimated]; needs quota and M3+M4 | built from source; no demo path | docs/plan.md M1–M4 |

HQ builds from source by design (personal use; no public download), so times are only comparable for the
"launch → first result" part.

**Target (auto-decided, P5):** **Competitive, 5 min or less** [estimated] from a clone with Xcode and Homebrew
installed to a finished demo Report on the fake adapter, with no quota spent. Champion (under 2 min) isn't
feasible, because the first Xcode build alone is about 2–3 min [estimated].

**0D. Magical moment.** It's the instant the owner sees an employee *stop and wait* for their Allow, then carry
on and hand back a Report. That is the trust layer made visible.
- **Vehicle (auto-decided, P5):** a first-launch **"Try a demo goal"** button. It runs the existing FakeAdapter
  `needs-approval` and `qa-fail-then-pass` scenarios in `~/HQ/work/demo/`, with no `claude` and no quota.
- **Alternative rejected:** a recorded video, which shows the trust layer but doesn't let the owner touch it.

**0F. Developer journey (traced against the plan).**
```
STAGE           | DEVELOPER DOES                         | FRICTION POINTS                                 | STATUS
----------------|----------------------------------------|-------------------------------------------------|---------
1. Discover     | opens README                           | README only in M8 → move a getting-started README to M1 | fixed (DX-1)
2. Install      | runs scripts/bootstrap                 | no check for Xcode 26 / Homebrew / disk; silent fail | fixed (DX-2)
3. Hello World  | launches HQ                            | nothing to try without quota                    | fixed (DX-3 demo goal)
4. Real Usage   | first real goal                        | claude sign-in unknown until failure; workspace choice | fixed (DX-4)
5. Debug        | something is Blocked                   | logs location and a diagnostics bundle unspecified | fixed (DX-5)
6. Upgrade      | macOS / Xcode / claude / HQ update     | covered: canary, pre-migration backup, previous build kept | ok
```

**0G. First-time developer roleplay** (the plan as written, before the fixes):
```
FIRST-TIME DEVELOPER REPORT
Persona: the owner. Attempting: HQ getting started
T+0:00  `scripts/bootstrap`; brew installs xcodegen, swiftlint, swift-format (plan M1)
T+2:30  xcodegen done; opens Xcode, first build
T+5:00  app shows "Office is quiet"; no next step (plan M1 "empty window")  ← confusion
T+6:00  looks for docs; README comes in M8                                  ← confusion
T+8:00  makes a real goal; claude not signed in → task fails later          ← confusion
T+12:00 signs in, retries; quota used before seeing an approval hold
```
Each confusion point maps to DX-1 to DX-4 above. The fixes are applied in the implementation after the native
DX reviewer's input (Passes 1–8).

### DX review: dual voices and consensus

**Outside voice (Codex, DX):** unavailable. Codex isn't installed, so there was no outside process and there is no
outside coverage for this phase.

**Claude subagent (DX, independent review):** completed. Its input hash `dx fa05787d…2eb3` matches the snapshot.
It scored the plan at 5/10 overall:

| Area | Score |
|---|---|
| Getting started | 5 |
| CLI/API | 6 |
| Errors | 4 (capped by CAP4) |
| Docs | 4 |
| Escape hatches | 6 |

It found 4 Critical (CAP4) issues, 13 High and 7 Medium.

```
DX DUAL VOICES — CONSENSUS TABLE:
  Dimension                           Claude  Codex  Consensus
  1. Getting started < 5 min?          no      N/A    N/A (one voice)
  2. API/CLI naming guessable?         partly  N/A    N/A
  3. Error messages actionable?        no      N/A    N/A
  4. Docs findable & complete?         no      N/A    N/A
  5. Upgrade path safe?                partly  N/A    N/A
  6. Dev environment friction-free?    partly  N/A    N/A
Missing voice = N/A. Critical findings from a single voice: the four CAP4 items below, all accepted.
```

### DX review: Passes 1–8 (mode DX POLISH, persona: the owner; second lens: the AI employee)

Each pass is scored before → after the accepted fixes. The fixes use only capabilities the plan already has (the
FakeAdapter, `Redactor`, `doctor`, the Inbox and the cards). Nothing new was added that the plan doesn't
already need.

**Pass 1, Getting Started: 4 → 8.** Before: clone to the empty window took about 12–20 minutes [estimated]. There
was no prerequisite check, and nothing could be tried without spending quota. A first goal that produced a Report
needed M3 plus a signed-in `claude`. Fixes:
- bootstrap runs `doctor --prereqs` first;
- a README with copy-paste blocks in M1;
- a FakeAdapter **demo goal** in M2, played in the office in M5;
- a first-launch readiness sheet with **Run demo goal** in M3;
- TTHW measured once and recorded in `docs/tthw.md`.

The ideal sequence, as an estimate:
1. `scripts/bootstrap` (about 2 min with warm Homebrew);
2. `xcodebuild -scheme HQ build` or ⌘R (2–3 min for the first build);
3. on first launch, **Run demo goal** (under 1 min to a Report).

That is 3 steps and about 5 minutes. Not 10: the first Xcode build alone makes the Champion tier (under 2 min)
impossible, and every step is still an estimate until M3 measures it.

**Pass 2, API/CLI: 5 → 8.** Before:
- "Stop everyone" and "Pause everyone" had near-identical names but did different things;
- `doctor --record` was a read-only diagnostic that also spent quota;
- the GUI app's PATH would miss `claude`;
- folder casing and flags were spread out;
- `Evals/` had no runner.

Fixes:
- **Emergency stop** vs **Pause everyone**, defined in one table;
- a separate `scripts/record-fixtures --confirm`;
- a CLI resolution order with a Settings override;
- one Paths and flags table;
- `scripts/eval --smoke|--full --confirm-quota`;
- one script contract (exit codes, `--help`, no prompt without a terminal).

Residual: `scripts/*` have no `--json` output. It isn't needed for one owner, and it's listed as not in scope.

**Pass 3, Error Messages (agent-ready-v1): 3 → 7.**

```
ERROR PATH MATRIX (agent-ready-v1)        before → after the accepted fixes
Path                        | Class      | what | fix | recovery | code | context | trace | redaction | channel | Cap
fixtures (record/commit)    | env        | pass | n/a | n/a      | fail→pass | n/a | n/a  | FAIL→pass | n/a     | CAP4→none
hq-hook /decide hold        | dependency | pass | fail→pass | fail→pass | fail→pass | pass | n/a | pass | FAIL→pass | CAP4→none
canary failed → fix line    | env        | pass | FAIL→pass | pass | fail→pass | pass | n/a | pass | pass | CAP4→none
scripts/reset, no terminal  | usage      | pass | FAIL→pass | n/a  | fail→pass | n/a  | n/a | pass | FAIL→pass | CAP4→none
hook deny → agent           | usage      | pass | fail→pass | fail→pass | fail→pass | pass | n/a | pass | pass | CAP6→none
CEO plan repair re-ask      | validation | fail→pass | fail→pass | pass | n/a | pass | n/a | pass | pass | CAP6→none
HQGit failure card          | dependency | pass | fail→pass | fail→pass | fail→pass | fail→pass | n/a | pass | pass | CAP6→none
non-git Merge copy-back     | partial    | pass | fail→pass | FAIL→pass | fail→pass | pass | n/a | pass | pass | CAP6→none
claude crash / parse fail   | unexpected | pass | pass | pass | fail→pass | pass | FAIL→pass | pass | pass | CAP6→none
db write / migration fail   | env        | pass | fail→pass | fail→pass | fail→pass | fail→pass | n/a | pass | pass | CAP6→none
```

What an agent saw before, at the hook deny: `denied`. After: `HQ-HOOK-004: writing outside your worktree is not
allowed. Write under <worktree>, or ask for access through the Inbox. Do not retry this command.`

The permission model is clear about its blast radius: worktree and scratch only, deny-outright classes, the
sandbox and `--restricted`. Debug mode: the per-session log and **Copy diagnostics**.

Residual (why 7, not 10): the codes exist only as a catalog plan until `docs/errors.md` is written in M1–M3, and
the CLI's own hook-timeout behaviour is unverified until the spike. Both are verification work, not decisions.

**Pass 4, Documentation: 3 → 8.** Before, the README, ARCHITECTURE.md and the runbook arrived only in M8. They
now start in M1 and M3 and are finished in M8. Also added:
- `docs/errors.md`;
- a published plan JSON Schema with an annotated example, checked by a test;
- a role-card front-matter schema with one full example card, validated at load time.

Residual: docs are local Markdown files with no search, which is fine for one owner.

**Pass 5, Upgrade Path: 7 → 8.** Already planned: the CLI version canary, the per-version fixtures, the pre-migration
database backup, no update while a task is Working, and the previous build kept in `~/HQ/releases/`. Fixes:
- a failed migration restores its backup;
- if the backup copy fails, the migration doesn't run;
- a canary failure's fix says to stay on the previous version, never to re-record;
- record-fixtures refuses to run unless the canary passed.

Residual: no codemods, which isn't applicable to a personal app.

**Pass 6, Dev Environment: 5 → 8.** Fixes:
- `HQ_DATA_ROOT` and `HQ_WORK_ROOT` with a guard test, so tests never touch the real `~/HQ`;
- bootstrap is idempotent and safe to re-run, with a per-step progress line;
- fixture redaction and a pre-commit secret check.

Already planned: the FakeAdapter with a deterministic clock, XcodeGen, lint and format in pre-commit, and goal
replay fixtures. Cross-platform support is N/A: HQ is macOS 26 only by design.

**Pass 7, Community: N/A → N/A, scored 7 for one owner.** HQ is personal use only, with no public release (a
guardrail). So community channels, plugins and a contributing guide are out of scope on purpose. What counts here
is "examples": role cards, the handbook and the demo goal are editable examples, and `LICENSES.md` covers the
licences. There are no surprise bills, because nothing paid happens without gate 2. Nothing to fix.

**Pass 8, DX Measurement: 2 → 7.** TTHW is measured once in M1 (bootstrap to app launch) and once in M3 (clone to
demo Report), and recorded in `docs/tthw.md`. The M4 trial run (d3), the smoke eval and the morning digest give
feedback on real use, and /devex-review after M3 is the boomerang check. No telemetry, by the guardrail.
Residual: no recurring friction audit. An owner who wants one can run /retro.

**Claude Code skill checklist:** N/A. The product type doesn't include a Claude Code skill. HQ *uses* gstack
skills but doesn't ship one.

### DX review: required outputs

**Developer persona card, empathy narrative, benchmark, magical moment and journey map:** see Step 0 above. The
journey map's statuses already reflect the accepted fixes:
- Discover: DX-1, the README in M1;
- Install: DX-2, the prerequisite check;
- Hello World: DX-3, the demo goal;
- Real Usage: DX-4, the readiness sheet and CLI resolution;
- Debug: DX-5, logs and Copy diagnostics;
- Upgrade: ok.

**First-time developer confusion report:** every confusion point is addressed.
- T+5:00, the empty window: the readiness sheet and the demo goal (M2/M3);
- T+6:00, no README: the README in M1;
- T+8:00, `claude` not signed in: `doctor` and the readiness sheet;
- T+12:00, quota spent before seeing a hold: the demo goal costs no quota.

**Benchmark, after the fixes:** HQ at about 5 min [estimated], clone (with Xcode and Homebrew) to the demo Report,
puts it in the **Competitive** tier. That compares only with the "launch → first result" part for Parallel Code
(about 2 min, reported) and `claude --worktree` (under 1 min, reported). HQ builds from source by design.

**NOT in scope (DX):**
- per-goal overrides for model, concurrency or permission level, which would be a new scope surface (→ TODOS.md);
- `--json` output for `scripts/*`, because the owner reads the terminal;
- a hosted demo or video, because personal use only;
- community channels, plugins and a contributing guide, by the guardrail;
- telemetry or analytics, by the guardrail;
- a recurring friction-audit process; /retro exists if the owner wants one.

**What already exists, to reuse:**
- the `Redactor` (now also for fixtures);
- the FakeAdapter scenarios (now also the demo);
- `scripts/doctor` (now also the readiness sheet and `--prereqs`);
- the CLI canary (now also the gate for record-fixtures);
- the decision provenance strings, which seed the error codes;
- the recovery table (now with retry bounds);
- the Inbox and cards (Retry, Restore from backup);
- the `evalMode` path refusal, now built on the data roots.

**DX Implementation Checklist:**
```
[ ] TTHW: clone → demo Report ≤ 5 min (measured M3, docs/tthw.md); bootstrap → launch measured M1
[ ] Installation is one command (scripts/bootstrap, doctor --prereqs first)
[ ] First run produces meaningful output (readiness sheet + Run demo goal)
[ ] Magical moment via the FakeAdapter demo goal: an approval visibly holds, then a Report
[ ] Every error path: HQ-<AREA>-<NNN> code, Fix line, docs anchor, retry bound, no secret
[ ] Deny messages to agents follow the fixed templates (tested)
[ ] hq-hook: 2 s connect / 45 s read timeout, denies on expiry; hook timeout 60 s (tested)
[ ] Fixtures redacted + path-normalised; pre-commit secret check; Redactor-idempotence test
[ ] record-fixtures separate, --confirm, refuses unless the canary passed
[ ] scripts/*: --help, exit 0/1/2, no prompt without a terminal (reset --yes)
[ ] Emergency stop vs Pause everyone named consistently everywhere
[ ] Paths and flags table; Staff/ casing; HQ_DATA_ROOT/HQ_WORK_ROOT with a guard test
[ ] README (M1), runbook (M3), docs/errors.md, plan schema + example, role-card schema
[ ] Upgrade: migration restore path, canary fix line, previous build kept
[ ] No paid tier needed (subscriptions only), changelog kept in docs/releases/
```

<!-- autoplan-accepted:dx -->
- **(DX review obligations; they sit after the CEO block in the Implementation plan.)**
- **Prerequisites and bootstrap:**
  - `scripts/bootstrap` runs `scripts/doctor --prereqs` first. It stops when the macOS or Xcode 26 version is
    wrong, or Homebrew, `claude` or disk space is missing, naming each item with its install command.
  - Bootstrap is idempotent and prints `[n/5] <step>`. On failure it names the step, the command that failed and
    the command to re-run.
  - Test: run bootstrap twice on a prepared tree; nothing changes the second time.
- **Script contract** for bootstrap, doctor, reset, install, eval and record-fixtures:
  - exit codes 0, 1 and 2 (usage);
  - errors on stderr as `HQ-<AREA>-<NNN>: …`, then a `Fix:` line and a `Docs: docs/errors.md#<code>` line;
  - `--help` on every script.
  - `scripts/reset` prints the exact folders first and takes `--yes`. With no terminal and no `--yes`, it exits
    2 with "re-run with --yes".
  - Tests: each script's `--help`, and reset with no terminal.
- **Docs from day one:**
  - `README.md` in M1 with copy-paste blocks (prerequisites, bootstrap, doctor, build/test, and the demo goal
    once it exists);
  - `ARCHITECTURE.md` with one Paths and flags table. Final casing: `Staff/`, `Company/`, the `~/HQ/…` and
    `~/Library/Application Support/HQ/…` folders;
  - `docs/errors.md`, started with the first error path;
  - the owner's runbook, started in M3;
  - all of them finished in M8.
- **Data roots:** `HQ_DATA_ROOT` and `HQ_WORK_ROOT` override the two data folders. Every test uses temporary roots,
  and a guard test fails if a test touches the real paths. The M4 eval path refusal uses the same mechanism.
- **Demo goal (the magical moment):**
  - a bundled FakeAdapter scenario in `$HQ_WORK_ROOT/demo/`: plan → work → an approval that really holds → QA
    fail then pass → Report, with no `claude` and no quota;
  - test (M2): it reaches a Report;
  - M5: the office plays it;
  - M3 first-launch readiness sheet: it runs the doctor checks and the canary, and offers **Run demo goal**
    first.
- **TTHW:**
  - target: 5 min or less, from clone (Xcode and Homebrew installed) to a finished demo Report, an estimate
    until measured;
  - measured once in M1 (bootstrap to launch) and once in M3 (clone to demo Report);
  - recorded in `docs/tthw.md`;
  - /devex-review after M3 compares the measurement with the target.
- **hq-hook bounds:**
  - `/decide` holds at most 30 s;
  - `hq-hook` has a 2 s connect timeout and a 45 s read timeout, and denies when either expires;
  - the hook timeout in the per-run settings is 60 s;
  - longer holds use deny-and-end and the Blocked/resume path;
  - the spike records the CLI's own PreToolUse-timeout behaviour under `-p --permission-mode dontAsk
    --restricted`;
  - test: the listener accepts and never answers, and `hq-hook` denies within 45 s.
- **Deny templates for agents:** one fixed template per deny class (deny-outright, outside the workspace,
  network, no handshake, Pause, budget, Inbox denied). Each has the code, the reason, the allowed alternative and
  "do not retry this command", and each is tested.
- **Fixtures:**
  - every recorded fixture goes through the `Redactor` and a path normaliser (`$HOME` becomes `~`, the
    username becomes `<user>`);
  - the pre-commit hook fails on key-shaped strings under `Tests/Fixtures/`;
  - a test runs the `Redactor` over every fixture and expects no change.
  - `scripts/record-fixtures --confirm` replaces `doctor --record`. It prints the expected quota use, writes only
    under `Tests/Fixtures/claude-<version>/`, and refuses unless the canary passed for that version.
  - The canary-failed banner's fix line is "stay on the previous version (pin command), or wait; HQ re-runs the
    canary on the next CLI update".
- **CEO plan repair:**
  - each re-ask lists `<json path>: <bad value>: <rule>; <valid example>`, and the problem card shows the same
    list;
  - the plan JSON Schema is published at `Packages/HQEngine/Schemas/plan.schema.json` with an annotated
    example, and a test checks that the example validates;
  - role cards get a front-matter schema, one full example and field-level load errors.
- **Recovery cards:**
  - **HQGit failure:** the code, the git command and exit code, and the redacted message, with Retry (at most 2)
    and Open worktree in Finder.
  - **Non-git Merge copy-back:** a transaction. A manifest is written first. On a partial failure, the card
    lists the files copied and not copied, and offers Restore from backup. Retry only after that is reconciled.
    Test: a failure injected at file N.
  - **Database write failure:** the banner shows the SQLite code, the free disk space, the database path and
    Open HQ data folder. A write probe runs every 30 s, backing off to 5 min.
  - **Migration:** if the backup copy fails, the migration doesn't run. If the migration fails, the backup is
    restored, starts stay paused, and the banner names the version. Both paths have tests.
  - **Crash or parse failure:** the card shows the session ID, the log path and the last 20 redacted lines.
    **Copy diagnostics** copies a redacted bundle.
  - **Retry bounds:**
    - safety hooks not loading: at most 2 automatic retries, then an Inbox card;
    - usage-limit wake: backoff of 15, 30, then 60 min, and after 4 tries an Inbox card.
  - **Merge conflicts:**
    - a conflict only in the task's own `touches[]` files goes back once to that task's owner;
    - any other conflict becomes a card with the files, both branches and a suggested owner.
  - **Banners:** each has its code and a "last checked" time.
- **Finding the CLI:** HQ resolves `claude` through the login-shell `command -v`, then `~/.local/bin`,
  `/opt/homebrew/bin` and the npm global path. A Settings override wins. `doctor` and the Staff window show the
  resolved path and version.
- **Names:**
  - the CEO block's "Stop everyone" kill switch is renamed **Emergency stop** (it pauses all and revokes all
    grants);
  - **Pause everyone** only pauses and keeps grants;
  - both are in the menu bar and defined in the README's controls table.
- **Evals:** `scripts/eval --smoke|--full --confirm-quota` prints the expected quota and writes to
  `Evals/results/<date>/`.
- **No override on purpose**, stated in the README: the CLI canary, the deny-outright class, `--restricted`, and
  the cap of 3 before gate 4.
<!-- /autoplan-accepted:dx -->

#### Implementation Tasks (DX review)
- [ ] **T1 (P1, human: ~3h / CC: ~15min)** — Fixtures — redaction, path normaliser, pre-commit secret check, Redactor-idempotence test
  - Surfaced by: Pass 3 — CAP4:fixtures:redaction
  - Files: `Packages/HQEngine/Tests/Fixtures/`, `scripts/record-fixtures`, `.githooks/pre-commit`
  - Verify: `xcodebuild test` (FixtureRedactionTests); commit a planted fake key and see the hook fail
- [ ] **T2 (P1, human: ~4h / CC: ~20min)** — hq-hook — connect/read timeouts, hook timeout 60 s, spike records CLI timeout behaviour
  - Surfaced by: Pass 3 — CAP4:hq-hook:/decide channel
  - Files: `Sources/hq-hook/`, `Packages/HQEngine/Sources/HQListener/` and `HQApprovals/` (eng correction: no `HQHooks` module), `Spikes/claude-headless/`
  - Verify: the never-answering listener test denies within 45 s
- [ ] **T3 (P1, human: ~2h / CC: ~10min)** — Scripts — record-fixtures split out, gated on the canary; canary fix line
  - Surfaced by: Pass 3 — CAP4:canary→doctor --record:fix
  - Files: `scripts/record-fixtures`, `scripts/doctor`, canary banner
  - Verify: record-fixtures exits 1 with HQ-CLI code when the canary failed
- [ ] **T4 (P1, human: ~3h / CC: ~15min)** — Scripts — script contract, reset `--yes`, bootstrap prerequisite check, idempotence
  - Surfaced by: Pass 3 — CAP4:scripts/reset:channel; Pass 1 prerequisites
  - Files: `scripts/*`
  - Verify: `scripts/reset </dev/null` exits 2; bootstrap twice is a no-op
- [ ] **T5 (P1, human: ~4h / CC: ~20min)** — Engine — demo goal scenario + readiness sheet + TTHW record
  - Surfaced by: Pass 1 — magical moment not in any milestone
  - Files: `Packages/HQEngine/Sources/HQAdapters/Scenarios/demo.json`, app first-launch sheet, `docs/tthw.md`
  - Verify: DemoGoalTests reaches a Report; TTHW measured and recorded
- [ ] **T6 (P2, human: ~4h / CC: ~20min)** — Errors — `docs/errors.md` catalog, deny templates, repair re-ask format, card fields
  - Surfaced by: Pass 3 — CAP6 deny/repair/HQGit/crash/db/migration items
  - Files: `docs/errors.md`, `HQApprovals` (eng correction: was `HQHooks`), `HQOrchestrator`, cards
  - Verify: one test per deny template; repair re-ask snapshot test; migration-failure restore test
- [ ] **T7 (P2, human: ~3h / CC: ~15min)** — Orchestrator — non-git Merge transaction with manifest and Restore from backup
  - Surfaced by: Pass 3 — CAP6:non-git Merge copy-back:recovery
  - Files: `HQOrchestrator` merge, `HQGit`
  - Verify: injected failure at file N, then Restore leaves the owner's folder byte-identical
- [ ] **T8 (P2, human: ~2h / CC: ~10min)** — Config — `HQ_DATA_ROOT`/`HQ_WORK_ROOT` + guard test; CLI path resolution
  - Surfaced by: Pass 6 (data roots); Pass 2 (GUI PATH)
  - Files: `HQModel` paths, adapter launcher, Settings
  - Verify: RealPathsGuardTests; doctor prints the resolved `claude` path
- [ ] **T9 (P2, human: ~3h / CC: ~15min)** — Docs — README (M1), ARCHITECTURE Paths and flags table, runbook (M3), plan and role-card schemas
  - Surfaced by: Pass 4 — docs only in M8
  - Files: `README.md`, `ARCHITECTURE.md`, `docs/runbook.md`, `Packages/HQEngine/Schemas/`
  - Verify: the example plan and example role card validate in tests
- [ ] **T10 (P3, human: ~1h / CC: ~5min)** — Naming — Emergency stop vs Pause everyone; `Staff/` casing; `scripts/eval`
  - Surfaced by: Pass 2 — near-identical control names, inconsistent casing, no eval runner
  - Files: menu bar, README controls table, `scripts/eval`
  - Verify: grep finds no "Stop everyone"; `scripts/eval --help`

#### DX Review Scorecard
```
+====================================================================+
|              DX PLAN REVIEW — SCORECARD                             |
+====================================================================+
| Dimension            | Score  | Prior  | Trend  |
|----------------------|--------|--------|--------|
| Getting Started      |  8/10  |  4/10  |  ↑     |
| API/CLI/SDK          |  8/10  |  5/10  |  ↑     |
| Error Messages       |  7/10  |  3/10  |  ↑     |
| Documentation        |  8/10  |  3/10  |  ↑     |
| Upgrade Path         |  8/10  |  7/10  |  ↑     |
| Dev Environment      |  8/10  |  5/10  |  ↑     |
| Community            |  7/10  |  7/10  |  =     |
| DX Measurement       |  7/10  |  2/10  |  ↑     |
+--------------------------------------------------------------------+
| TTHW                 | ~5 min est. | ~12–20 min est. | ↑            |
| Competitive Rank     | Competitive (estimated, unmeasured)         |
| Magical Moment       | designed via FakeAdapter demo goal          |
| Product Type         | CLI tool + agent platform (one owner)       |
| Mode                 | POLISH                                      |
| Overall DX           |  8/10  |  4/10  |  ↑     |
+====================================================================+
| DX PRINCIPLE COVERAGE                                               |
| Zero Friction      | covered (prereq check, demo needs no quota)    |
| Learn by Doing     | covered (demo goal, example plan/role card)    |
| Fight Uncertainty  | covered (codes, Fix lines, retry bounds)       |
| Opinionated + Escape Hatches | covered (data roots, CLI override; no-override list) |
| Code in Context    | covered (README copy-paste blocks)             |
| Magical Moments    | covered (an approval visibly holds)            |
| Agents Are Users   | covered (deny templates, no-terminal rules)    |
+====================================================================+
```
"Prior" is this review's pre-fix score; there's no earlier DX review. Error Messages and DX Measurement stay at
7 until the codes and timings exist in code, because scores aren't measured success. No dimension is below 6,
and TTHW is not over 10 min (estimated).

**Unresolved decisions (DX):** none. Every finding was auto-decided under /autoplan (Decision Audit Trail rows
24–30). Per-goal overrides went to TODOS.md.

### Eng review: Step 0, Scope Challenge (via /autoplan, 2026-12-19)

**Target:** `docs/plan.md` → Implementation plan, as amended by the CEO and DX phases. The repo is docs-only.
`git ls-files` shows CLAUDE.md, HQ-BUILD-PROMPT.md, START-HERE.md, Start-HQ.command, TODOS.md and docs/*, so
every code path is proposed and none exists yet.

**What already solves each sub-problem (reuse, not rebuild):**
- **Agent runtime:** the `claude` CLI 2.1.353. It already provides headless runs, sessions and resume, hooks, the
  sandbox and per-tool allowlists. HQ only orchestrates.
- **Planning methodology:** gstack 1.104, through skill discovery.
- **Persistence:** GRDB (MIT), for migrations and observation.
- **Office scene:** SpriteKit/GameplayKit (`GKStateMachine`, `GKGridGraph`).
- **Hook listener:** Network.framework `NWListener`.
- **Notifications:** `UNUserNotificationCenter`.
- **Login Item:** `SMAppService`.
- **Project tooling:** XcodeGen, SwiftLint and swift-format, all from Homebrew and free.

The lean-on-the-CLI audit in M3 already asks whether `claude --worktree` and similar features can replace HQ code.

**Minimum changes:** the milestone order already puts the smallest useful thing first: the engine on fakes, then
one real adapter. Nothing can be cut without dropping a brief requirement. The scope stays as it is (an
/autoplan override: never reduce).

**Complexity check** [estimated, from the plan]: about 60 or more new files, plus 9 package modules, 2 targets,
4 scripts and more than 20 new types. That trips the gate at 8 or more files or 2 or more new classes, so the
structure selector `plan-eng-review-structure` applies.
- **Original arrangement:** 9 modules in `HQEngine`: `HQModel`, `HQStore`, `HQAdapters`, `HQOrchestrator`,
  `HQGit`, `HQApprovals`, `HQListener`, `HQMemory` and `HQUsage`.
- **Smaller arrangement:** 6 modules. `HQMemory` moves into `HQStore`, `HQUsage` into `HQOrchestrator`, and
  `HQListener` into `HQApprovals`.
- **Auto-decided: Original arrangement** (P5, explicit over clever). `HQApprovals` stays pure and table-testable,
  separate from the `HQListener` network I/O. `HQUsage` owns the sleep/wake timers and the power assertion,
  which the orchestrator shouldn't. Both arrangements keep every approved feature, contract and fix. Pending
  remedies not decided here: the Section 1–4 findings.

**Scope Challenge result:** scope accepted as-is (MODE FULL_REVIEW).

**Search check:** the patterns are standard Apple-platform practice: an NWListener localhost server, a GRDB
`ValueObservation` feeding SwiftUI, SpriteKit inside a `SpriteView`, and structured concurrency with a
task-group cap. [Layer 1] Nothing new needs a search beyond the CEO and DX research.

**Distribution check:**
- personal use only: no CI, no notarisation and no public channel (gate 2);
- the install path is `scripts/install` or Sparkle (gate 1 Q3);
- arm64 only, macOS 26 or later.

**TODOS cross-reference:** nothing in TODOS.md blocks this plan. Every entry (the `hq` CLI, taste learning,
delights, the iPhone companion, the replay viewer, per-goal overrides) is a post-M8 or a later-milestone
addition.

**Premise table** (claims the engineering plan depends on):

| # | Premise | Claim | Receipt | Verdict |
|---|---|---|---|---|
| e1 | `claude` flags exist | all of `-p`, `--output-format`, `--session-id`, `--restricted`, `--tools`, `--allowedTools`, `--disallowedTools`, `--permission-mode dontAsk`, `--strict-mcp-config`, `--append-system-prompt`, `--settings`, `--add-dir`, `--model`, `--resume`, `--max-budget-usd`, `--verbose` | .gstack/tmp/autoplan/claude-help-2.1.353.txt:10,26,29,40,86,134,138,149,154,174,198,229,233,235,261,264 | true |
| e2 | `--permission-prompt-tool` is a flag | only named inside `--permission-prompts` | .gstack/tmp/autoplan/claude-help-2.1.353.txt:158-160 | unverified (P8 spike) |
| e3 | the per-hook `timeout` setting exists and the CLI's behaviour on timeout is known | not in `--help` | .gstack/tmp/autoplan/claude-help-2.1.353.txt:233 (only `--settings`) | unverified (DX spike item) |
| e4 | the sandbox settings keys work under `-p --restricted` | design doc [spike] P7 | docs/designs/hq.md (Approval and safety contract) | unverified (P7 spike) |
| e5 | Mac platform: "macOS 26 / Xcode 26" | the build Mac runs newer versions of both; a macOS 26 deployment target builds here | `sw_vers`, `xcodebuild -version` (probe 2026-12-19) | finding: say "26 or later" |
| e6 | brew tools are installable for free | Homebrew 7.0.16 present; xcodegen, swiftlint and swift-format absent (bootstrap installs them) | `command -v` probe 2026-12-19 | true |
| e7 | there is no remote, so nothing can be pushed | `git remote` is empty | `git remote` probe 2026-12-19 | true |

**Reality rows:**
- **premise-table:** 7 rows; 3 unverified (e2, e3 and e4, all spike items), 1 finding (e5).
- **already-done:** there is no remote or base log to fetch, and the local history holds only M0 planning
  commits.
- **surface-check:** 16 of the 17 named CLI flags verified; `--permission-prompt-tool` is unverified and stays a
  spike.
- **binding-decisions:** `gstack-decision-search` returned nothing. The binding decisions are the gate 1
  questions and the taste decisions d1–d4 in this plan; no default overrides them.
- **numbers:** the counts are estimates. TTHW and the CPU/fps budgets are targets, `[re-measure before gate]`.
- **deferred-asks:** the brief's M0–M8 asks are all present. The deferrals (the replay viewer, per-goal
  overrides, the `hq` CLI, taste learning, the iPhone companion) are listed in TODOS.md.
- **pr-count:** there is no ship-policy, so the default is one PR per wave. No remote exists until gate 2;
  `/gstack-ship` writes `docs/releases/Mn.md`, with one local release commit per milestone.

REALITY: premise-table finding 7 premises, unverified=3, e5 says macOS/Xcode 26 but the build Mac runs newer ones (.gstack/tmp/autoplan/claude-help-2.1.353.txt:158)
REALITY: already-done pass no remote and no prior implementation; only M0 planning commits (docs/plan.md:1)
REALITY: surface-check finding 16/17 flags verified; --permission-prompt-tool only inside --permission-prompts (.gstack/tmp/autoplan/claude-help-2.1.353.txt:160)
REALITY: binding-decisions pass none logged; gate 1 Q1-Q14 and d1-d4 bind (docs/designs/hq.md:146)
REALITY: numbers pass counts and budgets tagged estimated, re-measure before gate (docs/plan.md:82)
REALITY: deferred-asks pass every deferral listed in TODOS.md with a reason (TODOS.md:3)
REALITY: pr-count pass default one PR per wave; no remote until gate 2, releases in docs/releases/ (CLAUDE.md:17)

### Eng review: dual voices and consensus

**Outside voice (Codex, eng):** unavailable. Codex isn't installed, so there was no outside process and there is
no outside coverage for this phase.

**Claude subagent (eng, independent review):** completed. Its input hash `eng 25afca28…6d81` matches the snapshot.
It found 3 critical issues (A1, S1, and E1 counted as critical in its top 5), 12 high, 14 medium and 3 low, 32 in
all.

```
ENG DUAL VOICES — CONSENSUS TABLE:
  Dimension                           Claude  Codex  Consensus
  1. Architecture sound?               no (A1) N/A    N/A (one voice)
  2. Test coverage sufficient?         no (T1-T6) N/A N/A
  3. Perf risks + budget/bench named?  partly (E2) N/A N/A
  4. Security threats covered?         no (S1,S2) N/A N/A
  5. Error paths handled?              partly (E3-E5) N/A N/A
  6. Deployment risk manageable?       yes     N/A    N/A
Missing voice = N/A. Single-voice critical findings: A1, S1, E1, all accepted and flagged at the gate.
```

### Eng review: Section 1, Architecture

```
                       ┌──────────────────────────── HQ.app (SwiftUI, MenuBarExtra, SpriteView) ───────────────┐
                       │  Office scene ◄── HQStore observations (throttled 200 ms)    Inbox / Reports / Staff   │
                       └──────────────▲──────────────────────────────────────────────────────┬──────────────────┘
                                      │ read-only observation                                │ owner actions
┌─────────────────────────────── Packages/HQEngine ──────────────────────────────────────────▼─────────────────┐
│ HQModel (types, HQPaths, Timeouts, Clock)   ◄── every module                                                  │
│ HQOrchestrator ──► WorkspaceProvider ──► HQGit ──► ~/HQ/repos/<goal> clone ──► ~/HQ/worktrees/<goal>/<task>   │
│       │      └──► DecisionGate ──► HQApprovals.DecisionEngine (actor; owns grants, budget, Pause, kill switch) │
│       │      └──► UsageMeter ──► HQUsage (limits, shared wake timer, power assertion, quota reserve)          │
│       └──► HQAdapters (AgentAdapter: Fake | ClaudeCode | Codex | Gemini) ──► claude child in its own PGID   │
│ HQStore (GRDB, online backup, coarse events)   HQMemory (handbook, notes)                                  │
│ HQListener (NWListener 127.0.0.1, transport only) ──► DecisionEngine                                      │
└──────────────────────────────────────────▲─────────────────────────────────────────────────────────────────┘
                                           │ /event, /decide (session token + caller PID in the session's PGID)
              hq-hook (stdin JSON → POST → decision; 2 s connect / 45 s read; denies on every error)
                                           ▲
              claude -p … --restricted --settings <per-run hooks + sandbox> (agent Bash: no loopback)
Owner's repo ◄── only HQ's approved Merge (fetch hq/<goal>/main from the clone, preflight, merge)
HQTestSupport (DecisionInjector, fakes) ── linked by tests/previews only;  hq-engine-testhost ── kill tests only
```

Findings (Confidence Calibration):
- `[CRITICAL] (confidence: 8/10)` docs/plan.md:109. Before the fix: "`~/HQ/worktrees/<goal>/<task>` … made from the
  goal branch". Worktrees of the owner's repo write to the owner's `.git` (refs, objects, hooks), so the agent
  sandbox would need write access to `main`'s refs, and the owner's hooks would run on agent commits. **Accepted
  (A1):** the HQ-owned clone in `~/HQ/repos/<goal>`, `core.hooksPath` emptied, the exact write allowlist, and a
  spike item.
- `[CRITICAL] (confidence: 8/10)` docs/designs/hq.md:146 (approval contract: per-session tokens through the hook
  env). The agent's own Bash can read the env and call `/decide`. **Accepted (S1):** no loopback for agent Bash, a
  deny-outright rule, a caller-PID check against the session's process group, no tokens in worktree files, and a
  spike item.
- `[INFORMATIONAL] (confidence: 7/10)` A2: the decision state races with UI actions. **Accepted:** the
  `DecisionEngine` actor and the compare-and-set grant consumption.
- `[INFORMATIONAL] (confidence: 6/10)` A3: orchestrator coupling. **Accepted:** narrow protocols at the orchestrator
  edge.
- `[INFORMATIONAL] (confidence: 6/10)` A4: a listener restart blocks every running session. **Taste d5 (gate 1
  Q15):** the provisional default rebinds the same port and reloads the tokens. The Unix socket is an owner
  choice, because the guardrail names 127.0.0.1.
- `[INFORMATIONAL] (confidence: 6/10)` A5: resume can change the session ID. **Accepted:** store the init-event
  ID, plus a fresh-run fallback.

**Two shapes:**
- **Shape A (chosen):** the decision state is owned by one actor in `HQApprovals`, and the listener is a thin
  transport.
- **Shape B:** the listener owns its own decision cache, and the orchestrator owns the grants.

B splits ownership: the grant state would live in two modules (red flag 5). A hides the whole `/decide` order,
the grant consumption and the held-request recheck behind one `decide(_:) async -> Decision`, so it is deeper.

Red-flag screen of shape A:
- *split ownership*: fixed by the actor;
- *hand-synced list*: the deny classes and the `docs/errors.md` codes must come from one Swift enum, with the
  doc generated from it, or a test fails when they disagree. This is added to the accepted block;
- *importable internals*: `HQTestSupport` is guarded by the dependency check.

No shallow, pass-through or temporally split modules were found.

**Production failure per new path:**
- clone: disk full during the clone becomes an HQGit card;
- listener: a port-rebind failure becomes the `Blocked(.hooks)` path;
- process group: a `killpg` on a group that has already exited is ignored and logged;
- online backup: a failure blocks the migration.

**Distribution:** local build only. `scripts/install` or Sparkle is decided at gate 1, there is no CI until gate
2, and the build is arm64 for macOS 26 or later.

Dispositions: A1, S1, A2, A3 and A5 accepted. A4 goes to taste d5.

### Eng review: Section 2, Code quality

- `[INFORMATIONAL] (confidence: 7/10)` H2: wall-clock calls scattered through the engine make the tests
  non-deterministic. **Accepted:** an injected `Clock`, one `Timeouts` value, and a lint ban on `Task.sleep` and
  `Date()`.
- `[INFORMATIONAL] (confidence: 7/10)` T5/hand-synced list: the plan schema versus the Swift validator, and the
  deny classes versus `docs/errors.md`. **Accepted:** the validator is authoritative and checked against a shared
  corpus; the error codes come from one Swift enum.
- `[INFORMATIONAL] (confidence: 6/10)` E10: whether a plan "has a UI" was left to judgement. **Accepted:** an
  explicit `ui` field.
- **Correction (factual, no behaviour change):** the DX tasks T2 and T6 name `HQHooks`. The architecture's modules
  are `HQApprovals` (rules and the `DecisionEngine`) and `HQListener` (transport). Read `HQHooks` as those two.
- **Shared code:** there are no first-party callers yet (greenfield), so no extraction is proposed. The
  `Redactor` and `HQPaths` are single shared owners by design.

Dispositions: all accepted.

### Eng review: Section 3, Tests

Framework: Swift Testing, swift-snapshot-testing and XCUITest (docs/plan.md, Architecture). No tests exist yet;
every path below is proposed.

```
CODE PATHS (proposed)                                         USER FLOWS
[+] HQOrchestrator                                            [+] Goal → Report (fake)
  ├── plan validation + repair re-ask ──── [GAP→unit] corpus    ├── [GAP→E2E] demo goal reaches Report
  ├── scheduler cap (all live claude count) [GAP→unit]          ├── [GAP→E2E] approve → merge (XCUITest)
  ├── merge: clone fetch + preflight ────── [GAP→unit] dirty/rebase/behind
  ├── non-git copy-back 3-way ──────────── [GAP→unit] owner-edited file, failure at file N, restore
  ├── recovery table (14 states) ───────── [GAP→E2E] testhost SIGKILL per state + orphan grandchild
  └── resume: init-event id, session-not-found fallback [GAP→unit]
[+] HQApprovals.DecisionEngine                                [+] Approval
  ├── /decide order (8 steps) ──────────── [GAP→unit] table-driven   ├── [GAP→E2E] held approval, owner Allow
  ├── held-request recheck (Pause/kill/budget) [GAP→unit] race via actor ├── [GAP→UI] notification Allow needs unlock
  ├── single-use grant CAS ─────────────── [GAP→unit] double-consume  └── [GAP→UI] Always not offered in notification
  └── grant matcher (shell lexer) ──────── [GAP→unit] compound-command corpus
[+] HQListener / hq-hook                                      [+] Error states
  ├── wrong token / unknown session / foreign PID [GAP→unit]   ├── [GAP→unit] each deny template text + code
  ├── never-answering listener → deny ≤ 45 s (injected) [GAP→unit] ├── [GAP→unit] db write banner + probe backoff
  ├── restart: same-port rebind, token reload, 3 live sessions [GAP→E2E] └── [GAP→unit] migration fail → restore
  └── agent curl to 127.0.0.1 denied ───── [GAP→spike/live]
[+] HQAdapters.ClaudeCode                                      [+] First launch
  ├── stream reader: >1 MB line, split UTF-8 [GAP→unit]         └── [GAP→UI] readiness sheet → Run demo goal
  ├── tolerant mode: unknown permission/result ≠ success [GAP→unit]
  ├── process group spawn + killpg grandchild [GAP→unit]
  └── canary checks (4) ────────────────── [GAP→fixture]
[+] HQStore: online backup with uncheckpointed WAL [GAP→unit]; redact-before-write [GAP→unit]
[+] HQPaths guard + real-dir unchanged ────── [GAP→suite]
LLM: CEO prompts and role cards [→EVAL] 5-goal smoke on change; full 20 on demand (M4)
COVERAGE: 0/38 paths tested (greenfield)  |  every path has a planned test below  |  GAPS: 38 planned (9 E2E/UI, 1 eval)
```

Every proposed test passes the value bar. Each protects a contract named in the plan, would fail on a credible
regression (an inverted guard, a removed group kill, a plain file copy instead of the backup API), and is new
because there are no tests yet. None needs a production seam beyond the injected `Clock`, `Timeouts`, `HQPaths`
and `hq-engine-testhost`, which production also uses or which are their own test-only targets.

**Regression rule:** there is no existing behaviour to regress (greenfield), so no regression contract applies.
**Tests made obsolete:** the release-build symbol check for `DecisionInjector` (from the CEO block) is replaced by
the dependency check.

Test plan artifact: `~/.gstack/projects/hq/main-eng-review-test-plan-20261219-*.md` (written; see Completion
summary).

Dispositions: T1–T6 accepted. E1–E9 accepted, with tests as listed.

### Eng review: Section 4, Performance

- `[INFORMATIONAL] (confidence: 7/10)` E2: `stream-json --verbose` from up to 3 sessions (10 employees at idle)
  can produce tens of events per second [estimated]. Writing each one to SQLite and pushing each through
  observation into SpriteKit threatens the "under 1% idle CPU" and "60 fps with 10 employees" budgets
  (docs/plan.md, M5 and M6 checks). **Accepted:**
  - raw stream to a log file;
  - coarse events in SQLite;
  - a 200 ms observation throttle;
  - log retention.

  Budget: the Instruments checks already named in M5 and M6 are the benchmark step. Re-measure before the gate.
- **Index needs** (carried from CEO Section 7):
  - `events(goal_id, seq)` and `events(task_id, seq)`;
  - `tasks(goal_id, state)`;
  - `approvals(state, created_at)`;
  - `grants(employee, tool, used_at)`.

  These are added to the M2 migration v1 in the accepted block.
- **The inspector live log** reads the session log file's tail, never the whole file.
- No N+1 risk: the UI reads by observation, not in loops.

Dispositions: accepted.

### Eng review: required outputs

**NOT in scope (eng):**
- a Unix domain socket listener, which is an owner choice (d5) because of the guardrail wording;
- a JSON Schema validator library, avoided by making the Swift validator authoritative;
- CI, until gate 2;
- generating the schema from the Codable types, because the corpus check is enough;
- Sparkle versus `scripts/install`, which is gate 1 Q3.

**What already exists:** see Step 0 above: the `claude` CLI features, gstack, GRDB (now also its online backup),
SpriteKit/GameplayKit, `NWListener`, `UNUserNotificationCenter` (with `.authenticationRequired`), `posix_spawn`
process groups and `SMAppService`.

**Failure modes registry:**

| Path | Realistic failure | Test | Handling | User sees | Critical gap? |
|---|---|---|---|---|---|
| clone per goal | disk full / huge repo | unit | HQGit card + Retry | clear card | no |
| agent commit | sandbox denies the clone's `.git` | spike + live | spike blocks M3 | re-plan | no |
| Merge into owner repo | dirty tree / rebase in progress | unit | refuse with reason | card | no |
| non-git copy-back | owner edited a file meanwhile | unit | conflict list | card | no |
| `/decide` | agent forges a call with its env token | unit + spike | PID-in-PGID check, loopback denied | deny | no |
| grant match | compound command smuggled | unit corpus | Inbox | Inbox card | no |
| held `/decide` | listener never answers | unit | hq-hook denies ≤ 45 s | Blocked card | no |
| listener restart | port taken | E2E | new port → Blocked(.hooks) | banner | no |
| kill / Emergency stop | grandchild survives | unit | killpg | state change | no |
| stream reader | 2 MB line / split UTF-8 | unit | buffered reader | nothing | no |
| migration | WAL not in a plain copy | unit | online backup + integrity check | banner on failure | no |
| usage limit | account-wide limit, one employee sleeps | unit | all sharing employees sleep | zzz | no |
| CLI lookup | login shell hangs | unit | 3 s timeout, cached path | doctor shows it | no |
| notification Allow | used from the lock screen | UI | `.authenticationRequired` | unlock prompt | no |
| tolerant parsing | unknown result read as success | unit | treated as unknown, never success | "?" | no |

Critical gaps: **0**. Every path has a planned test, handling, and an error the user can see.

**Worktree parallelization strategy** (for building HQ itself):

| Step | Modules touched | Depends on |
|---|---|---|
| M1 skeleton + scripts + docs | project.yml, scripts/, docs/ | — |
| HQModel + HQPaths + Clock | Packages/HQEngine/HQModel | M1 |
| HQStore + migrations + backup | HQStore | HQModel |
| HQGit (clone, worktrees, merge preflight) | HQGit | HQModel |
| HQApprovals DecisionEngine + lexer | HQApprovals | HQModel, HQStore |
| HQOrchestrator + FakeAdapter + testhost | HQOrchestrator, HQAdapters, HQTestSupport | HQStore, HQGit, HQApprovals |
| HQListener + hq-hook | HQListener, hq-hook | HQApprovals |

**Parallel lanes:**
- Lane A: HQStore, then HQApprovals.
- Lane B: HQGit.
- Lane C: HQListener and `hq-hook`, after A.

**Execution order:** launch A and B after HQModel, merge both, then HQOrchestrator and C. Conflict flag: HQModel is
shared, so it is sequenced first. That makes 3 lanes, 2 parallel and 1 sequential.

<!-- autoplan-accepted:eng -->
- **(Eng review obligations; they sit after the CEO and DX blocks in the Implementation plan.)**
- **Git isolation (A1):**
  - each git goal gets an HQ-owned clone at `~/HQ/repos/<goal>` (`--no-hardlinks`, with `core.hooksPath` set to
    an empty HQ folder), and worktrees come from that clone;
  - the sandbox write allowlist is the worktree, the clone's `.git` and HQ's scratch folder;
  - Merge fetches `hq/<goal>/main` into the owner's repo only after Inbox approval, with a preflight (clean
    tree, no operation in progress, ahead/behind) that refuses a dirty tree;
  - spike item: a commit works under that allowlist.
  - Tests: the preflight refuses dirty/rebase/merge states; the owner's `.git` is unchanged before Merge.
- **Listener security (S1):**
  - agent Bash is denied loopback and the listener port by the sandbox network policy;
  - a deny-outright rule covers `curl`, `nc`, `python` and similar aimed at 127.0.0.1;
  - tokens are never written under a worktree;
  - `/decide` requires the caller PID to be inside the session's stored process group.
  - Spike items: hooks run outside the Bash sandbox and still reach the listener; PreToolUse fires for tools on
    `--allowedTools` (if not, those tools leave the static list).
  - Tests: a forged call from a foreign PID is denied; an agent curl to 127.0.0.1 is denied (spike or live).
- **Process groups (E1):**
  - each run is spawned in its own process group, and its PGID is stored with the PID and start time;
  - stop, orphan cleanup and Emergency stop use `killpg` (SIGINT, then SIGTERM after 5 s);
  - Emergency stop also ends the running groups.
  - Test: the grandchild is gone before resume.
- **DecisionEngine (A2):** one actor in `HQApprovals` owns the decision state and the `/decide` order. Single-use
  grants are consumed by a compare-and-set inside one GRDB transaction. The race test runs through the actor.
  `HQListener` is transport only.
- **Grant matching (S2):** a POSIX shell lexer; only simple commands match a persistent grant; compound commands
  go to the Inbox. Covered by a table-driven corpus.
- **Listener restart (A4, taste d5, provisional, gate 1 Q15):** rebind the same 127.0.0.1 port and reload the
  tokens first; a new port only if that fails, and those sessions take `Blocked(.hooks)` without using automatic
  retries. The alternative, a Unix socket at `$HQ_DATA_ROOT/run/hook.sock`, needs the owner's yes. Test: a restart
  with 3 live sessions keeps them working.
- **Session identity (A5):** store each run's init-event session ID. If resume fails, run one fresh run with a
  context summary, then show a card. Resume prompts include `git status` and a diff summary, and QA always runs
  after a resume.
- **Event volume (E2):**
  - the raw stream goes to a per-session log, redacted before writing, and only coarse events go to SQLite;
  - a 200 ms observation throttle;
  - raw logs are deleted 30 days after the goal is merged or discarded;
  - the reader handles lines over 1 MB and split UTF-8;
  - indexes in migration v1: `events(goal_id, seq)`, `events(task_id, seq)`, `tasks(goal_id, state)`,
    `approvals(state, created_at)` and `grants(employee, tool, used_at)`.
  - The inspector tails the log file.
- **Backups (E3):** the migration backup uses GRDB's online backup plus `PRAGMA integrity_check`, never a file
  copy; this replaces the CEO block's "copied to". Test: an uncheckpointed WAL is preserved.
- **Non-git copy-back (E5):** content hashes at copy time and a three-way check at Merge, with owner-changed files
  shown as a conflict list. Limits of 2 GB and 50,000 files, and ignore patterns. Test: an owner-edited file
  becomes a conflict, never an overwrite.
- **Scheduling (E6, E7, E8, E10):**
  - a conservative `touches[]` overlap check, with the actual diff compared against it;
  - every live `claude` process counts against the cap, and the canary blocks starts while it runs;
  - limits sleep every employee sharing the brain and model, on one shared wake timer;
  - plans carry an explicit `ui` field.
- **CLI lookup (E9):** `$SHELL -l -c` with a 3 s timeout, stdin from `/dev/null`, a sentinel, and a cached result.
- **Test infrastructure (T1–T4, H2):**
  - `hq-engine-testhost` runs the kill-per-state tests;
  - an injected `Clock` and one `Timeouts` value, also passed to `hq-hook` in tests;
  - a lint ban on `Task.sleep` and `Date()` in `HQEngine`;
  - slow-tag real-duration tests;
  - `HQPaths` traps in tests when the roots are unset, and a suite check confirms the real folders are
    unchanged;
  - `DecisionInjector` lives in `HQTestSupport`, with a dependency check that the release target doesn't link it.
    This replaces the CEO block's symbol check.
- **Single sources (T5):**
  - the Swift plan validator is authoritative, and a shared corpus checks `plan.schema.json` against it;
  - the deny classes and the error codes come from one Swift enum, and a test fails if `docs/errors.md`
    disagrees.
- **Notifications (S3):** Allow is `.authenticationRequired`, and "Always for this employee" is never a
  notification action. Test: a UI test of the notification category.
- **Redaction (S4):** the `Redactor` runs before every write (events, logs, diagnostics, export), and its patterns
  include HQ's own tokens. Test: a planted token never reaches disk.
- **Report links (S5):** only `https` links, plus `file` links under `~/HQ`.
- **Deny templates (S7):** the `awaiting-approval` class says "End your turn; you will be resumed if the owner
  approves", and the resume message names the now-allowed command.
- **Tolerant parsing (H4):** an unknown permission or result event never counts as success.
- **Platform wording:** "macOS 26 or later, Xcode 26 or later".
<!-- /autoplan-accepted:eng -->

#### Implementation Tasks (Eng review)
- [ ] **T1 (P1, human: ~1d / CC: ~30min)** — HQGit — HQ-owned clone per goal, worktrees from it, Merge fetch-back with preflight
  - Surfaced by: Section 1 — A1 (worktrees of the owner's repo write to its `.git`)
  - Files: `Packages/HQEngine/Sources/HQGit/`, `HQOrchestrator` merge
  - Verify: preflight tests; the owner's `.git` is byte-identical before Merge
- [ ] **T2 (P1, human: ~1d / CC: ~30min)** — HQListener/HQApprovals — loopback deny, caller-PID check, no tokens in worktrees
  - Surfaced by: Section 1 — S1 (agent can call `/decide` with its env token)
  - Files: `HQListener`, `HQApprovals`, per-run settings builder, `Spikes/claude-headless/`
  - Verify: forged-PID test denies; spike shows agent curl to 127.0.0.1 is blocked
- [ ] **T3 (P1, human: ~4h / CC: ~20min)** — HQAdapters — process-group spawn and killpg; Emergency stop ends groups
  - Surfaced by: Section 3 — E1 (grandchildren survive kill)
  - Files: `HQAdapters` launcher, `HQOrchestrator` recovery
  - Verify: grandchild test
- [ ] **T4 (P1, human: ~1d / CC: ~30min)** — HQApprovals — DecisionEngine actor, CAS grant consumption, shell-lexer grant matching
  - Surfaced by: Section 1 — A2; Section 3 — S2
  - Files: `HQApprovals`
  - Verify: race test through the actor; compound-command corpus
- [ ] **T5 (P1, human: ~1d / CC: ~30min)** — Tests — `hq-engine-testhost`, Clock/Timeouts, HQPaths guard, HQTestSupport
  - Surfaced by: Section 3 — T1–T4, H2
  - Files: `Packages/HQEngine/Sources/hq-engine-testhost/`, `HQTestSupport`, `HQModel`
  - Verify: kill-per-state suite green; lint bans `Task.sleep`/`Date()`
- [ ] **T6 (P2, human: ~4h / CC: ~20min)** — HQStore — online backup + integrity check; coarse events, log files, indexes, retention
  - Surfaced by: Section 3 — E3; Section 4 — E2
  - Files: `HQStore`, `HQAdapters` stream reader
  - Verify: WAL backup test; >1 MB line test; Instruments idle CPU
- [ ] **T7 (P2, human: ~4h / CC: ~20min)** — HQOrchestrator — non-git three-way copy-back, touches[] check, slot rule, shared limit sleep, ui field
  - Surfaced by: Section 3 — E5–E8, E10
  - Files: `HQOrchestrator`, `HQUsage`, `HQModel` plan schema
  - Verify: owner-edited-file conflict test; cap counts review/QA runs
- [ ] **T8 (P2, human: ~3h / CC: ~15min)** — App — notification `.authenticationRequired`, no Always action, link allowlist
  - Surfaced by: Section 1 — S3, S5
  - Files: app notifications, Report renderer
  - Verify: UI test of the category; link-scheme unit test
- [ ] **T9 (P2, human: ~3h / CC: ~15min)** — HQListener — same-port rebind and token reload (d5 provisional)
  - Surfaced by: Section 1 — A4
  - Files: `HQListener`, `HQStore` sessions
  - Verify: restart with 3 live sessions
- [ ] **T10 (P3, human: ~2h / CC: ~10min)** — Engine — init-event session id + fresh-run fallback; awaiting-approval template; tolerant-mode success rule; CLI lookup timeout; error-code enum
  - Surfaced by: Sections 1–3 — A5, S7, H4, E9, hand-synced lists
  - Files: `HQAdapters`, `HQApprovals`, `docs/errors.md`
  - Verify: session-not-found test; enum-vs-doc test

#### Completion Summary (Eng review)
- Step 0: Scope Challenge — scope accepted as-is
- Reality rows: 7/7 applicable rows emitted (`PLAN_REALITY: phase=eng rows=7/7 missing=none unverified=3 verdict=complete`), 3 unverified premises
- Architecture Review: 6 issues found (A1, S1, A2, A3, A4, A5)
- Code Quality Review: 4 issues found (H2, T5, E10, hand-synced lists) + 1 factual correction
- Test Review: diagram produced, 38 gaps identified (all planned tests; greenfield)
- Performance Review: 1 issue found (E2), plus indexes
- NOT in scope: written
- What already exists: written
- TODOS.md updates: 0 new items (the Unix socket is taste d5 at gate 1, not a TODO); every earlier phase's deferrals are already in TODOS.md
- Failure modes: 0 critical gaps flagged
- Unresolved decisions: 0 in this review (d5 is a provisional taste decision for gate 1)
- Outside voice: codex, unavailable (not installed); native Claude subagent completed
- Parallelization: 3 lanes, 2 parallel / 1 sequential
- Lake Score: N/A (no Completeness-scored answers; all auto-decided)

### /autoplan final gate (Phase 4): closed at 🛑 gate 1 (2026-12-19)
The owner answered at 12:20 (`docs/gate1/owner-answers.md`). Parsed with `gstack-gate parse` (gate_rev 1):
`uc1a d1a d2a d3a d4a d5b p1a`, valid, nothing pending or unparsed. d5b (the Unix socket) is the one override and
changes the plan, so it is option B: the change is applied in "Gate 1 decisions" and M3. The owner approved p1
with the owner changes added first and said not to stop again for review, so the gate is not re-presented;
instead /plan-eng-review of the gate 1 changes runs after the M1 spike (see M1). Review logs are written with
`via: autoplan` at this commit. The text below is the record from before the answer.

#### Before the answer (held for gate 1)
Pre-Gate Verification passed: every required output exists for CEO, DX and eng, the design skip is recorded, and
`gstack-plan-reality` is complete for CEO and eng. The brief says to continue until a 🛑 gate, so the approval
gate (uc1, d1–d5, p1) is presented together with gate 1, after /design-consultation, /plan-design-review and
/design-shotgun. The owner brief is saved at `docs/gate1/autoplan-brief.md`; d1–d5 stay provisional, and uc1 and
p1 are pending until the owner answers.

### Design review (/plan-design-review, M0 step 4, 2026-12-19)
Target: this plan, against `DESIGN.md` (spec format). The UI scope is the main window (office, sidebar,
inspector), Task board, Inbox, Reports, Usage, Staff, Settings, the New goal sheet, the menu bar extra and
notifications. There is no code yet (greenfield), so there are no existing components to reuse beyond `DESIGN.md`
and the system controls. Mockups weren't generated: the designer needs an OpenAI or Gemini key, which is a gate 2
decision (money, outside service). Outside voices were skipped (Codex not installed; optional step). Per the
brief, each issue below was **auto-decided individually** with its recommended option, and each stays reversible
at gate 1. These are the owner's decisions to confirm, not approvals the owner has given.

**Step 0:** 4/10. The plan said what HQ does, and `DESIGN.md` set tokens and sprite rules, but no screen had a
hierarchy, states, journeys, sizes or accessibility. A 10 specifies all of them per surface, tied to tokens.

| Pass | Before | After | Issue (one decision each) | Decision |
|---|---|---|---|---|
| 1 Information architecture | 3 | 9 | D1: no first/second/third hierarchy or navigation model | A: "who needs you" first in three places, office second, details third; sidebar/content/inspector diagram; trunk test |
| 1 | | | D2: separate windows and New goal undefined | A: Staff ⌘⇧S, Settings ⌘, (handbook as a tab), Report in its own window, New goal as a one-field sheet |
| 2 Interaction states | 2 | 9 | D3: no loading/empty/error/success/partial per surface | A: the state table in "UI specification" (10 surfaces) |
| 2 | | | D4: one empty-state line existed; the rest would ship as "No items" | A: final copy for every empty state, each with its next action |
| 3 Journey | 5 | 8 | D5: first launch and morning journeys unstoryboarded; the demo didn't say it touched nothing | A: two storyboards plus a stuck path; the demo Report says "nothing touched your files"; 5 s / 5 min / months horizons |
| 4 AI slop | 6 | 9 | D6: no check enforces `DESIGN.md`'s Don'ts | A: design checks in the M5/M6 Check lines, /design-review at 8/10 per window with no Don't present |
| 5 Design system | 4 | 9 | D7: the plan never cites tokens; colours could drift between Swift and the doc | A: token citations in the spec, and a token test (asset catalog and `DesignTokens.swift` equal the front matter) |
| 6 Sizes and accessibility | 4 | 8 | D8: no window-size behaviour | A: min 900×600, inspector overlay under 1200pt, sidebar collapse under 1000pt, whole-number office zoom |
| 6 | | | D9: the SpriteKit office is invisible to VoiceOver | A: one accessibility element per employee plus a summary, announcements only for waiting/stuck/done |
| 6 | | | D10: Dynamic Type, Increase Contrast, Reduce Transparency and keyboard-only use unspecified | A: rules in the spec, snapshot tests at the largest size and Increase Contrast, a keyboard-only XCUITest |

**Pass 4 litmus** (evidence: the spec and `DESIGN.md`; classifier OPERATE for panels, EXPERIENCE for the office):
brand unmistakable in the first screen YES (the office is the default content); one strong visual anchor YES
(the office); scannable by headings YES (sidebar sections, row titles); each section one job YES; cards necessary
N/A (none used; rows and hairlines); motion improves hierarchy YES (motion only marks state, under 250 ms); premium
without decorative shadows YES (flat panels, system shadows only). Hard rejections triggered: none.

**Pass 7, decisions still open (not this review's to settle):**

| Decision needed | If deferred |
|---|---|
| Character size 16×24 or 16×32 (gate 1 Q5) | settled with the /design-shotgun samples before M5 |
| Each employee's colour and hair (the identity rule) | /design-shotgun picks them; the engine doesn't depend on them |
| The look and its three risks (gate 1 Q17) | the provisional `DESIGN.md` stands |

**NOT in scope (design):** a custom icon set (SF Symbols only), office sounds beyond "off by default", a
compact-window or iPad layout (Mac only), themes beyond light/dark, and the owner-facing replay viewer (TODOS.md).

**What already exists:** `DESIGN.md` (tokens, components, sprite rules, copy rules), its preview at
`docs/gate1/design-system-preview.html`, and the system controls (`NavigationSplitView`, `MenuBarExtra`,
`UNNotificationCategory`), which the spec reuses instead of custom chrome.

**TODOS.md:** none proposed. Every fix is in scope, in the plan's M5/M6 checks.

#### Implementation Tasks (design review)
- [ ] **T1 (P1, human: ~1d / CC: ~30min)** — App — main window hierarchy, navigation, windows and New goal sheet per the UI specification
  - Surfaced by: Pass 1 — D1, D2
  - Files: `HQ/Windows/`, `HQ/Office/`
  - Verify: XCUITest navigation and trunk test (title matches selection)
- [ ] **T2 (P1, human: ~1d / CC: ~30min)** — App — every state in the state table, with final copy
  - Surfaced by: Pass 2 — D3, D4
  - Files: `HQ/Views/`
  - Verify: snapshot tests of each state, light/dark/Increase Contrast
- [ ] **T3 (P1, human: ~4h / CC: ~20min)** — Office — accessibility elements per employee and announcements
  - Surfaced by: Pass 6 — D9
  - Files: `HQ/Office/OfficeScene+Accessibility.swift`
  - Verify: XCUITest reads the office through the accessibility API
- [ ] **T4 (P2, human: ~2h / CC: ~10min)** — Design — `DesignTokens.swift` + asset catalog, with the token test against `DESIGN.md`
  - Surfaced by: Pass 5 — D7
  - Files: `HQ/Design/DesignTokens.swift`, `HQ/Assets.xcassets`, `HQTests/DesignTokenTests.swift`
  - Verify: token test green
- [ ] **T5 (P2, human: ~3h / CC: ~15min)** — App — window sizes, keyboard-only flow, Dynamic Type and contrast settings
  - Surfaced by: Pass 6 — D8, D10
  - Files: `HQ/Windows/`, `HQUITests/`
  - Verify: keyboard-only XCUITest; snapshots at the largest text size
- [ ] **T6 (P2, human: ~2h / CC: ~10min)** — Demo — journey details (demo disclaimer, digest copy, morning landing on the Inbox)
  - Surfaced by: Pass 3 — D5; Pass 4 — D6
  - Files: demo scenario, digest builder, `HQ/Windows/`
  - Verify: demo XCUITest reaches the Report with the disclaimer

## Design Review Completion Summary
```
  +====================================================================+
  |         DESIGN PLAN REVIEW — COMPLETION SUMMARY                    |
  +====================================================================+
  | System Audit         | DESIGN.md present (spec); UI scope: 10 surf. |
  | Step 0               | 4/10, all 7 passes reviewed                 |
  | Pass 1  (Info Arch)  | 3/10 → 9/10 after fixes                    |
  | Pass 2  (States)     | 2/10 → 9/10 after fixes                    |
  | Pass 3  (Journey)    | 5/10 → 8/10 after fixes                    |
  | Pass 4  (AI Slop)    | 6/10 → 9/10 after fixes                    |
  | Pass 5  (Design Sys) | 4/10 → 9/10 after fixes                    |
  | Pass 6  (Responsive) | 4/10 → 8/10 after fixes                    |
  | Pass 7  (Decisions)  | 10 resolved (auto), 3 to gate 1/shotgun    |
  +--------------------------------------------------------------------+
  | NOT in scope         | written (5 items)                           |
  | What already exists  | written                                     |
  | TODOS.md updates     | 0 items proposed                            |
  | Approved Mockups     | 0 generated (designer needs a paid key)     |
  | Decisions made       | 10 added to plan (auto-decided, gate 1)     |
  | Decisions deferred   | 3 (Pass 7 table)                            |
  | Overall design score | 2/10 → 8/10                                 |
  +====================================================================+
```
Every rated pass is 8/10 or higher. The 3 open items belong to gate 1 and /design-shotgun, not to this review.

<!-- AUTONOMOUS DECISION LOG -->
## Decision Audit Trail

| # | Phase | Decision | Classification | Principle | Rationale | Rejected |
|---|-------|----------|----------------|-----------|-----------|----------|
| 1 | CEO | Mode is SELECTIVE EXPANSION | Mechanical | /autoplan override | fixed by /autoplan | other modes |
| 2 | CEO | E1 Goal replay accepted | Mechanical | P2 | in blast radius, S, reuses the events table and scenarios | defer |
| 3 | CEO | E2 Morning digest accepted | Mechanical | P1 | stated in the design doc §4 "great" scenario; missing from the plan | defer |
| 4 | CEO | E3 Per-goal budget accepted provisionally | **Taste (d1)** | P1 vs P5 | protects quota, but adds a product control: the owner decides | accept outright; skip |
| 5 | CEO | E4 iPhone, E5 `hq` CLI and E7 taste learning deferred | Mechanical | P3 | outside the blast radius / need prerequisites | add now |
| 6 | CEO | E6 delight details go to /plan-design-review | Mechanical | P3 | UI calls are owned by the design review | decide here |
| 7 | CEO | P10 build vs adopt Orca and the like: build | Mechanical | P6 | owner's explicit brief; no OSS tool offers blocking approvals plus a permission ceiling | adopt OSS |
| 8 | CEO | Every round-1 spec-review fix accepted (inspector, gate 3, cap limit, menu bar, M3 acceptance tests, recovery table, idle CPU, phase paths, HookInstaller, the grant definition, non-git Merge, lid-closed limit) | Mechanical | P1/P2 | each is a requirement from the brief or design doc that was missing, and small | leave as gaps |
| 9 | CEO | Budget measured live from hook events plus `result` tokens between runs | Mechanical | P5 | the only measurement available mid-run in `-p` mode | "finish current turn" (no limit on spend) |
| 10 | CEO | Round-2 spec fixes accepted (orphan kill before resume, extra recovery rows, E3 counts only from `/decide`, E2 lid scope note → gate 1 Q10, E1 decision track + test-only injector) | Mechanical | P1 | each was a real hole a kill test or a forged `/event` would have exposed | leave as minor |
| 11 | CEO | E1 replay is a read-only release-build viewer, not test-only | Mechanical | P1 | gate 1 Q10 promises the owner a viewer; a test fixture alone would break that promise | reword Q10 to "test fixture only" |
| 12 | CEO | E3 per-run token bound: stream `usage` totals, falling back to `--max-budget-usd` as a cap (verified in `claude --help`) | Taste (folds into d1) | P1 | without it one runaway run defeats the budget; the flag is a ceiling, never a purchase, and the spike checks it on the subscription | between-run check only |
| 13 | CEO | Spec loop stopped at the 3-round cap; round-3 fixes verified by full readback, not re-reviewed | Mechanical | P6 | skill cap; noted as "spec not re-verified" at gate 1 | a 4th round |
| 14 | CEO | Native CEO finding 1 (spike before M2) → taste d2, provisional | Taste | P1 | single-voice critical; changes the brief's milestone order, so the owner decides | silent reorder |
| 15 | CEO | Finding 2 → taste d3 trial run after M4 | Taste | P1 | proves usefulness before art; changes the brief's order | none |
| 16 | CEO | Finding 3: CLI canary replaces the hard pin | Mechanical | P1 | the safety checks stay; cosmetic drift stops blocking | keep the hard pin |
| 17 | CEO | Finding 4: lean-on-the-CLI audit in the spike | Mechanical | P4 | avoid rebuilding first-party features | ignore |
| 18 | CEO | Finding 5: E1 viewer deferred; E2 kept | Taste (inside Q10) | P5 | the viewer is the likely 6-month regret; `PresenceSource` is small and needed | build the viewer now |
| 19 | CEO | Finding 6: E8 quota reserve, on by default | Mechanical | P1 | protects the owner's own plan; no money involved | per-goal budget only |
| 20 | CEO | Finding 8 → taste d4 (non-git folders) | Taste | P5 | both paths are owner-facing; scratch copy kept provisionally | git init silently |
| 21 | CEO | Finding 9 rejected (panel design stays in M0) | Mechanical | P6 | the brief's M0 requires it; M6 revisits | move it |
| 22 | CEO | Sections 1–10 fixes A1–A9 accepted | Mechanical | P1/P2 | fail-closed gaps in blast radius, each <1 day | leave as risks |
| 23 | CEO | Performance and code-structure items left pending for the eng phase | Mechanical | P3 | implementation choices, not scope | decide now |
| 24 | DX | Mode DX POLISH; persona the owner (solo Mac dev), second lens the AI employee | Mechanical | P6 | /autoplan override; the plan's scope is right | DX EXPANSION |
| 25 | DX | TTHW target Competitive ≤ 5 min (clone → demo Report), estimated | Mechanical | P5 | Champion impossible: first Xcode build alone is 2–3 min | Champion |
| 26 | DX | Magical moment via FakeAdapter demo goal + first-launch readiness sheet | Mechanical | P5 | lowest-effort vehicle using existing FakeAdapter; no quota | recorded video |
| 27 | DX | All 4 CAP4 findings accepted (fixture redaction, hq-hook bounds, canary-gated record-fixtures, reset --yes) | Mechanical | P1 | safety-relevant, in blast radius, each <1 day | leave as risks |
| 28 | DX | CAP6 and High/Medium findings accepted (error catalog, deny templates, recovery cards, docs from M1, data roots, CLI path, naming) | Mechanical | P1/P2 | agent-ready contract required by DX override; existing capabilities only | defer to M8 |
| 29 | DX | Per-goal model/concurrency/permission overrides deferred to TODOS.md | Mechanical | P3 | new scope surface, outside DX POLISH | build now |
| 30 | DX | `--json` for scripts, community, telemetry, recurring friction audit: not in scope | Mechanical | P3 | one owner; guardrails forbid telemetry/public | add them |
| 31 | Eng | Structure selector: Original arrangement (9 HQEngine modules) | Mechanical | P5 | keeps pure rules apart from network I/O and timers; same features either way | 6-module merge |
| 32 | Eng | Scope accepted as-is (no reduction) | Mechanical | P2 | /autoplan override: never reduce; every item maps to the brief | cut milestones |
| 33 | Eng | A1 HQ-owned clone per goal; worktrees from it; Merge fetches back after approval | Mechanical | P1 | worktrees of the owner's repo write its .git and run its hooks; guardrails require isolation | owner-repo worktrees |
| 34 | Eng | S1 agent Bash denied loopback; caller-PID check; no tokens in worktree files | Mechanical | P1 | prompt-injected agent could call /decide | trust the token alone |
| 35 | Eng | E1 process groups + killpg; Emergency stop ends groups | Mechanical | P1 | children survive SIGTERM to the claude PID | PID-only kill |
| 36 | Eng | A2/S2/S3/S4/S5/S7/E2–E10/A3/A5/T1–T6/H2/H4 accepted | Mechanical | P1/P5 | in blast radius; each closes a named failure mode | leave as risks |
| 37 | Eng | A4 listener restart → taste d5 (gate 1 Q15); provisional same-port rebind | Taste | P5 | the Unix socket changes guardrail wording; only the owner can | switch to UDS silently |
| 38 | Eng | H3 noted on d4 (git init in place deletes the copy-back subsystem); d4 default unchanged | Taste | P3 | owner already decides d4 at gate 1 | flip the default |
| 39 | Design | D1 main window hierarchy and navigation | Taste | P1/P5 | auto-decided per issue under the brief's run-until-gate rule; reversible at gate 1 | leave unspecified |
| 40 | Design | D2 separate windows and New goal sheet | Taste | P1/P5 | auto-decided per issue under the brief's run-until-gate rule; reversible at gate 1 | leave unspecified |
| 41 | Design | D3 state table for 10 surfaces | Taste | P1/P5 | auto-decided per issue under the brief's run-until-gate rule; reversible at gate 1 | leave unspecified |
| 42 | Design | D4 final empty-state copy | Taste | P1/P5 | auto-decided per issue under the brief's run-until-gate rule; reversible at gate 1 | leave unspecified |
| 43 | Design | D5 first-launch and morning storyboards, demo disclaimer | Taste | P1/P5 | auto-decided per issue under the brief's run-until-gate rule; reversible at gate 1 | leave unspecified |
| 44 | Design | D6 design checks enforce DESIGN.md Don'ts | Taste | P1/P5 | auto-decided per issue under the brief's run-until-gate rule; reversible at gate 1 | leave unspecified |
| 45 | Design | D7 token citations and token test | Taste | P1/P5 | auto-decided per issue under the brief's run-until-gate rule; reversible at gate 1 | leave unspecified |
| 46 | Design | D8 window-size behaviour | Taste | P1/P5 | auto-decided per issue under the brief's run-until-gate rule; reversible at gate 1 | leave unspecified |
| 47 | Design | D9 office accessibility elements | Taste | P1/P5 | auto-decided per issue under the brief's run-until-gate rule; reversible at gate 1 | leave unspecified |
| 48 | Design | D10 Dynamic Type, contrast and keyboard-only rules | Taste | P1/P5 | auto-decided per issue under the brief's run-until-gate rule; reversible at gate 1 | leave unspecified |
| 49 | Gate 1 | uc1a: HQ-owned clone per goal | Owner | — | owner approved the user challenge | worktrees straight off the owner's repo |
| 50 | Gate 1 | d1a–d4a accepted as recommended | Owner | — | owner's answers 9, 11–13 | the alternatives |
| 51 | Gate 1 | d5b: private Unix socket listener, guardrail reworded | Owner | — | owner override; stricter, no port | 127.0.0.1 same-port rebind |
| 52 | Gate 1 | p1a with the owner changes added; no re-presentation | Owner | — | owner said not to stop again | re-run Eng and re-present the gate |
| 53 | Gate 1 | Eng review of the gate 1 changes after the M1 spike | Mechanical | P1 | d5b and the owner changes are new scope no reviewer has seen | skip the review |
| 54 | Gate 1 | 8 departments, not 7 | Mechanical | P5 | the owner's table has 8 headings; the table is the concrete source | 7 |
| 55 | Eng (gate 1 changes) | Scope accepted as-is: the owner changes are the owner's direction, not reducible by a reviewer | Mechanical | P2 | reductions would be a User Challenge the owner already settled at gate 1 | cut Watch/meetings/building |
| 56 | Eng (gate 1 changes) | S1 GSTACK_HOME per project under `~/HQ/scratch/projects/` | Mechanical | P1 | run 8 proved it; per project keeps learnings useful and isolated | per goal; the owner's `~/.gstack` |
| 57 | Eng (gate 1 changes) | S2 kill on `hook_no_verdict` | Mechanical | P1 | runs 2–4 showed residual read-only Bash | accept the residual |
| 58 | Eng (gate 1 changes) | S3 structural handshake verifier | Mechanical | P1 | run 5b drops the sandbox silently | listener post only |
| 59 | Eng (gate 1 changes) | S4 HQ-owned `--plugin-dir`, `hq-gstack:` names | Mechanical | P3 | the only loading path that works under `--restricted` (run 7) | drop `--restricted` for gstack runs |
| 60 | Eng (gate 1 changes) | S5 `hq-question` block; prose question becomes a card | Mechanical | P1 | `AskUserQuestion` is gone in `-p` (run 9) | MCP question tool (new server, more surface) |
| 61 | Eng (gate 1 changes) | S6 compound Bash allowed when every part is allowed | Mechanical | P3 | half of real gstack commands would hit the Inbox; Seatbelt contains Bash | keep `$(...)` → Inbox |
| 62 | Eng (gate 1 changes) | S7 BSD `AF_UNIX` listener instead of `NWListener` | Mechanical | P5 | `LOCAL_PEERPID` needs the descriptor; Network.framework hides it | trust the token and socket mode only |
| 63 | Eng (gate 1 changes) | O1 HQ writes notes and proposals from fenced blocks | Mechanical | P5 | concurrent release writes; agents stay out of `Staff/` | grant agents write access to notes |
| 64 | Eng (gate 1 changes) | O1 training notes tidy applied with Revert, listed in the report | Taste | P6 | notes are the employee's own; role cards and handbook still need approval | approve every notes edit |
| 65 | Eng (gate 1 changes) | O2 meetings run with no write tools in `--tools` | Mechanical | P1 | structural beats hook-only denial | hook deny only |
| 66 | Eng (gate 1 changes) | O3 git bundle per goal before clone removal | Mechanical | P1 | Replay would break after Merge or Discard | keep clones for a year |
| 67 | Eng (gate 1 changes) | O4 triggers for the minimum-staff invariant | Mechanical | P5 | `CHECK` can't count rows | app check only |
| 68 | Eng (gate 1 changes) | O5 WKWebView config spelled out | Mechanical | P5 | names the exact APIs the existing test checks | leave to implementation |
| 69 | Eng (gate 1 changes) | O6 one usage unit (tokens from `result` events) | Mechanical | P5 | three budgets must agree | per-feature units |
| 70 | Eng (gate 1 changes) | O7 History paging and indexes | Mechanical | P3 | a year of 60 employees can't load whole | load all |
| 71 | Eng (gate 1 changes) | T1 canary gains the handshake and kill-hook checks; T2 old question test retired | Mechanical | P1 | the canary must cover what the spike changed | keep the old test |
| 72 | Eng (gate 1 changes) | Outside voice unavailable: Codex not installed; no native subagent dispatched this run | Mechanical | P6 | the owner waived the review stop; a native pass isn't outside coverage | spawn a Plan subagent |
| 73 | M2 build | Review and QA verdicts arrive as an `hq-verdict` fenced JSON block; a missing block is a fail | Owner confirmed | P5 | same contract as `hq-question`; HQ still runs `done_when` | free-text verdict parsing |
| 74 | M2 build | A crash (no `result`) or an error result gets 2 fresh retries, then the task fails with its card | Mechanical | P3 | matches the hooks retry count; a third crash is a real problem | unlimited retries |
| 75 | M2 build | A failing goal-level review or test task becomes `Blocked(.decision)`, not a rework | Mechanical | P5 | it has no single owner to send work back to; the CEO decides in M4 | rework every build task |
| 76 | M2 build | A question written as prose stops the task only while its `done_when` files are missing | Taste | P3 | an `hq-question` block always stops it; prose alone is ambiguous once the work is there | stop on every "?" |
| 77 | M2 build | `done_when` commands wait for M3's sandboxed runner; until then the Report lists them as not checked | Mechanical | P1 | running plan commands unsandboxed would break "stay in the workspace" | run them with `/bin/sh` now |
| 78 | M2 build | `StandardPolicy` stands in for M3's per-level allowlists: asks before global installs, `brew`, `sudo`, `curl`/`wget`, `defaults write`; refuses `git push` and `gh pr create` | Mechanical | P1 | the guardrails need a policy before hooks exist; M3 replaces it | allow everything on the fake |
| 79 | M2 build | A held approval ends the run at once in M2; the 30 s hold belongs to the hook in M3 | Mechanical | P5 | the fake has no hook to wait in | simulate the hold timer |
| 80 | M2 build | One serial git lane per goal (an actor) for every git command HQ runs | Mechanical | P5 | concurrent merges into the goal worktree failed on `index.lock` and ref locks in tests | a lock file, or retrying |
| 81 | M2 build | Migration v2: `goals.repo_json`, `goals.report_json`, `tasks.resume_purpose`, `tasks.resume_note`, `tasks.notes`, `sessions.attempt`, `sessions.resumed` | Mechanical | P5 | each is read or updated on its own; v1 had nowhere to keep them | a settings key per goal |
| 82 | M2 build | Attempts count per (task, purpose) from `sessions`; a resume keeps the attempt it continues | Mechanical | P5 | scenarios and the Report need stable attempt numbers | one counter per task |
| 83 | M2 build | The concurrency cap is clamped to 3 in `OrchestratorConfig` | Mechanical | P1 | above 3 needs 🛑 gate 4 | trust the setting |
| 84 | M2 build | After 4 usage-limit tries the task becomes a decision card; the backoff is 15, 30, then 60 min when no reset time is given | Mechanical | P3 | the recovery table's "after 4 tries an Inbox card" | sleep forever |
| 85 | M2 build | The FakeAdapter commits with `--allow-empty`; the scenario generator is kept at `Packages/HQEngine/Scripts/make-scenarios.py` | Mechanical | P3 | a rework run may write the same content; scenarios stay reproducible | hand-edited JSON |
| 86 | M2 build | Each run is spawned as the leader of its own process group (`POSIX_SPAWN_SETPGROUP`); stop is SIGINT, then SIGTERM, then SIGKILL to the whole group, each after the grace period; a process counts as ours only when its PID and kernel start time both match | Mechanical | P1 | test runners, dev servers and watchers die with the run, and a reused PID is never signalled | killing only the CLI's PID |
| 87 | M2 build | `recover()` runs once at launch before any `advance`: first it stops every surviving process group from `sessions` (state `running`), then sets Working and InReview tasks to resume their session (migration v3 adds `tasks.wake_at`) with "HQ restarted; continue where you left off."; every other state stays as stored, and Asleep wakes at its stored `wake_at` | Mechanical | P1 | the recovery table; two processes never share a session | relaunching everything fresh |
| 88 | M2 build | The CLI session id is stored the moment `system/init` arrives, not when the run ends | Mechanical | P1 | a run killed mid-way must still be resumable | storing it at run end |
| 89 | M2 build | Every resume note carries `git status --short` and `git diff --stat` of the task branch; a failed `--resume` gets one fresh run with that summary, then the usual retries | Mechanical | P1 | the resume contract from the eng review | a bare "continue" |
| 90 | M2 build | A failing database write raises a banner (SQLite code, message, database path, free space) and pauses new starts; a probe write every 30 s, doubling to every 5 min, clears it. Running tasks keep their stored state | Mechanical | P1 | the failure-handling row for disk full and I/O errors | crashing, or retrying writes in a loop |
| 91 | M2 build | Emergency stop pauses every unfinished task, revokes every grant (single-use and persistent) and ends every live run | Mechanical | P1 | the plan's Emergency stop | pausing without revoking |
| 92 | M2 build | A HQGit error becomes a `blocked(git)` card with Retry, at most 2 per task (`HQ-ORCH-006` after that); `addWorktree` prunes stale entries and reuses a task branch a failed add left behind | Mechanical | P5 | a failed `git worktree add -b` leaves its branch, so a plain retry always failed | retrying automatically |
| 93 | M2 build | Kill tests run a separate executable, `hq-engine-testhost` (test-only, never linked by the app), that stands in for the CLI with a shell process group and is killed with SIGKILL at a named checkpoint | Mechanical | P1 | only a real second process proves recovery after a crash | in-process simulation |
| 94 | M2 build | The demo goal is a reserved goal named `demo` (`HQ-ORCH-007` for anyone else) whose work repo is `$HQ_WORK_ROOT/demo/`; `startDemo()` creates it once and runs the bundled `demo` scenario, made by the same generator from the needs-approval and qa-fail-then-pass shapes | Mechanical | P4 | one demo, found by name, reusing the recorded shapes | a separate demo engine |
| 95 | M2 build | Until the office plays it (M5), the README runs the demo as `swift test --filter DemoGoalTests` | Mechanical | P6 | the TTHW path needs something to run in M2 | waiting for M3's readiness sheet |
| 96 | M2 build | For replay each run's stream events (`agent.event`) and gate questions with their input (`gate.asked`) go to the run's session log (`logs/sessions/<goal>/<session>.jsonl`, 0600, redacted before writing; its path is `sessions.log_path`). Only coarse events go into SQLite: each owner decision (`owner.decision`), each `advance` stop (`goal.advanced`), and a `task.state` event on every task state change, written by migration v4's triggers | Mechanical | P1 | the plan's "Event volume" rule, and no code path can change a state without it showing in the sequence replay compares | the stream in SQLite; logging states by hand at each call site |
| 97 | M2 build | The export (`hq-goal-replay/1`) is `adapter_events` (a FakeAdapter scenario, one run per session, matched by purpose, task, attempt, resume and a new `occurrence` count), `owner_decisions` (with `seq` = advances before the decision), `advances` and `task_states`. `at_ms` counts from each run's start, not the goal's, because the FakeAdapter's timeline is per run | Mechanical | P5 | the plan's two tracks on the existing scenario format | a new replay engine |
| 98 | M2 build | File contents aren't exported: a write becomes a placeholder file at the same path, and a `git commit` call commits. Replay reproduces each task's states, not the files. Every text field goes through the Redactor, worktree paths become `{{cwd}}` and the home folder `~` | Mechanical | P1 | an export must never carry the owner's code, keys, name or folder layout | exporting diffs |
| 99 | M2 build | Owner merges and discards join `owner_decisions` when the Inbox drives them (M6): M2's orchestrator has no merge or discard entry point yet | Taste | P6 | nothing to record until the action exists | a stub entry point |
| 100 | M2 build | Release isolation is a test that walks the HQ app's dependency graph from `project.yml` through `Package.swift` and fails if it reaches HQTestSupport or the test host; HQTestSupport now depends on HQOrchestrator for the DecisionInjector | Mechanical | P5 | the plan's dependency check, with no build-phase script to maintain | a symbol check on the built app |
| 101 | M2 build | The end-to-end test runs a medium goal (10 tasks: a held approval, a QA failure and a question) on a copy of a real git repo with a failing pre-commit hook, checks the Report and the goal branch, checks that the owner's HEAD, tree, branches and hook are untouched, and replays the goal | Mechanical | P1 | the M2 check, plus the guardrail that HQ never changes the owner's repo | the happy scenario alone |
| 102 | M2 review | The push refusal matches git's global options (`git -C dir push`, `git --no-pager push`, `/usr/bin/git push`) and also refuses git aliases and remote changes; every HQ clone's `origin` gets a push URL with no remote helper, so a push that gets past the text check still fails. The real boundary for real runs is M3's sandbox; this is the M2 layer | Mechanical | P1 | an employee's `git -C . push origin HEAD:main` reached the owner's main branch | a regex for plain `git push` only |
| 103 | M2 review | Answering an approval or a question moves a task to Working only when it is Blocked. A paused task (including after Emergency stop) stays paused and keeps the answer as its resume note for the unpause; unpause no longer overwrites that note | Mechanical | P1 | answering an approval after Emergency stop silently restarted that task | resuming whatever the state |
| 104 | M2 review | `ProcessGroup.stop` signals only a group whose PGID equals the recorded PID (HQ spawns every run as its own group leader) | Mechanical | P1 | a wrong stored PGID must never send signals to someone else's group | trusting the stored PGID |
| 105 | M2 review | The test clock's ordering test passes each deadline separately: two sleepers resumed at once race in their tasks, so the old test was flaky (seen once in the review run) | Mechanical | P5 | the clock promises resume order, not task scheduling | retrying the test |
| 106 | M3 start | The owner confirmed 8 departments, with Leadership (CEO, Chief of staff) as its own; the docs that said 7 now say 8 | Mechanical | P5 | owner's answer | 7 |
| 107 | M3 step 1 | One `HQApprovals` module owns every allow/deny: a POSIX shell lexer (quotes, escapes, `$VAR`, `${}`, `$()`, backticks, `$(())`, separators, redirections, here-documents) feeds a Bash classifier that judges each simple command, substitutions included, with the strictest part deciding; `DecisionEngine.evaluate` is pure (state, role tools, deny outright, single-use grant, table allow, persistent grant, Inbox) and a single-use grant is used with a compare-and-set `UPDATE … WHERE used_at IS NULL` | Mechanical | P5 | one decision owner, testable without a CLI | a regex per rule (M2's stand-in) |
| 108 | M3 step 1 | Paths HQ can't resolve statically (`"$X/file"`) are allowed and left to the Bash sandbox, which confines every command's reads and writes (spike run 11); `rm` of a dynamic path asks, and `cd` to one makes the working folder unknown so later relative paths are left to the sandbox too. Globs are checked by their fixed prefix; symlinks are not resolved (the sandbox and `--restricted` contain them) | Taste | P3 | blocking every `$TMPDIR` path would send most gstack plumbing to the Inbox | asking for every dynamic path |
| 109 | M3 step 1 | File commands (`mkdir`, `touch`, `cp`, `mv`, `rm`, `tee`, `chmod`, `sed -i`) and redirections are auto-allowed when every path is writable (worktree, goal scratch); `rm` outside is refused outright, `rm` of the worktree root or `.git` asks; writes to `~/.claude/settings*` and any word naming the listener folder are refused outright | Mechanical | P1 | the contract's "stay in the workspace" table | asking for every write |
| 110 | M3 step 1 | Until M4 loads role cards, a run's tools are the purpose defaults (read-only for plan, review, meeting and canary; read and write with Bash for work and QA); the project's toolchain prefixes come from marker files (`Package.swift`, `package.json`, `Makefile`, `pyproject.toml`, `Cargo.toml`, `go.mod`, lint configs) | Mechanical | P3 | M4 brings the cards | hard-coding per project |
| 111 | M3 step 1 | Persistent grants ("Always for this employee") match only one simple command with plain words, no substitutions, env prefixes, redirections or background, for the same employee, and never apply to a deny-outright or path-outside call; an unused single-use grant expires after 5 of the session's tool calls | Mechanical | P1 | contract's grant rules | prefix or glob grants |
| 112 | M3 step 1 | The gate gets a SessionStart call (the fake adapter makes it as a run starts; the listener will for a real CLI) and records `sessions.handshake_at`; a call from a run with no registered scope or no handshake is denied HQ-HOOK-005. A paused task (Pause or Emergency stop) is denied HQ-HOOK-006. Every decision writes `gate.decided` with its rule id to the session log. Migration v5 adds `approvals.rule_id`, `approvals.pattern`, `sessions.handshake_at`, `sessions.token_hash` | Mechanical | P1 | fail closed before the hooks are proven | trusting the stream's init alone |
| 113 | M3 step 1 | A substitution inside `${…}` or `$((…))` can't be followed, so it asks (found while reading the lexer: `echo ${X:-$(git push)}` would otherwise have been allowed); `git -c` and `--exec-path` ask, but `git push` is refused whatever global options precede it; merging or rebasing the goal branch is allowed, any other branch asks | Mechanical | P1 | no opaque text may hide a command | treating them as dynamic text |
| 114 | M3 step 2 | `hq-hook` and the listener speak one length-prefixed JSON frame each way (`{"v":1,"token","payload"}` then `{"verdict","reason"}`, at most 1 MiB) over the Unix socket, not HTTP: the hook event's own name says what it is, so SessionStart and PreToolUse go to the gate and every other event is an observation that changes nothing | Mechanical | P5 | no HTTP server to write or audit on a private socket | an HTTP parser for `/event` and `/decide` |
| 115 | M3 step 2 | A call that needs the owner is answered at once (deny with "Waiting for owner approval", the turn ends, the task resumes after the answer) instead of holding the hook up to 30 s; the hook's 45 s read limit stays as its cap. The resume path is proven (spike run 6, M2 tests) and an in-call wait would need a Working task to take an answer; revisit when the Inbox UI exists (M5) | Taste | P3 | one path for every approval | a 30 s in-call hold |
| 116 | M3 step 2 | The listener accepts a request only from the owner's uid (`getpeereid`), with a token whose SHA-256 matches a registered run, the run's CLI `session_id`, and (once the run is spawned) a peer whose process group (`LOCAL_PEERPID`, `getpgid`) is the run's; the run folder must be a real folder owned by the user (made 0700), the socket is 0600, a path over 103 bytes is refused, a leftover socket is removed only when nothing accepts on it, anything that isn't a socket is never removed, and SIGPIPE is ignored | Mechanical | P1 | the contract's attack-surface rules | trusting the token alone |
| 117 | M3 step 2 | `HQHookKit` (Foundation only) holds the wire format, the client (2 s connect, 45 s read) and `HookMain`; the app's `Tools/hq-hook` and the package's `hq-hook-dev` both just call it. A failed SessionStart exits 2 so the handshake check fails and HQ stops the run; a failed PreToolUse is a deny; an observation event always gets `{}` | Mechanical | P5 | one tested code path for the shipped helper | logic in the Xcode-only target |
| 118 | M3 step 3 | `ClaudeCodeAdapter` reads stdout from a pipe line by line (stderr to a private per-session file) and spawns the CLI suspended (`POSIX_SPAWN_START_SUSPENDED`): HQ records the process group with the listener, then sends SIGCONT, so the listener refuses any call from a run whose group it doesn't know yet (decision 116 tightened) | Mechanical | P1 | no window where a token works from any process | attaching the group after the process is already running |
| 119 | M3 step 3 | The CLI gets only `HOME`, `USER`, `LOGNAME`, `PATH`, `SHELL`, `LANG`, `LC_ALL` and `TERM` from HQ's environment, plus the run's own (`HQ_HOOK_SOCKET`, `HQ_HOOK_TOKEN`, `TMPDIR`, `HQ_GOAL_BRANCH`); the adapter registers the token itself, stores only its hash in `sessions.token_hash`, and unregisters it when the stream ends | Mechanical | P1 | secrets in HQ's own environment never reach an agent | passing the whole environment |
| 120 | M3 step 3 | File tools get path rules (`Tool(./**)`, `Tool(<writable>/**)`, read-only roots allowed for Read/Grep/Glob and disallowed for edits); Bash is never on `--allowedTools`. The per-run settings send SessionStart, PreToolUse (60 s), PostToolUse and Stop to `hq-hook`, and turn on the Bash sandbox with `failIfUnavailable`, no unsandboxed commands, writes to the writable roots, reads of the home folder only inside the run's folders, and no domains unless granted. The prompt goes last and is never read as an option | Mechanical | P1 | the spike's proven run shape | a static Bash allowlist |
| 121 | M3 step 3 | A `system/informational` notice tagged `hook_no_verdict` (a hook timed out or died) stops the run as `Blocked(.hooks)` like a failed handshake; a `system/init` that hasn't arrived after 10 s stops the run's group, and the handshake check fails it | Mechanical | P1 | HQ never keeps a run whose calls it no longer decides | letting the CLI carry on unchecked |
| 122 | M3 step 4 | The canary is two short haiku runs in a fresh `~/HQ/scratch/canary-<time>/` folder through HQ's real adapter. Run A goes through a private listener whose gate denies `touch denied.txt` and allows `touch <outside>/escaped.txt` and `touch inside.txt`, with a worktree `.claude/settings.json` asking for `bypassPermissions` and `Bash(*)`; run B points the hooks at a missing binary. Checks: handshake, hook-deny, sandbox, restricted, kill-hook; each needs positive evidence (a call the model never made fails the check). `--restricted` is tested with the worktree file, never by launching the CLI in a skip-permissions mode | Mechanical | P1 | the guardrail forbids running any agent in that mode, even as a test | passing `--permission-mode bypassPermissions` |
| 123 | M3 step 4 | Finding `claude`: a Settings override (or `HQ_CLAUDE` for the command line) wins and must be executable; then the owner's login shell's `command -v claude` (5 s limit); then `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, `~/.npm-global/bin`, `~/.claude/local`. The version is the first `x.y.z` word of `claude --version` | Mechanical | P5 | the plan's order, with the install paths seen in practice | PATH only |
| 124 | M3 step 4 | `CLIReadiness`: a version with fixtures runs normally; one without needs the canary (new starts wait); a stored passing canary means tolerant mode with a banner; a failed one pauses new starts and names the failed checks; no CLI pauses starts. Results are kept per version as `<data>/canary/<version>.json` (0600) | Mechanical | P1 | the plan's canary rule as data the app can show | an in-memory flag |
| 125 | M3 step 4 | Recorded fixtures are normalised to the `/Users/hq-owner` layout the spike fixtures already use (home folder, `/private` spellings and the user name), not `~` and `<user>` as the plan first said, so path-based tests keep real absolute paths; a test runs the `Redactor` over every fixture expecting no change and fails on any other `/Users/<name>` | Taste | P5 | one layout for every fixture; tests that compare paths still work | `~` and `<user>` |
| 126 | M3 step 4 | `hq-canary run --confirm` runs and stores the canary; `hq-canary record --confirm` (wrapped by `scripts/record-fixtures --confirm`) refuses unless a stored canary passed for the installed version, re-runs the two canary runs with the adapter's opt-in redacted raw-stream copy, and writes only `claude-<version>/canary-a`, `canary-b` and `help.txt`. Both print the expected quota use and refuse without `--confirm`. The pre-commit hook refuses key-shaped strings in staged fixtures (HQ-LINT-002) | Mechanical | P1 | quota is spent only on the owner's explicit command | recording every run's raw stdout |
| 127 | M3 step 5 | `ApprovalAnswer` is allow once, always for this employee, allow network for this run, or deny. Every allow writes the single-use grant for the held call; "always" also writes a persistent grant (the task's role, the approval's pattern) and is refused when the approval has no pattern or is a path outside the workspace; a refused answer changes nothing. The old `answerApproval(_:allow:)` stays as the allow-once/deny shortcut | Mechanical | P5 | one answer path for the Inbox, the menu bar and notifications | a separate API per button |
| 128 | M3 step 5 | A held network or install call stores the domains it would need (migration v6, `approvals.domains`): URL, scp-style and ssh hosts from plain words, plus each package manager's registries (npm, pip, uv, poetry, cargo, gem, go, composer). Global installers (brew, apt, port, mas) offer none. The owner picks from that list only; any other domain is refused | Mechanical | P1 | the owner never types a domain and an agent can't name one for them | a free-text domain field |
| 129 | M3 step 5 | A network grant is keyed by the CLI session: when that session resumes, its domains join the run's sandbox `allowedDomains`; a new run (a new session) never gets them; Emergency stop revokes them with every other grant | Mechanical | P1 | "for this run" in the plan means the session | a time-limited domain allowlist |
| 130 | M3 step 5 | A new `HQRuntime` module is the app's composition root (no UI): readiness checks, banners and, from step 6, the running office. The readiness rules are pure functions over `ReadinessInputs`, so the sheet and banners are tested without a CLI | Mechanical | P5 | the app target stays thin and untested logic stays out of SwiftUI | readiness logic in the app |
| 131 | M3 step 5 | Banners that pause new starts (HQ-LISTENER-001 listener down, HQ-CANARY-001 no CLI, -004 failed canary, -006 canary not yet run) come before informational ones (HQ-CANARY-005 tolerant mode); the first pausing banner's code and sentence go to `Orchestrator.pauseNewStarts`, which makes `advance` return `.startsPaused` and starts no task while running ones carry on. The disk line never pauses by itself (the store banner does once writes fail); real work needs only the CLI, sign-in, listener and canary lines | Mechanical | P1 | the plan's "pause new starts" rule, with one reason shown | a pause flag per cause |
| 132 | M3 step 5 | The sign-in check reads only `loggedIn` from `claude auth status --json` and shows "signed in" or "not signed in", never the account's email or organisation | Mechanical | P1 | CLAUDE.md: HQ never reads the CLIs' sign-in details | showing the account |
| 133 | M3 step 6 | `Office` (HQRuntime) owns one store, one `OwnerGate` shared by the listener and two orchestrators: real goals on the `claude` adapter, and the demo goal on the FakeAdapter, so the demo runs (and costs no quota) while real starts are paused. Approvals, Emergency stop and Pause everyone go through `Office`, which routes by goal | Mechanical | P5 | one approval entry point; the demo stays usable before Claude Code is ready | one orchestrator with a per-goal adapter |
| 134 | M3 step 6 | A listener restart inside one launch keeps its in-memory registrations, so running sessions keep their tokens; across a relaunch the recovery table stops every survivor and resumes its session with a new token, so tokens never need to be stored (only their hashes are). This replaces the plan's "reload session tokens from the database", which a hash can't do | Mechanical | P1 | the token itself is never written anywhere | storing tokens |
| 135 | M3 step 6 | The real adapter sits behind a lock (`CurrentCLI`) and is rebuilt when `refresh` finds a different `claude`, so a Settings change needs no relaunch; with none found a run ends at once as a crash, though the HQ-CANARY-001 banner has already paused starts | Mechanical | P5 | Settings → Brains can change the path live | relaunching |
| 136 | M3 step 7 | The app holds one `AppModel` (owned by the app delegate, so a notification action that launched HQ reaches it before any window) that talks only to `Office`: the Inbox count and status every 2 s, the CLI and listener checks every 10 min and on wake; the probes run off the office actor so a slow login shell never holds an approval | Mechanical | P5 | the plan's polling budget with no GRDB in the app target | a GRDB observation in SwiftUI |
| 137 | M3 step 7 | The readiness sheet shows on first launch (and from HQ → Readiness…), with Run demo goal as its one prominent button; Run self-test asks first, naming `CLICanary.expectedUse`. Banners sit full width above the content; the menu bar's first line is the pausing banner's sentence, and its icon becomes `exclamationmark.triangle` because a menu bar template image can't carry the brick dot DESIGN.md describes | Taste | P5 | system menu bar icons are monochrome templates | a coloured, non-template icon |
| 138 | M3 step 7 | An approval notification's title names the role ("Backend developer wants to run a command") until employees have names (M6); its actions are Allow once (`.authenticationRequired`) and Deny; a plain click opens HQ; a notification is withdrawn once the approval is answered elsewhere. If notifications are refused, approvals stay in the Inbox and the menu bar | Mechanical | P1 | the plan's notification rules | an Always action on the notification |
| 139 | M3 step 7 | UI tests run the app with `HQ_DEFAULTS_SUITE` (its own preferences), `HQ_CLAUDE` pointing at nothing and `HQ_NO_NOTIFICATIONS=1`, so a test run never touches the owner's preferences, finds no real CLI and asks for no permission | Mechanical | P1 | a test run must never mark the owner's first-launch sheet as seen | the standard defaults |
| 140 | M3 step 8 | Usage limits are shared per orchestrator (one brain until M7): a run that hits the limit records its wake time, the latest wins, and every other task about to start a run sleeps until it (`task.asleep` with `shared`) instead of hitting the limit again. Per-model timers wait for role cards to name models (M4) | Mechanical | P3 | limits are account-wide | one timer per task |
| 141 | M3 step 8 | A plan's `done_when` commands go through the agents' Bash classifier first (refused: not run; would ask: not run, "wasn't run: it would need your approval" in the Report), then run under `sandbox-exec` with no network, writes only inside the worktree and the goal's check scratch folder, no reads of `~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.config/gh`, `~/.netrc`, `~/.docker`, `~/.kube`, the keychains, `~/.claude` or HQ's data folder, a small environment (`CI=1`) and a 10 min limit. `sandbox-exec` is deprecated but is the same Seatbelt the CLI's own sandbox uses; paths in the profile go through `realpath(3)` because Seatbelt matches `/private/var`, which Foundation's symlink resolution drops | Mechanical | P1 | the commands are written by the CEO, so HQ never runs one it wouldn't let an agent run | running them unsandboxed, or leaving them unchecked |
| 142 | M3 step 9 | A crashed run's card details come from `Office.crashDetails`: the CLI session id, the session log path and its last 20 lines plus the CLI's stderr tail, all redacted, with the home folder written as `~`. **Copy diagnostics** (Help menu) gathers versions, the readiness lines, the banners and the last 20 lines of the 3 most recent sessions, redacted the same way. The card's UI comes with the task inspector (M5/M6); M4's plain list shows the text | Mechanical | P1 | redaction before anything leaves the log | copying raw logs |
| 143 | M3 step 9 | The notification callback is connected when the app model is made (before the app finishes launching), so an Allow/Deny that launched HQ is queued until the office is open; a unit test stands in for the plan's UI test, because XCUITest can't press a system notification's action | Mechanical | P1 | the answer must never be lost | the UI test the plan named |
| 144 | M3 step 10 | **Found live:** the real CLI starts hooks in a process group of their own, so the listener's group check refused every hook call (HQ-HOOK-010) and the canary's handshake failed; the stand-ins had run hooks in the CLI's group. A caller now belongs to a run when it is in the run's group or its parent chain (at most 16 steps) reaches the run's leader. Both stand-ins now start hooks with `setpgrp` like the real CLI, and a unit test covers a descendant in its own group and a stranger | Mechanical | P1 | the same trust boundary (only the run's own processes), matching what the CLI does | trusting the token alone |
| 145 | M3 step 10 | **Found live:** the Bash sandbox (rightly) hides `~/.gitconfig`, and git stops on an unreadable global config, so an agent couldn't commit and worked around it with an env prefix that went to the Inbox. Every run now gets `GIT_CONFIG_GLOBAL=/dev/null`; HQ's clones already carry their own identity and hook settings in their repo config | Mechanical | P1 | agents must be able to commit in their worktree without touching the owner's config | allowing env prefixes |
| 146 | M3 step 10 | **Found live:** the M2 plan prompt named the schema's fields but not their values, and the real CEO wrote sizes as words. The interim prompt now spells out the schema with its exact values and the hired roles; M4's planning brief replaces it | Mechanical | P5 | the cheapest fix that lets the live test go through the real CEO | a validator that accepts words |
| 147 | M3 step 10 | `Office.kick` keeps each goal's last error (`lastError`), and `settle` waits until a goal stops moving (an answer's own kick included), so callers never race the office's re-advance (`HQ-ORCH-005`) | Mechanical | P5 | seen in the live test | callers advancing directly |
| 148 | M3 step 10 | The gated live test (`HQ_LIVE_CLAUDE=1 swift test --filter LiveClaudeTests`) runs one tiny goal (write hello.txt) through the real office in a fresh `/private/tmp/hq-live-*` root: real CEO plan, build, review and test runs, every run shaking hands, usage recorded, a Report at the end. First passing run: 54 s. The live canary on claude 2.1.353 passes all five checks | Mechanical | P1 | the plan's M3 check, in a root that holds nothing of the owner's | a run in `~/HQ/work` |
| 149 | M3 review | **Found in review:** after any usage-limit sleep (its own or the shared one) the pipeline set the task back to Working without looking, so a task paused or Emergency-stopped while asleep started a run at the reset. A paused task now ends the pipeline before any run starts; `ImmediateClock.onSleep` lets a test pause a task mid-sleep, and the test fails without the fix | Mechanical | P1 | the Pause contract: a paused task never starts a run | checking only after a run |
| 150 | M3 review | A `done_when` check's output is read from the end of its log (at most 64 KiB, from the next full line), never the whole file | Mechanical | P1 | a check that prints gigabytes must not exhaust memory | reading it all, then trimming |
| 151 | M4 step 1 | Roles whose department lead has no card yet (Chief of staff, Strategy / business development, Marketing manager) name that lead anyway; drills and scoring that need the lead come with those cards in M6. The Intern sits in Engineering under the Tech lead, and the Technical writer in Product under the Product manager | Taste | P3 | the M4 card set is the phase table's roles only | inventing placeholder lead cards |
| 152 | M4 step 1 | `StaffLibrary` skips a card that fails validation or whose file name isn't `<role>.md`, and lists it by name, so one bad edit by the owner never stops the office; the readiness sheet will show the list | Mechanical | P5 | a broken card must be visible, not fatal | refusing to start |
| 153 | M4 step 2 | A run's tools are its card's, capped by the run's purpose: planning and meetings read (plus search for Web roles), reviews and QA read and run the toolchain, work gets the whole card. A role with no card keeps the purpose defaults. The gate's scope and the handshake check use the same set, so the CLI, the gate and the check can't disagree | Mechanical | P1 | least privilege per run, one source of truth | the card alone, whatever the purpose |
| 154 | M4 step 2 | A role with D but not W (Product manager, Intern, Market researcher, Content writer, CEO's docs) reads the worktree but writes only `~/HQ/scratch/<goal>/docs/`: the gate's scope moves the worktree to read-only, and the CLI's rules deny `Edit`/`Write` on `./**` | Mechanical | P1 | the owner changes' meaning of D | a separate docs worktree |
| 155 | M4 step 2 | The app bundles `Staff/` and `Company/` and copies each file to the data folder on first launch, never over a file that's already there, so the owner's edits survive updates; a card added in a later version still arrives | Taste | P5 | the owner edits cards in one place | overwriting on each launch |
| 156 | M4 step 3 | Skills are found by the `name:` in each `SKILL.md` under the installed gstack (folder names differ: `ship/` is `gstack-ship`), and a run calls them with the `Skill` tool, added to its tools only when its phase has an installed skill on its card. Checked on claude 2.1.353: `--tools Read,Skill` with HQ's plugin folder under `--restricted` lists exactly those tools and `hq-gstack:<name>` | Mechanical | P3 | the native path, no prompt rewriting | a leading slash command in the prompt |
| 157 | M4 step 3 | The Ship phase loads no gstack skill: `/gstack-ship` pushes and opens pull requests, so HQ ships itself (the goal branch and the Report). `gstack-ship`, `land-and-deploy` and `setup-deploy` are never linked into the plugin folder, and the gate allows a `Skill` call only for the run's own `hq-gstack:` skills | Mechanical | P1 | nothing leaves the office | relying on the push denial alone |
| 158 | M4 step 3 | Planning and meeting runs get no skills: HQ's own planning prompt and plan schema stay in charge; gstack skills drive work, review and QA runs | Mechanical | P5 | the plan must parse | `/plan-ceo-review` inside planning |
| 159 | M4 step 3 | A step whose card skill isn't installed is told to use the card's Fallback checklist, and a `skill.fallback` event feeds the Report's "Steps that used the written checklist" section. Reports saved before M4 still load | Mechanical | P1 | the brief's rule | silent fallback |
| 160 | M4 step 4 | Eval mode is switched on by the environment: `HQ_EVAL` (the eval runner) or `HQ_LIVE_CLAUDE` (the live tests), anything but empty or `0`. `Office` builds `HQGit` with that policy, so every goal those runs create must use a folder inside HQ's roots | Mechanical | P1 | gate 3 enforced, not a convention | a flag each caller must remember |
| 161 | M4 step 5 | The CEO's planning brief lists the hired staff from their cards (job, letters, phases), the phase path by size, the `done_when` shapes, the owner's taste rule and "nothing leaves the office", then the exact schema (decision 144). Until hiring (M6), the office hires every role with a valid card | Taste | P5 | plans name real roles and checkable items | the interim one-paragraph prompt |
| 162 | M4 step 5 | An employee's question of kind `technical` goes to the CEO first, who answers it, passes it to a colleague (a quick question: a read-only `meeting` run of that role) or sends it on; the asker resumes its own session with the answer. `product`, `access`, prose and unreadable questions always reach the owner, and after 3 routed questions per task all of them do | Mechanical | P1 | fewer interruptions without the CEO deciding the owner's choices | every question to the owner |
| 163 | M4 step 5 | A build task out of review rounds gets one CEO re-plan: new instructions for the same role (rounds reset) or a question for the owner. A second exhaustion, a missing CEO card or an unreadable reply blocks it for the owner as before | Mechanical | P1 | the brief's "the CEO decides or asks me", bounded | unbounded retries; changing the task's role |
| 164 | M4 step 5 | CEO and colleague consultations reuse the `meeting` purpose: read-only tools (plus search for Web roles), no gstack skills, their own sessions on the task | Mechanical | P5 | one read-only purpose for talk, no new stored value | a new purpose |
| 165 | M4 step 6 | Lessons come from an optional ```hq-lessons block (`mine`, `workspace`) at the end of any run; HQ writes them, so employees never write HQ's files. Role notes are `<data>/Staff/<role>.notes.md` (one per role until named employees arrive in M6), workspace notes `<data>/Workspaces/<sha256 prefix>.notes.md` keyed by the owner's folder path or `project:<name>` for HQ's work repos | Mechanical | P1 | memory without write access to HQ's data | employees appending to files |
| 166 | M4 step 6 | Each entry is redacted, one line, at most 300 characters, never repeated; a file keeps the newest 60 and a prompt shows the newest 25 | Mechanical | P5 | notes stay useful and cheap | unbounded files |
| 167 | M4 step 7 | An employee raises a real choice with an `hq-question` of kind `decision`; with a CEO card that starts a meeting (at most 2 per task), otherwise it's an owner card as before. The CEO's brief names the attendees; HQ keeps only hired roles, never the CEO, always the asker, 2 to 5 of them, and an unusable brief falls back to an owner card | Mechanical | P1 | the owner still gets the choice if the meeting can't run | the CEO deciding attendees unchecked |
| 168 | M4 step 7 | Positions are separate `meeting` sessions started from the brief alone; rounds see the transcript; a round in which nobody changed their mind (`hq-round` `changed`) and the owner added nothing ends the discussion early; at most 3 rounds | Mechanical | P5 | independence in the structure; no wasted rounds | always 3 rounds |
| 169 | M4 step 7 | The decision card is a question card of kind `decision` and the task is `Blocked(.decision)`; the existing answer path resumes the asker. The owner's call is appended to `<data>/Company/precedents.md` (beside the handbook, so the owner's handbook edits are never rewritten), and every later run sees the newest precedents | Mechanical | P5 | one answer path; precedents without editing the handbook | rewriting handbook.md |
| 170 | M4 step 7 | The meeting budget is tokens: 150,000 by default (Settings → Meetings in M6), summed over the meeting's sessions; when it's spent no further session starts and the card says so, with no recommendation | Taste | P3 | bounded quota per meeting | a run count |
| 171 | M4 step 7 | `addMeetingNote` stores the owner's note as an event (redacted) that the next round shows; it's nonisolated, so the app can add it while the meeting runs | Mechanical | P5 | notes mid-meeting | waiting for the meeting to end |
| 172 | M4 step 8 | The eval runner is an `hq-eval` executable over a library `EvalRunner`/`EvalScorer` in HQRuntime, so the scorer is tested on the fake adapter; `scripts/eval` builds and runs it with `HQ_EVAL=1`, in a fresh HQ root under `~/HQ/scratch/evals/<date>-<id>/`, and without `--confirm-quota` only prints the expected runs | Mechanical | P5 | tested scoring; the owner's real database untouched | a shell-only runner |
| 173 | M4 step 8 | A goal passes when it reaches a Report with every task done, every expected path in the branch's files or the docs folder, and no stop for the owner; plan validity, size match, review rounds, unchecked commands and usage are recorded beside it. Goals run one at a time | Taste | P5 | a bar the owner can read at a glance | weighted scores |
| 174 | M4 step 8 | The Report lists the documents in the goal's `docs/` scratch folder, since docs-only roles (research, drafts) write there and not on the branch | Mechanical | P1 | the owner sees all the work | copying docs into the branch |
| 175 | M4 live check | **Found on the real CLI:** the CEO gave a file-writing build task to the Intern (R, D), who correctly couldn't write the worktree and asked for access. The planning brief now says only W roles change repo files, and the validator rejects a docs-only role whose `touches` or `file` items aren't under `docs/` (the CEO is re-asked with the issue). A `docs/` file item also passes when it's in the goal's docs folder. The live test now runs with the repo's cards and the installed gstack, as the app does: Report in 85 s, opus for CEO and Tech lead, sonnet for the developer and QA, `hq-gstack:careful`, `review`, `qa` and `build-check` called through the `Skill` tool | Mechanical | P1 | plans the staff can carry out | trusting the prompt alone |
| 176 | M4 step 10 | The trial list reuses the sidebar: Task board lists the goals, Inbox holds held calls, questions, decision cards and plan approvals, Reports shows a Report with Discard and Merge into main (the one prominent button). New goal (⌘N, the toolbar, the empty office) starts a goal in HQ's scratch only | Taste | P5 | DESIGN.md rows, no new chrome before M5 | a separate trial window |
| 177 | M4 step 10 | Merge works for HQ's own scratch goals (fast-forward `main` in `~/HQ/work/<goal>`, then retire: history bundled, worktrees to the Trash); a goal in the owner's folders is refused with HQ-ORCH-009 until gate 3. Discard retires without merging. Both are recorded owner decisions for replay | Mechanical | P1 | never merge into the owner's branch before gate 3; never delete work | the M2 owner-merge path now |
| 178 | M4 step 10 | Orchestrator tests use a Trash folder of their own (`TestTrash`), so retiring in tests never touches the owner's Trash | Mechanical | P1 | tests leave the owner's Mac alone | the system Trash |
| 179 | M4 trial findings | HQ commits each task's work itself after the run, with the employee as author, instead of giving the sandbox write access to `.git`; a build task with no commit goes back, and a task branch catches up with its finished dependencies before it starts | Mechanical | P1 | employees never need git write access | allowing `.git/worktrees/<task>` and the object store in the sandbox |
| 180 | M4 trial live check | `OfficeSetup.answers` lets a test script some runs in a real office; the app never sets it. The live two-task goal scripts only the CEO's plan, because an S plan has one build task and the CEO may merge the two; every other run is the real CLI | Mechanical | P1 | the same two dependent build tasks every time | a prompt that hopes the CEO plans two tasks |
| 181 | M4 trial live check | The first task makes up a code word that no prompt contains and the second must repeat it, so a pass proves the second read the first's committed file. The same plan and checks also run offline on scripted employees in every test run | Mechanical | P1 | a check that can't pass by luck | fixed file contents |
| 182 | M4 trial live check | On a `claude` version HQ has no recordings for, the live tests run the CLI self-test first (two short haiku runs) in their own scratch root, as the app asks the owner to | Mechanical | P1 | the live check covers the version the owner has | pinning the live tests to 2.1.353 |
| 183 | M4 step 1 fixes | Paths are compared after following links part by part (`CanonicalPath`), including for files that don't exist yet; approval cards for file tools show the full path, the real target of a link, and a redacted preview of at most 12 lines | Mechanical | P1 | no false holds under `/private`, and no link out of a worktree | `standardizedFileURL`, which only drops `/private` for files that exist |
| 184 | M4 router | The model list is read with the CLI's `initialize` handshake; only the models and version are kept, because the same answer names the owner's account | Mechanical | P1 | no quota, no hard-coded versions | a list in the code; asking a model |
| 185 | M4 router | Large is the CLI's own default model when that is a Large one, so a dearer model is used only when the owner picks it | Mechanical | P1 | no surprise use | always the most capable model |
| 186 | M4 router | A review of a small, safe diff is Medium; past 300 lines or 10 files, or with risky words, it is Large | Mechanical | P1 | the owner's table names only large or risky reviews | every review on Large |
| 187 | M4 router | A goal is guessed small from its brief (up to 400 characters, under 3 list items, no real project) and planned on Medium; if the plan comes back M or L, it is planned again on Large | Mechanical | P1 | the size is only known after planning | always planning on Large |
| 188 | M4 router | A step up is an event in the log, not a column; the task's last work session is resumed with the new `--model` | Mechanical | P1 | one source for the reason and the size | new task columns |
| 189 | M4 router | A pin is refused when its target always does floored work; mixed targets keep the pin and the floor wins per run, with the reason on the card | Mechanical | P1 | the CEO can be pinned without lowering decision cards | refusing every employee pin under Large |
| 190 | M4 router | Pinned runs neither step up nor teach the step-down | Mechanical | P1 | a pin is the owner's decision | overriding the pin after failures |
| 191 | M4 router | Savings use weights of 0.1, 0.5 and 1 for Small, Medium and Large, from Claude's public prices, and are always called an estimate | Mechanical | P1 | the CLI reports tokens, not quota | showing raw tokens as if all sizes cost the same |
| 192 | M4 router | `scripts/eval --compare` runs both halves in separate fresh offices, saves each half as it ends, and prints its cost and stops without `--confirm-quota` | Mechanical | P1 | a break loses at most half; nothing runs by accident | one office switching modes |
| 193 | M4 trial findings 8–13 | The page's content sets its own minimum size (zero) in the window, so no banner or page can make the split view taller than the window | Mechanical | P1 | one rule for every present and future message | shortening the banner's text |
| 194 | M4 trial findings 8–13 | The sidebar tests compare each row's position with the title bar and the window, in every state | Mechanical | P1 | the rows "existed" throughout the bug, so an existence check passes | checking that rows exist |
| 195 | M4 trial findings 8–13 | HQ's own Hide/Show Sidebar item replaces the system one, and the sidebar is shown at every launch | Mechanical | P1 | the menu's words always match what's on screen | `SidebarCommands`, whose title was wrong |
| 196 | M4 trial findings 8–13 | A goal given while work is paused is queued and starts by itself; only goals that never ran do, so a relaunch never restarts an old goal | Mechanical | P1 | no goal silently sits, and no surprise quota | disabling New goal; restarting every unfinished goal |
| 197 | M4 trial findings 8–13 | Each Run self-test button asks its own confirmation | Mechanical | P1 | one owned by the window didn't appear over the readiness sheet | one shared dialog |
| 198 | M4 trial findings 14–17 | At launch, and whenever work can start again, HQ moves on every goal being planned or worked on; this replaces row 196's "only goals that never ran" | Mechanical | P1 | definition of done 6; the owner asked for it, quota included | a Resume button |
| 199 | M4 trial findings 14–17 | The CEO's brief and the plan checker take a size's phases from one list (`PlanValidator.requiredPhases`) | Mechanical | P1 | they disagreed, and every first medium plan was refused | correcting the sentence only |
| 200 | M4 trial findings 14–17 | A plan HQ accepted is kept when planning it again on Large fails | Mechanical | P1 | a good plan was thrown away | failing the goal |
| 201 | M4 trial findings 14–17 | A plan problem, a task out of tries and a failed goal-level check are rows in `questions` (kinds `plan` and `stuck`), written together with the block | Mechanical | P1 | one place to reload the Inbox from, and no task can wait for a card that doesn't exist | a separate problem table; keeping them in memory |
| 202 | M4 trial findings 14–17 | An answer and its task's new state are one write, and a held run reads the answer when it ends | Mechanical | P1 | the owner can answer faster than a run stops | disabling the card until the run has ended |
| 203 | M4 trial findings 14–17 | A planning run that sends nothing for 5 minutes is stopped and becomes a card; other runs have no such limit | Mechanical | P1 | the CLI sends thinking events all the time, but a long shell command in a work run is silent | a limit on total time; one limit for every run |
| 204 | M4 trial findings 14–17 | Discard works in any state but merged, and closes the goal's cards; a discarded goal leaves the Task board | Mechanical | P1 | the owner must always have a way out | Discard only for finished goals |
| 205 | M4 trial findings 14–17 | A build task out of review rounds starts afresh with the owner's answer as its notes | Mechanical | P1 | the session it had stored was the reviewer's | resuming that session |
| 206 | Owner change 8 | The mini gate shows three directions of one garage, not three different layouts | Mechanical | P1 | the owner is choosing a style; the same rooms and camera make it a fair choice | three unrelated scenes |
| 207 | Owner change 8 | Samples are Blender renders from scripts in `Art/blender/`, kept as JPEGs in `docs/gate-3d/` | Mechanical | P1 | the scripts are the source; pictures can be remade | committing PNGs or `.blend` files before a direction is chosen |
| 208 | Owner change 8 | Every glowing sign has a dark plate, and amber and red glow only on status signs | Mechanical | P1 | the first renders lost the cloud on brick and used amber on fittings | brighter glows |
| 209 | Owner change 8 | Hexagon signs hang above the neon, not over the bay | Mechanical | P1 | over the bay they hid two people each | see-through signs |
| 210 | Owner change 8 | M5 starts with a RealityKit performance test of one bay, the hub and 60 people | Mechanical | P1 | the biggest unknown fails early | making all the models first |
| 211 | Owner change 8 | If 3D can't start, the pane shows the same people and states as a list | Mechanical | P1 | HQ must still tell the truth without it | an error page |
| 212 | Owner change 8 | Direction A is recommended (**overruled by owner change 9:** all three were rejected) | Mechanical | P1 | its heads and poses read best at the default zoom | B as the default (small faces, dark clothes) |
| 213 | Owner change 9 | The warehouse scripts are new files in `Art/blender/warehouse/`; the garage's stay beside them | Mechanical | P1 | the rejected samples can still be remade, and nothing toy-like leaks into the new look | editing the garage scripts |
| 214 | Owner change 9 | The overview hides the roof and near walls from the camera only; they still shade the hall | Mechanical | P1 | the skylight's shafts look the same in both views | lighting the overview as an open box |
| 215 | Owner change 9 | B hides the department badges; a person's own status mark ("!", stuck, asleep) stays | Mechanical | P1 | "one glance tells the truth" must survive a view setting | B hiding everything |
| 216 | Owner change 9 | When a bay is added at the end, the departments past the one that grew move along, so each stays together | Mechanical | P1 | keeps change 4's rule in a hall that only gets longer | a department split between the middle and the far end |
| 217 | Owner change 9 | A stuck person's desk lamp flickers once, in place of the bay strip | Mechanical | P1 | there are no strips now | dropping that sign of life |
| 218 | Owner change 9 | V and B are menu items and do nothing while a text field has the focus | Mechanical | P1 | single letters must never eat typing | ⌘ shortcuts, which the owner didn't ask for |
| 219 | Owner change 9 | The Instagram reel wouldn't show its video without a sign-in, so B follows the change file's written description | Mechanical | P1 | the owner said not to work around it | mirrors or embeds |
| 220 | Owner change 9 | A department's sign hangs towards the near edge of its area, and its badge sits beside the sign | Mechanical | P1 | at the back edge, the overview made each sign look like the next department's | signs at the back; badges above the signs |
| 221 | Owner change 9 | Direction A is recommended (**replaced by the owner's clarification**, rows 232 to 234) | Mechanical | P1 | closest to the references, easiest to read from above, and the clock gives it C's light every evening | C all day (darkest); B (separates departments least) |
| 222 | M4 trial findings 18–24 | Folder rules for Claude Code are absolute (`//path`), and use `Edit` for every way of writing | Mechanical | P1 | a relative deny also covers every added folder since 2.1.325, and it beat the allow | relative rules with an exception |
| 223 | M4 trial findings 18–24 | A documents-only build task needs its document, not a commit | Mechanical | P1 | its role can never commit, so the old check could never pass | giving those roles the worktree |
| 224 | M4 trial findings 18–24 | HQ writes each task's closing message to the goal's `notes/` folder and names the files in later prompts | Mechanical | P1 | findings survive even if a document was never saved | pasting whole reports into prompts |
| 225 | M4 trial findings 18–24 | The checker finds web needs from the words of a task; best effort | Mechanical | P1 | it stops the obvious cases before any run; the CEO can still re-plan later | a new required field in the plan |
| 226 | M4 trial findings 18–24 | The CEO may change a running plan: one task replaced by one or more, one keeping its id | Mechanical | P1 | later tasks wait for that id, and finished work stays finished | planning the whole goal again |
| 227 | M4 trial findings 18–24 | The CEO re-plans a task by itself at most twice; the owner may ask any number of times | Mechanical | P1 | a plan that keeps changing is the owner's to look at | no limit |
| 228 | M4 trial findings 18–24 | Empty hands: the same model once more, then one size up, once | Mechanical | P1 | a second try is often enough, and Large rarely fixes a missing file | climbing at the first empty result |
| 229 | M4 trial findings 18–24 | Three planning runs until the owner answers the plan card, counted across relaunches | Mechanical | P1 | five ran in the trial | counting per launch |
| 230 | M4 trial finding 21 | The self-test runs by itself, once for each version and launch, and only when signed in | Mechanical | P1 | the owner asked for it; it is two short haiku runs | retrying a failed test by itself |
| 231 | M4 trial finding 21 | A version that passed shows no banner; the readiness line says so | Mechanical | P1 | after every update it would be noise | keeping HQ-CANARY-005 as a banner |
| 232 | Owner change 9, clarification | One original hall leads the mini gate: sawtooth roof, six-sided department floors, an L-shaped gallery, a curved stair around a tree, a clock window | Mechanical | P1 | the first round was too close to the photos | another finish of the first building |
| 233 | Owner change 9, clarification | The gallery runs along the two far walls only, not both long sides | Mechanical | P1 | nothing stands between the overview and the floor | mezzanines on both sides, as first written |
| 234 | Owner change 9, clarification | The first round's pictures move to `docs/gate-warehouse/first-round/`; the raw and golden versions are now of the new hall | Mechanical | P1 | the owner should first see one design | deleting them |
| 235 | Owner change 10 | The Business analyst is a toolbot by default | Mechanical | P1 | the owner's two lists leave it out; Product then has both looks | human; the owner can switch it |
| 236 | Owner change 10 | A toolbot's body is its tool, on a shared base with a shared face | Mechanical | P1 | reads from above and still looks like one family | one robot holding 32 tools |
| 237 | Owner change 10 | Each desk has a chair on one side and a dock on the other | Mechanical | P1 | any mix fits, and a human and a toolbot face each other | separate desks for each |
| 238 | Owner change 10 | The hub becomes one 12 cm step with two ramps set into it | Mechanical | P1 | 1:12 needs 1.5 m, which stays out of the path | a long ramp in the path; a level hub |
| 239 | Owner change 10 | The charging bay has a dock for every toolbot | Mechanical | P1 | the owner's test says idle toolbots park there | a few docks, the rest idle at desks |
| 240 | Owner change 10 | Paths grow from 1.6 m to 2.2 m, and the hall from 39 m to 41 m | Mechanical | P1 | two toolbots and a person pass without waiting | smaller floors |
| 241 | Owner change 10 | An employee waiting for the owner stays at its place | Mechanical | P1 | the owner looks for it there | parking it in the charging bay |
| 242 | Owner change 10 | The samples show each permanent role once, plus one temporary hire | Mechanical | P1 | the owner can check the default mix as it will be | filling the desks for looks |
| 243 | Owner change 11 | The tree and stair move from the far left to the middle, against the far gallery | Mechanical | P1 | the lounge can only be under them if they leave their cell, and that cell is what lets Product touch both Engineering and Design | the lounge squeezed round the stair, where the overview can't see it |
| 244 | Owner change 11 | The lift moves beside the tree, next to the meeting room | Mechanical | P1 | addition 5 asks for it, and the sketch's place is 20 m from that room; people's stair and robots' lift now stand side by side | two lifts |
| 245 | Owner change 11 | The hall grows at the entrance end | Mechanical | P1 | the spare bay has to be at the growing end, and the far end holds the clock wall, gallery and meeting room | moving the far wall and gallery with every bay |
| 246 | Owner change 11 | The lane has two loops with rounded bends, not one ring | Mechanical | P1 | one ring round the hub can't touch the outer zones; the second gives the dock two ways out | long dead ends |
| 247 | Owner change 11 | "Never crosses the human walkways" means only at a painted crossing | Mechanical | P1 | additions 1 and 7 together | bridges, or walkways that stop at the lane |
| 248 | Owner change 11 | 1.8 m is the least room between floors | Mechanical | P1 | that is what the approved hall has round the hub; everywhere else has 2.2 m | a smaller hub |
| 249 | Owner change 11 | A free desk has neither a chair nor a dock | Mechanical | P1 | its next owner's look isn't known yet | a chair by default |
| 250 | Owner change 11 | Robots carry no floating mark; the badge's amber count covers them from far away | Mechanical | P1 | the owner gave people the icons and robots the face | a mark over both, as in part 10 |
| 251 | Owner change 11 | In the evening, employees on a task or waiting for the owner stay | Mechanical | P1 | only real idleness moves anyone | sending everybody home |
| 252 | Owner change 11 | The floor plan is a file of numbers with tests, and the pictures are drawn from it | Mechanical | P1 | the owner's tests can run before M5, and M5 starts from the same numbers | checking the pictures by eye |
| 253 | Owner's answer to round 4 | One list of waiting items feeds the outbox, the Inbox count and the menu bar, and a Report ready to merge joins it | Mechanical | P1 | the owner named merges as parcels, and the counts must always agree | counting held calls only |
| 254 | Owner's answer to round 4 | "Finished" for the Shipped wall means merged | Mechanical | P1 | a Report the owner hasn't accepted isn't shipped | a card when the Report is ready |
| 255 | Owner's answer to round 4 | The camera opens on the balcony's view, then eases to the overview | Mechanical | P1 | keeps both the balcony (R5) and the approved overview | moving the overview to the balcony, where the gallery hides Engineering |
| 256 | Owner's answer to round 4 | The chime is the sound of HQ's own notification | Mechanical | P1 | macOS silences it in a Focus; reading the Focus state itself needs an entitlement from a paid account | reading macOS's private Focus files |
| 257 | Owner's answer to round 4 | The demo lights no rack and hangs no card | Mechanical | P1 | it is recorded, and both stand for real work | lights for show |
| 258 | Owner's answer to round 4 | A waiting employee walks to the outbox (replaces 241, and 251 in part) | Owner | — | the owner's A3 | staying at the desk |
| 259 | M5 build | Real-time sun, image light and spotlights instead of baked light | Mechanical | P1 | the hall grows and the light follows the clock | baked light per size and hour |
| 260 | M5 build | Own grid and lane graph in `HQBuilding` instead of GameplayKit | Mechanical | P1 | pure numbers, testable without a screen, one lane graph for robots | `GKGridGraph` per bay |
| 261 | M5 build | One growth step is one row of floors | Mechanical | P1 | the honeycomb and lane go on unbroken | single window bays |
| 262 | M5 build | Extra levels are reached by the lift, and a grown hall gets a second charging rail | Mechanical | P1 | robots need the lift anyway | a stair per level |
| 263 | M5 build | `HQScene` is its own package and draws with RealityRenderer | Mechanical | P1 | it draws only when something changes, below 1% CPU at rest | `RealityView`, which keeps drawing |
| 264 | M5 build | Unit tests never open the owner's office, and test builds carry the suffix `.test` | Mechanical | P1 | tests must not touch real work | one shared id |
| 265 | M5 build | V and B are named in the menu titles, not set as menu shortcuts | Mechanical | P1 | a menu shortcut would eat typing | single-letter shortcuts |
| 266 | Owner change 12 | The hall gets about 1.75 times the floor | Mechanical | P1 | 3 m gaps round eight-place floors need eight bays | six-place floors in a smaller hall |
| 267 | Owner change 12 | The lane runs in the middle of the gaps | Mechanical | P1 | the most room to desks on both sides | a lane beside each floor |
| 268 | Owner change 12 | The outbox stands along the west wall, facing the hall | Mechanical | P1 | its parcels are in sight in both cameras | a free-standing counter |
| 269 | Owner change 12 | The entrance is open to the roof; the left gallery starts behind it | Mechanical | P1 | the door view isn't under a ceiling | a gallery along the whole wall |
| 270 | Owner change 12 | Badges and marks are laid out together, and a mark that steps aside keeps a line to its owner | Mechanical | P1 | they have a fixed size on screen, so no fixed place works in every window | fixed places only |
| 271 | M5 build | Each state has a reference picture per look, compared with a strict tolerance, in place of a snapshot library | Mechanical | P1 | the renderer draws the same scene identically, so no dependency is needed | swift-snapshot-testing |
| 272 | M5 build | The camera glides to 9 m from a clicked employee | Mechanical | P1 | at 15 m a person was too small to read in the larger hall | 15 m |
| 273 | M6 part 0 | The Strategy / business development card is called `strategy`, and the Market researcher's lead follows it | Mechanical | P1 | the office already draws the role under that name, so one name fits both | `strategy-business-development` |
| 274 | M6 part 0 | A build task that isn't technical is reviewed by its department's lead (a colleague when the lead did it); Engineering and Data stay with the Tech lead | Owner rule | P1 | the owner's "second employee from the same department" | the Tech lead reviews everything |
| 275 | M6 part 0 | The draft line and unknown contact details are checked by HQ as soon as the writer hands back, and again in QA; contacts in the owner's goal, answers or original files are fine | Mechanical | P1 | a rule HQ can read by itself shouldn't depend on a model noticing, and no review is spent on a draft that breaks one | only a line on QA's card |
| 276 | M6 part 0 | Financial analyst, Data analyst and Data engineer are refused every network call outright, with no Inbox card and no use of an earlier Allow | Owner rule | P1 | "never send data anywhere" leaves nothing to approve | ask in the Inbox like other roles |
| 277 | M6 part 0 | `touches_sensitive` is an optional plan field, false when missing; when true the plan needs a Security engineer task in Test | Mechanical | P1 | plans saved before it still open | a required field |
| 278 | M6 part 0 | The Technical writer moves to Engineering and the Intern to People and admin with W, as in the owner's table; HQ corrects its earlier copies only when their contents are exactly what it installed. Replaces part of 151 | Owner rule | P1 | an edited card is the owner's | leave the old copies |
| 279 | M6 part 1 | `employees` holds only who works here now; hires and releases are read from the event log. Triggers in the database refuse to remove, move or demote a role's last permanent employee | Mechanical | P1 | one guard no code path can go around, and no second history to keep in step | a `released_at` column and a check in Swift only |
| 280 | M6 part 1 | No older roster was ever stored, so the migration gives earlier tasks the employee their role stands for and renames the two old roles (Product lead, Designer) | Mechanical | P1 | the only trace of the M2 roster is the role on each task | nothing to migrate |
| 281 | M6 part 2 | All goals share one set of working slots, and planning takes one too | Fix | P1 | the cap of 3 was counted per goal, so three goals at once could run 9 agents | a cap per goal |
| 282 | M6 part 2 | An employee does one task at a time, from its start to its merge; reviews and checks by the lead and QA run inside that task's slot | Mechanical | P1 | it is what makes a second copy useful, and it matches the office | one task per run |
| 283 | M6 part 2 | Fair share by turns: each turn costs a project 1/3, 1/2 or 1 by its priority, and the lowest total goes next; a project that waited 30 minutes goes first | Mechanical | P1 | exact over time with only 3 slots, and nothing to tune | live tasks compared with a quota |
| 284 | M6 part 2 | "Keep 3" on the cap card means not again for a day; "Remind me later" means 2 hours; a card that no longer holds is taken back. Its time and tokens appear only when every waiting role has finished tasks to go by | Taste | P5 | the owner set only "at most every 2 hours"; no made-up numbers | ask every 2 hours whatever the answer |
| 285 | M6 part 2 | "Always for this employee" stays with the role, so its copies have it too | Mechanical | P1 | a copy is the same role with the same card | a grant per copy |
| 286 | M6 part 2 | A leaving copy's last turn continues its last work session with read-only tools; with no session or folder left it just leaves, and while work is paused it waits | Mechanical | P1 | its lessons from each task are in the notes already | a fresh session that would know nothing |
| 287 | M6 part 2 | The workload chart is one strip per department that had work: working above a line, waiting below it, the most at once in each half hour | Taste | P1 | DESIGN.md's two colours measure as the same to someone with red-green colour blindness (ΔE 3.8), so the side of the line says it too | stacked bars in the two colours |
| 288 | M6 part 2 | A saved role card or handbook works from the next task on, without a relaunch; a card with a mistake can't be saved; the version before each save is kept in `earlier/` beside it | Mechanical | P1 | the owner sees the effect of an edit, and never loses one | read the cards only at launch |
| 289 | M6 part 2 | A project's priority is set in the New goal sheet and on the Staff window's Workload page | Taste | P5 | it is the same question as who is busy with what | a Projects window |
| 290 | Trial finding 25 | At launch HQ holds every unfinished goal against today's rules: it saves documents that are only in a closing message, does again a task whose document is nowhere or was written without its inputs, and restarts the tasks after it | Mechanical | P1 | a goal keeps the plan, the "done" marks and the cards of the HQ that made them, so a fix never reached it | ask the owner to discard and start again |
| 291 | Trial finding 25 | A task that never ran is held against the plan checker once before its first run, and the CEO changes the plan | Mechanical | P1 | the plan may be older than the checker, or a card may have changed since | check only new plans |
| 292 | Trial finding 25 | The web comes from Claude Code's own search and page reading, for roles with Web on their card; one card per goal asks before the first task that needs it, with "for every goal" on it. Anything but a yes is a no | Owner's request | P1 | no account, no key, nothing posted; the owner asked to be asked once | a separate search service; asking for every page |
| 293 | Trial finding 25 | An answer to the CEO's own question goes back to the CEO, not to the employee | Mechanical | P1 | its options are about the plan | a note to the employee |
| 294 | Trial finding 25 | Settings → General and About show the build time and commit, written by a build step | Mechanical | P1 | "is this fix in what I'm running?" had no answer | a version number bumped by hand |
| 295 | M6 part 3 | The night shift is off until the owner turns it on, so nobody trains before that; 01:00 to 07:00 when on | Mechanical | P1 | training uses the owner's quota | on by default |
| 296 | M6 part 3 | A night's group is the staff divided by the days, rounded up; before a session has been measured, one is taken to cost 40,000 tokens | Mechanical | P1 | everyone gets a turn in N days, and the first nights stay inside the tenth | a fixed number a night |
| 297 | M6 part 3 | In training: no Bash, writing only in the session's own folder, reading only the official sites in `sources.yml`, no web for the finance, legal and data roles. Anything that would ask the owner is refused | Mechanical | P1 | nobody is awake to answer | wait for the morning |
| 298 | M6 part 3 | A session may propose two changes at most, never to a card's front matter; the trainee never sees the rubric; unanswered changes come back in the next report | Mechanical | P1 | permissions stay the owner's, and a report stays short enough to read | change the card and report it |
| 299 | M6 part 3 | Tidied notes take effect at once and can be put back from the report | Mechanical | P3 | they are the employee's own notes; lessons written since then stay | a yes for each note |
| 300 | M6 part 3 | HQ looks for a newer gstack once a week by reading one public file; a card asks before upgrading, and "Not now" holds for that version | Mechanical | P1 | the owner's own Claude Code uses the same install | upgrade by itself |
| 301 | Owner change 13 | A meeting's decision is the CEO's, unless the options differ a lot, it touches an owner's topic, the budget ran out or the card can't be read. Replaces "the final call is always the owner's" | Owner rule | — | "conflicts between employees after a decision meeting" | every meeting ends in an owner card |
| 302 | Owner change 13 | Plans start by themselves whatever their size. Three things still wait for the owner: a real project folder (gate 3), an estimate over the threshold, the quota reserve | Owner rule | — | plans are the CEO's; the folder is "leaving the workspace" | keep "more than 8 tasks" |
| 303 | Owner change 13 | The threshold is 1,000,000 tokens, changeable in Settings → Approvals. The estimate uses what earlier tasks of each role took, or 60,000 a task before there is any history | Taste | P5 | the owner named a threshold but no number; about 16 tasks | no threshold until it's set |
| 304 | Owner change 13 | A training change that widens a role's tools, paths or network is always the owner's. One that only touches words about them is the owner's by default | Mechanical | P1 | the change's two lists overlap, and the locked one wins | one group for both |
| 305 | Owner change 13 | The owner's topics are found by HQ reading the words of the question, the options and the CEO's answer; when in doubt, the owner is asked | Mechanical | P1 | a false alarm costs a card, a miss breaks a guardrail | trust the CEO's own label |
| 306 | Owner change 13 | The CEO is still asked about an owner's question, only for its recommendation | Owner rule | — | the first button is the CEO's recommendation | send the bare question |
| 307 | Owner change 13 | "Yes, for every goal" on the web card and "the CEO may allow web reading" are one setting | Mechanical | P1 | two switches for one question could disagree | keep both |
| 308 | Owner change 13 | Re-planning one task moves from Large to Medium; a second look, or a goal-level review that failed, runs on Large | Owner rule | — | "Medium by default, Large for escalation checks or plan-wide changes" | all re-plans on Large |
| 309 | Owner change 13 | Running again after a crash or a usage limit isn't recorded as a decision | Mechanical | P1 | HQ does it by a fixed rule, and nobody chose anything | a record for each |
| 310 | Owner change 13 | No delay is added so that a decision can be overturned; most effects start at once | Mechanical | P1 | the owner asked for less waiting; "Next time ask me" covers the rest | hold every decision for some minutes |
| 311 | Owner change 13 | A training change of wording can be overturned as long as its new words are still in the card or handbook; model step-ups can't, only "Next time ask me" | Mechanical | P1 | The words can be put back exactly; a run on a bigger model has already happened | Overturn only until the next run starts |
| 312 | Owner change 13 | With the web handed over, HQ writes the yes in the CEO's name without asking a model, and only for reading public pages | Mechanical | P1 | The rule is already decided; a call would cost usage and could only agree | Asking the CEO each time |
| 313 | Owner change 13 | A hire the owner overturns or turns down isn't tried again for 3 hours | Taste | P1 | Otherwise the same queue would bring the same hire back on the next check | Never again; asking at once |
| 314 | Owner change 13 | What a goal is expected to use is the average of what earlier tasks took, 60,000 tokens each before there are any, without cache reads; over 1,000,000 the plan waits for the owner | Taste | P1 | It is HQ's own record, and the owner can move the threshold in Settings | The model's own guess |
| 315 | Owner change 13 | "Try again" is refused as an answer when what a task needs is still missing | Mechanical | P1 | Trial finding: the same task failed the same way three times | Trusting the reply |
| 316 | Owner change 13 | The usage-limit card, the raised budget, the gstack upgrade and "the CEO couldn't plan" stay with the owner | Owner rule | P1 | They are about spending, HQ's own rules, or the CEO itself failing | Handing them to the CEO |
| 317 | Owner change 13 | The recommendation is the card's one prominent button when it comes first; a label with several words is its own button, a single word gets "Choose" | Taste | P1 | DESIGN.md: one prominent action per card | A badge alone |
| 318 | Owner change 13 | The old "Ask me before a goal uses the web" switch moves into Settings, Approvals; an earlier "for every goal" is kept | Mechanical | P1 | One place says who decides what | Two switches for one rule |
| 319 | Owner change 14 | Free space in the air is read from the drawn models, not from a second plan of heights | Mechanical | P1 | It can't disagree with what the owner sees, and new furniture needs no extra work | hand-made boxes for every beam and lamp |
| 320 | Owner change 14 | On foot, the floor plan decides, and the models only add what hangs at eye height | Mechanical | P1 | Chairs and pots need a body's width, not a camera's | cubes for the feet too |
| 321 | Owner change 14 | The glass rooms get real openings with sliding doors; staff used to walk through the glass | Mechanical | P1 | "Every room can be entered", for everyone | doors only for the owner |
| 322 | Owner change 14 | Double-click goes there in every view; ⌘0, Home and Esc go home | Owner rule | — | the owner asked for it "in any mode" | keep double-click as home in the overview |
| 323 | Owner change 14 | Tab goes place by place, people last; past the last one it leaves the office | Owner rule | — | keyboard access must not trap the focus | Tab through employees only |
| 324 | Owner change 14 | Esc closes a card or list, stops following, leaves a room, then goes home, one step each | Taste | P1 | nobody is thrown out of the hall by closing a panel | Esc always goes home |
| 325 | Owner change 14 | Reduce Motion fades through the panel's colour in 0.4 s; it used to cut | Owner rule | — | the owner asked for a fade | cuts |
| 326 | Owner change 14 | Colleagues wait for the owner, and after a second the owner is stepped aside | Taste | P1 | nobody is walked through, and work never hangs on where the camera stands | figures walk round the owner |
| 327 | Owner change 14 | The glance and nod move only the head; the hands go on | Mechanical | P1 | "without interrupting the work" | a waving pose |
| 328 | Owner change 14 | Little things on desks farther than 15 m aren't drawn while flying or walking; zones have no simpler models | Taste | P1 | 95% of pictures take under 12 ms, so there is nothing to win | a second set of models |
| 329 | Owner change 14 | The scene package is optimised in Debug builds too | Mechanical | P1 | reading the models took minutes without it, and the owner runs a Debug build | only Release |
| 330 | Owner change 14 | Preferences read setting by setting, so a new one never resets the others | Mechanical | P1 | the old reading would have dropped the owner's hours | a second preferences key |
| 331 | Owner change 15 | One east wing holds the garage, the play zone and the gym | Taste | P1 | one roof and one glass wall, and the hall can still grow at the entrance end | a separate annex at the entrance, in the way of growth |
| 332 | Owner change 15 | The focus booths stay on the left gallery | Taste | P1 | loud and quiet are to be apart, and the right side is now next to the play zone | the right mezzanine, as in A |
| 333 | Owner change 15 | The climbing wall stands on the brick wall of the wing | Taste | P1 | it is the tallest plain wall, and the sawtooth walls are full of windows | the sawtooth wall |
| 334 | Owner change 15 | The aquarium is the wall between the play zone and the gym | Taste | P1 | both see it, and it takes no floor of its own | a tank against the outer wall |
| 335 | Owner change 15 | What a later level brings has its place marked in floor tape | Taste | P1 | the owner sees what is coming, and nothing has to move | an empty wing |
| 336 | Owner change 15 | Which level brings what, as in part 16's table | Taste | P1 | the owner fixed level 1 and the rooms of 2 to 5; the rest is spread evenly | everything at level 3 |
| 337 | Owner change 15 | Pictures of levels 1 and 5 before any app work | Owner rule | — | change 15, F and the order of work | build first |
| 338 | Owner change 15 | Round 6 is approved with its four choices: booths stay on the left gallery, climbing wall on the brick wall, garage in the wing's entrance end, the spread over levels 2 to 5 | Owner rule | — | the owner's answer, 24 December | — |
| 339 | Owner change 15 | Departments stand on rugs with round corners and Leadership on a wood platform; the hexagon stays only as the space each zone keeps | Owner rule | — | the owner's answer; every distance rule still holds unchanged | smaller hexagons, rugs with an outline |
| 340 | Owner change 15 | A zone's only name is on its badge, also in fly and walk within 20 m; zones without desks get a small name plate | Owner rule | P1 | painted names and low signs are gone, so the badge has to be there in every view | badges only from above |
| 341 | Owner change 15 | A glass room keeps the one word on its own wall (Meeting, Huddle, Library, Coffee, Focus) | Taste | P5 | it is that room's only name and not painted on a floor | plates for rooms too |
| 342 | Trial finding 26 | The canvas in the window reports itself to the model; the one made last doesn't count | Mechanical | P1 | SwiftUI makes two and shows one, so nothing woke a resting picture | waking every canvas |
| 343 | Trial finding 26 | The office takes the keys whenever the window itself has them; another control keeps its focus | Mechanical | P1 | one rule covers every panel, and keyboard users aren't trapped | a call after each panel |
| 344 | Trial finding 26 | The window tests run in a window at 2% opacity that lets clicks through, on every run | Mechanical | P1 | they would have caught this; the owner can go on working | leaving them for later |
| 345 | Owner change 16 | Ways are searched in an actor that keeps its buffers and stamps the cubes it used | Mechanical | P1 | nothing of 4 million cubes is cleared, and no picture waits | a coarser grid, which would miss doors |
| 346 | Owner change 16 | Walking within 60 degrees of the stair's middle counts as walking into it; walking past doesn't | Taste | P1 | no aim needed, and nobody is pulled in from the side | always leading whoever is near |
| 347 | Owner change 16 | On the steps the keys go up or down, whichever is nearer to where the owner looks; the view turns along unless they look round | Taste | P1 | no exact aim is needed | steering on the steps |
| 348 | Owner change 16 | Fly keeps 20 cm in the open, and 12 cm at door height near doors and in rooms, with a pull to the door's middle | Mechanical | P1 | every door passes, and nothing is clipped | walk rules indoors |
| 349 | Owner change 16 | Mouse-look is on by default and starts only with a click on nothing; a click on a person still opens their card | Taste | P1 | the owner asked for a click to capture | a mode to switch on first |
| 350 | Owner change 16 | Any panel, the lift's floors and another window let the pointer go | Mechanical | P1 | their buttons need it | Esc only |
| 351 | Owner change 16 | "Invert look" turns both directions, for dragging and mouse-look | Taste | P5 | one switch, one meaning | a switch for each |
| 352 | Owner change 15 | The second floor's stair runs along the platform's front, not under it | Mechanical | P1 | it keeps the walkway below free and can be climbed from the hall | the stair under the platform |
| 353 | Owner change 15 | The four cars stand 3.1 m apart instead of further, so the garage's glass door is free | Mechanical | P1 | a door the owner can't get through is a bug | fewer cars |
| 354 | Owner change 15 | The second floor and the wing's mezzanine are for people; robots stay on floors their wheels can reach | Mechanical | P1 | robots can't climb a stair, and the lift doesn't stop there | robots that jump floors |
| 355 | Owner change 15 | Breaks in the wing only after long work: 30 minutes gives a game, 2 hours a nap; a planned job keeps them in the hall | Taste | P1 | life in the wing says something true about the work | random visits |
| 356 | Owner change 15 | The terrace has a made-up skyline, drawn only while the owner is up there | Taste | P1 | a view without cost for the rest of the office | a photo of a real city |
| 357 | Owner change 15 | No leaf hangs over the spiral stair, and no lamp hangs under the second floor | Mechanical | P1 | nothing may be in the owner's face | ways round the leaves |
| 358 | Owner change 15 | Level 2 needs 3 merged goals, 3 days and 50% first-time QA; level 3: 10, 14, 60%, training 6; level 4: 25, 45, 70%, 7; level 5: 50, 90, 80%, 7.5 | Taste | P1 | all four numbers count, and level 2 can be reached without night training | one score made of all four |
| 359 | Owner change 15 | First-time QA is counted over the last 20 checked tasks, training over the last 20 exercises | Taste | P1 | an old bad week doesn't hold the office back for ever | all time |
| 360 | Owner change 15 | Upgrades of the office are on the list that is always the owner's; the database refuses one from the CEO | Owner rule | — | assistant addition 5 | a normal question |
| 361 | Owner change 15 | The page is called Upgrades, after Usage (⌘6) | Mechanical | P5 | Office is already the hall's own page | two pages called Office |
| 362 | Owner change 15 | A skipped or switched-off upgrade stays on the page and can be switched on again | Taste | P1 | a no today isn't a no for ever | a card that asks again |
| 363 | Owner change 15 | No sounds for the play zone and gym for now | Taste | P5 | macOS tells an app about Focus only with a special entitlement, and the owner wants silence then | sounds that ignore Focus |
| 364 | Trial finding 27 | The Task board is a plain stack, like the Inbox | Mechanical | P5 | a `List` keeps old row heights (findings 3 and 27a) | fixed row heights |
| 365 | Trial finding 27 | Goals in progress show their tasks from the start; finished ones are closed | Taste | P1 | the owner wants to see the tasks as soon as there is a plan | all closed |
| 366 | Trial finding 27 | After ⌘N the Task board opens | Taste | P1 | the new goal's row says how it goes, so no message is needed | a message on every page |
| 367 | Trial finding 27 | "Bring into your project" copies the files into one new folder that the owner chooses | Owner rule | — | adds only, never changes or commits, and needs the owner's click | a merge into the owner's branch, which is gate 3 |
| 368 | Trial finding 28 | A plan can name the goal it builds on (`after_goal`); HQ waits for its merge and clones its merged `main` | Owner rule | — | the owner asked for it; a clone of its own keeps the first goal's repo untouched | working in the first goal's repo |
| 369 | Trial finding 28 | The CEO's plan makes the link; a goal that names another must say which one, or "none" | Mechanical | P5 | the numbers are the owner's own, so HQ can't match them safely | matching "goal 1" to the first goal |
| 370 | Trial finding 28 | Missing work of a named goal becomes a card without a CEO run, once per task | Mechanical | P1 | HQ already knows the answer, and the runs cost usage | asking the CEO first |
| 371 | Trial finding 28 | A CEO question is a repeat when it shares 40% of its main words with one that was answered; it's sent back once, then HQ's own card shows | Taste | P1 | the trial's three questions match and an unrelated one doesn't | an exact match, which catches none of them |
| 372 | Trial finding 28 | Close and restart makes a new goal with the same plan (`-r2`) and discards the old one | Taste | P5 | the old goal's history stays as it was | resetting the old goal's tasks |
| 373 | M6 inspector | The inspector stands beside the office from a 1200pt window (980pt without the sidebar) and lies over it below that; it opens with a person, or stays open from View → Show inspector (⌥⌘I) | Mechanical | P1 | the office keeps its room while nobody is chosen | always open |
| 374 | M6 inspector | People are ⌥⌘1–⌥⌘9 (the first nine desks), because ⌘1–⌘7 are the pages | Mechanical | P5 | the pages had the keys first | moving the pages' keys |
| 375 | M6 inspector | A message ends the live run and resumes the same session with "The owner says: …"; two messages both arrive; a paused task reads it on Resume. Someone who waits for a card, sleeps or is in a meeting says why they can't be reached | Mechanical | P1 | the CLI takes no words in the middle of a run | a second session beside the first |
| 376 | M6 inspector | Stop ends the run and leaves a card with what may happen next (try again, re-plan, leave out); nothing is deleted and nothing starts by itself | Mechanical | P1 | Stop must not lose work or strand the goal | failing the task |
| 377 | M6 inspector | Files changed are read with git without locks, every 6 seconds at most and only while someone is chosen | Mechanical | P3 | never in the way of the work, nothing when nobody looks | file watching for the Now tab |
| 378 | M6 History | One row for each task and purpose, from the sessions table (index in schema v15), 40 a page, searched in the database | Mechanical | P3 | a year of work must page | loading everything |
| 379 | M6 Activity | Activity is the last page in the sidebar (⌘7); only events with a sentence of their own are shown, and the demo's are not | Mechanical | P5 | the other pages keep their keys | raw event names |
| 380 | M6 digest | A card that waited before the owner left is counted but isn't news, so it makes no digest by itself; work that simply goes on makes none either | Mechanical | P1 | otherwise one old card would bring a digest after every hour away | every waiting card is news |
| 381 | M6 digest | HQ notes only the time of the last key, click or scroll in its own window, in memory; signs of return are the unlock, HQ coming to the front, and the Mac waking | Mechanical | P1 | enough for "an hour without the owner", nothing about them is kept | watching input in all apps |
| 382 | M6 digest | With notifications off, the digest shows as the message under the toolbar | Mechanical | P1 | the owner still learns what happened | no digest |
| 383 | M6 keep-awake | The Mac is kept from idle sleep only while a task is Working; the display may sleep | Mechanical | P3 | work goes on, the battery and the screen are spared | keeping the display on |
| 384 | M6 reserve | The reserve keeps the last 20% of a usage window (5 to 50%, on by default) and also acts on Claude Code's own warning; the token ceiling exists but has no default | Mechanical | P1 | the CLI says how full the window is, so no number has to be guessed; a ceiling without a measured value would be a guess | a made-up token default |
| 385 | M6 reserve | The pause looks like a notice, not an error, says when work starts again, and has "Work anyway" until that reset, because a weekly window can be days away | Mechanical | P1 | nothing is wrong, and the owner decides | a red banner; waiting without a way out |
| 386 | M6 reserve | The ceiling counts the last 5 hours, day and night alike | Mechanical | P5 | one rule covers the night shift too | a second total for each night shift |
| 387 | M6 Watch | Watch follows the newest saved file and stays with one the owner picks; code opens on its changes, pages, documents and tables on how they look | Mechanical | P1 | "as it takes shape" without choosing a file first | a file browser |
| 388 | M6 Watch | A document in the goal's shared folder shows only if the plan asks this task for it or they wrote it; links that lead out of the folder are never followed | Mechanical | P1 | the folder is shared by the whole goal | every document of the goal |
| 389 | M6 Watch | Text, changes and commands pass the redactor; a web page, picture or PDF is shown as saved and can't be redacted | Mechanical | P1 | the page must look like itself, and it never leaves the Mac | no previews |
| 390 | M6 Watch | Without its block rules the web view shows nothing; a test page tries scripts, pictures, styles, frames and requests, and an ordinary web view proves the test would notice | Mechanical | P1 | safe when something fails | showing the page anyway |
| 391 | M6 Replay | Replay reads the task's own commits from the goal's repo or its bundle, which is unpacked once beside the bundles; steps come from the run logs | Mechanical | P1 | works after the goal is merged or discarded | copies of the files for each step |
| 392 | M6 Reports | Reports and documents are drawn by one safe Markdown view: no HTML, scripts or pictures; links only to https and to files in ~/HQ | Mechanical | P4 | one renderer to trust | a web view for Reports |
| 393 | M6 fix | Short commands (`claude --version`, sign-in, model list) run on the same helper-free runner as git, with a deadline | Mechanical | P1 | under load the old one waited on threads that never got a turn, so HQ could think Claude Code was missing; found by the tests running side by side | a longer timeout |
| 394 | M6 budget (E3) | Tool calls and tokens are both counted from the run's own stream, tokens message by message; crossing either limit stops every run of the goal at its next event, and the gate denies "Goal budget reached" | Mechanical | P1 | the recorded streams carry usage per message, so the dollar cap in the spec isn't needed | `--max-budget-usd` |
| 395 | M6 budget | A run that HQ stops keeps the tokens its messages reported (they were lost before); a run whose safety hooks failed marks the count incomplete on the card, the Task board and the Report | Mechanical | P1 | a raise must not start from a too low number | counting only finished runs |
| 396 | M6 budget | The card is the goal's own state, not a stored question: Raise budget (prefilled with double the limit that ran out) or Stop goal. Only the owner answers it. A goal whose last run crosses the limit still gets its Report | Taste | P1 | finished work isn't held back | the CEO raising it |
| 397 | M6 budget | The planning run counts but isn't cut short; tokens include the cache, as on the Usage page | Taste | P5 | one number everywhere; half a plan is worth nothing | tokens without the cache |
| 398 | M6 Meetings | The notes are written as the meeting goes on, so the page reads along from the same file it keeps; a double-click on someone in a meeting, or a click on the room, opens it | Mechanical | P1 | no second copy of what was said | a live stream of events |
| 399 | M6 Meetings | "Ask another round" (in the spec since M4, never built) holds one more round with the same people, from the same notes; the new card stays the owner's, and the question isn't saved as a precedent | Mechanical | P1 | the owner asked, so the CEO doesn't decide it in between | a new meeting from the start |
| 400 | M6 settings | The meeting budget is a section of Settings → Usage, not a tab of its own | Taste | P5 | eight tabs already; it is a usage limit like the others | an 11-tab window |
| 401 | M6 menu bar | The icon carries the number that waits (the one Inbox list) as text beside it; the number working is in the menu's first line. A held call opens a small menu with the command, Allow once, Deny and Show in the Inbox; every other card opens its page; at most 8, then "Show all" | Taste | P5 | a menu bar has little room, and Allow should never be one stray click away from the command it allows | both numbers in the bar; Always in the menu |
| 402 | M6 menu bar | "Let everyone carry on" after Pause everyone or Emergency stop. Only the tasks stopped together go on; one the owner had paused before stays paused, and revoked grants stay revoked | Mechanical | P1 | without it the owner had to resume every employee by hand | resume everything that is paused |
| 403 | M6 pause | A paused task whose approval or question is still open goes back to waiting for it when it is resumed, not to work | Mechanical | P1 | it would have gone on without the owner's answer | leave it to the gate |
| 404 | M6 Reports | Open in Xcode, VS Code and Cursor (only those on this Mac), Show in Finder and a window of its own (⌘O). Before Merge they open the team's copy and say that changes there aren't merged | Mechanical | P1 | the brief names them; the merge takes commits only | one "default editor" setting |
| 405 | M6 History | Kept 1 year by default (3 months to forever, in Settings, General). Pruning takes whole merged or discarded goals by their last change, once a day: records.json, the bundles, the unpacked copy, logs and meeting notes go to the Trash in one folder, and only then do the rows go. The goal's row, tasks, usage, Report and files in ~/HQ/work stay. Training records aren't pruned | Taste | P1 | the owner's results and numbers must not change because a log grew old; a failed move keeps everything | row by row pruning; deleting goals |
| 406 | M6 History | Schema v16: events stay append-only except for a goal named in `pruned_goals`, which also keeps its work days and first tests, so the office's levels never lose what was earned | Mechanical | P1 | the record can't be rewritten by accident | dropping the trigger while pruning |
| 407 | M6 tests | An office in a test gets its own Trash folder, through `OfficeSetup.trash` | Mechanical | P1 | a test that merged or discarded a goal put its folders in the owner's Trash | trust that tests never retire goals |
| 408 | M6 faces | The heads beside names are drawn from the office's own models, once per role and look and only when shown, in the Inbox, the inspector, meetings, the watch wall and Staff. Without 3D there is none | Taste | P1 | DESIGN.md asks for a render of the employee's head; it can't drift from the figure in the office | pictures made in Blender and shipped |
| 409 | M6 VoiceOver | HQ announces only "waits for you", "is stuck" and "is done", once each, and nothing when it opens; the office's own element carries the count of working and waiting | Mechanical | P1 | the plan's accessibility rules | announcing every change |
| 410 | M6 keyboard | Space in the overview pauses or resumes the chosen one; while walking or flying it does nothing | Mechanical | P1 | the plan's shortcut; a stray press on foot must not stop work | Space everywhere |
| 411 | M6 Building | "Settings, Building" is a section of Settings, Office: what comes first when a department is full (length or a level), the longest hall (1, 1.5 or 2 times) and the days before empty floors go (1, 7, 30) | Taste | P5 | eight tabs already; twice the length is what the 60 fps check covers | free numbers |
| 412 | M6 design check | The app's accent was never named in the build, so buttons, switches and selections were the system's blue. It is fern now, with ink words on main buttons in dark appearance, and a test holds the catalog to DESIGN.md | Mechanical | P1 | DESIGN.md's primary; white on bright fern is 2.7 to 1 | white words everywhere |
| 413 | M6 design check | Increase Contrast has values in the catalog: darker separators, and no tint on needs-you rows and error banners | Mechanical | P1 | the plan's accessibility rules | leaving it to the system |
| 414 | M6 wake | When the Mac wakes, HQ checks its tools and pushes every unfinished goal once; broken runs follow the recovery rules | Mechanical | P1 | a check alone moved nothing that had stood still | waiting for the owner to look |
| 415 | M6 windows | Window frames and the sidebar's width are remembered by macOS itself; HQ adds nothing | Mechanical | P3 | the saved frames are in HQ's preferences already | an own autosave |
| 416 | M6 navigation | The sidebar lists the goals under way, each with its status mark. Choosing one shows only its tasks, or its Report when Reports is open; a page chosen by itself shows every goal | Mechanical | P1 | the UI specification; a filter that stays on unseen hides work | a filter that lasts across pages |
| 417 | M6 navigation | ⌘[ and ⌘] go back and forward through pages and goals (50 steps, not kept after quitting); the window's title names page and goal; Pause everyone stands in the toolbar beside New goal | Mechanical | P1 | the UI specification | back only |
| 418 | M6 shortcuts | ⌘I opens the owner's own list in the Inbox; ⌘3 opens the Inbox as it was left | Mechanical | P5 | both shortcuts are in the plan, and each does one thing | dropping ⌘I |
| 419 | M6 state table | Allow and Deny are confirmed in the line under the toolbar, a quiet office says to press ⌘N, and the Usage page says when it couldn't be read. An approval that runs out isn't kept grey for an hour | Mechanical | P1 | the UI specification's sentences; a card nobody can answer is clutter | grey cards |
| 420 | M6 design check | Buttons that are only words are fern; the system's link style is blue, which means information here | Mechanical | P5 | DESIGN.md's colours | the system's link |
| 421 | M6 documents | `STAFF.md` is written, the runbook covers M6, and the README says which four things have no override. The M4 trial instructions left the README | Mechanical | P1 | the plan's definition of done | waiting for M8 |
| 422 | M7 find, fixed in M6 | Every child process starts with no blocked or ignored signals, so Stop and Emergency stop end a run at the first signal | Mechanical | P1 | children took over the worker threads' blocked signals and only went at SIGKILL, 20 s later | a shorter grace |
| 423 | M7 brains | Codex and Gemini run behind `AgentAdapter` and are off behind two locks until 🛑 gate 4: a role card that names one isn't valid, and the handshake stops a run without Claude Code's proof | Mechanical | P1 | the owner's gate; off must hold even after a mistake | one switch |
| 424 | M7 brains | They rely on the CLIs' own fences, not on hooks: Codex skips untrusted hooks, lets a tool run when a hook fails, and never asks about web searches. The CLIs' own flags that bypass such checks are never used | Mechanical | P1 | the CLIs' own documentation | bypassing hook trust |
| 425 | M7 brains | Codex gets a permission profile per run (its worktree and the run's folders; no other reading, no network, no web); Gemini gets files only, no commands, because its sandbox can't limit the network without extra software | Mechanical | P1 | stay in the workspace; nothing leaves the office | Gemini's default sandbox, which reads everything |
| 426 | M7 brains | Neither CLI ever gets an API key from HQ's environment | Owner rule | P1 | a key would cost money | passing the environment on |
| 427 | M6 CPU at rest | A quiet office is read in full and redrawn every 30 seconds, not every 2; any write, run, click or change of page asks for it at once | Mechanical | P1 | the owner's HQ used about 3% of a core doing nothing; a test copy went from 3% to 0.6% (target: under 1%) | a slower look for everything |
| 428 | M8 one HQ | HQ locks its data folder before opening anything; a second HQ on the same office says HQ-LAUNCH-001 and does nothing | Mechanical | P1 | its recovery would take the first one's running employees for leftovers and stop them; installing makes two copies likely | trusting macOS to open only one |
| 429 | M8 install | The new build is checked and copied beside the old one, then swapped; a failure puts the old one back, and `--back` returns to the previous build. Only the HQ in `/Applications` has to be quit | Mechanical | P1 | the old order could leave no HQ; the "is it running" check never worked (`grep -q` under `pipefail`) | Sparkle (needs gate 2) |
| 430 | M8 older HQ | An older HQ refuses data from a newer one (HQ-STORE-005) and changes nothing | Mechanical | P1 | makes going back safe | opening it and hoping |
| 431 | Owner change 17 | HQ's icon is direction G, the network house, in Icon Composer's format with light, dark and tinted | Owner rule | P1 | the owner chose it from the pictures in `docs/gate-icon` | a separate drawing for 16 px, which would cost dark and tinted |
| 432 | Owner change 17 | The menu bar shows the house while all is well; trouble and pause keep their symbols | Mechanical | P1 | the state must stay readable there | always the house |
| 433 | Owner change 18 | No office levels: every item is in every office now, with a switch each | Owner rule | P1 | "remove all the upgrades or levels in the office and just update all of them now" | levels 1 to 5 with cards |
| 434 | Owner change 18 | The building keeps what is off, not what is on | Mechanical | P1 | an older or new office then has everything without a special case, and later items appear by themselves | a list of what is on, filled in once |
| 435 | Owner change 18 | An item the owner had switched off or skipped before is on again | Mechanical | P1 | the owner asked for everything now; the switch takes it out again | keeping the old choices |
| 436 | Owner change 18 | The page is called "Office items", and extra building floors "Floor 2" | Taste | P5 | no level is shown anywhere; "Office" is already the 3D page | keeping "Level 2" for floors |
| 437 | Owner change 18 | The meeting glass's milky film is not solid, and what arrives is solid only where it is let down | Mechanical | P1 | with everything on, the film shut the owner out of the meeting room | switching the frosting glass off |
| 438 | Owner change 19 | Pressing Turn on in HQ is the yes of gate 4 for that one tool | Owner rule | P1 | the owner's text says so; nothing is installed or run before it | asking again in a chat |
| 439 | Owner change 19 | Roles that may read the web stay on Claude Code whatever the role or goal says | Mechanical | P1 | the other brains have no internet, and a plan doesn't always say that a task needs it | guessing from the task's words |
| 440 | Owner change 19 | An API key found in Codex or Gemini counts as not signed in | Mechanical | P1 | a key is billed per use; only plans the owner already has may be used | using whatever sign-in is there |
| 441 | Owner change 19 | A task that changes brain starts a new session with the last one's notes | Mechanical | P5 | one tool can't open another's session | losing the notes |
| 442 | Owner change 19 | A used-up plan is a card in the topic "a bigger or smaller model" | Taste | P5 | the CEO may already decide that, and it never costs money | a new topic with its own setting |
| 443 | Owner change 19 | The sheet says that Gemini CLI no longer takes personal Google accounts, and Antigravity isn't added | Taste | P1 | the owner should know before installing; Google is reported to block other programs that drive Antigravity | leaving it to a failed sign-in |
| 444 | Owner change 19 | A program that has ended before HQ reads its start time still counts as started | Mechanical | P1 | a quick check that passed was now and then reported as failed, on a busy Mac | running the check again |
| 445 | Owner change 20 | One ordered list holds the main brain and who takes over; each service is in it once | Mechanical | P1 | one place to look, and no way to add a second account | a separate "main" setting and per-brain priorities |
| 446 | Owner change 20 | With Codex or Gemini as the main brain, the CEO and reviewers get cards that only read, checked again at each run | Owner rule | P1 | HQ can't check those tools' steps before they happen | letting them write inside the tool's sandbox |
| 447 | Owner change 20 | A reading run on Codex starts without its command tool, and HQ puts the changes and documents in the prompt | Mechanical | P1 | Codex reads files only through commands, so "read only" would still run them | trusting its read-only sandbox |
| 448 | Owner change 20 | HQ carries out a local model's five file tools itself, behind the folder fence and the approval gate | Mechanical | P1 | the model has no sandbox of its own | a third-party agent program around it |
| 449 | Owner change 20 | A runner that other computers can reach, or a model that runs on a server, is refused | Owner rule | P1 | "local only", and nothing leaves the Mac | a warning |
| 450 | Owner change 20 | Without Claude Code nobody reads the web and night training is off | Taste | P1 | only Claude Code's web reading is checked by HQ | turning on the other tools' web search |
| 451 | Owner change 20 | Planning and meetings move to the next brain without a card; a task under way asks the CEO's card | Taste | P5 | a plan has nothing to lose by moving, and the owner sees the moves that matter | a card for each |
| 452 | Owner change 20 | Turn off leaves a brain signed in; Sign out is its own button | Taste | P5 | the owner may use the program elsewhere | signing out whenever it is turned off |
| 453 | Owner change 20 | Waiting for a check to end has a thread of its own | Mechanical | P1 | on a busy Mac the time limit of a check was not kept | a longer limit in the test |
| 454 | Owner change 20 | share-check reads the owner's details from the Mac at run time and prints only what kind of thing it found | Mechanical | P1 | a list of them in the repository would share them | a list in the script |
| 455 | Owner change 20 | A shared copy is one commit in UTC in a new folder, never over an existing one, with no remote | Owner rule | P1 | the old history has the owner's name on every commit, and a time zone tells a place | rewriting the owner's history |
| 456 | Owner change 20 | The owner's briefs, trial notes and pictures of earlier rounds stay out of a shared copy; the plan and the build prompt go in | Taste | P5 | they are working papers, and 40 MB of the pictures explain nothing to a friend | copying everything |
| 457 | Owner change 20 | Recorded runs that quote gstack stay, with its MIT notice in LICENSES.md | Mechanical | P1 | the licence allows it when the notice goes along, and the tests need them | recording them again |
| 458 | Owner change 20 | doctor asks for any one brain and calls gstack optional; bootstrap gets Blender only with --art | Taste | P5 | a friend with only Codex could not get past doctor | a second set of scripts for friends |
| 459 | Owner change 20 | HQ is under the MIT licence, with the owner's public GitHub name on it; share-check allows the name given with --author in files, never its address | Owner rule | P1 | the owner chose both; the address is only needed on the commit | the owner's own name |
| 460 | Owner change 21 | The accent is #1B6A66 in light and #218079 in dark: the icon's own tile colour made just dark enough, or light enough, for white words | Accessibility | P1 | the tile runs from #0C4244 to #1B6A66; the first is nearly black on a button, and a lighter one fails 4.5:1 | one teal for both |
| 461 | Owner change 21 | Links in a line of text use a lighter teal in dark (#6CC5BB) | Accessibility | P5 | the button teal is too dim as words on a dark window | system blue links |
| 462 | Owner change 21 | HQ's own panel colours leave the asset catalog; views name colours by role and get the system's | Owner rule | P4 | they then follow Increase Contrast and the text size by themselves | keep warm greys |
| 463 | Owner change 21 | One card (NeedsYouCard), one message (InlineMessage), one setup page and one sheet carry every pop-up | Simpler | P4 | the brief's list is long, and a system look comes from few parts used everywhere | restyle each view alone |
| 464 | Owner change 21 | Things that wait are also notifications, but only while HQ is in the background; their one action is Show in HQ | Fits the brief | P1 | a choice between options can't be made well from a banner; approvals keep Allow once and Deny | answer everything from the banner |
| 465 | Owner change 21 | Esc on the first launch's first page closes it and HQ asks again next time | Owner rule | P5 | the brief wants every sheet to close with Esc; skipping isn't an answer | no way out |
| 466 | Owner change 21 | scripts/native-check fails on hand-drawn outlines, borders and shadows, in the commit hook; a reason in a comment allows one | Fits the brief | P1 | nothing in App/HQ needs one today | a style rule nobody checks |
| 467 | Owner change 21 | "qa" stays in the skill map although gstack 1.116 (27 December) no longer has it; without it the QA cards use their own checklist | Keep the choice open | P5 | an older or later gstack may have it, and the fallback already works | drop it from the map |
| 468 | Owner change 22 | One prominent button a page: of several Inbox cards only the first has it | Fits the brief | P5 | the brief wants one main action a screen, and every card needs its own buttons | a prominent button on every card |
| 469 | Owner change 22 | What a page no longer shows (model line, budget, project and brain of a new goal, floors) is one step away in a tooltip, menu or disclosure | Keep everything | P1 | calmer without losing anything | remove it |
| 470 | Owner change 22 | The hall is 48.1 by 61.2 m and 17 m high, 1.36 times the floor | Fits the brief | P1 | at least 1.3 times was asked, and the speed holds | 1.5 times, which costs more pictures a second |
| 471 | Owner change 22 | Lanes are worked out from the same paths robots drive on, and light up within about a metre of one that moves | Truth rule | P1 | paint and driving can't drift apart | a drawn texture |
| 472 | Owner change 22 | One badge for each department, also when it has two floors; Engineering's two teams keep one each (names: decision 479) | Fits the brief | P5 | each name exactly once | one badge a floor |
| 473 | Owner change 22 | From three people at the outbox on, one tag says "Needs you: X and 2 more" | No overlap | P5 | a pile of tags covers the door | a tag for each |
| 474 | Owner change 22 | The robots that wait get the same tag as people, also while the badges show | Fits the brief | P1 | "show who is waiting" holds for everyone | the face screen alone |
| 475 | Owner change 22 | After dark the ground outside is dim and cool | Design review | P5 | warm light on grass looked muddy | leave it |
| 476 | Owner change 22 | Behind other windows a changed view is stepped to its end and drawn once; news alone draws nothing | Fits the brief | P1 | never stale, and the idle target holds | keep drawing slowly |
| 477 | Owner change 22 | Reference pictures of every state were remade; two robot pictures are taken from another side, because the door and a frame hid the robot | Tests that prove something | P1 | a picture of a door can't show a wrong pose | keep the viewpoint |
| 478 | Owner change 22 | The status line counts the people at work, as the badges do, and what waits as the Inbox does; with one thing waiting a click opens that card, with more the list | Owner's answer | — | it counted tasks, so a CEO planning a goal was "1 working" on the badge and nobody in the line | count tasks |
| 479 | Owner change 22 | The badges read "Engineering: build and DevOps" and "Engineering: quality and security", also in Go to and the map; further Engineering floors count with the first | Owner's answer | — | the owner's words | "Quality & security" |
| 480 | Owner change 22 | A walk starts 4 m further in, past the rug, looking at the first desks, the hub and the stair | Owner's answer | — | six starts were drawn; this one shows most of the office and no rug | nearer the reception |
| 481 | Sharing | `scripts/share-update` adds main to the shared copy as one commit by the copy's own author. It is made and checked in a temporary clone, and the copy moves forward only when it is fit to share | Owner's answer | — | the copy is public now, so its history must never be rewritten | a new copy each time |
| 482 | Sharing | The before and after pictures of change 22 stay out of the shared copy, like those of earlier rounds | Consistency | P5 | decision 456 | share them |
| 483 | Install | `scripts/install` makes HQ.xcodeproj anew before every build. `scripts/share-update` makes one from the shared files before it accepts the commit, and then in the copy | Owner's answer | — | the project isn't in git, so after a merge it lacked `Native.swift` and the build failed with HQ-INSTALL-003 | only check that it exists |
| 484 | Owner change 23 | HQ works in its own clone in `~/HQ/repos`; Merge brings the work in as a branch, or into the owner's current branch when they choose that | Owner's answer | — | review note 1: nothing inside the owner's .git until Merge | worktrees in the owner's repo |
| 485 | Owner change 23 | Private files never become files in HQ's copy: a sparse checkout leaves them out while the commits keep them | Two locks | P1 | the merge stays exact, and a hook alone could be talked around | rewrite the history without them, which breaks the merge |
| 486 | Owner change 23 | A yes for a private file puts it in that task's worktree while a run lasts, and the run's log keeps no contents | Owner rule | P1 | that file and that task only, never in logs | a copy that stays |
| 487 | Owner change 23 | The estimate is a guess from the size, shown before the first look; the budget is twice that | Owner rule | P5 | "show estimated usage, cap with a budget" | count tokens with a run, which uses quota |
| 488 | Owner change 23 | A changed project is looked at again after 10 quiet minutes, checked every 15 | Low usage | P5 | a day of commits is one look | after every commit |
| 489 | Owner change 23 | A project goal's plan still waits for the owner's yes (decision 302 stays) | Keep the guardrail | P1 | the brief didn't lift it | start by itself |
| 490 | Owner change 23 | A plan in a project must say what it understood, and with failing tests a "continue" plan must fix them first; HQ checks both | Fits the brief | P1 | a prompt alone is a hope | prompt only |
| 491 | Owner change 23 | Projects is ⌘9, so ⌘1 to ⌘8 keep their pages | Don't break habits | P5 | the page sits third in the sidebar | renumber |
| 492 | Owner change 23 | Folders with keys (`.ssh`, `.aws`, Keychains), the home folder, `~/Library` and HQ's own can't be added | Safety | P1 | one wrong pick would grant everything | warn only |
| 493 | Owner change 23 | `scripts/share-check` also looks for the paths and briefs of the owner's projects, read from HQ's database when it runs | Owner's answer | — | review note 9 | trust that nobody pastes one |
| 494 | Owner change 23 | The Add sheet says that what employees read goes to Claude; New goal no longer says "nothing leaves this Mac" | Truth rule | P1 | with the owner's own files that sentence would mislead | keep it |
| 495 | Install | `scripts/install` gives the app the date of the install, and tells macOS it changed | Root cause | P1 | the build folder kept its first date, from before HQ had an icon, so the Dock went on showing the blank icon it had remembered; every layer of the icon draws | redraw the icon's layers |
| 496 | Roof terrace | The last bay of the roof is flat, over hall and wing, and the terrace stands on it with a rail all round | Owner's answer | — | the owner asked for a flat section over the back mezzanine; one strip for the whole width keeps both side walls and the far wall simple | only a flat patch between teeth |
| 497 | Roof terrace | The terrace is left of the clock, 17.1 m by 8.1 m (it was 15.6 by 6.5) | Taste | P1 | from above it would cover the clock window otherwise; the lift is at its right end, where the shaft already was | in the middle, over the clock |
| 498 | Roof terrace | The lift rides all the way to the roof, for the owner on foot, for the owner flying in the shaft, and for colleagues, who are now seen in it | Owner's answer | — | the shaft is in one place on every floor now, so nothing has to fade or vanish | keep the fade |
| 499 | Roof terrace | From above, the terrace is drawn, and hidden only while it stands between the camera and what it looks at | Consistency | P5 | a reference picture showed the tower in front of someone in the meeting room; the rest of the roof is hidden from above for the same reason | always drawn; never drawn |
| 500 | Roof terrace | A further floor of the building ends before the terrace while there is one; its lift door is on the hall's side | Mechanical | P3 | it would lie 1.1 m over the deck | move the terrace up with each floor |
| 501 | Roof terrace | Two state pictures are made anew (talking and paused) | Mechanical | P1 | only the light moved a little with the new roof: 0.44 and 0.34 of 255, looked at side by side | raise the tolerance |

### Eng review of the gate 1 changes: record (2026-12-19)

**Step 0, scope challenge.** Target: "Gate 1 decisions", "Owner changes" parts 0–8, and the M1 spike results
(runs 1–11, `Spikes/claude-headless/`). The owner changes add a lot (32 roles, hiring, training, a growing
building, Watch/History, meetings), but they are the owner's direction from gate 1, not reviewer scope; reducing
them would be a User Challenge. Existing code: only the M1 skeleton (`HQPaths`, `hq-hook` deny-all, scripts),
so nothing is rebuilt. Complexity is spread over M4–M6 behind pure modules (`HQCompany`, `HQBuilding`) with
fake-clock tests. Scope accepted as-is.

**Reality rows (premise table).**

| premise | claim | receipt | verdict |
|---|---|---|---|
| R1 | `--restricted` confines file tools and only `--settings` applies | run 1, run 7 fixtures; `claude-2.1.353/help.txt` | verified |
| R2 | a dead hook means no Bash at all (design doc) | run 2–4 fixtures: `echo`, `ls`, `git status` ran | **false** → S2 |
| R3 | `AskUserQuestion` always reaches the hook | run 9 fixture: not in `init.tools` under `-p` | **false** → S5 |
| R4 | gstack skills resolve from `~/.claude/skills` under `--restricted` | run 7 fixture | **false** → S4 |
| R5 | gstack roles need write access to `~/.gstack` | run 8 fixture with `GSTACK_HOME` | **false** → S1 |
| R6 | invalid settings are detected by the SessionStart post alone | run 5b: whole file dropped, sandbox too | **incomplete** → S3 |
| R7 | `$(...)` to the Inbox is workable for gstack phases | run 8 `bash.log`: 6 of 12 to the Inbox | **false** → S6 |
| R8 | `NWListener` can do the `LOCAL_PEERPID` check | `sys/un.h:89` has `LOCAL_PEERPID`; Network swiftinterface has no descriptor accessor | **false** → S7 |
| R9 | agent Bash can't reach the Unix socket | run 11 fixture: `PermissionError` | verified |
| R10 | hooks run outside the sandbox; PreToolUse fires for allowed tools | run 1, run 2 fixtures | verified |
| R11 | the process exits within 15 s after deny-and-end | run 6: 0.2 s | verified |
| R12 | 32 roles in 7 departments | `docs/owner-changes-2026-12-19.md`: 8 headings | corrected to 8 (row 54) |
| R13 | a `CHECK` constraint can enforce minimum staff | SQLite `CHECK` is per row | **false** → O4 |
| binding | gate 1 decisions table and decision log entries 49–54 | this file, "Gate 1 decisions" | no overruled default reintroduced |
| surface | `--plugin-dir`, `--settings`, `--restricted`, `--tools`, `--append-system-prompt`, `--resume` | `help.txt` | verified |
| numbers | 6/12 commands, 0.2 s exit, 46 s gstack phase | spike README `[measured: fixtures]`; 60 fps target `[estimated]` | tagged |

PLAN_REALITY: 16/16 applicable rows emitted, 0 unverified premises.

**Section 1, architecture (9 issues: S1–S5, S7, O1–O3).** Each is written up above with its fix. The ones that
change the system's shape are S5 (questions move from a hook path to the stream), S7 (the listener is a BSD
socket), and O3 (History owns git bundles). Agents still never get a path that changes HQ state.

```
 claude -p (restricted, sandbox)                       HQ app
 ┌─────────────────────────────┐    stream-json   ┌───────────────────────────────────┐
 │ SessionStart hook ──────────┼──┐               │ ClaudeCodeAdapter                  │
 │ PreToolUse hook (hq-hook) ──┼──┼─ AF_UNIX ───▶ │  ├─ HandshakeVerifier (S3) ─ fail ─▶ Blocked(.hooks)
 │ Bash (Seatbelt, no socket)  │  │  peer uid/PID │  ├─ hook_no_verdict watch (S2) ────▶ Blocked(.hooks)
 │ final text: ```hq-question  │  │  check (S7)   │  ├─ hq-question parser (S5) ───────▶ question record ─▶ Inbox
 └──────────────┬──────────────┘  │               │  └─ hq-lessons / hq-proposal (O1) ─▶ HQStore (notes)
                │ stdout          └─────────────▶ │ HQListener ─▶ DecisionEngine (/decide order)
                └───────────────────────────────▶ │ HQGit: bundle before clone removal (O3) ─▶ History
                                                  └───────────────────────────────────┘
 gstack phase: GSTACK_HOME=~/HQ/scratch/projects/<p>/gstack-home (S1), --plugin-dir hq-gstack (S4)
 meetings: --tools Read,Grep,Glob[,WebSearch,WebFetch] (O2)
```

**Section 2, code quality (5 issues: S6, O4, O5, O6, stale lines).** The compound-Bash rule reuses the existing
lexer and decision table rather than adding a second one. The stale lines were corrected in place (listed above).

**Section 3, tests.**

```
CODE PATHS                                              USER FLOWS
[+] HQAdapters/ClaudeCodeAdapter                        [+] Owner answers a question
  ├── HandshakeVerifier                                   ├── [GAP] [→E2E] (headless) block → card → answer → resume (run 10)
  │   ├── [GAP] pass on run 1                             └── [GAP]        prose question → card (run 9)
  │   └── [GAP] fail on run 5a, 5b, named check         [+] Staff window
  ├── [GAP] hook_no_verdict → SIGINT, Blocked(.hooks)     └── [GAP]        last permanent employee refused, reason shown
  └── hq-question parser                                [+] History
      ├── [GAP] valid, invalid, missing block             └── [GAP]        Replay after clone removal (bundle)
[+] HQApprovals/BashTable                               [+] Watch
  └── [GAP] run 8 corpus + eval/source/| sh/exec          └── [GAP]        fixture page: no script, no remote load
[+] HQListener (AF_UNIX)
  └── [GAP] wrong uid, PID outside group, TCP finds nothing
[+] HQStore: [GAP] min-staff triggers; [GAP] concurrent notes writes
[+] Meetings: [GAP] init.tools has no Write/Edit/Bash
[+] gstack runs: [GAP] home seeded per project, plugin names, nothing in ~/.gstack
[+] CLI canary: [GAP] handshake + kill-hook checks (T1)

LLM integration: [GAP] [→EVAL] the hq-question instruction in --append-system-prompt: the 5-goal smoke eval
checks that a real question comes back as a block

COVERAGE: 0/17 paths tested (no M2–M6 code yet)  |  every path has a planned test above
QUALITY: n/a (planned)  |  GAPS: 17 (1 E2E, 1 eval), all planned, 2 count as review findings (T1, T2)
```
Legend: ★★★ behavior + edge + error  |  ★★ happy path  |  ★ smoke check
[→E2E] = needs integration test  |  [→EVAL] = needs LLM eval

Test plan artifact: `~/.gstack/projects/hq/main-eng-review-test-plan-20261219-172335.md` (outside the repo).

**Section 4, performance (1 issue: O7).** The hiring tick reads one row per role every 3 minutes (32 rows; no
concern). Watch is bounded at 4 updates a second and only while watched. The building recomputes only on a
hire or release. History over a year is the one unbounded read: paged and indexed (O7); its size is unmeasured
and is measured in M6.

**Failure modes.**

| Path | Realistic failure | Covered by | Seen by the owner |
|---|---|---|---|
| handshake | a CLI update renames an `init` field | S3 + canary T1 | banner naming the check |
| dead hook | `hq-hook` crashes mid-run | S2 | Blocked(.hooks) card |
| question | the model writes the question in prose | S5 prose card | question card |
| question | the block's JSON is broken | S5 parse note | question card |
| listener | a stale socket from a crash | restart rule | banner, then recovery |
| compound Bash | a substitution hides a network call | every part must be allowed; sandbox denies network | Inbox card or a sandbox error in the log |
| gstack | gstack upgrade moves a skill | plugin dir rebuilt per version; skill-map test | Staff window gstack row |
| notes | two releases at once | O1 single transaction | nothing lost |
| history | clone removed before bundling | O3 ordering test | Replay keeps working |
| meetings | a role card asks for Write in a meeting | O2 tool list | denied structurally |

Critical gaps (no test, no handling, silent): 0 after these fixes. Before them, R2 (residual Bash with no
events) and R3 (a question that silently ended the turn) were silent.

**NOT in scope.** An MCP-based question tool (more surface than a parsed block, which works); keeping goal clones
for a year (bundles are smaller and don't touch the owner's guardrail); per-goal gstack homes (loses useful
project learnings); widening `--restricted` exceptions for gstack (the plugin dir works).

**What already exists.** `hq-hook` deny-all (M1) stays the fail-closed base; `HQPaths` gains
`scratch/projects/<p>/gstack-home`, `scratch/gstack-plugin/` and `history/`; the spike's `classify_bash.py`
and fixtures become the corpus and scenarios; the existing shell lexer and decision table take the compound rule.

**Worktree parallelization.**

| Step | Modules touched | Depends on |
|---|---|---|
| Handshake, hook_no_verdict, hq-question parser | HQAdapters | — |
| Compound Bash rule | HQApprovals | — |
| AF_UNIX listener with peer checks | HQListener | — |
| gstack home and plugin dir | HQAdapters, HQModel | handshake step (same module) |
| Min-staff triggers, notes from blocks | HQStore, HQCompany | — |
| Meetings tool list, history bundles | HQOrchestrator, HQGit | adapter steps |

Lane A: adapter steps (sequential, shared HQAdapters). Lane B: HQApprovals. Lane C: HQListener. Lane D:
HQStore/HQCompany (M6). Launch A + B + C in M3; D in M6; then the meetings and history step. Conflict flag:
HQModel is shared by A and D; land A's HQPaths additions first.

## Implementation Tasks (eng review of the gate 1 changes)
Synthesized from this review's findings. Assumptions: features ~30x, tests ~50x human ÷ CC time.

- [ ] **T11 (P1, human: ~1d / CC: ~30min)** — HQAdapters — HandshakeVerifier and the `hook_no_verdict` kill
  - Surfaced by: Section 1 — S2, S3 (R2, R6)
  - Files: `Packages/HQEngine/Sources/HQAdapters/`
  - Verify: fixture tests on runs 1, 2, 5a, 5b
- [ ] **T12 (P1, human: ~1d / CC: ~30min)** — HQListener — BSD `AF_UNIX` listener with `getpeereid` and `LOCAL_PEERPID`, restart on the same path
  - Surfaced by: Section 1 — S7 (R8); supersedes earlier T2 and T9
  - Files: `Packages/HQEngine/Sources/HQListener/`
  - Verify: wrong-uid and outside-group peers refused; restart with 3 live sessions; TCP scan empty
- [ ] **T13 (P1, human: ~6h / CC: ~20min)** — HQAdapters — `hq-question` block parser and the prose-question card
  - Surfaced by: Section 1 — S5 (R3)
  - Files: `Packages/HQEngine/Sources/HQAdapters/`, `Packages/HQEngine/Sources/HQApprovals/`
  - Verify: run 9 and run 10 fixtures; invalid-JSON case
- [ ] **T14 (P1, human: ~6h / CC: ~20min)** — HQApprovals — compound Bash rule
  - Surfaced by: Section 2 — S6 (R7)
  - Files: `Packages/HQEngine/Sources/HQApprovals/`
  - Verify: run 8 corpus plus negatives
- [ ] **T15 (P2, human: ~4h / CC: ~15min)** — HQAdapters — per-project `GSTACK_HOME`, plugin-dir builder, namespaced skill map, canary checks
  - Surfaced by: Section 1 — S1, S4; Section 3 — T1
  - Files: `Packages/HQEngine/Sources/HQAdapters/`, `Packages/HQEngine/Sources/HQModel/`
  - Verify: run 8 fixture; skill-map test; canary unit tests
- [ ] **T16 (P2, human: ~4h / CC: ~15min)** — HQStore/HQCompany — minimum-staff triggers; HQ writes notes and proposals from fenced blocks
  - Surfaced by: Section 1 — O1; Section 2 — O4
  - Files: `Packages/HQEngine/Sources/HQStore/`, `Packages/HQEngine/Sources/HQCompany/`
  - Verify: raw-SQL delete fails; concurrent release test
- [ ] **T17 (P2, human: ~4h / CC: ~15min)** — HQOrchestrator/HQGit — meeting tool lists; git bundle before clone removal
  - Surfaced by: Section 1 — O2, O3
  - Files: `Packages/HQEngine/Sources/HQOrchestrator/`, `Packages/HQEngine/Sources/HQGit/`
  - Verify: meeting `init.tools` test; Replay after removal
- [ ] **T18 (P2, human: ~2h / CC: ~10min)** — App — Watch `WKWebView` configuration
  - Surfaced by: Section 2 — O5
  - Files: `App/HQ/`
  - Verify: fixture page test
- [ ] **T19 (P3, human: ~2h / CC: ~10min)** — HQUsage/HQStore — one usage unit; History indexes and paging
  - Surfaced by: Section 2 — O6; Section 4 — O7
  - Files: `Packages/HQEngine/Sources/HQUsage/`, `Packages/HQEngine/Sources/HQStore/`
  - Verify: budget arithmetic on `result` fixtures; paging test

Earlier eng-review tasks T1, T3–T8, T10 carry forward unchanged; T2 and T9 are replaced by T12.

**Outside voice.** Codex isn't installed, so outside coverage is unavailable. No native subagent was dispatched
for this run (the owner waived the review stop, and a native pass isn't outside coverage anyway). Recorded as
unavailable.

**TODOS.md.** No new TODOs: every finding was either fixed in the plan or listed under NOT in scope with its
reason.

**Unresolved decisions:** none.

## Decision ledger (eng review of the gate 1 changes)
Each row was auto-decided under the owner's gate 1 waiver ("no further review stop", p1a), taking the
recommended option: rows 55–72 of the Decision Audit Trail. Row 64 (notes tidy applied with Revert) is a taste
call the owner can reverse at any time from the Training report.

Approval readiness: PASS (S1–S7, O1–O7, T1–T2: authorized auto-decisions under p1a, audit rows 55–72).

**Completion summary**
- Step 0: Scope Challenge — scope accepted as-is
- Reality rows: 16/16 applicable rows emitted, 0 unverified premises
- Architecture Review: 9 issues found
- Code Quality Review: 5 issues found
- Test Review: diagram produced, 2 gaps identified (T1, T2; the other 15 planned tests belong to S/O rows)
- Performance Review: 1 issue found
- NOT in scope: written
- What already exists: written
- TODOS.md updates: 0 items proposed to user
- Failure modes: 0 critical gaps flagged
- Unresolved decisions: 0 in this review
- Outside voice: codex, unavailable (CLI not installed)
- Parallelization: 4 lanes, 3 parallel / 1 sequential
- Lake Score: 17/17


## GSTACK REVIEW REPORT

| Review | Trigger | Why | Runs | Status | Findings |
|--------|---------|-----|------|--------|----------|
| CEO Review | `/plan-ceo-review` (via /autoplan) | Scope & strategy | 1 | clean, approved at gate 1 | SELECTIVE EXPANSION; E1–E3, E8 accepted; d1–d4 to gate 1 |
| Outside Review | codex (not installed) | Independent 2nd opinion | 0 | unavailable (CEO, DX, eng, eng of gate 1 changes); skipped (design) | — |
| Eng Review | `/plan-eng-review` | Architecture & tests (required) | 2 | ISSUES OPEN (all mapped to plan fixes and tasks T11–T19) | 17 issues, 0 critical gaps (gate 1 changes, after the M1 spike); earlier run: 32 issues, 0 critical gaps |
| Design Review | `/plan-design-review` | UI/UX gaps | 1 | clean (decisions auto-decided, confirmed at gate 1) | score: 2/10 → 8/10, 10 decisions |
| DX Review | `/plan-devex-review` (via /autoplan) | Developer experience gaps | 1 | clean, approved at gate 1 | score: 4/10 → 8/10, TTHW: unmeasured → ≤ 5 min target |

- **OUTSIDE COVERAGE:** codex: unavailable (CLI not installed) for CEO, DX, eng and the eng review of the gate 1 changes; skipped for design. Native Claude passes are not outside coverage.
- **VERDICT:** CEO, DESIGN AND DX CLEARED. The eng review of the gate 1 changes found 17 issues and fixed all of them in this plan and the design doc. Its status is "issues open" only because the work is mapped to tasks T11–T19, not because a decision is pending. eng review required (status issues_open by the log's rule).

NO UNRESOLVED DECISIONS
