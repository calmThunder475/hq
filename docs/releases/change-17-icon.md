# Owner change 17: HQ's icon

Release notes. Nothing is pushed (🛑 gate 2 allows no remote); this file is the PR description.

- HQ has an icon: the company as a network of people in the shape of a house, the CEO's dot on top. It follows the Mac's light,
  dark and tinted settings, and shows in the Dock, Finder, Spotlight, notifications and About HQ.
- The menu bar shows the same house in one colour, with its count as before.
- Run `scripts/install` to get it. If Finder still shows the blank icon, relaunch Finder or log out and in: macOS keeps old icons.

Tests: the built app names its icon and holds it, the menu bar image takes the menu bar's colour, and the About window shows it.
