# M3: the real adapter, hooks and approvals

Release notes, written as each step is committed. Nothing is pushed (🛑 gate 2 allows no remote); this file is
the PR description. 🛑 Gate 3 comes before the first real run in one of the owner's existing project folders;
every run in this milestone happens in HQ's scratch areas.

## Steps

1. `HQApprovals`, the one decision owner. A POSIX shell lexer and a Bash classifier with the contract's three
   tables (deny outright, Inbox, auto-allow), cwd tracking and the variables HQ knows; file-tool path checks;
   the fixed deny messages HQ-HOOK-001 to 011, each ending "Do not retry this command."; the `DecisionEngine`
   (run state, role tools, tables, single-use grants used by compare-and-set, persistent grants for one simple
   command, unused grants expiring after 5 calls). `OwnerGate` is now a thin wrapper over it, with a per-run
   `RunScope` registered by the executor and a SessionStart handshake; M2's regex `StandardPolicy` is gone.
   Migration v5. Tests: 122 table cases (42 allowed, 49 asked, 31 refused), the 12 Bash commands real gstack phases ran in the spike, grant races
   and expiry, and the gate refusing runs that never registered or shook hands.
2. The hook listener and a real `hq-hook`. `HQListener` is a BSD `AF_UNIX` socket (0600 in a 0700 folder) that
   checks each peer's uid, process group, token hash and CLI session, then hands SessionStart and PreToolUse to
   the gate; no request can grant, answer or change state. `HQHookKit` is the hook's code, Foundation only:
   a length-prefixed JSON frame each way, a bounded client, and a deny (or a failed handshake) on every error
   path. The app's helper and the package's `hq-hook-dev` run the same code. Tests: the private socket,
   forged tokens and sessions, a peer outside the run's process group, a stale socket versus a live one, a path
   over the limit, every error path, and the spawned binary getting its verdict.
3. The real Claude Code adapter. `ClaudeCodeAdapter` starts `claude -p` with stream-json, `--restricted`,
   `--permission-mode dontAsk`, `--strict-mcp-config`, the role's tools, path rules for the file tools and a
   per-run `--settings` file (hooks to `hq-hook`, the Bash sandbox on, writes and network limited) that never
   goes into the worktree. It spawns the CLI suspended, registers the run's token and process group with the
   listener, then lets it run; it stops a run whose `system/init` doesn't arrive in 10 s. The executor fills
   each run's session id and limits from the gate's scope, stores the token's hash, and ends a run whose hook
   gave no verdict as `Blocked(.hooks)`. Tests: a stand-in `claude` that runs the real `hq-hook-dev` through
   the real listener (handshake, a denied `git push`, arguments, environment, the 0600 settings), the watchdog,
   a CLI that can't start, resume arguments, and the three recorded dead-hook streams.
4. Finding the CLI and the version canary. `HQCanary` finds `claude` (override, login shell, known paths), reads
   its version, and knows which versions have recorded fixtures. The canary's two short runs check the
   handshake, a hook deny, the sandbox, `--restricted` against a worktree file asking for `bypassPermissions`,
   and a dead hook; `CLIReadiness` turns the stored result into "run", "tolerant with a banner", "wait for the
   canary" or "paused, naming the failed check". `hq-canary run|record --confirm` and
   `scripts/record-fixtures --confirm` spend quota only when asked, and recording refuses without a passing
   canary. Every fixture is checked: the `Redactor` changes nothing and no real home folder appears; the
   pre-commit hook refuses key-shaped strings in fixtures. Tests: a stand-in CLI through the real listener
   passes every check, and each of five flaws fails its own check.
5. Owner answers (engine). An approval can be allowed once, allowed always for the task's employee (a
   persistent grant for its pattern), allowed with network access to domains from the card's list for this
   run only, or denied. Held network and install calls store the domains they need (migration v6). Emergency
   stop revokes every grant. Tests: the persistent grant and its revocation, the network grant reaching only
   the resumed run, refused answers changing nothing, and the domain suggester. Then `HQRuntime`, the app's
   composition root: the readiness sheet's six lines (Claude Code, sign-in, gstack, listener, self-test, disk)
   and the banners (listener down, CLI missing, canary not run, canary failed, tolerant mode), the pausing ones
   first; the first pausing banner pauses new starts in the orchestrator (`.startsPaused`) while running tasks
   carry on. Tests: every readiness line and banner, the sign-in check never showing the account, and a goal
   that starts nothing while starts are paused and finishes once they resume.
