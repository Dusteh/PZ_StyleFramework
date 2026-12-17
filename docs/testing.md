# Style Framework: layout and testing

Part of the [Style Framework](../README.md) docs.

## Layout

```
StyleFramework/                 Workshop folder: workshop.txt, preview.png, Contents/mods/StyleFramework/
StyleFrameworkPreview/          Workshop folder of the optional preview companion (ZombieBuddy Java in java/; the
                                jar is built by tools/common/build_java.sh, not committed)
dev/SF_DevKit.lua               sample styles and SFDevKit commands (dev only, deployed as client Lua)
dev/SF_DevKitRuns.lua           extends SFDevKit: NPC spawners (spawnNpc, spawnKind), testAll / SFDevRuns, the death
                                report
dev/SF_DevKitTest.lua           SFTest.run(): in-game checks of what the offline tests stub
dev/SF_DevKitTestWorld.lua      extends SFTest: SFTest.powers(), minds(), channel(), bodies(), spawns()
dev/SF_DevKitTestShrines.lua    extends SFTest: SFTest.summonGuard(), fastTravel()
dev/SF_DevKitTestRituals.lua    extends SFTest: SFTest.rituals(), ritualSite() (a test circle to try by hand)
dev/SF_DevKitTestCombat.lua     extends SFTest: SFTest.guard() (block abilities), SFTest.poses(), SFTest.enhancements() and SFTest.mastery()
dev/SF_NpcProbe.lua             the NPC probe: logs and test-blocks each way an NPC mod hurts a player (shared Lua)
dev/SF_NpcProbeRunner.lua       the probe's test runner and console commands (NPCProbe.run, list, spawn, cleanup)
dev/SF_NpcProbeTest.lua         NPCProbe.run(): its in-game tests, against real NPCs of each mod loaded
tests/offline.lua               the offline harness and loader (lua5.1): stubs the game, requires the core, then runs
                                every tests/test_*.lua in sorted order with the shared helpers T
tests/stubs.lua                 the game stubs offline.lua loads first (print capture, game globals, Item, Player)
tests/test_00_core.lua ...      the old inline sections, numbered 00..12 so they run first and in their old order:
  tests/test_12_abilities.lua   core, selection, attacks, moves, chains, tags_layers, effects, kahlua,
                                combat_guards, combat_npcs, combat_block, sneak, abilities (each hands on T.*)
tests/test_<feature>.lua        the other modular tests, one per module or feature (test_api_validate,
                                test_api_selection, test_style_page, test_chain_editor, test_shrine_aura, ...)
tests/style_page_layout.lua     the Styles page's pinned layout, run from test_style_page.lua (not a test_*.lua)
tests/chain_editor_golden.txt   the chain editor's golden traces (test_chain_editor.lua; SF_DUMP_GOLDEN rewrites)
tests/devkit_testall.lua        offline test of SFDevKit.testAll's sequencing and the death report
modtools.conf                   the mods this repo builds (read by the scripts below)
deploy.sh                       copies the mods into ~/Zomboid/mods for testing (--release: without dev files)
release.sh                      checks and builds the Workshop copies into releases/ and ~/Zomboid/Workshop/
tools/gen_move_library.py       writes the move library's and guard poses' AnimSet nodes, SF_MoveLibrary.lua and
                                SF_GuardLibrary.lua from its MOVES and pose tables
tools/build_java_fjl.sh         builds the Preview mod's Java against FJL's ZombieBuddy API (deploy.sh uses it)
tools/gen_art.py                paints the framework's and the Preview mod's preview, poster and icon, and SF_Beam.png
                                (Pillow, DejaVu fonts)
tools/common/                   a link to pz_modtools/common: change it there, never here
LICENSE                         MIT
```

Modules split out in the debt paydown, in `StyleFramework/Contents/mods/StyleFramework/42/media/lua/` (each is
required by the file it came from; loading one alone defines no globals and registers nothing):

