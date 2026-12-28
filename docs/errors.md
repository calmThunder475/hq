# Error catalog

Every error HQ or its scripts print has a code, `HQ-<AREA>-<NNN>`, followed by a `Fix:` line. This page explains
each one.

## hq-usage-001
A script got an option it doesn't know. **Fix:** run it with `--help`.

## hq-doctor-001
`scripts/doctor` found something missing. Each `MISS` line names it and the command that installs it.

## hq-boot-001
`scripts/bootstrap` step 1: a prerequisite is missing (macOS 26+, Xcode 26+ selected with `xcode-select`, or
Homebrew). Run `scripts/doctor --prereqs` to see which.

## hq-boot-002
Step 2: `brew install` of a build tool failed. Run the printed `brew install` yourself to see Homebrew's error.

## hq-boot-003
Step 3: `xcodegen generate` failed, usually a syntax error in `project.yml`.

## hq-boot-004
Step 4: the pre-commit hook couldn't be copied into `.git/hooks`. Check the repo isn't read-only.

## hq-boot-005
Step 5: package resolution failed. Check the network, then re-run.

## hq-reset-001
`scripts/reset` has no terminal to ask in. Re-run with `--yes` if you mean it.

## hq-reset-002
Moving the folders to the Trash failed. Close anything that has files open in them and re-run.

## hq-launch-001
Another HQ has this office open, for example the one in `/Applications` and one started from Xcode. This one does nothing.
Quit one of them, then open HQ again.

## hq-store-005
A newer HQ has saved this data, and this older one doesn't know its format. Nothing was changed. Run `scripts/install` from
the newer version.

## hq-install-001
`scripts/install` makes `HQ.xcodeproj` anew each time, and xcodegen for that is missing. Run `scripts/bootstrap`.

## hq-install-002
The HQ in `/Applications` is running. Press **Pause everyone**, quit HQ, and re-run. An update never replaces HQ while it
works.

## hq-install-003
The Release build failed. Run the same `xcodebuild` command without `>/dev/null` to see why.

## hq-install-004
The previous build couldn't be moved to `~/HQ/releases/`. Check that folder is writable. Nothing was changed.

## hq-install-005
Putting the new build into `/Applications` failed. The previous build is back in its place.

## hq-install-006
The new build is damaged: its signature doesn't match its files. Nothing was changed. Re-run `scripts/install`.

## hq-install-007
`--back` found no earlier build in `~/HQ/releases/`. Nothing was changed.

## hq-install-008
`xcodegen generate` failed, usually a syntax error in `project.yml`; its message is above. Nothing was changed.

## hq-lint-001
The pre-commit hook found SwiftLint or swift-format problems in staged files. `xcrun swift-format format -i <file>`
fixes formatting; fix the rest by hand.

## hq-lint-002
The pre-commit hook found a key-shaped string (an API key, token or private key) in a staged file under
`Packages/HQEngine/Tests/Fixtures/`. Re-record the fixture with `scripts/record-fixtures --confirm`, which redacts
every line, or remove the value by hand.

## hq-lint-003
`scripts/native-check` found an outline, border or shadow drawn by hand in `App/HQ`. Use what macOS has (`GroupBox`, a grouped
`Form`, `glassEffect`, a system sheet). If nothing fits, write `// native-check:` and the reason on that line or the one above.

## hq-hook-001
`hq-hook` couldn't reach HQ's listener, so it denied the tool call. Every error in the hook denies. Open HQ; from
M3 the listener runs whenever HQ does.

## hq-canary-001
`hq-canary` couldn't find `claude` or read its version. Install Claude Code, or set `HQ_CLAUDE` to its path.

## hq-canary-002
`scripts/record-fixtures` refuses to record a CLI version whose canary hasn't passed. Run
`hq-canary run --confirm` first; if a check fails, stay on the previous version or wait for the next CLI update.

## hq-canary-003
One of the canary's runs left no stream to record (the CLI didn't start or printed nothing). Run the canary again
and read its log folder under `~/HQ/scratch/canary-<time>/logs/`.

## hq-canary-004
The installed `claude` failed HQ's self-test; the banner names the checks that failed. New work is paused and
running work carries on. Stay on the previous version (`npm install -g @anthropic-ai/claude-code@<previous>`) or
wait for the next update; HQ runs the self-test again when the version changes.

## hq-canary-005
Not an error, and no longer shown as a banner: this `claude` version has no recorded fixtures but passed the self-test, so HQ reads its output
tolerantly (unknown events show as a grey "?"). `scripts/record-fixtures --confirm` records it.

## hq-canary-006
This `claude` version is new to HQ and the self-test hasn't passed yet. New work waits. HQ runs the test
by itself (two short haiku runs) and tells you only if it fails. With Settings → Self-test → **Ask me before testing a
new version** on, press **Run self-test**, or run `hq-canary run --confirm`.

## hq-listener-001
The safety hook listener isn't running, so no agent call can be decided. New work is paused; a run that needs the
listener ends as Blocked (hooks) and resumes later. Press **Restart listener**; if it keeps failing, check that
`~/Library/Application Support/HQ/run/` is a folder owned by you.

## hq-route-001
The model you chose is below the floor for that work (security reviews, final reviews and decision cards stay on
Large unless you change it). Pick a larger model, or change the floor first in Settings → Models.

## hq-route-002
Claude Code's list doesn't have that model. Open Settings → Models, press **Read the list again**, and pick from it.

## hq-brain-001
Your main brain isn't Ready, so new work waits. Press **Open Brains** (or open Settings → Models → Brains) and use the button in its row:
install, sign in or run the self-test. You can also drag another Ready brain to the top.

## hq-git-020
The folder isn't one of your projects (any more), so HQ doesn't open it. Add it in **Projects**.

## hq-git-021
The project is Read only, so nothing can be merged into it. Change its access in **Projects**, or in the Merge sheet.

## hq-git-022
You made commits since the goal started. Press **Bring in and test** in the Merge sheet: HQ adds them to its own copy first.

## hq-git-023
Your project has a branch with the goal's name that HQ didn't make, and HQ never replaces it. Rename yours, then merge again.

## hq-project-001
HQ's own folders can't be a project. Pick a folder of yours.

## hq-project-002
The folder holds much more than one project, such as your home folder. Pick the project's own folder.

## hq-project-003
The folder is already in **Projects**.

## hq-project-004
It isn't a folder, or HQ can't open it.

## hq-project-005
The folder was moved or deleted while HQ was closed and couldn't be found again. Remove the project and add it again.

## hq-project-006
The project was removed meanwhile. Add its folder again.

## hq-project-007
HQ never opens folders that hold keys and passwords, such as `.ssh`.

## hq-share-001
`scripts/share-check` found something that shouldn't be shared; each line names the file or commit and what kind of thing it is, never the
detail itself. Remove it from the files. If it is only in the history, share a copy made by `scripts/share-copy` instead.

## hq-share-002
The folder isn't a git repository, so there is nothing to check. Name one, or run it without a folder inside HQ's.

## hq-share-003
`scripts/share-copy` never writes into a folder that exists. Name a new one.

## hq-share-004
The copy or its commit failed; the message above it says why. This repository is as it was.

## hq-share-005
`scripts/share-update` adds one commit to a shared copy that is clean, on main and not behind its remote. The message says what is in the way.
