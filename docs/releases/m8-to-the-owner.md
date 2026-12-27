# M8: shipping it to the owner

Release notes. Nothing is pushed (🛑 gate 2 allows no remote); this file is the PR description.

## What's new

- **`scripts/install`** builds HQ and puts it in `/Applications`. The previous build is kept in `~/HQ/releases/`, and
  `scripts/install --back` returns to it. A running HQ is never replaced, a damaged build is refused, and a failed update leaves
  the old HQ in place.
- **One HQ per office.** The installed HQ and one started from Xcode share the same goals. A second one now says so and does
  nothing. Before, it would have stopped the first one's running employees.
- **An older HQ leaves newer data alone** and says which HQ to install.
- The runbook covers installing, updating and going back.

## Fixed on the way

`scripts/install` was meant to refuse while HQ runs, but its check never worked. Nobody had installed with it yet.

## Not done, on purpose

- **HQ hasn't been installed.** `/Applications` is the owner's; they run `scripts/install`.
- **Starting at login** is 🛑 gate 5. **A Developer ID, notarizing and Sparkle** cost money: 🛑 gate 2. Until then the app is
  signed on this Mac only, which is enough to run it here.
- The iPhone companion stays optional and needs gate 2.

## Tests

`scripts/tests/install-test` tries every path of the installer with stand-in apps in a temporary folder (14 checks). The lock was
also tried with two real copies of HQ on temporary data. The Release build is made and its signature is valid.
