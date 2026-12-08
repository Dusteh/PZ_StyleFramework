-- The Styles page's layout, pinned (run from test_style_page.lua, which passes its setup and cleanUp): the widgets
-- a fresh page builds (createChildren) in order, with their boxes, titles, state, target and what a click calls; the
-- section headings and joypad rows as picks change (updateMain); and the detail lines for every kind of main
-- selection (detailLines). Not a test_*.lua file, so offline.lua doesn't run it on its own.

local function show(v)
    return type(v) == "number" and string.format("%.3f", v) or tostring(v)
end

-- What a button's click calls: the page method's name, or for the hotkey closures what they open.
local function clickName(cls, fn)
    for name, method in pairs(cls) do
        if method == fn then return name end
    end
    local said = "?"
    fn({ openAbilities = function(_, s) said = "openAbilities " .. s end,
        openTechnique = function(_, s) said = "openTechnique " .. s end })
    return said
end

local function childText(page, cls, c)
    if c.onclick then
        return table.concat({ c.x, c.y, c.width, c.height, tostring(c.title), tostring(c.enabled),
            tostring(c.visible), tostring(c.tooltip), tostring(c.target == page), clickName(cls, c.onclick) }, ",")
    end
    return (c == page.abilityPicker and "abilities" or c == page.layerPicker and "layers" or
        c == page.blockPicker and "block" or "?") .. "," .. tostring(c.visible)
end

-- The page's children in build order, then its joypad rows (by child index).
local function widgetsText(page, cls)
    local out, index = {}, {}
    for i, c in ipairs(page.children) do
        index[c] = i
        out[i] = childText(page, cls, c)
    end
    local rows = {}
    for i, row in ipairs(page.joypadButtonsY or {}) do
        local r = {}
        for j, b in ipairs(row) do r[j] = tostring(index[b]) end
        rows[i] = table.concat(r, "+")
    end
    return table.concat(out, "|") .. "|joy=" .. table.concat(rows, ";")
end

-- The section headings (in order, by key), then the page's heights and view.
local function headingsText(page)
    local out = {}
    for i, h in ipairs(page.headings) do
        local key = page.sectionOrder[i]
        out[i] = key .. "@" .. h.y .. ":" .. h.text .. (h.hidden and ":hidden" or "") ..
            (page.headingsByKey[key] == h and "" or ":unkeyed")
    end
    return table.concat(out, "|") .. "|" .. table.concat({ page.headerH, page.mainHeight, page.detailY,
        page.fullHeight, page.height, page.view }, ",")
end

