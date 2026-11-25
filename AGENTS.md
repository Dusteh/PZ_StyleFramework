# Style Framework

Read `tools/common/AGENTS.md` first: the conventions all our mod repos share. This file adds what's particular here.

Style Framework (`StyleFramework`, Lua prefix `SF`) is a standalone framework for combat styles: it reads a
character's loadout (what's held and worn), picks the style that fits, and drives that style's animations and
actions. Other mods register styles with it. The README holds the goals, the API and the plan. The core
(registry, matching, selector, choices, variables) works in game; the style window (a Styles tab of the
character window) is written; actions are next.

- Independent of Senator's martial arts mods: never require, load or wrap them, and never copy their code or clips.
  Senator's system is only the model for how choosing a style should feel.
- The framework requires no other mod. Support for another mod goes in a patch mod in this repo (the first:
  `StyleFrameworkPhotonSword`), which changes nothing unless its target is loaded.
- `StyleFrameworkPhotonSword` is `incompatible=\PhotonSwordForms`: both take over the same sword.
- `StyleFrameworkPreview` is an optional companion, the repo's only Java: a ZombieBuddy mod built against
  ZombieBuddy's public API only (`Exposer`; FJL's ZombieBuddy shim runs it too). It patches nothing: it dresses the
  chain editor's preview as the player through reflection. Style Framework works without it (the preview is the
  mannequin), so never make the framework require it or ZombieBuddy.
- A patch mod builds on the public API only, the way any other mod would: `StyleFrameworkPhotonSword` registers
  its style with `SF.registerStyle` and reads nothing else. Its AnimSet nodes are written by
  `tools/gen_sfps_animsets.py` and its art by `tools/gen_art.py`; re-run a generator after changing its inputs,
  and the committed files must match what it writes.
- No closed lists: every registry is open to other mods, and nothing is keyed by a hard-coded prefix.
- The public API (`shared/StyleFramework/SF_API.lua`) is what other mods build on: keep it backward compatible after the
  first release. Awakened (`../awakened`) uses only that API, so a feature it needs belongs here.
- Every style belongs to one hand slot (`primary`, `secondary`, `both`); each live slot has its own active style,
  and picks are per item, per slot. Keep new features per slot too.
- Which items a style is for is always explicit: its `items` acceptance list (full types, or "empty"), extended by
  other mods with `SF.acceptItems`. Never match a style to items by tag, category or a catch-all, and never keep a
  list of the game's items in the framework: holdable items and their grips come from the items themselves
  (`SF.gripsFor`).
- Worn items (rings, gloves, amulets, the rest of the clothing and body locations) never make up a slot or a style:
  they're conditions a style can add on top of what a slot holds (`match.worn`), not things held.
- Layers add to an item on top of its style, never choose or replace one. They're assigned per item, on the item
  (modData, set on the server and synced), and accept full types and tags as explicitly as styles accept items.
  What a layer or style changes in the world goes through an effect (SF_Effects.lua), run on the server.
- The framework owns the animation variables it sets (`SFActive`, `SFPrimaryStyle`, `SFSecondaryStyle`,
  `SFBothStyle`, `SFMove`, `SFHeavy`); styles' AnimSets only read them.
- Attacks ride on the game's own melee attack: the game keeps the hit, damage and floor attacks, and styles only
  choose the animation through `SFMove`. AnimSet nodes, ours and the dev kit's, are our own complete nodes that
  name the game's clips (`x_extends` can't reach the game's nodes from a mod, and a mod `fileGuidTable.xml`
  replaces the game's). Never copy the game's nodes or clips, or anything from another mod, into this repo.
- Every feature ships with its multiplayer relay (see the README's Multiplayer relay): anything other players need
  to see is sent client -> server -> clients, the server checks it and trusts only the sending player object, and
  offline tests cover it with the network stubbed. We don't test real multiplayer, so say "prepared for
  multiplayer but untested".
- Functions other mods hand the framework (`matches`, `known`, `onActivate`, listeners) run under `pcall`: a failing
  one is reported once and treated as "no", never allowed to stop the selector.
- The Styles page uses only the public API (`SF.describe`, `SF.choose`, ...): what it needs, other mods' UIs can use
  too. Its text is in `shared/Translate/EN/UI.json`.
- Keep the README's API tables and the header of `SF_API.lua` in step with the code, and add offline tests for any
  change to the core.

## Commands

- `lua5.1 tests/offline.lua`: offline tests of the core, and a smoke test of the Styles page, with the game
  stubbed.
- `./deploy.sh` installs the mods with the dev kit as client Lua (`--release` without). It builds
  `StyleFrameworkPreview`'s Java first with `tools/build_java_fjl.sh`: against Faded Java Loader's ZombieBuddy API
  (the `zombiebuddy-api.jar` inside FJL's agent jar), so no ZombieBuddy jar is needed. The source still calls only
  ZombieBuddy's public API, and the classes come out byte for byte the same as a build against ZombieBuddy.jar.
  `./release.sh` still uses the shared `tools/common/build_java.sh`, whose ZombieBuddy classpath lacks FJL's API,
  so it can't build `StyleFrameworkPreview` (FjlEntry) until pz_modtools adds FJL's agent jar to that classpath.
- `StyleFrameworkPreview`'s jar is dual-mode, in `42/java/` (mod.info `javaJarFile=java/StyleFrameworkPreview.jar`).
  ZombieBuddy calls `Main.main`. FJL finds `META-INF/faded-java-mod.json` in the jar, loads it as its own plugin
  (FJL's ZombieBuddy discovery skips a jar carrying that manifest, and FJL's own scan reads only `42/java/` and
  `common/java/`) and calls `FjlEntry`, an `FJLPlugin`. Both make the same `Exposer.exposeClass(Preview.class)`.
  Keep the manifest's `version` equal to mod.info's `modversion`.
- In game: `SFTest.run()` (results in `~/Zomboid/Lua/StyleFrameworkTests.log`); `SFDevKit.give()`,
  `SFDevKit.status()`, `SFDevKit.choose(id)`, `SFDevKit.toggle(id)`, `SFDevKit.trace()`.
- `./release.sh` checks and builds the Workshop copies.
- `python3 -I tools/gen_art.py` paints both companions' art (`StyleFrameworkPhotonSword`, `StyleFrameworkPreview`).