```
shared/StyleFramework/SF_StyleValidate.lua     validation of style definitions for the registry (SF_API.lua)
shared/StyleFramework/SF_Selection.lua         the selector: each slot's style, the switch between styles, describe
                                               and catalogue (from SF_API.lua; Selection.setup(SF, deps))
shared/StyleFramework/SF_AbilityUse.lua        resources, an ability's cost and cooldown, and using one (from
                                               SF_Abilities.lua)
shared/StyleFramework/SF_SavedChains.lua       saved chains, presets, the combo and default chains (from SF_Moves.lua)
shared/StyleFramework/SF_NpcReactions.lua      the NPC layer's reactions, finding and healing (from SF_Npcs.lua)
shared/StyleFramework/SF_NpcALifeHealth.lua    Project A-Life NPCs' healing and damage (from SF_NpcALife.lua)
shared/StyleFramework/SF_Statuses.lua          timed statuses on a character and the sf_pacified hit guard (from
                                               SF_Powers.lua)
shared/StyleFramework/SF_Summon.lua            the summon system: named NPCs and online players (from SF_Shrines.lua)
shared/StyleFramework/SF_ShrineAura.lua        shrine passive auras and the consume-on-read registry (from
                                               SF_Shrines.lua)
shared/StyleFramework/SF_ShrineRitual.lua      what a shrine shows while it's used, on every client
                                               (SF.registerShrineRitual; from SF_Shrines.lua)
shared/StyleFramework/SF_Flash.lua             flashes kept safe, for all mods together (SF.mayFlash...)
client/StyleFramework/SF_Glow.lua              glowing lines, rings and lightning for mods' effects (SF.glow...)
shared/StyleFramework/SF_FastTravelNet.lua     fast travel's multiplayer effects and tick (from SF_FastTravel.lua)
shared/StyleFramework/SF_EnvironmentBreak.lua  what a strike breaks and SF.strikeEnvironment (from SF_Environment.lua)
client/StyleFramework/SF_StyleView.lua         the Styles page's view model (readView) and its text helpers
client/StyleFramework/SF_StylePageCommon.lua   the Styles page's sizes, colours and small UI helpers
client/StyleFramework/SF_StylePageSections.lua the page's sections: headings, buttons, the hidden pickers, updateMain
client/StyleFramework/SF_StylePagePickers.lua  the page's school and block pickers (sub-views)
client/StyleFramework/SF_StylePageDetails.lua  the page's detail lines for the last-clicked selection
client/StyleFramework/SF_AbilityPicker.lua     the ability picker (the old Abilities tab), a sub-view of the page
client/StyleFramework/SF_ChainEditorCommon.lua the chain editor's layout sizes, colours and text helpers
client/StyleFramework/SF_ChainEditorDraw.lua   the chain editor's drawing: the list's rows and render
client/StyleFramework/SF_ChainEditorJoypad.lua the chain editor's gamepad navigation
client/StyleFramework/SF_ChainEditorPreview.lua the chain editor's 3D preview and its caption
client/StyleFramework/SF_ChainEditorSaved.lua  the chain editor's saved chains row (use, update, save as, rename,
                                               delete)
```

