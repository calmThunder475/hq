# Owner change 21: pop-ups that look like macOS

Release notes. Nothing is pushed; this file is the PR description.

- **Every sheet, card, banner and panel** is made of macOS's own parts: first launch and readiness as setup pages, New goal, install, turn on
  and bring-into-a-project as grouped forms, everything that waits for you as the same card, and glass for what floats over the office.
- **Teal, as in the icon,** is the accent everywhere; green now only means done, orange waits for you, red is stuck.
- **The system's colours and text sizes:** light, dark, Increase Contrast, Reduce Transparency and the text size in System Settings all apply.
- **The employee inspector** is the system's inspector column and can be resized.
- **Notifications:** a question, plan, budget or Report that starts waiting while HQ is in the background shows a notification with "Show in
  HQ". Approvals keep Allow once and Deny.
- **Esc** leaves every sheet and **Return** does what it asks for. On the first launch, Esc means later: HQ asks again next time.
- `scripts/native-check` fails when a view draws its own outline, border or shadow; the commit hook runs it.

Run `scripts/install` to get it.

## Tests

- 85 app tests ran and none failed (4 more, the photographs and the speed, are run only when asked for), among them Esc and Return on the sheets and the teal's contrast. The 612 engine tests pass too.
- Every sheet, the Inbox and the office panels were photographed in light and dark, and the help panel also as Reduce Transparency shows it.
- **Speed** while flying, in a window of 1,440 by 900 points: 59.1 pictures a second with every label on glass, 59.9 without labels.
- The 19 click-through tests were not run: they need the owner away from the Mac. VoiceOver was not tried by hand.
- gstack 1.116, installed on this Mac on 27 December, has no `qa` skill any more; QA employees use the checklist on their own card.
