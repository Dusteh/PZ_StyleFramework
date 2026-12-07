-- Characterization tests of client SF_SandboxFactionPicker.lua: the selected-factions list (Remove button rect,
-- row drawing, clicks, wheel, empty render), the picker widget (children/geometry/order, dropdown & list rebuilds,
-- add/remove/getText/setText, custom faction modal) and Picker.install (SandboxOptionsScreen and
-- ISServerSandboxOptionsUI hooks: installed once, originals chained with the same arguments and returns).
-- tests/test_12_abilities.lua keeps its smoke test; this file reloads the module against its own UI stubs and puts
-- every stubbed global (ISPanel, ISPanelJoypad, ISScrollingListBox, SandboxOptionsScreen, ...) back at the end.

local check

local MODULE = "StyleFramework/SF_SandboxFactionPicker"
local GLOBALS = { "ISPanel", "ISPanelJoypad", "ISScrollingListBox", "ISComboBox", "ISButton", "ISTextBox",
    "UIFont", "SandboxOptionsScreen", "ISServerSandboxOptionsUI", "SF_SandboxFactionPicker", "getTextManager",
    "getTextOrNull", "getText", "getCore", "Events" }
local PRELOADS = { "ISUI/ISPanel", "ISUI/ISComboBox", "ISUI/ISButton", "ISUI/ISScrollingListBox", "ISUI/ISTextBox" }
local OPTION = "TestFP.Factions"

local function pack(...)
    return { n = select("#", ...), ... }
end

-- True when every argument is truthy (keeps multi-condition checks flat).
local function all(...)
    for i = 1, select("#", ...) do if not select(i, ...) then return false end end
    return true
end