6. The running office. `Office` (HQRuntime) opens the store, shares one owner gate between the hook listener
   and two orchestrators (real goals on `claude`, the demo on recorded employees), runs the recovery table,
   starts the listener and keeps the readiness lines and banners current, pausing new real starts while a
   banner says so. It is the one entry point for approvals, Emergency stop (which reaches the demo too) and
   Pause everyone (which keeps grants). Tests: no CLI means real goals wait while the demo runs and its approval
   is answered; a recorded stand-in `claude` clears the banners and an unknown version waits for the canary; a
   listener restart keeps 3 live sessions' tokens working; a listener that can't bind shows HQ-LISTENER-001 and
   clears on restart.
7. The app, wired to the office. The first-launch readiness sheet (six lines, Run demo goal first, Run self-test
   after a confirmation naming its quota use), banners under the toolbar with their code, a last-checked time
   and one fix (Restart listener, Run self-test, Find Claude Code), a plain Inbox with Allow once, Always for
   this employee, Allow <domains> for this run and Deny, the Inbox count in the sidebar, and the menu bar's
   status line, Pause everyone and Emergency stop (⇧⌘.). Approval notifications with Allow once (unlock
   needed) and Deny go through the same entry point, and one that launches HQ is queued until the office is
   open. Panel colours come from an asset catalog with DESIGN.md's light and dark values. Tests: a UI test where
   the first launch shows the sheet, the demo runs with no CLI, the HQ-CANARY-001 banner shows, and the demo's
   held approval is answered from the Inbox.
8. Shared limits and checked `done_when`. A usage limit hit by one run puts every other task on the same brain
   to sleep until the same reset. A plan's `done_when` commands now run: through the Bash classifier first,
   then in a Seatbelt sandbox with no network, writes only in the worktree and its check folder, no reads of
   the owner's secrets folders or HQ's data, and a 10 minute limit; a refused or approval-needing command is
   listed as not checked with its reason. Tests: a check's status and output, a write outside, a secret read,
   HQ's data and the network all blocked, `git push` never run, and a check that runs too long stopped.
9. Crash details and diagnostics. A task's last session gives its card the session id, the log path, the last
   20 log lines and the CLI's stderr tail, redacted, with the home folder as `~`. Help → Copy diagnostics puts
   a redacted bundle (versions, readiness lines, banners, recent log lines) on the clipboard. Tests: a secret
   written into a log never reaches the bundle, nor does the home folder's path; an answer from a notification
   that arrives before the office is open is queued; a running office listens on no TCP port.
10. Live on the real CLI. The canary on claude 2.1.353 now passes all five checks, and the gated live test
    (`HQ_LIVE_CLAUDE=1`) takes one tiny goal through the real office to a Report in under a minute. The first
    live runs found three bugs the stand-ins hid, all fixed with regression tests: the real CLI starts hooks in
    their own process group (the listener now accepts the run's descendants); git stops when the sandbox hides
    `~/.gitconfig` (runs now get `GIT_CONFIG_GLOBAL=/dev/null`); and the interim plan prompt didn't give the
    schema's values (it now does, until M4's brief).

Review (`/review`, inline): one critical bug fixed (a task paused or Emergency-stopped while asleep on a usage
limit started a run at the reset; pre-existing in the limit path and widened by the shared limit), one memory
bound added (a check's output is read from the end of its log). Two informational notes are listed below.

## Decisions

Rows 107 to 150 in `docs/plan.md`.

## Known limitations

- Two `Office.refresh` calls can overlap (a wake and the 10-minute timer), and the older probe can land last; the
  next refresh corrects it.
- When moving a goal throws, `Office.lastError` keeps the reason, but the app doesn't show it yet (M4's list will).

- Symlinks are not resolved by the path checks; the Bash sandbox and `--restricted` contain them.
- Until M4 loads role cards, a run's tools are the purpose defaults.
- Without role cards (M4) a run uses the CLI's default model, so even a tiny task runs on the largest model.
- The CLI adds its own `Co-Authored-By` trailer to agents' commits; M4's role cards decide whether to keep it.
- An approval ends the agent's turn at once; there is no 30 s in-call wait for a quick answer (decision 115).
