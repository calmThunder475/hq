# Licences

What HQ ships with or is built with, each with a licence that allows using it and sharing it as source. `scripts/share-check` reads the
tables below: art or a library that isn't here, or whose licence doesn't allow sharing, stops the check.

HQ itself: MIT, see `LICENSE`.

## Libraries (linked into HQ)

| Library | Licence | Status |
|---|---|---|
| GRDB.swift 7.12.1 | MIT (Copyright 2015-2025 Gwendal Roué) | in use: HQStore, pinned exactly in Packages/HQEngine/Package.swift; downloaded when HQ is built |

## Build tools (not shipped)

| Tool | Licence |
|---|---|
| XcodeGen | MIT |
| SwiftLint | MIT |
| swift-format (Xcode toolchain) | Apache-2.0 |
| Blender (3D models, from `Art/blender`) | GPL-3.0-or-later; it covers Blender, not the art made with it |

## Assets

| Asset | Where | Licence |
|---|---|---|
| 3D warehouse, people, toolbots, dog, cars, materials and lettering, as app models | `App/HQ/Hall` | made for HQ, by the scripts in `Art/blender` |
| HQ's icon and menu bar image, drawn by `Art/icon/make-icon` | `App/HQ/AppIcon.icon`, `App/HQ/Assets.xcassets` | made for HQ |
| The chime, from `scripts/make-chime` | `App/HQ/Chime.wav` | made for HQ |
| Pictures the 3D tests compare with | `Packages/HQScene/Tests/HQSceneTests/Pictures` | made for HQ |
| Renders of the hall, the icon and earlier rounds | `docs/gate-warehouse`, `docs/gate-3d`, `docs/gate-icon`, `docs/gate1` | made for HQ |

SF Symbols, SF Pro and SF Mono are Apple's. HQ uses them through the system and contains no copy of them.

## Text by others, in test recordings

| Text | Where | Licence |
|---|---|---|
| Parts of gstack's skills | `Packages/HQEngine/Tests/Fixtures/claude-2.1.353` (runs 7 to 10) and `Packages/HQEngine/Tests/HQApprovalsTests/Resources` | MIT, notice below |
| What Claude Code printed in 11 short test runs | `Packages/HQEngine/Tests/Fixtures/claude-2.1.353` | output of the owner's own runs; the tool itself isn't included |

The owner's reference pictures (two photographs, a screenshot and a sketch) are other people's or private. They are kept locally, never in the
repository, never shipped and never used as textures.

No third-party art is used. Anything added later must be made for HQ or CC0, and listed here first.

## Notices

### gstack

```
MIT License

Copyright (c) 2026 Garry Tan

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### GRDB.swift

```
Copyright (C) 2015-2025 Gwendal Roué

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```
