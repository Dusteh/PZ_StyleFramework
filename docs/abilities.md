# Style Framework: abilities and multiplayer

Part of the [Style Framework](../README.md) docs.

## Abilities

Things a player uses on a key, from any mod: Awakened's spells, a sword technique. `shared/StyleFramework/SF_Abilities.lua`
has the full call in its header.

- **One set of slots for every mod.** Three slots, used with `,` `.` `/` by default (Options > Mods > Style
  Framework). Any ability the player knows, from any mod, goes in any slot; an ability is in one slot at most.
- **Nothing is slotted for the player.** Coming to know an ability says so once over their head ("New ability: ...",
  with the Abilities key); they put it in a slot in the **Styles tab's ability picker** (the Abilities key once bound,
  "Abilities" on the right-click menu once one is known, or a SF HK row's ability button). The picker lists every known
  ability under its mod's group, with its cost and cooldown, a button per slot and a Use button (for controller
  players), and scrolls with the mouse wheel. Opened from a SF HK row the target hotkey is known, so **Save / Clear /
  Cancel** replace the slot row: the ability in that slot is picked when it opens, Save puts the picked one there (the
  same one again changes nothing) and Clear empties it. That ability's group comes first and open; the others are folded
  until clicked. A mod can open
  it on its own group (`SF.toggleAbilities(character, group)`).
