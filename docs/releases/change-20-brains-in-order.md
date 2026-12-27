# Owner change 20: your brains, in your order

Release notes. Nothing is pushed (🛑 gate 2 allows no remote); this file is the PR description.

- **First launch asks "Your brains":** which one you use mainly (Claude Code, Codex or Gemini, with what was found on this Mac), then who takes
  over and in which order. You see it once at your next launch too. Settings → Models → Brains has the same list: drag, or use the "…" menu.
- **When the main brain's plan is used up,** its tasks move to the next Ready one, as a decision of the CEO you can see. New tasks go back to
  the main brain after the reset. HQ uses one account per service and never pays to go on.
- **Codex or Gemini as the main brain:** the CEO and the reviewers then only read. They plan, review and comment, and have no tool that writes
  or runs a command. The first-launch step says this, and what is safer with Claude Code.
- **A local model (optional, free):** through Ollama, which you install yourself. HQ checks that only this Mac can reach it, refuses models that
  run on a server, and runs the same self-test. It is slower and less capable.
- **Turn off** no longer signs a brain out; Sign out is its own button.

## Sharing HQ with friends

- `scripts/share-check` looks through the tracked files and the whole history for the owner's details, keys, data, screenshots and anything
  whose licence doesn't allow sharing. It reads the details from the Mac it runs on and never prints them.
- `scripts/share-copy` makes a copy in a new folder with one commit and no remote. This repository isn't changed, and nothing is pushed.
- The first guardrail is now "Each person's own use, on their own Mac, with their own accounts". The others are as they were.
- The README is written for a friend: what HQ is and isn't, what it needs, and three commands. `scripts/doctor` accepts any one of the three
  brains, and `scripts/bootstrap` no longer downloads Blender unless asked (`--art`).

## Good to know

- Without Claude Code nobody looks things up on the web and nobody trains at night.
- Reviewers on Codex get the changes and documents in their prompt, because Codex can only read files by running commands.

Run `scripts/install` to get it.

## Tests

- 612 engine tests and 83 app tests ran and none failed; 6 of the app tests skip themselves while the screen is locked. Lint is clean.
- Fixed on the way: on a busy Mac, a check that ran too long was not stopped in time.
- No real Codex, Gemini or local model was run: every test uses stand-ins.
- The 19 click-through tests were not run: they need the owner away from the Mac.
