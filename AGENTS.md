# Style Framework

Read `tools/common/AGENTS.md` first: the conventions all our mod repos share. This file adds what's particular here.

Style Framework (`StyleFramework`, Lua prefix `SF`) is a standalone framework for combat styles: it reads a
character's loadout (what's held and worn), picks the style that fits, and drives that style's animations and
actions. Other mods register styles with it. `README.md` holds the goals and the plan, with a table of contents
into `docs/` (the API in `docs/api.md`). The core (registry, matching, selector, choices, variables) works in game; the style window (a Styles tab of the
character window) is written; actions are next.

- Independent of Senator's martial arts mods: never require, load or wrap them, and never copy their code or clips.
  Senator's system is only the model for how choosing a style should feel.
- The framework requires no other mod. Support for another mod's styles goes in a patch mod in this repo, which
  changes nothing unless its target is loaded; a mod that requires the framework registers its own style instead
  (Photon Sword does: its `PS_Style.lua`, in `../photon_sword`).
- NPC mods are the exception: their kinds and hit adapters live in the framework itself (`SF_NpcMods.lua`), so one
  mod covers every NPC mod for every feature (`SF.addHitGuard`). Each must stay inert unless its mod is loaded, and
  is reached only by name at run time, never required. Never register `Hook.WeaponHitCharacter` (it cancels every
  weapon hit); stop hits with `OnWeaponHitCharacter` and `setAvoidDamage`.
- `StyleFrameworkPreview` is an optional companion, the repo's only Java: a ZombieBuddy mod built against
  ZombieBuddy's public API only (`Exposer`; FJL's ZombieBuddy shim runs it too). It patches nothing: it dresses the
  chain editor's preview as the player through reflection. Style Framework works without it (the preview is the
  mannequin), so never make the framework require it or ZombieBuddy.
- A patch mod builds on the public API only, the way any other mod would. The art is written by
  `tools/gen_art.py`; re-run a generator after changing its inputs, and the committed files must match what it
  writes.
- No closed lists: every registry is open to other mods, and nothing is keyed by a hard-coded prefix.
- The public API (`shared/StyleFramework/SF_API.lua`) is what other mods build on: keep it backward compatible after the
  first release. Awakened (`../awakened`) uses only that API, so a feature it needs belongs here.
- Every style belongs to one hand slot (`primary`, `secondary`, `both`); each live slot has its own active style.
  The player's swings are one chain per player, kept across weapons (the user's call, 2026-11-25): each move
  carries a grip, and the weapon moves to the next move's grip between swings (`SF_Grip.lua`). Items the game
  marks two-handed only stay in both hands, and a busy off hand is never emptied. Guard poses are picked per item.
- Which items a style is for is always explicit: its `items` acceptance list (full types, or "empty"), extended by
  other mods with `SF.acceptItems`. Never match a style to items by tag, category or a catch-all, and never keep a
  list of the game's items in the framework: holdable items and their grips come from the items themselves
  (`SF.gripsFor`).
- Worn items (rings, gloves, amulets, the rest of the clothing and body locations) never make up a slot or a style:
  they're conditions a style can add on top of what a slot holds (`match.worn`), not things held.
- Layers add to an item on top of its style, never choose or replace one. A player chooses one layer (kept in their
  modData, told to the server), and it applies to any held item it accepts, full types and tags as explicitly as
  styles accept items: Awakened's school is on whatever focus they hold, and offered only while they hold one.
  What a layer or style changes in the world goes through an effect (SF_Effects.lua), run on the server.
- The framework owns the animation variables it sets (`SFActive`, `SFPrimaryStyle`, `SFSecondaryStyle`,
  `SFBothStyle`, `SFMove`, `SFHeavy`, `SFGuard`, the pose variables (`SFGuardPose`, `SFWalkPose`, ...), the layer variables); styles' AnimSets only read
  them.
- Attacks ride on the game's own melee attack: the game keeps the hit, damage and floor attacks, and styles only
  choose the animation through `SFMove`. AnimSet nodes, ours and the dev kit's, are our own complete nodes that
  name the game's clips (`x_extends` can't reach the game's nodes from a mod, and a mod `fileGuidTable.xml`
  replaces the game's). Never copy the game's nodes or clips, or anything from another mod, into this repo.
- Every feature ships with its multiplayer relay (see Multiplayer relay in `docs/abilities.md`): anything other players need
  to see is sent client -> server -> clients, the server checks it and trusts only the sending player object, and
  offline tests cover it with the network stubbed. We don't test real multiplayer, so say "prepared for
  multiplayer but untested".
- Functions other mods hand the framework (`matches`, `known`, `onActivate`, listeners) run under `pcall`: a failing
  one is reported once and treated as "no", never allowed to stop the selector.
- The Styles page uses only the public API (`SF.describe`, `SF.choose`, ...): what it needs, other mods' UIs can use
  too. Its text is in `shared/Translate/EN/UI.json`.
- Keep the API tables in `docs/api.md` and the header of `SF_API.lua` in step with the code, and add offline tests for any
  change to the core.

## Commands

- `lua5.1 tests/offline.lua`: offline tests of the core, and a smoke test of the Styles page, with the game
  stubbed. `lua5.1 tests/devkit_testall.lua`: the dev kit's `SFDevKit.testAll` sequencing.
- `./deploy.sh` installs the mods with the dev kit as client Lua (`--release` without). It builds
  `StyleFrameworkPreview`'s Java first with `tools/build_java_fjl.sh`: against Faded Java Loader's ZombieBuddy API
  (the `zombiebuddy-api.jar` inside FJL's agent jar), so no ZombieBuddy jar is needed. The source still calls only
  ZombieBuddy's public API, and the classes come out byte for byte the same as a build against ZombieBuddy.jar.
  `./release.sh` uses the shared `tools/common/build_java.sh` instead, whose ZombieBuddy classpath also carries
  FJL's agent jar (for `FjlEntry`).
- `StyleFrameworkPreview`'s jar is dual-mode, in `42/java/` (mod.info `javaJarFile=java/StyleFrameworkPreview.jar`).
  ZombieBuddy calls `Main.main`. FJL finds `META-INF/faded-java-mod.json` in the jar, loads it as its own plugin
  (FJL's ZombieBuddy discovery skips a jar carrying that manifest, and FJL's own scan reads only `42/java/` and
  `common/java/`) and calls `FjlEntry`, an `FJLPlugin`. Both make the same `Exposer.exposeClass(Preview.class)`.
  Keep the manifest's `version` equal to mod.info's `modversion`.
- In game: `SFTest.run()` (results in `~/Zomboid/Lua/StyleFrameworkTests.log`); `SFDevKit.give()`,
  `SFDevKit.status()`, `SFDevKit.choose(id)`, `SFDevKit.toggle(id)`, `SFDevKit.trace()`; poses by hold: `SFTest.poses()`; the guard's block abilities: `SFTest.guard()`, `SFDevKit.guardAbilities()`, `SFDevKit.guardAbility(id)`.
- `./release.sh` checks and builds the Workshop copies.
- `python3 -I tools/gen_art.py` paints the framework's and `StyleFrameworkPreview`'s art.
