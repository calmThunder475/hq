# Owner change 22: a clean UI and a more spacious, calmer office

Release notes. Nothing is pushed; this file is the PR description. The owner approved it on 27 December 2026.

- **Every page** has one main button. Details moved into menus, disclosures and tooltips, and an empty page has one line and one button.
- **The office bar** has two groups: Overview, Fly and Walk; and Go to, Map and Badges as symbols. "1 waiting" at the left is a button. The demo
  goal is in the Help menu and still on the readiness sheet.
- **The hall** has 1.36 times the floor and is 17 m high, with wide aisles, a reception by the HQ door, larger windows, plants, rugs and benches, a street,
  trees and a sky that follows your clock. Nights are warm and readable.
- **Robot lanes** are two thin worn lines that light up only beside a moving robot. Settings, Office, "Show robot lanes" hides them.
- **Names** appear only when they matter: one badge for each department, no zeros, place names near you or with View, "Show place names", and people's names
  when you point at them, when they need you, speak in a meeting, or come and go.
- **The status line** at the bottom left counts the people at work, as the badges do, and what waits, as the Inbox does. A click opens it.
- **"Needs you"** over someone's head opens that very card.
- **Behind other windows** the office draws one new picture when its view changes.

Before and after: `docs/gate-clean-ui`.

## Tests

- 95 app tests, 56 scene tests, 616 engine tests and 47 plan tests ran and none failed. The photographs and the speed are run only when asked for.
- **Speed** on an Apple M4 with 16 GB, 60 employees, a window of 1,440 by 900 points: 58.6 pictures a second while flying and changing views. At rest: no
  picture drawn in 20 seconds and 0.35% of one core.
- The heaviest case, the whole hall at night at 2,560 pixels wide, takes 15.7 ms a picture (before this change: 16.3), and 18.0 ms for the slowest 5%, so on a
  very large window a picture is now and then late.
- The 19 click-through tests were not run: they need the owner away from the Mac. Two of them were changed for the new menu. VoiceOver was not tried by hand.
