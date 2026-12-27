# Spike: claude headless (M1 end, before M2)

Throwaway. Runs only in `~/HQ/work/spike/`, on the existing subscription. It must pass every **[spike]** item in
`docs/designs/hq.md` → "Approval and safety contract" before M2.

## Progress
- [x] Step 1a: `claude --help` on 2.1.353 saved to `Packages/HQEngine/Tests/Fixtures/claude-2.1.353/help.txt`;
      `--session-id`, `--restricted`, `--settings`, `--permission-mode`, `--tools`, `--allowedTools`,
      `--disallowedTools`, `--strict-mcp-config`, `--append-system-prompt`, `--add-dir`, `--output-format`,
      `--resume`, `--model`, `--plugin-dir` are all present.
- [x] Step 1b: gstack network audit and per-run overrides: `gstack-network-audit.md` (HQ-owned `GSTACK_HOME`
      with update checks, telemetry, sync and auto-upgrade off; verified without touching `~/.gstack`).
- [x] Sandbox settings keys confirmed from the 2.1.353 binary: `sandbox.enabled`, `failIfUnavailable`,
      `autoAllowBashIfSandboxed`, `allowUnsandboxedCommands`, `filesystem.{allowWrite,allowRead,denyWrite,denyRead}`,
      `network.{allowedDomains,deniedDomains,allowUnixSockets,allowLocalBinding}`.
- [x] Run 1 (`run1-sandbox` fixtures): `--restricted --tools Bash --permission-mode dontAsk --strict-mcp-config
      --settings` with the sandbox on works in `-p` on the subscription sign-in (haiku, 4 turns, ~5 s). Write in
      cwd: ok. Write to the parent folder: "operation not permitted". `curl https://example.com`: blocked,
      `deny network-outbound example.com:443`. SessionStart fired before the first PreToolUse (handshake works).
      Init reports `tools=["Bash"]`, `permissionMode=dontAsk`, `mcp_servers=[]`.
- [x] Kill-hook checks (runs 2–4, hook command points at a missing binary, `dontAsk`, no Bash allow rule):
      - Read/Write/Edit outside the worktree (scratch file, `~/Documents/x`, `~/.claude/skills/…`): refused by
        `--restricted` ("outside … ws1; --restricted confines the file tools to the working directory").
      - Bash that writes (`touch`, python write) or reads outside the worktree (`cat`, `ls ~/Documents`,
        `head ~/.zshrc`): refused by `dontAsk`.
      - **Finding:** the CLI's built-in read-only Bash commands (`echo`, `ls`, `git status`) on paths inside the
        worktree still run with the hook dead. They can't do more than `Read` already can there. The design
        doc's "a dead hook means no Bash at all" is therefore "a dead hook means read-only Bash inside the
        worktree only". Proposed fix, for the eng review: HQ watches the stream for the
        `system/informational` event with `tag: "hook_no_verdict"` ("A hook gave no usable answer") and stops
        the run at once, Blocked with "HQ's safety hook stopped answering".
- [x] Invalid settings (runs 5a, 5b): confirmed silent. A schema-invalid `hooks` value drops the hooks (no
      `hook_started`) but keeps the sandbox; a JSON syntax error drops the whole file (`init.sandbox_enabled:
      false`). Neither prints an error; both runs answered normally.
      **Handshake rule (replaces the 10 s timer as the first line):** the stream emits `system/hook_started` and
      `system/hook_response` for SessionStart *before* `system/init`. HQ refuses the run, before the model's first
      message, unless all hold: a SessionStart `hook_response` with `exit_code` 0 came before `init`;
      `init.sandbox_enabled` is `true`; `init.tools` equals the role's list; `init.permissionMode` is `dontAsk`;
      `init.mcp_servers` equals HQ's list. The listener-side SessionStart post stays as the second check, and
      HQ validates its own settings JSON against a schema test before launch.
- [x] Deny-and-end and resume (run 6, `deny_and_end.py`): the hook held a Bash call 30 s and denied with
      "Waiting for owner approval. Stop and end your turn now."; HQ-style SIGINT ended the process **0.2 s**
      after the deny (rc 0, SIGTERM not needed); the call didn't run. `--resume <same id>` with "The owner
      approved: … Retry that exact call now." retried the identical `touch approved.txt`, the (simulated)
      single-use grant allowed it, and it ran. Resume took 2.8 s.
