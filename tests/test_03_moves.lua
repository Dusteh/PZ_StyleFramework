-- Moved from tests/offline.lua: the end of "Moves and chains of the player's own" (from "The same chain on another
-- weapon" on, given its objects as T.moves) and the top of the Styles page section (its UI stubs, globals later
-- files use, so kept as inline); runs (sorted) before test_04_chains.lua, which gets its T.page from here.

local check, SF, Item, Player, here, katana, crowbar, advanceClock
local p, pipe, gun, torch, media, sword
local drawn, dialogs, halo = {}, {}, {}

-- The same chain on another weapon, with no style of its own.
local function otherWeaponAndGuard()
    sword = Item("Base.LongSword", { weapon = true })
    p:hold(sword, sword)
    SF.update(p)
    SF.attackTick(p)
    check(select(2, SF.getCombo(p)) == "player" and p.vars.SFMove == "sf.2h_side",
        "the player's chain goes with them to another weapon")
    p:hold(pipe, pipe)
    SF.update(p)

    -- A move that isn't loaded (its mod removed): the chain is kept, the style's own combo plays.
    p:getModData().StyleFramework.chain[2] = "gone.move"
    SF.attackTick(p)
    check(p.vars.SFMove == "p1" and SF.getChain(p)[2] == "gone.move",
        "a chain with a move not loaded is kept but unused")
    SF.setChain(p, nil)
    check(SF.getChain(p) == nil and #SF.getCombo(p) == 3, "clearing the chain goes back to the style's own")

    -- A mod's own weapon swings the chain its mod gives, before the player's; anything else is left alone.
    local wand, given = Item("Base.Wand", { name = "Wand", weapon = true }), { "sf.1h_side", "sf.1h_overhead" }
    SF.registerChainSource("test_wand", function(character)
        if character:getPrimaryHandItem() == wand then return given, "spell" end
    end)
    SF.setChain(p, { "sf.2h_side" })
    p:hold(wand)
    SF.update(p)
    SF.attackTick(p)
    check(p.vars.SFMove == "sf.1h_side" and select(2, SF.getCombo(p)) == "source:test_wand:spell",
        "a chain source's chain comes before the player's")
    given = { "sf.1h_side", "gone.move" }
    check(select(2, SF.getCombo(p)) == "player", "a chain source's chain with a move not loaded is left out")
    p:hold(pipe, pipe)
    SF.update(p)
    SF.attackTick(p)
    check(select(2, SF.getCombo(p)) == "player" and p.vars.SFMove == "sf.2h_side",
        "other weapons keep the player's chain")
    check(not pcall(SF.registerChainSource, "bad"), "a chain source needs a function")

    -- A mod holds attacks back: banned while it says so, the button kept down attacking again as it ends.
    local holding, keptDown = false, nil
    SF.registerAttackHold("test_hold", function(_, kept)
        keptDown = kept
        return holding, "test_ability"
    end)
    check(not pcall(SF.registerAttackHold, "bad"), "an attack hold needs a function")
    SF.setChain(p, { "sf.2h_side", "sf.2h_uppercut" })
    SF.attackInput(p, false, false)
    SF.attackTick(p)
    check(not p.banned and SF.attacksHeld(p) == false, "attack hold: nothing held, no ban")
    SF.attackSwing(p, pipe) -- a click: the swing starts before the button is seen down
    holding = true
    SF.attackInput(p, true, false)
    check(p.banned and keptDown == true, "attack hold: banned from the swing on, the button kept down")
    advanceClock(800)
    SF.attackTick(p)
    SF.attackFinished(p, pipe)
    for _ = 1, 10 do
        advanceClock(500)
        SF.attackInput(p, true, false)
        SF.attackTick(p)
    end
    check(p.banned and select(2, SF.attacksHeld(p)) == "test_ability",
        "attack hold: it lasts, and says what it waits for")
    p.shoveKey = true
    SF.attackTick(p)
    check(not p.banned, "attack hold: the shove key still shoves")
    p.shoveKey = false
    SF.attackTick(p)
    check(p.banned, "attack hold: and attacks are held again after it")
    holding = false
    SF.attackInput(p, true, false)
    SF.attackTick(p)
    check(not p.banned and p.vars.SFMove == "sf.2h_uppercut",
        "attack hold: over, the kept button attacks with the chain's next move, however long it took")
    advanceClock(1500)
    SF.attackTick(p)
    check(p.vars.SFMove == "sf.2h_side", "attack hold: the window runs from its end")
    SF.attackInput(p, false, false)
    check(keptDown == false, "attack hold: the button let go")
    p:setBannedAttacking(true) -- by the game
    holding = true
    SF.attackTick(p)
    holding = false
    SF.attackTick(p)
    check(p.banned, "attack hold: a ban the game set stays")
    p:setBannedAttacking(false)
    SF.setChain(p, nil)

    -- A chain source's own window, and a swing that never reported finishing.
    local wandChain = { "sf.1h_side", "sf.1h_overhead", "sf.2h_side" }
    local wand2 = Item("Base.Wand2", { name = "Wand", weapon = true })
    SF.registerChainSource("test_window", function(character)
        if character:getPrimaryHandItem() == wand2 then return wandChain, "spell", 4 end
    end)
    p:hold(wand2)
    SF.update(p)
    SF.attackTick(p)
    local function swing(finishes)
        SF.attackSwing(p, wand2)
        local move = p.vars.SFMove
        SF.attackTick(p)
        advanceClock(600)
        if finishes then SF.attackFinished(p, wand2) end
        SF.attackTick(p)
        return move
    end
    check(swing(true) == "sf.1h_side", "chain window: starts at the first move")
    advanceClock(3500)
    SF.attackTick(p)
    check(p.vars.SFMove == "sf.1h_overhead" and select(3, SF.getCombo(p)) == 4, "chain window: the source's, not 1 s")
    advanceClock(1000)
    SF.attackTick(p)
    check(p.vars.SFMove == "sf.1h_side", "chain window: over, it starts again")
    check(swing(false) == "sf.1h_side" and swing(false) == "sf.1h_overhead" and swing(true) == "sf.2h_side",
        "a swing that never finishes doesn't keep the chain on its move")
    p:hold(pipe, pipe)
    SF.update(p)
    SF.attackTick(p)

    -- Guard poses: the library, a style's default, and the player's pick per item.
    check(#SF.getGuardPoses() == 4 and SF.getGuardPoseInfo("sf.guard_spear").grip == "two" and
        SF.getGuardPoseInfo("sf.guard_1h").grip == "one", "the guard pose library has the game's four held stances")
    check(not pcall(SF.registerGuardPose, { id = "nodot" }), "a guard pose id needs a mod prefix and a dot")
    SF.registerGuardPose{ id = "mymod.block", name = "Block", clip = "MyMod_Block", grip = "two" }
    SF.registerStyle{ id = "guard_pipe", slot = "both", items = { "Base.Pipe" }, priority = -5,
        guard = "mymod.block" }
    check(SF.getGuardPose(p, pipe).id == "mymod.block" and select(2, SF.getGuardPose(p, pipe)) == false,
        "an item's default guard pose is its style's")
    SF.setGuardPose(p, pipe, "sf.guard_spear")
    check(SF.getGuardPose(p, pipe).id == "sf.guard_spear" and select(2, SF.getGuardPose(p, "Base.Pipe")) == true and
        SF.getGuardPose(p, sword) == nil, "a pick is per item type")
    check(not pcall(SF.setGuardPose, p, pipe, "nope"), "only a registered pose can be picked")
    SF.setGuarding(p, true)
    SF.guardPoseTick(p)
    check(p.vars.SFGuardPose == "sf.guard_spear" and SF.wantedGrip(p) == "two",
        "guarding: SFGuardPose is the pose, and the weapon takes its grip")
    p.moving = true
    SF.guardPoseTick(p)
    check(p.vars.SFGuardPose == "sf.guard_spear" and p.vars.SFWalking == true and p.vars.SFGuard == true,
        "walking with the guard up: the pose stays and SFWalking picks the guard-walk clip")
    p.moving = false
    SF.guardPoseTick(p)
    check(p.vars.SFGuardPose == "sf.guard_spear" and p.vars.SFWalking == false,
        "standing again: SFWalking false picks the standing pose")
    SF.setGuardPose(p, pipe, "sf.guard_1h")
    advanceClock(300)
    SF.guardPoseTick(p)
    SF.gripTick(p)
    check(p.vars.SFGuardPose == "sf.guard_1h" and p.secondary == nil, "a one-handed guard pose takes the main hand")
    SF.setGuarding(p, false)
    SF.guardPoseTick(p)
    check(p.vars.SFGuardPose == "", "the guard down: no pose")
    SF.setGuardPose(p, pipe, nil)
end

-- Default chains: the item's style's combo repeated to four, else the game's swings for its kind.
local function defaultChains()
    check(table.concat(SF.defaultChain(p, pipe), ",") == "chain_pipe:p1,chain_pipe:p2,chain_pipe:p3,chain_pipe:p1",
        "default chain: the item's style's combo, repeated to four swings")
    check(table.concat(SF.defaultChain(p, sword), ",") == table.concat(SF.DEFAULT_CHAINS.onehanded, ","),
        "default chain: an item no style takes gets the game's swings for its kind")
    local craftedSpear = Item("Base.SpearCrafted", { weapon = true, twoHand = true })
    function craftedSpear:getSwingAnim() return "Spear" end
    local bigPipe = Item("Base.BigPipe", { weapon = true, twoHand = true })
    check(SF.weaponKind(craftedSpear) == "spear" and SF.weaponKind(bigPipe) == "twohanded" and SF.weaponKind(sword) ==
        "onehanded" and SF.weaponKind(gun) == nil and SF.weaponKind(torch) == nil, "weapon kinds, as the game's")
    check(SF.defaultChain(p, craftedSpear)[4] == "sf.spear_lunge" and SF.defaultChain(p, torch) == nil,
        "default chain: a spear's swings; nothing for an item that isn't a weapon")
    for kind, kindRefs in pairs(SF.DEFAULT_CHAINS) do
        local loaded = #kindRefs == SF.CHAIN_LENGTH
        for _, ref in ipairs(kindRefs) do loaded = loaded and SF.getMove(ref) ~= nil end
        check(loaded, "default chain for " .. kind .. ": four library moves")
    end

    -- The heavy follows the weapon, whichever grip the chain has it in.
    p:hold(pipe, nil)
    SF.update(p)
    SF.attackTick(p)
    check(SF.getAttackStyle(p) == nil and SF.heavyStyle(p).id == "chain_pipe",
        "in one hand, the heavy is still the pipe's style's")
    check(select(2, SF.getCombo(p)) == "chain_pipe" and SF.getNextStep(p).ref == "chain_pipe:p1" and
        SF.wantedGrip(p) == "two",
        "in one hand without a chain, the pipe's style's combo, and its grip brings the style in")
    SF.setHeavyMode(p, true)
    check(SF.getNextStep(p).heavy and SF.getNextStep(p).grip == "two" and SF.wantedGrip(p) == "two",
        "and its heavy move takes both hands, so its style plays it")
    SF.setHeavyMode(p, false)
end

-- Rest grip: not aiming, the hands match the style's rest pose; aiming, the chain's.
local function restGrip()
    SF.registerStyle{ id = "rest_sword", slot = "both", items = { "Base.LongSword" }, rest = "sf.rest_1h" }
    check(#SF.getRestPoses() == 3 and SF.getRestPoseInfo("sf.rest_bat").grip == "two",
        "the rest pose library has the game's three weapon idles")
    SF.setChain(p, { "sf.2h_side", "sf.2h_side", "sf.2h_side", "sf.2h_side" })
    p:hold(sword, sword)
    p.aiming = false
    SF.update(p)
    SF.attackTick(p)
    check(SF.getRestPose(p, sword).id == "sf.rest_1h" and SF.restGrip(p, sword) == "one" and
        SF.wantedGrip(p) == "one", "at rest, the style's rest pose and its grip")
    SF.guardPoseTick(p)
    check(p.vars.SFRestPose == "sf.rest_1h", "SFRestPose shows it")
    p.moving = true
    SF.guardPoseTick(p)
    check(p.vars.SFRestPose == "", "walking: no rest pose, the game's walk moves the character")
    p.moving = false
    p.sneaking = true
    SF.guardPoseTick(p)
    check(p.vars.SFRestPose == "" and p.vars.SFSneakPose == "" and SF.restGrip(p, sword) == nil,
        "sneaking, with no sneak pose: no rest pose, the game's sneak idle")
    SF.setSneakPose(p, sword, "sf.sneak_bat")
    SF.guardPoseTick(p)
    check(#SF.getSneakPoses() == 3 and p.vars.SFSneakPose == "sf.sneak_bat" and SF.restGrip(p, sword) == "two" and
        SF.wantedGrip(p) == "two", "sneaking still: the picked sneak pose, and its grip")
    p.moving = true
    SF.guardPoseTick(p)
    check(p.vars.SFSneakPose == "", "sneaking on the move: the game's sneak walk")
    p.moving = false
    SF.setSneakPose(p, sword, nil)
    p.sneaking = false
    SF.guardPoseTick(p)
    advanceClock(300)
    SF.gripTick(p)
    check(p.secondary == nil, "so the sword rests in the main hand")
    p.aiming = true
    SF.attackTick(p)
    advanceClock(300)
    SF.gripTick(p)
    check(SF.wantedGrip(p) == "two" and p.secondary == sword, "aiming, the next move's grip: both hands")
    SF.guardPoseTick(p)
    check(p.vars.SFRestPose == "", "aiming: no rest pose")
    SF.setRestPose(p, sword, "sf.rest_bat")
    p.aiming = false
    check(SF.getRestPose(p, "Base.LongSword").id == "sf.rest_bat" and select(2, SF.getRestPose(p, sword)) and
        SF.wantedGrip(p) == "two", "a picked rest pose, per item, with its grip")
    SF.setRestPose(p, sword, nil)
    p.aiming = true
    SF.setChain(p, nil)
end

-- One click's swing, played through to the next step (the grip following it).
local function clickSwing()
    p.aiming = true -- the game aims while the click's swing plays
    SF.attackInput(p, true, false)
    SF.attackTick(p)
    SF.attackSwing(p, p.primary)
    advanceClock(100)
    SF.attackTick(p)
    advanceClock(400)
    SF.attackFinished(p, p.primary)
    SF.attackInput(p, false, false)
    p.aiming = false -- clicking, not holding aim: between swings the player isn't aiming
    advanceClock(300)
    SF.update(p)
    SF.attackTick(p)
    SF.gripTick(p)
    SF.update(p)
    SF.attackTick(p)
    return p.vars.SFMove
end

-- Normal swings run on while the button is held, as the game's own do: no ban.
local function heldAndClicked()
    p:hold(pipe, pipe)
    SF.update(p)
    SF.attackInput(p, true, false)
    SF.attackSwing(p, pipe)
    advanceClock(100)
    SF.attackTick(p)
    advanceClock(400)
    SF.attackFinished(p, pipe)
    SF.attackInput(p, true, false)
    SF.attackTick(p)
    check(not p.banned, "held after a normal swing: the next step swings at once")
    SF.attackInput(p, false, false)
    p:hold(pipe, pipe)
    SF.update(p)

    -- Heavy on, then off: the chain goes on progressing, click by click, with the grip following it.
    SF.setChain(p, { "sf.2h_side", "sf.1h_overhead", "sf.2h_overhead", "sf.1h_side" })
    p.aiming = true
    advanceClock(2000)
    SF.attackTick(p)
    local seq = { p.vars.SFMove, clickSwing() }
    SF.setHeavyMode(p, true)
    advanceClock(300)
    SF.gripTick(p)
    SF.update(p)
    SF.attackTick(p)
    seq[#seq + 1] = "H:" .. p.vars.SFMove
    seq[#seq + 1] = "H:" .. clickSwing()
    SF.setHeavyMode(p, false)
    seq[#seq + 1] = p.vars.SFMove
    for _ = 1, 3 do seq[#seq + 1] = clickSwing() end
    check(table.concat(seq, ",", 1, 4) == "sf.2h_side,sf.1h_overhead,H:pbig,H:pbig",
        "clicks progress the chain, and heavy on plays the heavy (" .. table.concat(seq, ",") .. ")")
    check(table.concat(seq, ",", 5) == "sf.2h_side,sf.1h_overhead,sf.2h_overhead,sf.1h_side",
        "heavy off: the chain progresses again (" .. table.concat(seq, ",") .. ")")
    SF.setChain(p, nil)
end

-- Each pose has a standing node, and none for walking (a held pose there would stop the character).
local function poseNodesAndRelay()
    local poseNodes = 0
    for _, pose in ipairs(SF.getGuardPoses()) do
        if pose.id:sub(1, 3) == "sf." then
            for _, dir in ipairs({ "idle" }) do
                for line in io.popen('grep -l "<m_Value>' .. pose.id .. '</m_Value>" "' .. media ..
                    'AnimSets/player/' .. dir .. '/"*.xml'):lines() do
                    local text = io.open(line):read("*a")
                    if text:find("<m_AnimName>" .. pose.clip .. "</m_AnimName>", 1, true)
                        and text:find("SFGuard<", 1, true) then
                        poseNodes = poseNodes + 1
                    end
                end
            end
        end
    end
    check(poseNodes == 4, "every library guard pose has a standing node, and none walking (" .. poseNodes .. ")")

    -- Nothing new over the network for moves; the guard pose goes with the guard.
    local Relay = require "StyleFramework/SF_Relay"
    local cleaned = Relay.clean({ primary = "", secondary = "", both = "chain_pipe", move = "sf.2h_uppercut_power",
        guardPose = "sf.guard_bat" })
    check(cleaned and cleaned.move == "sf.2h_uppercut_power" and cleaned.guardPose == "sf.guard_bat",
        "the relay passes a library move's id and the guard pose")
    p:hold(nil, nil)
    SF.update(p)
end

-- The Styles page, against stubbed UI classes: builds, refreshes, draws every row and detail, and clicks each
-- button. It can't show the page looks right, only that none of its code paths fail.
local function textStubs()
    package.path = here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/client/?.lua;" .. package.path
    package.preload["ISUI/ISPanelJoypad"] = function() end
    package.preload["ISUI/ISScrollingListBox"] = function() end
    package.preload["ISUI/ISButton"] = function() end
    package.preload["ISUI/ISComboBox"] = function() end
    package.preload["ISUI/ISTextBox"] = function() end
    package.preload["ISUI/ISModalDialog"] = function() end
    package.preload["Vehicles/ISUI/ISUI3DScene"] = function() end
    UIFont = { Small = "small" }
    getTextManager = function()
        return {
            getFontHeight = function() return 16 end,
            MeasureStringX = function(_, _, text) return #text * 7 end,
            -- Wraps at 7 px a character, like MeasureStringX, so long lines come back split.
            WrapText = function(_, _, text, width)
                local per, out, line = math.floor(width / 7), {}, ""
                for word in text:gmatch("%S+") do
                    if line ~= "" and #line + 1 + #word > per then
                        out[#out + 1] = line
                        line = word
                    else
                        line = line == "" and word or (line .. " " .. word)
                    end
                end
                out[#out + 1] = line
                return table.concat(out, "\n")
            end,
        }
    end
    -- getText and getTextOrNull are the suite-wide stubs (tests/stubs.lua); this file leaves them as it found them.
end

local function Element(x, y, w, h)
    local e = { x = x, y = y, width = w, height = h, children = {} }
    function e:instantiate() end
    function e:addChild(child) self.children[#self.children + 1] = child; child.parent = self end
    function e:setHeight(v) self.height = v end
    function e:setVisible(v) self.visible = v end
    function e:getMouseY() return self.mouseY or 0 end
    function e:setWidth(v) self.width = v end
    function e:getWidth() return self.width end
    function e:drawText(text) drawn[#drawn + 1] = text end
    function e:drawTextCentre(text) drawn[#drawn + 1] = text end
    function e:drawRectBorder() end
    function e:drawRect() end
    function e:drawSelection() end
    function e:drawMouseOverHighlight() end
    function e:isMouseOver() return false end
    function e:isMouseOverScrollBar() return false end
    function e:isVScrollBarVisible() return false end
    function e:setWidthAndParentWidth(v) self.width = v end
    function e:setHeightAndParentHeight(v) self.height = v end
    return e
end

local function panelStubs()
    ISPanelJoypad = {}
    function ISPanelJoypad:derive(_)
        local class = {}
        setmetatable(class, { __index = ISPanelJoypad })
        class.__index = class
        return class
    end
    function ISPanelJoypad.new(class, x, y, w, h)
        local o = Element(x, y, w, h)
        return setmetatable(o, { __index = function(t, k) return rawget(class, k) or ISPanelJoypad[k] end })
    end
    for _, name in ipairs({ "createChildren", "prerender", "render", "initialise" }) do
        ISPanelJoypad[name] = function() end
    end
    ISScrollingListBox = {
        new = function(_, x, y, w, h)
            local l = Element(x, y, w, h)
            l.items, l.count, l.selected, l.yscroll = {}, 0, -1, 0
            function l:initialise() end
            function l:clear() self.items, self.count = {}, 0 end
            function l:addItem(text, item)
                local i = { text = text, item = item, itemindex = self.count + 1, height = 24 }
                self.items[#self.items + 1] = i
                self.count = self.count + 1
                return i
            end
            function l:getYScroll() return self.yscroll end
            function l:setYScroll(v) self.yscroll = v end
            function l:setOnMouseDownFunction(target, fn) self.target, self.onmousedown = target, fn end
            return l
        end,
    }
    -- The game's 3D scene: the commands it was sent, by name (the last arguments of each).
    ISUI3DScene = {}
    function ISUI3DScene:derive(_)
        local class = {}
        setmetatable(class, { __index = ISUI3DScene })
        class.__index = class
        return class
    end
    function ISUI3DScene.new(class, x, y, w, h)
        local o = Element(x, y, w, h)
        o.sent, o.calls = {}, {}
        local function record(name, ...)
            o.sent[name] = { ... }
            o.calls[#o.calls + 1] = name
        end
        o.javaObject = {}
        for n = 0, 6 do
            o.javaObject["fromLua" .. n] = function(_, name, ...) record(name, ...) end
        end
        return setmetatable(o, { __index = function(t, k) return rawget(class, k) or ISUI3DScene[k] end })
    end
    function ISUI3DScene:initialise() end
    function ISUI3DScene:setView(v) self.view = v end
end

-- The game's constructors take more arguments than lizard allows: the ones past the box come in as `...`.
local function buttonStubs()
    ISButton = {
        new = function(_, x, y, w, h, ...)
            local title, target, onclick = ...
            local b = Element(x, y, w, h)
            b.title, b.target, b.onclick, b.enabled = title, target, onclick, true
            function b:initialise() end
            function b:setEnable(v) self.enabled = v end
            function b:setTitle(v) self.title = v end
            function b:setTooltip(v) self.tooltip = v end
            function b:click() if self.enabled then self.onclick(self.target) end end
            return b
        end,
    }
    ISComboBox = {
        new = function(_, x, y, w, h)
            local c = Element(x, y, w, h)
            c.options, c.selected = {}, 1
            function c:initialise() end
            function c:clear() self.options, self.selected = {}, 1 end
            function c:addOption(text) self.options[#self.options + 1] = text end
            function c:getOptionText(i) return self.options[i] end
            function c:getSelectedText() return self.options[self.selected] end
            function c:select(text)
                for i, o in ipairs(self.options) do if o == text then self.selected = i end end
            end
            return c
        end,
    }
    -- The name prompt and the confirm dialog: the last one made, answered by the test.
    ISTextBox = {
        new = function(_, _, _, _, _, ...)
            local text, default, target, onclick = ...
            local d = { text = text, default = default, target = target, onclick = onclick }
            function d:initialise() end
            function d:addToUIManager() dialogs.text = self end
            function d:answer(name)
                self.onclick(self.target, { internal = name and "OK" or "CANCEL",
                    parent = { entry = { getText = function() return name end } } })
            end
            return d
        end,
    }
    ISModalDialog = {
        new = function(_, _, _, _, _, ...)
            local text, _, target, onclick = ...
            local d = { text = text, target = target, onclick = onclick }
            function d:initialise() end
            function d:addToUIManager() dialogs.modal = self end
            function d:answer(yes) self.onclick(self.target, { internal = yes and "YES" or "NO" }) end
            return d
        end,
    }
    HaloTextHelper = { addBadText = function(_, text) halo[#halo + 1] = text end }
    function ISPanelJoypad:getAbsoluteX() return self.x end
    function ISPanelJoypad:getAbsoluteY() return self.y end
end

-- The page's player (from here on, p is the page's, as inline) and the game bits the page asks for.
local function pagePlayer()
    p = Player(0)
    function p:isDead() return false end
    local flashlight = Item("Base.HandTorch", { name = "Flashlight" })
    p:carry(katana, crowbar, flashlight, Item("Base.Rock"))
    p:hold(katana, nil)
    getSpecificPlayer = function() return p end
    SF.update(p)
    local SFStylePage = require "StyleFramework/SF_StylePage"
    local SFChainEditor = require "StyleFramework/SF_ChainEditor"
    function ISPanelJoypad:addToUIManager() self.shown = true end
    function ISPanelJoypad:removeFromUIManager() self.shown = false end
    function ISPanelJoypad:setVisible(v) self.visible = v end
    getCore = function() return { getScreenWidth = function() return 1920 end } end
    function katana:getStaticModel() return "Katana" end
    function katana:getModule() return "Base" end
    function p:isFemale() return false end
    local scripts = getScriptManager
    getScriptManager = function()
        local m = scripts()
        function m:getModelScript(name) return name == "Base.Katana" and {} or nil end
        return m
    end
    SF.registerStyle{ id = "page_chain", slot = "both", items = { "Base.Katana" }, name = "Chain style",
        attacks = { combo = { "c1", "c2" }, clips = { c2 = "Bob_AttackBat03_Hit" } } }
    return SFStylePage, SFChainEditor
end

-- The page itself; returns what test_04_chains.lua needs as T.page.
local function pageOpen(SFStylePage, SFChainEditor)
    local page = SFStylePage:new(0, 8, 0)
    page:initialise()
    page:createChildren()
    local function btn(key, which) return page.mainButtons[key][which] end
    local function openChain()
        btn("attack", "chain"):click()
        local e = SFChainEditor.instance
        e:createChildren()
        return e
    end
    local function openPose(kind)
        btn(kind, "chain"):click()
        local e = SFChainEditor.instance
        e:createChildren()
        return e
    end
    check(page.view == "main" and btn("attack", "chain").enabled and not btn("attack", "ability").enabled,
        "page: main view; the attack chain opens, no school without a focus")
    check(btn("guard", "ability").enabled and btn("hk1", "chain") == nil and btn("hk1", "ability").enabled and
        not btn("sneak", "ability").enabled,
        "page: the guard ability opens the block pick; the hotkeys have no animation to pick, "
        .. "the sneak ability is a placeholder")
    return { page = page, p = p, btn = btn, openChain = openChain, openPose = openPose,
        SFChainEditor = SFChainEditor, dialogs = dialogs, halo = halo }
end

local function take(T)
    for _, k in ipairs({ "check", "Item", "Player", "advanceClock" }) do
        assert(type(T[k]) == "function", "test_03: T." .. k .. " must be a function")
    end
    local m = T.moves
    assert(type(T.SF) == "table" and type(T.here) == "string" and T.katana ~= nil and T.crowbar ~= nil and
        type(m) == "table", "test_03: T.SF, T.here, T.katana, T.crowbar, T.moves")
    assert(type(m.p) == "table" and type(m.pipe) == "table" and type(m.gun) == "table" and type(m.torch) == "table"
        and type(m.media) == "string", "test_03: T.moves.p, .pipe, .gun, .torch, .media")
    check, SF, Item, Player, here = T.check, T.SF, T.Item, T.Player, T.here
    katana, crowbar, advanceClock = T.katana, T.crowbar, T.advanceClock
    p, pipe, gun, torch, media = m.p, m.pipe, m.gun, m.torch, m.media
end

return function(T)
    take(T)
    local textWas, textOrNullWas = getText, getTextOrNull
    otherWeaponAndGuard()
    defaultChains()
    restGrip()
    heldAndClicked()
    poseNodesAndRelay()
    textStubs()
    panelStubs()
    buttonStubs()
    -- What test_04_chains.lua needs: the page's objects and closures, made here.
    T.page = pageOpen(pagePlayer())
    check(getText == textWas and getTextOrNull == textOrNullWas,
        "test_03: the translation stubs are the suite-wide ones from tests/stubs.lua, left as found")
end
