-- Sense: a local player sees every zombie and NPC near them outlined, through walls, for a while (Awakened's Sense,
-- Photon Sword's Sense). Only that player's view changes: it's the game's own outline, per player.
--
--   SF.sense(viewer, radius, ms, colour)   colour { r, g, b }; returns how many it outlined
--   SF.sensed(viewer)                      how many are outlined for the viewer now
local SF = require "StyleFramework/SF_Powers"

local Sense = {}
SF._Sense = Sense
Sense.REFRESH_MS = 500 -- newcomers within the radius are outlined as they come

local views = {} -- viewer -> { untilMs, radius, colour, outlined = { [c] = true }, nextMs }

local function outline(viewer, c, colour, on)
    local num = viewer:getPlayerNum()
    if on then
        c:setOutlineHighlightCol(num, colour[1], colour[2], colour[3], 1)
    end
    c:setOutlineHighlight(num, on)
end

local function refresh(viewer, view)
    local list = SF.charactersInArea(viewer:getX(), viewer:getY(), viewer:getZ(), view.radius,
        { except = viewer, players = false, sight = false })
    for _, c in ipairs(list) do
        if not view.outlined[c] then
            view.outlined[c] = true
            view.count = view.count + 1
            pcall(outline, viewer, c, view.colour, true)
        end
    end
end

function SF.sense(viewer, radius, ms, colour)
    if not (viewer and viewer.isLocalPlayer and viewer:isLocalPlayer()) then return 0 end
    local view = views[viewer]
    if not view then
        view = { outlined = {}, count = 0 }
        views[viewer] = view
    end
    view.untilMs = getTimestampMs() + ms
    view.radius, view.colour = radius, colour or { 1, 1, 1 }
    view.nextMs = getTimestampMs() + Sense.REFRESH_MS
    refresh(viewer, view)
    print("[StyleFramework] sensed count=" .. view.count .. " radius=" .. radius)
    return view.count
end

function SF.sensed(viewer)
    local view = views[viewer]
    return view and view.count or 0
end

local function finish(viewer, view)
    for c in pairs(view.outlined) do
        pcall(outline, viewer, c, view.colour, false)
    end
    views[viewer] = nil
end

Events.OnTick.Add(function()
    local now = getTimestampMs()
    for viewer, view in pairs(views) do
        if now >= view.untilMs or viewer:isDead() then
            finish(viewer, view)
        elseif now >= view.nextMs then
            view.nextMs = now + Sense.REFRESH_MS
            refresh(viewer, view)
        end
    end
end)

return SF
