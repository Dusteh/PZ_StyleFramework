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
slots](#hand-slots), the attack chain and heavy attacks, and [abilities](#abilities) with their powers and channels
(through Awakened's 19 spells and Photon Sword's 13 powers, whose in-game suites pass under `SFDevKit.testAll()`).
Tested offline, to test in game: the player's own chains and grips, guard poses, layers and the School section,
`SF.strikeEnvironment` and the Guard key. Prepared for multiplayer but untested. `SF` is the Lua prefix.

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
   move's grip deciding the hands the weapon is in for that swing; a guard pose per item; one school for every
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
[Chains of your own](#chains-of-your-own)).

## The core

All in `StyleFramework/Contents/mods/StyleFramework/42/media/lua/`:

| File | What |
|---|---|
| `shared/StyleFramework/SF_API.lua` | The public API (global `StyleFramework`, or `require "StyleFramework/SF_API"`): slots, the style registry, selection, player picks, the animation variables and change listeners. Its header documents every field. |
| `shared/StyleFramework/SF_Loadout.lua` | The loadout snapshot: hand items, the slots (which are live and what each holds), the grip (two-handed, one-handed, off-handed, empty-handed), worn items by body location id, aiming, sneaking, in a vehicle, and a signature that changes with any of them. |
| `shared/StyleFramework/SF_Match.lua` | Compiles a style's `item` spec and its declarative `match`, and refuses unknown fields when the style registers. |
| `client/StyleFramework/SF_Selector.lua` | Keeps each local player's slots current: polls the loadout signature every 6 player updates, and re-checks at once on the game's equip and clothing events (which don't fire for every change, hence the poll). |
| `client/StyleFramework/SF_StylePage.lua` | The Styles page: a section per input (Attack, Guard, Sneak, Rest, SF HK 1..3), each with its ability and animation chain; the school on a focus, and the ability picker (the old Abilities tab) as a sub-view. Built only on the public API. |
| `client/StyleFramework/SF_InfoTab.lua` | Adds the page as a Styles tab of each local player's character window, opens it with the Open Styles key, and redirects SF.toggleAbilities / SF.openAbilitiesTab and the right-click "Abilities" entry into the page's ability picker. |
| `client/StyleFramework/SF_Options.lua` | Mod options (Options > Mods > Style Framework): the Open Styles key, K by default, the Heavy attacks on/off key, Caps Lock by default, and Continuous heavy attacks, off by default; the three ability keys (`,` `.` `/`) and Open Abilities (unbound). |
| `shared/StyleFramework/SF_Attacks.lua` | [Attacks](#attacks): the combo chain, heavy attacks and their costs, keeping `SFMove` current. |
| `shared/StyleFramework/SF_Relay.lua`, `client/StyleFramework/SF_RelayClient.lua`, `server/StyleFramework/SF_RelayServer.lua` | The [multiplayer relay](#multiplayer-relay): other players' styles and moves. |
| `shared/StyleFramework/SF_Layers.lua` | [Tags and layers](#tags-and-layers): marks on single items, and layers that add to an item on top of its style. |
| `shared/StyleFramework/SF_Effects.lua` | [Effects](#effects): what a style or layer does to the world, run on the server and shown on every client. |
| `shared/StyleFramework/SF_Environment.lua` | [Breaking the environment](#breaking-the-environment): a strike that breaks doors, windows, walls, furniture and vegetation by the caller's own rules. |
| `client/StyleFramework/SF_SandboxSections.lua` | [Sandbox sections](#sandbox-sections): titled sections on a mod's sandbox page. |
| `shared/StyleFramework/SF_Guard.lua` | [Guard](#guard): the player's raised guard, held with the Guard key. |
| `shared/StyleFramework/SF_Block.lua` | [Block abilities](#block-abilities): what a raised guard does, the player's pick, and the framework's own block. |
| `shared/StyleFramework/SF_Dodge.lua`, `client/StyleFramework/SF_DodgeInput.lua` | [Dodge](#dodge): the leap away on the Dodge key while aiming, its clips' variables, and the relay. |
| `shared/StyleFramework/SF_Techniques.lua` | [Techniques](#techniques): abilities that play a move chain, their effect on the moves' hits, and the player's chain per technique. |
| `shared/StyleFramework/SF_Moves.lua` | [Chains of your own](#chains-of-your-own) and [Guard](#guard): the move library, the player's chain, and guard poses. |
| `shared/StyleFramework/SF_Grip.lua` | The chain drives the grip: the weapon moves to the next move's hands between swings, and the guard pose (`SFGuardPose`). |
| `shared/StyleFramework/SF_GuardLibrary.lua` | The game's four held stances as guard poses and three weapon idles as rest poses, three sneaking idles as sneak poses (written by `tools/gen_move_library.py`). |
| `shared/StyleFramework/SF_Combat.lua` | [Combat](#combat): hit guards that stop or soften any hit, and NPC kinds. |
| `shared/StyleFramework/SF_Npcs.lua` | [NPCs](#npcs): other mods' NPCs for a mod built on the framework: ids, scans, fighting, weapons they carry, reactions. |
| `shared/StyleFramework/SF_NpcMods.lua` | [NPCs](#npcs): the NPC mods the framework knows (loads `SF_NpcEchoes.lua`, `SF_NpcALife.lua`, `SF_NpcBandits.lua`; Knoxbound here). |
| `shared/StyleFramework/SF_Abilities.lua` | [Abilities](#abilities): what players use on a key, from any mod, its costs in resources, cooldowns, and the shared slots. |
| `client/StyleFramework/SF_AbilityInput.lua` | [Abilities](#abilities): the slot keys and the notice of a new ability. The picker itself is in the Styles page (`SF_StylePage.lua`). |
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
- **Chain:** the player's chain (see [Chains of your own](#chains-of-your-own)), used for every melee weapon; or,
  without one, the held style's combo; or none, the game's own swing. Each step shows its grip, the hands the
  weapon moves to before that swing, and the step the next swing plays is marked. The held weapon's heavy moves
  follow (its style's, whichever grip the chain has it in: `SF.heavyStyle`). **Chain...** opens the editor;
  **Default** makes the chain the held item's own swings (`SF.defaultChain`: the combo of the style that takes
  it, repeated to four, else the game's swings for its kind, `SF.DEFAULT_CHAINS`).
- **Guard:** the guard pose of what the main hand holds (see [Guard](#guard)): the player's pick for that item, or
  its style's. **Pick pose...** opens the editor on the guard poses, **Default** forgets the pick.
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

| `SFMove` | the move the attacking hand's style plays on its next (or current) swing, `""` with none (see [Attacks](#attacks)) |
| `SFHeavy` | true while heavy attacks are on |
| `SFGuard` | true while the player holds their guard up (see [Guard](#guard)) |
| `SFGuardPose` | while guarding, the guard pose of the held item, `""` with none |
| `SFAimPose` | while aiming (not dodging), the aiming stance of the held melee weapon, `""` with none |
| `SFRestPose` | holding a melee weapon, not aiming or guarding, its rest pose, `""` with none |
| `SFSneakPose` | the same while sneaking, its sneak pose |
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
- **The chain:** each swing moves to the next move, then back to the first. The chain starts over when the player doesn't swing again within
  `window` seconds of the last swing ending. Letting go of aim doesn't restart it: a player clicking without holding
  aim isn't aiming between swings.
- **Heavy attacks** are turned on and off with the **Heavy attacks on/off** key (Options > Mods > Style
  Framework; Caps Lock by default, which nothing in the game uses). While on, every swing is the held weapon's
  heavy style's next heavy move (the attacking style's, else the first style that takes the main hand's item and
  has a heavy; its heavy takes that style's grip, so it plays even from a one-handed step) — `heavy.move`, or the next of `heavy.combo` — costs its `endurance` (stamina) and adds its
  `fatigue` (tiredness), and starts the normal chain over. The heavy chain starts over on the same rules as the
  normal one (the window, a change of source), and when heavy attacks come on. The game can't read
  the keyboard's Caps Lock light, so the framework keeps its own state, flipped by each press and shown as a note
  above the character; it starts off each session.
- **Holding the attack button** runs on through the chain, as the game's own swings do. **Continuous heavy
  attacks** (Options > Mods > Style Framework, off by default) decides what it does while heavy attacks are on.
  Off: each click fires the next heavy, and holding the button after one attacks no more until it is released —
  the framework bans attacking with the game's own `bannedAttacking` flag while the button is held after a heavy,
  and lifts the ban on release. It remembers whether the game had banned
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
- Beyond swings: abilities on keys ([Abilities](#abilities): spells and instant techniques) and the guard's
  [block abilities](#block-abilities) are in. Still to come: techniques that play a chain of moves (an ability whose
  effect lands on its moves' hit), and a dodge on Z while aiming or with the guard up. No stances as a mode (they'd fight the player's
  chain).

### Chains of your own

A player has **one chain** of their own, kept whatever they hold: **1 to `SF.maxChainLength()` moves**, the **Moves per Chain** sandbox option (Style Framework's sandbox
page: 4 by default, at least 2, up to 100; a new chain is 4, or the limit if lower; lowered below a player's chain,
it swings only the first moves until the editor shortens it), the swings
of every melee weapon go through. Without one, the attacking style's combo is the chain. The heavy attack stays the
held style's own. A style that keeps its combo to itself says `customChain = false` in its `attacks`: its combo
then always plays while it's the attacking style, and its moves aren't offered to chains.

**The chain drives the grip.** Each move carries a grip (`"one"`, the main hand; `"two"`, both hands; or none,
leaving it as it is), and between swings the weapon moves to the grip of the move the next swing plays
(`SF_Grip.lua`). So the game's hand indicators, its aim and idle, and its own rule that a two-handed weapon in one
hand hits for less, all follow the chain: start in a two-handed stance, swing a one-handed move and the weapon goes
to the main hand, then back to both hands for a two-handed one. Exceptions:

- an item the game marks two-handed only (a sledgehammer, `isRequiresEquippedBothHands`) stays in both hands;
- a two-handed move with something else in the off hand swings one-handed: the off-hand item is never moved;
- nothing changes during a swing, a timed action or in a vehicle, nor within a quarter second of the last change;
- at rest (not aiming, not guarding), the weapon takes its rest pose's grip (see [Guard](#guard)), so the hands
  match the rest pose (Photon Sword rests one-handed); aiming, the next move's grip again;
- guns and other items that aren't melee weapons keep their grip and swing no chain.

Changing grip can change the active style (a both-hands style lets go when the weapon goes to one hand); the chain
carries on through it, and starts over only when its source changes or the usual rules restart it. In multiplayer
the client moves the weapon at once and sends `sf:grip`; the server checks the weapon is the one in the player's
main hand, applies the same rules to its copy and sends everyone the hands with the game's own `sendEquip`.
Prepared for multiplayer but untested.

The moves come from the **move library**, and from styles' own combos. Every move is offered for every weapon:
a one-handed swing on a two-handed weapon is the player's call, and the grip follows. A library move is a complete
swing whose AnimSet node needs only `SFMove` (the move's id) and `AimFloorAnim` false, so it plays whatever the
style. A style's own move is named `"<style id>:<move>"` in a chain, takes its style's slot as its grip, and plays
only while its style is active; until then that swing is the game's own. The game chooses among a state's nodes
by `m_ConditionPriority`, then by how many conditions they have, never by `m_Priority`. The game's own swings have
two conditions, as a library node does, so a library node sets `m_ConditionPriority` 10 to win; other mods' moves
must do the same.

- **The game's swings:** Style Framework registers 24 of them (`SF_MoveLibrary.lua` and
  `AnimSets/player/melee/library/`, both written by `tools/gen_move_library.py`): one-handed (side swings,
  overhead, rising strike and their power versions) and the knife's stab, held in the main hand; two-handed, the
  spear's thrusts and lunge, and heavy weapons', held in both hands. Our nodes name the game's clips, with the
  game's own hit point and zombie hit reaction for each swing, and copy nothing.
- **Other mods' moves:** `SF.registerMove{ id = "mymod.spin_cut", name, group, description, clip, grip }`,
  shipping a node like the library's (needing only `SFMove = "mymod.spin_cut"`). Ids carry a mod prefix and a dot,
  which a style's own move names can't have, so they never collide.
- **The editor** (the Styles page's Chain button, `SF_ChainEditor.lua`): the swings (six shown at a time; the mouse wheel scrolls them; **Add swing** copies the
  selected one after it, up to the limit, **Remove swing** takes it out, down to one), and the moves under their
  groups, each with its grip. Click a swing, then a move: the move goes in that swing and the next is selected.
  **Save** keeps the chain, **Default** fills the swings with the held item's own (to save or change),
  **Cancel** changes nothing. The same window, with one slot,
  picks an item's guard pose.
  - **Preview** (`SF_MovePreview.lua`): beside the list, a 3D mannequin of the player's sex swings the move just
    picked (or the move of the swing clicked) on a loop, holding what the player holds: each hand's item as its
    own model on the hand's bone (`Bip01_Prop1`, `Bip01_Prop2`). It's the game's own 3D scene (as its animation
    clip viewer and attachment editor use), which loops a clip at its own length, so a move is previewed by its
    clip: a library move's `clip`, or `attacks.clips = { cut1 = "Bob_AttackBat01_Hit", ... }` for a style's own
    moves (Photon Sword's style and the dev kit give theirs). A move without one shows "(no preview)". Drag to
    turn the view, the wheel zooms. On its own the scene's character is the game's plain mannequin (the player's
    sex): Lua can't reach its look. The optional **Style Framework - Preview** mod (`StyleFrameworkPreview/`,
    needs ZombieBuddy) dresses it as the player: body, hair, beard, clothes and what's on their belt and back. Its
    Java (`StyleFrameworkPreview.dress(scene, id, character)`, on ZombieBuddy's public `Exposer` API) finds the
    scene's character by reflection and gives its model the player with the model's own `setCharacter`, as the
    character screen's preview does; it patches nothing of the game's. Without it, or if the game changes under
    it, the mannequin stays. Its one jar (`42/java/StyleFrameworkPreview.jar`) loads under either Java loader:
    ZombieBuddy calls `Main.main`, and Faded Java Loader reads the jar's `META-INF/faded-java-mod.json` (client
    only, FJL 0.6.11 or later, Build 42.22) and calls `FjlEntry`; both make the same `Exposer` call.
- **Saved chains:** the editor's bottom row keeps named chains of the player's own, up to 50 (`SF.MAX_SAVED_CHAINS`). **Picking** one in the list makes it the
  chain in use at once and puts it in the swings; **Update** keeps the swings as they are under the picked name
  (and in use); **Save as...** keeps them under a new name and uses it; **Rename...**; **Delete** (asked first;
  the chain stays in use, unnamed). The page's chain head names the saved chain in use. A saved chain with a move
  that isn't loaded can't be used until it is. `SF.saveChain(character, name, refs)`, `SF.useSavedChain`,
  `SF.getChainName`, `SF.getSavedChains`, `SF.getSavedChain`, `SF.renameChain`, `SF.deleteChain`; names are
  trimmed, at most 40 characters. Kept with the player's choices, like the chain.
- **Kept** per player in their modData (chains kept per style before this change are dropped once). A chain naming
  a move that isn't loaded (its mod removed) is kept but not used, and the held style's combo plays until the move
  is back.
- **Multiplayer:** nothing new is sent. The move each swing plays is already relayed (`SFMove`), and every client
  has the library's nodes. Prepared for multiplayer but untested.

| Call | |
|---|---|
| `SF.registerMove(definition)` | adds a move to the library |
| `SF.getMove(id)`, `SF.getMoves()` | one move, or all in registration order |
| `SF.canCustomizeChain(styleId)` | whether chains may use the style's own moves |
| `SF.chainMoves(character)` | what a chain may use, as steps: the library, then styles' own moves (`own = true`) |
| `SF.resolveMove(ref)` | a chain entry as a step `{ ref, move, grip, style, name, group, clip }`, or nil if not loaded |
| `SF.setChain(character, moves)` | sets the player's chain (four refs), or `nil` for the held style's combo |
| `SF.getChain(character)` | the player's chain (a copy), or `nil` |
| `SF.getCombo(character)` | the steps the swings go through now, and their source (`"player"` or a style id) |
| `SF.getNextStep(character)`, `SF.isSwinging(character)` | the step the next swing plays (its grip included); whether a swing is playing |
| `SF.wantedGrip(character)`, `SF.applyGrip(character, grip)` | the grip the weapon should be in now; moving it there, if the rules allow |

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
- A layer is **the player's choice**: they choose one (`SF.chooseLayer(character, id)`, kept in their modData), and
  it applies to any item they hold that it accepts, across their whole chain. Holding a focus, the chosen school is
  on it; holding anything it doesn't accept, no layer is. In multiplayer the client tells the server (again each
  time it joins), which checks the layer is registered and known to the player and keeps it on its copy of the
  player, where hits read it. (Layers kept on items before, in their modData `SFLayer`, are no longer read.)
- **Hooks:** `onHit(character, target, info)` runs just after the item hits a character, melee or a bullet (not a
  shove), with `info = { weapon, damage, slot, heavy }` (heavy: heavy attacks were on): on the next tick, once the game has applied its own hit and
  reaction, so a stagger or knockdown set there isn't overwritten. It runs where the game decided the hit: the
  attacker's client, or in multiplayer the server, as the game may for a gun. What it changes in the world goes
  through an effect, which works from either.
- **Animations:** `SFPrimaryLayer`, `SFSecondaryLayer` and `SFBothLayer` name the layer of the item in each live
  slot, so a layer's nodes can add or swap clips for a style's moves (with `SFMove` and the slot's style
  variable). The relay sends them with the styles.
- **Styles page:** while the player holds an item a layer accepts, the Attack section's ability button opens the
  **School** picker, listing the layers they know for it, with Choose and Clear.

| Call | What it does |
|---|---|
| `SF.registerTag(id, def)`, `SF.getTag(id)`, `SF.hasTag(item, id)`, `SF.getItemTags(item)` | tags |
| `SF.registerLayer(def)`, `SF.getLayer(id)`, `SF.getLayers()`, `SF.acceptLayerItems(id, items)` | the layer registry |
| `SF.layerAccepts(id, item)`, `SF.layersFor(item)` | what a layer can go on |
| `SF.chooseLayer(character, id)`, `SF.canChooseLayer(character, id)`, `SF.getChosenLayerId(character)` | the player's layer (nil clears) |
| `SF.assignLayer(character, item, id)`, `SF.canAssignLayer(character, item, id)` | choose it, checking it accepts the item first |
| `SF.getItemLayer(item, character)` | the layer on the item while the character holds it: their choice, if accepted and known |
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

### Breaking the environment

`require "StyleFramework/SF_Environment"`. A strike that breaks what stands in the world, for a heavy strike or a
spell, called from an effect's `server` part:

```lua
-- objects with health, a little at a time (doors, windows, barricades, player-built objects; map walls have none):
-- SF.edgeObject(square, dx, dy), SF.objectWithHealth(obj, character) (a barricade on their side first),
-- SF.objectNear(x, y, z, radius), SF.repairObject(character, obj, share), SF.damageObject(character, obj, amount)
-- (breaks it at none left). See SF_Environment.lua's header.
SF.strikeEnvironment(character, square, dx, dy, {
    doorsAndWindows = true, walls = false, worldObjects = true, playerBuilt = false, vegetation = true,
    fire = false, -- true: set a fire beyond the edge instead of destroying
    tool = item,  -- optional: an item the sledgehammer code mustn't wear down
}) -- how many things it struck
```

- From `square` towards its neighbour (`dx`, `dy`, each -1, 0 or 1): the opening, wall or fence on each edge crossed,
  then, if nothing is left in between, the topmost loose object and the vegetation in the square beyond.
- The rules are the caller's, so each mod keeps its own sandbox options (Awakened's Spell Breaks options; Photon
  Sword's Cut options once its cutting moves here). Player-built objects follow `playerBuilt` whatever the others say.
- Breaking is the game's own sledgehammer code, with its sounds; never inside a safehouse the character doesn't
  belong to. On a multiplayer client it does nothing and returns 0.

## Sandbox sections

`require "StyleFramework/SF_SandboxSections"` (client). A mod with many sandbox options splits its page into titled
sections:

```lua
SF.addSandboxSection(10, "MyMod_Combat", "^MyMod%.Damage", "^MyMod%.Range$") -- order, title, name patterns...
SF.addSandboxSection(20, "MyMod_Loot", "^MyMod%.Loot")
```

- The title shown is the translation of `Sandbox_Title_<title>` in the mod's `Sandbox.json`. Each option goes in the
  first section (lowest order) whose Lua pattern matches its full name; options keep their file order within a
  section, and any option no section claims goes at the end, untitled.
- It sorts the pages `ServerSettingsScreen.getSandboxSettingsTable` hands out, which the new-game sandbox screen and
  the in-game admin window are built from. The new-game screen draws the titles; the admin window keeps the order
  but draws none. Pages with none of the registered options are left alone.
- Generalized from Photon Sword's `PS_SandboxPage.lua`; Awakened's ten sections are the first user.

## Guard

`require "StyleFramework/SF_Guard"`. The player's guard is up while they hold the **Guard** key (Options > Mods >
Style Framework; Tab by default). The game uses Tab only while a placement cursor is up (Toggle Mode: furniture, 3D
items, building) or the chat is open (Switch Chat Stream), so the guard ignores the key at those times. The framework
keeps the state and the pose; what a raised guard does is its [block ability](#block-abilities): the framework's
block with any melee weapon, Photon Sword's deflect and parry, Awakened's Ward. Guarding doesn't aim.

**Guard poses** are what the character holds up while the guard is up: a registry like the
move library's. Style Framework registers four of the game's own held stances (low guard, ready over the shoulder,
heavy ready, one-handed ready; `SF_GuardLibrary.lua` and `AnimSets/player/idle`, written by
`tools/gen_move_library.py`), and styles register their own (Photon Sword's center block, `PSF_Block`). A pose's
node needs `SFGuard` true and `SFGuardPose` (its id), plus `SFWalking` false and `SFDodging` false, at
`m_ConditionPriority` 120 in the idle state: a held pose over the walk roots the player, so the standing node
yields while walking. Each pose also has walk nodes (`SFGuard<Name>Walk.xml`, at 130, `SFWalking` true) in
`movement`, `strafe` and `aim-strafe`, playing `SF_GuardWalk<Name>` — the pose baked over the game's walk by
`tools/make_guard_walk.py` through pz_modtools' Blender pipeline (`blender/pzblend.sh`: import the walk, hold the
pose's upper body over it in Blender, export), so the guard shows while walking and the walk's root and legs still
move the player. `SF_Grip.guardPoseTick` keeps `SFGuardPose` and sets `SFWalking` (relayed); running and sprinting
keep the game's run, sneaking the sneak walk.
The pose is picked **per item** on the Styles page; without a pick, the item's style's `guard` (a pose
id in its registration). A pose has a grip like a move, and the weapon takes it while the guard is up. The relay
sends `SFGuardPose` with the guard.

**Rest poses** work the same way, for what the character holds standing still with a melee weapon while not
aiming, guarding, sneaking or busy with an action (walking is driven by the walk clip's own motion, so the game's
walk plays): `SF.registerRestPose`, `SF.setRestPose`, `SF.getRestPose`, a style's `rest` field as the
default, and the page's **At rest** section with **Pick pose...** and **Default**. The weapon rests in the pose's
grip. The library has the game's three weapon idles (one hand relaxed, two hands relaxed, heavy), and Photon Sword
registers its rest (`photonsword.rest`, `PS_Rest`, one hand). Nodes (in the idle state only) need `SFRestPose` (the pose's id)
and `sneaking` false, at `m_ConditionPriority` 100: above the game's idles, which would otherwise win (the
game picks its one-handed idle once a weapon is in one hand), below a guard pose. With no rest pose, the game's own
idle plays. The relay sends `SFRestPose`.

**Sneak poses** are the same while sneaking, crouched still: `SF.registerSneakPose`, `SF.setSneakPose`,
`SF.getSneakPose`, a style's `sneak` field, the page's **Sneaking** section, the weapon in the pose's grip, and
nodes needing `SFSneakPose` and `sneaking` true. The library has the game's three sneaking idles; Photon Sword
registers `photonsword.sneak` (`PS_RestSneak`, one hand). Sneaking on the move keeps the game's sneak walk.

| Function | |
|---|---|
| `SF.isGuarding(character)` | a local player's own state; anyone else's from `SFGuard`, which the relay sets |
| `SF.setGuarding(character, on)` | for a local player (the key does this every update) |
| `SF.onGuardChanged(fn)` | `fn(character, on)` after a local player's guard goes up or down |
| `SF.registerGuardPose(def)`, `SF.getGuardPoseInfo(id)`, `SF.getGuardPoses()` | the pose registry: `{ id, name, group, description, clip, grip }` |
| `SF.setGuardPose(character, item, id)`, `SF.getGuardPick(character, item)` | the player's pick for an item (an item or a full type; nil clears) |
| `SF.getGuardPose(character, item)` | the pose in use for it (pick, else its style's), and whether it's the pick |
| `SF.registerRestPose`, `SF.getRestPoses`, `SF.setRestPose`, `SF.getRestPose` | the same for rest poses |
| `SF.registerSneakPose`, `SF.getSneakPoses`, `SF.setSneakPose`, `SF.getSneakPose` | the same for sneak poses |
| `SF.restGrip(character, item)` | the grip the item rests in: its sneak pose's while sneaking, else its rest pose's |

### Block abilities

`require "StyleFramework/SF_Block"`. A **block ability** is an [ability](#abilities) of class `"block"`: what the
guard does while it's up. It's used only through the Guard key: it never shows in the ability picker or a mod's book
(Awakened's Spellbook), never goes in a slot (`SF.setAbilitySlot` refuses it), and
`SF.useAbility` refuses it ("Used with the guard only"). Its header has the full call.

- **One per player.** The player picks one for the guard (`SF.setGuardAbility(character, id)`, kept in their modData
  under `SFAbilities.guard`; a known block ability only). The Styles page's Guard ability button opens the block
  picker (Choose / Clear); `SFDevKit.guardAbility(id)` sets it and `SFDevKit.guardAbilities()` lists them.
- **What it works with.** An ability may say which held items it fits (`fits(character, item)`, the main hand's item,
  else the off hand's). The guard uses the pick when it's known and fits; otherwise the known block ability with the
  highest `auto` that fits the item (the earliest registered on a tie); otherwise none, and the guard only poses.
  An ability without `auto` (Awakened's Ward) is used only when picked.
- **What it does.** `block(hit, defender, ability)` sees each hit reaching the raised guard (one hit guard,
  `sf_block`, asks the active ability), with [Combat](#combat)'s answers: `true` stops the hit, a number soaks that
  share, nil has no say. `raise(character, ability)` and `lower(...)` run on the player's client as the guard goes
  up and down; a block ability that raises something through its effect (a shield) gives `aim`, `range`, `cost`,
  `cooldown`, `server`, `show` as any ability, and calls `SF.useGuardAbility(character, id)` from `raise`: the same
  cost, cooldown and the server's word as a slot ability's use.
- **The framework's own, `sf_block`** ("Block", `auto` 0, any melee weapon): a melee blow from in front (within about
  75 degrees either side of where the player faces) is blocked at a chance between the **Guard Block: Chance,
  Unskilled** and **Skilled** sandbox options (20% and 70%), by the player's level in the held weapon's skill
  (`SF.getItemSkillLevel`), for **Guard Block: Endurance per Block** (3%; with less left, no block). A blocked blow
  deals nothing, a zombie attacker staggers back, and everyone sees "Blocked" and hears the game's
  `ArmourMeleeHitMetal` (the `sf:block` effect). Shots, bare hands and blows from behind aren't its. A mod's own
  block ability with a higher `auto` takes over for its items (Photon Sword's, for an ignited photon sword).
- **Multiplayer.** The relay sends each player's active block ability with their style state (`guardAbility`); the
  server and other clients use it while the player knows it and it fits what they hold there. Endurance is kept on
  the player's client, so a block the server settles sends that client a `blockCost` to take it. Prepared for
  multiplayer but untested.

| Function | |
|---|---|
| `SF.setGuardAbility(character, id)`, `SF.getGuardAbilityId(character)` | the player's pick (nil clears) |
| `SF.getActiveGuardAbility(character)` | the one in use with what they hold (a remote player's from the relay) |
| `SF.guardAbilityFor(character, item)` | the one the guard would use with an item |
| `SF.knownBlockAbilities(character)`, `SF.getBlockAbilities()`, `SF.isBlockAbility(idOrAbility)` | listing them |
| `SF.useGuardAbility(character, id)` | from `raise`: use its effect (cost, cooldown, the server's word) |
| `SF.guardFaces(defender, attacker, arc)` | whether attacker is within arc (a cosine; `SF.BLOCK_ARC` is 0.25) of where defender faces |
| `SF.guardItem(character)` | the item the guard is raised with: the main hand's, else the off hand's |

The pick is on the Styles page: the Guard section's ability button opens a block picker (Choose / Clear over
`SF.knownBlockAbilities`), showing the guard's current block.

### Dodge

`require "StyleFramework/SF_Dodge"`. While the aim is held, the **Dodge** key (Options > Mods > Style Framework; Z by
default) leaps: `A` left, `D` right (the character's own sides); `W`/`S` follow the screen's up/down, swapping
front/back when the aim faces the other way so the leap goes where the key walks; nothing held leaps back
(`SF.dodgeDir`). The option **Dodge keys follow the screen** (on by default) turns that mapping off: the keys are
then the character's own left/right/front/back whatever the aim faces. Four of our own clips
(`common/media/anims_X/SF/SF_Dodge*.x`, authored by `tools/make_dodge.py`; left/right/back moved here from the
discontinued Photon Sword Forms, front added for the W leap)
play through AnimSet nodes keyed on `SFDodge` (the direction) and `SFDodging`; the clip's root motion carries the
player and its end events put the variables back. The nodes sit in `player/aim`, `player/aim-strafe` and
`player/strafe` (as Photon Sword's guard nodes do): while the aim is held, holding `A`/`D`/`S` dodges in that
direction instead of the walk node winning; walking resumes when the clip ends. The game registers a clip under the `AnimationSet` name inside
the .x, so a clip file's inside must keep matching its file name and the node's `m_AnimName` (the offline suite
checks it); a mismatch sets the variables but plays nothing. `SF.dodge(character, dir)` starts it (alive, aiming, off a 1 s
cooldown, not already dodging) and tells every client (the `sf:dodge` effect); a tick clears the variables once the
clip's length is past. `SFDevKit.dodge(dir)` tries it by hand. Prepared for multiplayer but untested.

| Function | |
|---|---|
| `SF.dodge(character, dir)`, `SF.isDodging(character)` | start a dodge / whether one is playing |
| `SF.dodgeDir(character)` | the direction from the movement keys held (client) |

### Techniques

`require "StyleFramework/SF_Techniques"`. A **technique** is a slot ability registered with `moves` (its default
combo from the move library) and optional `onHit`. Using it starts a run: while it lasts the player's swings go
through the technique's chain (`SF.getCombo` prefers it), each counted swing spends one step, and each hit runs
`onHit` on the world's side (the `sf:tech:<id>` effect). A press plays one cycle; a channelled technique
(`SF.registerChannel`) keeps the run up while the key is held, until the channel ends (stamina, time, walking,
release). `aim`/`range` are optional (default: the caster, 2 tiles).

The chain is the player's own per technique (modData `SFAbilities.techniques[id]`), edited from the Styles page's
SF HK chain button (the chain editor's `technique` mode); without a pick it is the ability's registered `moves`.
`SFDevKit.tech()` slots the sample Dev: Slash to try by hand. Prepared for multiplayer but untested.

| Function | |
|---|---|
| `SF.getTechniqueChain(character, id)`, `SF.setTechniqueChain(character, id, chain)` | the player's chain for a technique (nil resets to its moves) |
| `SF.isTechnique(idOrAbility)`, `SF.activeTechnique(character)` | whether an ability is a technique / the running one |

## Combat

`require "StyleFramework/SF_Combat"`. One place to stop or soften a hit on anyone, whichever mod lands it: a shield
spell, a sword's guard or a parry registers a **hit guard** once, and it sees the game's own hits and every
supported NPC mod's. It replaces a patch per NPC mod per feature: Photon Sword's three NPC patch mods are gone, their
work done here and in [NPCs](#npcs).

```lua
SF.addHitGuard("mymod_shield", function(hit)
    -- hit.attacker, hit.target, hit.weapon (nil bare-handed), hit.damage (when known), hit.ranged, hit.spread,
    -- hit.authority, hit.source, hit.npc (the attacker's NPC kind)
    return true      -- stopped: it deals nothing. Or a share 0-1 soaked; nil: no say
end)
```

- Guards run in the order they were added, each under `pcall`. The first to stop a hit ends it; otherwise the largest
  share is soaked. The same attacker on the same target within 150 ms is one hit (a blast's pellets, or a hit two
  paths report), so guards run once per blast.
- `hit.authority` is true where the hit is settled for good: the server, single player, or the client where a
  player's hit on a zombie is decided. It is false on a multiplayer client's own view of an NPC's hit at its local
  player (some NPC mods hurt players on the client): roll and show, but ask the server for anything that must last.
- Where hits are caught:

  | Source | What | Who lands hits this way |
  |---|---|---|
  | `hit` | `OnWeaponHitCharacter`; a stopped hit sets `avoidDamage`, which the game's `Hit` reads right after (a soaked blast's pellets each stopped with the share's chance) | the game, Echoes of Humanity, Knoxbound Survivors |
  | `wounds` | `BodyDamage.DamageFromWeapon`, replaced for Lua callers through the class metatable; a soaked wound gives back its share | Project A-Life |
  | `bandits` | `PlayerDamageModel.BulletHit`, `MeleeHit` and `BareHandHit`, wrapped | Bandits, and mods built on it |
  | `alife_fence` | A-Life's `AIFence.shield`, when a player's blow on its NPC is weighed | Project A-Life |
  | `alife_duel` | A-Life's `HumanDamage.shielded`, when one of its NPCs' blows lands on another | Project A-Life |
  | `bandits_duel` | Bandits' `ZombieActions.Smack.onWorking` at a swing's hit frame, at an enemy in reach | Bandits |

  So NPC-on-NPC blows reach the guards too (Echoes of Humanity's through the game's `Hit`).

- Never `Hook.WeaponHitCharacter`: while any function is on that hook, the game cancels every weapon hit, whatever it
  returns (found with the NPC probe on 2026-11-25).
- **NPC kinds** tell NPCs from players and zombies, and hurt an NPC its own mod's way: `SF.registerNpcKind(id, { is,
  hit, serverHits })`, `SF.npcKind`, `SF.isNpc`, `SF.isRealPlayer`, `SF.hitNpc(npc, attacker, weapon, damage)`.
  `SF_NpcMods.lua` registers the built-in ones (`echoes`, `alife`, `bandits`, `knoxbound`), each inert unless its
  mod is loaded, and the adapters above. Another mod can add a kind and an adapter for an NPC mod we don't know, with
  `SF.judgeHit`, `SF.withAttacker`, `SF.soak` and `SF.justStopped` (to mute the pain cry after a stopped hit).
- The NPC-on-player and player-on-NPC paths were verified in single player against Echoes of Humanity, Knoxbound
  Survivors, Project A-Life and Bandits with the NPC probe (now in the dev kit, `dev/SF_NpcProbe.lua`:
  `NPCProbe.run()`). The NPC-on-NPC paths came over from Photon Sword's patches, untested since the move. Prepared
  for multiplayer but untested.

## NPCs

`require "StyleFramework/SF_NpcMods"`. What a mod built on the framework needs from other mods' NPCs, the same for
every NPC mod the framework knows, so a weapon mod registers once instead of shipping a patch per NPC mod. It took
over Photon Sword's three NPC patch mods (Echoes of Humanity, Project A-Life, Bandits) on 2026-11-26.

- **Who they are:** `SF.npcId(character)` (a stable id: EoH's instance id, A-Life's uid, a bandit's name and bid),
  `SF.npcModsPresent()`, `SF.forEachNpc(fn, wants)` (every living NPC in the loaded cell, EoH's survivors included,
  which aren't in the cell's survivor list), `SF.forEachBody(fn, wants)` (every body an NPC can be, NPC or not),
  `SF.npcInCombat(npc)` (attacking, or its mod's own signs: A-Life's combat phase, a bandit's queued swing or nearby
  enemy, an EoH NPC aiming or just hit), `SF.stableRoll(key)`.
- **Weapons NPCs carry:** `SF.addNpcWeapon(id, { type, chance, issue, keepOutOfLoot })`. An armed NPC's melee
  weapon becomes the type at its chance, rolled once per NPC from its id, as its mod builds or rebuilds it: A-Life's
  `ProfileHydrator.plan`, Bandits' `Bandit.ApplyVisuals` (on the brain), and for EoH, which arms in Java, a look
  over its NPCs every 2 s (`SF.armNpcHolding`). `issue(item, npcId)` readies each item of that type the mod makes
  for an NPC (A-Life's `apply`; Bandits' `InstanceItem`, for the hands, each swing and the corpse).
  `SF.keepOutOfNpcLoot(type)` keeps a type out of A-Life's mod loot scan. Runs where the NPC mod arms its NPCs.
- **Reactions:** `SF.registerNpcReaction(id, { bumpType, hitReaction, ms })` and `SF.playNpcReaction(npc, id)`: a
  zombie body by BumpType, an A-Life NPC as one of its own animation presets (`sf_<id>`), a survivor body by hit
  reaction (with a backstop that clears one its node never ended; `SF.onNpcReactionEnd` says how each ended).
  While one plays (`SF.npcReacting`), A-Life's hit reactions and a bandit's next swing wait. In multiplayer the
  server relays a survivor's reaction to the clients, which draw it (`npcReaction`).
- An NPC kind may add `present`, `id`, `bodies`, `fighting` and `react` for all this (see `SF_Npcs.lua`'s header).
- **Healing NPCs** (for abilities like Awakened's Mend): `SF.healNpc(npc, share)` heals an NPC its mod's way, where
  the world is kept: `share` of its full health and its worst open wound. A kind gives `heal(npc, share)` (and
  `healShown(npc, result)` on every client, for a mod whose health sync can't carry a heal); one without heals like
  a player, through the game's body damage, which the caller does. `SF.showNpcHeal(npc, result)` runs `healShown`.
- **Damaging NPCs** (a spell's hit): `SF.damageNpc(npc, attacker, share)` takes `share` of its full health its
  mod's way (`damage` and `damageShown` hooks), killing it, the attacker's kill, at none left: A-Life through its
  simulated health, recorded as a wound (`Health.onEngineHit`), as A-Life weighs every hit as a share; Bandits off
  the body's health on every client; anything else through its body damage (`ReduceGeneralHealth`), as a player.
  `SF.showNpcDamage(npc, result)` runs `damageShown`.
- **Powers** (`SF_Powers.lua`), for abilities that reach into the world, the same for zombies and every NPC mod:
  `SF.charactersInArea(x, y, z, radius, opts)` (a circle or a cone, in sight by default, `mindful` to skip the
  mindless: zombies, whose minds are gone, never answer a power of the mind), `SF.clearLine`, `SF.push` (a timed
  slide that stops at walls), `SF.knockDown`, and timed statuses `SF.applyStatus(target, name, ms, source)`:
  `frozen` (a zombie body is the game's "useless" zombie, a survivor or player body is held in place and kept from
  attacking), `calm` and `fleeing` (powers of the mind, an NPC's own mod's way), and `SF.disarm` (what it holds, taken from its hands; Bandits' brain forgets it too). NPC kinds add `knockDown`, `disarm` and
  `status` hooks to do these their own way. In game: `SFTest.powers()`.
- **Minds, places and things** (`SF_Powers.lua`, `client/.../SF_Sense.lua`): `calm` and `fleeing` work on every NPC
  mod's NPCs: its hits are stopped (the `sf_pacified` hit guard) and a zombie-bodied NPC drops its target (fleeing:
  walked away); Bandits' adapter also turns its hostility off and gives it a run away. `SF.reachPoint` (the
  farthest spot toward a point a body could stand: Blink, Leap; `hop` passes fences), `SF.floorItemNear`,
  `SF.floorItemById`, `SF.takeFloorItem`, `SF.damageCharacter` (zombie health or an NPC's share), and `SF.sense`
  (zombies and NPCs outlined through walls for one local player). In game: `SFTest.minds()`.
- **Channels** (`SF_Channels.lua`): an ability kept up after it's used, paying endurance each moment
  (`SF.registerChannel(abilityId, { maxSeconds, endurancePerSecond, move, tick, stop, clientTick })`, started by
  the ability's server with `SF.startChannel` and its show with `SF.followChannel`). It ends when the ability is
  used again (free, even on cooldown), the caster moves off the spot, runs out of endurance, its time is up, or
  its tick says so. In game: `SFTest.channel()`.
- **NPC Damage from Players** (sandbox, `StyleFramework.NpcDamageFromPlayers`, percent, default 100) scales what
  NPCs take from real players through Style Framework: `SF.damageNpc`'s share and `SF.hitNpc`'s damage
  (`SF.npcDamageScale(attacker)`; 0 leaves them unhurt). Zombies and NPC-on-NPC hits are untouched.
  - **A-Life**: its own wound list (bandaging bleeding or open injuries and reducing severity, as its kits do), its
    bleed-out ended, and its simulated health raised through `ShellSimulation.setHealth` (with a `getHealth()` fallback
    for both heal and damage). `status("fleeing")` invokes A-Life's native `"surrender"` held animation. Server Lua.
  - **Bandits**: the body's health, up to the brain's full health. Bandits' health sync only ever lowers it, so
    every client sets the heal itself (`healShown`).
  - **Knoxbound** (player bodies) and **Echoes** (survivors) heal like players, by their body damage (`SF_NpcEchoes`
    also implements `heal` and `status` for `"calm"` and `"fleeing"` with `PSFearCower = true`).
- `SF.characterAt(x, y, z, radius, wants)` finds the living character nearest a point (any kind, from the
  squares' moving objects), and an [effect](#effects) aimed at an NPC that isn't a zombie body or a real player
  travels by its NPC id (kind `npc`) and is found again near its point.
- **NPC Faction Apply Lists** (`SF_NpcFactions.lua`, `client/.../SF_SandboxFactionPicker.lua`): per-mod apply lists
  let any mod (`SF.registerNpcApplyList(id, { name, description, colour, sandboxOption })`) guarantee its registered NPC
  equipment (`applyList` on `SF.addNpcWeapon`) and ability kits (`applyList` on `SF.registerNpcAbilityKit`) for members
  of chosen NPC factions across loaded NPC mods (Echoes of Humanity, Project A-Life, Bandits, Knoxbound — soft
  compatibility, inert unless the NPC mod is loaded). In Sandbox Settings (new game and admin panel), any option
  registered via `sandboxOption` renders as a pre-populated faction picker dropdown with a list of selected factions and
  per-row Remove buttons, plus a `+` button for custom `kind:factionId` entries.
  - **Echoes of Humanity special Force factions:** EoH's Java-registered Force factions aren't in its Lua
    `contactFactions` table, so if you want to add them to a mod's apply list via `+` (or in the sandbox string), use
    `echoes:jedi` (**The Jedi**) and `echoes:sith` (**The Sith**).
- The adapters install at `OnGameStart` (single player, clients) or `OnServerStarted`, and log
  `[StyleFramework] npc_mod_patched mod=<kind> missing=...` with any patch whose target wasn't found.

## Abilities

Things a player uses on a key, from any mod: Awakened's spells, a sword technique. `shared/StyleFramework/SF_Abilities.lua`
has the full call in its header.

- **One set of slots for every mod.** Three slots, used with `,` `.` `/` by default (Options > Mods > Style
  Framework). Any ability the player knows, from any mod, goes in any slot; an ability is in one slot at most.
- **Nothing is slotted for the player.** Coming to know an ability says so once over their head ("New ability: ...",
  with the Abilities key); they put it in a slot in the **Styles tab's ability picker** (the Abilities key once bound,
  "Abilities" on the right-click menu once one is known, or a SF HK row's ability button). The picker lists every known
  ability under its mod's group, with its cost and cooldown, a button per slot and a Use button (for controller
  players), and scrolls with the mouse wheel. Opened from a SF HK row the target hotkey is known, so **Save / Cancel**
  replace the slot row (Save puts the selected ability in that slot, or takes it out if already there). A mod can open
  it on its own group (`SF.toggleAbilities(character, group)`).
- **The Styles tab is the one page.** `client/StyleFramework/SF_StylePage.lua` shows a section per input — Attack,
  Aiming Stance, Guard, Sneak, Rest and `[Key] — Active <Ability>` for SF HK 1..3 — each with the ability it fires and
  the animation chain or pose it plays. Sections and buttons that don't apply to what the player currently holds are
  hidden automatically (School appears only when holding a focus; Aiming Stance appears only when holding a melee
  weapon; empty placeholder buttons are omitted). Guard, aiming stance (`SF.registerAimPose`, `SF.getAimPose`,
  `SF.setAimPose`, priority 85 with `SFDodging = false` so standing Dodge at priority 95 is never blocked), sneak, and
  rest pickers open the chain editor. Sneak also supports `class = "sneak"` abilities (`SF.knownSneakAbilities`,
  `SF.setSneakAbility`, `SF.sneakAbilityFor`), which fire on the `isSneaking()` false→true edge and auto-select the
  first known sneak ability unless cleared. The SF HK rows are the shared slots; their ability button opens the picker
  on that slot. The old Abilities tab and window are gone; `SF.openAbilitiesTab(character)` and `SF.toggleAbilities`
  open the picker, so mods that called them keep working. A group names its book with `SF.registerAbilityGroup(group,
  { book = "UI_Key" })` (Awakened's is the Spellbook), used as the picker's heading when opened on that group.
- **A slot remembers.** A slot whose ability is unavailable (its mod off, or the ability forgotten) shows
  "unavailable" and keeps the ability's id, so it works again when the ability does.
- **Registering:** `SF.registerAbility{ id, group, name, description, colour, learn or known, range, cost, cooldown,
  inVehicle, projectile, aim, server, show }`. With `class = "block"` it's the guard's instead
  ([Block abilities](#block-abilities)), and with `class = "sneak"` it's the sneak slot's: neither can be slotted in
  HK 1–3. `learn` names a recipe an item teaches (`LearnedRecipes`: the game saves and syncs
  it); `known` is any other test. If `server()` returns `false` (cancelled), the server does not stamp cooldown.
- **Projectiles aim like weapons.** An ability with `projectile = true` follows the aim cursor while the player
  holds the aim (right mouse; on a controller its aim turns the character, and the shot goes the way they face).
  `SF.abilityAimPoint(character, range)` also checks `SF.characterUnderCursor` even when RMB aim is not held, so
  cursor-targeted abilities can lock onto a character directly under the mouse. With the cursor over a character's body
  (zombie, NPC or player: `SF.characterUnderCursor` reads the cursor at several heights, so a chest counts, not just
  the floor at its feet) it aims at that character (`point.target`); otherwise at the floor under the aim reticle, read
  as the game reads it, at the character's chest height (`SF.aimHeight`: `getAimOriginPosZ`): the reticle's ground
  circle, not a tile further up-screen; without the aim held it flies straight ahead, its range. `SF.abilityAimPoint`
  is passed to `aim` as its third argument (`{ x, y, z, aimed, target }`).
- **Sense outlines (`SF.sense`):** solid, non-blinking highlights (`setOutlineHlBlink(playerIndex, false)`) held for
  the full duration without resetting every tick.
- **Costs are resources.** `cost = { endurance = 0.05, mymod_mana = 10 }`, or a function of the character and heavy
  mode. `SF.registerResource(id, { name, get, spend, serverSpend, format })` adds one; `endurance` is built in. A
  resource the server keeps gives `serverSpend`, which takes it there and can refuse the ability.
- **Per-ability cooldowns**, kept on the caster's client and checked again on the server (a reuse within 80% of the
  cooldown is refused there).
- **Using one** (`SF.useAbility`, `SF.useAbilitySlot`): known, off cooldown, alive, out of a vehicle unless the
  ability allows it, enough of each resource; then `aim` on the caster's client, and the ability goes out as an
  [effect](#effects) (`sf:ability:<id>`) that waits for the server's word, which checks it all again. A refusal comes
  back as a translation key, said over the player's head. Heavy mode is passed to `aim` and `cost`.
- **Saved** in the character's modData (`SFAbilities`). Prepared for multiplayer but untested.

## Progression and enhancements

Abilities and items grow with use: a progression track counts points, its thresholds unlock enhancement slots, and
the player puts enhancements in those slots. Both registries are open (any mod adds to them).
`shared/StyleFramework/SF_Enhancements.lua` (`local SF = require "StyleFramework/SF_Enhancements"`).

- **Tracks:** `SF.registerProgressionTrack{ id, thresholds, pointsPerUse, ability, items, itemTags }`.
  `thresholds` is required (sorted on registration; one slot per threshold reached), `pointsPerUse` defaults to 1.
  A track follows an ability (`ability = id`), item full types (`items`) or item tags (`itemTags`).
  `SF.getProgressionTrack(id)` returns the definition; `SF.findTracksForAbility(abilityId)` and
  `SF.findTracksForItem(item)` (an item or a full-type string) return the sorted ids of the tracks that follow it.
- **Enhancements:** `SF.registerEnhancement{ id, name, target }`, where `target` is a track id or a list of them.
  `SF.getEnhancement(id)` returns the definition; `SF.getEnhancementsFor(trackId)` the sorted ids that target a track.
- **Points:** `SF.addProgressionPoints(character, trackId, amount)` (amount defaults to the track's `pointsPerUse`)
  returns `points, unlockedSlots, newlyUnlocked`. `SF.getProgression(character, trackId)` returns
  `{ points, unlockedSlots, maxSlots, nextThreshold }`.
- **Slots:** `SF.equipEnhancement(character, trackId, slotIndex, enhId)` checks the track, the enhancement, its
  target, that the slot is unlocked and that the enhancement isn't already in the track, and returns `true` or
  `false, reason`. `SF.unequipEnhancement(character, trackId, slotIndex)` empties a slot.
  `SF.applyEnhancement(character, trackId, slotIndex, enhId)` sets a slot without the checks or the relay (`enhId`
  `nil` clears it); the relay uses it. `SF.getEquippedEnhancements(character, trackId)` lists equipped ids in slot
  order; `SF.hasEnhancement(character, trackId, enhId)` tells whether one is equipped.
- **Listening:** `SF.onProgressionChanged(function(character, trackId) ... end)` runs after points or slots change
  (a failing listener is printed, not raised).
- **Saved** in the character's modData (`StyleFramework.progression[trackId] = { points, equipped }`). Prepared for
  multiplayer but untested.

## Multiplayer relay

The game doesn't sync animation variables, so the framework does. Every feature ships with its relay, tested
offline with the network stubbed.

- Each client sends its local players' state when it changes: the style in each slot, `SFMove`, `SFHeavy` and `SFGuard`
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
- [Enhancements](#progression-and-enhancements): on a multiplayer client `SF.equipEnhancement` and
  `SF.unequipEnhancement` also send `equipEnhancement` / `unequipEnhancement` (`SF.RelayClient.sendEnhancementChange`,
  `SF.RelayClient.sendUnequipEnhancement`). The server runs the same call for the sending player and, when it
  succeeds, passes `relayEnhancement` / `relayUnequipEnhancement` to every client, which applies it with
  `SF.applyEnhancement`. Prepared for multiplayer but untested.

## Known risks

- B42 shares the player's melee, aim and block states with vanilla. The framework has to take over attacks only
  while a style is active, and leave vanilla combat untouched otherwise.
- AnimSets from several mods all load into the same states. A shared variable namespace and condition rules have
  to keep a style's nodes from outranking each other or vanilla's.
- Multiplayer: the relay is built and tested offline, not in a real multiplayer game. Until it is, it's
  "Prepared for multiplayer but untested."

## Photon Sword's style

Photon Sword's fighting style was a patch mod here (`StyleFrameworkPhotonSword`) until 2026-11-25. Now that Photon
Sword requires the framework, the style ships in Photon Sword itself: `shared/PhotonSword/PS_Style.lua` (style
`photonsword`, slot `both`, items `PhotonSword.PhotonSword`, a three-cut chain and a chain of three heavies), its
AnimSet nodes written by photon_sword's `tools/gen_style_animsets.py`, and the set-aside heavy clips' tool,
`tools/anim/make_style_heavy.py`. The offline tests here still load it from `../photon_sword` as a check of the API
from outside (skipped when that repo isn't there).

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
     move's grip moving the weapon between one hand and both (`SF_Grip.lua`), and guard poses per item. Written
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

## Layout

```
StyleFramework/                 Workshop folder: workshop.txt, preview.png, Contents/mods/StyleFramework/
StyleFrameworkPreview/          Workshop folder of the optional preview companion (ZombieBuddy Java in java/; the
                                jar is built by tools/common/build_java.sh, not committed)
dev/SF_DevKit.lua               sample styles and SFDevKit commands (dev only, deployed as client Lua)
dev/SF_DevKitTest.lua           SFTest.run(): in-game checks of what the offline tests stub
dev/SF_NpcProbe.lua             the NPC probe: logs and test-blocks each way an NPC mod hurts a player (shared Lua)
dev/SF_NpcProbeTest.lua         NPCProbe.run(): its in-game tests, against real NPCs of each mod loaded
tests/offline.lua               offline tests of the core and the patch's style, with the game stubbed (lua5.1)
tests/devkit_testall.lua        offline test of SFDevKit.testAll's sequencing
modtools.conf                   the mods this repo builds (read by the scripts below)
deploy.sh                       copies the mods into ~/Zomboid/mods for testing (--release: without dev files)
release.sh                      checks and builds the Workshop copies into releases/ and ~/Zomboid/Workshop/
tools/gen_move_library.py       writes the move library's and guard poses' AnimSet nodes, SF_MoveLibrary.lua and
                                SF_GuardLibrary.lua from its MOVES, POSES, REST_POSES and SNEAK_POSES tables
tools/build_java_fjl.sh         builds the Preview mod's Java against FJL's ZombieBuddy API (deploy.sh uses it)
tools/gen_art.py                paints the framework's and the Preview mod's preview, poster and icon
                                (Pillow, DejaVu fonts)
tools/common/                   a link to pz_modtools/common: change it there, never here
LICENSE                         MIT
```

`preview.png` and `poster.png` are still the template's images, and must be replaced with our own art before any
release. `poster.png` is also 512x512, where our mods use 256x256.

## Testing

- Everything at once, in game: `SFDevKit.testAll()` runs every powers mod's in-game tests one after another
  (Awakened's `AWKTest`, then Photon Sword's `PSTest` without the A-Life duels, which run on their own with
  `PSTest.run("duel")`), spawning before each one NPC of every loaded NPC mod that has none within 7 tiles
  (`SFDevKit.spawnKind`: a friendly A-Life NPC, a Bandits companion, an Echoes of Humanity civilian, a Knoxbound
  survivor), so the NPC tests run; a mod that isn't loaded or refuses is said once and its tests skip.
  `SFTest.spawns()` checks the spawners alone. `SFTest.guard()` checks the guard's block abilities: the framework's
  block stays out of the slots, is picked for the guard, and with a katana and the guard up blocks a crowbar blow from
  in front (and not from behind). `SFTest.bodies()` checks that a body the game hands out again (its pooled zombies,
  `resetForReuse`) drops what was kept on it (`SF.bodyToken`, `SF.sameBody`). Then it runs each mod's hand-testing setup (spells and powers learned, tainted
  water, sickness, a fever, lost health) and shows totals in a dialog and in `Zomboid/Lua/AllTests.log`. If the player dies, the dev kit writes
  `Zomboid/Lua/DeathReport.log`: the last damage by type, wounds, sickness, the attacker and who was near. A mod joins with
  `SFDevRuns[name] = { order, start, busy, counts, after }`. `SFDevKit.spawnNpc()` on its own spawns the NPC.
- Offline: `lua5.1 tests/offline.lua` (880 checks at the time of writing: the loadout and slots, matching, validation, acceptance lists,
  selection and picks, attacks, the player's chain, the move library, the grip each move drives and guard poses, heavy chains and the per-click gate (with the game's ban flag stubbed), the relay,
  the Styles page's pickers (school, ability, block), the dodge and techniques,
  tags, layers, item skills and effects (with their multiplayer paths), the catalogue,
  a smoke test of the Styles page (its per-input sections, the school and ability pickers), the chain editor and its preview against stubbed UI classes, which shows its code runs but not that it looks
  right, combat (hit guards, NPC kinds, the catchers and the Bandits adapter), the NPC layer (ids, scans, weapons through
  A-Life's loadout, Bandits' brain and EoH's look-over, NPC-on-NPC blocks, reactions and their relay), the guard and its block abilities (the pick, the fallback, the framework's block,
  raising and lowering, the relay), and Photon Sword's style
  (from `../photon_sword`) on the framework: registration, acceptance of only the ignited blade,
  its chain and heavy chain, and no style for the inert hilt), and `luac5.1 -p` on changed Lua.
  Newer tests are modular: every `tests/test_*.lua` returns `function(T)` (the shared `check`, `Player`, `Item`, `SF`
  and friends) and is found and run by `tests/offline.lua` itself, so a new file needs no wiring (progression and
  enhancements, their hooks and relay, the dev kit's log writer).
- `python3 -I tools/common/check_mods.py`.
- In game: `./deploy.sh`, then start with `-debug` and open the Lua console.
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
    unequipping on the player, then puts the player's state back. `SFDevKit.enhancements()` prints each track's
    points, unlocked slots and equipped enhancements; `SFDevKit.grantProgression(trackId, amount)` adds points.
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

## License

MIT. Developed with Claude Code (Anthropic).
