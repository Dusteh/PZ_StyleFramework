-- The ritual window (SF_Rituals.lua): opened from a ritual site by right-click ("Perform a ritual at...") or the
-- Interact key (E), and from a shrine's own window (its Rare rites) for the rituals at a shrine. Left, the rituals
-- the site takes that the player knows; right, the one picked: what it does, its offerings (have / need), its
-- cooldown and whether the site is used up; below, the player's boons. Perform walks to the site (into its middle,
-- for a circle) and runs the ritual's timed action, which asks the world to perform it once done.
require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISTimedActionQueue"
require "TimedActions/WalkToTimedAction"
local SF = require "StyleFramework/SF_Rituals"

local UI = {}
SF._RitualUI = UI
local R = SF._Rituals

local FONT_SMALL = UIFont.Small
local FONT_MED = UIFont.Medium
UI.WIDTH, UI.HEIGHT = 620, 420
UI.WRAP = 58

local function tr(key, fallback, ...)
    local t = getTextOrNull and getTextOrNull(key) or fallback or key
    local args = { ... }
    return (t:gsub("%%(%d)", function(n)
        local v = args[tonumber(n)]
        return v ~= nil and tostring(v) or ("%" .. n)
    end))
end
UI.tr = tr

-- Up to max lines of at most width characters, broken at spaces.
function UI.wrap(s, width, max)
    local lines, line = {}, ""
    for word in tostring(s or ""):gmatch("%S+") do
        if line ~= "" and #line + 1 + #word > width then
            lines[#lines + 1] = line
            line = word
        else
            line = line == "" and word or (line .. " " .. word)
        end
    end
    if line ~= "" then
        lines[#lines + 1] = line
    end
    while #lines > max do
        lines[#lines] = nil
    end
    return lines
end

local function hoursText(h)
    if h >= 1 then
        return tr("UI_SF_Ritual_Hours", "%1 h", string.format("%.1f", h))
    end
    return tr("UI_SF_Ritual_Minutes", "%1 min", math.max(1, math.floor(h * 60 + 0.5)))
end
UI.hoursText = hoursText

-- Timed action --------------------------------------------------------------------------------------------------

SFRitualTimedAction = ISBaseTimedAction:derive("SFRitualTimedAction")

function SFRitualTimedAction:isValid()
    return self.character ~= nil and not self.character:isDead() and self.object ~= nil
        and self.object:getSquare() ~= nil
end

function SFRitualTimedAction:update()
    if self.faceX then
        self.character:faceLocation(self.faceX, self.faceY)
    end
end

function SFRitualTimedAction:start()
    self:setActionAnim(self.anim or "Craft")
end

function SFRitualTimedAction:stop()
    ISBaseTimedAction.stop(self)
end

function SFRitualTimedAction:perform()
    SF.performRitual(self.character, self.ritualId, self.object)
    ISBaseTimedAction.perform(self)
end

function SFRitualTimedAction:new(character, ritualId, object)
    local o = ISBaseTimedAction.new(self, character)
    local ritual = SF.getRitual(ritualId)
    o.ritualId = ritualId
    o.object = object
    local site = SF.getRitualSiteForObject(object)
    if not (site and site.standInside) then -- standing in a circle, the player faces their own way
        o.faceX, o.faceY = SF.ritualSiteMiddle(object)
    end
    o.stopOnWalk = true
    o.stopOnRun = true
    o.maxTime = math.max(1, math.floor((ritual and ritual.castSeconds or 0) * 30)) -- ~30 units a second
    return o
end

-- Queues the walk to the site (into its middle, for a site stood in) and the ritual.
function UI.begin(character, ritualId, object)
    local square = object and object:getSquare()
    if not square then
        return false
    end
    local site = SF.getRitualSiteForObject(object)
    local mx, my, mz = SF.ritualSiteMiddle(object)
    local middle = mx and getCell():getGridSquare(math.floor(mx), math.floor(my), mz)
    if site and site.standInside and middle and ISWalkToTimedAction then
        ISTimedActionQueue.add(ISWalkToTimedAction:new(character, middle))
    elseif luautils and luautils.walkAdj then
        luautils.walkAdj(character, middle or square, true)
    end
    ISTimedActionQueue.add(SFRitualTimedAction:new(character, ritualId, object))
    return true
end

-- Window --------------------------------------------------------------------------------------------------------

SFRitualWindow = ISCollapsableWindow:derive("SFRitualWindow")
SFRitualWindow.instance = nil

function SFRitualWindow:createChildren()
    ISCollapsableWindow.createChildren(self)
    local pad, top = 12, self:titleBarHeight() + 8
    self.list = ISScrollingListBox:new(pad, top, 210, self.height - top - 120)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = 26
    self.list.font = FONT_SMALL
    self.list.backgroundColor = { r = 0.08, g = 0.07, b = 0.1, a = 0.9 }
    self.list.borderColor = { r = 0.4, g = 0.35, b = 0.5, a = 1 }
    self.list.doDrawItem = SFRitualWindow.drawListItem
    self.list.onmousedown = function(_, ritual)
        self.current = ritual
        self.status = nil
    end
    self:addChild(self.list)
    self.performBtn = ISButton:new(pad + 222, self.height - 36, 170, 26, tr("UI_SF_Ritual_Perform", "Perform"),
        self, SFRitualWindow.onPerform)
    self.performBtn:initialise()
    self.performBtn:instantiate()
    self.performBtn.backgroundColor = { r = 0.35, g = 0.22, b = 0.5, a = 0.95 }
    self:addChild(self.performBtn)
    self:populate()
end

function SFRitualWindow:populate()
    self.list:clear()
    for _, ritual in ipairs(SF.ritualsForSite(self.site.id, self.player)) do
        self.list:addItem(R.text(ritual.name), ritual)
    end
    if #self.list.items > 0 then
        self.list.selected = 1
        self.current = self.list.items[1].item
    end
end

-- What the window shows of each ritual, looked up again every REFRESH_MS rather than each frame (it walks the
-- inventory): ready, reason, offerings status.
UI.REFRESH_MS = 500
function SFRitualWindow:facts(ritual)
    local now = getTimestampMs()
    if not self.factsAt or now - self.factsAt > UI.REFRESH_MS then
        self.factsAt, self.factCache = now, {}
    end
    local f = self.factCache[ritual.id]
    if not f then
        local ok, reason = SF.canPerformRitual(self.player, ritual.id, self.object)
        f = { ready = ok == true, reason = reason, offerings = SF.ritualOfferingsStatus(self.player, ritual.id),
            cooldown = SF.ritualCooldownLeft(self.player, ritual.id), boons = SF.getActiveBoons(self.player) }
        self.factCache[ritual.id] = f
    end
    return f
end

-- A list row: the ritual's name, dimmed when it can't be performed now.
function SFRitualWindow.drawListItem(list, y, row)
    local win = list.parent
    local ready = win:facts(row.item).ready
    if list.selected == row.index then
        list:drawRect(0, y, list:getWidth(), list.itemheight, 0.3, 0.5, 0.35, 0.7)
    end
    local a = ready and 1 or 0.45
    list:drawText(row.text, 8, y + 5, a, a, a, 1, list.font)
    return y + list.itemheight
end

local function line(win, s, x, y, r, g, b, font)
    win:drawText(s, x, y, r, g, b, 1, font or FONT_SMALL)
    return y + (font == FONT_MED and 22 or 16)
end

function SFRitualWindow:drawRitual(ritual, x, y)
    local c = ritual.colour or self.site.colour
    y = line(self, R.text(ritual.name), x, y, c[1], c[2], c[3], FONT_MED)
    for _, l in ipairs(UI.wrap(R.text(ritual.description), UI.WRAP, 4)) do
        y = line(self, l, x, y, 0.85, 0.85, 0.88)
    end
    y = y + 6
    local grant = ritual.boons[1]
    if grant then
        local boon = SF.getBoon(grant.id)
        y = line(self, tr("UI_SF_Ritual_Grants", "Grants %1 for %2", R.text(boon and boon.name or grant.id),
            hoursText(grant.hours * SF.ritualBoonScale())), x, y, 0.75, 0.9, 1)
    elseif ritual.kind == "world" then
        y = line(self, tr("UI_SF_Ritual_World", "Works on the world around the site"), x, y, 0.75, 0.9, 1)
    end
    local consume = ritual.consumeSite
    if consume == nil then
        consume = self.site.consumed
    end
    if consume and SF.ritualsConsumeSites() then
        y = line(self, tr("UI_SF_Ritual_Consumes", "The %1 is used up", UI.siteName(self.site)), x, y, 0.9, 0.75,
            0.55)
    end
    local facts = self:facts(ritual)
    local left = facts.cooldown
    if left > 0 then
        y = line(self, tr("UI_SF_Ritual_CooldownLeft", "Ready again in %1", hoursText(left)), x, y, 1, 0.5, 0.45)
    elseif ritual.cooldownHours > 0 and SF.ritualCooldownScale() > 0 then
        y = line(self, tr("UI_SF_Ritual_CooldownIs", "Cooldown: %1",
            hoursText(ritual.cooldownHours * SF.ritualCooldownScale())), x, y, 0.7, 0.7, 0.75)
    end
    y = line(self, tr("UI_SF_Ritual_Offerings", "Offerings:"), x, y + 6, 0.95, 0.9, 0.65)
    local status = facts.offerings
    if #status == 0 then
        y = line(self, "  " .. tr("UI_SF_Ritual_NoOfferings", "none"), x, y, 0.7, 0.7, 0.75)
    end
    for _, s in ipairs(status) do
        local enough = s.have >= s.need
        local label = string.format("  %d/%d  %s", math.min(s.have, s.need), s.need, s.label)
        if s.keep then
            label = label .. " " .. tr("UI_SF_Ritual_Kept", "(kept)")
        end
        y = line(self, label, x, y, enough and 0.55 or 1, enough and 0.95 or 0.5, enough and 0.6 or 0.45)
    end
    return y
end

function SFRitualWindow:drawBoons(x, y, list)
    if #list == 0 then
        return
    end
    y = line(self, tr("UI_SF_Ritual_YourBoons", "Your boons:"), x, y, 0.75, 0.9, 1)
    for i, boon in ipairs(list) do
        if i > 4 then
            break
        end
        y = line(self, string.format("  %s  (%s)", R.text(boon.def and boon.def.name or boon.id),
            hoursText(boon.hoursLeft)), x, y, 0.8, 0.85, 0.9)
    end
end

function SFRitualWindow:prerender()
    ISCollapsableWindow.prerender(self)
    local pad, top = 12, self:titleBarHeight() + 8
    if self.current then
        self:drawRitual(self.current, pad + 222, top)
    elseif #self.list.items == 0 then
        line(self, tr("UI_SF_Ritual_NoneKnown", "You know no ritual for this place."), pad + 222, top, 0.9, 0.8,
            0.7)
    end
    local facts = self.current and self:facts(self.current)
    self:drawBoons(pad, self.height - 108, facts and facts.boons or SF.getActiveBoons(self.player))
    self.performBtn:setEnable(facts ~= nil and facts.ready)
    if self.status then
        line(self, self.status, pad, self.height - 28, self.statusOk and 0.5 or 1, self.statusOk and 0.95 or 0.45,
            self.statusOk and 0.6 or 0.45)
    end
end

function SFRitualWindow:onPerform()
    local ritual = self.current
    if not ritual then
        return
    end
    local ok, reason = SF.canPerformRitual(self.player, ritual.id, self.object)
    if not ok then
        self.status, self.statusOk = R.text(reason), false
        return
    end
    UI.begin(self.player, ritual.id, self.object)
    self:close()
end

function SFRitualWindow:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    if SFRitualWindow.instance == self then
        SFRitualWindow.instance = nil
    end
end

function SFRitualWindow:new(x, y, player, site, object)
    local o = ISCollapsableWindow.new(self, x, y, UI.WIDTH, UI.HEIGHT)
    o.player, o.site, o.object = player, site, object
    o.title = UI.siteName(site)
    o.resizable = false
    return o
end

-- A site's name for the window: its own, or its shrine's.
function UI.siteName(site)
    local shrine = site.shrine and SF.getShrine and SF.getShrine(site.shrine)
    if shrine and (site.name == site.id or site.name == nil) then
        return R.text(shrine.name)
    end
    return R.text(site.name)
end

function SF.openRitualUI(player, object, site)
    player = player or (getSpecificPlayer and getSpecificPlayer(0))
    site = site or SF.getRitualSiteForObject(object)
    if not player or not site then
        return nil
    end
    if SFRitualWindow.instance then
        SFRitualWindow.instance:close()
    end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local win = SFRitualWindow:new((sw - UI.WIDTH) / 2, (sh - UI.HEIGHT) / 2, player, site, object)
    win:initialise()
    win:addToUIManager()
    SFRitualWindow.instance = win
    return win
end

-- World: right-click and Interact ---------------------------------------------------------------------------------

function UI.onFillWorldObjectContextMenu(playerNum, context, worldobjects)
    local player = getSpecificPlayer(playerNum)
    if not player then
        return
    end
    for _, obj in ipairs(worldobjects or {}) do
        local site = SF.getRitualSiteForObject(obj)
        if site and not site.shrine then -- a shrine's rituals are in its own window
            context:addOption(tr("UI_SF_Ritual_Open", "Perform a ritual at the %1", R.text(site.name)), player,
                function(p) SF.openRitualUI(p, obj, site) end)
            return
        end
    end
end

-- E opens the nearest site's window, unless a shrine is nearer (the shrine window has E too).
function UI.onKeyPressed(key)
    if key ~= getCore():getKey("Interact") or SFRitualWindow.instance then
        return
    end
    local player = getSpecificPlayer(0)
    if not player or player:isDead() then
        return
    end
    local obj, site, d = SF.findNearbyRitualSite(player)
    if not obj then
        return
    end
    local shrine = SF.findNearbyShrine and SF.findNearbyShrine(player, 2.2)
    if shrine then
        local square = shrine:getSquare()
        local sd = square and math.sqrt((square:getX() + 0.5 - player:getX()) ^ 2
            + (square:getY() + 0.5 - player:getY()) ^ 2)
        if sd and sd < d then
            return
        end
    end
    SF.openRitualUI(player, obj, site)
end

SF.onRitualResult(function(_, data)
    local win = SFRitualWindow.instance
    if win then
        win.factsAt = nil
        if not data.ok then
            win.status, win.statusOk = R.text(data.reason or "UI_SF_Ritual_NotNow"), false
        end
    end
end)

Events.OnFillWorldObjectContextMenu.Add(UI.onFillWorldObjectContextMenu)
Events.OnKeyPressed.Add(UI.onKeyPressed)

return SF
