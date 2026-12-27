# Time to hello world

Measured once per milestone that changes setup (docs/plan.md, DX review). Target: 5 minutes from a fresh clone to
the app running.

| Date | Milestone | Mac | Steps | Time |
|---|---|---|---|---|
| 2026-12-19 | M1 | Apple silicon; Homebrew warm, xcodegen and swiftlint already installed | `git clone` → `scripts/bootstrap` (2 s) → `xcodebuild build` (7 s) → app window open (under 1 s) | **9 s** |
| 2026-12-20 | M3 | same Mac, warm caches | local `git clone` (1 s) → `scripts/bootstrap` (6 s) → `xcodebuild build` (20 s, the package's new modules) → first launch: readiness sheet → **Run demo goal** → held approval answered → Report (about 12 s, from the office test) | **about 40 s** |

Not measured yet: a cold Mac (Homebrew installing xcodegen and swiftlint adds about a minute on a fast network),
and the same on a Mac with no build caches.
