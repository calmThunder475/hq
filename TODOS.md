# TODOS

## Deferred from the CEO review (2026-12-19, /autoplan)

- **`hq` command-line tool** (P3). *What:* start a goal, list the Inbox and approve from the terminal. *Why:* fast
  owner actions without opening the window. *Pros:* scriptable, works over ssh. *Cons:* another target, and
  another way to approve that has to be secured. *Context:* it would sit on HQEngine plus the listener, with no
  new engine code. *Effort:* human M / CC S. *Depends on:* M6.
- **CEO learns the owner's taste** (P3). *What:* past Inbox answers pre-fill recommendations on new question
  cards. *Why:* fewer interruptions over time. *Pros:* the office gets better the more it's used. *Cons:* the
  risk of quietly turning taste into an auto-decision; it must stay a suggestion. *Context:* the questions and
  approvals tables already store the answers. *Effort:* human M / CC S. *Depends on:* M6, plus real answer
  history.
- **Delight details, for /plan-design-review** (P2). *What:* click a desk to open its worktree in Finder; the
  coffee machine shows the queue count; hover an employee to see their last notes; a celebration on merge;
  Quick Look on Reports; an "office closes" summary at the end of the night shift. *Why:* the small things that
  make it feel hand-made. *Cons:* each is a UI decision and needs design review. *Effort:* S each. *Depends on:*
  M5/M6.
- **iPhone companion** (P3). Already listed in the brief as optional M8. It needs Tailscale (gate 2).

- **Goal replay viewer (deferred from CEO E1).** A read-only release-build viewer (Reports → "Replay this goal")
  that plays a recorded goal in a separate office scene and never calls live state entry points. Build it after M8
  if goal replays prove useful in practice.

## Deferred from the DX review (2026-12-19, /autoplan)

- **Per-goal overrides** (P3). *What:* optional model, concurrency and permission-level overrides on the New Goal
  sheet, bounded by the gate 4 limits. *Why:* today a goal inherits only role cards and global Settings, so one
  unusual goal means editing a role card. *Pros:* fewer role-card edits. *Cons:* a new settings surface that has
  to respect the cap and the deny-outright class. *Context:* the DX review's escape-hatch finding. *Depends on:*
  M6 Settings and gate 4.