Also covered by the offline tests: `shared/StyleFramework/SF_Enhancements.lua` (progression tracks and
enhancements; `tests/test_enhancements.lua`, `tests/test_progression_hooks.lua`, and `tests/test_progression.lua` for
`SF_Progression.lua` and the Styles page's progress view) and the relay files
`shared/StyleFramework/SF_Relay.lua`, `client/StyleFramework/SF_RelayClient.lua` and
`server/StyleFramework/SF_RelayServer.lua` (`tests/test_relay_enhancements.lua`, `tests/test_grip_relay.lua`). The
[core table](api.md#the-core) describes the rest.

`preview.png` and `poster.png` are still the template's images, and must be replaced with our own art before any
release. `poster.png` is also 512x512, where our mods use 256x256.

## Testing

- Everything at once, in game: `SFDevKit.testAll()` runs every powers mod's in-game tests one after another
  (Awakened's `AWKTest`, then Photon Sword's `PSTest` without the A-Life duels, which run on their own with
  `PSTest.run("duel")`), spawning before each one NPC of every loaded NPC mod that has none within 7 tiles
  (`SFDevKit.spawnKind`: a friendly A-Life NPC, a Bandits companion, an Echoes of Humanity civilian, a Knoxbound
  survivor), so the NPC tests run; a mod that isn't loaded or refuses is said once and its tests skip.
  `SFTest.spawns()` checks the spawners alone. `SFTest.poses()` checks poses
  by hold (stock by default, a walk pose shown while you walk). `SFTest.mastery()` checks a mastery on the game's own
  Cooking skill (its level, its scales, the experience asked for) and a pose that opens at a level. `SFTest.guard()` checks the guard's block abilities: the framework's
  block stays out of the slots, is picked for the guard, and with a katana and the guard up blocks a crowbar blow from
  in front (and not from behind). `SFTest.bodies()` checks that a body the game hands out again (its pooled zombies,
  `resetForReuse`) drops what was kept on it (`SF.bodyToken`, `SF.sameBody`). Then it runs each mod's hand-testing setup (spells and powers learned, tainted
  water, sickness, a fever, lost health) and shows totals in a dialog and in `Zomboid/Lua/AllTests.log`. If the player dies, the dev kit writes
  `Zomboid/Lua/DeathReport.log`: the last damage by type, wounds, sickness, the attacker and who was near. A mod joins with
  `SFDevRuns[name] = { order, start, busy, counts, after }`. `SFDevKit.spawnNpc()` on its own spawns the NPC.
- Offline: `lua5.1 tests/offline.lua` (2363 checks, 0 failed at the time of writing: the loadout and slots, matching, validation, acceptance lists,
  selection and picks, attacks, the player's chain, the move library, the grip each move drives and guard poses, heavy chains and the per-click gate (with the game's ban flag stubbed), the relay,
  the Styles page's pickers (school, ability, block), the dodge and techniques,
  tags, layers, item skills and effects (with their multiplayer paths), the catalogue,
  a smoke test of the Styles page (its per-input sections, the school and ability pickers), the chain editor and its preview against stubbed UI classes, which shows its code runs but not that it looks
  right, combat (hit guards, NPC kinds, the catchers and the Bandits adapter), the NPC layer (ids, scans, weapons through
  A-Life's loadout, Bandits' brain and EoH's look-over, NPC-on-NPC blocks, reactions and their relay), the guard and its block abilities (the pick, the fallback, the framework's block,
  raising and lowering, the relay), and Photon Sword's style
  (from `../photon_sword`) on the framework: registration, acceptance of only the ignited blade,
  its chain and heavy chain, and no style for the inert hilt), and `luac5.1 -p` on changed Lua.
  All of it is modular now: `tests/offline.lua` is only the harness and loader. It loads the game stubs
  (`tests/stubs.lua`, with `dofile`), requires the core, then lists `tests/test_*.lua`, sorts the names and runs each
  file's returned `function(T)` with the shared `check`, `Player`, `Item`, `SF`, `Match`, the clock
  (`T.now`, `T.advanceClock`) and friends; a file that fails to load or raises counts as a failed check. So a new file
  needs no wiring. The numbered files `tests/test_00_core.lua` .. `tests/test_12_abilities.lua` are the old inline
  sections and sort first, in their old order (some hand objects on to the next through `T`); every other
  `tests/test_<feature>.lua` stands alone (e.g. `test_api_validate.lua` for `SF_StyleValidate.lua`,
  `test_api_selection.lua` for `SF_Selection.lua`, `test_shrine_aura.lua`, `test_fast_travel.lua`,
  `test_relay_enhancements.lua`). `tests/style_page_layout.lua` (the Styles page's
  widgets, headings and detail lines, pinned) is run from `test_style_page.lua`, not by the loader. The chain
  editor's traces are compared with `tests/chain_editor_golden.txt`; after an intended change,
  `SF_DUMP_GOLDEN=1 lua5.1 tests/offline.lua` prints every trace as `== <name>` blocks to rewrite it from.
  `lua5.1 tests/devkit_testall.lua` runs separately.
