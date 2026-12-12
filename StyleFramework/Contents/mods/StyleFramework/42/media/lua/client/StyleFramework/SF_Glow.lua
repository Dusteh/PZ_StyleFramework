-- Glowing lines, rings and lightning drawn over the world, for mods' effects. Call them from OnPreUIDraw (after the
-- world, before the UI), inside SF.glow, which adds them to what's under them as light:
--
--   SF.glow(function()
--       local at = SF.glowPoint(x, y, z)                    -- a world point's place on screen, and the axes there
--       SF.glowLine(x1, y1, x2, y2, width, colour, alpha)   -- screen pixels
--       SF.glowRing(at, radius, { ... })                    -- round that point, lying on the floor or tipped
--       SF.glowBolt(path, { ... })                          -- a path from SF.boltPath
--   end)
--
-- glowRing's options: height (floors up), colour, alpha, width (pixels at zoom 1), tip (radians off the floor) and
-- towards (which way it tips), comets (bright heads running round it, 0 for an even ring), turn (where they are,
-- radians), body (true: its far side is hidden where the person standing at the point is), parts.
-- boltPath(from, to, { jag, forks }): a jagged path between two world points { x, y, z }, as lightning runs. Keep
-- one path for each bolt and fade it: a new path every few frames flickers (SF_Flash.lua).
local SF = require "StyleFramework/SF_Effects"
require "StyleFramework/SF_Flash"

local Glow = { BEAM = "media/textures/SF_Beam.png", PARTS = 40 }
SF._Glow = Glow

local WHITE = { 1, 1, 1 }
local GL_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA = 770, 1, 771
local HEAD = 0.66       -- floors from the feet to the top of the head
local BODY_WIDE = 0.2   -- tiles from the body's middle to its side

local function rand(a, b)
    return a + (b - a) * (ZombRandFloat and ZombRandFloat(0, 1) or math.random())
end

-- glow(fn, ...): runs fn with its drawing added as light; the game's usual blending is back after, whatever happens.
function SF.glow(fn, ...)
    local renderer = getRenderer()
    local can = renderer.glBlendFunc ~= nil
    if can then
        renderer:glBlendFunc(GL_SRC_ALPHA, GL_ONE)
    end
    local ok, err = pcall(fn, ...)
    if can then
        renderer:glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA)
    end
    if not ok then
        error(err, 0)
    end
end

-- glowPoint(x, y, z): { x, y, zoom, across, down, up }: the point on screen, and the pixels a tile moves across and
-- down and a floor moves up there.
function SF.glowPoint(x, y, z)
    local zoom = getCore():getZoom(0)
    local sx, sy = IsoUtils.XToScreen(x, y, z, 0), IsoUtils.YToScreen(x, y, z, 0)
    return { x = (sx - getCameraOffX()) / zoom, y = (sy - getCameraOffY()) / zoom, zoom = zoom,
        across = (IsoUtils.XToScreen(x + 1, y, z, 0) - sx) / zoom,
        down = (IsoUtils.YToScreen(x + 1, y, z, 0) - sy) / zoom,
        up = (sy - IsoUtils.YToScreen(x, y, z + 1, 0)) / zoom, wx = x, wy = y, wz = z }
end

-- Where a point dx, dy tiles and dz floors from a glowPoint is on screen.
local function offset(at, dx, dy, dz)
    return at.x + (dx - dy) * at.across, at.y + (dx + dy) * at.down - dz * at.up
end
SF.glowOffset = offset

function SF.glowLine(x1, y1, x2, y2, width, colour, alpha)
    local dx, dy = x2 - x1, y2 - y1
    local length = math.sqrt(dx * dx + dy * dy)
    local texture = length > 0.01 and alpha > 0.004 and getTexture(Glow.BEAM)
    if not texture then
        return
    end
    local nx, ny = -dy / length * width / 2, dx / length * width / 2
    local c = colour or WHITE
    getRenderer():renderPoly(texture, x1 - nx, y1 - ny, x2 - nx, y2 - ny, x2 + nx, y2 + ny, x1 + nx, y1 + ny,
        c[1], c[2], c[3], math.min(1, alpha))
end

-- How much of the far side shows at a point of a ring round a body: none behind it, all beside it.
local function pastBody(dx, dy, dz)
    if dx + dy >= 0 or dz < 0 or dz > HEAD then
        return 1
    end
    local side = math.abs(dx - dy) * 0.7071
    return math.max(0, math.min(1, (side - BODY_WIDE) / 0.12))
