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
  players), and scrolls with the mouse wheel. Opened from a SF HK row the target hotkey is known, so **Save / Cancel**
  replace the slot row (Save puts the selected ability in that slot, or takes it out if already there). A mod can open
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
- The state also carries the layer of the item in each slot. [Effects](attacks.md#effects) and layer assignments use the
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

