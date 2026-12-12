-- Unified NPC Faction Apply Lists: allows any Style Framework mod (Photon Sword, Awakened, third-party mods) to
-- register its own per-mod apply list of NPC factions/clans from whichever NPC mods are loaded (Echoes of Humanity,
-- Project A-Life, Bandits, Knoxbound Survivors). Members of selected factions are guaranteed to receive that mod's
-- registered NPC equipment (SF.addNpcWeapon { applyList = id }) and/or abilities
-- (SF.registerNpcAbilityKit { applyList = id }).
--
--   local SF = require "StyleFramework/SF_NpcFactions"
--
--   SF.registerNpcApplyList("mymod", {
--       name = "My Mod",
--       description = "Selected factions' NPCs carry My Mod gear and powers.",
--       colour = { 0.4, 0.85, 1.0 },
--       -- optional: renders a pre-populated faction picker in Sandbox Settings
--       sandboxOption = "MyMod.NpcApplyFactions",
--   })
--
--   SF.registerSandboxFactionOption(optionName, listId) -- marks a sandbox string option to use the faction picker UI
--   SF.isSandboxFactionOption(optionName)               -- boolean
--   SF.discoverNpcFactions()                            -- { { key, kind, kindLabel, id, name }, ... }
--   SF.npcFaction(npc)                                  -- key ("kind:factionId"), factionId, kind
--   SF.setNpcApplyListFaction(listId, key, enabled)     -- toggles faction in list (persisted in ModData + MP relay)
--   SF.getNpcApplyListFactions(listId)                  -- { [key] = true }
--   SF.isNpcInApplyList(listId, npc)                    -- boolean
--   SF.isFactionInApplyList(listId, kind, factionId)    -- boolean
--   SF.parseNpcFactionList(raw) / SF.formatNpcFactionList(keys) / SF.resolveNpcFactionLabel(key, discovered)
--
-- Prepared for multiplayer (client -> server -> clients via StyleFramework relay) but untested in real multiplayer.
local SF = require "StyleFramework/SF_Npcs"
local Npcs = SF._Npcs
local Combat = SF._Combat

local NF = {}
SF._NpcFactions = NF

NF.MODDATA_KEY = "StyleFramework.NpcApplyLists"

local KIND_LABELS = {
    echoes = "Echoes of Humanity",
    alife = "Project A-Life",
    bandits = "Bandits",
    knoxbound = "Knoxbound",
}

local lists = {}      -- listId -> def
local listOrder = {}  -- ordered listIds
local fallbackStore = {} -- used in offline tests when ModData is nil
local customFactions = {} -- key -> { key, kind, kindLabel, id, name }
local sandboxOptions = {} -- sandboxOptionName ("Mod.Option") -> listId or true

local function store()
    if ModData and ModData.getOrCreate then
        local data = ModData.getOrCreate(NF.MODDATA_KEY)
        if type(data) == "table" then
            return data
        end
    end
    return fallbackStore
end

local function listMap(listId, create)
    local root = store()
    local m = root[listId]
    if type(m) ~= "table" then
        if not create then return nil end
        m = {}
        root[listId] = m
    end
    return m
end

function SF.makeFactionKey(kind, factionId)
    if type(kind) ~= "string" or kind == "" or factionId == nil or tostring(factionId) == "" then
        return nil
    end
    return kind .. ":" .. tostring(factionId)
end

-- Registration ---------------------------------------------------------------------------------------------------

function SF.registerSandboxFactionOption(optionName, listId)
    if type(optionName) ~= "string" or optionName == "" then
        return false
    end
    sandboxOptions[optionName] = listId or true
    return true
end

function SF.isSandboxFactionOption(optionName)
    if type(optionName) ~= "string" or optionName == "" then
        return false
    end
    return sandboxOptions[optionName] ~= nil
end

function SF.getSandboxFactionOptions()
    local out = {}
    for k, v in pairs(sandboxOptions) do
        out[k] = v
    end
    return out
end

local function sandboxReaderFor(optionName)
    local page, field = optionName:match("^([^%.]+)%.(.+)$")
    if not page or not field then return nil end
    return function()
        local sv = rawget(_G, "SandboxVars")
        local tbl = type(sv) == "table" and sv[page] or nil
        return type(tbl) == "table" and tbl[field] or ""
    end
end

local function validListId(id)
    return type(id) == "string" and id:find("^[%w_%.:%-]+$") ~= nil and #id <= 64
end

-- def's sandbox option name (nil when unset) and sandbox function (def.sandbox, else a reader of that option).
local function sandboxOf(def)
    local sandboxOption = type(def.sandboxOption) == "string" and def.sandboxOption ~= "" and def.sandboxOption or nil
    local sandboxFn = def.sandbox
    if type(sandboxFn) ~= "function" and sandboxOption then
        sandboxFn = sandboxReaderFor(sandboxOption)
    end
    return sandboxOption, sandboxFn
end

