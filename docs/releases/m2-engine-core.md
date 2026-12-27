# M2: the engine core on the fake adapter

Release notes, written as each step is committed. Nothing is pushed (🛑 gate 2 allows no remote); this file is
the PR description.

## Steps

1. Plan schema and the authoritative validator (JSON-path errors, schema corpus), CEO reply classification, the
   engine clock and test clock, `Timeouts`, the `Redactor`.
2. Role cards: model, front-matter schema, the full example card, field-level load errors.
3. HQStore on GRDB 7.12.1 (MIT): the v1 schema, online backup with `integrity_check` before migrating, restore
   on failure, redacted append-only events.
4. HQGit: HQ-owned clones (hooks off), scratch copies, work repos, task worktrees and merges, the owner-merge
   preflight, guarded retire (dry-run log, `git bundle` to `~/HQ/history`, Trash), the non-git copy-back
   transaction. Git runs through `posix_spawn`: `Process` with dispatch readers starved Swift Testing's pool.
5. HQAdapters: `AgentAdapter`, `ApprovalGate`, the stream-json parser for every recorded event type, the
   structural handshake (S3), `hq-question` and `hq-verdict` blocks, and the FakeAdapter with six scenarios
   built from the fixtures.
6. HQOrchestrator: the CEO planning run with the repair loop, the task graph at most 3 live runs at a time, the
   Tech-lead review and QA loop with notes back to the task's owner, merges into the goal branch with conflict
   cards, approvals and grants, questions, usage limits, crashes, the per-goal tool-call budget, and the Report
   with its Markdown renderer. Migration v2.
7. Recovery: each run in its own process group (stopped as a group, matched by PID and start time), the
   recovery table on relaunch, the CLI session stored at `init`, resume notes with `git status` and a diff
   summary, Pause and unpause, Emergency stop (pauses everything, revokes every grant), the database banner with
   a backing-off probe write, and git error cards with Retry (at most 2). `hq-engine-testhost` is killed with
   SIGKILL in each stored state and relaunched.
8. The demo goal: the bundled `demo` scenario in `$HQ_WORK_ROOT/demo/` (plan, work, an approval that really
   holds, QA fail then pass, Report), with no `claude` and no quota. The README shows how to run it.
9. Goal replay (CEO E1): `ScenarioExporter` writes a goal as `adapter_events` and `owner_decisions`, and the
   test-only `DecisionInjector` plays it back through the orchestrator's own entry points. Every bundled
   scenario and the demo replay with the same state sequence per task. Exports carry no keys, no home folder and
   no worktree paths. A test checks the app never links HQTestSupport. Migration v4 (task state events). The
   detailed stream goes to private per-session log files; SQLite keeps only coarse events.
10. The end-to-end check: a 10-task goal on a copy of a real git repo reaches a Report through a held approval,
    a QA failure and a question, leaves the owner's repo untouched (same HEAD, clean tree, no HQ branches, their
    hook never ran), and replays to the same states.
11. `/review` of the whole milestone: pushes are refused with any git options and can't reach the owner's
    repo from a clone; an answer no longer undoes a pause or Emergency stop; process stops check the group;
    one flaky clock test fixed.

## Decisions taken during M2

Recorded in `docs/plan.md`, Decision Audit Trail rows 73–105. The ones the owner may want to look at:

- **`hq-verdict` blocks** (row 73, owner confirmed): review and QA end with
  `{"verdict": "pass"|"fail", "notes": "…"}`; a missing block is a fail. HQ still runs `done_when` itself.
- **`done_when` commands wait for M3** (row 77): they run only in the sandboxed runner, so M2 Reports list
  them as not checked.
- **A stand-in permission policy** (row 78) until M3's hook allowlists: it asks before installs, `sudo`,
  network fetches and system settings, and refuses pushes and pull requests outright.
- **Prose questions** (row 76) stop a task only while its `done_when` files are missing.
- **Git Retry is manual** (row 92): a git error is a card with Retry, at most twice per task.
- **Replay reproduces states, not files** (row 98): exports leave out file contents on purpose.
- **The push refusal is a text check** (row 102): a script an employee writes could still call git. M3's
  sandbox is the boundary for real runs; the disabled push URL covers `origin` until then.
- **Raw session logs are not cleaned up yet:** the 30-day rule starts at Merge or Discard, which arrive in M6.

## Checks

- `swift test` in `Packages/HQEngine`: 121 tests (model 33, store 8, git 18, adapters 18, orchestrator 44),
  twice in a row. The orchestrator count includes 9 kill-and-relaunch tests on `hq-engine-testhost`.
- `swiftlint lint --strict` and `swift-format lint --strict`: clean.
- `xcodebuild` builds the HQ app (it links only HQModel from the engine).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
