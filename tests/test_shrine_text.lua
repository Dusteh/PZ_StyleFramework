-- The shrine window's player-facing text (SF_ShrineUI.lua) comes from Translate/EN/UI.json: every UI_SF_Shrine_*
-- key it uses is there, the helper fills %1 and falls back to English, and no English literal is left in the file.
-- Loaded by tests/offline.lua, which passes a shared table of helpers (check, SF, here, ...).

local BASE = "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/"

local function read(path)
    local f = assert(io.open(path, "r"))
    local text = f:read("*a")
    f:close()
    return text
end

return function(T)
    local check = T.check
    local source = read(T.here .. BASE .. "client/StyleFramework/SF_ShrineUI.lua")
    local json = read(T.here .. BASE .. "shared/Translate/EN/UI.json")
    local used, missing = 0, {}
    for key in source:gmatch('tr%("(UI_SF_Shrine_[%w_]+)"') do
        used = used + 1
        if not json:find('"' .. key .. '"%s*:') then missing[#missing + 1] = key end
    end
    check(used >= 15, "shrine text: the window's text goes through tr() (" .. used .. " uses)")
    check(#missing == 0, "shrine text: every key is in Translate/EN/UI.json: " .. table.concat(missing, ", "))
    local literals = {}
    for _, phrase in ipairs({ '"Perform"', '"Refresh"', '"Item: "', '"Select survivor to summon:"', '"Use "',
        'is summoning you to a shrine', '"Selected: "', '"Channeling (' }) do
        local at = source:find(phrase, 1, true)
        local line = at and source:sub(source:sub(1, at):match(".*\n()") or 1, at) or ""
        if at and not line:find("tr%(") then literals[#literals + 1] = phrase end
    end
    check(#literals == 0, "shrine text: no hard-coded English left: " .. table.concat(literals, " "))

    local saved = { getTextOrNull = getTextOrNull, getText = getText, SFShrineWindow = SFShrineWindow,
        SFShrineTimedAction = SFShrineTimedAction, ui = T.SF._ShrineUI, open = T.SF.openShrineUI }
    local ok, err = pcall(function()
        getTextOrNull = function(key) if key == "UI_SF_Shrine_Use" then return "Benutze %1" end end
        local UI = T.SF._ShrineUI
        if not (UI and UI.tr) then
            local function Base()
                local b = {}
                function b:derive() local c = setmetatable({}, { __index = b }) c.__index = c return c end
                return b
            end
            ISBaseTimedAction, ISCollapsableWindow, UIFont = ISBaseTimedAction or Base(),
                ISCollapsableWindow or Base(), UIFont or {}
            for _, name in ipairs({ "ISUI/ISCollapsableWindow", "ISUI/ISButton", "ISUI/ISScrollingListBox",
                "TimedActions/ISBaseTimedAction" }) do
                package.loaded[name] = package.loaded[name] or true
            end
            dofile(T.here .. BASE .. "client/StyleFramework/SF_ShrineUI.lua")
            UI = T.SF._ShrineUI
        end
        check(UI.tr("UI_SF_Shrine_Use", "Use %1", "Altar") == "Benutze Altar",
            "shrine text: a translation fills %1")
        check(UI.tr("UI_SF_Shrine_Item", "Item: %1", "Ruby") == "Item: Ruby",
            "shrine text: a missing key falls back to the English text")
        check(UI.tr("UI_SF_Shrine_Channel", "Channel (%1s)", 10) == "Channel (10s)",
            "shrine text: numbers are filled in")
    end)
    getTextOrNull, getText = saved.getTextOrNull, saved.getText
    SFShrineWindow, SFShrineTimedAction = saved.SFShrineWindow, saved.SFShrineTimedAction
    T.SF._ShrineUI, T.SF.openShrineUI = saved.ui, saved.open
    check(ok, "shrine text: runs without error: " .. tostring(err))
end
