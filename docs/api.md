# Style Framework: API

Part of the [Style Framework](../README.md) docs.

## The core

All in `StyleFramework/Contents/mods/StyleFramework/42/media/lua/`:

| File | What |
|---|---|
| `shared/StyleFramework/SF_API.lua` | The public API (global `StyleFramework`, or `require "StyleFramework/SF_API"`): slots, the style registry, selection, player picks, the animation variables and change listeners. Its header documents every field. |
| `shared/StyleFramework/SF_Loadout.lua` | The loadout snapshot: hand items, the slots (which are live and what each holds), the grip (two-handed, one-handed, off-handed, empty-handed), worn items by body location id, aiming, sneaking, in a vehicle, and a signature that changes with any of them. |
| `shared/StyleFramework/SF_Match.lua` | Compiles a style's `item` spec and its declarative `match`, and refuses unknown fields when the style registers. |
| `client/StyleFramework/SF_Selector.lua` | Keeps each local player's slots current: polls the loadout signature every 6 player updates, and re-checks at once on the game's equip and clothing events (which don't fire for every change, hence the poll). |
| `client/StyleFramework/SF_StylePage.lua` | The Styles page: a section per input (Attack, Guard, Sneak, Rest, SF HK 1..3), each with its ability and animation chain; the school on a focus, and the ability picker (the old Abilities tab) as a sub-view. Built only on the public API. |
| `client/StyleFramework/SF_InfoTab.lua` | Adds the page as a Styles tab of each local player's character window, opens it with the Open Styles key, and redirects SF.toggleAbilities / SF.openAbilitiesTab into the page's ability picker. |
| `client/StyleFramework/SF_Options.lua` | Mod options (Options > Mods > Style Framework): the Open Styles key, K by default, the Heavy attacks on/off key, Caps Lock by default, and Continuous heavy attacks, off by default; the three ability keys (`,` `.` `/`) and Open Abilities (unbound). |
| `shared/StyleFramework/SF_Attacks.lua` | [Attacks](attacks.md#attacks): the combo chain, heavy attacks and their costs, keeping `SFMove` current. |
| `shared/StyleFramework/SF_Relay.lua`, `client/StyleFramework/SF_RelayClient.lua`, `server/StyleFramework/SF_RelayServer.lua` | The [multiplayer relay](abilities.md#multiplayer-relay): other players' styles and moves. |
| `shared/StyleFramework/SF_Layers.lua` | [Tags and layers](attacks.md#tags-and-layers): marks on single items, and layers that add to an item on top of its style. |
| `shared/StyleFramework/SF_Effects.lua` | [Effects](attacks.md#effects): what a style or layer does to the world, run on the server and shown on every client. |
| `shared/StyleFramework/SF_Environment.lua` | [Breaking the environment](attacks.md#breaking-the-environment): a strike that breaks doors, windows, walls, furniture and vegetation by the caller's own rules. |
| `client/StyleFramework/SF_SandboxSections.lua` | [Sandbox sections](attacks.md#sandbox-sections): titled sections on a mod's sandbox page. |
| `shared/StyleFramework/SF_Guard.lua` | [Guard](combat.md#guard): the player's raised guard, held with the Guard key. |
| `shared/StyleFramework/SF_Block.lua` | [Block abilities](combat.md#block-abilities): what a raised guard does, the player's pick, and the framework's own block. |
| `shared/StyleFramework/SF_Dodge.lua`, `client/StyleFramework/SF_DodgeInput.lua` | [Dodge](combat.md#dodge): the leap away on the Dodge key while aiming, its clips' variables, and the relay. |
| `shared/StyleFramework/SF_Techniques.lua` | [Techniques](combat.md#techniques): abilities that play a move chain, and their effect on the moves' hits. |
| `shared/StyleFramework/SF_Moves.lua` | [Chains of your own](attacks.md#chains-of-your-own) and [Guard](combat.md#guard): the move library, the player's chain. |
| `shared/StyleFramework/SF_Poses.lua` | [Poses](combat.md#poses): guard, rest, sneak, walk, sneak walk and aim poses, picked by what's in both hands. |
| `shared/StyleFramework/SF_Grip.lua` | The chain drives the grip: the weapon moves to the next move's hands between swings, and the pose shown now (`SFGuardPose`, `SFWalkPose`, ...). |
| `shared/StyleFramework/SF_GuardLibrary.lua` | The game's own stances, idles and walks as poses of every kind (written by `tools/gen_move_library.py`). |
| `shared/StyleFramework/SF_Combat.lua` | [Combat](combat.md#combat): hit guards that stop or soften any hit, and NPC kinds. |
| `shared/StyleFramework/SF_Npcs.lua` | [NPCs](combat.md#npcs): other mods' NPCs for a mod built on the framework: ids, scans, fighting, weapons they carry, reactions. |
| `shared/StyleFramework/SF_NpcMods.lua` | [NPCs](combat.md#npcs): the NPC mods the framework knows (loads `SF_NpcEchoes.lua`, `SF_NpcALife.lua`, `SF_NpcBandits.lua`; Knoxbound here). |
| `shared/StyleFramework/SF_Abilities.lua` | [Abilities](abilities.md#abilities): what players use on a key, from any mod, its costs in resources, cooldowns, the shared slots, and [per-item bound ability slots](abilities.md#per-item-bound-ability-slots). |
| `client/StyleFramework/SF_AbilityInput.lua` | [Abilities](abilities.md#abilities): the slot keys and the notice of a new ability. The picker itself is in the Styles page (`SF_StylePage.lua`). |
| `client/StyleFramework/SF_AttackInput.lua` | Wires attacks and layers to the game: every player update, the game's swing and hit events, and the Heavy attacks key. |
| `shared/StyleFramework/SF_Rituals.lua`, `client/StyleFramework/SF_RitualUI.lua` | [Rituals](../README.md#rituals): ritual sites players build, the rituals performed there (offerings, cooldowns), timed boons counted in ability stats, and lasting zones; the ritual window. |
| `shared/Translate/EN/UI.json` | The window's text. |
| `SF_StyleValidate.lua`, `SF_Selection.lua`, `SF_AbilityUse.lua`, `SF_ItemAbilities.lua`, `SF_SavedChains.lua`, `SF_NpcReactions.lua`, `SF_NpcALifeHealth.lua`, `SF_Statuses.lua`, `SF_Summon.lua`, `SF_ShrineAura.lua`, `SF_FastTravelNet.lua`, `SF_EnvironmentBreak.lua` (shared); `SF_StyleView.lua`, `SF_StylePage*.lua`, `SF_AbilityPicker.lua`, `SF_ChainEditor*.lua` (client) | Parts split out of the files above, each required by its parent; mods keep using the parent's `SF.*` names. One line each in [Layout](testing.md#layout). |

### Registering a style

```lua
local SF = require "StyleFramework/SF_API"

SF.registerStyle{
    id = "awk_fire_staff",                 -- unique; prefix it with your mod's
    slot = "both",                         -- "primary", "secondary" or "both"
    items = { "Awakened.FireStaff", "Awakened.OakStaff" }, -- required: the acceptance filter, full types or "empty"
    match = { aiming = true },             -- optional: more conditions on the whole loadout
    matches = function(character, loadout, item) return true end, -- optional; with match, both must hold
    name = "UI_AWK_Style_FireStaff",       -- translation key (or plain text)
    group = "UI_AWK_Group_Magic",          -- optional label shown with the name
    description = "UI_AWK_Style_FireStaff_Desc", -- optional; shown in the style window
    priority = 10,                         -- the default among the slot's fitting styles; higher wins
    known = function(character) return true end, -- optional; false keeps it out (learning, later)
    onActivate = function(character, slot, item, loadout) end,
    onDeactivate = function(character, slot) end,
}
```

Every style has an **acceptance filter**, `items`: the full types it's for (`"Base.Katana"`), or `"empty"` for an
empty hand. It's explicit on purpose: a style fits exactly the items listed, nothing is matched by tag or category,
and the style window lists the style under each of them. There are no catch-all styles ("anything in the off
hand"): an item no style accepts gets the game's default behavior.

Other mods add their items to any style with **`SF.acceptItems(styleId, items)`** ("my new sword uses Kenjutsu"),
from their own Lua. It works before the style registers too (the items wait for it), so load order doesn't matter,
and players are re-resolved at once. A type no item script has (a typo, or a mod that isn't loaded) is warned about
once when the game starts, and matches nothing.

```lua
-- In a mod that depends on Style Framework and adds a sword:
StyleFramework.acceptItems("mymartial_kenjutsu_2h", { "MySwords.Nodachi" })
```

`match` adds conditions beyond the item: one clause, or a list of clauses of which any may hold. A clause can name
`primary`, `secondary`, `either` (either hand) and `worn` item specs (a worn spec can add a `location`), and the
booleans `aiming`, `sneaking`, `inVehicle` and the grip. Every field it names must hold. The grip:

| | holds when |
|---|---|
| `twoHanded` | the same item is in both hands |
| `oneHanded` | something is in the main hand and nothing in the off hand |
| `offHanded` | an item of its own is in the off hand: a torch or a second weapon beside the main hand, or the off hand alone |
| `emptyHanded` | nothing is in either hand |

An item spec in `match` can name `types` (full types), `tags` and `categories` (weapon categories), each matching
if any listed id does, plus `ranged`, a `test(item)` function, and `empty`. These are conditions only, such as "an
amulet worn" or "a shield in the other hand"; which items a style is for is always its `items`. Tags, categories
and body locations are the game's `namespace:path` ids (`base:crowbar`, `base:longblade`, `base:neck`).

A misspelt field is an error when the style registers, and an unknown tag or category is warned about once and
matches nothing. Other fields on the definition (`actions`, `resources`, `learn`, ...) are kept on the style for the
layers still to come.

### Selection

For each local player and live slot, the candidates are the slot's styles that the player hasn't disabled, that are
`known`, and that fit (the slot's item is in `items`, then `match` and `matches`). The player's pick for the item in
that slot wins (`SF.choose`); with none, the highest priority, then the earliest registered. A slot with no
candidate has no style, and the game's own behavior runs for it. On a change, every outgoing style's `onDeactivate`
runs first (so `both` giving way is cleared before the single hands take over, and the other way round), then the
variables change, then every incoming style's `onActivate`, then the `onStyleChanged` listeners, once per slot that
changed. A style function that errors is reported once and counts as "no", so one broken style can't stop the
others.

Picks and disabled styles persist in the player's modData (`StyleFramework`: `picks[slot][fullType or "empty"]`
and `disabled`). Picks of styles not loaded right now are kept, so removing a mod for a while doesn't lose them.
Version 1's single list of recent choices is dropped on load.

| Call | |
|---|---|
| `SF.SLOTS`, `SF.registerStyle(def)`, `SF.getStyle(id)`, `SF.getStyles([slot])` | the slots and the registry |
| `SF.acceptItems(id, items)`, `SF.getAcceptedItems(id)`, `SF.accepts(id, item)` | a style's acceptance filter: add to it (from any mod, before or after the style registers), read it, test an item, a full type or an empty hand |
| `SF.getLoadout(character)` | a fresh loadout snapshot (`loadout.slots[slot]` is `{ live, item }`) |
| `SF.getCandidates(character, slot[, loadout])`, `SF.pick(character, slot[, loadout])` | a slot's fitting styles, best first, and the one the selector would pick |
| `SF.getActiveStyle(character, slot)`, `SF.getActiveStyles(character)` | the active styles (local players only for now) |
| `SF.choose(character, slot, id[, item])`, `SF.forget(character, slot[, item])`, `SF.getPick(character, slot[, item])` | the player's pick for an item in a slot; `item` is an item, a full type or `"empty"`, and omitted means what the slot holds now |
| `SF.setEnabled(character, id, on)`, `SF.isEnabled(character, id)` | disabled styles are never picked |
| `SF.itemKey(item)` | the key picks are stored under: the full type, or `"empty"` |
| `SF.describe(character[, loadout])` | each slot (`live`, `item`, `active`) with its styles' state (`known`, `fits`, `enabled`, `active`, `picked`) |
| `SF.catalogue(character[, loadout])` | everything the character carries that can be held (bags included) and empty hands, each with its grips and their styles' state, for a style window organised by item; see its comment in `SF_API.lua` |
| `SF.gripsFor(item)` | the slots an item can be held in, from the game's own equip rules: clothing and edible food aren't held, an item requiring both hands only in both, a two-handed weapon in either hand or both, anything else in either hand. A mod whose items the game treats differently may replace it (wrapping the previous one) |
| `SF.refresh(character)` | re-resolve now, after something a style's `known` or `matches` reads has changed |
| `SF.onStyleChanged(fn(character, slot, new, old, loadout))` | listen for changes |

## The style window

A **Styles** tab in the character window, after the game's own tabs. Like any tab it can be dragged out into a
window of its own, and the page widens its window to fit every tab. The Open Styles key (Options > Mods > Style
Framework, K by default; the game also binds K to Display FPS) opens it.

The page shows what the player's swings do now, and what they can change:

```
Main hand: Katana   Off hand: empty
Fighting with: One-handed blade (Main hand)
Chain: yours, for every melee weapon
  1  Side swing (Two-handed)            Both hands   next
  2  Overhead (One-handed)              Main hand
  3  cut1 (Photon Sword)                Both hands
  4  Spear lunge (Spear)                Both hands
  Heavy: slam > cleave
Guard: Katana
  Center block                          Both hands   Your pick
At rest: Katana
  Sword at rest                         Main hand    Default
Sneaking: Katana
  Sword low, sneaking                   Main hand    Default
School (on a focus)
  Fire                                  Chosen
```

- At the top: what each live slot holds, and the styles in use, or "no style (as in the base game)".
- **Chain:** the player's chain (see [Chains of your own](attacks.md#chains-of-your-own)), used for every melee weapon; or,
  without one, the held style's combo; or none, the game's own swing. Each step shows its grip, the hands the
  weapon moves to before that swing, and the step the next swing plays is marked. The held weapon's heavy moves
  follow (its style's, whichever grip the chain has it in: `SF.heavyStyle`). **Chain...** opens the editor;
  **Default** makes the chain the held item's own swings (`SF.defaultChain`: the combo of the style that takes
  it, repeated to four, else the game's swings for its kind, `SF.DEFAULT_CHAINS`).
- **Guard, Sneak, Aiming, Resting, Walking, Sneak walking:** the pose for what's in both hands (see
  [Poses](combat.md#poses)): the player's pick, its style's default, or **Stock**, the game's own. Each opens the editor
  on the poses that fit; **Default** there forgets the pick.
- **School:** shown only while the player holds an item a layer accepts (a focus): the layers they know for it.
  **Choose** makes one theirs, for every such item they hold, across the whole chain; **Clear** drops it.
- There's no list of styles: the styles the player knows give the defaults (chain, guard pose, rest grip, heavy)
  and their own moves to the editor. `SF.setEnabled` stays in the API for mods.
- Below the list: the selection's description and state, wrapped to the page, four lines at most.

The page re-reads what's held and chosen every 20 frames while it's shown, and rebuilds its rows only when
something changed, keeping the selection and the scroll. Names, groups and descriptions are translation keys or
plain text. Gamepad navigation (`ISPanelJoypad` on the Styles tab, sub-pickers, and chain editor) is implemented
following Build 42 conventions, but remains untested on hardware until someone with a gamepad reports back. (Per-item
style picks, `SF.choose`, stay in the API but aren't offered on the page: the chain is the player's.)

### Animation variables

The framework owns these, and only it sets them. Styles' AnimSets read them.

| Variable | |
|---|---|
| `SFActive` | true while any slot has a style |
| `SFPrimaryStyle` | the main-hand style's id, `""` with none |
| `SFSecondaryStyle` | the off-hand style's id, `""` with none |
| `SFBothStyle` | the both-hands style's id, `""` with none |

| `SFMove` | the move the attacking hand's style plays on its next (or current) swing, `""` with none (see [Attacks](attacks.md#attacks)) |
| `SFHeavy` | true while heavy attacks are on |
| `SFGuard` | true while the player holds their guard up (see [Guard](combat.md#guard)) |
| `SFGuardPose` | while guarding, the guard pose of the held item, `""` with none |
| `SFAimPose` | while aiming (not dodging), the aiming stance of the held melee weapon, `""` with none |
| `SFRestPose` | standing still, not aiming or guarding, the rest pose of what's held, `""` with none |
| `SFSneakPose` | the same while sneaking, its sneak pose |
| `SFWalkPose`, `SFSneakWalkPose` | the same while walking, and walking crouched |
| `SFWalkScale`, `SFSneakWalkScale` | the speed a walk pose plays at (set on the player's own game; 1 elsewhere) |
| `SFPrimaryLayer`, `SFSecondaryLayer`, `SFBothLayer` | the layer of the item in that slot, `""` with none (see [Tags and layers](attacks.md#tags-and-layers)) |

### Effects while a shrine is used

`SF.registerShrine` gives a shrine its actions; `SF.registerShrineRitual(shrineId, { start, stop })`, called from client
code, says what using it looks and sounds like. Both run on every client:

```lua
SF.registerShrineRitual("mymod_altar", {
    start = function(r) end,         -- an action has begun
    stop = function(r, outcome) end, -- "done", "failed" (it ran and was refused) or "cancelled"
})
```

`r` is the same table for both: `character`, `shrineId`, `actionId`, `x`, `y`, `z` (the shrine's middle), `seconds`, `mine`
(this client's own player), `progress` (0 to 1, kept up to date) and `state`, an empty table for the mod. An action with no
cast time gets both calls at once. `SF.shrineRitualOf(character)` gives the one they're at, or nil.

### Flashing lights

Flashes can cause seizures. `shared/StyleFramework/SF_Flash.lua` keeps every mod's together within
[MDN's advice](https://developer.mozilla.org/en-US/docs/Web/Accessibility/Guides/Seizure_disorders) (at most three a second,
none in saturated red, and a way to turn them off):

| | |
|---|---|
| `SF.mayFlash()` | ask before lighting up much of the view for a moment, and don't if it's false. At most one flash every 500 ms, for all mods together; those asked for at the same moment count as one |
| `SF.reducedFlashing()` | this player wants none: the "Reduce flashing" option, or the game's "Disable Lightning During Storms". Draw something steady instead |
| `SF.softRed(colour)` | the colour, paler if it's a saturated red |

In what you draw yourself: no alpha picked at random each frame, nothing that blinks or pulses more than three times a
second, and no more than five bright bands moving at once.

### Glowing lines, rings and lightning

`client/StyleFramework/SF_Glow.lua`, for drawing over the world from `OnPreUIDraw`. Everything goes inside `SF.glow(fn)`,
which adds it to what's behind it as light and puts the game's blending back, also after an error.

| | |
|---|---|
| `SF.glowPoint(x, y, z)` | a world point on screen: `x`, `y`, `zoom`, and the pixels a tile (`across`, `down`) and a floor (`up`) take |
| `SF.glowOffset(at, dx, dy, dz)` | a point tiles and floors away from one of those |
| `SF.glowLine(x1, y1, x2, y2, width, colour, alpha)` | a soft line between two points on screen |
| `SF.glowRing(at, radius, options)` | a ring round the point: `height`, `tip` and `towards` (tipped off the floor), `comets` and `turn` (bright heads running round), `body` (hidden behind whoever stands there), `colour`, `alpha`, `width`, `parts` |
| `SF.boltPath(from, to, { jag, forks })` | a jagged path between two world points; keep one for each bolt and fade it |
| `SF.glowBolt(path, { colour, alpha, width })` | draws it as lightning |
