# Style Framework

Read `tools/common/AGENTS.md` first: the conventions all our mod repos share. This file adds what's particular here.

Style Framework (`StyleFramework`, Lua prefix `SF`) is a standalone framework for combat styles: it reads a
character's loadout (what's held and worn), picks the style that fits, and drives that style's animations and
actions. Other mods register styles with it. The README holds the goals, the API sketch and the plan. It's in
planning: nothing runs yet.

- Independent of Senator's martial arts mods: never require, load or wrap them, and never copy their code or clips.
  Senator's system is only the model for how choosing a style should feel.
- The framework requires no other mod. Support for another mod goes in a patch mod in this repo (planned:
  `StyleFrameworkPhotonSword`), which changes nothing unless its target is loaded.
- `StyleFrameworkPhotonSword` is `incompatible=\PhotonSwordForms`: both take over the same sword.
- No closed lists: every registry is open to other mods, and nothing is keyed by a hard-coded prefix.
- The public API (`SF_API.lua`, once written) is what other mods build on: keep it backward compatible after the
  first release. Awakened (`../awakend`) uses only that API, so a feature it needs belongs here.
- The framework owns the animation variables it sets; styles' AnimSets only read them.

## Commands

- `./deploy.sh` installs the mods (`--release` without dev files; there's no dev kit yet).
- `./release.sh` checks and builds the Workshop copies.
