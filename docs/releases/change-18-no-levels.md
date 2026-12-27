# Owner change 18: no office levels, everything now

Release notes. Nothing is pushed (🛑 gate 2 allows no remote); this file is the PR description.

- The office has no levels any more. Every item from every level is there, in a new office and in yours: nothing to earn or accept.
- **Office items** (⌘6, it was Upgrades) lists them under Furniture, Tech, Gym, Play zone and Rooms, with a switch each. Off takes an item out of
  the office and out of Go to; on brings it back, carried in by the crane or through the garage's door.
- Waiting "Office upgrade ready" cards are gone. The first start removes the level counters; nothing else is touched.
- Items you had switched off or skipped before are on again.
- Extra floors of the building are now called "Floor 2", so the word "Level" is only used for an employee's skill.
- Fixed: with the frosting glass, the owner couldn't walk or fly into the meeting room. A returning item was solid where it hung, not where it stood.

An older HQ won't open the data after this version has. Run `scripts/install` to get it.

## Tests

- 572 engine tests, 51 scene tests and 77 app tests pass; lint is clean. The 19 click-through tests were not run: they need the owner away from the Mac.
- The 24 pictures of employees' states were remade and looked at: curved screens, milky meeting glass during a meeting, a nap pod for a paused person.
- **Speed** with 60 employees at 2,880 points wide, by `office-shot`; 60 frames a second allows 16.7 ms:

| View | Everything on: median | 95% within | Everything off: median | 95% within |
|---|---|---|---|---|
| Overview, 4 runs | 14.3 to 15.6 ms | 16.3 to 17.9 ms | 14.4 to 15.7 ms | 16.9 to 19.5 ms |
| Walking, play zone | 13.8 ms | 15.2 ms | 14.1 ms | 15.9 ms |
| Walking, hall | 13.9 ms | 16.4 ms | 13.9 ms | 16.1 ms |

The items make no measurable difference. In the overview a few pictures in a hundred miss 16.7 ms, with or without them.
- **At rest:** 0.2% of a core over 30 s, measured with the screen locked, when nothing is drawn. That a quiet office stops drawing with the
  window in view is held by its own test. The figure with the window in view is still to be measured with everything on (0.6% before this change).