-- The detail lines (text/colour red) for every kind of main selection.
local function detailsText(page)
    local out = {}
    for _, sel in ipairs({ "chain", "aim", "guard", "sneak", "rest", "school", "block", "technique" }) do
        page.mainSelected = { kind = sel, slot = 2 }
        local lines = {}
        for i, line in ipairs(page:detailLines()) do lines[i] = line.text .. "/" .. show(line.color.r) end
        out[#out + 1] = sel .. "=" .. table.concat(lines, "/")
    end
    page.mainSelected = nil
    return table.concat(out, "|")
end

local WANT = {}
WANT["fresh widgets"] = ""
    .. "10,72,215,24,UI_SF_SchoolPick,false,false,UI_SF_SchoolPick_tooltip,true,onAttackAbility|"
    .. "10,72,440,24,UI_SF_None,true,true,UI_SF_Chain_tooltip,true,onAttackChain|"
    .. "10,126,215,24,,true,false,nil,true,onAimAbility|"
    .. "235,126,215,24,UI_SF_AimNone,false,false,UI_SF_AimPick_tooltip,true,onAimChain|"
    .. "10,126,215,24,UI_SF_None,true,true,UI_SF_BlockPick_tooltip,true,onGuardAbility|"
    .. "235,126,215,24,UI_SF_GuardNone,true,true,UI_SF_GuardPick_tooltip,true,onGuardChain|"
    .. "10,180,215,24,UI_SF_None,true,true,UI_SF_BlockPick_tooltip,true,onSneakAbility|"
    .. "235,180,215,24,UI_SF_SneakNone,true,true,UI_SF_SneakPick_tooltip,true,onSneakChain|"
    .. "10,288,215,24,,true,false,nil,true,onRestAbility|"
    .. "10,234,440,24,UI_SF_RestNone,true,true,UI_SF_RestPick_tooltip,true,onRestChain|"
    .. "10,288,440,24,UI_SF_Abilities_Empty,true,true,UI_SF_AbilityPick_tooltip,true,openAbilities 1|"
    .. "235,342,215,24,UI_SF_None,false,false,UI_SF_Placeholder_tooltip,true,openTechnique 1|"
    .. "10,342,440,24,UI_SF_Abilities_Empty,true,true,UI_SF_AbilityPick_tooltip,true,openAbilities 2|"
    .. "235,396,215,24,UI_SF_None,false,false,UI_SF_Placeholder_tooltip,true,openTechnique 2|"
    .. "10,396,440,24,UI_SF_Abilities_Empty,true,true,UI_SF_AbilityPick_tooltip,true,openAbilities 3|"
    .. "235,450,215,24,UI_SF_None,false,false,UI_SF_Placeholder_tooltip,true,openTechnique 3|"
    .. "abilities,false|layers,false|block,false|joy=2;5+6;7+8;10;11;13;15"

WANT["fresh headings"] = ""
    .. "attack@52:UI_SF_Sec_Attack|aim@106:UI_SF_Sec_Aim:hidden|guard@106:UI_SF_Sec_Guard|"
    .. "sneak@160:UI_SF_Sec_Sneak|rest@214:UI_SF_Sec_Rest|"
    .. "hk1@268:UI_SF_Sec_HK SF HK 1 UI_SF_Abilities_Empty|"
    .. "hk2@322:UI_SF_Sec_HK SF HK 2 UI_SF_Abilities_Empty|"
    .. "hk3@376:UI_SF_Sec_HK SF HK 3 UI_SF_Abilities_Empty|52,378,440,514,514,main"

WANT["fresh details"] = ""
    .. "chain=UI_SF_Detail_ChainNone/0.900|aim=UI_SF_Detail_AimNone UI_SF_Empty/0.900|"
    .. "guard=UI_SF_Detail_GuardNone UI_SF_Empty/0.900|sneak=UI_SF_Detail_SneakNone UI_SF_Empty/0.900|"
    .. "rest=UI_SF_Detail_RestNone UI_SF_Empty/0.900|school=UI_SF_Detail_SchoolOff/0.900|"
    .. "block=UI_SF_Detail_BlockOff/0.900|technique=UI_SF_Detail_Technique/0.900"

WANT["held widgets"] = ""
    .. "10,72,215,24,Fire,true,true,UI_SF_SchoolPick_tooltip,true,onAttackAbility|"
    .. "235,72,215,24,atk_spear,true,true,UI_SF_Chain_tooltip,true,onAttackChain|"
    .. "10,126,215,24,,true,false,nil,true,onAimAbility|"
    .. "10,126,440,24,UI_SF_AimNone,true,true,UI_SF_AimPick_tooltip,true,onAimChain|"
    .. "10,180,215,24,T:UI_SF_Block_Name,true,true,UI_SF_BlockPick_tooltip,true,onGuardAbility|"
    .. "235,180,215,24,UI_SF_GuardNone,true,true,UI_SF_GuardPick_tooltip,true,onGuardChain|"
    .. "10,234,215,24,UI_SF_None,true,true,UI_SF_BlockPick_tooltip,true,onSneakAbility|"
    .. "235,234,215,24,UI_SF_SneakNone,true,true,UI_SF_SneakPick_tooltip,true,onSneakChain|"
    .. "10,288,215,24,,true,false,nil,true,onRestAbility|"
    .. "10,288,440,24,UI_SF_RestNone,true,true,UI_SF_RestPick_tooltip,true,onRestChain|"
    .. "10,342,440,24,T:UI_SPT_Alpha,true,true,UI_SF_AbilityPick_tooltip,true,openAbilities 1|"
    .. "235,342,215,24,UI_SF_None,false,false,UI_SF_Placeholder_tooltip,true,openTechnique 1|"
    .. "10,396,215,24,T:UI_SPT_Tech,true,true,UI_SF_AbilityPick_tooltip,true,openAbilities 2|"
    .. "235,396,215,24,UI_SF_TechniqueChain 1,true,true,UI_SF_TechniqueChain_tooltip,true,openTechnique 2|"
    .. "10,450,440,24,UI_SF_Abilities_Empty,true,true,UI_SF_AbilityPick_tooltip,true,openAbilities 3|"
    .. "235,450,215,24,UI_SF_None,false,false,UI_SF_Placeholder_tooltip,true,openTechnique 3|"
    .. "abilities,false|layers,false|block,false|joy=1+2;4;5+6;7+8;10;11;13+14;15"

WANT["held headings"] = ""
    .. "attack@52:UI_SF_Sec_Attack|aim@106:UI_SF_Sec_Aim|guard@160:UI_SF_Sec_Guard|"
    .. "sneak@214:UI_SF_Sec_Sneak|rest@268:UI_SF_Sec_Rest|hk1@322:UI_SF_Sec_HK SF HK 1 T:UI_SPT_Alpha|"
    .. "hk2@376:UI_SF_Sec_HK SF HK 2 T:UI_SPT_Tech|hk3@430:UI_SF_Sec_HK SF HK 3 UI_SF_Abilities_Empty|"
    .. "52,432,494,568,568,main"

WANT["held details"] = ""
    .. "chain=UI_SF_Detail_ChainStyle UI_SF_ChainHeavy big/0.900|aim=UI_SF_Detail_AimNone Spear/0.900|"
    .. "guard=UI_SF_Detail_GuardNone Spear/0.900|sneak=UI_SF_Detail_SneakNone Spear/0.900|"
    .. "rest=UI_SF_Detail_RestNone Spear/0.900|school=UI_SF_Detail_SchoolOn/0.900|"
    .. "block=T:UI_SF_Block_Desc/0.650/UI_SF_Detail_BlockOn/0.900|"
    .. "technique=T:UI_SPT_TechD/0.650/UI_SF_Detail_Technique/0.900"

-- Each pose's description keeps 3 wrapped lines of 12 words (dim), then its state line.
local TRIMMED = string.rep(string.rep("word ", 11) .. "word/0.650/", 3)
WANT["pose details"] = "chain=UI_SF_Detail_ChainStyle UI_SF_ChainHeavy big/0.900|aim=" .. TRIMMED ..
    "UI_SF_Detail_AimPick Spear/0.900|guard=" .. TRIMMED .. "UI_SF_Detail_GuardPick Spear/0.900|sneak=" ..
    TRIMMED .. "UI_SF_Detail_SneakDefault Spear/0.900|rest=" .. TRIMMED .. "UI_SF_Detail_RestDefault Spear/0.900|" ..
    WANT["held details"]:match("school=.*")

-- In a picker's view the section buttons hide; the rest is as held.
WANT["block view"] = WANT["held widgets"]:gsub("true,true,(UI_SF_[%w_]+tooltip)", "true,false,%1")
    :gsub("block,false", "block,true") .. "|" .. WANT["held headings"]:gsub("494,568,568,main", "454,528,528,block")

local function pinned(k, what, got)
    k.check(got == WANT[what], "style page layout: " .. what .. " (" .. got .. ")")
end

-- Picked and default poses with a long description: the details trim it to fit the state lines.
local function poseDetails(k, page)
    local SF, was = k.SF, {}
    local long = string.rep("word ", 70)
    local function pose(picked)
        return function() return { name = "P", description = long }, picked end
    end
    local fns = { getGuardPose = pose(true), getRestPose = pose(false), getSneakPose = pose(nil),
        getAimPose = pose(true) }
    for name, fn in pairs(fns) do was[name], SF[name] = SF[name], fn end
    page:refresh(true)
    local got = detailsText(page)
    for name in pairs(fns) do SF[name] = was[name] end
    pinned(k, "pose details", got)
end

-- A fresh page (createChildren), then held items and picks (updateMain via refresh), then a picker's view.
return function(k, cleanUp)
    local SF, p, cls = k.SF, k.p, require "StyleFramework/SF_StylePage"
    local page = cls:new(0, 8, 7)
    page:initialise()
    page:createChildren()
    pinned(k, "fresh widgets", widgetsText(page, cls))
    pinned(k, "fresh headings", headingsText(page))
    pinned(k, "fresh details", detailsText(page))
    SF.registerAbility({ id = "spt_tech", name = "UI_SPT_Tech", description = "UI_SPT_TechD", moves = { "s1" },
        known = function(c) return c == p end })
    p.primary, p.secondary = k.T.spear, k.T.wand
    SF.chooseLayer(p, "spt_fire")
    SF.setGuardAbility(p, "sf_block")
    SF.setAbilitySlot(p, 1, "spt_alpha")
    SF.setAbilitySlot(p, 2, "spt_tech")
    page:refresh(true)
    pinned(k, "held widgets", widgetsText(page, cls))
    pinned(k, "held headings", headingsText(page))
    pinned(k, "held details", detailsText(page))
    page:setView("block")
    pinned(k, "block view", widgetsText(page, cls) .. "|" .. headingsText(page))
    page:setView("main")
    k.check(widgetsText(page, cls) == WANT["held widgets"] and headingsText(page) == WANT["held headings"],
        "style page layout: back to the sections, as held")
    poseDetails(k, page)
    cleanUp(k)
end
