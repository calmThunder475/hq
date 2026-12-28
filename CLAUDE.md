# HQ

A native Mac app (Swift 6, SwiftUI, RealityKit): a 3D warehouse office where every employee is an AI agent driven by
the Claude Code CLI (Codex/Gemini optional, off by default). The full brief is `HQ-BUILD-PROMPT.md`; the M0 design
doc is `docs/design-doc.md`. Where they disagree, the build prompt wins unless a 🛑 gate answer says otherwise.

## gstack

gstack is installed at `~/.claude/skills/gstack` (version in its `VERSION` file). Use it for planning, review and
shipping. Skills used in this project:

- Think / plan: `/office-hours`, `/autoplan` (runs `/plan-ceo-review`, `/plan-eng-review`, `/plan-design-review`,
  `/plan-devex-review`), `/spec`
- Design: `/design-consultation`, `/design-shotgun`, `/design-html`, `/design-review`, `/plan-design-review`
- Build safety: `/careful`, `/guard`, `/freeze`, `/unfreeze`
- Verify: `/build-check`, `/review`, `/health`, `/test-audit`
- Ship: `/gstack-ship` (stop before pushing until gate 2 allows a remote; write the PR description to
  `docs/releases/` instead), `/document-release`, `/retro`
- Context: `/context-save`, `/context-restore`, `/learn`

Not used here: `/qa` and `/benchmark` are web-only (this app uses XCUITest and Instruments), and
`/land-and-deploy` / `/setup-deploy` are never used.

## Guardrails (non-negotiable)


- **Each person's own use, on their own Mac, with their own accounts.** No App Store release, no ready-made download, no hosted
  version, and nobody shares a subscription with anyone else. HQ drives the official CLIs as they are; it never reads, copies or
  reuses their sign-in tokens. *(Changed by owner change 20; it was "Personal use only".)*
- **Never spend money without my explicit yes.** No paid accounts, API keys, plan upgrades, paid apps or services.
  Subscriptions I already have are the default brains.
- **Nothing leaves the office without me.** Employees never send emails or messages, post anywhere, push to a
  remote, open pull requests, deploy, or buy anything. Those become drafts or Inbox requests.
- **Never merge into my main branch** or change my files outside a worktree: only by the owner's own click on Merge. HQ works
  only in folders the owner added in Projects, at the access they chose there. *(Changed by owner change 23, gate 3.)*
- **Stay in the workspace.** Employees work only in their worktree or HQ's scratch area. Reading or writing anywhere
  else, installing global packages, or changing system settings needs an Inbox approval.
- **No skipping permissions.** Never run any agent with its "skip all permission checks" mode. Use allowlists per
  permission level instead.
- **Never delete my work.** Worktrees and branches are removed only after the goal is merged or I discard it, and
  deleting a goal moves it to the Trash first.
- **Secrets** live in the macOS Keychain, never in the repo, logs or role cards. Redact anything that looks like a
  key from logs and the office bubbles.
- **Local only.** The hook listener is a private local socket that only my user account can open, with a
  per-launch token. Nothing listens on the network.
- **Licences:** only assets and libraries whose licences allow this use, listed in `LICENSES.md`.


## Design System
Read DESIGN.md before visual or UI work: it defines the fonts, colors, spacing, 3D warehouse rules and aesthetic
direction. Ask the user before departing from it. When reviewing or QA-ing UI, flag code that doesn't match
DESIGN.md.
