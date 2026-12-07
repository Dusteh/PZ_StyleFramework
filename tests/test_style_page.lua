-- The Styles page's ability picker (SF_AbilityPicker.lua): its rows, what each row draws (text, place, colour, in
-- order) and its callbacks, pinned against the stubbed UI classes test_03_moves.lua puts in place (it runs first).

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
    return { SF = SF, p = p, ap = ap, fake = fake, check = T.check, alpha = SF.getAbility("spt_alpha"),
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
        expect("text", "T:UI_SPT_G", 6, 104, 0.85, 0.8, 0.55, 1, "small"),
        "style page picker: a selected head draws the selection, then its name in head colour (" ..
        callsText(list) .. ")")
    ap.selected = nil
    list.calls, list.over, list.mouseoverselected, item.index = {}, true, 5, 5
    ap.drawRow(list, 0, item)
    check(callsText(list) == expect("highlight", 0, 0, 300, 23) .. "|" ..
        expect("text", "T:UI_SPT_G", 6, 4, 0.85, 0.8, 0.55, 1, "small"),
        "style page picker: the head under the mouse is highlighted (" .. callsText(list) .. ")")
    list.calls, list.overBar = {}, true
    ap.drawRow(list, 0, item)
    check(callsText(list) == expect("text", "T:UI_SPT_G", 6, 4, 0.85, 0.8, 0.55, 1, "small"),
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
    check(y == 24 and callsText(list) == expect("text", "T:UI_SPT_Alpha", 22, 4, 0.1, 0.2, 0.3, 1, "small"),
        "style page picker: an unslotted ability draws in its colour, nothing on the right (" .. callsText(list) .. ")")
    list.calls = {}
    SF.setAbilitySlot(k.p, 2, "spt_alpha")
    withSF(SF, { abilitySlotKeyName = function(slot) return "K" .. slot end }, function()
        ap.drawRow(list, 0, alpha)
    end)
    local slot = "UI_SF_Abilities_InSlot 2 [K2]"
    check(callsText(list) == expect("text", "T:UI_SPT_Alpha", 22, 4, 0.1, 0.2, 0.3, 1, "small") .. "|" ..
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
    check(callsText(list) == expect("text", "T:UI_SPT_Alpha", 22, 4, 0.1, 0.2, 0.3, 1, "small") .. "|" ..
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
        expect("text", "T:UI_SPT_Beta", 22, 4, 0.9, 0.9, 0.9, 1, "small"),
        "style page picker: no colour falls back to the text colour (" .. callsText(list) .. ")")
    k.beta.colour = colour
    list.calls, k.fake.p = {}, nil
    ap.drawRow(list, 0, beta)
    check(callsText(list) == expect("selection", 0, 0, 300, 23) .. "|" ..
        expect("text", "T:UI_SPT_Beta", 22, 4, 0.8, 0.8, 0.85, 1, "small"),
        "style page picker: no player, nothing on the right (" .. callsText(list) .. ")")
    k.fake.p = k.p
    local orphan = RecordingList(nil, 300)
    orphan.over, orphan.mouseoverselected = true, 3
    ap.drawRow(orphan, 0, beta)
    check(callsText(orphan) == expect("highlight", 0, 0, 300, 23) .. "|" ..
        expect("text", "T:UI_SPT_Beta", 22, 4, 0.8, 0.8, 0.85, 1, "small"),
        "style page picker: a list with no picker still highlights and draws (" .. callsText(orphan) .. ")")
end

local function drawRows(k)
    local list = RecordingList(k.ap, 300)
    head(k, { text = "T:UI_SPT_G", item = { head = true, group = "UI_SPT_G",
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
    check(SF.getAbilitySlotId(k.p, 2) == nil, "style page picker: Save on its own slot clears it")
    ap:onBack()
    ap:onCancel()
    check(#fake.views == 4, "style page picker: Back and Cancel go back to the sections")
    ap.slot = nil
end

-- The picker lives in its own module, the page uses that class.
local function module(k)
    local ok, Picker = pcall(require, "StyleFramework/SF_AbilityPicker")
    k.check(ok and type(Picker) == "table" and Picker.drawRow == k.ap.drawRow and Picker.refresh == k.ap.refresh,
        "style page picker: SF_AbilityPicker.lua returns the page's picker class (" .. tostring(Picker) .. ")")
end

return function(T)
    local k = setup(T)
    refreshRows(k)
    drawRows(k)
    callbacks(k)
    module(k)
end
