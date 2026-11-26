-- Adds the Styles page (SF_StylePage.lua) as a tab of each local player's character info window, after its own
-- tabs, and opens it with the Open Styles key (SF_Options.lua; unbound by default). Once any mod registers an
-- ability (SF_Abilities.lua), an Abilities tab (SF_AbilityPage.lua) follows it.
local SFStylePage = require "StyleFramework/SF_StylePage"
local SFAbilityPage = require "StyleFramework/SF_AbilityPage"
local SF = require "StyleFramework/SF_Abilities"
local SFO = require "StyleFramework/SF_Options"

local function tabName()
    return getText("UI_SF_Tab")
end

-- Adds the tabs to one info window, once each.
local function attach(window)
    if not window or not window.panel then
        return
    end
    if not window.sfStylePage then
        local page = SFStylePage:new(0, 8, window.playerNum or 0)
        page:initialise()
        window.panel:addView(tabName(), page)
        window.sfStylePage = page
    end
    if not window.sfAbilityPage and #SF.getAbilities() > 0 then
        local page = SFAbilityPage:new(0, 8, window.playerNum or 0)
        page:initialise()
        window.panel:addView(getText("UI_SF_Abilities_Title"), page)
        window.sfAbilityPage = page
    end
end

-- openAbilitiesTab(character): shows the Abilities tab of the player's character window.
function SF.openAbilitiesTab(character)
    local num = character and character:getPlayerNum() or 0
    local window = getPlayerInfoPanel(num)
    if not window then
        return false
    end
    attach(window)
    if not window.sfAbilityPage then
        return false
    end
    if not window:getIsVisible() then
        window:toggleView(getText("UI_SF_Abilities_Title"))
    elseif window.panel and window.panel.activateView then
        window.panel:activateView(getText("UI_SF_Abilities_Title"))
    end
    return true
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