local function joinArgs(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    return table.concat(parts, ",")
end

-- UI stubs (then: load, selected-factions list, picker widget, Picker.install) ----------------------------------
local function newClass(name)
    local cls = { Type = name }
    cls.__index = cls
    function cls:derive(t)
        local c = setmetatable({ Type = t }, { __index = self })
        c.__index = c
        return c
    end
    return cls
end

local function addGeometry(cls)
    function cls:initialise() self.initialised = true end
    function cls:instantiate() self.instantiated = true end
    function cls:setWidth(w) self.width = w end
    function cls:getWidth() return self.width end
    function cls:getHeight() return self.height end
    function cls:getX() return self.x end
    function cls:getY() return self.y end
    function cls:setX(v) self.x = v end
    function cls:setY(v) self.y = v end
    function cls:getRight() return self.x + self.width end
end

local function newPanelClass()
    local P = newClass("ISPanel")
    addGeometry(P)
    function P:new(x, y, w, h) return setmetatable({ x = x, y = y, width = w, height = h }, self) end
    function P:createChildren() self.baseCreateChildren = true end
    function P:addChild(c)
        self.children = self.children or {}
        self.children[#self.children + 1] = c
        c.parent = self
    end
    function P:removeChild(c)
        for i = #(self.children or {}), 1, -1 do
            if self.children[i] == c then table.remove(self.children, i) end
        end
    end
    return P
end

local function newListClass()
    local L = newClass("ISScrollingListBox")
    addGeometry(L)
    function L:new(x, y, w, h)
        return setmetatable({ x = x, y = y, width = w, height = h, items = {}, itemheight = 10, calls = {} }, self)
    end
    function L:log(name, ...)
        self.calls[#self.calls + 1] = select("#", ...) == 0 and name or (name .. " " .. joinArgs(...))
    end
    function L:clear() self.items = {} end
    function L:addItem(text, item)
        self.items[#self.items + 1] = { text = text, item = item, index = #self.items + 1 }
    end
    function L:rowAt(_, y) return math.floor(y / self.itemheight) + 1 end
    function L:drawRect(...) self:log("rect", ...) end
    function L:drawRectBorder(...) self:log("border", ...) end
    function L:drawText(...) self:log("text", ...) end
    function L:onMouseDown(x, y) self:log("baseDown", x, y) return "base" end
    function L:onMouseWheel(del) self:log("baseWheel", del) return true end
    function L:render() self:log("baseRender") end
    function L:getScrollHeight() return self.scrollH or 0 end
    function L:getMouseX() return self.mouseX or -1 end
    function L:isVScrollBarVisible() return self.vbar == true end
    function L:isMouseOverScrollBar() return self.overBar == true end
    return L
end

local function newWidgetClasses(c)
    local Combo = newClass("ISComboBox")
    addGeometry(Combo)
    function Combo:new(x, y, w, h, target, onchange)
        return setmetatable({ x = x, y = y, width = w, height = h, target = target, onchange = onchange,
            options = {} }, self)
    end
    function Combo:addOption(text) self.options[#self.options + 1] = text end
    function Combo:clear() self.options = {} end
    local Button = newClass("ISButton")
    addGeometry(Button)
    function Button:new(x, y, w, h, title, target, onclick)
        return setmetatable({ x = x, y = y, width = w, height = h, title = title, target = target,
            onclick = onclick }, self)
    end
    local TextBox = newClass("ISTextBox")
    function TextBox:new(...)
        local o = setmetatable({ args = pack(...) }, self)
        c.modals[#c.modals + 1] = o
        return o
    end
    function TextBox:initialise() self.initialised = true end
    function TextBox:addToUIManager() self.added = true end
    return Combo, Button, TextBox
end

local function newEvents(c)
    local function bucket(name)
        return { Add = function(fn) c.events[#c.events + 1] = { name = name, fn = fn } end }
    end
    return { OnMainMenuEnter = bucket("OnMainMenuEnter"), OnGameStart = bucket("OnGameStart") }
end

local DISCOVERED = {
    { key = "echoes:[KS]", kind = "echoes", kindLabel = "Echoes", id = "[KS]", name = "Command" },
    { key = "alife:kettle", kind = "alife", kindLabel = "A-Life", id = "kettle", name = "Kettle" },
    { key = "bandits:b1", kind = "bandits", kindLabel = "Bandits", id = "b1", name = "Bandits One" },
}

local function installStubs(c)
    ISPanel = newPanelClass()
    ISPanelJoypad = ISPanel
    ISScrollingListBox = newListClass()
    ISComboBox, ISButton, ISTextBox = newWidgetClasses(c)
    UIFont = { Small = "S" }
    local tm = { getFontHeight = function() return 14 end,
        MeasureStringX = function(_, _, text) return #text * 7 end }
    getTextManager = function() return tm end
    getTextOrNull = function() return nil end
    getText = nil
    getCore = function()
        return { getScreenWidth = function() return 1000 end, getScreenHeight = function() return 600 end }
    end
    Events = newEvents(c)
    SandboxOptionsScreen, ISServerSandboxOptionsUI, SF_SandboxFactionPicker = nil, nil, nil
    for _, name in ipairs(PRELOADS) do package.preload[name] = function() end end
    c.SF.discoverNpcFactions = function() return c.discovered end
end

local function save(c)
    c.savedGlobals, c.savedPreloads = {}, {}
    for _, name in ipairs(GLOBALS) do c.savedGlobals[name] = rawget(_G, name) end
    for _, name in ipairs(PRELOADS) do c.savedPreloads[name] = package.preload[name] end
    c.savedLoaded = package.loaded[MODULE]
    c.savedPickerApi = rawget(c.SF, "_SandboxFactionPicker")
    c.savedDiscover = rawget(c.SF, "discoverNpcFactions")
end

local function restore(c)
    for _, name in ipairs(GLOBALS) do rawset(_G, name, c.savedGlobals[name]) end
    for _, name in ipairs(PRELOADS) do package.preload[name] = c.savedPreloads[name] end
    package.loaded[MODULE] = c.savedLoaded
    c.SF._SandboxFactionPicker = c.savedPickerApi
    c.SF.discoverNpcFactions = c.savedDiscover
end

local function newPicker(text, width, tooltip)
    local p = SF_SandboxFactionPicker:new(0, 0, width or 300, nil, { name = OPTION, text = text or "" }, tooltip)
    p:initialise()
    p:instantiate()
    p:createChildren()
    return p
end

local function load(c)
    c.SF.registerSandboxFactionOption(OPTION)
    package.loaded[MODULE] = nil
    local ret = require(MODULE)
    c.Picker = c.SF._SandboxFactionPicker
    check(ret == c.SF and type(c.Picker) == "table" and type(c.Picker.install) == "function",
        "faction picker: module returns SF and exposes SF._SandboxFactionPicker.install")
    check(c.Picker.DEFAULT_HEIGHT == 120, "faction picker: DEFAULT_HEIGHT is top row + gap + 4 list rows (120)")
    check(#c.events == 2 and c.events[1].name == "OnMainMenuEnter" and c.events[1].fn == c.Picker.install
        and c.events[2].name == "OnGameStart" and c.events[2].fn == c.Picker.install,
        "faction picker: load registers Picker.install on OnMainMenuEnter then OnGameStart")
end

local function listRect(c)
    local list = newPicker("").selectedList
    local r = pack(list:removeButtonRect(22, 22))
    check(r.n == 5 and joinArgs(unpack(r, 1, r.n)) == "242,24,54,18,Remove",
        "faction picker list: removeButtonRect returns x, y, w, h, label right-aligned in the row")
    list.vbar = true
    check(joinArgs(list:removeButtonRect(0, 10)) == "228,-3,54,16,Remove",
        "faction picker list: removeButtonRect leaves room for the scroll bar; min height 16")
    c.list = list
end

local function listDraw()
    local list = newPicker("").selectedList
    local ret = pack(list:doDrawItem(22, { text = "Abc", index = 2 }, true))
    check(ret.n == 1 and ret[1] == 44, "faction picker list: doDrawItem returns y + itemheight")
    check(table.concat(list.calls, "|") == "rect 0,22,300,22,0.12,1,1,1|border 0,22,300,22,0.2,0.45,0.45,0.5"
        .. "|text Abc,6,26,0.94,0.96,1,1,S|rect 242,24,54,18,0.65,0.42,0.14,0.14"
        .. "|border 242,24,54,18,0.75,0.75,0.35,0.35|text Remove,248,26,1,1,1,1,S",
        "faction picker list: alternate row draws background, label and idle Remove button")
    list.calls, list.mouseoverselected, list.mouseX = {}, 2, 250
    list:doDrawItem(0, { text = string.rep("x", 40), index = 2 }, false)
    check(table.concat(list.calls, "|") == "rect 0,0,300,22,0.05,1,1,1|border 0,0,300,22,0.2,0.45,0.45,0.5"
        .. "|text " .. string.rep("x", 29) .. "...,6,4,0.94,0.96,1,1,S|rect 242,2,54,18,0.85,0.72,0.2,0.2"
        .. "|border 242,2,54,18,0.95,0.95,0.45,0.45|text Remove,248,4,1,1,1,1,S",
        "faction picker list: long label is clipped with ... and hovered Remove button is highlighted")
    list.calls, list.overBar = {}, true
    list:doDrawItem(0, { text = "A", index = 2 }, false)
    check(list.calls[4] == "rect 242,2,54,18,0.65,0.42,0.14,0.14",
        "faction picker list: Remove button is not highlighted while the mouse is over the scroll bar")
end

local function listMouse()
    local p = newPicker("echoes:[KS], alife:kettle")
    local list = p.selectedList
    check(pack(list:onMouseDown(250, 30)).n == 0 and p:getText() == "echoes:[KS]" and #list.calls == 0,
        "faction picker list: clicking a row's Remove button removes that faction only")
    check(pack(list:onMouseDown(10, 5)).n == 0 and list.calls[1] == "baseDown 10,5" and p:getText() == "echoes:[KS]",
        "faction picker list: clicking elsewhere on a row falls through to ISScrollingListBox.onMouseDown")
    list.calls = {}
    list:onMouseDown(250, 200)
    check(list.calls[1] == "baseDown 250,200", "faction picker list: click below the rows falls through")
    p:removeFaction("echoes:[KS]")
    list.calls = {}
    check(pack(list:onMouseDown(250, 5)).n == 0 and #list.calls == 0,
        "faction picker list: clicks on an empty list are ignored")
end

local function listWheelRender()
    local list = newPicker("").selectedList
    check(list:onMouseWheel(1) == false and #list.calls == 0,
        "faction picker list: wheel is not consumed when the rows fit")
    list.scrollH = 500
    check(list:onMouseWheel(-1) == true and list.calls[1] == "baseWheel -1",
        "faction picker list: wheel scrolls through ISScrollingListBox when the rows overflow")
    list.calls = {}
    list:render()
    check(table.concat(list.calls, "|") == "baseRender|text No factions selected,8,39,0.55,0.58,0.64,0.9,S",
        "faction picker list: empty list renders the 'No factions selected' hint")
    local full = newPicker("bandits:b1").selectedList
    full:render()
    check(table.concat(full.calls, "|") == "baseRender", "faction picker list: non-empty list renders no hint")
end

local function pickerNew()
    local p = SF_SandboxFactionPicker:new(5, 6, 100, nil, { name = OPTION, text = "" }, "tip")
    check(p.x == 5 and p.y == 6 and p.width == 240 and p.height == 120 and p.sfFactionPicker == true
        and p.setting.name == OPTION and p.tooltip == "tip" and #p.selectedKeys == 0 and #p.availableKeys == 0,
        "faction picker: new clamps width to 240, defaults height and starts with nothing selected")
    check(SF_SandboxFactionPicker:new(0, 0, 500, 77).width == 500 and SF_SandboxFactionPicker:new(0, 0, 500, 77).height
        == 77, "faction picker: new keeps a wider width and an explicit height")
end

local function pickerChildren()
    local p = newPicker("alife:kettle", 300, "tip")
    local combo, btn, list = p.combo, p.customBtn, p.selectedList
    check(all(p.baseCreateChildren == true, #p.children == 3, p.children[1] == combo, p.children[2] == btn,
        p.children[3] == list), "faction picker: createChildren adds dropdown, + button, then selected list")
    check(all(joinArgs(combo.x, combo.y, combo.width, combo.height, combo.font) == "0,0,270,24,S", combo.target == p,
        combo.onchange == SF_SandboxFactionPicker.onComboSelect, combo.tooltip.defaultTooltip == "tip",
        combo.initialised), "faction picker: dropdown geometry, font, tooltip and change handler")
    check(all(joinArgs(btn.x, btn.y, btn.width, btn.height, btn.title) == "274,0,26,24,+", btn.target == p,
        btn.onclick == SF_SandboxFactionPicker.onAddCustomClick, btn.initialised,
        btn.tooltip == "Add a custom faction ID (e.g. echoes:[KS] or alife:alife_kettle)"),
        "faction picker: + button geometry, tooltip and click handler")
    check(all(joinArgs(list.x, list.y, list.width, list.height, list.itemheight, list.font) == "0,28,300,92,22,S",
        list.picker == p, list.drawBorder == true, list.initialised, list.instantiated,
        list.backgroundColor.a == 0.85, list.borderColor.r == 0.4),
        "faction picker: selected list geometry and styling")
    check(all(table.concat(combo.options, "|") == "Add known faction...|[Echoes] Command|[Bandits] Bandits One",
        combo.selected == 1, joinArgs(unpack(p.availableKeys)) == "echoes:[KS],bandits:b1"),
        "faction picker: dropdown lists unselected known factions after the placeholder")
    check(all(#list.items == 1, list.items[1].text == "[A-Life] Kettle", list.items[1].item.key == "alife:kettle"),
        "faction picker: setting text pre-selects factions with friendly labels")
    check(newPicker("").combo.tooltip == nil, "faction picker: no dropdown tooltip without a tooltip")
end

local function pickerWidth()
    local p = newPicker("")
    p:setWidth(400)
    check(p.width == 400 and p.combo.width == 370 and p.customBtn.x == 374 and p.selectedList.width == 400,
        "faction picker: setWidth resizes dropdown, moves + button and widens list")
    p:setWidth(100)
    check(p.combo.width == 120 and p.customBtn.x == 124, "faction picker: dropdown keeps a 120 minimum width")
    local bare = SF_SandboxFactionPicker:new(0, 0, 300)
    bare:setWidth(350)
    check(bare.width == 350, "faction picker: setWidth before createChildren only sets the width")
end

local function pickerAddRemove()
    local p = newPicker("")
    check(pack(p:addFaction("  bandits:b1 ")).n == 1 and p:getText() == "bandits:b1",
        "faction picker: addFaction trims and returns true")
    check(p:addFaction("BANDITS:B1") == false and p:addFaction("  ") == false and p:addFaction(nil) == false,
        "faction picker: addFaction rejects duplicates (any case) and blanks")
    p:addFaction("x:custom")
    check(p:getText() == "bandits:b1, x:custom" and p.selectedList.items[2].text == "[x] custom",
        "faction picker: selection order is kept; unknown keys are labelled kind + id")
    check(p:hasFaction("X:CUSTOM") and not p:hasFaction("") and not p:hasFaction(nil),
        "faction picker: hasFaction is case-insensitive and false for blanks")
    check(p:removeFaction("nope") == false and p:removeFaction("") == false,
        "faction picker: removeFaction returns false for unknown/blank keys")
    check(p:removeFaction("Bandits:B1") == true and p:getText() == "x:custom"
        and table.concat(p.combo.options, "|") == "Add known faction...|[Echoes] Command|[A-Life] Kettle|"
        .. "[Bandits] Bandits One", "faction picker: removeFaction restores the faction to the dropdown")
    p:setText("echoes:[KS]; alife:kettle, bandits:b1")
    check(p.combo.options[1] == "All known factions selected" and #p.combo.options == 1
        and #p.selectedList.items == 3, "faction picker: setText replaces the selection; all-selected placeholder")
end

local function pickerCombo(c)
    local p = newPicker("")
    p.combo.selected = 1
    p:onComboSelect(p.combo)
    check(p:getText() == "", "faction picker: placeholder pick adds nothing")
    p.combo.selected = 3
    p:onComboSelect(p.combo)
    check(p:getText() == "alife:kettle" and p.combo.selected == 1,
        "faction picker: dropdown pick adds that faction and resets to the placeholder")
    p:onComboSelect(nil)
    check(p:getText() == "alife:kettle", "faction picker: onComboSelect(nil) adds nothing")
    c.discovered = {}
    local empty = newPicker("")
    check(table.concat(empty.combo.options, "|") == "No known NPC factions loaded",
        "faction picker: placeholder when no NPC factions are known")
    c.discovered = DISCOVERED
end

local function pickerCustom(c)
    local p = newPicker("")
    p:onAddCustomClick()
    local m = c.modals[#c.modals]
    check(m.args.n == 9 and joinArgs(m.args[1], m.args[2], m.args[3], m.args[4]) == "310,227,380,145"
        and m.args[5] == "Enter kind:factionId (e.g. echoes:[KS] or alife:alife_kettle):" and m.args[6] == ""
        and m.args[7] == p and m.args[8] == SF_SandboxFactionPicker.onAddCustomConfirm and m.initialised
        and m.added, "faction picker: + opens a centered custom faction text box")
    p:onAddCustomConfirm({ internal = "CANCEL" })
    p:onAddCustomConfirm(nil)
    check(p:getText() == "", "faction picker: cancelled custom prompt adds nothing")
    local entry = { getText = function() return "x:one; bandits:b1, x:ONE" end }
    p:onAddCustomConfirm({ internal = "OK", parent = { entry = entry } })
    check(p:getText() == "x:one, bandits:b1", "faction picker: OK adds every parsed custom faction")
end

local function newScreen(c)
    c.origCalls = {}
    return {
        createControlForSetting = function(self, setting, tooltip)
            c.origCalls[#c.origCalls + 1] = { self = self, setting = setting, tooltip = tooltip }
            return "orig", tooltip
        end,
        onPanelChange = function(self) c.origCalls[#c.origCalls + 1] = { panelChange = self } end,
    }
end

local function installScreen(c)
    check(pack(c.Picker.install()).n == 1 and c.Picker.install() == false,
        "faction picker install: returns false when no sandbox screens exist")
    SandboxOptionsScreen = newScreen(c)
    local s = SandboxOptionsScreen
    check(c.Picker.install() == true and s.sfFactionPickerHooked == true, "faction picker install: hooks the screen")
    local create = s.createControlForSetting
    check(c.Picker.install() == false and s.createControlForSetting == create,
        "faction picker install: second install neither reports nor re-wraps")
    local ctrl = s:createControlForSetting({ name = OPTION, text = "bandits:b1" }, "tip")
    check(all(ctrl.sfFactionPicker, ctrl.width == 280, ctrl.height == 120, ctrl.tooltip == "tip",
        ctrl.initialised, ctrl.instantiated, ctrl.setting.text == "bandits:b1", #c.origCalls == 0),
        "faction picker install: registered option gets an initialised picker, original not called")
    local setting = { name = "TestFP.Other" }
    local r = pack(s:createControlForSetting(setting, "tt"))
    check(all(r.n == 2, r[1] == "orig", r[2] == "tt", c.origCalls[1].self == s,
        c.origCalls[1].setting == setting, c.origCalls[1].tooltip == "tt"),
        "faction picker install: other options call the original with the same args and returns")
    check(s:createControlForSetting("plain") == "orig", "faction picker install: non-table setting -> original")
end

local function layoutPanel(width, labelX, ctrlX)
    local label = ISPanel:new(labelX, 0, 100, 20)
    local ctrl = newPicker("", 280)
    ctrl.x = ctrlX
    local other = ISPanel:new(300, 30, 200, 20)
    return { width = width, settingNames = { OPTION, "B" }, controls = { [OPTION] = ctrl, B = other },
        labels = { [OPTION] = label, B = ISPanel:new(0, 30, 100, 20) } }
end

local function installPanelChange(c)
    local s = SandboxOptionsScreen
    c.origCalls = {}
    s.currentPanel = layoutPanel(600, 10, 300)
    check(pack(s:onPanelChange()).n == 0 and c.origCalls[1].panelChange == s,
        "faction picker install: onPanelChange calls the original first with the screen")
    local ctrl, other = s.currentPanel.controls[OPTION], s.currentPanel.controls.B
    check(ctrl.x == 240 and ctrl.width == 340 and other.x == 300 and other.width == 200,
        "faction picker install: onPanelChange right-aligns pickers at up to 340 wide; others untouched")
    s.currentPanel = layoutPanel(280, -50, 10)
    s:onPanelChange()
    ctrl = s.currentPanel.controls[OPTION]
    check(ctrl.x == 62 and ctrl.width == 202, "faction picker install: onPanelChange shrinks pickers on narrow panels")
    s.currentPanel = nil
    check(pack(s:onPanelChange()).n == 0, "faction picker install: onPanelChange without a panel is a no-op")
    SandboxOptionsScreen = { createControlForSetting = function() return "o" end }
    check(c.Picker.install() == true and SandboxOptionsScreen.onPanelChange == nil,
        "faction picker install: screen without onPanelChange is still hooked")
    SandboxOptionsScreen = nil
end

local function adminPanel()
    local host = ISPanel:new(0, 0, 500, 300)
    local panel = { settingNames = { "A", OPTION, "B", "C" }, controls = {}, labels = {}, contents = {
        scrollH = 100, getScrollHeight = function(self) return self.scrollH end,
        setScrollHeight = function(self, v) self.scrollH = v end } }
    for i, name in ipairs(panel.settingNames) do
        local ctl = ISPanel:new(150, i * 30, 200, 20)
        host:addChild(ctl)
        panel.controls[name], panel.labels[name] = ctl, ISPanel:new(10, i * 30, 100, 20)
    end
    panel.controls[OPTION].tooltip = "tt"
    panel.controls[OPTION].getText = function() return "echoes:[KS]" end
    panel.controls.C.sfFactionPicker = true
    panel.labels.C = nil
    return panel, host
end

local function installAdmin(c)
    local panel, host = adminPanel()
    local seen = {}
    ISServerSandboxOptionsUI = { controls = {}, createPanel = function(self, page)
        seen[#seen + 1] = { self = self, page = page }
        return c.adminReturn
    end }
    local ui = ISServerSandboxOptionsUI
    c.adminReturn = panel
    check(all(c.Picker.install() == true, ui.sfFactionPickerHooked == true, c.Picker.install() == false),
        "faction picker install: hooks ISServerSandboxOptionsUI.createPanel once")
    local page = { groupBox = true }
    local r = pack(ui:createPanel(page))
    local picker = panel.controls[OPTION]
    check(all(r.n == 1, r[1] == panel, seen[1].self == ui, seen[1].page == page),
        "faction picker install: admin createPanel calls the original and returns its panel")
    check(all(picker.sfFactionPicker, ui.controls[OPTION] == picker, picker.x == 150, picker.y == 60,
        picker.width == 280, picker.tooltip == "tt", picker:getText() == "echoes:[KS]",
        picker.setting.name == OPTION, host.children[4] == picker, #host.children == 4),
        "faction picker install: admin text box is replaced in place by an initialised picker")
    check(all(panel.controls.A.y == 30, panel.controls.B.y == 190, panel.labels.B.y == 190,
        panel.controls.C.y == 220, panel.MAX_WIDTH == 440, panel.contents.scrollH == 200),
        "faction picker install: later rows shift by the extra height; MAX_WIDTH and scroll height grow")
    c.adminReturn = nil
    check(pack(ui:createPanel(page)).n == 1 and ui:createPanel(page) == nil,
        "faction picker install: admin createPanel passes a nil panel through")
    c.adminReturn = { controls = {} }
    check(ui:createPanel(page) == c.adminReturn, "faction picker install: panel without settingNames is untouched")
    ISServerSandboxOptionsUI = nil
end

local function body(c)
    installStubs(c)
    load(c)
    listRect(c)
    listDraw()
    listMouse()
    listWheelRender()
    pickerNew()
    pickerChildren()
    pickerWidth()
    pickerAddRemove()
    pickerCombo(c)
    pickerCustom(c)
    installScreen(c)
    installPanelChange(c)
    installAdmin(c)
end

return function(T)
    assert(type(T) == "table" and type(T.check) == "function", "test_faction_picker: T.check is required")
    check = T.check
    local c = { SF = require "StyleFramework/SF_NpcFactions", events = {}, modals = {}, discovered = DISCOVERED }
    save(c)
    local ok, err = pcall(body, c)
    restore(c)
    if not ok then error(err, 0) end
end
