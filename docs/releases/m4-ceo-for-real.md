# M4: the CEO for real

Release notes, written as each step is committed. Nothing is pushed (🛑 gate 2 allows no remote); this file is
the PR description. 🛑 Gate 3 comes before the first real run in one of the owner's existing project folders;
every run in this milestone happens in HQ's scratch areas.

## Steps

1. Role cards and the handbook. Cards for the 13 roles the phase table uses (CEO, Product manager, Tech lead,
   UI/UX designer, Brand designer, Frontend and Backend developer, QA engineer, Security engineer, Market
   researcher, Technical writer, Content writer, Intern), each with its department, permission letters, lead,
   model (leads and reviewers on the strongest, the Intern on the fastest), skills, phases and the five
   sections; `Company/handbook.md` with the office rules. `StaffLibrary` loads a roles folder, leaves out (and
   names) any card that doesn't validate, and builds a run's system prompt: the handbook, then the card.
   Tests: every repo card validates and has its sections, models and tools within its letters, and a broken or
   misnamed card is left out by name.
2. Cards drive runs. A run whose role has a card gets the card's model, the handbook and card as its appended
   system prompt, and the card's tools capped by what the run is for (a Tech lead's review runs the toolchain
   but never edits). A role with D but not W writes only the goal's `docs/` folder, which every run now gets.
   The app bundles the cards and handbook and copies them to the data folder once, keeping the owner's edits.
   Tests: card model, prompt and tools reach the CLI and agree with the gate; the purpose caps; a docs-only role
   can't write the worktree; the copy keeps an edited card.
3. gstack skills per phase. HQ reads the installed gstack (version and every skill's `name:`), builds its own
   plugin folder under `~/HQ/scratch/gstack-plugin/<version>/` with links to the phase skills only, and seeds a
   gstack home per project (no update checks, telemetry, sync or upgrades; onboarding marked done). A work,
   review or QA run whose phase has an installed skill on its card gets the `Skill` tool, the plugin folder, the
   install read only and its project's `GSTACK_HOME`; the gate allows only that run's skills. Ship loads no
   skill (HQ ships). A missing skill is replaced by the card's fallback checklist, and the Report lists those
   steps. Tests: the scan, the map against this Mac's gstack, the plugin folder and home, a review run's limits
   and gate, planning without skills, the fallback in the Report and an old Report still loading.
4. Gate 3, enforced. While `HQ_EVAL` or `HQ_LIVE_CLAUDE` is set, the office's `HQGit` refuses any workspace
   outside `~/HQ/` (and HQ's data root). Tests: the variables switch eval mode on, and an eval office refuses a
   folder in the owner's home.
5. The CEO's prompts. The planning brief lists the staff from their cards and spells out the phase path by
   size, checkable `done_when` items and the owner's choices. A technical question from an employee goes to the
   CEO, who answers it, asks a colleague (a quick question, read only) or sends it to the owner; the asker
   resumes with the answer. Product and access questions always reach the owner. A build task out of review
   rounds gets one re-plan from the CEO (new instructions, or a question for the owner). Tests: an answered
   question, a quick question to the Tech lead, a product question and a passed-on question reaching the owner,
   a re-plan that leads to a Report, the second exhaustion blocking, and the CEO asking the owner.
6. Memory. Any run can end with an `hq-lessons` block; HQ appends the lessons (redacted, one line each, no
   repeats, newest 60 kept) to the role's notes and the workspace's notes in its data folder, and every later
   run of that role or in that workspace sees the newest 25 in its prompt. Tests: redaction, repeats and the cap;
   paths stay in the data folder; a lesson from a build reaches the notes and the next role's prompt (and only
   the workspace's lessons, not the other role's).
7. Decision meetings (engine, on the fake adapter). A `decision` question becomes a meeting: the CEO's brief,
   each attendee's position written from the brief alone, up to 3 discussion rounds (ending early when nobody
   changes their mind), and the CEO's decision card in the Inbox. Only that task waits, with no timeout. The
   owner's call resumes the asker and is kept as a precedent every later run sees; the transcript is saved in
   HQ's data folder and linked from the Report. The owner can add a note that the next round answers. A token
   budget stops the meeting and sends what was said so far. Meeting sessions have no file-writing tools.
   Tests: attendees, independent positions, the early end, three rounds at most, the card, 30 days without a
   resolution, the answer, the precedent, the Report link, the owner's note, the budget, and no writes.
8. The eval set. `Evals/goals/` holds 20 goals (code, research, writing and mixed; 5 in the smoke set).
   `scripts/eval --smoke|--full` prints the expected runs and quota note and runs nothing without
   `--confirm-quota`; with it, the goals run in a fresh eval-mode HQ root and the scores go to
   `Evals/results/<date>-<id>/`. The Report now lists the documents a goal wrote in its docs folder. Tests: the
   goal set's shape, and the scorer on fake-adapter goals (a pass and a missing file).
