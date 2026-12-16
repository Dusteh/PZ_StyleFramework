-- Moved from tests/offline.lua: "Tags, layers and effects" from its "Layers." sub-section on (layers, hits, the
-- catalogue, effects, abilities, channels, server-side hits); runs (sorted) before test_06_effects.lua. The inline
-- part of the section hands over its objects as T.tags; this file hands T.tags on to test_06 with its player p.
-- mode is only ever changed through the inline closures (tags.setMode/getMode), the clock via T.advanceClock.
-- Stubs getText and the projectile aim globals are put back as inline (also on error).

local check, SF, fire, Player, Item, advanceClock
local setMode, getMode, toServer, toClients, place, Zombie, Effects, crowbar
local clock
local p, focus, plain, hits, zombie, far, ran, sent
local mana, serverMana, dashKnown, textWas, textSaved

-- Runs body(), then restore(), rethrowing any error once the globals are back.
local function guarded(body, restore)
    local ok, err = pcall(body)
    restore()
    if not ok then error(err, 0) end
end

-- Layers.
local function layers()
    check(not pcall(SF.registerLayer, { id = "x", items = { "katana" } }), "layers: items must be types or tags")
    check(not pcall(SF.registerLayer, { id = "x", items = { "tag:sft:focus" }, onHit = 1 }),
        "layers: onHit must be a function")
    check(not pcall(SF.registerLayer, { id = "bad id", items = { "tag:sft:focus" } }), "layers: a bad id is refused")
    SF.acceptLayerItems("sft_fire", { "Base.Crowbar" })
    hits = {}
    SF.registerLayer{ id = "sft_fire", items = { "tag:sft:focus" }, name = "Fire",
        onHit = function(character, target, info) hits[#hits + 1] = { target = target, info = info } end }
    local learned = false
    SF.registerLayer{ id = "sft_secret", items = { "tag:sft:focus" }, known = function() return learned end }
    check(SF.layerAccepts("sft_fire", focus) and not SF.layerAccepts("sft_fire", plain),
        "layers: a tag accepts the tagged item only")
    check(SF.layerAccepts("sft_fire", crowbar), "layers: items accepted before the layer registered count")

    p = Player(20)
    place(p, 10, 10, 77)
    p:carry(focus, plain)
    check(not SF.assignLayer(p, plain, "sft_fire"), "layers: can't go on an item it doesn't accept")
    check(not SF.assignLayer(p, focus, "sft_secret"), "layers: can't assign one the player doesn't know")
    check(not SF.assignLayer(p, focus, "nope"), "layers: can't assign an unknown layer")
    check(SF.assignLayer(p, focus, "sft_fire") and p:getModData().StyleFramework.layer == "sft_fire" and
        SF.getItemLayer(focus, p).id == "sft_fire", "layers: chosen, and kept with the player")
    check(SF.getItemLayer(plain, p) == nil and SF.getChosenLayerId(p) == "sft_fire",
        "layers: the choice applies only to an item the layer accepts")
    local focus2 = Item("Base.Crowbar", { weapon = true, tags = { "base:crowbar" } })
    check(SF.getItemLayer(focus2, p) and SF.getItemLayer(focus2, p).id == "sft_fire",
        "layers: one choice for every item it accepts, not per item")
    check(not SF.chooseLayer(p, "sft_secret") and SF.chooseLayer(p, nil) and SF.getChosenLayerId(p) == nil and
        SF.chooseLayer(p, "sft_fire"), "layers: choose and clear, only known layers")
    focus.modData.focus = false
    check(SF.getItemLayer(focus, p) == nil and SF.getChosenLayerId(p) == "sft_fire",
        "layers: an item that loses its tag drops the layer; the choice stays")
    focus.modData.focus = true
end

-- Variables and hits.
local function variablesAndHits()
    p:hold(focus, focus)
    SF.update(p)
    SF.layerTick(p)
    check(p.vars.SFBothLayer == "sft_fire", "layers: SFBothLayer names the held item's layer")
    zombie = Zombie(5, 11, 10)
    SF.layerHit(p, zombie, focus, 0.5)
    check(#hits == 0, "layers: onHit waits until the game has finished the hit")
    SF.runLayerHits()
    hits = {}
    SF.layerHit(p, zombie, focus, 0.5)
    SF.runLayerHits()
    check(#hits == 1 and hits[1].target == zombie and hits[1].info.slot == "both" and hits[1].info.damage == 0.5
        and hits[1].info.heavy == false, "layers: a hit with the item runs onHit, on the next tick")
    SF.setHeavyMode(p, true)
    hits = {}
    SF.layerHit(p, zombie, focus, 0.5)
    SF.runLayerHits()
    SF.setHeavyMode(p, false)
    check(#hits == 1 and hits[1].info.heavy == true, "layers: a hit with heavy attacks on says so")
    p.shove = true
    SF.layerHit(p, zombie, focus, 0)
    SF.runLayerHits()
    p.shove = false
    SF.layerHit(p, zombie, plain, 0.5)
    SF.runLayerHits()
    check(#hits == 1, "layers: a shove, or a hit with another item, runs nothing")
    p:hold(plain, plain)
    SF.update(p)
    SF.layerTick(p)
    check(p.vars.SFBothLayer == "", "layers: an item without one clears it")
end

-- The catalogue: a layered item is its own entry.
local function catalogue()
    p:hold(focus, focus)
    SF.update(p)
    local list = SF.catalogue(p)
    local focusEntry, plainEntry
    for _, e in ipairs(list) do
        if e.id == "Base.Katana#" .. focus:getID() then focusEntry = e end
        if e.id == "Base.Katana" then plainEntry = e end
    end
    check(focusEntry and focusEntry.key == "Base.Katana" and focusEntry.name == "Katana (Focus)" and
        focusEntry.layers and focusEntry.layers.assigned == "sft_fire", "catalogue: a focus has its own entry")
    check(focusEntry and focusEntry.held.both and plainEntry and not plainEntry.held.both and
        plainEntry.layers == nil, "catalogue: only the focus itself counts as held")
    local names = {}
    for _, e in ipairs(focusEntry.layers.entries) do names[#names + 1] = e.layer.id .. (e.known and "+" or "-") end
    check(table.concat(names, ",") == "sft_fire+,sft_secret-", "catalogue: the layers for it, known or not")
    p:hold(plain, plain)
    SF.update(p)
    for _, e in ipairs(SF.catalogue(p)) do
        if e.id == "Base.Katana#" .. focus:getID() then
            check(not e.held.both, "catalogue: holding another katana doesn't make the focus held")
        end
    end
    p:hold(focus, focus)
    SF.update(p)
end

-- Effects.
local function effects()
    check(not pcall(SF.registerEffect, "x", { server = function() end }), "effects: range is required")
    ran = {}
    SF.registerEffect("sft:burn", { range = 3,
        server = function(caster, target, point, data) ran[#ran + 1] = "server:" .. tostring(data.power) end,
        show = function(caster, target, point, data) ran[#ran + 1] = "show" end })
    check(SF.runEffect(p, "sft:burn", zombie, { power = 2 }) and table.concat(ran, ",") == "server:2,show",
        "effects: single player runs server, then show")
    far = Zombie(6, 30, 10)
    check(not SF.runEffect(p, "sft:burn", far) and #ran == 2, "effects: out of range is refused")
    check(SF.runEffect(p, "sft:burn", nil, { x = p:getX() + 1, y = p:getY(), z = p:getZ() + 3 }),
        "effects: multi-floor point within MAX_FLOOR_REACH (3 floors) is in range")
    check(not SF.runEffect(p, "sft:burn", nil, { x = p:getX() + 1, y = p:getY(), z = p:getZ() + 4 }),
        "effects: point beyond MAX_FLOOR_REACH (4 floors) is out of range")
    check(not SF.runEffect(p, "sft:burn", zombie, { nested = {} }), "effects: data must be flat")
end

-- Multiplayer: the client shows it and sends it; the server checks it, runs it, and passes it on.
local function effectsMultiplayer()
    setMode("client")
    ran = {}
    SF.runEffect(p, "sft:burn", zombie, { power = 3 })
    sent = toServer[#toServer]
    check(table.concat(ran, ",") == "show" and sent.command == "effect" and sent.args.kind == "zombie" and
        sent.args.target == 5, "effects: a client shows it at once and sends it")
    setMode("server")
    ran = {}
    clock = advanceClock(1000)
    sent.args.caster = 999
    fire("OnClientCommand", sent.module, sent.command, p, sent.args)
    local passed = toClients[#toClients]
    check(table.concat(ran, ",") == "server:3" and passed.command == "effect" and passed.args.caster == 77,
        "effects: the server runs it, and passes it on with the sender's own id")
    local count = #toClients
    fire("OnClientCommand", sent.module, sent.command, p, sent.args)
    check(#toClients == count, "effects: the same effect on the same target twice within 300 ms runs once")
    clock = advanceClock(1000)
    local burst = {}
    for i = 1, 9 do burst[i] = Zombie(100 + i, 11, 10) end
    for i = 1, 9 do
        fire("OnClientCommand", sent.module, "effect", p,
            Effects.message("sft:burn", burst[i], { x = 11, y = 10, z = 0 }, {}))
    end
    check(#toClients == count + 8, "effects: a burst of 8 (a shotgun blast) runs, the 9th within 250 ms doesn't")
    count = #toClients
    clock = advanceClock(1000)
    local farArgs = Effects.message("sft:burn", far, { x = 30, y = 10, z = 0 }, {})
    fire("OnClientCommand", sent.module, "effect", p, farArgs)
    check(#toClients == count, "effects: the server refuses one out of range")
    fire("OnClientCommand", sent.module, "effect", p, { effect = "sft:burn", kind = "zombie" })
    check(#toClients == count, "effects: the server refuses a malformed one")

    setMode("client")
    ran = {}
    local other = Player(21)
    function other:isLocalPlayer() return false end
    getPlayerByOnlineID = function(id) if id == 77 then return other end end
    local shownTarget
    SF.getEffect("sft:burn").show = function(caster, target) shownTarget = target ran[#ran + 1] = "show" end
    fire("OnServerCommand", passed.module, passed.command, passed.args)
    check(#ran == 1 and shownTarget == zombie, "effects: other clients show it, on the target they have")
    getPlayerByOnlineID = function(id) if id == 77 then return p end end
    fire("OnServerCommand", passed.module, passed.command, passed.args)
    check(#ran == 1, "effects: the caster's client doesn't show it twice")
end

-- An effect the server may cancel: it waits for the server's word, and a cancelled one shows nowhere.
local function waitForServer()
    local allow = true
    local waited = {}
    SF.registerEffect("sft:chance", { range = 3, waitForServer = true,
        server = function() if not allow then return false end end,
        show = function() waited[#waited + 1] = "show" end })
    setMode("client")
    SF.runEffect(p, "sft:chance", zombie, {})
    local chanceMsg = toServer[#toServer]
    check(#waited == 0 and chanceMsg.args.effect == "sft:chance",
        "effects: waitForServer: the caster doesn't show it yet")
    setMode("server")
    clock = advanceClock(1000)
    local beforeChance = #toClients
    allow = false
    fire("OnClientCommand", chanceMsg.module, chanceMsg.command, p, chanceMsg.args)
    check(#toClients == beforeChance, "effects: the server cancelling it sends it to nobody")
    clock = advanceClock(1000)
    allow = true
    fire("OnClientCommand", chanceMsg.module, chanceMsg.command, p, chanceMsg.args)
    check(#toClients == beforeChance + 1, "effects: allowed, it goes to every client")
    setMode("client")
    getPlayerByOnlineID = function(id) if id == 77 then return p end end
    fire("OnServerCommand", toClients[#toClients].module, toClients[#toClients].command, toClients[#toClients].args)
    check(#waited == 1, "effects: and the caster's client shows it when the server's word comes back")
    setMode("single")
    allow = false
    local okRun, why = SF.runEffect(p, "sft:chance", zombie, {})
    check(not okRun and why == "cancelled" and #waited == 1, "effects: single player: cancelled, it isn't shown")
    allow = true
    setMode("client")
end

-- Abilities: any mod's, in shared slots, costing resources, with per-ability cooldowns.
local function abilitiesSetup()
    setMode("single")
    require "StyleFramework/SF_Abilities"
    textWas, textSaved = getText, true
    getText = getText or function(key, a) return key .. (a ~= nil and (" " .. tostring(a)) or "") end
    p.recipes = {}
    function p:isRecipeKnown(name) return self.recipes[name] == true end
    if not p.getOnlineID then function p:getOnlineID() return 77 end end
    check(not pcall(SF.registerAbility, { id = "sft_x", range = 3, learn = "X" }), "abilities: aim is required")
    check(not pcall(SF.registerAbility, { id = "sft_x", range = 3, aim = function() end }),
        "abilities: learn or known is required")
    check(not pcall(SF.registerAbility, { id = "sft_x", range = 3, learn = "X", aim = function() end,
        cost = { sft_nothing = 1 } }), "abilities: a cost in an unregistered resource is refused")
    mana, serverMana = { [20] = 5 }, true
    SF.registerResource("sft_mana", { name = "UI_SFT_Mana",
        get = function(c) return mana[c.num] or 0 end,
        spend = function(c, amount) mana[c.num] = (mana[c.num] or 0) - amount end,
        serverSpend = function() return serverMana end })
    local used = {}
    SF.registerAbility({ id = "sft_zap", group = "UI_SFT_G1", learn = "SFT_Zap", range = 3,
        cost = { endurance = 0.1, sft_mana = 2 }, cooldown = 2,
        aim = function(c) return zombie end,
        server = function(c, target) used[#used + 1] = "server" end,
        show = function() used[#used + 1] = "show" end })
    dashKnown = false
    SF.registerAbility({ id = "sft_dash", group = "UI_SFT_G2", known = function() return dashKnown end, range = 3,
        cost = function(c, heavy) return { endurance = heavy and 0.3 or 0.05 } end,
        aim = function() return false, "UI_SFT_NoRoom" end })
    check(table.concat((function()
            local g = {} for i, v in ipairs(SF.getAbilityGroups()) do g[i] = v end return g
        end)(), ",") == "UI_SFT_G1,UI_SFT_G2", "abilities: groups in the order registered")
    local okUse, whyUse = SF.useAbility(p, "sft_zap")
    check(not okUse and whyUse == "UI_SF_Ability_Unknown", "abilities: one not known can't be used")
    check(not SF.setAbilitySlot(p, 1, "sft_zap"), "abilities: ... or slotted")
    p.recipes.SFT_Zap = true
    check(SF.getAbilitySlotId(p, 1) == nil and SF.getAbilitySlotId(p, 2) == nil,
        "abilities: learning one slots nothing (the player chooses)")
    okUse, whyUse = SF.useAbilitySlot(p, 1)
    check(not okUse and whyUse == "UI_SF_Ability_EmptySlot", "abilities: an empty slot says so")
    check(SF.setAbilitySlot(p, 1, "sft_zap") and SF.getAbilitySlot(p, 1).id == "sft_zap", "abilities: slotted")
    check(not SF.setAbilitySlot(p, 4, "sft_zap"), "abilities: only " .. SF.ABILITY_SLOTS .. " slots")
    p.stats.ENDURANCE = 1
    clock = advanceClock(5000)
    okUse, whyUse = SF.useAbilitySlot(p, 1)
    check(okUse and table.concat(used, ",") == "server,show",
        "abilities: a slot's ability is used (" .. tostring(whyUse) .. ")")
    check(math.abs(p.stats.ENDURANCE - 0.9) < 1e-9 and mana[20] == 3, "abilities: it spends every resource it costs")
    okUse, whyUse = SF.useAbilitySlot(p, 1)
    check(not okUse and whyUse == "UI_SF_Ability_Recharging" and SF.abilityCooldownLeft(p, "sft_zap") > 0,
        "abilities: its own cooldown")
    clock = advanceClock(2500)
    mana[20] = 1
    local argUse
    okUse, whyUse, argUse = SF.useAbility(p, "sft_zap")
    check(not okUse and whyUse == "UI_SF_Ability_NotEnough" and tostring(argUse):find("UI_SFT_Mana"),
        "abilities: not enough of a resource says which")
    mana[20] = 5
end

-- Slots, and the server checking again.
local function abilitiesRules()
    dashKnown = true
    check(#SF.knownAbilities(p) == 2 and #SF.knownAbilities(p, "UI_SFT_G2") == 1, "abilities: known, by group")
    check(SF.setAbilitySlot(p, 2, "sft_zap") and SF.getAbilitySlotId(p, 1) == nil, "abilities: one slot each at most")
    local okUse, whyUse = SF.useAbility(p, "sft_dash")
    check(not okUse and whyUse == "UI_SFT_NoRoom", "abilities: aim can refuse, with its own message")
    check(SF.abilityCost(p, SF.getAbility("sft_dash"), true).endurance == 0.3,
        "abilities: cost can depend on heavy mode")
    p.recipes.SFT_Zap = nil
    okUse, whyUse = SF.useAbilitySlot(p, 2)
    check(not okUse and whyUse == "UI_SF_Ability_Unavailable" and SF.getAbilitySlotId(p, 2) == "sft_zap",
        "abilities: a slot keeps a forgotten ability's id, and says it's unavailable")
    p.recipes.SFT_Zap = true
    check(SF.getAbilitySlot(p, 2).id == "sft_zap", "abilities: ... which is back when it is")
    p.vehicle = {}
    clock = advanceClock(5000)
    okUse, whyUse = SF.useAbility(p, "sft_zap")
    check(not okUse and whyUse == "UI_SF_Ability_Vehicle", "abilities: not from a vehicle unless it allows it")
    p.vehicle = nil
    -- The server checks again: known, its cooldown, and a resource it keeps.
    setMode("server")
    local zapServer = SF.getEffect("sf:ability:sft_zap").server
    local point = { x = 11, y = 10, z = 0 }
    clock = advanceClock(5000)
    serverMana = false
    check(zapServer(p, zombie, point, {}) == false, "abilities: the server refuses when a resource it keeps says no")
    serverMana = true
    clock = advanceClock(5000)
    check(zapServer(p, zombie, point, {}) ~= false, "abilities: the server takes it")
    check(zapServer(p, zombie, point, {}) == false, "abilities: ... but not again within its cooldown")
    p.recipes.SFT_Zap = nil
    clock = advanceClock(5000)
    check(zapServer(p, zombie, point, {}) == false, "abilities: the server refuses one the caster doesn't know")
    p.recipes.SFT_Zap = true
end

-- Projectiles: at the aim cursor while the aim is held, else straight ahead.
local function projectiles()
    local aimedAt
    SF.registerAbility({ id = "sft_dart", known = function() return true end, range = 5, projectile = true,
        aim = function(c, heavy, at) aimedAt = at return false, "UI_SFT_Stop" end })
    ISCoordConversion = { ToWorld = function() return 20.5, 3.5 end }
    getMouseXScaled, getMouseYScaled = function() return 0 end, function() return 0 end
    function p:getForwardDirection() return { getX = function() return 0 end, getY = function() return 1 end } end
    function p:getJoypadBind() return self.joypad or -1 end
    p.aiming = true
    SF.useAbility(p, "sft_dart")
    check(aimedAt and aimedAt.aimed and aimedAt.x == 20.5 and aimedAt.y == 3.5,
        "abilities: a projectile follows the aim cursor while the aim is held")
    p.aiming = false
    SF.useAbility(p, "sft_dart")
    check(aimedAt and not aimedAt.aimed and aimedAt.x == p.x and aimedAt.y == p.y + 5,
        "abilities: ... and goes straight ahead, its range, when it isn't")
    p.aiming, p.joypad = true, 1
    SF.useAbility(p, "sft_dart")
    check(aimedAt and aimedAt.aimed and aimedAt.x == p.x and aimedAt.y == p.y + 5,
        "abilities: a controller's aim goes the way the character faces")
end

local function abilityGroups()
    SF.registerAbilityGroup("UI_SFT_G1", { book = "UI_SFT_Book" })
    check(SF.getAbilityGroup("UI_SFT_G1").book == "UI_SFT_Book" and SF.getAbilityGroup("UI_SFT_G2").book == nil,
        "abilities: a group can name its book; one that doesn't has none")
    check(not pcall(SF.registerAbilityGroup, "UI_SFT_G1"), "abilities: a group's presentation must be a table")
end

-- Channels: an ability kept up, paying upkeep, ended by using it again, moving, running dry, or time.
local function channels()
    local SFC = require "StyleFramework/SF_Channels"
    local C = SFC._Channels
    local ticks, stops, clientTicks = 0, {}, 0
    SFC.registerAbility({ id = "sft_hold", group = "UI_SFT_G1", known = function() return true end, range = 3,
        cost = { endurance = 0.05 }, cooldown = 5,
        aim = function(c) return c, {} end,
        server = function(c, target, pt, data) SFC.startChannel(c, "sft_hold", nil, data) end,
        show = function(c, target, pt, data)
            if c:isLocalPlayer() then SFC.followChannel(c, "sft_hold", nil, data) end
        end })
    SFC.registerChannel("sft_hold", { maxSeconds = 4, endurancePerSecond = 0.1,
        tick = function() ticks = ticks + 1 end, stop = function(c, t2, d, stopWhy) stops[#stops + 1] = stopWhy end,
        clientTick = function() clientTicks = clientTicks + 1 end })
    local modeWas = getMode()
    setMode("single")
    p.stats.ENDURANCE = 1
    local hx, hy = p.x, p.y
    check(SFC.useAbility(p, "sft_hold") and SFC.isChanneling(p, "sft_hold"),
        "channels: using it starts it on both sides")
    clock = advanceClock(1000)
    C.worldTick(clock)
    C.clientTick(clock)
    check(ticks == 1 and clientTicks == 1 and math.abs(p.stats.ENDURANCE - 0.85) < 1e-6,
        "channels: each tick works on the world, and the client pays its upkeep (a second at 0.1, after 0.05 to start)")
    check(SFC.useAbility(p, "sft_hold") and not SFC.isChanneling(p, "sft_hold") and stops[1] == "released"
        and math.abs(p.stats.ENDURANCE - 0.85) < 1e-6, "channels: used again, it ends, free, even on cooldown")
    clock = advanceClock(6000)
    SFC.useAbility(p, "sft_hold")
    p.x = hx + 1
    clock = advanceClock(100)
    C.clientTick(clock)
    check(SFC.isChanneling(p, "sft_hold"), "channels: carried a tile (a push, an animation's drift), it goes on")
    p.moving = true
    clock = advanceClock(100)
    C.clientTick(clock)
    check(SFC.isChanneling(p, "sft_hold"), "channels: a moment's step doesn't end it")
    clock = advanceClock(300)
    C.clientTick(clock)
    check(stops[2] == "walked" and not SFC.isChanneling(p, "sft_hold"), "channels: walking ends it")
    p.moving = false
    p.x = hx
    clock = advanceClock(6000)
    SFC.useAbility(p, "sft_hold")
    p.x = hx + 2.5
    clock = advanceClock(100)
    C.clientTick(clock)
    check(stops[3] == "moved" and not SFC.isChanneling(p, "sft_hold"), "channels: carried off the spot, it ends")
    table.remove(stops, 3)
    p.x = hx
    clock = advanceClock(6000)
    SFC.useAbility(p, "sft_hold")
    p.stats.ENDURANCE = 0.01
    clock = advanceClock(500)
    C.clientTick(clock)
    check(stops[3] == "spent", "channels: out of endurance, it ends")
    clock = advanceClock(6000)
    p.stats.ENDURANCE = 1
    SFC.useAbility(p, "sft_hold")
    for _ = 1, 5 do clock = advanceClock(1000) C.clientTick(clock) end
    check(stops[4] == "time", "channels: its time up, it ends")
    p.x, p.y = hx, hy
    setMode(modeWas)
end

-- A hit the game decided on the server (as it may for a gun) runs the layer there, and every client shows it.
local function serverHits()
    setMode("server")
    clock = advanceClock(1000)
    hits = {}
    local remotePlayer = Player(22)
    place(remotePlayer, 10, 10, 88)
    function remotePlayer:isLocalPlayer() return false end
    remotePlayer:hold(focus, focus)
    fire("OnClientCommand", "StyleFramework", "layer", remotePlayer, { layer = "sft_fire" })
    check(SF.getChosenLayerId(remotePlayer) == "sft_fire", "layers: the server keeps the layer a client chose")
    SF.layerHit(remotePlayer, zombie, focus, 0.4)
    SF.runLayerHits()
    check(#hits == 1, "layers: on a server, a remote player's hit runs the layer")
    SF.getLayer("sft_fire").onHit = function(character, target) SF.runEffect(character, "sft:burn", target, {}) end
    ran = {}
    local before = #toClients
    SF.layerHit(remotePlayer, zombie, focus, 0.4)
    SF.runLayerHits()
    check(table.concat(ran, ",") == "server:nil" and #toClients == before + 1 and
        toClients[#toClients].args.caster == 88, "effects: run on the server, it's run there and sent to every client")
    fire("OnClientCommand", sent.module, "effect", remotePlayer,
        Effects.message("sft:burn", zombie, { x = 11, y = 10, z = 0 }, {}))
    check(#toClients == before + 1, "effects: the same hit reported by the client too runs once")
    setMode("client")
    local other2 = Player(23)
    place(other2, 10, 10, 99)
    function other2:isLocalPlayer() return false end
    other2:hold(focus, focus)
    SF.layerHit(other2, zombie, focus, 0.4)
    SF.runLayerHits()
    check(#ran == 1, "layers: a client ignores hits by players that aren't its own")
end

-- Takes what this file needs from T, asserting it is there.
local function take(T)
    for _, k in ipairs({ "check", "fire", "Player", "Item", "now", "advanceClock" }) do
        assert(type(T[k]) == "function", "test_05: T." .. k .. " must be a function")
    end
    local tags = T.tags
    assert(type(T.SF) == "table" and T.crowbar ~= nil and type(tags) == "table", "test_05: T.SF, T.crowbar, T.tags")
    for _, k in ipairs({ "setMode", "getMode", "place", "Zombie" }) do
        assert(type(tags[k]) == "function", "test_05: T.tags." .. k .. " must be a function")
    end
    for _, k in ipairs({ "focus", "plain", "toServer", "toClients", "oldInstanceof" }) do
        assert(tags[k] ~= nil, "test_05: T.tags." .. k .. " is missing")
    end
    check, SF, fire, Player, Item, advanceClock = T.check, T.SF, T.fire, T.Player, T.Item, T.advanceClock
    setMode, getMode, place, Zombie, crowbar = tags.setMode, tags.getMode, tags.place, tags.Zombie, T.crowbar
    focus, plain, toServer, toClients = tags.focus, tags.plain, tags.toServer, tags.toClients
    Effects = SF._Effects
    clock = T.now()
    return tags
end

return function(T)
    local tags = take(T)
    layers()
    variablesAndHits()
    catalogue()
    effects()
    effectsMultiplayer()
    waitForServer()
    textSaved = false
    guarded(function()
        abilitiesSetup()
        abilitiesRules()
        local cursorWas, mouseX, mouseY, joyWas = ISCoordConversion, getMouseXScaled, getMouseYScaled, p.getJoypadBind
        guarded(projectiles, function()
            p.aiming, p.joypad, p.getJoypadBind = false, nil, joyWas
            ISCoordConversion, getMouseXScaled, getMouseYScaled = cursorWas, mouseX, mouseY
        end)
        abilityGroups()
        channels()
    end, function() if textSaved then getText = textWas end end)
    serverHits()
    -- What test_06_effects.lua needs: the same objects and closures, now with this file's player.
    T.tags = { p = p, plain = plain, toServer = toServer, oldInstanceof = tags.oldInstanceof, setMode = setMode }
end
