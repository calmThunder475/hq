# gstack network audit (spike step 1b, 2026-12-19, gstack 1.113.1.0)

Read-only audit of `~/.claude/skills/gstack`. Nothing in the owner's gstack install or `~/.gstack` was changed.

## Calls that can leave the Mac during a skill run

| Path | Trigger | Switch | Owner's value |
|---|---|---|---|
| `gstack-update-check` (curl to raw.githubusercontent.com) | every skill preamble (`gstack-skill-start`) | `update_check` | `true` |
| `gstack-session-update` (git fetch) | team-mode SessionStart hook in user settings | `auto_upgrade`; user settings | hook not loaded under `--restricted` |
| `gstack-telemetry-log` / `gstack-telemetry-sync` (Supabase) | skill start/end | `telemetry` | `off` |
| `gstack-brain-sync` (git push of curated memory) | skill end drain | `artifacts_sync_mode` | `off` |
| codex / Aside / design binary / gbrain | only skills that call them (autoplan voices, design-*, browse) | per skill | not offered to employees without Web, see below |

Other files matching `curl|wget|fetch(|https?://` (installers, doctor, upgrade, iOS QA, gbrain provisioning) are
not called by the preamble or by the planning and review skills employees use.

## Per-run override (verified)

HQ gives gstack-phase runs their own state root instead of the owner's `~/.gstack`:

```
GSTACK_HOME=~/HQ/scratch/gstack-home      # HQ-owned, persistent across runs
config.yaml:  update_check: false
              telemetry: off
              artifacts_sync_mode: off
              auto_upgrade: false
```

Checked with a scratch copy: `gstack-config get` returns the HQ values under `GSTACK_HOME`, the owner's
`update_check` stays `true`, and `gstack-update-check` exits 0 with no output and writes no cache file.

Anything left over (a nested curl in a script) is caught by the Bash sandbox's default-deny network.

## Finding for the eng review (after the spike)

The plan grants gstack-phase roles read and write on `~/.gstack/**`. With an HQ-owned `GSTACK_HOME` that grant
isn't needed: employees write gstack state under `~/HQ/scratch/gstack-home`, and HQ never writes into the
owner's `~/.gstack`. Cost: employees don't see the owner's own gstack learnings and taste profile. Proposed:
adopt the HQ-owned home and drop the `~/.gstack` row from the outside-paths table. Decide in the eng review.
