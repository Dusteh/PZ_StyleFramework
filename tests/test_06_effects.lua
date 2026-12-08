-- Moved from tests/offline.lua: the end of "Tags, layers and effects" (its inline part hands over T.tags) through
-- the top of "Kahlua differences the stubs can't reproduce"; runs (sorted) before test_07_kahlua.lua. Each stub is
-- put back as inline (also on error).

-- Runs body(arg), then restore(), rethrowing any error once the globals are back.
local function guarded(body, arg, restore)
    local ok, err = pcall(body, arg)
    restore()
    if not ok then error(err, 0) end
end

-- Layer choices in multiplayer.
local function layerChoices(T)
    local check, SF, fire, p, toServer = T.check, T.SF, T.fire, T.tags.p, T.tags.toServer
    local setMode = T.tags.setMode
    SF.chooseLayer(p, nil)
    local ask = toServer[#toServer]
    check(SF.getChosenLayerId(p) == nil and ask.command == "layer" and ask.args.layer == "",
        "layers: a client clears it at once and tells the server")
    setMode("server")
    fire("OnClientCommand", ask.module, "layer", p, { layer = "sft_fire" })
    check(SF.getChosenLayerId(p) == "sft_fire", "layers: the server keeps it on its copy of the player")
    fire("OnClientCommand", ask.module, "layer", p, { layer = "sft_secret" })
    fire("OnClientCommand", ask.module, "layer", p, { layer = "nope" })
    check(SF.getChosenLayerId(p) == "sft_fire", "layers: the server refuses a layer that's unknown or not learned")
    setMode("single")
end

-- The page: holding a focus, the attack ability is the school; the picker chooses and clears.
local function schoolPage(T)
    local check, SF, p, plain = T.check, T.SF, T.tags.p, T.tags.plain
    getSpecificPlayer = function() return p end
    function p:isDead() return false end
    local SFStylePage = require "StyleFramework/SF_StylePage"
    local page = SFStylePage:new(0, 8, 20)
    page:initialise()
    page:createChildren()
    check(page.mainButtons.attack.ability.enabled, "page: holding a focus, the school button opens")
    page:openLayers()
    local picker = page.layerPicker
    local fireRow
    local ids = {}
    for i, row in ipairs(picker.list.items) do
        ids[#ids + 1] = row.item.layer and row.item.layer.id or "x"
        if row.item.layer and row.item.layer.id == "sft_fire" then fireRow = i end
    end
    check(fireRow ~= nil and not table.concat(ids, " "):find("sft_secret", 1, true),
        "page: holding a focus, its known schools, not the unlearned (" .. table.concat(ids, " ") .. ")")
    picker.list.selected = fireRow
    picker:onSelect(picker.list.items[fireRow].item)
    check(not picker.chooseButton.enabled and picker.clearButton.enabled, "page: the chosen school offers Clear")
    picker:onClear()
    check(SF.getChosenLayerId(p) == nil, "page: Clear drops it")
    picker:onChoose()
    check(SF.getChosenLayerId(p) == "sft_fire", "page: Choose makes it the school")
    local drew = pcall(function()
        for _, row in ipairs(picker.list.items) do picker.drawRow(picker.list, 0, row, false) end
        picker:render()
        page:setView("main")
        page:render()
    end)
    check(drew, "page: school rows and their details draw")
    p:hold(plain, plain)
    SF.update(p)
    page:refresh(true)
    check(not page.mainButtons.attack.ability.enabled, "page: holding an item no layer accepts, no school to choose")
    p:hold(nil, nil)
    SF.update(p)
end

-- The ability picker (the old Abilities tab, folded into the Styles page): put a known ability in the target slot,
-- see it on the HK row, and go back. Uses the abilities registered above (sft_zap is known).
local function pickerSave(T)
    local check, Player = T.check, T.Player
    local SFApi = require "StyleFramework/SF_API"
    local p = Player(0)
    function p:isDead() return false end
    p.recipes = {}
    function p:isRecipeKnown(name) return self.recipes[name] == true end
    p.recipes.SFT_Zap = true
    getSpecificPlayer = function() return p end
    SFApi.getAbility("sft_zap").name = "UI_SFT_Zap"
    local SFStylePage = require "StyleFramework/SF_StylePage"
    local page = SFStylePage:new(0, 8, 0)
    page:initialise()
    page:createChildren()
    page:openAbilities(3)
    local ap = page.abilityPicker
    check(page.view == "abilities" and ap.slot == 3, "picker: opens on the target slot")
    local zapRow
    for i, row in ipairs(ap.list.items) do
        if row.item.ability and row.item.ability.id == "sft_zap" then zapRow = i end
    end
    check(zapRow ~= nil, "picker: the known ability is listed")
    ap.list.selected = zapRow
    ap:onSelect(ap.list.items[zapRow].item)
    check(ap.saveButton.visible and ap.cancelButton.visible and ap.saveButton.enabled and
        not ap.slotButtons[3].visible and not ap.useButton.visible,
        "picker: with a known hotkey, Save/Cancel replace the slot row")
    ap:onCancel()
    check(SFApi.getAbilitySlotId(p, 3) == nil and page.view == "main", "picker: Cancel changes nothing, goes back")
    page:openAbilities(3)
    ap.list.selected = zapRow
    ap:onSelect(ap.list.items[zapRow].item)
    ap:onSave()
    check(SFApi.getAbilitySlotId(p, 3) == "sft_zap", "picker: Save puts it in slot 3")
    check(page.view == "main", "picker: Save goes back to the sections")
    page:refresh(true)
    return { SFApi = SFApi, p = p, page = page, ap = ap }
end

-- Gamepad smoke test: Styles page and ability picker wire ISPanelJoypad rows and B/DirUp/DirDown handlers.
local function pickerGamepad(T, k)
    local check, page, ap = T.check, k.page, k.ap
    Joypad = { AButton = 0, BButton = 1, XButton = 2, YButton = 3, LBumper = 4, RBumper = 5 }
    local jd = {}
    page:onGainJoypadFocus(jd)
    check(type(page.joypadButtonsY) == "table" and #page.joypadButtonsY >= 1,
        "gamepad: Styles page builds visible joypad button rows")
    page:openAbilities(3)
    ap:onGainJoypadFocus(jd)
    ap:onJoypadDirDown(jd)
    ap:onJoypadDirUp(jd)
    ap:onJoypadDown(Joypad.BButton, jd)
    check(page.view == "main", "gamepad: BButton in ability picker cancels back to Styles page")
end

local function pickerDraw(T, k)
    local check, page = T.check, k.page
    check(page.mainButtons.hk3.ability.title:find("UI_SFT_Zap", 1, true) ~= nil or
        page.mainButtons.hk3.ability.title:find("sft_zap", 1, true) ~= nil,
        "page: the HK row shows the slotted ability (" .. page.mainButtons.hk3.ability.title .. ")")
    local drew, derr = pcall(function()
        page:openAbilities(nil, "UI_SFT_G1")
        check(page.abilityPicker.slotButtons[1].visible and not page.abilityPicker.saveButton.visible,
            "picker: with no target hotkey, the slot row shows")
        for _, row in ipairs(page.abilityPicker.list.items) do
            page.abilityPicker.drawRow(page.abilityPicker.list, 0, row, false)
        end
        page.abilityPicker:render()
        page:setView("main")
        page:render()
    end)
    check(drew, "picker: a group-filtered picker draws (" .. tostring(derr) .. ")")
    k.SFApi.setAbilitySlot(k.p, 3, nil)
end

local function abilityPicker(T)
    local k = pickerSave(T)
    local joyWas = Joypad
    guarded(function() pickerGamepad(T, k) end, nil, function() Joypad = joyWas end)
    pickerDraw(T, k)
end

-- Dodge: the key while aiming leaps away (variables + the relay effect), the movement keys pick the direction, a
-- cooldown holds, and the tick clears the variables once the clip's length is past.
local function dodgeStart(T)
    local check, Player = T.check, T.Player
    local SFApi = require "StyleFramework/SF_API"
    IsoDirections = IsoDirections or { N = 0, NE = 1, E = 2, SE = 3, S = 4, SW = 5, W = 6, NW = 7 }
    require "StyleFramework/SF_Dodge"
    local D = SFApi._Dodge
    local p = Player(0)
    function p:isDead() return false end
    function p:isLocalPlayer() return true end
    function p:isAiming() return self.aiming == true end
    function p:getDir() return self.dir end
    function p:getX() return 10 end
    function p:getY() return 10 end
    function p:getZ() return 0 end
    function p:getVariableString(n) return self.vars[n] end
    p.aiming = true
    instanceof = function(o, t) return t == "IsoPlayer" and o == p end
    local held = {}
    isKeyDown = function(k) return held[k] == true end
    Keyboard = Keyboard or { KEY_A = 30, KEY_D = 32, KEY_W = 17, KEY_S = 31, KEY_Z = 44 }
    getSpecificPlayer = function() return p end
    check(SFApi.dodge(p, "back") == true, "dodge: a leap while aiming starts")
    check(p:getVariableString(D.VAR_DIR) == "back" and p:getVariableBoolean(D.VAR_ON) == true and SFApi.isDodging(p),
        "dodge: the variables play the back clip")
    check(SFApi.dodge(p, "left") == false, "dodge: not again while dodging / on cooldown")
    return { SFApi = SFApi, D = D, p = p, held = held }
end

local function dodgeKeys(check, k)
    local SFApi, p, held = k.SFApi, k.p, k.held
    held[Keyboard.KEY_A] = true
    check(SFApi.dodgeDir(p) == "left", "dodge: A held dodges left")
    held[Keyboard.KEY_A] = nil
    held[Keyboard.KEY_D] = true
    check(SFApi.dodgeDir(p) == "right", "dodge: D held dodges right")
    held[Keyboard.KEY_D] = nil
    held[Keyboard.KEY_W] = true
    check(SFApi.dodgeDir(p) == "front", "dodge: W held dodges front")
    held[Keyboard.KEY_W] = nil
    check(SFApi.dodgeDir(p) == "back", "dodge: nothing held dodges back")
    p.dir = IsoDirections.S
    held[Keyboard.KEY_W] = true
    check(SFApi.dodgeDir(p) == "back", "dodge: W swaps to back when the aim faces down-screen")
    held[Keyboard.KEY_W] = nil
    held[Keyboard.KEY_S] = true
    check(SFApi.dodgeDir(p) == "front", "dodge: S swaps to front when the aim faces down-screen")
    held[Keyboard.KEY_S] = nil
    check(SFApi.dodgeDir(p) == "back", "dodge: nothing held still leaps back")
    p.dir = IsoDirections.SW
    held[Keyboard.KEY_W] = true
    check(SFApi.dodgeDir(p) == "front", "dodge: a side-on aim keeps W front")
    held[Keyboard.KEY_W] = nil
    p.dir = IsoDirections.NW
    held[Keyboard.KEY_W] = true
    check(SFApi.dodgeDir(p) == "front", "dodge: W front when the aim faces up-screen")
    held[Keyboard.KEY_W] = nil
end

local function dodgeSides(check, k)
    local SFApi, p, held = k.SFApi, k.p, k.held
    p.dir = nil
    held[Keyboard.KEY_A] = true
    check(SFApi.dodgeDir(p) == "left", "dodge: A is the character's left with no aim to flip")
    held[Keyboard.KEY_A] = nil
    p.dir = IsoDirections.S
    held[Keyboard.KEY_A] = true
    check(SFApi.dodgeDir(p) == "right", "dodge: A swaps to right when the aim faces down-screen")
    held[Keyboard.KEY_A] = nil
    held[Keyboard.KEY_D] = true
    check(SFApi.dodgeDir(p) == "left", "dodge: D swaps to left when the aim faces down-screen")
    held[Keyboard.KEY_D] = nil
    held[Keyboard.KEY_W] = true
    check(SFApi.dodgeDir(p, false) == "front", "dodge: the option off keeps W front")
    held[Keyboard.KEY_W] = nil
    held[Keyboard.KEY_A] = true
    check(SFApi.dodgeDir(p, false) == "left", "dodge: the option off keeps A the character's left")
    held[Keyboard.KEY_A] = nil
    p.dir = nil
end

local function dodgeEnd(T, k)
    local check, Player, SFApi, D, p = T.check, T.Player, k.SFApi, k.D, k.p
    -- The effect shows it on another client, and the tick clears both once the length is past.
    local other = Player(1)
    function other:getVariableString(n) return self.vars[n] end
    SFApi.getEffect(D.EFFECT).show(other, nil, {}, { dir = "left" })
    check(other:getVariableString(D.VAR_DIR) == "left" and other:getVariableBoolean(D.VAR_ON) == true,
        "dodge: the effect sets the variables on another client")
    D.tick(getTimestampMs() + D.MS + 1)
    check(p:getVariableBoolean(D.VAR_ON) == false and other:getVariableBoolean(D.VAR_ON) == false and
        not SFApi.isDodging(p), "dodge: the tick clears the variables once the clip is past")
    p.aiming = false
    check(SFApi.dodge(p, "back") == false, "dodge: not without the aim")
    p.aiming = true
    check(SFApi.dodge(p, "back") == false, "dodge: the cooldown still holds")
    T.advanceClock(2000)
    check(SFApi.dodge(p, "left") == true, "dodge: after the cooldown it goes again")
    T.advanceClock(2000)
    check(SFApi.dodge(p, "front") == true and p:getVariableString(D.VAR_DIR) == "front",
        "dodge: the front leap starts and sets its direction")
end

local function dodge(T)
    local k = dodgeStart(T)
    dodgeKeys(T.check, k)
    dodgeSides(T.check, k)
    dodgeEnd(T, k)
end

-- The dodge clips: the game registers an anims_X clip under the AnimationSet name inside the .x, not the file's
-- name, so a renamed file whose inside still says the old name resolves to nothing and the node plays no animation.
local function dodgeClips(check, here)
    local root = here .. "/StyleFramework/Contents/mods/StyleFramework/"
    local names = {}
    local pipe = io.popen('find "' .. root .. 'common/media/anims_X" -name "*.x" 2>/dev/null')
    for path in pipe:lines() do
        local base = path:match("([^/]+)%.x$")
        local file = io.open(path, "r")
        local internal
        for line in file:lines() do
            internal = line:match("^AnimationSet%s+([%w_]+)%s*{")
            if internal then break end
        end
        file:close()
        check(internal == base, "clips: " .. base .. ".x names itself " .. tostring(internal) .. " inside")
        names[internal] = true
    end
    pipe:close()
    -- The nodes sit in every folder the aim can be in while moving, or the walk node wins there and only a
    -- standing dodge plays.
    for _, dir in ipairs({ "left", "right", "back", "front" }) do
        for _, folder in ipairs({ "aim", "aim-strafe", "strafe" }) do
            local file = io.open(root .. "42/media/AnimSets/player/" .. folder .. "/SF_dodge_" .. dir .. ".xml", "r")
            local anim = file and file:read("*a"):match("<m_AnimName>([^<]+)</m_AnimName>")
            if file then file:close() end
            check(anim ~= nil and names[anim] == true,
                "dodge: the " .. dir .. " node in " .. folder .. " resolves its clip by name")
        end
    end
end

-- The guard while walking: each standing pose needs its pose baked over the game's walk (a clip of its own, named
-- inside as the file is), a walk node in each walk-speed folder playing it above the standing node, and a standing
-- node that yields while walking (a held pose over the walk roots the player).
local function guardWalk(check, here)
    local root = here .. "/StyleFramework/Contents/mods/StyleFramework/"
    local anims = root .. "common/media/anims_X/SF/"
    local nodes = root .. "42/media/AnimSets/player/"
    local pipe = io.popen('find "' .. nodes .. 'idle" -name "SFGuard*.xml" 2>/dev/null')
    for path in pipe:lines() do
        local base = path:match("([^/]+)%.xml$")
        local suffix = base:match("^SFGuard(.+)$")
        local file = io.open(path, "r")
        local text = file:read("*a")
        file:close()
        local clip = "SF_GuardWalk" .. suffix
        local c = io.open(anims .. clip .. ".x", "r")
        local internal = c and c:read("*a"):match("AnimationSet ([%w_]+) {")
        if c then c:close() end
        check(internal == clip, "guard walk: " .. clip .. ".x names itself inside")
        check(text:find("<m_Name>SFWalking</m_Name><m_Type>BOOL</m_Type><m_Value>false</m_Value>", 1, true) ~= nil,
            "guard walk: the standing " .. base .. " node yields while walking")
        for _, folder in ipairs({ "movement", "strafe", "aim-strafe" }) do
            local w = io.open(nodes .. folder .. "/" .. base .. "Walk.xml", "r")
            local wt = w and w:read("*a")
            if w then w:close() end
            check(wt ~= nil and wt:find("<m_AnimName>" .. clip .. "</m_AnimName>", 1, true) ~= nil and
                wt:find("<m_ConditionPriority>130</m_ConditionPriority>", 1, true) ~= nil and
                wt:find("<m_Name>SFWalking</m_Name><m_Type>BOOL</m_Type><m_Value>true</m_Value>", 1, true) ~= nil,
                "guard walk: " .. base .. " walks in " .. folder .. " on the baked clip")
        end
    end
    pipe:close()
end

-- Techniques: an ability with moves plays its chain as the swings (getCombo prefers it), a press is one cycle, each
-- hit lands onHit, and the chain is the player's own per technique (edited in the editor's technique mode).
local function techniqueRun(check, Player)
    local SFApi = require "StyleFramework/SF_API"
    require "StyleFramework/SF_Techniques"
    local T = SFApi._Techniques
    local hits = {}
    SFApi.registerAbility{ id = "sft_tech", group = "UI_SFT_G1", name = "UI_SFT_Tech",
        known = function() return true end, moves = { "sf.1h_side", "sf.2h_overhead" },
        onHit = function(c, t, point, data) hits[#hits + 1] = data.damage end, cost = {}, cooldown = 0 }
    check(SFApi.isTechnique("sft_tech") and not SFApi.isTechnique("sft_zap"),
        "technique: moves make it one, others not")
    local p = Player(0)
    function p:isDead() return false end
    function p:isLocalPlayer() return true end
    function p:getX() return 10 end
    function p:getY() return 10 end
    function p:getZ() return 0 end
    function p:isFemale() return false end
    instanceof = function(o, t) return t == "IsoPlayer" and o == p end
    getSpecificPlayer = function() return p end
    check(table.concat(SFApi.getTechniqueChain(p, "sft_tech"), ",") == "sf.1h_side,sf.2h_overhead",
        "technique: without a pick, its registered moves")
    check(SFApi.setTechniqueChain(p, "sft_tech", { "sf.2h_side" }) and
        SFApi.getTechniqueChain(p, "sft_tech")[1] == "sf.2h_side", "technique: the player's own chain")
    check(not SFApi.setTechniqueChain(p, "sft_tech", { "gone.move" }), "technique: an unknown move is refused")
    check(T.start(p, "sft_tech") == true, "technique: a run starts")
    local steps, source = SFApi.getCombo(p)
    check(source == "technique:sft_tech" and #steps == 1, "technique: getCombo prefers the running chain")
    T.onSwing(p)
    check(SFApi.activeTechnique(p) == nil, "technique: a press is one cycle; the last swing ends it")
    T.start(p, "sft_tech")
    T.onHit(p, p, nil, 0.5)
    check(#hits == 1 and hits[1] == 0.5, "technique: a hit of the run lands onHit on the world's side")
    T.stop(p)
    return { SFApi = SFApi, p = p }
end

-- The editor's technique mode: loads the pick, Save keeps it, Default resets to the ability's moves.
local function techniqueEditor(check, k)
    local SFApi, p = k.SFApi, k.p
    local SFChainEditor = require "StyleFramework/SF_ChainEditor"
    local ed = SFChainEditor:new(0, 0, 0, { mode = "technique", ability = "sft_tech" }, function() end)
    ed:initialise()
    ed:createChildren()
    check(ed.technique == "sft_tech" and ed.chain[1] == "sf.2h_side", "editor: technique mode loads the pick")
    ed.chain = { "sf.1h_side", "sf.1h_side" }
    ed.saveButton:click()
    check(SFApi.getTechniqueChain(p, "sft_tech")[2] == "sf.1h_side", "editor: Save keeps the technique chain")
    ed = SFChainEditor:new(0, 0, 0, { mode = "technique", ability = "sft_tech" }, function() end)
    ed:initialise()
    ed:createChildren()
    ed.ownButton:click()
    check(SFApi.getTechniqueChain(p, "sft_tech")[1] == "sf.1h_side" and #SFApi.getTechniqueChain(p, "sft_tech") == 2,
        "editor: Default resets to the ability's own moves")
end

-- Kahlua differences the stubs can't reproduce ---------------------------------------------------------------

-- next() misbehaved in the game's Kahlua (it returned nil for a table with fields), so the mod's Lua must not use it.
local function noNext(check, here)
    local root = here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua"
    local files = io.popen('find "' .. root .. '" "' .. here .. '/dev" -name "*.lua"')
    local offenders, scanned = {}, 0
    for path in files:lines() do
        scanned = scanned + 1
        local n = 0
        for line in io.lines(path) do
            n = n + 1
            local code = line:gsub("%-%-.*$", "")
            if code:find("%f[%w_]next%s*%(") then
                offenders[#offenders + 1] = path:sub(#here + 2) .. ":" .. n
            end
        end
    end
    files:close()
    check(scanned > 0 and #offenders == 0, "no mod Lua calls next() (Kahlua mishandles it): " ..
        table.concat(offenders, ", "))
end

-- Item skills: the game skill an item's hits train, and the character's level in it.
local function weapon(fullType, categories, ranged)
    local w = { weapon = true }
    function w:getFullType() return fullType end
    function w:isRanged() return ranged == true end
    function w:getScriptItem()
        return { containsWeaponCategory = function(_, c)
            for _, mine in ipairs(categories) do if mine == c then return true end end
            return false
        end }
    end
    return w
end

local function itemSkills(T)
    local check, SF = T.check, T.SF
    Perks = { Aiming = "Aiming", Axe = "Axe", Blunt = "Blunt", Spear = "Spear", LongBlade = "LongBlade",
        SmallBlade = "SmallBlade", SmallBlunt = "SmallBlunt", Maintenance = "Maintenance" }
    WeaponCategory = { AXE = "axe", BLUNT = "blunt", SPEAR = "spear", LONG_BLADE = "longblade",
        SMALL_BLADE = "smallblade", SMALL_BLUNT = "smallblunt" }
    local katana2 = weapon("Base.Katana", { "longblade" })
    local pistol2 = weapon("Base.Pistol", {}, true)
    local keyring = { getFullType = function() return "Base.KeyRing" end }
    local levels = { LongBlade = 6, Aiming = 3, Axe = 2, Blunt = 4 }
    local who = { getPerkLevel = function(_, perk) return levels[perk] or 0 end }
    check(SF.getItemSkills(katana2)[1] == "LongBlade" and #SF.getItemSkills(katana2) == 1, "a katana trains Long Blade")
    check(SF.getItemSkills(pistol2)[1] == "Aiming", "a gun trains Aiming")
    check(#SF.getItemSkills(keyring) == 0 and SF.getItemSkillLevel(who, keyring) == 0,
        "a keyring trains nothing: level 0")
    check(SF.getItemSkillLevel(who, katana2) == 6 and SF.getItemSkillLevel(who, pistol2) == 3,
        "the level is the character's in that skill")
    check(SF.getItemSkillLevel(who, weapon("Base.Thing", { "axe", "blunt" })) == 4,
        "with several skills, the highest level counts")
    SF.setItemSkills("Base.KeyRing", { Perks.Maintenance })
    levels.Maintenance = 5
    check(SF.getItemSkillLevel(who, keyring) == 5, "a mod can set a type's skill")
    SF.setItemSkills("Base.KeyRing", nil)
end

-- An effect's server part can change data, and the clients see it as the server left it.
local function serverData(T)
    local SF, Player = T.SF, T.Player
    local sent
    sendServerCommand = function(_, _, message) sent = message end
    SF.registerEffect("test:adjust", { range = 50, server = function(_, _, _, data) data.level = 2 end })
    local caster = Player(0)
    function caster:getX() return 0 end
    function caster:getY() return 0 end
    function caster:getZ() return 0 end
    function caster:getOnlineID() return 1 end
    function caster:isDead() return false end
    isServer = function() return true end
    SF.runEffect(caster, "test:adjust", nil, { level = 9 })
    return sent
end

return function(T)
    for _, name in ipairs({ "check", "fire", "Player", "now", "advanceClock" }) do
        assert(type(T[name]) == "function", "T." .. name .. " is missing")
    end
    assert(type(T.SF) == "table" and type(T.here) == "string", "T.SF / T.here are missing")
    local tags = T.tags
    assert(type(tags) == "table" and type(tags.p) == "table" and type(tags.plain) == "table" and
        type(tags.toServer) == "table" and type(tags.setMode) == "function", "T.tags is missing")
    guarded(function()
        layerChoices(T)
        schoolPage(T)
    end, nil, function()
        tags.setMode("single")
        instanceof = tags.oldInstanceof
    end)
    abilityPicker(T)
    local instanceWas, keyWas, kbWas = instanceof, isKeyDown, Keyboard
    guarded(dodge, T, function() instanceof, isKeyDown, Keyboard = instanceWas, keyWas, kbWas end)
    dodgeClips(T.check, T.here)
    guardWalk(T.check, T.here)
    guarded(function() techniqueEditor(T.check, techniqueRun(T.check, T.Player)) end, nil,
        function() instanceof = instanceWas end)
    noNext(T.check, T.here)
    guarded(itemSkills, T, function() Perks, WeaponCategory = nil, nil end)
    local realSend, wasServer = sendServerCommand, isServer
    local sent
    guarded(function() sent = serverData(T) end, nil, function() isServer, sendServerCommand = wasServer, realSend end)
    T.check(sent and sent.data.level == 2, "the server's change to data is what the clients get")
end