function SF.registerNpcApplyList(id, def)
    if not validListId(id) then
        error("StyleFramework.registerNpcApplyList: id must be letters, digits, _ . : - (at most 64)", 2)
    end
    def = type(def) == "table" and def or {}
    local isNew = lists[id] == nil
    local sandboxOption, sandboxFn = sandboxOf(def)
    lists[id] = {
        id = id,
        name = def.name or id,
        description = def.description or "",
        colour = def.colour or { 0.55, 0.75, 1.0 },
        sandbox = sandboxFn, -- optional function() -> comma-separated faction keys or bare faction IDs
        sandboxOption = sandboxOption, -- optional "ModPage.OptionName" for the Sandbox Settings faction picker
    }
    if sandboxOption then
        SF.registerSandboxFactionOption(sandboxOption, id)
    end
    if isNew then
        listOrder[#listOrder + 1] = id
    end
    return lists[id]
end

function SF.getNpcApplyList(id)
    return lists[id]
end

function SF.getNpcApplyLists()
    local out = {}
    for i, id in ipairs(listOrder) do
        out[i] = lists[id]
    end
    return out
end

-- NPC Faction Query & Discovery ----------------------------------------------------------------------------------

function SF.npcFaction(npc)
    if not npc then return nil end
    local kindId = SF.npcKind(npc)
    if not kindId then return nil end
    local ok, fid, label = Npcs.callKind(npc, "faction", npc)
    if not ok or fid == nil or tostring(fid) == "" then
        return nil
    end
    local idStr = tostring(fid)
    local key = SF.makeFactionKey(kindId, idStr)
    return key, idStr, kindId, label or idStr
end

function SF.addCustomNpcFaction(kind, factionId, name)
    local key = SF.makeFactionKey(kind, factionId)
    if not key then return nil end
    local entry = {
        key = key,
        kind = kind,
        kindLabel = KIND_LABELS[kind] or kind,
        id = tostring(factionId),
        name = (type(name) == "string" and name ~= "") and name or tostring(factionId),
    }
    customFactions[key] = entry
    return entry
end

-- add(kind, id, name): files a faction in byKey under its key; the first one filed for a key wins.
local function factionAdder(byKey)
    return function(kind, id, name)
        local key = SF.makeFactionKey(kind, id)
        if not key or byKey[key] then return end
        byKey[key] = {
            key = key,
            kind = kind,
            kindLabel = KIND_LABELS[kind] or kind,
            id = tostring(id),
            name = (type(name) == "string" and name ~= "") and name or tostring(id),
        }
    end
end

-- A kind's factions() list, or nil when the kind isn't present or has none to give.
local function kindFactionList(kind)
    if not kind or type(kind.present) ~= "function" then return nil end
    local okP, yes = pcall(kind.present)
    if not (okP and yes and type(kind.factions) == "function") then return nil end
    local okF, list = pcall(kind.factions)
    if okF and type(list) == "table" then return list end
    return nil
end

-- 1) Ask every loaded NPC kind for its static/registered factions list.
local function addKindFactions(add)
    for _, kindId in ipairs(Combat.kindOrder or {}) do
        for _, f in ipairs(kindFactionList(Combat.kinds[kindId]) or {}) do
            if type(f) == "table" and f.id ~= nil then
                add(kindId, f.id, f.name)
            elseif type(f) == "string" then
                add(kindId, f, f)
            end
        end
    end
end

-- 2) Scan live loaded NPCs so dynamically created factions appear automatically.
local function addLiveFactions(add)
    pcall(function()
        SF.forEachNpc(function(npc)
            local _, fid, kindId, label = SF.npcFaction(npc)
            if fid and kindId then
                add(kindId, fid, label)
            end
        end)
    end)
end

-- 3) Include custom-added entries and any already-saved faction keys across apply lists.
local function addSavedFactions(add)
    for _, entry in pairs(customFactions) do
        add(entry.kind, entry.id, entry.name)
    end
    local root = store()
    for _, id in ipairs(listOrder) do
        local m = root[id]
        for key, on in pairs(type(m) == "table" and m or {}) do
            local k, fid
            if on == true and type(key) == "string" then k, fid = key:match("^([^:]+):(.+)$") end
            if k and fid then add(k, fid, fid) end
        end
    end
end

