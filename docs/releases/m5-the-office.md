# M5: the office

Release notes. Nothing is pushed (🛑 gate 2 allows no remote); this file is the PR description.

## What's new

- **The hall.** The Office page is the approved warehouse, live. It has an overview and a walk-in view (V), and the light follows your clock.
- **Everyone does what is really going on.** Typing, reading, thinking, waiting, stuck and asleep come from the runs' own events. Finished
  work is carried to the next desk. Whoever waits for you stands at the outbox. With no task, people take a break and robots charge.
- **Things that stand for real work.** One parcel per item in your Inbox, one card on the wall per merged goal, one light in the
  server room per live run. Clicking a parcel or a card opens it.
- **One card for everyone.** Click a person or a robot to see their task, follow it, or change their look.
- **More room** (owner change 12). About 1.75 times the floor, 3 m walkways, pods of four, a kitchen, a bigger lounge.
- **It grows.** The spare bay first, then a longer hall, then levels. Hiring itself comes in M6.
- **Settings → Office:** office hours, chime, celebration, opening view. Reduce Motion is respected, and VoiceOver reads the office as a list.

- **Go anywhere** (owner change 14). Fly, walk, Go to (⌘K), a map (M), saved views (⌘D), the stair, the lift, glass doors that open.
- **Moving works** (trial finding 26 and owner change 16). The keys did nothing once the office had come to rest, or after Go to. Fixed, with a test
  for each panel. Walking is 2.5 m/s and flying 8 (5 and 20 with Shift), with a slider. Dragging right looks right. A click looks round with the
  mouse. The stair leads you over it from any side, Fly passes every door, and ⌥⌘M shows what the keys do.
- **One name per zone, on its badge;** rugs and a wood platform instead of the hexagon floors (owner change 15, first part).

- **The east wing** (owner change 15): the garage with your four cars, a play zone, a gym, a mezzanine, a second floor of desks and a roof terrace. You can
  walk, fly, ride the slide or take the lift there, and the map shows it. People go there on real breaks only; robots charge.
- **Five office levels.** They count merged goals, days worked, first-time QA passes and training scores, and never go down. Each level puts one card in
  your Inbox with everything it offers. Nothing changes before you answer, and the CEO can't. The new Upgrades page (⌘6) shows the numbers and has a switch for each upgrade.
- The second floor's stair runs along the platform's front, not under it as in the round 6 pictures, so the walkway below stays free.

- **The Task board** (trial finding 27): "In progress" and "Finished" with counts, rows of one shape, the status on the row, "Open report", and "Review and bring
  into your project…", which copies finished work into a new folder you choose.
- **Goals that build on goals** (trial finding 28): a goal waits for the one it needs and starts from its merged files; the CEO doesn't ask what you
  have answered; "Close this goal and restart it" works with one click; the Report counts CEO runs that only repeated a question.

## Tests

After owner change 15: 507 engine tests, 49 scene tests and all 41 app tests pass; lint is clean. At level 5 with every upgrade and 60 employees a picture
takes 13.3 to 14.4 ms (95% within 15.9 ms) in the play zone, the busiest zone and the overview. CPU at rest is still to be measured.

After owner change 16: 485 engine tests, 42 scene tests and all 39 app tests pass, the window tests included; lint is clean. At 60 employees a picture
takes 14.0 ms walking through the busiest zone (95% within 16.6 ms) and 12.3 ms flying. The numbers below are from M5 itself.

- 378 engine tests, 19 scene tests, 34 floor plan tests and 19 of 21 app unit tests pass; lint is clean.
- A whole goal is played through the office: plan, work, review, hand-over, merge, relaunch, discard.
- Every state has a reference picture as a person and as a robot.
- **Speed** at 2,880 points wide, on this Mac, with about half of the staff walking at once:

| Office | A picture takes (median) | 95% within |
|---|---|---|
| 32 employees | 9.9 ms | 11.1 ms |
| 60 employees | 13.5 ms | 15.3 ms |
| 60 employees and 3 extra levels | 14.3 ms | 16.5 ms |

60 frames a second allows 16.7 ms. These are timed by `office-shot`, not by Instruments.

## Not run yet

- **The UI tests.** They build, but macOS asks for your approval of UI automation first, and they take
  over the mouse and keyboard. New among them: `testTheKeysMoveTheOwner` (finding 26) and `testGoToAPlaceByName`.
- **CPU at rest** was about 0.6% (target under 1%) before owner change 12, and hasn't been measured since.

## Decisions

Rows 206 to 221, 232 to 272 and 319 to 363 in `docs/plan.md`.

## Known limitations

- **No sounds in the play zone and gym.** They were to be silent during Focus, and macOS tells an app about Focus only with a special entitlement. They were off by default anyway.

- Badges and marks never cover anyone who is at their place. Someone walking past can still pass behind one for a moment.
- Hiring, training, the live log and the chat on an employee's card come in M6.
