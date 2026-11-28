-- Adds the Styles page (SF_StylePage.lua) as a tab of each local player's character info window, after its own
-- tabs, and opens it with the Open Styles key (SF_Options.lua; K by default). The abilities live in the Styles
-- page's own picker (the old Abilities tab and window are gone); SF.toggleAbilities / SF.openAbilitiesTab and the
-- right-click "Abilities" entry open that picker, so mods that called them keep working.
local SFStylePage = require "StyleFramework/SF_StylePage"
local SF = require "StyleFramework/SF_Abilities"
local SFO = require "StyleFramework/SF_Options"
require "StyleFramework/SF_AbilityInput"
require "StyleFramework/SF_DodgeInput"

local function tabName()
    return getText("UI_SF_Tab")
end

-- Adds the tab to one info window, once.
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
end

-- Shows the Styles tab and returns its page, or nil.
local function stylePage(character)
    local num = character and character:getPlayerNum() or 0
    local window = getPlayerInfoPanel(num)
    if not window then
        return nil
    end
    attach(window)
    if not window.sfStylePage then
        return nil
    end
    if not window:getIsVisible() then
        window:toggleView(tabName())
    elseif window.panel and window.panel.activateView then
        window.panel:activateView(tabName())
    end
    return window.sfStylePage
end

-- openAbilitiesTab(character): shows the Styles tab's ability picker (kept for mods that opened the old tab).
function SF.openAbilitiesTab(character)
    local page = stylePage(character)
    if not page then
        return false
    end
    page:openAbilities(nil, nil)
    return true
end

-- toggleAbilities(character, group): opens the Styles tab's ability picker (on group only, if given); pressing the
-- key again while it's open goes back to the sections. Replaces the old Abilities window.
function SF.toggleAbilities(character, group)
    local page = stylePage(character)
    if not page then
        return false
    end
    if page.view == "abilities" then
        page:setView("main")
    else
        page:openAbilities(nil, group)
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

-- "Abilities" on the right-click menu once one is known: opens the Styles tab's picker.
Events.OnFillWorldObjectContextMenu.Add(function(playerNum, context, _, test)
    if test then
        return
    end
    local character = getSpecificPlayer(playerNum)
    if character and #SF.knownAbilities(character) > 0 then
        context:addOption(getText("UI_SF_Abilities_Title"), character, SF.toggleAbilities)
    end
end)

Events.OnGameStart.Add(install)
Events.OnCreatePlayer.Add(onCreatePlayer)
Events.OnKeyPressed.Add(onKeyPressed)
