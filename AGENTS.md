# Style Framework

Read `tools/common/AGENTS.md` first: the conventions all our mod repos share. This file adds what's particular here.

Style Framework (`StyleFramework`, Lua prefix `SF`) is a standalone framework for combat styles: it reads a
character's loadout (what's held and worn), picks the style that fits, and drives that style's animations and
actions. Other mods register styles with it. The README holds the goals, the API and the plan. The core
(registry, matching, selector, choices, variables) is written; the style window and actions are next.

- Independent of Senator's martial arts mods: never require, load or wrap them, and never copy their code or clips.
  Senator's system is only the model for how choosing a style should feel.
- The framework requires no other mod. Support for another mod goes in a patch mod in this repo (planned:
  `StyleFrameworkPhotonSword`), which changes nothing unless its target is loaded.
- `StyleFrameworkPhotonSword` is `incompatible=\PhotonSwordForms`: both take over the same sword.
- No closed lists: every registry is open to other mods, and nothing is keyed by a hard-coded prefix.
- The public API (`shared/StyleFramework/SF_API.lua`) is what other mods build on: keep it backward compatible after the
  first release. Awakened (`../awakend`) uses only that API, so a feature it needs belongs here.
- The framework owns the animation variables it sets (`SFActive`, `SFStyle`, the reserved `SFMove`...); styles'
  AnimSets only read them.
- Functions other mods hand the framework (`matches`, `known`, `onActivate`, listeners) run under `pcall`: a failing
  one is reported once and treated as "no", never allowed to stop the selector.
- Keep the README's API tables and the header of `SF_API.lua` in step with the code, and add offline tests for any
  change to the core.

## Commands

- `lua5.1 tests/offline.lua`: offline tests of the core, with the game stubbed.
- `./deploy.sh` installs the mods with the dev kit as client Lua (`--release` without).
- In game: `SFTest.run()` (results in `~/Zomboid/Lua/StyleFrameworkTests.log`); `SFDevKit.give()`,
  `SFDevKit.status()`, `SFDevKit.choose(id)`, `SFDevKit.toggle(id)`, `SFDevKit.trace()`.
- `./release.sh` checks and builds the Workshop copies.
