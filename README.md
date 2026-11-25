# Style Framework

A standalone Build 42 framework for combat styles. It reads what a character holds and wears, picks the style
that fits, and drives that style's animations and actions. Other mods add styles to it.

| Mod | ID | Folder | What it is |
|---|---|---|---|
| Style Framework | `StyleFramework` | `StyleFramework/` | The framework itself. It requires no other mod. |
| Style Framework - Photon Sword | `StyleFrameworkPhotonSword` | `StyleFrameworkPhotonSword/` | A patch mod: Photon Sword's style on the framework — an ignited blade in both hands, a three-cut chain and a heavy cut. Requires Style Framework and Photon Sword; incompatible with Photon Sword Forms. |

Patch mods for other mods live in this repo next to the framework, the way `photon_sword` keeps its patches. The
framework itself never depends on them. Users so far: [Awakened](../awakened/README.md), a magic mod.

Status: **in development**. The core and the style window worked in game with one active style per player. They
are now reworked around [hand slots](#hand-slots) (main hand, off hand, both hands, each with its own style and
per-item picks), which passes the offline tests but is **not yet tested in game**. There's no actions layer yet.
`SF` is the Lua prefix.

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

1. **One selector driven by the loadout, by hand slot.** On every equipment change (and on load, respawn and
   sync), the framework takes a *loadout* snapshot: the hand items, worn items by body location (gloves, rings,
   amulets, wraps, belts), and a few states styles care about (aiming, sneaking, in a vehicle). Whatever is held is
   in one of three hand slots: the main hand, the off hand, or both hands (see [Hand slots](#hand-slots)). Each live
   slot settles on its own active style.
2. **Declarative matching, code when needed.** A style belongs to a slot and names what that slot must hold (item
   type, tag, weapon category, or an empty hand), plus any conditions on the rest of the loadout (worn items, the
   other hand, aiming), or a `matches` function for anything else. Among a slot's fitting styles, the player's pick
   for that item wins; without one, priority picks the default.
3. **The player chooses, per item and slot.** When several styles fit (say, two staff styles, or a spell school and
   a quarterstaff style for the same staff in both hands), the player picks one for that item held that way, from a
   single style window organised by slot. Each style is enabled or disabled there. A disabled style, or no fitting
   style at all, leaves that hand to the game's own behavior.
4. **No closed lists.** Every registry (styles, moves, actions, item matchers, UI tabs, settings) is open.
   Registering a style is one call, and nothing is keyed by a hard-coded prefix.
5. **Styles bring animations; the framework owns the switches.** The framework sets a small, fixed set of
   animation variables: each slot's active style, and (with actions) its move, blocking and casting flags. A style's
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

The player's **picks are per item, per slot**: "katana in the main hand uses style A; katana in both hands uses
style B". With no pick for what a slot holds, priority decides.

## The core

All in `StyleFramework/Contents/mods/StyleFramework/42/media/lua/`:

| File | What |
|---|---|
| `shared/StyleFramework/SF_API.lua` | The public API (global `StyleFramework`, or `require "StyleFramework/SF_API"`): slots, the style registry, selection, player picks, the animation variables and change listeners. Its header documents every field. |
| `shared/StyleFramework/SF_Loadout.lua` | The loadout snapshot: hand items, the slots (which are live and what each holds), the grip (two-handed, one-handed, off-handed, empty-handed), worn items by body location id, aiming, sneaking, in a vehicle, and a signature that changes with any of them. |
| `shared/StyleFramework/SF_Match.lua` | Compiles a style's `item` spec and its declarative `match`, and refuses unknown fields when the style registers. |
| `client/StyleFramework/SF_Selector.lua` | Keeps each local player's slots current: polls the loadout signature every 6 player updates, and re-checks at once on the game's equip and clothing events (which don't fire for every change, hence the poll). |
| `client/StyleFramework/SF_StylePage.lua` | The Styles page: everything the player carries that can be held, each with its grips and the styles they know for it, with Enable / Disable. Built only on the public API. |
| `client/StyleFramework/SF_InfoTab.lua` | Adds the page as a Styles tab of each local player's character window, and opens it with the Open Styles key. |
| `client/StyleFramework/SF_Options.lua` | Mod options (Options > Mods > Style Framework): the Open Styles key, unbound by default, the Heavy attacks on/off key, Caps Lock by default, and Continuous heavy attacks, off by default. |
| `shared/StyleFramework/SF_Attacks.lua` | [Attacks](#attacks): the combo chain, heavy attacks and their costs, keeping `SFMove` current. |
| `shared/StyleFramework/SF_Relay.lua`, `client/StyleFramework/SF_RelayClient.lua`, `server/StyleFramework/SF_RelayServer.lua` | The [multiplayer relay](#multiplayer-relay): other players' styles and moves. |
| `shared/StyleFramework/SF_Layers.lua` | [Tags and layers](#tags-and-layers): marks on single items, and layers that add to an item on top of its style. |
| `shared/StyleFramework/SF_Effects.lua` | [Effects](#effects): what a style or layer does to the world, run on the server and shown on every client. |
| `client/StyleFramework/SF_AttackInput.lua` | Wires attacks and layers to the game: every player update, the game's swing and hit events, and the Heavy attacks key. |
| `shared/Translate/EN/UI.json` | The window's text. |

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
Framework, unbound by default) opens it.

The menu is organised **by item**, from what the player carries and the styles they've learned:

```
Main hand: Katana   Off hand: empty
Fighting with: One-handed blade (Main hand)
- Katana                              in hand: Main hand
    Main hand
      One-handed blade                Active
      One-handed blade (alt)
    Both hands
      Two-handed blade                Your pick
    Off hand
      No style learned: as in the base game
+ Empty hands
+ Flashlight
+ Nightstick
```

- At the top: what each live slot holds, and the styles in use, or "no style (as in the base game)".
- The list: every item type the player carries that can be held (bags included), plus **Empty hands**. Under each
  item are the ways it can be held (Main hand, Off hand, Both hands), and under each of those the styles the player
  knows (`known`) for it, with their `group` beside the name; a grip with none says it works as in the base game.
  Items in hand come first and start expanded; the rest follow by name, collapsed. Clicking an item expands or
  collapses it.
- Nothing is listed by hand: the ways an item can be held come from the item itself (`SF.gripsFor`, below), so
  items from any mod show up, and its styles are the ones whose acceptance filter lists it.
- Each style's state is on the right: **Active**, **Your pick** (the pick for that item held that way), or
  **Disabled**.
- Below the list: the selected style's `description`, the chain its swings go through (for a style with attacks:
  the style's own, or the player's), and what its state means for that item and grip, wrapped to the page, four
  lines at most; the state and the chain always show.
- Three buttons:
  - **Enable** turns the style on and makes it the pick for that item held that way (`SF.setEnabled`, then
    `SF.choose` with the item's type), whether or not it's in hand now. Offered unless it's on and already the pick.
  - **Disable** turns the style off, for every item (`SF.setEnabled(false)`). Without another style, the game's
    default behavior runs. Offered for an enabled style.
  - **Chain...** opens the chain editor for the style (see [Chains of your own](#chains-of-your-own)). Offered for
    a style with attacks that allows it.

The page re-reads the inventory and styles every 20 frames while it's shown, and rebuilds its rows only when
something changed, keeping the selection, what's expanded and the scroll. Names, groups and descriptions are
translation keys or plain text. Gamepad navigation of the page isn't done yet.

### Animation variables

The framework owns these, and only it sets them. Styles' AnimSets read them.

| Variable | |
|---|---|
| `SFActive` | true while any slot has a style |
| `SFPrimaryStyle` | the main-hand style's id, `""` with none |
| `SFSecondaryStyle` | the off-hand style's id, `""` with none |
| `SFBothStyle` | the both-hands style's id, `""` with none |

| `SFMove` | the move the attacking hand's style plays on its next (or current) swing, `""` with none (see [Attacks](#attacks)) |
| `SFHeavy` | true while heavy attacks are on |
| `SFPrimaryLayer`, `SFSecondaryLayer`, `SFBothLayer` | the layer of the item in that slot, `""` with none (see [Tags and layers](#tags-and-layers)) |

## Attacks

A style can take over the look of the game's own melee attack. The game still does the attack: aim (right mouse),
click (left mouse), and its own hit, damage, reach and hit reactions. The style adds a **combo chain** and a
**heavy attack**, each move with its own animation.

```lua
attacks = {
    combo = { "cut1", "cut2", "cut3" },   -- the moves a run of swings goes through
    window = 1.0,                          -- seconds after a swing ends that the next one continues the chain
    heavy = { move = "heavy", endurance = 0.08, fatigue = 0.004 }, -- with heavy attacks on; its cost (0-1).
                                           -- Or heavy = { combo = { "slam", "cleave" }, ... }: a chain of
                                           -- heavy moves, one per swing, at the same cost each
    onSwing = function(character, slot, move, weapon) end,         -- optional, after each counted swing
},
```

- **The attacking hand** is both hands when that slot is live, else the main hand; an off-hand style can't have
  attacks.
- **The chain:** each swing moves to the next move, then back to the first. Holding the attack button keeps
  swinging, so it runs through the chain too. The chain starts over when the player stops aiming, or doesn't swing
  again within `window` seconds of the last swing ending.
- **Heavy attacks** are turned on and off with the **Heavy attacks on/off** key (Options > Mods > Style
  Framework; Caps Lock by default, which nothing in the game uses). While on, every swing is the style's next
  heavy move — `heavy.move`, or the next of `heavy.combo` — costs its `endurance` (stamina) and adds its
  `fatigue` (tiredness), and starts the normal chain over. The heavy chain starts over on the same rules as the
  normal one (aim let go, the window, a style change), and when heavy attacks come on. The game can't read
  the keyboard's Caps Lock light, so the framework keeps its own state, flipped by each press and shown as a note
  above the character; it starts off each session.
- **Continuous heavy attacks** (Options > Mods > Style Framework, off by default) decides what holding the attack
  button does while heavy attacks are on. Off: each click fires the next heavy, and holding the button after one
  attacks no more until it is released — the framework bans attacking with the game's own `bannedAttacking` flag
  while the button is held after a heavy, and lifts the ban on release. It remembers whether the game had banned
  attacking first (vanilla's timed actions and UI pages use the same flag) and never clears a ban it didn't set.
  On: held swings chain heavies like the normal combo. The option is per client; other players see the moves
  through the relay as usual.
- **Floor attacks and shoves stay the game's own.** They aren't counted in the chain and cost nothing. A style's
  nodes need `AimFloorAnim` false, as the game's own swing nodes do, so the game's floor animations play. (The
  game's Manual floor attack key, Left Alt, always makes the swing a floor attack, which is why heavy attacks have
  their own key.)
- **How the animation follows:** while the player aims, `SFMove` holds the move the next swing will play. It only
  changes between swings, never during one, so a playing swing keeps its animation. A style ships AnimSet nodes
  that need its slot variable (`SFBothStyle` or `SFPrimaryStyle`) and `SFMove`, at a higher priority than the
  game's own. A node is the style's own, complete node (as Photon Sword Forms' are): it names a clip, the game's
  or the mod's own, and carries the game's attack events, so the game's hit check, sounds and melee delay run on
  it. `AimFloorAnim` false leaves floor attacks to the game. The game's swing nodes are all priority 4.

```xml
<animNode>
	<m_Name>MyModKatanaCut1</m_Name>
	<m_Priority>10</m_Priority>
	<m_AnimName>MyMod_Katana_Cut1</m_AnimName>
	<m_Looped>false</m_Looped>
	<m_SpeedScale>CombatSpeed</m_SpeedScale>
	<m_Conditions><m_Name>SFBothStyle</m_Name><m_Type>STRING</m_Type><m_Value>mymod_katana</m_Value></m_Conditions>
	<m_Conditions><m_Name>SFMove</m_Name><m_Type>STRING</m_Type><m_Value>cut1</m_Value></m_Conditions>
	<m_Conditions><m_Name>AimFloorAnim</m_Name><m_Type>BOOL</m_Type><m_Value>false</m_Value></m_Conditions>
	<m_Events><m_EventName>AttackAnim</m_EventName><m_Time>Start</m_Time><m_ParameterValue>TRUE</m_ParameterValue></m_Events>
	<m_Events><m_EventName>PlaySwingSound</m_EventName><m_Time>Start</m_Time><m_ParameterValue /></m_Events>
	<m_Events><m_EventName>PlayerVoiceSound</m_EventName><m_Time>Start</m_Time><m_ParameterValue>MeleeAttack</m_ParameterValue></m_Events>
	<m_Events><m_EventName>BlockMovement</m_EventName><m_TimePc>0.1</m_TimePc><m_ParameterValue>TRUE</m_ParameterValue></m_Events>
	<m_Events><m_EventName>AttackCollisionCheck</m_EventName><m_TimePc>0.25</m_TimePc><m_ParameterValue>MeleeSwing</m_ParameterValue></m_Events>
	<m_Events><m_EventName>BlockMovement</m_EventName><m_Time>End</m_Time><m_ParameterValue>FALSE</m_ParameterValue></m_Events>
	<m_Events><m_EventName>AttackAnim</m_EventName><m_Time>End</m_Time><m_ParameterValue>FALSE</m_ParameterValue></m_Events>
	<m_Events><m_EventName>SetMeleeDelay</m_EventName><m_Time>End</m_Time><m_ParameterValue>12</m_ParameterValue></m_Events>
</animNode>
```

  `AttackCollisionCheck` is when the hit lands, as a fraction of the clip; match it to the clip. The dev katana's
  nodes (`dev/AnimSets`) are full examples. Don't extend the game's nodes with `x_extends`: from a mod the game
  looks for the parent next to the mod's file, and a mod's `media/fileGuidTable.xml` replaces the game's own table
  (and loads after the animations), so neither path nor GUID reaches the game's node.
  Nodes **reference** clips by name; they never copy the game's or another mod's nodes or clips.
- Calls: `SF.getAttackStyle(character)` (the attacking style and slot), `SF.getNextMove(character)`,
  `SF.isHeavyMode(character)`, `SF.setHeavyMode(character, on)`. For a player who isn't local (on the server, or
  another client), `SF.isHeavyMode` reads the `SFHeavy` the relay set from that player's state.
- Still to come: actions that aren't swings (stances, special techniques, spells), blocking, and dodging.

### Chains of your own

A player can build a chain of their own for any style with attacks: **four moves** (`SF.CHAIN_LENGTH`) its swings
go through in place of the style's `combo`. The heavy attack stays the style's own. A style that wants its combo
kept says `customChain = false` in its `attacks`.

The moves come from the **move library**, and from the style's own combo. Every move is offered for every style:
a one-handed swing on a two-handed weapon is the player's call. A library move is a complete swing whose AnimSet
node needs only `SFMove` (the move's id) and `AimFloorAnim` false, so it plays under whichever style names it.
The game chooses among a state's nodes by `m_ConditionPriority`, then by how many conditions they have, never by
`m_Priority`. The game's own swings have two conditions, as a library node does, so a library node sets
`m_ConditionPriority` 10 to win; other mods' moves must do the same.

- **The game's swings:** Style Framework registers 24 of them (`SF_MoveLibrary.lua` and
  `AnimSets/player/melee/library/`, both written by `tools/gen_move_library.py`): one-handed (side swings,
  overhead, rising strike and their power versions), the knife's stab, two-handed, the spear's thrusts and lunge,
  and heavy weapons'. Our nodes name the game's clips, with the game's own hit point and zombie hit reaction for
  each swing, and copy nothing.
- **Other mods' moves:** `SF.registerMove{ id = "mymod.spin_cut", name, group, description, clip }`, shipping a node
  like the library's (needing only `SFMove = "mymod.spin_cut"`). Ids carry a mod prefix and a dot, which a style's
  own move names can't have, so they never collide.
- **The editor** (the Styles page's Chain button, `SF_ChainEditor.lua`): four swings, and the moves under their
  groups. Click a swing, then a move: the move goes in that swing and the next is selected. **Save** keeps the
  chain, **Style's own** forgets it, **Cancel** changes nothing.
  - **Preview** (`SF_MovePreview.lua`): beside the list, a 3D mannequin of the player's sex swings the move just
    picked (or the move of the swing clicked) on a loop, holding what the player holds: each hand's item as its
    own model on the hand's bone (`Bip01_Prop1`, `Bip01_Prop2`). It's the game's own 3D scene (as its animation
    clip viewer and attachment editor use), which loops a clip at its own length, so a move is previewed by its
    clip: a library move's `clip`, or `attacks.clips = { cut1 = "Bob_AttackBat01_Hit", ... }` for a style's own
    moves (the Photon Sword patch and the dev kit give theirs). A move without one shows "(no preview)". Drag to
    turn the view, the wheel zooms. On its own the scene's character is the game's plain mannequin (the player's
    sex): Lua can't reach its look. The optional **Style Framework - Preview** mod (`StyleFrameworkPreview/`,
    needs ZombieBuddy) dresses it as the player: body, hair, beard, clothes and what's on their belt and back. Its
    Java (`StyleFrameworkPreview.dress(scene, id, character)`, on ZombieBuddy's public `Exposer` API) finds the
    scene's character by reflection and gives its model the player with the model's own `setCharacter`, as the
    character screen's preview does; it patches nothing of the game's. Without it, or if the game changes under
    it, the mannequin stays. Its one jar (`42/java/StyleFrameworkPreview.jar`) loads under either Java loader:
    ZombieBuddy calls `Main.main`, and Faded Java Loader reads the jar's `META-INF/faded-java-mod.json` (client
    only, FJL 0.6.11 or later, Build 42.22) and calls `FjlEntry`; both make the same `Exposer` call.
- **Kept** per player and style in the player's modData, with their picks. A chain naming a move that isn't loaded
  (its mod removed) is kept but not used, and the style's own combo plays until the move is back.
- **Multiplayer:** nothing new is sent. The move each swing plays is already relayed (`SFMove`), and every client
  has the library's nodes. Prepared for multiplayer but untested.

| Call | |
|---|---|
| `SF.registerMove(definition)` | adds a move to the library |
| `SF.getMove(id)`, `SF.getMoves()` | one move, or all in registration order |
| `SF.canCustomizeChain(styleId)` | whether players may build a chain for the style |
| `SF.chainMoves(styleId)` | what a chain for the style may use: the library, then its own moves (`own = true`) |
| `SF.setChain(character, styleId, moves)` | sets the player's chain (four move ids), or `nil` for the style's own |
| `SF.getChain(character, styleId)` | the player's chain (a copy), or `nil` |
| `SF.getCombo(character, style)` | the moves the style's swings go through for the player now |

### Limits for now

- Styles are chosen only for local players. In multiplayer, other players' styles and moves reach every client
  through the [relay](#multiplayer-relay), so their animations show; NPCs get no style.
- The relay is **prepared for multiplayer but untested** in a real multiplayer game.

## Tags and layers

`require "StyleFramework/SF_Layers"`. The header of `SF_Layers.lua` documents every field.

- A **tag** marks single items, not item types: "this crowbar is enchanted". A mod registers the tag and the test
  that reads it, usually the item's modData, which the mod sets on the server and syncs:
  `SF.registerTag("mymod:focus", { test = function(item) ... end, label = "UI_MyMod_Tag_Focus" })`.
- A **layer** adds to an item on top of whatever style it fights with (or the game's own swing, with none). A Fire
  layer on an enchanted katana keeps the katana's style and adds fire to its hits. Layers are explicit like styles:
  `items` lists full types and tags (`"tag:mymod:focus"`), and other mods add more with `SF.acceptLayerItems`.
- A layer is **assigned per item, on the item itself** (its modData `SFLayer`): each item carries at most one, and
  keeps it when dropped or traded. `SF.assignLayer(character, item, id)` assigns or clears it. In multiplayer the
  client asks the server, which checks the item is in the sender's own inventory and the layer accepts it, stores
  it and syncs it.
- **Hooks:** `onHit(character, target, info)` runs just after the item hits a character, melee or a bullet (not a
  shove), with `info = { weapon, damage, slot, heavy }` (heavy: heavy attacks were on): on the next tick, once the game has applied its own hit and
  reaction, so a stagger or knockdown set there isn't overwritten. It runs where the game decided the hit: the
  attacker's client, or in multiplayer the server, as the game may for a gun. What it changes in the world goes
  through an effect, which works from either.
- **Animations:** `SFPrimaryLayer`, `SFSecondaryLayer` and `SFBothLayer` name the layer of the item in each live
  slot, so a layer's nodes can add or swap clips for a style's moves (with `SFMove` and the slot's style
  variable). The relay sends them with the styles.
- **Styles page:** an item a layer accepts gets a heading of its own (its tag labels after its name, "Katana
  (Focus)"), and under its grips a **Layer** section: the layers the player knows for it, with Assign and Remove.

| Call | What it does |
|---|---|
| `SF.registerTag(id, def)`, `SF.getTag(id)`, `SF.hasTag(item, id)`, `SF.getItemTags(item)` | tags |
| `SF.registerLayer(def)`, `SF.getLayer(id)`, `SF.getLayers()`, `SF.acceptLayerItems(id, items)` | the layer registry |
| `SF.layerAccepts(id, item)`, `SF.layersFor(item)` | what a layer can go on |
| `SF.assignLayer(character, item, id)`, `SF.canAssignLayer(character, item, id)` | assign (nil clears) |
| `SF.getItemLayer(item[, character])`, `SF.getAssignedLayerId(item)` | the layer that applies now (assigned, accepted, known), and the stored id |
| `SF.getActiveLayers(character)` | the layer ids of the items in each live slot |
| `SF.getItemSkills(item)`, `SF.getItemSkillLevel(character, item)`, `SF.setItemSkills(fullType, perks)` | the game skill an item's hits train (Aiming for a gun, the melee skill by category, none for anything else), the character's level in it, and a type's skills set by a mod; for a layer that grows with skill |

## Effects

`require "StyleFramework/SF_Effects"`. An effect is what a style or layer does to the world, run where the world
is kept and shown to everyone:

```lua
SF.registerEffect("mymod:fire_hit", {
    range = 3, -- tiles from the caster; the server refuses farther ones
    server = function(caster, target, point, data) target:SetOnFire() end, -- the server, or single player
    show = function(caster, target, point, data) end, -- every client, the caster's first: lights, sounds
})
SF.runEffect(character, "mymod:fire_hit", target, data) -- from the caster's client, e.g. a layer's onHit
```

- `target` is a zombie or player (nil if it isn't loaded where the function runs); `point` is `{ x, y, z }`;
  `data` is a flat table of numbers, booleans and short strings (at most 16).
- Single player runs `server`, then `show`. In multiplayer the caster's client shows it at once and sends it; the
  server checks it (the effect exists, the caster is alive, the point is within range, at most 8 effects per 250
  ms per player, enough for a shotgun blast), runs `server`, and passes it on, stamped with the sender's own id,
  for the other clients' `show`. Run on the server itself, it's run there and sent to every client.
- `server` may change `data` (to what the server decided rather than what the client claimed): the other clients'
  `show` gets it as the server left it. It may return `false` to cancel the effect (a missed roll, say): nobody
  shows it.
- `waitForServer = true`: in multiplayer the caster's client doesn't show the effect at once, but when the
  server's word comes back, so it never shows one the server cancelled or changed.
- The same effect from one caster on one target twice within 300 ms runs once, so a hit that both the client and
  the server report counts once.

## Multiplayer relay

The game doesn't sync animation variables, so the framework does. Every feature ships with its relay, tested
offline with the network stubbed.

- Each client sends its local players' state when it changes: the style in each slot, `SFMove` and `SFHeavy`
  (`sendClientCommand`, module `StyleFramework`, command `state`). Single player sends nothing.
- The server (`server/StyleFramework/SF_RelayServer.lua`) checks the state's shape (ids of letters, digits, `_`
  `.` `-`, at most 64 characters), stamps it with the sending player's own online id (never one named in the
  message), keeps the latest per player, and passes it to every client.
- Every other client sets it on that player (`getPlayerByOnlineID`), and sets it again every 30 ticks, since
  players stream in and characters are rebuilt. A client never overwrites its own local players.
- A joining client says `hello`, and the server answers it alone with every state it holds.
- Ids aren't looked up on the server: it may not have every client's styles (a client-only mod, the dev kit).
- Costs (endurance, fatigue) apply to the local player on its own client, where the game keeps those stats.
- The state also carries the layer of the item in each slot. [Effects](#effects) and layer assignments use the
  same module (commands `effect` and `layer`), checked on the server as described there.

## Known risks

- B42 shares the player's melee, aim and block states with vanilla. The framework has to take over attacks only
  while a style is active, and leave vanilla combat untouched otherwise.
- AnimSets from several mods all load into the same states. A shared variable namespace and condition rules have
  to keep a style's nodes from outranking each other or vanilla's.
- Multiplayer: the relay is built and tested offline, not in a real multiplayer game. Until it is, it's
  "Prepared for multiplayer but untested."

## Photon Sword patch

`StyleFrameworkPhotonSword` registers Photon Sword's fighting style with the framework, so a lit photon sword
has a fighting style without Senator's mods. Photon Sword Forms, the version built on Senator's mods, stays in
`photon_sword` unchanged.

- **The style** (`shared/StyleFrameworkPhotonSword/SFPS_Style.lua`, prefix `SFPS`): `sfps_photon_sword`, slot
  `both`, items `{ "PhotonSword.PhotonSword" }`. The ignited blade is its own item — Photon Sword swaps hilt and
  blade in Lua — so the acceptance filter alone keeps the style to a lit sword; the inert hilt gets the game's
  own behavior. It has attacks: a three-cut chain (`cut1`, `cut2`, `cut3`, window 1.0 s) and a chain of three
  heavies (`slam`, `cleave`, `thrust`, endurance 0.10, fatigue 0.005 each), one per click with the framework's
  Continuous heavy attacks off (its default). `SFPS.trace` turns on its swing lines.
- **The moves** (`42/media/AnimSets/player/melee/2handed`): six complete nodes of our own, written by
  `tools/gen_sfps_animsets.py` from its `MOVES` table. They need `SFBothStyle` = `sfps_photon_sword` and
  `SFMove`. All six name the game's katana clips (the katana swings as a bat) as stand-ins until the style has
  its own: the cuts `Bob_AttackBat01/03/02_Hit`, the heavies their critical hits (`Bob_AttackBat02/01/03_CritHit`
  for slam, cleave and thrust; the game has no two-handed thrust, so the thrust is the uppercut), all hitting at
  vanilla's 0.25. Re-run the tool after changing `MOVES`.
- **Our own heavy clips are set aside**: their grip turned in the hands mid-swing, where a real strike keeps
  the wrists locked in line with the forearms and hands. They don't ship; to revisit, run
  `tools/anim/make_heavy.py`, which writes `common/media/anims_X/SFPS/SFPS_Heavy{Slam,Cleave,Thrust}.x`, and
  point `MOVES` back at them. It works from vanilla's two-handed aim, on `tools/anim/animlib.py` (a copy of photon
  sword's helper, on pzanim). An overhead slam, a wide cleave and a lunging thrust: the weapon's path through
  windup, strike and follow-through, the torso yawing or leaning into the blow, the body sinking into planted
  feet, both hands on the hilt. Each arm is a true hinge at the elbow; the hand may turn round the hilt and the
  elbow swing, and the twist the grip needs is split between the forearm's roll and the wrist, all chosen over
  the whole move at once (pinned to the aim pose at both ends, never wrapping a twist, no forearm or hand
  snapping round faster than the blade's own swing can hide) to keep the wrist within the range vanilla's own
  two-handed attacks use. The slam's blade, which strikes nearly opposite the aim, has its roll carried along
  its arc (parallel transport) instead of turned straight from the aim, and its recovery retraces the chop. Where the blade would swing faster than the hands can travel,
  the grip is drawn toward the shoulders until both hands reach it. The root stays put, as the game's own
  attack clips do. Re-run after changing its `MOVES`; it prints each clip's hand slip, foot slide, lowest tip,
  furthest reach and worst wrist twist, flexion and deviation.
- **The stance is the sword's own**: Photon Sword's `PS_Stance.lua` holds between moves for every ignited
  sword, with its beckons and deflecting gunfire; the patch adds nothing to it. The stance, guard and deflect
  as the style's own actions come when the framework grows them.
- **Effects come next**: what the lit blade does to the world goes through `SF_Effects`, once the style is
  proven in game.
- **Art**: `tools/gen_art.py` paints the patch's three images — a white blade inside three glowing arc
  segments, the framework's three hand slots.

The patch and Photon Sword Forms are **incompatible**: each takes over the same sword, so a player runs one or
the other. The patch's `mod.info` says so with `incompatible=\PhotonSwordForms` (the game's `ChooseGameInfo`
reads the field; what the mod menu does with it is to be checked in game). Its Workshop page names Photon Sword
Forms as incompatible; Photon Sword Forms' page is to name this patch in turn.

Status: written and tested offline (the patch's style registers, accepts only the ignited blade, and runs its
chain and heavy move on the framework); **not yet tested in game**.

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
   - Chains of the player's own: a four-move chain per style from the move library (the game's 24 swings, and
     other mods' through `SF.registerMove`) and the style's own moves, built in the Styles page's chain editor.
     Written and tested offline; to test in game. Then: moves of our own (clips on `tools/common/pzanim`, as
     `tools/anim/make_heavy.py`'s) added to the library.
   - Tags, layers (per item, with on-hit hooks and layer variables) and effects, with their relay and the Layer
     section of the Styles page. Written and tested offline, with Awakened's Fire, Ice and Arcane; to test in
     game.
   - Then: actions that aren't swings (stances, techniques, spells), blocking, dodging, cooldowns and resources,
     each with its relay.
5. Progression (learning, mastery) as opt-in features.
6. Prove the API with Awakened's first school, and fix anything in the framework it shows to be missing.
7. The Photon Sword patch: ~~the style with its attack chain~~ (written, tested offline; to test in game),
   then its effects, and the stance, guard and deflect as actions when the framework grows them.
8. Art, Workshop pages, and a first release.

## Layout

```
StyleFramework/                 Workshop folder: workshop.txt, preview.png, Contents/mods/StyleFramework/
StyleFrameworkPhotonSword/      Workshop folder of the Photon Sword patch (see above)
StyleFrameworkPreview/          Workshop folder of the optional preview companion (ZombieBuddy Java in java/; the
                                jar is built by tools/common/build_java.sh, not committed)
dev/SF_DevKit.lua               sample styles and SFDevKit commands (dev only, deployed as client Lua)
dev/SF_DevKitTest.lua           SFTest.run(): in-game checks of what the offline tests stub
tests/offline.lua               offline tests of the core and the patch's style, with the game stubbed (lua5.1)
modtools.conf                   the mods this repo builds (read by the scripts below)
deploy.sh                       copies the mods into ~/Zomboid/mods for testing (--release: without dev files)
release.sh                      checks and builds the Workshop copies into releases/ and ~/Zomboid/Workshop/
tools/gen_sfps_animsets.py      writes the patch's AnimSet nodes from its MOVES table
tools/gen_move_library.py       writes the move library's AnimSet nodes and SF_MoveLibrary.lua from its MOVES table
tools/anim/make_heavy.py        authors heavy clips of our own, set aside for now (with animlib.py, on pzanim)
tools/build_java_fjl.sh         builds the Preview mod's Java against FJL's ZombieBuddy API (deploy.sh uses it)
tools/gen_art.py                paints the Photon Sword patch's and the Preview mod's preview, poster and icon
                                (Pillow, DejaVu fonts)
tools/common/                   vendored from pz_modtools by its sync.py: change it there, never here
LICENSE                         MIT
```

`preview.png` and `poster.png` are still the template's images, and must be replaced with our own art before any
release. `poster.png` is also 512x512, where our mods use 256x256.

## Testing

- Offline: `lua5.1 tests/offline.lua` (333 checks: the loadout and slots, matching, validation, acceptance lists,
  selection and picks, attacks, chains of the player's own and the move library, heavy chains and the per-click gate (with the game's ban flag stubbed), the relay,
  tags, layers, item skills and effects (with their multiplayer paths), the catalogue,
  a smoke test of the Styles page, the chain editor and its preview against stubbed UI classes, which shows its code runs but not that it looks
  right, and the Photon Sword patch's style on the framework: registration, acceptance of only the ignited blade,
  its chain and heavy chain, and no style for the inert hilt), and `luac5.1 -p` on changed Lua.
- `python3 -I tools/common/check_mods.py`.
- In game: `./deploy.sh`, then start with `-debug` and open the Lua console.
  - `SFTest.run()` checks the game's registries and body location ids, the grips of real items, the dev kit's
    acceptance lists and the item scripts they name, the catalogue on the real inventory, a real player's loadout,
    the variables, and that the preview's 3D scene is there (and, with Style Framework - Preview loaded, that its
    Java reaches the scene's characters on this version of the game). Results go to
    `~/Zomboid/Lua/StyleFrameworkTests.log`.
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
  - The Photon Sword patch: deploy `photon_sword` too (`../photon_sword/deploy.sh`), and in game
    `PSDevKit.give(getPlayer())` hands over an ignited sword in both hands. The Styles tab lists **Photon Sword**
    under it (Both hands); `SFDevKit.status()` shows `sfps_photon_sword` active, swings run through the three
    cuts (`SFPS.trace = true` prints each), and the Heavy attacks key switches to the heavy cut. Extinguish the
    sword and the style steps aside for the game's own behavior.

## License

MIT. Developed with Claude Code (Anthropic).
