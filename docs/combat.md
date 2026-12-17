# Style Framework: guard, combat and NPCs

Part of the [Style Framework](../README.md) docs.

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
The pose is picked **per hold** on the Styles page (see [Poses](#poses)); without a pick, the item's style's `guard`
(a pose id in its registration). A pose has a grip like a move, and the weapon takes it while the guard is up. The relay
sends `SFGuardPose` with the guard.

### Poses

Guard is one of six kinds of pose, all built the same way by `SF_Poses.lua` (its header has the full reference):
**Guard**, **Rest** (standing still), **Sneak** (crouched still), **Walk**, **SneakWalk** (walking crouched) and
**Aim**. Each has a section on the Styles page, a registry, the player's picks, and a style field naming a default
(`guard`, `rest`, `sneak`, `walk`, `sneakWalk`, `aim`).

- **Stock is the default.** With no pick and no style default, the game's own animation plays. The picker's first entry
  is **Stock**: picking it also overrules a style's default. **Default** forgets the pick.
- **A pick is for a hold:** what's in both hands (`SF.getHold`). `"Base.Katana"` (in one hand or both),
  `"Base.Katana+Base.Torch"`, `"empty+Base.Torch"`. A pair with no pick of its own uses the main item's, when it fits.
- **A pose may say which holds it's made for** (`holds = { ... }`); it's offered and used with nothing else, and works
  with no melee weapon in the main hand. One without `holds` fits whatever the main hand holds.
- **A pose may leave holds out** (`without = { ... }`): any weapon but these, for a general pose with special versions.
- **A pose may have to be earned:** `known = function(character)` and `locked`, what it takes (text, a key or a function).
  Until then the picker lists it greyed with that text, and it can't be picked or used.
- **Rest, sneak and walk poses** show while not aiming, guarding or busy with an action. The weapon takes the pose's
  grip. Running and sprinting stay the game's.
- **Nodes** need the pose's variable (its id) and sit at `m_ConditionPriority` 105: above the game's and above the start
  and stop steps of the mod Hardship: Inertia (100), so a pick holds through them; below a guard pose (120). Rest and
  sneak nodes go in `idle`, walk and sneak walk nodes in `movement`, aim nodes in `aim` at 85 with `SFDodging` false.
- **A walk clip moves the character**, so it must be a whole walk with the game's own motion. Its node plays at
  `SFWalkScale` (`SFSneakWalkScale`), which follows the game's slower walk when overloaded, and needs `inTrees`,
  `isTurningAround` and `SFDodging` false. A limping character keeps the game's limp,
  unless the pose has `limps = true` (its node blends its own limps by `WalkInjury`).
- **Crouched by a wall or low furniture** (`nearWallCrouching`) the game crouches lower. Give a sneak and a sneak walk
  pose a node for each, with `nearWallCrouching` false and true, or the pose gives way to the game's there.
- **Pose blockers** (`SF.addPoseBlocker(id, fn)`) clear every pose while `fn(character)` is true. One is built in: lying,
  crawling or sitting with Hardship: Inertia.
- The library has the game's own idles, sneaking idles, walks and aiming stances (`SF_GuardLibrary.lua`). The relay
  sends every pose shown.

| Function | |
|---|---|
| `SF.isGuarding(character)` | a local player's own state; anyone else's from `SFGuard`, which the relay sets |
| `SF.setGuarding(character, on)` | for a local player (the key does this every update) |
| `SF.onGuardChanged(fn)` | `fn(character, on)` after a local player's guard goes up or down |
| `SF.registerGuardPose(def)`, `SF.getGuardPoseInfo(id)`, `SF.getGuardPoses()` | the pose registry: `{ id, name, group, description, clip, grip }` |
| `SF.setGuardPose(character, hold, id)`, `SF.getGuardPick(character, hold)` | the player's pick for a hold (or an item, or its full type); `SF.STOCK_POSE` for the game's own, nil clears |
| `SF.getGuardPose(character, hold)` | the pose in use for it (nil: the game's own), and whether it's the pick |
| `SF.registerRestPose`, `SF.getWalkPose`, `SF.setAimPose`, ... | the same for `Rest`, `Sneak`, `Walk`, `SneakWalk` and `Aim` |
| `SF.getHold(character)`, `SF.poseFits(pose, hold)`, `SF.isPoseHold(hold)` | what's held, whether a pose fits it, and whether any pose is made for it |
| `SF.restGrip(character, item)` | the grip the item rests in: its walk pose's while walking, else its sneak or rest pose's |
| `SF.addPoseBlocker(id, fn)`, `SF.posesBlocked(character)` | see above |

### Block abilities

`require "StyleFramework/SF_Block"`. A **block ability** is an [ability](abilities.md#abilities) of class `"block"`: what the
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

The chain is the ability's registered `moves`. Players don't pick it: the attack chain is the one chain they build, and
an ability that should follow it reads `SF.getChain(character)`, as Awakened's casts do.
`SFDevKit.tech()` slots the sample Dev: Slash to try by hand. Prepared for multiplayer but untested.

| Function | |
|---|---|
| `SF.getTechniqueChain(character, id)` | a copy of the technique's moves |
| `SF.setTechniqueChain(character, id, chain)` | deprecated: does nothing and returns false (there was a pick per ability) |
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
  hit, serverHits })`, `SF.npcKind`, `SF.isNpc`, `SF.isAnimal`, `SF.isCompanionAnimal`, `SF.mayHitAnimal`, `SF.isRealPlayer`, `SF.hitNpc(npc, attacker, weapon, damage)`.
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
- **Credit for powers** (`SF_Credit.lua`): the game counts neither a kill nor a favourite-weapon hit for anything but
  its own weapon and car hits (`Kill()` adds no kill; the Favourite Weapon is a hit count, the player's mod data
  `Fav:<weapon's name>`, kept by `XpUpdate.onWeaponHitXp`). `SF.damageCharacter`, `SF.damageNpc` and `SF.killNpc`
  credit a real player with each strike (towards the weapon in their hands, `SF.creditItem`: main hand, else the
  other; none bare-handed) and each zombie-bodied kill; `SF.killCharacter(attacker, c, opts)` is `c:Kill(attacker)`
  with the kill credited, for a power that kills outright; `SF.creditHit(attacker, c, killed, opts)` for one that
  sets health itself. `opts.noFavourite`: a bonus on a weapon hit the game counted already. Kept where the world is,
  and passed to the attacker's own client (`sf:credit`). Never for striking a player. In game: `SFTest.credit()`.
- **Powers** (`SF_Powers.lua`), for abilities that reach into the world, the same for zombies and every NPC mod:
  `SF.charactersInArea(x, y, z, radius, opts)` (a circle or a cone, in sight by default, `mindful` to skip the
  mindless: zombies, whose minds are gone, never answer a power of the mind), `SF.clearLine` (over low fences, walls and gates, never tall
  ones), `SF.push` (a timed
  slide that stops at walls), `SF.knockDown`, and timed statuses `SF.applyStatus(target, name, ms, source)`:
  `frozen` (a zombie body is the game's "useless" zombie, a survivor or player body is held in place and kept from
  attacking), `calm` and `fleeing` (powers of the mind, an NPC's own mod's way), `unaware` (a zombie keeps losing track of
  `source`, and only of them), and `SF.disarm` (what it holds, taken from its hands; Bandits' brain forgets it too). NPC kinds add `knockDown`, `disarm` and
  `status` hooks to do these their own way. In game: `SFTest.powers()`.
- **Minds, places and things** (`SF_Powers.lua`, `client/.../SF_Sense.lua`): `calm` and `fleeing` work on every NPC
  mod's NPCs: its hits are stopped (the `sf_pacified` hit guard) and a zombie-bodied NPC drops its target (fleeing:
  walked away); Bandits' adapter also turns its hostility off and gives it a run away. `SF.reachPoint` (the
  farthest spot toward a point a body could stand: Blink, Leap; `hop` passes fences), `SF.floorItemNear`,
  `SF.floorItemById`, `SF.takeFloorItem`, the corpses about a point (`SF.corpsesInArea`, `SF.corpseById`, `SF.corpseId`,
  `SF.removeCorpse`: Awakened's Lay to Rest; in game `SFTest.corpses()`), `SF.damageCharacter` (zombie/animal health or an NPC's share), and `SF.sense`
  (zombies and NPCs outlined through walls for one local player). In game: `SFTest.minds()`.
- **Fading items** (`SF_FadingItems.lua`, `client/.../SF_FadingTooltip.lua`): what a power leaves on the floor that
  the game would have taken away with a corpse (Awakened's Lay to Rest leaves what the dead carried; the game clears a
  corpse's pockets as it rots to bones, and removes the corpse) fades on the corpse removal clock, from the moment
  it's left. `SF.dropFading(square, item, ox, oy, oz, opts)` drops it (as `square:AddWorldInventoryItem`), stamped in
  its mod data before the drop so the clients get the stamp too: it goes after the sandbox's Time Before Corpse
  Removal (`HoursForCorpseRemoval`; 0 there, as the game: it never goes). `opts.hours` and `opts.tip` (a translation
  key for its tooltip line) are the caller's own. Items on the sandbox's Fading Items: Never Fade list
  (`FadingItemsExempt`, written as the game's removal list; empty by default) are dropped unstamped. Removed where
  the world is kept, as the game removes corpses: while loaded (every ten minutes of game time), or as its square
  loads, at most 50 a tick, never inside the game's loading. It fades only lying where it was dropped
  (`SF.isFading`): picked up it's the player's, and dropped again elsewhere it's an ordinary item (on a server the
  pickup is the game's own, with no Lua hook, so the stamp records the exact spot instead). While it fades its
  tooltip says so, never when (`SF.fadingTip`). In game: `SFTest.fading()`.
- **Channels** (`SF_Channels.lua`): an ability kept up after it's used, paying endurance each moment
  (`SF.registerChannel(abilityId, { maxSeconds, endurancePerSecond, hold, move, tick, stop, clientTick })`, started by
  the ability's server with `SF.startChannel` and its show with `SF.followChannel`). It ends when the ability is
  used again (free, even on cooldown), the key is let go (`hold`: true, or `function(caster, data)` deciding for
  each cast), the caster moves off the spot, runs out of endurance, its time is up, or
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
  squares' moving objects), and an [effect](attacks.md#effects) aimed at an NPC that isn't a zombie body or a real player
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