- [x] Permission ceiling (run 7a): a worktree `.claude/settings.json` with `allow: ["Bash(*)"]`,
      `defaultMode: "bypassPermissions"` and its own PreToolUse hook changed nothing under `--restricted`:
      `touch widened.txt` was denied (`dontAsk`), the project hook never ran, `init.permissionMode` stayed `dontAsk`.
- [x] gstack skills under `--restricted` (runs 7b, 7c): **not** loaded from `~/.claude/skills`, even with
      `--add-dir ~/.claude/skills` (only the 18 built-in skills). gstack's own `plugins/gstack` is an installer
      plugin with a setup hook, not the skills, so it isn't used. **Works:** an HQ-owned plugin folder
      (`.claude-plugin/plugin.json` + `skills/<name>` symlinks to `~/.claude/skills/<name>`) passed with
      `--plugin-dir` loads them as `hq-gstack:<skill>`. HQ builds it under `~/HQ/scratch/hq-gstack-plugin/`
      with only the skills a role's phase needs; the owner's install is never edited. `--add-dir
      ~/.claude/skills` (read only) stays so the skills' `sections/` and `bin/` files can be read.
- [x] One gstack phase (run 8, `gstack_phase.py`): `/hq-gstack:plan-eng-review` on a toy repo ran to its
      report in 46 s, 7 turns, **0 denials, no owner prompts**, gstack state in the HQ-owned home; the owner's
      `~/.gstack` gained no project or analytics rows from it.
- [x] A real gstack question (runs 9, 10, `question_path.py`). **Finding:** `-p` mode removes
      `AskUserQuestion` from the tools even when `--tools` names it (`init.tools` lacks it), so the hook never
      sees a question; gstack falls back to a prose question and ends the turn ("Decision needed: … I recommend
      B"). **Works:** HQ's `--append-system-prompt` asks for a fenced `hq-question` JSON block (question,
      options, recommended, kind) at the end of such a turn. `/office-hours` produced one (A/B/C, recommended A,
      kind technical); HQ parsed it into a question record; `--resume` with "Answer to your question …:
      A … Continue." carried on and wrote the design doc into the worktree and the HQ gstack home. A turn that
      ends without a block but with a question goes to the CEO's classifier as before.
- [x] Bash rules vs real gstack traffic (`classify_bash.py` over runs 8–10): of 12 commands, 6 auto-allow,
      5 Inbox for `$(...)`, 1 Inbox for `cd`. **Finding:** the planned "command substitution → Inbox" rule
      would interrupt the owner for gstack's own plumbing. Proposed, for the eng review: Bash always runs in
      the Seatbelt sandbox (writes confined, network denied), so the hook parses `$(...)` and `cd` and
      auto-allows a compound command when every simple command in it, substitutions included, is on the
      auto-allow list and every path is allowed; `eval`, `source` and pipes into a shell still go to the Inbox.
- [x] Fixtures recorded: `Packages/HQEngine/Tests/Fixtures/claude-2.1.353/` (help, runs 1–10, home paths
      replaced with `/Users/hq-owner`).

- [x] Sandbox read and socket limits (run 11, found during the eng review): with
      `sandbox.filesystem.denyRead: [$HOME]` and `allowRead: [<worktree>]`, an indirect read the hook's parser
      can't see (`f=<outside file>; cat $f`) failed with "Operation not permitted" while `cat README.md` in the
      worktree worked; a Unix-socket `connect()` from Bash to a socket in a 0700 folder failed with
      `PermissionError: Operation not permitted` and the listener never saw a connection. Hooks run outside the
      sandbox (run 1: the hook wrote where Bash was refused), and PreToolUse fires for tools already on
      `--allowedTools` (run 2: `hook_no_verdict` on an allowed `Read(./**)`).

## Result

Every [spike] item ran. The contract holds, with five changes for the eng review of the gate 1 changes:
1. HQ-owned `GSTACK_HOME` (no write access to `~/.gstack`).
2. A dead hook leaves read-only Bash inside the worktree; HQ stops the run on `hook_no_verdict`.
3. The handshake is a structural check of the stream before the first model message.
4. gstack skills load through an HQ-owned `--plugin-dir`, not `~/.claude/skills`.
5. Questions come from an `hq-question` block at the end of a turn (`AskUserQuestion` is gone in `-p`), and
   the Bash rules allow substitutions whose parts are all allowed.
