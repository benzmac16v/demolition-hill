# Contributing to Demo Hill

Thanks for helping! A few ground rules:

## Code
- **License:** contributions are accepted under GPL-3.0-or-later. Add an
  `SPDX-License-Identifier: GPL-3.0-or-later` header to new source files.
- **Where code goes:** performance-critical simulation (vehicle physics,
  damage, networking state) lives in `native/core` as plain C++ with no Godot
  headers, so it can be unit tested. `native/extension` only binds it.
  Gameplay, UI and glue go in GDScript under `game/`.
- **Tests:** new C++ needs doctest tests in `native/core/tests`. GDScript
  behavior gets tests in `game/tests`. CI must be green.
- **Performance:** the 120 fps (desktop) and 60 fps (Steam Deck) targets are
  release gates. Run the benchmark scene if you touch physics or rendering.
- **Commits:** [Conventional Commits](https://www.conventionalcommits.org/),
  e.g. `feat(vehicle): add per-surface tire friction`. Branches:
  `feat/<slug>`, `fix/<slug>`, etc.

## Assets
- Only original work or CC0 / CC-BY / CC-BY-SA assets.
- Record every asset's source, author and license in `ASSETS.md`.
- No real car brands, logos or trademarked designs. All vehicles are
  original.
- Binary assets are stored with Git LFS (see `.gitattributes`).