- **The Styles tab is the one page.** `client/StyleFramework/SF_StylePage.lua` shows a section per input — Attack,
  Guard, Sneak, Aiming, Resting, Walking, Sneak walking and `[Key] — Active <Ability>` for SF HK 1..3 — each with the ability it fires and
  the animation chain or pose it plays. Sections and buttons that don't apply to what the player currently holds are
  hidden automatically (School appears only when holding a focus; Aiming and the walks appear only when holding a melee
  weapon or something with poses of its own; empty placeholder buttons are omitted). Guard, aiming stance (`SF.registerAimPose`, `SF.getAimPose`,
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
  ([Block abilities](combat.md#block-abilities)), and with `class = "sneak"` it's the sneak slot's: neither can be slotted in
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
  [effect](attacks.md#effects) (`sf:ability:<id>`) that waits for the server's word, which checks it all again. A refusal comes
  back as a translation key, said over the player's head. Heavy mode is passed to `aim` and `cost`.
- **Saved** in the character's modData (`SFAbilities`). Prepared for multiplayer but untested.

### Per-item bound ability slots

Items can carry their own bound ability slots (`1..SF.MAX_ITEM_ABILITY_SLOTS`, currently `55`) independently of the
character's shared HK 1–3 slots. Implemented in `shared/StyleFramework/SF_ItemAbilities.lua` and exposed on `SF` when
`shared/StyleFramework/SF_Abilities.lua` loads (`local SF = require "StyleFramework/SF_Abilities"`).

- **Capacity providers:** `SF.registerItemAbilitySlots(id, provider)` registers an open provider
  `function(item, character) -> count`. `id` must be unique (letters, digits and `_`, at most 48 characters).
  `SF.getItemAbilitySlotCount(item, character)` calls every registered provider under `pcall`, floors positive
  results, clamps to `SF.MAX_ITEM_ABILITY_SLOTS`, and returns the highest count (`0` when `item` is `nil` or no
  provider grants slots).
- **Reading slots:** `SF.getItemAbilitySlotId(item, slot)` returns the raw ability id stored in `slot`
  (`1..SF.MAX_ITEM_ABILITY_SLOTS`), or `nil`, even if the ability is currently unavailable or outside current
  capacity. `SF.getItemAbilitySlot(character, item, slot)` returns the registered ability definition only when `slot`
  is within `SF.getItemAbilitySlotCount(item, character)` and the bound ability is registered, known by `character`,
  and slottable (not `class = "block"` or `class = "sneak"`), or `nil` otherwise.
- **Binding slots:** `SF.setItemAbilitySlot(character, item, slot, id)` binds a known slottable ability to `item`'s
  `slot`, or clears it when `id` is `nil`. Returns `true` on success and `false` if `character` or `item` is missing,
  `slot` exceeds the item's current capacity, `id` is not a known slottable ability, or `item` has no modData table.
  Binding deduplicates `id` across the same item's slots (clearing it from any other slot on that item).
- **Using a slot:** `SF.useItemAbilitySlot(character, item, slot)` delegates to `SF.useAbility(character, id)` and
  returns the same values. Returns `false, "UI_SF_Ability_EmptySlot", tostring(slot)` if `character`/`item` is
  missing, `slot` is out of capacity, or the slot is empty; returns `false, "UI_SF_Ability_Unavailable"` if a stored
  id is not currently registered, known, and slottable.
- **Persistence and multiplayer:** bindings live on the item's modData under `SFAbilities.slots[slot]`, so they
  travel with the item. On the server (`isServer()`), `SF.setItemAbilitySlot` calls `syncItemModData(character, item)`
  whenever the item's slots change. Prepared for multiplayer but untested.

## Progression and enhancements

Abilities and items grow with use: a progression track counts points, its thresholds open enhancement slots, and
the player puts enhancements in those slots. Points never teach an ability: that stays with its `learn` or `known`. Both registries are open (any mod adds to
them). The player sees it all in the Styles tab, under Progress > Tracks and enhancements
(`client/StyleFramework/SF_ProgressionView.lua`): the button shows once they have points in a track or know one of its
abilities. The active ability's track comes first with its enhancements open; the others are folded until clicked. The registries and slots are `shared/StyleFramework/SF_Enhancements.lua`; what awards points and
reads enhancements is `SF_Progression.lua` (`local SF = require "StyleFramework/SF_Progression"`).

```lua
SF.registerProgressionTrack{
    id = "mymod_fire", name = "UI_MyMod_Fire", description = "UI_MyMod_Fire_Desc", colour = { 1, 0.5, 0.2 },
    thresholds = { 25, 75, 150 },                        -- an enhancement slot opens at each
    abilities = { mymod_spark = 1, mymod_inferno = 3 },  -- the points a use of each gives
}
SF.registerEnhancement{
    id = "mymod_pierce", name = "UI_MyMod_Pierce", description = "UI_MyMod_Pierce_Desc",
    target = "mymod_fire", abilities = { "mymod_spark" }, stats = { pierce = 1, cost = -25 },
}
-- in mymod_spark's server function:
local bodies = 1 + SF.getAbilityStat(caster, "mymod_spark", "pierce")
```

- **Tracks:** `thresholds` is required (sorted on registration). A track follows abilities (`abilities`, a map to
  points or a list of ids, each `pointsPerUse`, 1 by default; or `ability = id` for one), item full types (`items`) or
  item tags (`itemTags`). `SF.getProgressionTrack(id)` returns the definition, `SF.getProgressionTracks()` the ids in
  the order they were registered; `SF.findTracksForAbility(abilityId)` and `SF.findTracksForItem(item)` (an item or a
  full-type string) the sorted ids of the tracks that follow it.
- **What gives points:** doing something with it. An ability's use counts once its effect has run and affected something
  (block and sneak abilities count too); each swing with one of a track's items counts once, when it strikes a body.
  A refused use, a cast at nothing, a missed swing and a shove give none. An ability's `server` function says so:
  `return SF.NO_TARGET` when there was nothing to work on (it's still paid for and shown); for work that comes later (a
  bolt's landing), return that and call what `SF.awardOnce(caster, abilityId)` gave when it's done: the first call
  awards. A technique's `onHit` counts at its first hit. The **Progression Rate** sandbox option scales points (0:
  nobody earns any). `SF.awardAbilityProgression(character, abilityId)` gives one use's points for an
  ability whose work the framework doesn't see (Awakened's Recall, on arriving), and
  `SF.awardProgression(character, trackId, amount)` any: both where the world is kept. Never NPCs.
- **Enhancements:** `target` is a track id or a list of them; `abilities` narrows it to some of the track's. `stats`
  are numbers (or functions returning one) under names, added up over what's equipped. The framework applies `cost` and
  `cooldown` (percent; never below a tenth); a mod reads its own with `SF.getAbilityStat(character, abilityId, stat)`
  or, for what isn't an ability, `SF.getTrackStat(character, trackId, stat)` (both 0 with none). They're known to the
  server and the player's own client: what other clients must draw goes in the effect's data.
  `SF.getEnhancement(id)` returns the definition; `SF.getEnhancementsFor(trackId)` the sorted ids that target a track.
- **Points:** `SF.getProgression(character, trackId)` returns `{ points, unlockedSlots, maxSlots, nextThreshold }`.
  `SF.addProgressionPoints(character, trackId, amount)` adds unscaled points and returns `points, unlockedSlots,
  newlyUnlocked`; `SF.setProgressionPoints(character, trackId, points, quiet)` sets them. Neither is sent anywhere: use
  the award functions for play.
- **Slots:** `SF.equipEnhancement(character, trackId, slotIndex, enhId)` checks the track, the enhancement, its
  target, that the slot is unlocked and that the enhancement isn't already in the track, and returns `true` or
  `false, reason`. `SF.unequipEnhancement(character, trackId, slotIndex)` empties a slot.
  `SF.applyEnhancement(character, trackId, slotIndex, enhId)` sets a slot without the checks or the relay (`enhId`
  `nil` clears it); the relay uses it. `SF.getEquippedEnhancements(character, trackId)` lists equipped ids in slot
  order; `SF.hasEnhancement` and `SF.getEnhancementSlot(character, trackId, enhId)` tell whether and where one is
  equipped; `SF.getFreeEnhancementSlot(character, trackId)` the first open, empty slot.
- **Listening:** `SF.onProgressionChanged(function(character, trackId, oldPoints, newPoints) ... end)` runs after points
  or slots change (the points are `nil` when only a slot did; a failing listener is printed, not raised).
- **Saved** in the character's modData (`StyleFramework.progression[trackId] = { points, equipped }`). Prepared for
  multiplayer but untested.

## Masteries

A mastery is one overall skill for a whole mod's abilities: a real game skill, 0 to 10, in the Skills panel (Awakened's
**Magick**). Using the abilities trains it, and its level scales whatever the mod likes: power, reach, chances, how big the
effects look. It comes on top of tracks and enhancements. `shared/StyleFramework/SF_Mastery.lua`.

The mod adds the skill in its `42/media/perks.txt`, with `IGUI_perks_<translation>` and `IGUI_perks_<id>_Description` in
`IG_UI.json`. Pick an id no other mod has: `Magick` and `Magic` are taken by Wizardry and Dead Magic.

```lua
SF.registerMastery{
    id = "mymod_mastery", perk = "MyModMastery",
    points = function(abilityId) return 2 end,           -- or a map; what a use is worth, nil for none
    xp = function() return 10 end,                       -- experience a point
    scales = { power = function(level) return 1 + level * 0.1 end },
}
local power = SF.masteryScale(character, "mymod_mastery", "power")
```

- **Training:** each use that had an effect is awarded where the world is kept, with the tracks' points.
  `SF.awardMastery(character, id, points)` gives it for anything else (Awakened's enchanting). The game takes it from
  there: a skill without a boost gets a quarter of the experience, books and traits count, and it tells the player's client.
- **NPCs** are always level 0, so every scale is as at the start.
- **Other clients** don't need the caster's level: the server works the scales out and puts them in the ability's `data`.
- **Opening things at a level:** `known = SF.hasMastery("mymod_mastery", 8)` on an ability or a pose.
- **Items:** `SF.addItemSkill(fullType, "MyModMastery")` makes the level count for what an item's hits do.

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
- The state also carries the layer of the item in each slot. [Effects](attacks.md#effects) and layer assignments use the
  same module (commands `effect` and `layer`), checked on the server as described there.
- [Enhancements](#progression-and-enhancements): on a multiplayer client `SF.equipEnhancement` and
  `SF.unequipEnhancement` also send `equipEnhancement` / `unequipEnhancement` (`SF.RelayClient.sendEnhancementChange`,
  `SF.RelayClient.sendUnequipEnhancement`). The server runs the same call for the sending player and, when it
  succeeds, passes `relayEnhancement` / `relayUnequipEnhancement` to every client, which applies it with
  `SF.applyEnhancement`; when it refuses, it sends that player how the track stands. Points are the server's: it
  awards casts itself, and swings from the hits it applies itself (`OnWeaponHitCharacter` on the server, at most one
  each 250 ms, judged by what the server sees in their hand); a client never asks, and an old `progressHit` is
  ignored. After each award, and for every track on `hello`, it sends the player alone
  `progress` (points and slots), which their client takes over its own. Prepared for multiplayer but untested.
- Shrine summons (`SF_Summon.lua`): a client asks with `shrineSummonRequest`, naming only the online player to
  summon. The server ignores any place or `allowDecline` in the message: it refuses unless the sender stands at a
  shrine (`SF.findNearbyShrine`, 2.2 tiles) and the target is another online player, hears one request per sender
  every 10 s, and offers the target (`shrineSummonOffer`) the sender's own position, always with the choice to
  decline. The offered client moves only for numeric coordinates. Forced summons happen only in single player.
  Prepared for multiplayer but untested.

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

