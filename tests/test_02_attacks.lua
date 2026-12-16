-- Moved from tests/offline.lua: from "Heavy chains and the per-click gate" on (heavy chains, the multiplayer
-- relay, failing styles) and the top of "Moves and chains of the player's own" (up to "The same chain on another
-- weapon"); runs (sorted) before test_03_moves.lua, which gets its T.moves from here. The relay's network globals
-- (isClient, sendClientCommand, ...) stay set, as inline.

local check, SF, Item, Player, here, spear, fire, active, printed, advanceClock
local p, hammer, swings
local Relay, mode, toServer, toClients, byOnlineID, me
local media, pipe, torch, gun

-- Heavy chains and the per-click gate ------------------------------------------------------------------------------

local function heavyRefusedAndSetup()
    local function refused(heavy, why)
        check(not pcall(SF.registerStyle, { id = "hc_bad", slot = "both", items = { "Base.Spear" },
            attacks = { combo = { "c1" }, heavy = heavy } }), "heavy refused: " .. why)
    end
    refused({ move = "h", combo = { "h1" } }, "move and combo together")
    refused({ combo = {} }, "an empty combo")
    refused({ combo = { "h 1" } }, "a move name with a space")
    refused({ endurance = 0.1 }, "neither move nor combo")
    refused({ combo = { "h1" }, endurance = 2 }, "a cost above 1")

    swings = {}
    SF.registerStyle{ id = "hc_sledge", slot = "both", items = { "Base.Sledgehammer" },
        attacks = { combo = { "s1", "s2" }, window = 1.0,
            heavy = { combo = { "h1", "h2", "h3" }, endurance = 0.1, fatigue = 0.01 },
            onSwing = function(_, _, move) swings[#swings + 1] = move end } }
    hammer = Item("Base.Sledgehammer", { weapon = true, twoHand = true })
    p = Player(10)
    SF.initVariables(p)
    p:hold(hammer, hammer)
    p.aiming = true
    SF.update(p)
    SF.attackTick(p)
end

-- A click: press, swing, finish. With continuous off, holding after it bans attacking until release.
local function click()
    SF.attackInput(p, true, false)
    SF.attackSwing(p, hammer)
    advanceClock(100)
    SF.attackTick(p)
    advanceClock(400)
    SF.attackFinished(p, hammer)
end

local function heavyClicks()
    SF.setHeavyMode(p, true)
    check(p.vars.SFMove == "h1", "heavy chain: the first heavy is ready")
    local endurance, fatigue = p.stats.ENDURANCE, p.stats.FATIGUE
    click()
    check(p.vars.SFMove == "h2" and p.banned, "a click fires the first heavy; holding after it bans attacking")
    SF.attackInput(p, true, false)
    SF.attackTick(p)
    check(p.banned and p.vars.SFMove == "h2", "held: the ban stays and the next heavy waits")
    SF.attackInput(p, false, false)
    check(not p.banned, "release lifts the ban")
    click()
    check(p.vars.SFMove == "h3", "the next click fires the next heavy")
    SF.attackInput(p, false, false)
    click()
    check(p.vars.SFMove == "h1", "the heavy chain runs through and starts over")
    check(table.concat(swings, ",") == "h1,h2,h3", "onSwing gets each heavy")
    check(math.abs(p.stats.ENDURANCE - (endurance - 0.3)) < 1e-9 and
        math.abs(p.stats.FATIGUE - (fatigue + 0.03)) < 1e-9, "every heavy swing costs its endurance and fatigue")
    SF.attackInput(p, false, false)
end

local function heavyGate()
    -- The game's own ban is never cleared by us, and a ban we set is kept while the gate holds.
    p:setBannedAttacking(true) -- as a vanilla timed action would
    SF.attackInput(p, true, false)
    SF.attackTick(p)
    check(p.banned, "a ban the game set stays while we gate too")
    SF.attackInput(p, false, false)
    check(p.banned, "release doesn't clear a ban the game set")
    p:setBannedAttacking(false)
    click()
    p:setBannedAttacking(false) -- as a vanilla UI page would, mid-gate
    SF.attackInput(p, true, false)
    check(p.banned, "while the gate holds, a ban we own is set again if the game clears it")
    SF.attackInput(p, false, false)
    check(not p.banned, "and lifted on release")

    -- Continuous on: held swings chain heavies, no ban.
    SF.attackInput(p, false, true)
    SF.attackInput(p, true, true)
    SF.attackSwing(p, hammer)
    advanceClock(100)
    SF.attackTick(p)
    advanceClock(400)
    SF.attackFinished(p, hammer)
    SF.attackInput(p, true, true)
    SF.attackTick(p)
    check(not p.banned and p.vars.SFMove == "h3", "continuous on: held swings chain heavies, no ban")
    SF.setHeavyMode(p, false)
    check(not p.banned and p.vars.SFMove == "s1", "heavy off: the ban lifts and the normal chain is ready")
    p:hold(nil, nil)
    SF.update(p)
end

-- Multiplayer relay ------------------------------------------------------------------------------------------------

local function relayCleanAndStubs()
    Relay = require "StyleFramework/SF_Relay"
    check(Relay.clean({ primary = "a b" }) == nil, "relay: a malformed id is refused")
    check(Relay.clean({ move = string.rep("x", 65) }) == nil, "relay: an overlong value is refused")
    check(Relay.clean({ id = "7" }) == nil, "relay: a non-number id is refused")
    check(Relay.clean("nope") == nil, "relay: a non-table is refused")
    local c = Relay.clean({ both = "sf_dev_katana", move = "cut1", heavy = "yes" })
    check(c and c.primary == "" and c.heavy == false, "relay: missing fields are empty, heavy only true when true")

    -- One server and two clients, in one Lua state: the network calls are stubbed, and each side's handlers are
    -- loaded from the mod's own files.
    local lua = here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/"
    mode = "client"
    isClient = function() return mode == "client" end
    isServer = function() return mode == "server" end
    toServer, toClients = {}, {}
    sendClientCommand = function(player, module, command, args)
        toServer[#toServer + 1] = { player = player, module = module, command = command, args = args }
    end
    sendServerCommand = function(a, b, c3, d)
        if type(a) == "string" then
            toClients[#toClients + 1] = { module = a, command = b, args = c3 }
        else
            toClients[#toClients + 1] = { to = a, module = b, command = c3, args = d }
        end
    end
    byOnlineID = {}
    getPlayerByOnlineID = function(id) return byOnlineID[id] end
    dofile(lua .. "server/StyleFramework/SF_RelayServer.lua")
    dofile(lua .. "client/StyleFramework/SF_RelayClient.lua")
end

-- A mod loaded after us clears the game's attack ban on every player update (Horse does, while you aren't riding): the
-- ban must still stand when the game reads it, right after the event.
local function banKept()
    -- The real client file, over stubs of what it reads from the game; its handlers are taken off again at the end.
    local before, sent = {}, #toServer
    local names = { "OnPlayerUpdate", "OnGameStart", "OnWeaponHitCharacter", "OnWeaponSwing", "OnPlayerAttackFinished",
        "OnKeyPressed", "OnKeyStartPressed", "OnCreatePlayer" }
    for _, name in ipairs(names) do
        before[name] = { unpack(Events[name].fns) }
    end
    local realOptions = package.loaded["StyleFramework/SF_Options"]
    local realMouse, realKeyboard = isMouseButtonDown, Keyboard
    package.loaded["StyleFramework/SF_Options"] = {}
    isMouseButtonDown = function() return false end
    Keyboard = Keyboard or { KEY_NONE = 0 }
    dofile("StyleFramework/Contents/mods/StyleFramework/42/media/lua/client/StyleFramework/SF_AttackInput.lua")
    local rider, holding = Player(11), true
    function rider:isBannedAttacking() return self.banned == true end
    function rider:setBannedAttacking(on) self.banned = on end
    rider:hold(spear, spear)
    SF.registerAttackHold("test_ban_kept", function(c) return c == rider and holding end)
    local function horse(c) if c == rider then c:setBannedAttacking(false) end end
    Events.OnPlayerUpdate.Add(horse)
    fire("OnPlayerUpdate", rider)
    check(not rider.banned, "attack hold: a mod loaded later clears the ban (before the game starts)")
    fire("OnGameStart")
    for _ = 1, 3 do
        fire("OnPlayerUpdate", rider)
        check(rider.banned, "attack hold: it stands after every mod's update, whoever clears it")
    end
    holding = false
    fire("OnPlayerUpdate", rider)
    check(not rider.banned, "attack hold: over, the ban is gone")
    -- A technique's swings: a shove (the shove key, or Push Vehicle's shove) uses none up; an attack does.
    local techniques, used = SF._Techniques, 0
    local realOnSwing = techniques.onSwing
    techniques.onSwing = function() used = used + 1 end
    fire("OnWeaponSwing", rider, spear)
    rider.shove = true
    fire("OnPlayerUpdate", rider)
    fire("OnPlayerAttackFinished", rider, spear)
    rider.shove = false
    check(used == 0, "techniques: a shove uses no swing up")
    fire("OnWeaponSwing", rider, spear)
    check(used == 0, "techniques: an attack is counted the tick after it starts")
    fire("OnPlayerUpdate", rider)
    fire("OnPlayerAttackFinished", rider, spear)
    check(used == 1, "techniques: an attack uses a swing up")
    techniques.onSwing = realOnSwing
    for _, name in ipairs(names) do
        Events[name].fns = before[name]
    end
    package.loaded["StyleFramework/SF_Options"], isMouseButtonDown, Keyboard = realOptions, realMouse, realKeyboard
    while #toServer > sent do table.remove(toServer) end
end

local function relaySendAndPass()
    me = Player(9)
    function me:getOnlineID() return 42 end
    me:hold(spear, spear)
    me.aiming = true
    SF.update(me)
    SF.attackTick(me)
    fire("OnPlayerUpdate", me)
    check(#toServer == 1 and toServer[1].command == "state" and toServer[1].args.both == "atk_spear" and
        toServer[1].args.move == "s1", "relay: a local player's state goes to the server")
    fire("OnPlayerUpdate", me)
    check(#toServer == 1, "relay: an unchanged state isn't sent again")
    SF.setHeavyMode(me, true)
    fire("OnPlayerUpdate", me)
    check(#toServer == 2 and toServer[2].args.heavy == true and toServer[2].args.move == "big",
        "relay: a change is sent")

    -- The server stamps the sender's id and passes it on; ids claimed in the message are ignored.
    mode = "server"
    toServer[2].args.id = 999
    fire("OnClientCommand", toServer[2].module, toServer[2].command, me, toServer[2].args)
    check(#toClients == 1 and toClients[1].to == nil and toClients[1].args.id == 42,
        "relay: the server passes the state to every client, with the sender's own id")
    fire("OnClientCommand", Relay.MODULE, "state", me, { both = "bad id!" })
    check(#toClients == 1, "relay: the server drops a malformed state")

    -- Another client: the remote player gets the variables, and they're set again later.
    mode = "client"
    local other = Player(10)
    function other:isLocalPlayer() return false end
    byOnlineID[42] = other
    fire("OnServerCommand", toClients[1].module, toClients[1].command, toClients[1].args)
    check(other.vars.SFBothStyle == "atk_spear" and other.vars.SFMove == "big" and other.vars.SFHeavy == true and
        other.vars.SFActive == true and other.vars.SFPrimaryStyle == "", "relay: the remote player's variables")
    other.vars.SFMove = "lost"
    for _ = 1, 30 do fire("OnTick") end
    check(other.vars.SFMove == "big", "relay: remote states are set again every 30 ticks")
    byOnlineID[42] = me
    me.vars.SFMove = "mine"
    fire("OnServerCommand", toClients[1].module, toClients[1].command, toClients[1].args)
    check(me.vars.SFMove == "mine", "relay: a local player's own variables are never overwritten")
end

local function relayJoinAndSingle()
    -- A client joining says hello, and gets every state the server holds, just for it.
    local joiner = Player(11)
    fire("OnCreatePlayer", 0, joiner)
    check(toServer[#toServer - 1].command == "hello" and toServer[#toServer].command == "layer",
        "relay: a new local player says hello, and sends its chosen layer again")
    mode = "server"
    local before = #toClients
    fire("OnClientCommand", Relay.MODULE, "hello", joiner, {})
    check(#toClients == before + 1 and toClients[#toClients].to == joiner and toClients[#toClients].args.id == 42,
        "relay: hello is answered with every state, to that client only")
    local sender = Player(3)
    function sender:isLocalPlayer() return false end
    function sender:getOnlineID() return 77 end
    check(not SF.isHeavyMode(sender), "relay: a remote player isn't heavy before any state")
    fire("OnClientCommand", Relay.MODULE, "state", sender, { both = "", primary = "", secondary = "", move = "",
        heavy = true, primaryLayer = "", secondaryLayer = "", bothLayer = "" })
    check(SF.isHeavyMode(sender), "relay: the server's copy of the sender gets its state, so it knows heavy mode")

    -- Single player: nothing is sent, and the server side does nothing.
    mode = "single"
    local count = #toServer
    SF.setHeavyMode(me, false)
    fire("OnPlayerUpdate", me)
    check(#toServer == count, "relay: single player sends nothing")
    local clients = #toClients
    fire("OnClientCommand", Relay.MODULE, "state", me, { both = "x" })
    check(#toClients == clients, "relay: the server side does nothing outside a server")
    me:hold(nil, nil)
    SF.update(me)
end

-- Failing styles -----------------------------------------------------------------------------------------------

local function failingStyles()
    SF.registerStyle{ id = "broken", slot = "both", items = { "empty" }, priority = 50,
        matches = function() error("boom") end }
    local fp = Player(3)
    fp:hold(nil, nil)
    SF.update(fp)
    check(active(fp, "both") == "fists", "a style whose matches fails is passed over")
    SF.refresh(fp)
    local reports = 0
    for _, line in ipairs(printed) do
        if line:find("broken: matches failed", 1, true) then reports = reports + 1 end
    end
    check(reports == 1, "a failure is reported once")

    local warnings = 0
    for _, line in ipairs(printed) do
        if line:find("unknown weapon category mymod:nothing", 1, true) then warnings = warnings + 1 end
    end
    check(warnings == 1, "an unknown category is warned about once")
end

-- Moves and chains of the player's own (SF_Moves.lua, SF_MoveLibrary.lua) -------------------------------------

-- Each library move has its node: needing SFMove = its id, naming its clip, with the hit check.
local function hasOwnNode(move, file)
    local text = io.open(file):read("*a")
    return text:find("<m_AnimName>" .. move.clip .. "</m_AnimName>", 1, true)
        and text:find("AttackCollisionCheck", 1, true)
        and text:find("<m_ConditionPriority>10</m_ConditionPriority>", 1, true)
        and not text:find("SFBothStyle", 1, true) and not text:find("SFPrimaryStyle", 1, true)
end

local function movesLibrary()
    require "StyleFramework/SF_MoveLibrary"
    require "StyleFramework/SF_GuardLibrary"
    require "StyleFramework/SF_Grip"
    media = here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/"
    local library = SF.getMoves()
    check(#library == 24, "the library has the game's 24 swings (" .. #library .. ")")
    local nodes = 0
    for _, move in ipairs(library) do
        for line in io.popen('grep -l "<m_Value>' .. move.id .. '</m_Value>" "' .. media ..
            'AnimSets/player/melee/library/"*.xml'):lines() do
            if hasOwnNode(move, line) then
                nodes = nodes + 1
            end
        end
    end
    check(nodes == #library, "every library move has its own node, needing only SFMove, " ..
        "with the condition priority that beats the game's " ..
        "swings (" .. nodes .. ")")

    check(not pcall(SF.registerMove, { id = "nodot" }), "a move id needs a mod prefix and a dot")
    check(not pcall(SF.registerMove, { id = "sf.2h_side" }), "a move id can't be registered twice")
    check(not pcall(SF.registerMove, { id = "my mod.cut" }), "a move id is letters, digits, _ . -")
    SF.registerMove{ id = "mymod.spin", name = "Spin", group = "My mod" }
    check(SF.getMove("mymod.spin").name == "Spin" and SF.getMoves()[25].id == "mymod.spin", "other mods add moves")
end

local function movesStyles()
    pipe = Item("Base.Pipe", { name = "Pipe", weapon = true })
    SF.registerStyle{ id = "chain_pipe", slot = "both", items = { "Base.Pipe" },
        attacks = { combo = { "p1", "p2", "p3" }, heavy = { move = "pbig" } } }
    SF.registerStyle{ id = "chain_fixed", slot = "both", items = { "Base.FixedPipe" },
        attacks = { combo = { "f1" }, customChain = false } }
    SF.registerStyle{ id = "chain_none", slot = "secondary", items = { "Base.Pipe" } }
    check(not pcall(SF.registerStyle, { id = "chain_bad", slot = "both", items = { "Base.Pipe" },
        attacks = { combo = { "x" }, customChain = "yes" } }), "customChain must be a boolean")
    check(not pcall(SF.registerStyle, { id = "chain_bad", slot = "both", items = { "Base.Pipe" },
        attacks = { combo = { "x" }, clips = { x = 3 } } }), "attacks.clips must name clips")
    check(not pcall(SF.registerMove, { id = "mymod.badgrip", grip = "three" }), "a move's grip is one, two or nil")
    check(SF.canCustomizeChain("chain_pipe") and not SF.canCustomizeChain("chain_fixed")
        and not SF.canCustomizeChain("chain_none") and not SF.canCustomizeChain("nope"),
        "a chain may use a style's moves unless it says customChain = false")
    check(SF.getMove("sf.1h_side").grip == "one" and SF.getMove("sf.knife_stab").grip == "one" and
        SF.getMove("sf.2h_side").grip == "two" and SF.getMove("sf.spear_thrust").grip == "two",
        "library moves carry their grip: one-handed and knife swings the main hand, the rest both hands")
    local own = SF.resolveMove("chain_pipe:p2")
    check(own and own.move == "p2" and own.grip == "two" and own.style == "chain_pipe",
        "a style's own move is \"<style>:<move>\", with its style's slot as its grip")
    check(SF.resolveMove("chain_pipe:nope") == nil and SF.resolveMove("gone.move") == nil,
        "unknown moves don't resolve")
end

local function movesOffered()
    p = Player(31)
    local offered = SF.chainMoves(p)
    local refs = {}
    for _, step in ipairs(offered) do refs[step.ref] = step end
    check(offered[1].ref == "sf.1h_side" and refs["chain_pipe:p1"] and refs["chain_pipe:p1"].own and
        not refs["chain_fixed:f1"], "a chain may use the library, then the styles' own moves (not a fixed style's)")
    check(offered[1].clip == "Bob_Attack1Hand01_Hit" and refs["chain_pipe:p1"].clip == nil,
        "each offered move carries its clip, for the preview")
    check(not pcall(SF.setChain, p, { "sf.2h_side", "chain_pipe:p1", "chain_pipe:p2", "sf.2h_side", "sf.2h_side" }),
        "a chain is at most the Moves per Chain option (4 by default)")
    check(not pcall(SF.setChain, p, { "sf.2h_side", "p1", "chain_pipe:p2", "sf.2h_side" }),
        "a style's own move is named with its style")
    check(not pcall(SF.setChain, p, { "chain_fixed:f1", "sf.2h_side", "sf.2h_side", "sf.2h_side" }),
        "nor can it use a fixed style's moves")
    check(SF.getChain(p) == nil, "no chain until one is set")
end

local function swing()
    SF.attackSwing(p, pipe)
    advanceClock(100)
    SF.attackTick(p)
    advanceClock(400)
    SF.attackFinished(p, pipe)
    return p.vars.SFMove
end

local function movesChain()
    SF.initVariables(p)
    p:hold(pipe, pipe)
    p.aiming = true
    SF.update(p)
    SF.attackTick(p)
    check(p.vars.SFMove == "p1" and select(2, SF.getCombo(p)) == "chain_pipe", "without a chain, the style's own combo")
    local chain = { "sf.2h_side", "sf.1h_overhead", "chain_pipe:p2", "mymod.spin" }
    SF.setChain(p, chain)
    chain[1] = "changed"
    check(SF.getChain(p)[1] == "sf.2h_side", "the chain is copied, not kept by reference")
    check(p:getModData().StyleFramework.chain[4] == "mymod.spin", "it's kept in the player's modData, one per player")
    SF.attackTick(p)
    check(select(2, SF.getCombo(p)) == "player", "with a chain, the player's on a melee weapon")
    local seen = { p.vars.SFMove }
    for _ = 1, 4 do seen[#seen + 1] = swing() end
    check(table.concat(seen, ",") == "sf.2h_side,sf.1h_overhead,p2,mymod.spin,sf.2h_side",
        "the swings go through the four moves of the chain, then start over (" .. table.concat(seen, ",") .. ")")
end

local function movesGrip()
    -- The grip follows the chain: the next move's hands, between swings.
    advanceClock(1000)
    check(SF.wantedGrip(p) == "two" and p.secondary == pipe, "a two-handed move: the pipe in both hands")
    swing()
    check(SF.getNextStep(p).grip == "one" and SF.wantedGrip(p) == "one", "the next move is one-handed")
    SF.gripTick(p)
    check(p.primary == pipe and p.secondary == nil, "so the pipe moves to the main hand alone")
    SF.update(p)
    SF.attackTick(p)
    check(SF.getActiveStyle(p, "both") == nil and SF.getNextStep(p).ref == "sf.1h_overhead",
        "the both-hands style lets go, and the chain carries on through it")
    swing()
    check(SF.getNextStep(p).ref == "chain_pipe:p2" and p.vars.SFMove == "",
        "a style's own move with its style not active swings the game's own")
    SF.gripTick(p)
    check(p.secondary == pipe, "the next move is two-handed: both hands again")
    p:hold(pipe, nil)
    SF.gripTick(p)
    check(p.secondary == nil, "no grip change within a quarter second of the last")
    advanceClock(300)
    SF.gripTick(p)
    SF.update(p)
    SF.attackTick(p)
    check(p.secondary == pipe and p.vars.SFMove == "p2", "back in both hands, its style is active and its move plays")
end

local function movesGripHeld()
    -- Never during a swing, an action, or with the off hand busy; a two-handed-only item stays in both hands.
    SF.attackSwing(p, pipe)
    advanceClock(300)
    check(SF.isSwinging(p), "a swing is playing")
    SF.gripTick(p)
    check(p.secondary == pipe, "no grip change during a swing")
    SF.attackFinished(p, pipe)
    torch = Item("Base.Torch")
    p:hold(pipe, torch)
    advanceClock(300)
    SF.update(p)
    SF.attackTick(p)
    SF.gripTick(p)
    check(p.secondary == torch, "a busy off hand is never emptied: the move swings one-handed")
    local sledge = Item("Base.Sledgehammer", { weapon = true, bothHandsOnly = true })
    p:hold(sledge, sledge)
    check(not SF.applyGrip(p, "one") and p.secondary == sledge, "a two-handed-only item stays in both hands")
    p:hold(pipe, pipe)
    p.actions = { "reading" }
    SF.update(p)
    SF.attackTick(p)
    advanceClock(300)
    local before = p.secondary
    SF.gripTick(p)
    check(p.secondary == before, "no grip change during a timed action")
    p.actions = {}
end

local function movesGunAndHeavy()
    gun = Item("Base.Pistol", { weapon = true, ranged = true })
    p:hold(gun, nil)
    SF.update(p)
    SF.attackTick(p)
    check(SF.getCombo(p) == nil and SF.wantedGrip(p) == nil, "a gun swings no chain and keeps its grip")
    p:hold(pipe, pipe)
    SF.update(p)

    SF.setHeavyMode(p, true)
    check(p.vars.SFMove == "pbig" and SF.getNextStep(p).heavy, "the heavy attack is still the held style's own")
    SF.setHeavyMode(p, false)
    check(p.vars.SFMove == "sf.2h_side", "and heavy off goes back to the chain's start")
end

local function take(T)
    for _, k in ipairs({ "check", "Item", "Player", "fire", "active", "advanceClock" }) do
        assert(type(T[k]) == "function", "test_02: T." .. k .. " must be a function")
    end
    assert(type(T.SF) == "table" and type(T.here) == "string" and type(T.spear) == "table" and
        type(T.printed) == "table", "test_02: T.SF, T.here, T.spear, T.printed")
    check, SF, Item, Player, here = T.check, T.SF, T.Item, T.Player, T.here
    spear, fire, active, printed, advanceClock = T.spear, T.fire, T.active, T.printed, T.advanceClock
end

return function(T)
    take(T)
    heavyRefusedAndSetup()
    heavyClicks()
    heavyGate()
    relayCleanAndStubs()
    banKept()
    relaySendAndPass()
    relayJoinAndSingle()
    failingStyles()
    movesLibrary()
    movesStyles()
    movesOffered()
    movesChain()
    movesGrip()
    movesGripHeld()
    movesGunAndHeavy()
    -- What test_03_moves.lua needs: the moves' player and items, made here.
    T.moves = { p = p, pipe = pipe, gun = gun, torch = torch, media = media }
end
