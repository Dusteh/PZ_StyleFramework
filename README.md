# Style Framework

A standalone Build 42 framework for combat styles. It reads what a character holds and wears, picks the style
that fits, and drives that style's animations and actions. Other mods add styles to it.

| Mod | ID | Folder | What it is |
|---|---|---|---|
| Style Framework | `StyleFramework` | `StyleFramework/` | The framework itself. It requires no other mod. |
| *(planned)* Style Framework - Photon Sword | `StyleFrameworkPhotonSword` | `StyleFrameworkPhotonSword/` | A patch mod: Photon Sword's styles on the framework. Requires Style Framework and Photon Sword; incompatible with Photon Sword Forms. |

Patch mods for other mods live in this repo next to the framework, the way `photon_sword` keeps its patches. The
framework itself never depends on them. Users so far: [Awakened](../awakend/README.md), a magic mod.

Status: **planning**. `StyleFramework/` is an empty shell copied from the game's `Workshop/ModTemplate` (its
example maps removed, rearranged into the B42 layout). Nothing here runs yet. `SF` is the working Lua prefix.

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
   location, or two-handed grip, or by a `matches(player, loadout)` function for anything else. Ties are
   settled by priority first, then by the player's own choice.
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

## First shape of the API (to be settled while building)

```lua
StyleFramework.registerStyle{
    id = "awk_fire",                       -- unique; prefix it with your mod's
    name = "UI_AWK_Style_Fire",            -- translation key
    group = "UI_AWK_Group_Magic",          -- heading in the style window
    match = {                              -- any of these; or matches = function(player, loadout)
        primary = { tags = { "AwakenedFocus" } },
        worn = { location = "base:right_ringfinger", tags = { "AwakenedRing" } },
    },
    priority = 10,
    learn = { book = "Awakened.FireGrimoire" },   -- optional progression
    resources = { "awk_mana" },
    actions = { ... },                     -- see registerAction
    onActivate = function(player, loadout) end,
    onDeactivate = function(player) end,
}

StyleFramework.registerAction("awk_fire", {
    id = "fireball", input = "attack", anim = "AWK_CastForward",
    cost = { awk_mana = 15 }, cooldown = 2.0,
    perform = function(player, target) end,
})

StyleFramework.onStyleChanged(function(player, newStyle, oldStyle) end)
StyleFramework.getActiveStyle(player)
StyleFramework.getLoadout(player)
```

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

1. ~~Vendor `tools/common/` from pz_modtools (`sync.py`), and add `deploy.sh` and `release.sh`.~~ Done. Still to
   add: this repo's `AGENTS.md`.
2. Core: loadout snapshot and equipment events, style registry and matching, active-style resolution and
   persistence, and the variable set. A dev kit style that only logs and plays one clip.
3. The style window: known styles grouped by what they're used with, plus enable/disable and choice.
4. Actions: input routing, timing, cooldowns, resources, and the multiplayer relay.
5. Progression (learning, mastery) as opt-in features.
6. Prove the API with Awakened's first school, and fix anything in the framework it shows to be missing.
7. The Photon Sword patch.
8. Art, Workshop pages, and a first release.

## Layout

```
StyleFramework/                 Workshop folder: workshop.txt, preview.png, Contents/mods/StyleFramework/
modtools.conf                   the mods this repo builds (read by the scripts below)
deploy.sh                       copies the mods into ~/Zomboid/mods for testing (--release: without dev files)
release.sh                      checks and builds the Workshop copies into releases/ and ~/Zomboid/Workshop/
tools/common/                   vendored from pz_modtools by its sync.py: change it there, never here
LICENSE                         MIT
```

`preview.png` and `poster.png` are still the template's images, and must be replaced with our own art before any
release. `poster.png` is also 512x512, where our mods use 256x256.

## License

MIT. Developed with Claude Code (Anthropic).
