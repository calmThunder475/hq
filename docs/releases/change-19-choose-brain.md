# Owner change 19: choosing the brain

Release notes. Nothing is pushed (🛑 gate 2 allows no remote); this file is the PR description.

- **Settings → Models → Brains** lists Claude Code, Codex and Gemini, each with where it stands and one button for the next step:
  Turn on, Install, Sign in, Run self-test, Sign out. Everything is off until you press Turn on, and that is your yes for that tool.
- **Install** shows the exact command and where it comes from (npm or Homebrew) before anything runs. It never uses sudo.
- **Sign in** starts the tool's own sign-in, which opens your browser. HQ doesn't see or keep the password or the token.
- **Self-test:** in a run of its own, the tool must fail to read the home folder, write outside its folder and reach the internet. It runs
  again for each new version; you hear about it only if it fails.
- **Staff window:** a Brain picker per role, with only the Ready ones. **New goal:** "Brain for this goal".
- The CEO, the reviewers and roles that read the web stay on Claude Code, and the picker says so.
- When a brain's plan is used up, its tasks wait with a card. The CEO can move them to Claude Code. HQ never pays to go on.
- Usage shows each brain's runs separately.

## Good to know

- **Gemini CLI stopped working for personal Google accounts in June 2026,** Google AI Pro and Ultra included. It needs a work or school
  account with Gemini Code Assist Standard or Enterprise. The Turn on sheet says so.
- Gemini has no sign-out command. Sign out turns it off in HQ and tells you the line to type in Gemini itself.
- An API key found in Codex or Gemini is refused, because it is billed per use.

An older HQ won't open the data after this version has. Run `scripts/install` to get it.

## Tests

- 589 engine tests and 80 app tests pass; lint is clean. The 3D scene did not change, so its 51 tests were not run again.
- Fixed on the way: a check that ends at once could be reported as failed on a busy Mac. The About window's icon test no longer depends on the
  screen that is attached.
- No real Codex or Gemini was installed, signed in or run: every test uses stand-in tools. The first real self-test is the one that runs
  after you sign in.
- The 19 click-through tests were not run: they need the owner away from the Mac.