- `python3 -I tools/common/check_mods.py`.
- In game: `./deploy.sh`, then start with `-debug` and open the Lua console.
  - `SFTest.summonGuard()` (single player) checks that a shrine summon offer without a place moves no one and that
    the server's summon check refuses a request with no args or naming the sender.
  - `SFTest.run()` checks the game's registries and body location ids, the grips of real items, the dev kit's
    acceptance lists and the item scripts they name, the catalogue on the real inventory, a real player's loadout,
    the variables, and that the preview's 3D scene is there (and, with Style Framework - Preview loaded, that its
    Java reaches the scene's characters on this version of the game), and abilities with the dev kit's
    Dev: Spark (a projectile in the "Dev kit" group: slot, use, costs, cooldown, the aim held and not, the
    Styles tab's ability picker) and nearby NPCs as effect targets. `SFDevKit.spark()` puts Dev: Spark in slot 1 to try by
    hand; `SFDevKit.styles()` / `SFDevKit.abilities(slot)` open the Styles page / its picker. Results go to
    `~/Zomboid/mod_storage/StyleFramework/StyleFrameworkTests.log` (B42 `getModStorage()`; only if mod storage is
    unavailable or refuses the file, `~/Zomboid/Lua/StyleFrameworkTests.log`). Each run prints the path it used as
    `[SFTest] log: ...`.
  - `SFTest.enhancements()` uses the dev kit's `sfdev_track` / `sfdev_enh` and checks points, unlocking, equipping and
    unequipping on the player, and an ability's points and what an enhancement is worth, then puts the player's state back. `SFDevKit.enhancements()` prints each track's
    points, unlocked slots and equipped enhancements; `SFDevKit.grantProgression(trackId, amount)` adds points.
    `SFDevKit.progression()` opens the progress view.
  - `NPCProbe.run()` (the NPC probe, `dev/SF_NpcProbe.lua`) drives each NPC mod's damage path against you, with
    its blocking switch off and on; stand still in the open, away from zombies. `NPCProbe.list()`, `NPCProbe.spawn(kind)`.
    `NPCProbe.stuck(seconds, radius)` during a lock-up names the NPC mod whose NPCs play movement without getting
    anywhere: a `stuck_npc` line per NPC within `radius` tiles (default 20) after `seconds` (default 3), then
    `stuck_summary stuckByMod=alife:1/3,...`.
    `NPCProbe.health(radius)` logs a `health_npc` line per NPC within `radius` tiles (default 10): its body's
    health, its body damage (overall health, each wounded part and what's wrong), its mod's own record (A-Life's
    simulated and full health and injuries, Bandits' full health) and whether its kind heals its own way.
    `SFDevKit.npcAdapter("alife", false)` switches an NPC mod's adapter off (`echoes`, `alife`, `bandits`; `true`
    turns it back on): its patches call the mod straight through, to tell the mod's own bugs from Style
    Framework's. NPCs the mod built while it was on keep what it gave them.
  - The dev kit registers sample styles for each slot, all under the group Dev kit. Each prints and shows a halo
    note when it becomes active.
    - Both hands: `sf_dev_unarmed` (empty), `sf_dev_blade_both` (a sword, priority 1) and
      `sf_dev_blade_both_alt`.
    - Main hand: `sf_dev_blade_main` (a sword, priority 1), `sf_dev_blade_main_alt`, `sf_dev_baton`, and
      `sf_dev_main_empty`.
    - Off hand: `sf_dev_torch` (a flashlight) and `sf_dev_off_empty`. Anything else in the off hand gets the
      game's default behavior.
    - The sword styles list the katana and machete themselves. A block written as if from another mod adds the
      simple, scrap and plain swords to them with `SF.acceptItems`, and adds the nightstick to `sf_dev_baton`
      before that style registers. The baton style also lists an item that doesn't exist, so the log shows the warning.
  - `sf_dev_katana` (a katana in both hands, priority 2) has attacks: a three-cut chain and a heavy cut. Its moves
    are the AnimSet nodes in `dev/AnimSets/player/melee/2handed`, which extend the game's two-handed swing and name
    the game's bat and sledgehammer clips as stand-ins; `./deploy.sh` copies them in, `--release` leaves them out.
    Each counted swing prints `swing: <move>`. `SFDevKit.attacks()` prints the attacking style, the next move,
    heavy mode, endurance and fatigue.
  - `SFDevKit.give()` adds a katana, a nightstick and a flashlight. `SFDevKit.status()` prints each slot: what it
    holds, its candidates, its pick and its active style. `SFDevKit.choose("primary", "sf_dev_blade_main_alt")`
    picks a style for what the main hand holds. `SFDevKit.toggle(id)` and `SFDevKit.trace()` round it out.
  - Photon Sword's style: deploy `photon_sword` too (`../photon_sword/deploy.sh`), and in game
    `PSDevKit.give(getPlayer())` hands over an ignited sword in both hands. The Styles tab lists **Photon Sword**
    under it (Both hands); `SFDevKit.status()` shows `photonsword` active, swings run through the three cuts
    (`PhotonSword.styleTrace = true` prints each), and the Heavy attacks key switches to the heavy moves, which also
    cut. Extinguish the sword and the style steps aside for the game's own behavior.

