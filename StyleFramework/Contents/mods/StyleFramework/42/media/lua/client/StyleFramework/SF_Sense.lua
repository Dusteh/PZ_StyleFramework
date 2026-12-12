-- Sense: a local player sees every zombie and NPC near them outlined, through walls, for a while (Awakened's Sense,
-- Photon Sword's Sense). Only that player's view changes: it's the game's own outline, per player.
--
--   SF.sense(viewer, radius, ms, colour)   colour { r, g, b }; returns how many it outlined
--   SF.sensed(viewer)                      how many are outlined for the viewer now
local SF = require "StyleFramework/SF_Powers"

local Sense = {}
SF._Sense = Sense
Sense.REFRESH_MS = 250 -- re-applies outlines so the engine's aim/hover pass never clears them early

local views = {} -- viewer -> { untilMs, radius, colour, outlined = { [c] = true }, nextMs }
local viewCount = 0

local function outline(viewer, c, colour, on)
    local num = viewer:getPlayerNum()
    if on then
        if c.setOutlineHlBlink then
            pcall(c.setOutlineHlBlink, c, num, false)
            pcall(c.setOutlineHlBlink, c, false)
        end
        c:setOutlineHighlightCol(num, colour[1], colour[2], colour[3], 1)
        -- Always call setOutlineHighlight(num, true): in PZ B42, IsoMovingObject.renderlast() clears
        -- isOutlineHighlight every render frame unless stamped for the current frame's UI render/update time.
        c:setOutlineHighlight(num, true)
    else
        c:setOutlineHighlight(num, false)
    end
end

local function keepSolid()
    if viewCount == 0 then return end
    for viewer, view in pairs(views) do
        if viewer and not viewer:isDead() then
            for c in pairs(view.outlined) do
                if c and (not c.isDead or not c:isDead()) then
                    pcall(outline, viewer, c, view.colour, true)
                end
            end
        end
    end
end

local function refresh(viewer, view)
    local list = SF.charactersInArea(viewer:getX(), viewer:getY(), viewer:getZ(), view.radius,
        { except = viewer, players = false, sight = false })
    local seen = {}
    for _, c in ipairs(list) do
        seen[c] = true
        if not view.outlined[c] then
            view.outlined[c] = true
            view.count = view.count + 1
        end
        pcall(outline, viewer, c, view.colour, true)
    end
    for c in pairs(view.outlined) do
        if not seen[c] then
            view.outlined[c] = nil
            view.count = math.max(0, view.count - 1)
            pcall(outline, viewer, c, view.colour, false)
        end
    end
end

function SF.sense(viewer, radius, ms, colour)
    if not (viewer and viewer.isLocalPlayer and viewer:isLocalPlayer()) then return 0 end
    local view = views[viewer]
    if not view then
        view = { outlined = {}, count = 0 }
        views[viewer] = view
        viewCount = viewCount + 1
    end
    view.untilMs = getTimestampMs() + ms
    view.radius, view.colour = radius, colour or { 1, 1, 1 }
    view.nextMs = getTimestampMs() + Sense.REFRESH_MS
    refresh(viewer, view)
    if SF.trace then
        print("[StyleFramework] sensed count=" .. view.count .. " radius=" .. radius)
    end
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
    if views[viewer] then
        views[viewer] = nil
        viewCount = math.max(0, viewCount - 1)
    end
end

Events.OnTick.Add(function()
    if viewCount == 0 then return end
    local now = getTimestampMs()
    for viewer, view in pairs(views) do
        if now >= view.untilMs or viewer:isDead() then
            finish(viewer, view)
        elseif now >= view.nextMs then
            view.nextMs = now + Sense.REFRESH_MS
            refresh(viewer, view)
        else
            for c in pairs(view.outlined) do
                if c and (not c.isDead or not c:isDead()) then
                    pcall(outline, viewer, c, view.colour, true)
                end
            end
        end
    end
end)

-- Re-stamp outlines every render frame so IsoMovingObject.renderlast() never clears them between ticks (zero flicker).
if Events.OnPreUIDraw then
    Events.OnPreUIDraw.Add(keepSolid)
end

return SF
