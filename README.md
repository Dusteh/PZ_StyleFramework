# Style Framework

A standalone Build 42 framework for combat styles. It reads what a character holds and wears, picks the style
that fits, and drives that style's animations and actions. Other mods add styles to it.

| Mod | ID | Folder | What it is |
|---|---|---|---|
| Style Framework | `StyleFramework` | `StyleFramework/` | The framework itself. It requires no other mod. |

Patch mods for other mods' styles live in this repo next to the framework; the framework itself never depends on
them. Users so far: [Awakened](../awakened/README.md), a magic mod, and [Photon Sword](../photon_sword/README.md),
which requires the framework and registers its sword's style itself.

Status (2026-11-27): **in development**. Tested in game: the core, the style window with [hand
slots](#hand-slots), the attack chain and heavy attacks, and [abilities](docs/abilities.md#abilities) with their powers and channels
(through Awakened's 19 spells and Photon Sword's 13 powers, whose in-game suites pass under `SFDevKit.testAll()`).
Tested offline, to test in game: the player's own chains and grips, guard poses, layers and the School section,
`SF.strikeEnvironment` and the Guard key. Prepared for multiplayer but untested. `SF` is the Lua prefix.

Since then (to 2026-12-17), each with offline tests and an `SFTest` call:
[bisection](#bisection) (2026-12-13); masteries, a mod's own 0-10 skill, with a Power Level slider in the ability picker
(`docs/abilities.md`, Masteries; 2026-12-14); Build 42's animals as targets, with owned companions spared unless the
Abilities Can Hit Companion Animals sandbox option is on (`SF.isAnimal`, `SF.mayHitAnimal`; 2026-12-15); aiming and
effects across up to `SF.MAX_FLOOR_REACH` (3) floors (`SF.crossFloorAim`, `SF.validCrossFloorLanding`, a 3D
`SF.clearLine`, `SF.reachPoint`'s `gap`; 2026-12-15); corpse powers and per-cast channel holds; swings told from shoves
(`SF.registerSwing`); [paired hotbar slots](#paired-hotbar-slots); one button row in the ability picker, which the
right-click menu no longer opens; and kill and favourite-weapon credit for powers (`docs/combat.md`, Credit for powers;
2026-12-16).

## Contents

- This page: [Why a framework](#why-a-framework), [Goals](#goals), [Hand slots](#hand-slots),
  [Bisection](#bisection), [Rituals](#rituals), [Plan](#plan), [License](#license)
- [API](docs/api.md): [The core](docs/api.md#the-core), [Registering a style](docs/api.md#registering-a-style),
  [Selection](docs/api.md#selection), [The style window](docs/api.md#the-style-window),
  [Animation variables](docs/api.md#animation-variables)
- [Attacks](docs/attacks.md): [Attacks](docs/attacks.md#attacks), [Chains of your own](docs/attacks.md#chains-of-your-own),
  [Limits for now](docs/attacks.md#limits-for-now), [Tags and layers](docs/attacks.md#tags-and-layers),
  [Effects](docs/attacks.md#effects), [Breaking the environment](docs/attacks.md#breaking-the-environment),
  [Sandbox sections](docs/attacks.md#sandbox-sections)
- [Combat](docs/combat.md): [Guard](docs/combat.md#guard), [Block abilities](docs/combat.md#block-abilities),
  [Dodge](docs/combat.md#dodge), [Techniques](docs/combat.md#techniques), [Combat](docs/combat.md#combat),
  [NPCs](docs/combat.md#npcs)
- [Abilities](docs/abilities.md): [Abilities](docs/abilities.md#abilities),
  [Progression and enhancements](docs/abilities.md#progression-and-enhancements),
  [Multiplayer relay](docs/abilities.md#multiplayer-relay), [Known risks](docs/abilities.md#known-risks),
  [Photon Sword's style](docs/abilities.md#photon-swords-style)
- [Testing](docs/testing.md): [Layout](docs/testing.md#layout), [Testing](docs/testing.md#testing)

## Why a framework

Senator's martial arts mods have a great combat form selection system: you learn styles, pick the one you fight
with, and each style brings its own moves, animations, mastery and guard. But it's split across mods.
Martial Arts Core handles the unarmed styles and Martial Arms handles the weapon arts, and each has its own
registry, tab and rules. Each weapon art decides for itself whether it claims the weapon in your hands (its own
`canUse`). Much of the shared machinery uses closed lists keyed by each art's prefix. Building Photon Sword Forms
on top of it meant wrapping another art's `canUse` so the katana art would step aside, copying a whole UI page to
get a tab, and working around eight closed lists one at a time (Photon Sword Forms' docs, at photon_sword's tag `photonswordforms-v0.1.2`). Forms was discontinued on
2026-11-27: it couldn't run beside the current Photon Sword.

Style Framework keeps the experience and drops the split. It has one selector for everything a character can fight
with, and that selector is open to any mod.

**Independent of Senator's mods.** Style Framework doesn't require, load or wrap Senator's mods, and it doesn't use
their code or clips. It's written from scratch, and Senator's system is only the model for how picking a style
should feel. Its styles, animations and clips are its own or come from the mods that register with it.

## Goals

1. **One selector driven by the loadout, by hand slot.** On every equipment change (and on load, respawn and
   sync), the framework takes a *loadout* snapshot: the hand items, worn items by body location (gloves, rings,
   amulets, wraps, belts), and a few states styles care about (aiming, sneaking, in a vehicle). Whatever is held is
   in one of three hand slots: the main hand, the off hand, or both hands (see [Hand slots](#hand-slots)). Each live
   slot settles on its own active style.
2. **Declarative matching, code when needed.** A style belongs to a slot and names what that slot must hold (item
   type, tag, weapon category, or an empty hand), plus any conditions on the rest of the loadout (worn items, the
   other hand, aiming), or a `matches` function for anything else. Among a slot's fitting styles, the player's pick
   for that item wins; without one, priority picks the default.
3. **The player builds their own chain.** One chain per player (four moves by default, up to the **Moves per Chain** sandbox option), kept across weapons, with each
   move's grip deciding the hands the weapon is in for that swing; poses (guard, rest, sneak, walk, aim) per hold; one school for every
   focus. Styles give the defaults and their own moves, and each is enabled or disabled in the style window. A
   disabled style, or no fitting style at all, leaves that hand to the game's own behavior. (Per-item style picks,
   from the first version, stay in the API but the window no longer offers them: the user found the chain worked
   better as the player's own.)
4. **No closed lists.** Every registry (styles, moves, actions, item matchers, UI tabs, settings) is open.
   Registering a style is one call, and nothing is keyed by a hard-coded prefix.
5. **Styles bring animations; the framework owns the switches.** The framework sets a small, fixed set of
   animation variables: each slot's active style, and (with actions) its move, blocking and casting flags. A style's
   AnimSets key on those variables. Two styles therefore never fight over variables, and a style doesn't need to
   wrap another style to take over.
6. **Actions, not just attacks.** Besides the player's chain of attacks, there are abilities on keys (spells,
   techniques), the guard's block abilities, and a dodge. Each names its input (a slot's key, the Guard key, the
   dodge key), its cost (endurance, or a resource a mod defines) and its effect; techniques also play a chain of
   moves. The framework provides input routing, timing, cooldowns and the multiplayer relay, so a mod only describes
   what's different about it. No stances as a mode: switching what a player swings would fight their own chain
   (decided 2026-11-27).
7. **Optional progression.** Learning (books, trainers, starting traits) and mastery are framework features a style
   can turn on. A style that doesn't want them just works whenever its loadout fits.
8. **Safe to build on.** The public API (`SF_API.lua`) stays backward compatible once released. Styles from
   other mods keep working across framework updates.

## Hand slots

Everything a character holds is in one of three **hand slots**, and every style belongs to one of them:

| Slot | Live when | Holds |
|---|---|---|
| `both` | one item fills both hands, or both hands are empty | that item, or nothing (unarmed) |
| `primary` (main hand) | `both` isn't live | an item, or nothing |
| `secondary` (off hand) | `both` isn't live | an item, or nothing |

Either `both` is live, or `primary` and `secondary` are. Each live slot has its **own active style** and its own
animation variable, so a sword style in the main hand and a torch style in the off hand run at the same time. An
empty hand is a slot like any other: an off-hand unarmed style can run beside a torch, and both hands empty is
`both` empty, for full unarmed styles.

Which style is active in a slot is decided by priority (and `SF.choose`'s per-item picks, kept in the API for
mods). The player's chain moves the weapon between slots as its moves need (see
[Chains of your own](docs/attacks.md#chains-of-your-own)).

### Paired hotbar slots

An item on the hotbar can be paired with another the player carries (its context menu, on the hotbar or in the
inventory: **Pair in hand with**). Its hotbar key then puts both in hand, the hotbar item in the main hand and its
partner in the other, and pressed again with both in hand puts both away. The slot shows the partner's icon in its
corner. Neither item may require both hands; a two-handed weapon that can be held in one (the Staff) is fine.
`SF.setHotbarPair`, `SF.hotbarPartner`, `SF.equipPair` (`client/.../SF_HotbarPairs.lua`); in game
`SFTest.hotbarPair()`.

## Bisection

An open registry of weapons that can cut zombies apart (`shared/StyleFramework/SF_Bisection.lua`, 2026-12-13; its
header is the API). Photon Sword's ignited blade is the first user (its `PS_Style.lua`).

```lua
SF.registerBisection{
    id = "mymod_bisect",
    items = { "MyMod.Blade" },   -- explicit full types, or matches = function(attacker, target, weapon, damage)
    chance = 0.35,               -- base chance on a qualifying hit
    crawlChance = 0.65,          -- the upper half survives and crawls
    cauterize = true,            -- seared stump with an ember glow (glowColor), or a bloody one
    minDamage = 0.3,
    moveCuts = { cut1 = { cut = "arm", chanceMult = 1.4 }, cleave = { cut = "waist", chanceMult = 2 } },
}
```

- **Cuts.** A qualifying hit (`OnWeaponHitCharacter`) picks its cut from the player's current move (`SFMove`, by
  `moveCuts`, keyed by the full or short move name): `waist` (the default), `arm`, `leg`, `head` or `none`.
  `SF.bisect(zombie, opts)` halves at the waist: the upper half lives on as a crawler at the crawl chance, and the lower
  half is a corpse of its own in the zombie's own lower clothing, toppling. `SF.severLimb(zombie, cut, opts)` takes an
  arm or a leg, and `SF.decapitate(zombie, opts)` the head, which may stay alive on the ground, snapping, until finished.
  The stumps and masks are worn items on the framework's own body locations (`StyleFramework:BisectMask`,
  `...ArmL/ArmR/LegL/LegR`, in `media/registries.lua`). Also `SF.unregisterBisection`, `SF.bisectionFor`,
  `SF.isBisected`.
- **Sandbox options:** Bisection Chance Multiplier (1, 0 turns it off), Bisected Crawler Survival Chance (65%), Living
  Severed Head Chance (25%), and Allow Lethal Bisection on NPCs (on; an NPC never survives as a crawler or a head).
- **Zombie Dismemberment** (another Workshop mod) isn't needed: when it's loaded, the cuts keep its limb data in step,
  and its dismembering leaves living heads and severed lower halves alone.
- Server-validated through the effects (`SF_Effects.lua`); prepared for multiplayer but untested. Offline:
  `tests/test_bisection.lua`; in game `SFTest.bisect()`, and `SFTest.spawnBisect()` for a halved zombie in front of you.

## Rituals

Rituals (`shared/StyleFramework/SF_Rituals.lua`, 2026-12-17; its header is the API; the window is
`client/StyleFramework/SF_RitualUI.lua`): the player builds a **ritual site** in the world (a magic circle, a small
shrine: each mod's own buildable), then uses it with E or right-click, and picks a ritual from those the site takes and
the player knows. A ritual costs **offerings** from the inventory (bags too, never what's held or worn), and the site is
used up. What it gives is a **boon**, a timed benefit on the performer, or a **world action**, the mod's own `perform`
(a lasting zone, a banishing, anything).

```lua
SF.registerRitualSite("mymod_circle", { name = "UI_MyMod_Circle", spritePrefix = "mymod_circle_01_" })
MyModCircle = { OnCreate = SF.ritualSiteOnCreate("mymod_circle") } -- the entity script's SpriteConfig OnCreate
SF.registerBoon("mymod_attuned", { name = "UI_MyMod_Attuned", stats = { cost = -25, power = 15 },
    masteries = { "mymod_magic" } })
SF.registerRitual("mymod_attunement", {
    sites = "mymod_circle", name = "UI_MyMod_Attunement", description = "UI_MyMod_Attunement_Desc",
    known = function(character) return SF.hasMastery("mymod_magic", 2) end,
    offerings = { { type = "Base.Candle", count = 3 }, { tag = "base:sharpknife", keep = true } },
    castSeconds = 10, cooldownHours = 24,
    boon = { id = "mymod_attuned", hours = 6 },
})
```

- **Sites** are recognized by their tiles, or by the tag their buildable's `OnCreate` puts on the object
  (`SF.ritualSiteOnCreate`, which also keeps the square walkable). `consumed = false` makes a site that lasts; a
  ritual's `consumeSite` overrides it.
- **Multi-tile sites** (`tiles = 25` for a 5x5 circle) are one buildable the game places whole, its tiles linked by the
  game's sprite grid: usable from any tile, refused unless every tile is there, and used up whole. With
  `standInside = true` the performer walks into the middle (`SF.ritualSiteMiddle`), where `perform` and `show` get
  their x and y.
- **Rare rites at a shrine:** `SF.registerRitualSite(id, { shrine = "mymod_altar" })` makes rituals for an existing
  shrine (`SF.registerShrine`), never used up. Its window gains a Rare rites entry, listing them, once the player knows
  one; its own actions stay as they are.
- **The Mystic build category:** a buildable site's `CraftRecipe` can say `category = Mystic`; Style Framework
  names it in the Build menu (`IGUI_CraftingCategories_Mystic`), so every mod's ritual buildables share it.
- **Mastery XP and the map:** a boon's stat `"xp:<mastery id>"` (percent) scales that mastery's XP while it lasts
  (`+100` doubles it). `SF.revealMapAround(character, x, y, radius)`, where the world is kept, teaches the
  character's map the squares around a spot, as a read map does.
- **Boons** add their `stats` to `SF.getAbilityStat` and `SF.getTrackStat` while they last, beside the equipped
  enhancements: the framework applies `cost` and `cooldown` (percent), and each mod's own stats (`power`, `pierce`...)
  feel them with no change. `abilities`, `tracks` or `masteries` narrow one to those. `onApply`, `onTick` (each game
  minute) and `onRemove` are for anything else. They're kept on the character in game hours, so they run out while
  the player sleeps too. `SF.grantBoon` gives one outside rituals.
- **World actions**: `perform(character, ctx)` runs where the world is kept; returning `false, "UI_reason"` refuses
  the ritual, and nothing is consumed. `SF.addRitualZone{ kind, x, y, z, radius, hours }` leaves a lasting area, kept in
  global mod data; `"sf_sanctuary"` keeps zombies out, and `SF.registerRitualZoneKind` adds more. `show` runs on every
  client once it's done.
- **Sandbox options:** Ritual Cooldown Multiplier (1, 0: no cooldowns), Ritual Boon Duration Multiplier (1, also
  zones), Rituals Use Up Their Site (on).
- Server-validated through the effect `sf:ritual`: the client only asks, and the server checks the site on that
  square, the range, knowledge, cooldown and offerings, takes them, runs it and tells the player's client their boons
  (the relay's `rituals` message, again on joining). Prepared for multiplayer but untested. Offline:
  `tests/test_rituals.lua`; in game `SFTest.rituals()`, and `SFTest.ritualSite()` for a test circle to try by hand.
- E opens whichever is nearer, a shrine or a built site; a shrine's own rites open from its window.

## Plan

1. ~~Vendor `tools/common/` from pz_modtools (`sync.py`), and add `deploy.sh`, `release.sh` and `AGENTS.md`.~~
2. ~~Core: loadout snapshot and equipment events, style registry and matching, active-style resolution and
   persistence, and the variable set.~~ Tested in game. The dev kit's clip moves to step 4.
3. ~~The style window: known styles, plus enable/disable and choice.~~ Tested in game. Gamepad navigation still to
   do.
   - ~~Hand slots: main hand, off hand and both hands, each with its own style and per-item picks.~~ Tested in
     game, with explicit acceptance lists and the item-first Styles tab.
4. Actions:
   - ~~Attacks: a combo chain and heavy attacks on the game's own swing (`SFMove`), with the dev katana.~~ Works
     in game: three cuts in a chain, and the heavy swing with heavy attacks on.
   - ~~The multiplayer relay for styles and moves.~~ Tested offline; untested in real multiplayer.
   - Chains of the player's own: one four-move chain per player from the move library (the game's 24 swings, and
     other mods' through `SF.registerMove`) and styles' own moves, built in the Styles page's chain editor, each
     move's grip moving the weapon between one hand and both (`SF_Grip.lua`), and poses per hold (`SF_Poses.lua`). Written
     and tested offline; to test in game. Then: moves of our own (clips on `tools/common/pzanim`, as
     photon_sword's `tools/anim/make_style_heavy.py`'s) added to the library.
   - Tags, layers (one per player, on any held item they accept, with on-hit hooks and layer variables) and
     effects, with their relay and the School section of the Styles page. Written and tested offline, with Awakened's Fire, Ice and Arcane; to test in
     game.
   - `SF.strikeEnvironment` (breaking doors, windows, walls, furniture and vegetation by the caller's rules), first
     used by Awakened's heavy Arcane Bolt and Photon Sword's heavy-swing cutting. Tested offline (its client side);
     to test in game.
   - Combat (hit guards, NPC kinds and the NPC mods' adapters) and the Guard key. Tested offline; the hit paths
     were verified in single player with the NPC probe; to test in game.
   - Revisit after player feedback: a heavy turned on while the weapon is in one hand moves it to both hands
     first, and a click within the quarter-second grip gap swings the game's own swing (counted as a chain
     step) instead of the heavy. Left as is for now (decided 2026-11-25).
   - ~~Abilities (three shared slots, endurance costs and cooldowns, the Abilities window), powers (areas, pushes,
     knockdowns, statuses, disarm, reach, sense) and channels, each with its relay.~~ Tested in game through
     Awakened's spells and Photon Sword's powers (2026-11-27); multiplayer untested.
   - Block abilities: the guard's (class `"block"`, used only with the Guard key, never slotted or listed), one
     picked per player, the framework's own block for any melee weapon, Photon Sword's deflect and parry and
     Awakened's Ward on it. Written and tested offline (2026-11-27); to test in game. The pick goes on the Styles
     page in its redesign.
   - ~~A dodge moved here from the discontinued Photon Sword Forms (our own three clips, left, right and back), on Z
     while aiming~~ (2026-11-27): written and tested offline, to test in game. Photon Sword's Z (its ignite toggle)
     steps aside while aiming so the dodge has the key.
   - ~~Techniques as abilities that play a chain of moves from the move library (their effect on the moves' hit): a
     press plays one cycle, holding (a channel) keeps the run up~~ (2026-11-27): written and tested offline, to test
     in game. Stances as actions are dropped: they'd clash with the player's own chain.
   - Later: multi-step guard/rest/sneak chains (the poses grow from one step into sequences).
5. Progression (learning, mastery) as opt-in features.
6. Prove the API with Awakened's first school, and fix anything in the framework it shows to be missing.
7. Photon Sword's style (now in Photon Sword): ~~the style with its attack chain~~ (written, tested offline; to
   test in game), ~~its cutting on the heavy strike~~, ~~its guard and deflect through the Guard key and hit
   guards~~, now its block ability (deflect, and a parry of any melee weapon).
8. Art, Workshop pages, and a first release.

## License

MIT. Developed with Claude Code (Anthropic).
