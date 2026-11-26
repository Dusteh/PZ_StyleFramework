-- Titled sections on a sandbox page. A mod with many sandbox options splits its page into sections:
--
--   local SF = require "StyleFramework/SF_SandboxSections"
--   SF.addSandboxSection(10, "MyMod_Combat", "^MyMod%.Damage", "^MyMod%.Range$")
--   SF.addSandboxSection(20, "MyMod_Loot", "^MyMod%.Loot")
--
-- order: the section's place among all sections (lowest first; then by title). title: the section's title key; the
-- screen shows the translation of Sandbox_Title_<title> (in the mod's Sandbox.json). The rest are Lua patterns
-- matched against each option's full name ("MyMod.Damage"); an option goes in the first section (by order) that
-- matches it.
--
-- The sandbox screens draw a title above any setting that has one (setting.title), but the game only titles its own
-- settings. So this sorts each page's settings into the registered sections, keeping each section's settings in
-- their sandbox-options.txt order, titles each section's first setting, and leaves any setting no section claims at
-- the end, untitled. It does this to the pages ServerSettingsScreen.getSandboxSettingsTable hands out, which the
-- new-game sandbox screen and the in-game admin sandbox window are built from (the admin window keeps the order but
-- draws no titles). Pages with no setting in a section are left as they are. Generalized from Photon Sword's
-- PS_SandboxPage.lua.
local SF = require "StyleFramework/SF_API"

local Sections = { list = {} }

-- addSandboxSection(order, title, pattern, ...): see above.
function SF.addSandboxSection(order, title, ...)
    if type(order) ~= "number" or type(title) ~= "string" or select("#", ...) == 0 then
        print("[StyleFramework] sandbox_section_refused title=" .. tostring(title) .. " reason=bad_arguments")
        return false
    end
    Sections.list[#Sections.list + 1] = { order = order, title = title, patterns = { ... } }
    return true
end

local function byOrder()
    local sections = {}
    for _, section in ipairs(Sections.list) do
        sections[#sections + 1] = section
    end
    table.sort(sections, function(a, b)
        if a.order ~= b.order then
            return a.order < b.order
        end
        return a.title < b.title
    end)
    return sections
end

local function sectionOf(name, sections)
    for i, section in ipairs(sections) do
        for _, pattern in ipairs(section.patterns) do
            if name:match(pattern) then
                return i
            end
        end
    end
end

-- arrange(page): sorts one page's settings into the sections, in place. Returns whether any setting was in one.
function Sections.arrange(page)
    local sections = byOrder()
    local members, rest, any = {}, {}, false
    for _, setting in ipairs(page.settings) do
        local i = type(setting.name) == "string" and sectionOf(setting.name, sections)
        if i then
            members[i] = members[i] or {}
            table.insert(members[i], setting)
            any = true
        else
            table.insert(rest, setting)
        end
    end
    if not any then
        return false
    end
    local settings = {}
    for i, section in ipairs(sections) do
        for j, setting in ipairs(members[i] or {}) do
            setting.title = j == 1 and section.title or nil
            settings[#settings + 1] = setting
        end
    end
    for _, setting in ipairs(rest) do
        settings[#settings + 1] = setting
    end
    page.settings = settings
    return true
end

local function pack(...)
    return { n = select("#", ...), ... }
end

function Sections.install()
    local screen = ServerSettingsScreen
    if type(screen) ~= "table" or type(screen.getSandboxSettingsTable) ~= "function" or screen.sfSections then
        return false
    end
    screen.sfSections = true
    local get = screen.getSandboxSettingsTable
    screen.getSandboxSettingsTable = function(...)
        local results = pack(get(...))
        if type(results[1]) == "table" and #Sections.list > 0 then
            for _, page in ipairs(results[1]) do
                if type(page) == "table" and type(page.settings) == "table" then
                    local ok, err = pcall(Sections.arrange, page)
                    if not ok then
                        print("[StyleFramework] sandbox_sections_failed err=\"" .. tostring(err) .. "\"")
                    end
                end
            end
        end
        return unpack(results, 1, results.n)
    end
    return true
end

Sections.install()

SF._SandboxSections = Sections
return SF