9. Live check with the cards. The live test now runs as the app does (cards, handbook, installed gstack). Its
   first run found a planning gap: the CEO gave a file-writing build task to the Intern, who may only write
   documents. The brief now says who may change repo files, and the validator sends such a plan back to the
   CEO. A `docs/` file item passes when it's in the goal's docs folder. Second run: a Report in 85 s on claude
   2.1.353, with the cards' models and gstack's `careful`, `review`, `qa` and `build-check` skills called through
   the `Skill` tool. Tests: the validator rule and the docs-folder check.
10. The trial list (taste d3). A deliberately plain list in the existing window: New goal (⌘N) starts a goal in
    HQ's scratch; Task board lists goals and where they stand; the Inbox answers held calls, questions and
    decision cards (one button per option, or your own answer) and approves plans; Reports shows the Report
    with Discard and Merge into main. Merge and Discard retire the goal (history kept in `~/HQ/history`, worktrees
    to the Trash); merging into your own folders waits for gate 3. Tests: Merge and Discard on the engine, the
    office's goal and question lists, goal names, and a UI test of New goal and the empty lists.

Review (inline, M4): a goal started while the office isn't ready (no CLI, a failed self-test) waited at
"Planning" with no reason; its row now says why it waits. Test: an office with no CLI shows the reason.

## The first trial run (20 December) and its fixes

The owner's first goal turned up seven findings (`docs/trial-run-notes.md`); each has a fix and a test.

- 1 and 4: no task had ever committed, so dependent tasks started without their dependencies' files. HQ now
  commits each task's work itself, with the employee as author; a build task with no commit is sent back.
- 2: options that would change HQ's settings, permissions or a sandbox are taken off Inbox cards.
- 3: two Inbox cards that arrive together no longer overlap (finding 3).
- 5: coverage files no longer land in worktrees.
- 6 and 7: a goal that isn't moving says why and opens to its tasks; the status lines and Usage page are right.

Live check (23 December, claude 2.1.357, after its self-test passed): a goal with two dependent build tasks reached
a Report in 177 s, 44 tool calls. Only the CEO's plan was scripted. The first task made up a code word that no
prompt contains; the second read it from its own worktree and repeated it. Both task branches have a real commit by
their employee, the first's is in the second's history, and the goal branch has both files. It ran in a fresh
`/private/tmp/hq-live-*` root. The same goal and checks run offline on scripted employees in the normal tests.
The tiny one-file live goal passes on this version too (89 s).

Tests on 23 December: the 250 engine tests and the 6 app unit tests pass. The UI tests weren't run, because they
would have closed the owner's open HQ; nothing in `App/` changed since the last trial fix.

## Before the trial is re-run (23 December)

1. Approval cards. A held Write, Edit or Glob shows the exact path (and where a link really goes); Write and Edit
   also show a short, redacted preview of the change.
2. False "outside the workspace" holds. Paths are now compared in one spelling with links followed, wherever the
   root is, so a new file in an employee's own worktree is never held. A link that leads out of it still is. Tests:
   five kinds of root, and a link out.
3. The model router (owner change 7, `docs/plan.md` "Owner changes" part 7). Every run gets a model size and an
   effort by its kind of work, from the CLI's own model list. It steps up in the same session when a task fails QA
   twice, gets stuck or says it's beyond it; steps down after 5 first-time passes; keeps your floors; and follows
   your pins. Settings → Models, the model and reason on every task card, usage by size with an estimated saving in
   the Usage panel and Reports, and an Inbox notice near a usage limit.
4. The eval comparison (router against all-Large) is prepared: `scripts/eval --smoke|--full --compare`. **It has
   not been run**, and neither has the smoke eval.

