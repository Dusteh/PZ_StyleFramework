-- Adds the Styles page (SF_StylePage.lua) as a tab of each local player's character info window, after its own
-- tabs, and opens it with the Open Styles key (SF_Options.lua; unbound by default).
local SFStylePage = require "StyleFramework/SF_StylePage"
local SFO = require "StyleFramework/SF_Options"

local function tabName()
    return getText("UI_SF_Tab")
end

-- Adds the tab to one info window, once.
local function attach(window)
    if not window or window.sfStylePage or not window.panel then
        return
    end
    local page = SFStylePage:new(0, 8, window.playerNum or 0)
    page:initialise()
    window.panel:addView(tabName(), page)
    window.sfStylePage = page
end

local function attachAll()
    for num = 0, getNumActivePlayers() - 1 do
        local player = getSpecificPlayer(num)
        if player then
            attach(getPlayerInfoPanel(num))
        end
    end
end

local installed = false
local function install()
    if installed then
        return
    end
    installed = true
    if not (ISCharacterInfoWindow and ISCharacterInfoWindow.createChildren) then
        print("[StyleFramework] ISCharacterInfoWindow.createChildren not found; Styles tab not added")
        return
    end
    -- The window is rebuilt now and then (a resolution change, a new character), so its createChildren gets the tab
    -- each time. The original runs first and its errors propagate; only our own part is guarded, so a fault here
    -- can't take the character window with it.
    local createChildren = ISCharacterInfoWindow.createChildren
    function ISCharacterInfoWindow:createChildren(...)
        local result = createChildren(self, ...)
        local ok, problem = pcall(attach, self)
        if not ok then
            print("[StyleFramework] adding the Styles tab failed: " .. tostring(problem))
        end
        return result
    end
    -- Windows built before we patched get the tab now.
    attachAll()
end

local function onCreatePlayer()
    install()
    attachAll()
end

local function onKeyPressed(key)
    if key == Keyboard.KEY_NONE or key ~= SFO.openKey:getValue() then
        return
    end
    local player = getSpecificPlayer(0)
    if not player or player:isDead() then
        return
    end
    local window = getPlayerInfoPanel(0)
    if window then
        attach(window)
        window:toggleView(tabName())
    end
end

Events.OnGameStart.Add(install)
Events.OnCreatePlayer.Add(onCreatePlayer)
Events.OnKeyPressed.Add(onKeyPressed)