end

-- A comet's light at an angle: bright at its head, fading back along its tail.
local function cometLight(angle, options)
    local comets = options.comets or 0
    if comets <= 0 then
        return 1
    end
    local turn = 2 * math.pi
    local behind = ((options.turn or 0) - angle) * comets / turn
    behind = behind - math.floor(behind)
    return 0.34 + 0.66 * (1 - behind) ^ 2
end

function SF.glowRing(at, radius, options)
    local o = options or {}
    local parts = o.parts or Glow.PARTS
    local tip, towards = o.tip or 0, o.towards or 0
    local cosTip, sinTip, cosTo, sinTo = math.cos(tip), math.sin(tip), math.cos(towards), math.sin(towards)
    local height, alpha, width = o.height or 0, o.alpha or 1, (o.width or 14) / at.zoom
    local lastX, lastY, lastShow
    for i = 0, parts do
        local angle = i / parts * 2 * math.pi
        local a, b = math.cos(angle) * radius, math.sin(angle) * radius
        local flat = a * cosTip -- a runs along the way it tips, b across it
        local dx, dy = flat * cosTo - b * sinTo, flat * sinTo + b * cosTo
        local dz = height + a * sinTip * 0.41 -- a tile is about 0.41 of a floor's height
        local x, y = offset(at, dx, dy, dz)
        local show = (o.body and pastBody(dx, dy, dz) or 1) * cometLight(angle, o)
        if lastX then
            local lit = alpha * (show + lastShow) / 2
            SF.glowLine(lastX, lastY, x, y, width, o.colour, lit * 0.7)
            SF.glowLine(lastX, lastY, x, y, width * 0.3, WHITE, lit * 0.75)
        end
        lastX, lastY, lastShow = x, y, show
    end
end

-- Splits from -> to in half again and again, each middle pushed aside by a share of the length.
local function jagged(from, to, jag, out, depth)
    if depth == 0 then
        out[#out + 1] = to
        return
    end
    local dx, dy, dz = to.x - from.x, to.y - from.y, (to.z - from.z) * 2.45
    local reach = math.sqrt(dx * dx + dy * dy + dz * dz) * jag
    local middle = { x = (from.x + to.x) / 2 + rand(-reach, reach), y = (from.y + to.y) / 2 + rand(-reach, reach),
        z = (from.z + to.z) / 2 + rand(-reach, reach) * 0.41 }
    jagged(from, middle, jag, out, depth - 1)
    jagged(middle, to, jag, out, depth - 1)
end

function SF.boltPath(from, to, options)
    local o = options or {}
    local jag = o.jag or 0.16
    local trunk = { from }
    jagged(from, to, jag, trunk, o.depth or 4)
    local path = { trunk }
    for _ = 1, o.forks or 0 do
        local i = math.floor(rand(0.2, 0.75) * #trunk) + 1
        local root, tail = trunk[i], trunk[#trunk]
        local left = rand(0.3, 0.6)
        local spread = math.sqrt((tail.x - root.x) ^ 2 + (tail.y - root.y) ^ 2 + (tail.z - root.z) ^ 2 * 6) * 0.5
        local fork = { root }
        jagged(root, { x = root.x + (tail.x - root.x) * left + rand(-spread, spread),
            y = root.y + (tail.y - root.y) * left + rand(-spread, spread),
            z = math.max(0.01 + math.min(from.z, to.z), root.z + (tail.z - root.z) * left) }, jag, fork, 3)
        path[#path + 1] = fork
    end
    return path
end

-- glowBolt(path, { colour, alpha, width }): a wide glow in the colour with a thin white core; forks are thinner.
function SF.glowBolt(path, options)
    local o = options or {}
    local from = path[1][1]
    local at = SF.glowPoint(from.x, from.y, from.z)
    local alpha, width = o.alpha or 1, (o.width or 20) / at.zoom
    for branch, points in ipairs(path) do
        local part = branch == 1 and 1 or 0.55
        local lastX, lastY
        for _, p in ipairs(points) do
            local x, y = offset(at, p.x - from.x, p.y - from.y, p.z - from.z)
            if lastX then
                SF.glowLine(lastX, lastY, x, y, width * part, o.colour, alpha * 0.6 * part)
                SF.glowLine(lastX, lastY, x, y, width * 0.28 * part, WHITE, alpha * part)
            end
            lastX, lastY = x, y
        end
    end
end

return Glow