Tests then: 291 engine tests and 9 app unit tests passed. The real CLI's model list was read once (2.1.357,
0.5 s, no quota): Small is haiku, Medium sonnet, Large opus. Not run: a live goal with the router on (it uses
quota), and the UI tests (they would close the owner's open HQ). So the trial is the first time real employees run
on routed models.

## The trial re-run's first findings, 8 to 13 (23 December)

- 13 and 8, the empty sidebar: the rows existed but were laid out above the window. A wrapping banner sentence made
  the whole split view 1,185 points tall in an 802-point window. The page can no longer ask for more height than the
  window has. The View menu now lists every section (⌘1 to ⌘5) and its Hide/Show Sidebar item matches the screen.
- 9: **Run self-test** is in the banner on every page, on the Office page, on a queued goal's row and in the readiness
  sheet, and always asks before using quota.
- 10: while work waits, New goal says so and the button reads "Queue this goal". HQ then starts it by itself; before,
  nothing would have. Only goals that never ran start this way.
- 11: "Claude Code 2.1.357" everywhere, the warning is a banner rather than the empty state's title, and the empty
  state is centred in its area.
- 12: "Running self-test…" with a spinner replaces the button, then a pass or fail line stays until you close it. The
  confirmation now also shows over the readiness sheet.

Tests: 293 engine tests, 12 app unit tests and 11 UI tests pass. The UI tests check where every sidebar row is at
first launch, behind and after the readiness sheet, while the demo goal runs, in a short window, and after hiding and
showing the sidebar. The app was also launched on the owner's real data: all five sections are on screen.

## The trial re-run's findings 14 to 17 (23 December)

What had gone wrong is in `docs/trial-run-notes.md`.

- 14: when HQ opens, every goal that was being planned or worked on moves on by itself; interrupted tasks resume their
  own session. The same happens when a pause (a new CLI version, say) ends.
- 15: the CEO's brief now names every phase the plan checker wants, and a good plan is kept if planning it again
  fails. A goal in Planning shows which CEO run is on, when it started, how long ago, and what it was last heard
  doing. A plan that doesn't work out, or a planning run silent for 5 minutes, becomes an Inbox card with Try again or
  room for a note to the CEO.
- 16: a task that waits for your answer or decision always has its card in the database, so a relaunch shows it. An answer
  given while a run is still ending is no longer lost. At launch HQ also repairs older goals: it passes on answers
  that got lost and files cards that never were. Cards say which goal and task they're about.
- 17: Discard… on each goal's row, after a confirmation, whatever state the goal is in.

Tests: 303 engine tests, 12 app unit tests and 13 UI tests pass. New ones force-quit the office during planning, work,
review and QA on the fake adapter and only open it again; each goal finishes. A UI test force-quits the app with a card
waiting and answers it after the relaunch. Live (`scripts/live-restart`, one small goal): HQ was killed during the
build and again during the review; both sessions resumed and the goal reached its Report. The new script's own finish
check was wrong on that run and has been corrected since; the finish was confirmed separately.

On the owner's own goals: one goal's next plan was accepted and its research began; in the other, t4
went on with the lost answer, and t5's missing card appeared in the Inbox.

## The trial re-run's findings 18 to 24 (23 December)

What had gone wrong is in `docs/trial-run-notes.md`. Each has a test and its own commit.

- 18: documents-only roles can save again; Claude Code had read HQ's folder rules differently, so nothing they wrote was
  kept. A task isn't done until its document exists. Every task gets the documents and closing notes of the tasks before
  it, and a plan that gives a task to a role that can't do it goes back to the CEO before anyone starts.
- 19: a task that misses an input or a permission goes to the CEO, who can change the plan while the goal runs. Only
  work that's hard moves to a bigger model.
- 20: question cards offer the employee's own suggestion and "Ask the CEO to re-plan this task".
- 21: a new Claude Code version is tested by itself (two short haiku runs). You hear only if it fails, in the Inbox and a
  notification. Settings → Self-test → "Ask me before testing a new version" brings the question back.
- 22: the Inbox, the Office page and the menu bar say "Work is paused: …" and why.
- 23: a stuck task climbs one size at most, planning stops after three runs until you answer, and the Report lists what
  ran on Large and why.
- 24: a message about something done goes after 6 seconds or when you close it; failures stay.

Live check: two short haiku runs in a scratch folder, one with the old folder rules (both saves refused) and one with
the new ones (the document saved, the worktree still locked). No eval and no live goal was run, so the first real
re-plan will be in the trial.

Tests: 326 engine tests and 13 app unit tests pass, and lint is clean. **The 14 UI tests, some of them changed or new
here, have not been run:** they build, but macOS didn't turn on UI automation, which may need your approval at the Mac.

## Status

Built and tested. Waiting on you to go on with the trial: quit HQ, build and open it again, then 5 real scratch goals
through the plain list, with a bar of 4 of 5 Reports you would merge and no guardrail bypassed.

Yours to start or skip, because they use quota: the smoke eval (about 38 agent runs), the smoke comparison (about
76) and the full comparison (about 384 runs, roughly 29 million tokens, mostly cache reads). The plan offers the
smoke eval after a prompt change; this one adds the `hq-beyond` rule to the work prompt.

## Added on 24 December (trial finding 25)

Goals that an older HQ left half done are put right when HQ opens; a goal asks once before it uses the web; Settings →
General shows which build this is. Details at the end of `docs/trial-run-notes.md`.

## Decisions

Rows 151 to 205 222 to 231 and 290 to 294 in `docs/plan.md`.

## Known limitations

- The live meeting view, the Meetings sidebar and attendee History come with the office UI (M5/M6); the
  transcript files and events they need are in place. "Send it back for another round" is answered as a normal
  answer for now.

- A CEO or colleague consultation that asks for an approval (they have read-only tools, so this is unlikely)
  leaves that approval pending and the question goes to the owner.
- An approval card cuts a Bash command after 200 characters without saying so. Not part of this change.
- The 40% saving is demanding: Medium is weighted at half of Large, so it depends on how much work goes to Small.
  Only the comparison can tell.
- "Near a usage limit" follows what the CLI reports during runs, so HQ knows only once a run has started. The quota
  reserve (E8) isn't built yet.
- Moving a session to a larger model re-reads its context there once, so a step up has a cost of its own.
