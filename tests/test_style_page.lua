-- The Styles page's ability picker (SF_AbilityPicker.lua): its rows, what each row draws (text, place, colour, in
-- order) and its callbacks, pinned against the stubbed UI classes test_03_moves.lua puts in place (it runs first).
-- Then the page's view table and key (readView, in SF_StyleView.lua) for representative states.

-- A list that records every draw call, with what it was given.
local function RecordingList(parent, width)
    local l = { parent = parent, width = width, calls = {}, mouseoverselected = -1, over = false, overBar = false,
        bar = false }
    function l:getWidth() return self.width end
    function l:isMouseOver() return self.over end
    function l:isMouseOverScrollBar() return self.overBar end
    function l:isVScrollBarVisible() return self.bar end
    function l:drawSelection(...) self.calls[#self.calls + 1] = { "selection", ... } end
    function l:drawMouseOverHighlight(...) self.calls[#self.calls + 1] = { "highlight", ... } end
    function l:drawText(...) self.calls[#self.calls + 1] = { "text", ... } end
    return l
end

local function show(v)
    return type(v) == "number" and string.format("%.3f", v) or tostring(v)
end

-- The calls as one string: "text(Name,22,14,0.900,...)|selection(...)".
local function callsText(list)
    local out = {}
    for i, c in ipairs(list.calls) do
        local args = {}
        for j = 2, #c do args[#args + 1] = show(c[j]) end
        out[i] = c[1] .. "(" .. table.concat(args, ",") .. ")"
    end
    return table.concat(out, "|")
end

local function expect(name, ...)
    local args = {}
    for _, v in ipairs({ ... }) do args[#args + 1] = show(v) end
    return name .. "(" .. table.concat(args, ",") .. ")"
end

-- Puts fn values on SF under the given names for body(), then the old ones back (also on error).
local function withSF(SF, fns, body)
    local was = {}
    for k, fn in pairs(fns) do was[k] = SF[k]; SF[k] = fn end
    local ok, err = pcall(body)
    for k in pairs(fns) do SF[k] = was[k] end
    if not ok then error(err, 0) end
end

local function setup(T)
    local SF, p = T.SF, T.Player(7)
    function p:isDead() return false end
    function p:isRecipeKnown() return false end
    SF.registerAbility({ id = "spt_alpha", group = "UI_SPT_G", name = "UI_SPT_Alpha", colour = { 0.1, 0.2, 0.3 },
        known = function(c) return c == p end, range = 3, aim = function(c) return c end })
    SF.registerAbility({ id = "spt_beta", group = "UI_SPT_G", name = "UI_SPT_Beta",
        known = function(c) return c == p end, range = 3, aim = function(c) return c end })
    getSpecificPlayer = function() return p end
    local SFStylePage = require "StyleFramework/SF_StylePage"
    local page = SFStylePage:new(0, 8, 7)
    page:initialise()
    page:createChildren()
    local ap = page.abilityPicker
    local fake = { refreshed = {}, views = {} }
    function fake:player() return self.p end
    function fake:refresh(force) self.refreshed[#self.refreshed + 1] = tostring(force) end
    function fake:setView(v) self.views[#self.views + 1] = v end
    fake.p = p
    ap.page = fake
    return { SF = SF, p = p, ap = ap, page = page, fake = fake, check = T.check, T = T,
        alpha = SF.getAbility("spt_alpha"),
        beta = SF.getAbility("spt_beta") }
end

local function rowsText(list)
    local out = {}
    for i, row in ipairs(list.items) do
        local r = row.item
        out[i] = row.text .. ":" .. (r.head and "head" or r.info and "info" or "ability") .. ":" ..
            tostring(r.group) .. ":" .. (r.select and (r.select.kind .. "=" .. r.select.id) or "-")
    end
    return table.concat(out, "|")
end

local function refreshRows(k)
    local check, ap = k.check, k.ap
    ap.group, ap.selected, ap.key = "UI_SPT_G", nil, nil
    ap.list.yscroll = 40
    ap:refresh(true)
    check(rowsText(ap.list) == "T:UI_SPT_G:head:UI_SPT_G:group=UI_SPT_G|T:UI_SPT_Alpha:ability:UI_SPT_G:" ..
        "ability=spt_alpha|T:UI_SPT_Beta:ability:UI_SPT_G:ability=spt_beta",
        "style page picker: refresh lists the group's head then its abilities (" .. rowsText(ap.list) .. ")")
    check(ap.list.selected == 2 and ap.selected.kind == "ability" and ap.selected.id == "spt_alpha" and
        ap.list.yscroll == 40, "style page picker: nothing picked selects the first ability, keeps the scroll")
    local items = ap.list.items
    ap:refresh()
    check(ap.list.items == items, "style page picker: an unchanged key doesn't rebuild the rows")
    ap.selected = { kind = "ability", id = "spt_beta" }
    ap:refresh(true)
    check(ap.list.items ~= items and ap.list.selected == 3 and ap.selected.id == "spt_beta",
        "style page picker: forced, it rebuilds and keeps the picked ability selected")
    ap.selected = { kind = "group", id = "UI_SPT_G" }
    ap:refresh(true)
    check(ap.list.selected == 1 and ap.selected.kind == "group", "style page picker: a picked group head stays")
    ap.group, ap.selected = "UI_SPT_Nobody", nil
    ap:refresh(true)
    check(rowsText(ap.list) == "UI_SF_Abilities_None:info:nil:-" and ap.list.selected == -1 and
        ap.selected == nil, "style page picker: no abilities shows the info row (" .. rowsText(ap.list) .. ")")
    k.fake.p = nil
    ap.group = "UI_SPT_G"
    ap:refresh(true)
    check(rowsText(ap.list) == "UI_SF_Abilities_None:info:nil:-", "style page picker: no player changes nothing")
    k.fake.p = k.p
    ap:refresh(true)
end

local function head(k, item, list)
    local check, ap = k.check, k.ap
    ap.selected = { kind = "group", id = "UI_SPT_G" }
    local y = ap.drawRow(list, 100, item)
    check(y == 124 and callsText(list) == expect("selection", 0, 100, 300, 23) .. "|" ..
        expect("text", "-", 8, 104, 0.85, 0.8, 0.55, 1, "small") .. "|" ..
        expect("text", "T:UI_SPT_G", 22, 104, 0.85, 0.8, 0.55, 1, "small"),
        "style page picker: a selected head draws the selection, then its name in head colour (" ..
        callsText(list) .. ")")
    ap.selected = nil
    list.calls, list.over, list.mouseoverselected, item.index = {}, true, 5, 5
    ap.drawRow(list, 0, item)
    check(callsText(list) == expect("highlight", 0, 0, 300, 23) .. "|" ..
        expect("text", "-", 8, 4, 0.85, 0.8, 0.55, 1, "small") .. "|" ..
        expect("text", "T:UI_SPT_G", 22, 4, 0.85, 0.8, 0.55, 1, "small"),
        "style page picker: the head under the mouse is highlighted (" .. callsText(list) .. ")")
    list.calls, list.overBar = {}, true
    ap.drawRow(list, 0, item)
    check(callsText(list) == expect("text", "-", 8, 4, 0.85, 0.8, 0.55, 1, "small") .. "|" ..
        expect("text", "T:UI_SPT_G", 22, 4, 0.85, 0.8, 0.55, 1, "small"),
        "style page picker: not over the scroll bar")
    list.calls, list.overBar, list.over = {}, false, false
end

local function info(k, list)
    local item = { text = "UI_SF_Abilities_None", item = { info = true }, height = 24, index = 5 }
    list.over, list.mouseoverselected = true, 5
    local y = k.ap.drawRow(list, 10, item)
    k.check(y == 34 and callsText(list) == expect("text", "UI_SF_Abilities_None", 22, 14, 0.6, 0.6, 0.6, 1,
        "small"), "style page picker: the info row is never highlighted, idle colour (" .. callsText(list) .. ")")
    list.calls, list.over = {}, false
end

local function abilityRows(k, list)
    local check, ap, SF = k.check, k.ap, k.SF
    local alpha = { text = "T:UI_SPT_Alpha", item = { ability = k.alpha, group = "UI_SPT_G",
        select = { kind = "ability", id = "spt_alpha" } }, height = 24, index = 2 }
    ap.selected = nil
    local y = ap.drawRow(list, 0, alpha)
    check(y == 24 and callsText(list) == expect("text", "T:UI_SPT_Alpha", 44, 4, 0.1, 0.2, 0.3, 1, "small"),
        "style page picker: an unslotted ability draws in its colour, nothing on the right (" .. callsText(list) .. ")")
    list.calls = {}
    SF.setAbilitySlot(k.p, 2, "spt_alpha")
    withSF(SF, { abilitySlotKeyName = function(slot) return "K" .. slot end }, function()
        ap.drawRow(list, 0, alpha)
    end)
    local slot = "UI_SF_Abilities_InSlot 2 [K2]"
    check(callsText(list) == expect("text", "T:UI_SPT_Alpha", 44, 4, 0.1, 0.2, 0.3, 1, "small") .. "|" ..
        expect("text", slot, 300 - #slot * 7 - 10, 4, 0.45, 0.9, 0.45, 1, "small"),
        "style page picker: a slotted ability shows its slot and key on the right (" .. callsText(list) .. ")")
    list.calls, list.bar = {}, true
    withSF(SF, { abilitySlotKeyName = function() return "" end }, function() ap.drawRow(list, 0, alpha) end)
    slot = "UI_SF_Abilities_InSlot 2"
    check(callsText(list):find(expect("text", slot, 300 - #slot * 7 - 23, 4, 0.45, 0.9, 0.45, 1, "small"), 1, true),
        "style page picker: no key name, no brackets; the scroll bar moves it left (" .. callsText(list) .. ")")
    list.calls = {}
    withSF(SF, { abilitySlotKeyName = false, abilityCooldownLeft = function() return 1.5 end }, function()
        ap.drawRow(list, 0, alpha)
    end)
    local wait = "UI_SF_Ability_Recharging 1.5"
    check(callsText(list) == expect("text", "T:UI_SPT_Alpha", 44, 4, 0.1, 0.2, 0.3, 1, "small") .. "|" ..
        expect("text", wait, 300 - #wait * 7 - 23, 4, 0.9, 0.6, 0.4, 1, "small"),
        "style page picker: recharging shows the seconds left instead of the slot (" .. callsText(list) .. ")")
    list.calls, list.bar = {}, false
    SF.setAbilitySlot(k.p, 2, nil)
end

local function plainRows(k, list)
    local check, ap = k.check, k.ap
    local beta = { text = "T:UI_SPT_Beta", item = { ability = k.beta, group = "UI_SPT_G",
        select = { kind = "ability", id = "spt_beta" } }, height = 24, index = 3 }
    local colour = k.beta.colour
    k.beta.colour = {}
    ap.selected = { kind = "ability", id = "spt_beta" }
    ap.drawRow(list, 0, beta)
    check(callsText(list) == expect("selection", 0, 0, 300, 23) .. "|" ..
        expect("text", "T:UI_SPT_Beta", 44, 4, 0.9, 0.9, 0.9, 1, "small"),
        "style page picker: no colour falls back to the text colour (" .. callsText(list) .. ")")
    k.beta.colour = colour
    list.calls, k.fake.p = {}, nil
    ap.drawRow(list, 0, beta)
    check(callsText(list) == expect("selection", 0, 0, 300, 23) .. "|" ..
        expect("text", "T:UI_SPT_Beta", 44, 4, 0.8, 0.8, 0.85, 1, "small"),
        "style page picker: no player, nothing on the right (" .. callsText(list) .. ")")
    k.fake.p = k.p
    local orphan = RecordingList(nil, 300)
    orphan.over, orphan.mouseoverselected = true, 3
    ap.drawRow(orphan, 0, beta)
    check(callsText(orphan) == expect("highlight", 0, 0, 300, 23) .. "|" ..
        expect("text", "T:UI_SPT_Beta", 44, 4, 0.8, 0.8, 0.85, 1, "small"),
        "style page picker: a list with no picker still highlights and draws (" .. callsText(orphan) .. ")")
end

local function drawRows(k)
    local list = RecordingList(k.ap, 300)
    head(k, { text = "T:UI_SPT_G", item = { head = true, group = "UI_SPT_G", open = true,
        select = { kind = "group", id = "UI_SPT_G" } }, height = 24, index = 1 }, list)
    info(k, list)
    abilityRows(k, list)
    plainRows(k, list)
end

local function callbacks(k)
    local check, ap, SF, fake = k.check, k.ap, k.SF, k.fake
    ap.group, ap.slot, ap.selected = "UI_SPT_G", nil, { kind = "ability", id = "spt_beta" }
    ap:refresh(true)
    ap.list.selected = 2
    ap:onSelect(ap.list.items[2].item)
    check(ap.selected.id == "spt_alpha" and ap.slotButtons[1].enabled and ap.slotButtons[1].visible and
        not ap.saveButton.visible, "style page picker: selecting a row picks it; no target slot shows the slot row")
    ap:onSlot(ap.slotButtons[1])
    check(SF.getAbilitySlotId(k.p, 1) == "spt_alpha" and fake.refreshed[#fake.refreshed] == "true",
        "style page picker: a slot button puts it there and refreshes the page")
    check(ap.slotButtons[1].title == "UI_SF_Abilities_ClearSlot 1", "style page picker: then it offers Clear")
    ap:onSlot(ap.slotButtons[1])
    check(SF.getAbilitySlotId(k.p, 1) == nil, "style page picker: pressed again, it clears the slot")
    ap.slot = 2
    ap:onSave()
    check(SF.getAbilitySlotId(k.p, 2) == "spt_alpha" and fake.views[#fake.views] == "main",
        "style page picker: Save puts it in the target slot and goes back")
    ap:onSave()
    check(SF.getAbilitySlotId(k.p, 2) == "spt_alpha" and #fake.views == 2,
        "style page picker: Save with the same ability keeps it in the slot and goes back")
    ap:refresh(true)
    check(ap.clearButton.visible and ap.clearButton.enabled, "style page picker: Clear is offered on a filled slot")
    ap:onClear()
    check(SF.getAbilitySlotId(k.p, 2) == nil, "style page picker: Clear empties the slot")
    ap:onBack()
    ap:onCancel()
    check(#fake.views == 5, "style page picker: Back and Cancel go back to the sections")
    ap.slot = nil
end

-- Opened on a slot, with two groups: what's in it is picked and shown, its group first and open, the others folded.
local function openedOnSlot(k)
    local check, ap, SF, p = k.check, k.ap, k.SF, k.p
    SF.registerAbility({ id = "spt_gamma", group = "UI_SPT_H", name = "UI_SPT_Gamma",
        known = function(c) return c == p end, range = 3, aim = function(c) return c end })
    local groups = SF.getAbilityGroups
    SF.getAbilityGroups = function() return { "UI_SPT_G", "UI_SPT_H" } end
    ap.folds = {}
    local HEAD_G, HEAD_H = "T:UI_SPT_G:head:UI_SPT_G:group=UI_SPT_G", "T:UI_SPT_H:head:UI_SPT_H:group=UI_SPT_H"
    local GAMMA = "T:UI_SPT_Gamma:ability:UI_SPT_H:ability=spt_gamma"
    local ok, err = pcall(function()
        SF.setAbilitySlot(p, 1, "spt_gamma")
        SF.setAbilitySlot(p, 2, "spt_beta")
        ap:open(1)
        check(rowsText(ap.list) == HEAD_H .. "|" .. GAMMA .. "|" .. HEAD_G, "style page picker: the slot's ability's "
            .. "group comes first and open, the other is folded (" .. rowsText(ap.list) .. ")")
        check(ap.list.selected == 2 and ap:selectedAbility().id == "spt_gamma",
            "style page picker: the slot's ability is picked, not the top one")
        ap:onSave()
        check(SF.getAbilitySlotId(p, 1) == "spt_gamma", "style page picker: opened and saved, the slot keeps it")
        ap:open(2)
        check(ap:selectedAbility().id == "spt_beta" and ap.list.selected == 3,
            "style page picker: opened on another slot, that slot's ability is picked")

        -- Folding its group by a click keeps the pick, and Save still saves it.
        ap.list.selected = 1 -- what the game's list does before it calls back
        ap:onClick(ap.list.items[1].item)
        check(rowsText(ap.list) == HEAD_G .. "|" .. HEAD_H and ap.list.selected == -1,
            "style page picker: a click folds the group (" .. rowsText(ap.list) .. ")")
        check(ap:selectedAbility().id == "spt_beta" and ap.saveButton.title == "UI_SF_Save" and ap.saveButton.enabled,
            "style page picker: the pick stays while its group is folded")
        ap:onSave()
        check(SF.getAbilitySlotId(p, 2) == "spt_beta", "style page picker: and Save keeps it in the slot")
        ap:open(2)
        check(ap.list.selected == 3, "style page picker: opened again, the group is open again")

        -- An empty slot picks nothing, so Save can't fill it by accident.
        ap:open(3)
        check(ap:selectedAbility() == nil and ap.list.selected == -1 and not ap.saveButton.enabled
            and not ap.clearButton.enabled,
        "style page picker: an empty slot has nothing picked, Save and Clear are off")

        -- A controller: down picks a group, and Save opens it.
        ap.folds = {}
        ap:refresh(true)
        ap:onJoypadDirDown({})
        check(ap.list.selected == 1 and ap.saveButton.title == "UI_SF_Abilities_Unfold" and ap.saveButton.enabled,
            "style page picker: the controller's first step picks the top group, and Save offers to open it")
        ap:onSave()
        check(ap.list.items[1].item.open and ap.list.selected == 1 and ap.saveButton.title == "UI_SF_Abilities_Fold",
            "style page picker: it opens, and offers to fold it")
        ap:onJoypadDirDown({})
        check(ap:selectedAbility().id == "spt_alpha" and ap.saveButton.title == "UI_SF_Save",
            "style page picker: the next step picks its first ability, and Save saves again")
    end)
    SF.getAbilityGroups = groups
    for slot = 1, SF.ABILITY_SLOTS do SF.setAbilitySlot(p, slot, nil) end
    SF.getAbility("spt_gamma").known = function() return false end
    ap.slot, ap.selected, ap.current, ap.folds = nil, nil, nil, {}
    check(ok, "style page picker: opening on a slot runs without error: " .. tostring(err))
end

-- The picker lives in its own module, the page uses that class.
local function module(k)
    local ok, Picker = pcall(require, "StyleFramework/SF_AbilityPicker")
    k.check(ok and type(Picker) == "table" and Picker.drawRow == k.ap.drawRow and Picker.refresh == k.ap.refresh,
        "style page picker: SF_AbilityPicker.lua returns the page's picker class (" .. tostring(Picker) .. ")")
end

-- A view table as one stable string: sorted keys, items by full type, registered things (below the top) by id.
local function dump(v, depth)
    if type(v) == "string" then return string.format("%q", v) end
    if type(v) == "function" then return "fn" end
    if type(v) ~= "table" then return tostring(v) end
    if v.getFullType then return "item:" .. v:getFullType() end
    if depth > 1 and v.id ~= nil then return "#" .. tostring(v.id) end
    if depth > 5 then return "{...}" end
    local keys = {}
    for key in pairs(v) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for i, key in ipairs(keys) do out[i] = tostring(key) .. "=" .. dump(v[key], depth + 1) end
    return "{" .. table.concat(out, ",") .. "}"
end

-- A view as text: SF.describe's slots (passed through as is) only by slot and whether live.
local function viewText(view)
    local copy, slots = {}, {}
    for key, value in pairs(view) do copy[key] = value end
    for i, s in ipairs(view.slots) do slots[i] = tostring(s.slot) .. ":" .. tostring(s.live) end
    copy.slots = table.concat(slots, ",")
    return dump(copy, 1)
end

-- The page's view (readView) and its key for the player as they are now.
local function readNow(page)
    page:refresh(true)
    return viewText(page.viewData), page.key
end

local NO_POSES = "poses={aim={picked=false},guard={picked=false},rest={picked=false},sneak={picked=false},"
    .. "sneakWalk={picked=false},walk={picked=false}}"
local EMPTY_HANDS = "loadout={aiming=false,emptyHanded=true,inVehicle=false,offHanded=false,oneHanded=false," ..
    "signature=\"-,-,asv\",slots={both={live=true},primary={live=false},secondary={live=false}},sneaking=false," ..
    "twoHanded=false,worn={}}"
local BOTH_HANDS = "loadout={aiming=false,emptyHanded=false,inVehicle=false,offHanded=true,oneHanded=false," ..
    "primary=item:Base.Spear,secondary=item:MyMod.Wand,signature=\"2,5,asv\",slots={both={live=false}," ..
    "primary={item=item:Base.Spear,live=true},secondary={item=item:MyMod.Wand,live=true}},sneaking=false," ..
    "twoHanded=false,worn={}}"
local BLOCKS = "blocks={1=#sf_block,2=#sft_shield}"
local SPEAR = "defaultChain={1=\"atk_spear:s1\",2=\"atk_spear:s2\",3=\"atk_spear:s3\",4=\"atk_spear:s1\"}," ..
    "guardActive=#sf_block,heavyStyle=#atk_spear,hold=\"Base.Spear+MyMod.Wand\"," ..
    "holdName=\"UI_SF_Hold_Pair Spear Wand\",layers={1=#spt_fire,2=#spt_ice},"
local SNEAKS = "sneakActive=#test_sneak_cloak,"
local KEY_EMPTY = "-,-,asv|nil|-|-" ..
    "|false|-|false|-|false|-|false|-|false|-|false|nil|false|nil|-|-|Bnil|Bsf_block|Bsft_shield|" ..
    "Snil|Stest_sneak_cloak|"
local KEY_SPEAR = "|-|-|false|-|false|-|false|-|false|-|false|-|false|"
local KEY_DEFAULT = "|nil|atk_spear|atk_spear:s1,atk_spear:s2,atk_spear:s3,atk_spear:s1|"

local function step(i, move)
    return i .. "={grip=\"two\",group=\"atk_spear\",move=\"" .. move .. "\",name=\"" .. move ..
        "\",ref=\"atk_spear:" .. move .. "\",style=\"atk_spear\"}"
end

-- Nothing held or picked, then the hotkey slots filled.
local function emptyViews(k, page)
    local SF, p, check = k.SF, k.p, k.check
    local want = "{" .. BLOCKS .. ",hold=\"empty\",holdName=\"UI_SF_Empty\",layers={}," ..
        EMPTY_HANDS .. ",own=false," .. NO_POSES ..
        ",slots=\"primary:false,secondary:false,both:true\"," .. SNEAKS .. "sneaks={1=#test_sneak_cloak},steps={}}"
    local v, key = readNow(page)
    check(v == want, "style page view: nothing held reads the empty view (" .. v .. ")")
    check(key == KEY_EMPTY .. "nil|nil|nil", "style page view: nothing held, its key (" .. key .. ")")
    for slot = 1, SF.ABILITY_SLOTS do SF.setAbilitySlot(p, slot, slot % 2 == 1 and "spt_alpha" or "spt_beta") end
    v, key = readNow(page)
    check(v == want, "style page view: hotkey slots don't change the view table (" .. v .. ")")
    check(key == KEY_EMPTY .. "nil|spt_beta|spt_alpha", "style page view: the key ends with the slots (" .. key .. ")")
end

-- Both hands held (layers deduped, unknown left out), then a layer, block, sneak pick and own chain chosen.
local function heldViews(k, page)
    local SF, p, check = k.SF, k.p, k.check
    SF.registerLayer{ id = "spt_fire", items = { "MyMod.Wand", "Base.Spear" }, name = "Fire" }
    SF.registerLayer{ id = "spt_ice", items = { "MyMod.Wand" }, name = "Ice" }
    SF.registerLayer{ id = "spt_hidden", items = { "MyMod.Wand" }, known = function() return false end }
    p.primary, p.secondary = k.T.spear, k.T.wand
    local v, key = readNow(page)
    local want = "{" .. BLOCKS .. "," .. SPEAR .. BOTH_HANDS .. ",own=false," .. NO_POSES ..
        ",slots=\"primary:true,secondary:true,both:false\"," .. SNEAKS .. "sneaks={1=#test_sneak_cloak}," ..
        "source=\"atk_spear\",steps={" .. step(1, "s1") .. "," .. step(2, "s2") .. "," .. step(3, "s3") ..
        "},weapon=item:Base.Spear}"
    check(v == want, "style page view: both hands read the held view (" .. v .. ")")
    check(key == "2,5,asv|atk_spear" .. KEY_SPEAR .. "nil|false" .. KEY_DEFAULT .. "atk_spear:s1|atk_spear:s2|" ..
        "atk_spear:s3|Lspt_fire|Lspt_ice|Bnil|Bsf_block|Bsft_shield|Snil|Stest_sneak_cloak|nil|spt_beta|spt_alpha",
        "style page view: both hands, its key (" .. key .. ")")
    check(SF.chooseLayer(p, "spt_ice") and SF.setGuardAbility(p, "sf_block") and
        SF.setSneakAbility(p, "test_sneak_cloak"), "style page view: the picks are taken")
    SF.setChain(p, { "atk_spear:s2", "atk_spear:s1" })
    v, key = readNow(page)
    want = "{blockPick=\"sf_block\"," .. BLOCKS .. ",chosen=\"spt_ice\"," .. SPEAR .. BOTH_HANDS .. ",own=true," ..
        NO_POSES .. ",slots=\"primary:true,secondary:true,both:false\"," .. SNEAKS ..
        "sneakPick=\"test_sneak_cloak\",sneaks={1=#test_sneak_cloak},source=\"player\",steps={" .. step(1, "s2") ..
        "," .. step(2, "s1") .. "},weapon=item:Base.Spear}"
    check(v == want, "style page view: the picks and own chain show in the view (" .. v .. ")")
    check(key == "2,5,asv|player" .. KEY_SPEAR .. "spt_ice|true" .. KEY_DEFAULT .. "atk_spear:s2|atk_spear:s1|" ..
        "Lspt_fire|Lspt_ice|Bsf_block|Bsf_block|Bsft_shield|Stest_sneak_cloak|Stest_sneak_cloak|nil|spt_beta|" ..
        "spt_alpha", "style page view: the picks, their key (" .. key .. ")")
    return want, key
end

-- readView lives in SF_StyleView.lua and reads the same table and key the page does.
local function viewModule(k, page, want, wantKey)
    local ok, View = pcall(require, "StyleFramework/SF_StyleView")
    local v, key
    if ok and type(View) == "table" and View.readView then
        local view
        view, key = View.readView(k.p)
        v = viewText(view)
    end
    k.check(v == want and key == wantKey and page.key == wantKey,
        "style page view: SF_StyleView.readView reads the page's view (" .. tostring(View) .. ")")
end

local function cleanUp(k)
    local SF, p = k.SF, k.p
    SF.setChain(p, nil)
    SF.chooseLayer(p, nil)
    SF.setGuardAbility(p, nil)
    SF.setSneakAbility(p, nil)
    for slot = 1, SF.ABILITY_SLOTS do SF.setAbilitySlot(p, slot, nil) end
    p.primary, p.secondary = nil, nil
end

-- A chain no style gives: a mod's chain source names what's held, a technique its ability (both used to throw).
local function givenChains(k, page)
    local SF, p, check = k.SF, k.p, k.check
    local given
    SF.registerChainSource("spt_source", function(c) return c == p and given or nil, "spell" end)
    p.primary = k.T.Item("Base.Wand", { name = "Wand", weapon = true })
    given = { "sf.1h_side" }
    local ok, err = pcall(page.refresh, page, true)
    local View = require "StyleFramework/SF_StyleView"
    local view = View.readView(p)
    check(ok and view.source == "source:spt_source:spell" and View.chainButtonLabel(view) == "Wand",
        "style page: opens with a chain source's chain, named after what's held (" .. tostring(err) .. ")")
    check(View.chainButtonLabel({ source = "technique:spt_alpha", holdName = "Wand" }) == View.tr("UI_SPT_Alpha"),
        "style page: a technique's chain is named after it")
    given, p.primary = nil, nil
    page:refresh(true)
end

local function readViews(k, page)
    givenChains(k, page)
    emptyViews(k, page)
    local want, key = heldViews(k, page)
    viewModule(k, page, want, key)
    cleanUp(k)
end

-- The page's widgets, headings and detail lines (tests/style_page_layout.lua), against this file's setup.
local function layout(k)
    dofile(k.T.here .. "/tests/style_page_layout.lua")(k, cleanUp)
end

return function(T)
    local k = setup(T)
    refreshRows(k)
    drawRows(k)
    callbacks(k)
    openedOnSlot(k)
    module(k)
    readViews(k, k.page)
    layout(k)
end
