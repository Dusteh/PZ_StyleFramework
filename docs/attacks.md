# Style Framework: attacks, layers and effects

Part of the [Style Framework](../README.md) docs.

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
  `window` seconds of the last swing ending (a mod's chain source can give its own window: `SF.registerChainSource`'s
  `fn` returns the chain, its name and the seconds). Letting go of aim doesn't restart it: a player clicking without holding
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
- **Doing something with each swing:** `SF.registerSwing("mymod_cut", fn)` calls `fn(character, weapon, kind)` once
  for each swing a local player starts, on the tick after the game's `OnWeaponSwing`. `kind` is `"shove"`, `"floor"` or
  `"attack"`. Use it rather than `OnWeaponSwing`: the game fires that for a shove too (the shove key, or a mod shoving,
  as Push Vehicle does), and sets its shove flag only after. `fn` runs before the chain moves on, so `SF.getNextMove` is
  still the move this swing plays. `SF.swingKind(character)` gives the same answer from that tick on. Awakened's
  artifact casts, Photon Sword's heavy cuts and the framework's techniques all skip shoves this way.
- **Holding attacks back:** `SF.registerAttackHold("mymod_wand", fn)` keeps a local player from attacking while
  `fn(character, keptDown)` gives true, with the same ban. `keptDown` is true while the button has been down since the
  last swing. A second value, an ability's id, shows that ability's recharge over the player's head. A button kept down
  attacks as soon as the hold ends, and the chain goes on from where it was: its window doesn't run while attacks are
  held. The game's shove key isn't held. `fn` is asked on every update, so it must be quick. Awakened holds attacks this
  way while the spell they cast recharges. Nothing is sent: a swing that isn't made needs no relay.
  Some mods clear the ban on every player update, whoever set it (Horse, while you aren't riding), so the framework puts
  it back in a handler that runs after every other mod's (`SF.keepAttackBan`).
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
- Beyond swings: abilities on keys ([Abilities](abilities.md#abilities): spells and instant techniques) and the guard's
  [block abilities](combat.md#block-abilities) are in. Still to come: techniques that play a chain of moves (an ability whose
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
- at rest (not aiming, not guarding), the weapon takes its rest or walk pose's grip (see [Poses](combat.md#poses)), so the hands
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
- **Other mods' moves:** `SF.registerMove{ id = "mymod.spin_cut", name, group, description, clip, grip, clipFor }`,
  shipping a node like the library's (needing only `SFMove = "mymod.spin_cut"`). Ids carry a mod prefix and a dot,
  which a style's own move names can't have, so they never collide.
- **The editor** (the Styles page's Chain button, `SF_ChainEditor.lua`): the swings (six shown at a time; the mouse wheel scrolls them; **Add swing** copies the
  selected one after it, up to the limit, **Remove swing** takes it out, down to one), and the moves under their
  groups, each with its grip. Click a swing, then a move: the move goes in that swing and the next is selected.
  **Save** keeps the chain, **Default** fills the swings with the held item's own (to save or change),
  **Cancel** changes nothing. The same window, with one slot,
  picks a hold's guard pose.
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
| `SF.getCombo(character)` | the steps the swings go through now, their source (`"player"`, a style id or a chain source's) and the window its chain source gives, if any |
| `SF.registerSwing(id, fn)`, `SF.swingKind(character)` | `fn(character, weapon, kind)` for each swing a local player starts, the tick after it starts; kind `"shove"`, `"floor"` or `"attack"` |
| `SF.registerAttackHold(id, fn)`, `SF.attacksHeld(character)` | keeps a player from attacking while `fn` says so; whether one does now, and the ability it waits for |
| `SF.getNextStep(character)`, `SF.isSwinging(character)` | the step the next swing plays (its grip included); whether a swing is playing |
| `SF.wantedGrip(character)`, `SF.applyGrip(character, grip)` | the grip the weapon should be in now; moving it there, if the rules allow |

### Limits for now

- Styles are chosen only for local players. In multiplayer, other players' styles and moves reach every client
  through the [relay](abilities.md#multiplayer-relay), so their animations show; NPCs get no style.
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
| `SF.addItemSkill(fullType, perkName)` | one more skill that counts for a type, beside its own (the best level wins), by its name in `Perks`: a mod's mastery, say |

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
-- SF.edgeBlocks(from, to, dx, dy) (what stops a shot: low fences don't), SF.lowEdge(from, to, dx, dy),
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