function SF.discoverNpcFactions()
    local byKey = {}
    local add = factionAdder(byKey)
    addKindFactions(add)
    addLiveFactions(add)
    addSavedFactions(add)

    local out = {}
    for _, entry in pairs(byKey) do
        out[#out + 1] = entry
    end
    table.sort(out, function(a, b)
        if a.kindLabel ~= b.kindLabel then return a.kindLabel < b.kindLabel end
        return a.name:lower() < b.name:lower()
    end)
    return out
end

-- Parse / format comma- or semicolon-separated faction lists for Sandbox Settings UI & runtime.
function SF.parseNpcFactionList(raw)
    local out, seen = {}, {}
    if type(raw) ~= "string" or raw == "" then
        return out
    end
    for token in raw:gmatch("[^,;]+") do
        local t = token:gsub("^%s+", ""):gsub("%s+$", "")
        if t ~= "" then
            local low = t:lower()
            if not seen[low] then
                seen[low] = true
                out[#out + 1] = t
            end
        end
    end
    return out
end

function SF.formatNpcFactionList(keys)
    if type(keys) ~= "table" then return "" end
    local out, seen = {}, {}
    for _, k in ipairs(keys) do
        local t = tostring(k or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if t ~= "" then
            local low = t:lower()
            if not seen[low] then
                seen[low] = true
                out[#out + 1] = t
            end
        end
    end
    return table.concat(out, ", ")
end

function SF.resolveNpcFactionLabel(key, discovered)
    local raw = tostring(key or "")
    local low = raw:lower()
    for _, f in ipairs(discovered or {}) do
        if f.key and f.key:lower() == low then
            return string.format("[%s] %s", f.kindLabel, f.name)
        end
    end
    for _, f in ipairs(discovered or {}) do
        if f.id and f.id:lower() == low then
            return string.format("[%s] %s", f.kindLabel, f.name)
        end
    end
    local k, fid = raw:match("^([^:]+):(.+)$")
    if k and fid then
        return string.format("[%s] %s", KIND_LABELS[k] or k, fid)
    end
    return raw
end

-- Parse optional comma/semicolon-separated sandbox option string for a mod's apply list.
local function sandboxEntriesFor(listId)
    local def = lists[listId]
    if not def or type(def.sandbox) ~= "function" then return nil end
    local ok, raw = pcall(def.sandbox)
    if not ok or type(raw) ~= "string" or raw == "" then return nil end
    local exact, bare = {}, {}
    for _, t in ipairs(SF.parseNpcFactionList(raw)) do
        local low = t:lower()
        if low:find(":", 1, true) then
            exact[low] = true
        else
            bare[low] = true
        end
    end
    return exact, bare
end

-- Apply List Membership & Persistence ----------------------------------------------------------------------------

function SF.getNpcApplyListFactions(listId)
    local m = listMap(listId, false)
    local out = {}
    if m then
        for k, v in pairs(m) do
            if v == true then out[k] = true end
        end
    end
    local exact, bare = sandboxEntriesFor(listId)
    if exact then
        for k in pairs(exact) do out[k] = true end
    end
    if bare then
        for k in pairs(bare) do out[k] = true end
    end
    return out
end

function SF.countNpcApplyListFactions(listId)
    local all = SF.getNpcApplyListFactions(listId)
    local n = 0
    for _ in pairs(all) do n = n + 1 end
    return n
end

function SF.isFactionInApplyList(listId, kindOrKey, factionId)
    if not listId then return false end
    local key = factionId ~= nil and SF.makeFactionKey(kindOrKey, factionId) or kindOrKey
    if not key then return false end
    local m = listMap(listId, false)
    if m and m[key] == true then return true end

    local exact, bare = sandboxEntriesFor(listId)
    if exact or bare then
        local lowKey = tostring(key):lower()
        if exact and exact[lowKey] then return true end
        local bareId = lowKey:match("^[^:]+:(.+)$") or lowKey
        if bare and bare[bareId] then return true end
    end
    return false
end

function SF.isNpcInApplyList(listId, npc)
    if not listId or not npc then return false end
    local key = SF.npcFaction(npc)
    if not key then return false end
    return SF.isFactionInApplyList(listId, key)
end

local function applyChangeLocal(listId, factionKey, enabled)
    if not lists[listId] or type(factionKey) ~= "string" or factionKey == "" then
        return false
    end
    local m = listMap(listId, true)
    if enabled then
        m[factionKey] = true
    else
        m[factionKey] = nil
    end
    if ModData and ModData.transmit and isServer and isServer() then
        ModData.transmit(NF.MODDATA_KEY)
    end
    return true
end
NF.applyChangeLocal = applyChangeLocal

function SF.setNpcApplyListFaction(listId, factionKey, enabled)
    if not lists[listId] or type(factionKey) ~= "string" or factionKey == "" then
        return false
    end
    local on = enabled == true
    applyChangeLocal(listId, factionKey, on)
    if isClient and isClient() and sendClientCommand and getSpecificPlayer then
        local p = getSpecificPlayer(0)
        if p then
            sendClientCommand(p, "StyleFramework", "npcApplyList", {
                list = listId,
                faction = factionKey,
                on = on,
            })
        end
    end
    if SF.trace then
        print(string.format("[StyleFramework] npc_apply_list list=%s faction=%s on=%s", listId, factionKey,
            tostring(on)))
    end
    return true
end

function SF.clearNpcApplyList(listId)
    local m = listMap(listId, false)
    if not m then return end
    local keys = {}
    for k in pairs(m) do keys[#keys + 1] = k end
    for _, k in ipairs(keys) do
        SF.setNpcApplyListFaction(listId, k, false)
    end
end

function NF.reset()
    fallbackStore = {}
    customFactions = {}
end

return SF
