# Style Framework

A standalone Build 42 framework for combat styles. It reads what a character holds and wears, picks the style
that fits, and drives that style's animations and actions. Other mods add styles to it.

| Mod | ID | Folder | What it is |
|---|---|---|---|
| Style Framework | `StyleFramework` | `StyleFramework/` | The framework itself. It requires no other mod. |
| *(planned)* Style Framework - Photon Sword | `StyleFrameworkPhotonSword` | `StyleFrameworkPhotonSword/` | A patch mod: Photon Sword's styles on the framework. Requires Style Framework and Photon Sword; incompatible with Photon Sword Forms. |

Patch mods for other mods live in this repo next to the framework, the way `photon_sword` keeps its patches. The
framework itself never depends on them. Users so far: [Awakened](../awakend/README.md), a magic mod.

Status: **in development**. The core is written: the loadout, style registry and matching, the selector, player
choices and the animation variables (see [The core](#the-core)). It passes its offline tests but is **not yet
tested in game**. There's no style window or actions layer yet. `SF` is the Lua prefix.

## Why a framework

Senator's martial arts mods have a great combat form selection system: you learn styles, pick the one you fight
with, and each style brings its own moves, animations, mastery and guard. But it's split across mods.
Martial Arts Core handles the unarmed styles and Martial Arms handles the weapon arts, and each has its own
registry, tab and rules. Each weapon art decides for itself whether it claims the weapon in your hands (its own
`canUse`). Much of the shared machinery uses closed lists keyed by each art's prefix. Building Photon Sword Forms
on top of it meant wrapping another art's `canUse` so the katana art would step aside, copying a whole UI page to
get a tab, and working around eight closed lists one at a time (see `photon_sword/docs/PhotonSwordForms.md`).

Style Framework keeps the experience and drops the split. It has one selector for everything a character can fight
with, and that selector is open to any mod.

**Independent of Senator's mods.** Style Framework doesn't require, load or wrap Senator's mods, and it doesn't use
their code or clips. It's written from scratch, and Senator's system is only the model for how picking a style
should feel. Its styles, animations and clips are its own or come from the mods that register with it.

## Goals

1. **One selector driven by the loadout.** On every equipment change (and on load, respawn and sync), the
   framework takes a *loadout* snapshot: primary and secondary hand items, two-handed or not, and worn items by body
   location (gloves, rings, amulets, wraps, belts). It also records a few states styles care about: aiming, sneaking,
   in a vehicle. Every registered style is asked whether it fits that loadout. The framework then settles on one
   active style per player.
2. **Declarative matching, code when needed.** A style matches by item type, item tag, weapon category, body
   location, or two-handed grip, or by a `matches(player, loadout)` function for anything else. Among the styles
   that fit, the player's most recent choice wins; without one, priority picks the default.
3. **The player chooses.** When several styles fit what's in hand (say, two staff styles, or a spell school
   and a quarterstaff style for the same staff), the player picks one from a single style window. The window
   shows every style the player knows, grouped by what it's used with. Each style is enabled or disabled there.
   A disabled style, or no fitting style at all, falls back to the game's own combat.
4. **No closed lists.** Every registry (styles, moves, actions, item matchers, UI tabs, settings) is open.
   Registering a style is one call, and nothing is keyed by a hard-coded prefix.
5. **Styles bring animations; the framework owns the switches.** The framework sets a small, fixed set of
   animation variables: the active style's id, the current move, holding, blocking and casting flags. A style's
   AnimSets key on those variables. Two styles therefore never fight over variables, and a style doesn't need to
   wrap another style to take over.
6. **Actions, not just attacks.** A style defines actions: attacks and combos, blocks, dodges, and special
   actions such as a spell cast or a stance change. Each action names its input (attack, aim plus a key, a
   hotkey), its animation, its cost (stamina, or a resource the style defines), and its effect. The framework
   provides input routing, timing, cooldowns and the multiplayer relay, so a style only describes what's
   different about it.
7. **Optional progression.** Learning (books, trainers, starting traits) and mastery are framework features a style
   can turn on. A style that doesn't want them just works whenever its loadout fits.
8. **Safe to build on.** The public API (`SF_API.lua`) stays backward compatible once released. Styles from
   other mods keep working across framework updates.

## The core

All in `StyleFramework/Contents/mods/StyleFramework/42/media/lua/`:

| File | What |
|---|---|
| `shared/StyleFramework/SF_API.lua` | The public API (global `StyleFramework`, or `require "StyleFramework/SF_API"`): the style registry, selection, player choices, the animation variables and change listeners. Its header documents every field. |
| `shared/StyleFramework/SF_Loadout.lua` | The loadout snapshot: hand items, the grip (two-handed, one-handed, off-handed, empty-handed), worn items by body location id, aiming, sneaking, in a vehicle, and a signature that changes with any of them. |
| `shared/StyleFramework/SF_Match.lua` | Compiles a style's declarative `match` into a function, and refuses unknown fields when the style registers. |
| `client/StyleFramework/SF_Selector.lua` | Keeps each local player's style current: polls the loadout signature every 6 player updates, and re-checks at once on the game's equip and clothing events (which don't fire for every change, hence the poll). |

### Registering a style

```lua
local SF = require "StyleFramework/SF_API"

SF.registerStyle{
    id = "awk_fire",                       -- unique; prefix it with your mod's
    name = "UI_AWK_Style_Fire",            -- translation key (or plain text)
    group = "UI_AWK_Group_Magic",          -- heading in the style window (to come)
    match = {                              -- one clause, or a list of clauses of which any may hold
        primary = { tags = { "awakened:focus" } },
        worn = { location = "base:right_ringfinger", tags = { "awakened:ring" } },
    },
    matches = function(character, loadout) return true end, -- optional; with match, both must hold
    priority = 10,                         -- the default among fitting styles; higher wins
    known = function(character) return true end,            -- optional; false keeps it out (learning, later)
    onActivate = function(character, loadout) end,
    onDeactivate = function(character) end,
}
```

A clause can name `primary`, `secondary`, `either` (either hand) and `worn` item specs, and the booleans
`aiming`, `sneaking`, `inVehicle` and the grip. Every field it names must hold. The grip:

| | holds when |
|---|---|
| `twoHanded` | the same item is in both hands |
| `oneHanded` | something is in the main hand and nothing in the off hand |
| `offHanded` | an item of its own is in the off hand: a torch or a second weapon beside the main hand, or the off hand alone. With `primary` and `secondary` specs it matches dual wielding. |
| `emptyHanded` | nothing is in either hand |
 An item spec can name
`types` (full types), `tags` and `categories` (weapon categories), each matching if any listed id does, plus
`ranged` and a `test(item)` function; a worn spec can add a `location`. Tags, categories and body locations are the
game's `namespace:path` ids (`base:crowbar`, `base:longblade`, `base:right_ringfinger`). A mod's own tags are
registered with `ItemTag.register("mymod:focus")` in its `media/registries.lua`. A misspelt field is an error when
the style registers, and an unknown tag or category is warned about once and matches nothing. Other fields on the
definition (`actions`, `resources`, `learn`, ...) are kept on the style for the layers still to come.

### Selection

For each local player, the candidates are the registered styles that the player hasn't disabled, that are `known`,
and that fit the loadout. The player's most recent choice among them wins (`SF.choose`); with none, the highest
priority, then the earliest registered. With no candidate, no style is active and the game's own combat runs. On a
change, the old style's `onDeactivate` runs, then the variables change, then the new style's `onActivate`, then the
`onStyleChanged` listeners. A style function that errors is reported once and counts as "no", so one broken style
can't stop the others.

Choices persist in the player's modData (`StyleFramework`: `recent` choices, newest first, at most 32, and
`disabled` styles). Ids of styles not loaded right now are kept, so removing a mod for a while doesn't lose them.

| Call | |
|---|---|
| `SF.registerStyle(def)`, `SF.getStyle(id)`, `SF.getStyles()` | the registry |
| `SF.getLoadout(character)` | a fresh loadout snapshot |
| `SF.getCandidates(character[, loadout])`, `SF.pick(character[, loadout])` | the fitting styles, best first, and the one the selector would pick |
| `SF.getActiveStyle(character)` | the active style (local players only for now) |
| `SF.choose(character, id)`, `SF.setEnabled(character, id, on)`, `SF.isEnabled(character, id)` | the player's choices |
| `SF.refresh(character)` | re-resolve now, after something a style's `known` or `matches` reads has changed |
| `SF.onStyleChanged(fn(character, new, old, loadout))` | listen for changes |

### Animation variables

The framework owns these, and only it sets them. Styles' AnimSets read them.

| Variable | |
|---|---|
| `SFActive` | true while any style is active |
| `SFStyle` | the active style's id, `""` with none |
| `SFMove`, `SFHolding`, `SFBlocking`, `SFCasting` | reserved for the actions layer: set to `""` and false on player creation, so no condition reads an unset variable |

### Still to design: actions

```lua
StyleFramework.registerAction("awk_fire", {
    id = "fireball", input = "attack", anim = "AWK_CastForward",
    cost = { awk_mana = 15 }, cooldown = 2.0,
    perform = function(player, target) end,
})
```

### Limits for now

- Only local players get a style. Remote players and NPCs need the multiplayer relay (step 4), since animation
  variables aren't synced.
- The dev kit doesn't play a clip yet: proving an AnimSet keyed on `SFStyle` comes with the actions layer.

## Known risks

- B42 shares the player's melee, aim and block states with vanilla. The framework has to take over attacks only
  while a style is active, and leave vanilla combat untouched otherwise.
- AnimSets from several mods all load into the same states. A shared variable namespace and condition rules have
  to keep a style's nodes from outranking each other or vanilla's.
- Multiplayer: the server approves an action and relays it so other players see it. Until that's tested, it's
  "Prepared for multiplayer but untested."

## Photon Sword patch (planned)

`StyleFrameworkPhotonSword` will register Photon Sword's fighting styles with the framework: an ignited
`PhotonSword.PhotonSword` in both hands is the loadout, and the stance, guard and deflect are its actions. It
lets a lit photon sword have fighting styles without Senator's mods. Photon Sword Forms, the version built on
Senator's mods, stays in `photon_sword` unchanged.

The two are **incompatible**: each takes over the same sword, so a player runs one or the other. The patch's
`mod.info` says so with `incompatible=\PhotonSwordForms` (the game's `ChooseGameInfo` reads the field; what the
mod menu does with it is to be checked in game). Its Workshop page and Photon Sword Forms' page both name the other as incompatible.

## Plan

1. ~~Vendor `tools/common/` from pz_modtools (`sync.py`), and add `deploy.sh`, `release.sh` and `AGENTS.md`.~~
2. ~~Core: loadout snapshot and equipment events, style registry and matching, active-style resolution and
   persistence, and the variable set.~~ Written and tested offline; to test in game. The dev kit's clip moves to
   step 4.
3. The style window: known styles grouped by what they're used with, plus enable/disable and choice.
4. Actions: input routing, timing, cooldowns, resources, and the multiplayer relay.
5. Progression (learning, mastery) as opt-in features.
6. Prove the API with Awakened's first school, and fix anything in the framework it shows to be missing.
7. The Photon Sword patch.
8. Art, Workshop pages, and a first release.

## Layout

```
StyleFramework/                 Workshop folder: workshop.txt, preview.png, Contents/mods/StyleFramework/
dev/SF_DevKit.lua               sample styles and SFDevKit commands (dev only, deployed as client Lua)
dev/SF_DevKitTest.lua           SFTest.run(): in-game checks of what the offline tests stub
tests/offline.lua               offline tests of the core, with the game stubbed (lua5.1)
modtools.conf                   the mods this repo builds (read by the scripts below)
deploy.sh                       copies the mods into ~/Zomboid/mods for testing (--release: without dev files)
release.sh                      checks and builds the Workshop copies into releases/ and ~/Zomboid/Workshop/
tools/common/                   vendored from pz_modtools by its sync.py: change it there, never here
LICENSE                         MIT
```

`preview.png` and `poster.png` are still the template's images, and must be replaced with our own art before any
release. `poster.png` is also 512x512, where our mods use 256x256.

## Testing

- Offline: `lua5.1 tests/offline.lua` (69 checks), and `luac5.1 -p` on changed Lua.
- `python3 -I tools/common/check_mods.py`.
- In game: `./deploy.sh`, then start with `-debug` and open the Lua console.
  - `SFTest.run()` checks the game's registries and body location ids, a real player's loadout, and the variables.
    Results go to `~/Zomboid/Lua/StyleFrameworkTests.log`.
  - The dev kit registers sample styles: `sf_dev_unarmed` (empty hands), `sf_dev_ringed` (empty hands and a ring on
    the right ring finger, priority 5), `sf_dev_blade` (a long blade, priority 1), `sf_dev_blade_twohand` and
    `sf_dev_blade_onehand` (the same, in two hands or one), and `sf_dev_offhand` (anything of its own in the off hand,
    priority 2). Each prints and shows a halo note when it becomes active.
  - `SFDevKit.give()` adds a katana, a gold ring and a flashlight. `SFDevKit.status()` prints the loadout, candidates and active
    style. `SFDevKit.choose("sf_dev_blade_twohand")` shows a choice beating priority. `SFDevKit.toggle(id)` and
    `SFDevKit.trace()` round it out.

## License

MIT. Developed with Claude Code (Anthropic).
