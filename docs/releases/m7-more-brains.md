# M7: more brains

Release notes. Nothing is pushed (🛑 gate 2 allows no remote); this file is the PR description.

## What's new

- **HQ can drive Codex and Gemini**, the official command-line tools, as it drives Claude Code. Both are **off**, and there is no
  switch: turning one on is 🛑 gate 4.
- **Settings → Models → Other brains** shows whether they are on this Mac.

## What they could do, once allowed

| | Claude Code | Codex | Gemini |
|---|---|---|---|
| Files | the task's folders | the task's folders | the task's folders |
| Commands | each one checked by HQ | in Codex's own sandbox | none |
| Internet | with your permission | none | none |
| Your approval in the middle of a run | yes | no | no |

HQ checks each Claude Code call before it happens. The other two have no check that is safe enough: Codex skips a hook it
doesn't trust and carries on when one fails. So they get less.

## Before gate 4 says yes

- Install and sign in to the tool yourself. Codex and Gemini use your own ChatGPT or Google plan, with its own limits.
- A self-test for each, like Claude Code's: it tries to read your home folder, write outside, and reach the internet, and each
  must fail. It uses some of that plan's usage. Until it passes, the handshake keeps stopping their runs.
- Codex calls its permission profiles a beta, so the self-test runs again for every new version.
- Learn how each tool reports a usage limit; the published formats don't say.

## Tests

The formats come from the tools' published sources, and stand-in programs play them. **Neither real tool has been run.**
