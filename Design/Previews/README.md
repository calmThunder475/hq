# HQ design previews (M0)

SwiftUI previews of the office art directions and the six panels, built for gate 1. They use the tokens
from `DESIGN.md` and the copy and states from `docs/plan.md` "UI specification".

- **Open in Xcode:** open this folder (`Package.swift`). Each file in `Sources/HQPreviews` has `#Preview`
  blocks: `Office.swift` (art directions A, B, C, the sprite sheet, the roster) and `Panels.swift` (main
  window, inspector, task board, Inbox, Report, Staff, in light and dark).
- **Render to PNG:** `swift run hq-render <folder>`. The renders in `docs/gate1/previews/` came from this.

These are placeholders. The sprites are drawn in code to settle proportions. M5 replaces them with
Pixelorama art, and M6 rebuilds the panels with `NavigationSplitView`, `List` and the real controls.
That's why these use plain stacks: they render outside an app. Nothing here ships.
