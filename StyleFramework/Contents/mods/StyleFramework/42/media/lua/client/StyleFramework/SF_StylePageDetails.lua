-- The Styles page's detail lines (SF_StylePage.lua requires this module and installs detailLines as its method):
-- the description and state of the last-clicked main selection, one function per kind of selection. Returns a table
-- of functions; loading it only defines them (it needs nothing from the page).
local SF = require "StyleFramework/SF_API"
local SFStyleView = require "StyleFramework/SF_StyleView"
local Common = require "StyleFramework/SF_StylePageCommon"

local PAD, WIDTH, DETAIL_LINES = Common.PAD, Common.WIDTH, Common.DETAIL_LINES
local COLOR, wrapInto = Common.COLOR, Common.wrapInto
local POSE_NAMES, tr, heldName = SFStyleView.POSE_NAMES, SFStyleView.tr, SFStyleView.heldName
local gripLabel, stepLabel = SFStyleView.gripLabel, SFStyleView.stepLabel

local Details = {}

-- The attack chain: where it comes from, the next step, and the heavy attack's combo.
local function chainDetail(view)
    local description = ""
    local state = getText(view.source == "player" and "UI_SF_Detail_ChainOwn" or
        (view.source and "UI_SF_Detail_ChainStyle" or "UI_SF_Detail_ChainNone"))
    if view.next and not view.next.heavy then
        description = getText("UI_SF_StepNext", gripLabel(view.next.grip)) .. " " .. stepLabel(view.next)
    end
    local heavy = view.heavyStyle and view.heavyStyle.attacks.heavy
    if heavy then
        local names = {}
        for _, name in ipairs(heavy.combo or { heavy.move }) do
            names[#names + 1] = tostring(name)
        end
        state = state .. "  " .. getText("UI_SF_ChainHeavy", table.concat(names, " > "))
    end
    return description, state
end

-- A pose (aim, guard, sneak, rest) for the held weapon: none, picked, or the style's default.
local function poseDetail(view, kind)
    local Name = POSE_NAMES[kind]
    local shown = view.poses and view.poses[kind] or {}
    local description = shown.pose and tr(shown.pose.description) or ""
    if not shown.pose then
        return description, getText("UI_SF_Detail_" .. Name .. "None", heldName(view.weapon))
    end
    return description, getText(shown.picked and ("UI_SF_Detail_" .. Name .. "Pick") or
        ("UI_SF_Detail_" .. Name .. "Default"), heldName(view.weapon))
end

local function schoolDetail(view)
    local layer = view.chosen and SF.getLayer(view.chosen)
    return layer and tr(layer.description) or "",
        getText(view.chosen and "UI_SF_Detail_SchoolOn" or "UI_SF_Detail_SchoolOff")
end

local function blockDetail(view)
    return view.guardActive and tr(view.guardActive.description) or "",
        getText(view.blockPick and "UI_SF_Detail_BlockOn" or "UI_SF_Detail_BlockOff")
end

local function techniqueDetail(page, sel)
    local player = page:player()
    local ability = player and SF.getAbilitySlot(player, sel.slot)
    return ability and tr(ability.description) or "", getText("UI_SF_Detail_Technique")
end

local function itemTechniqueDetail(page, sel)
    local player = page:player()
    local ability = player and sel.item and SF.getItemAbilitySlot(player, sel.item, sel.slot)
    return ability and tr(ability.description) or "", getText("UI_SF_Detail_Technique")
end

-- The description and state for a selection (both "" for an unknown kind).
local function selectionDetail(page, view, sel)
    if sel.kind == "chain" then
        return chainDetail(view)
    elseif POSE_NAMES[sel.kind] then
        return poseDetail(view, sel.kind)
    elseif sel.kind == "school" then
        return schoolDetail(view)
    elseif sel.kind == "block" then
        return blockDetail(view)
    elseif sel.kind == "technique" then
        return techniqueDetail(page, sel)
    elseif sel.kind == "itemTechnique" then
        return itemTechniqueDetail(page, sel)
    end
    return "", ""
end

-- The detail lines for the last-clicked main selection (or the chain by default). The page's detailLines method.
function Details.detailLines(self)
    local view = self.viewData or {}
    local sel = self.mainSelected or { kind = "chain" }
    local description, state = selectionDetail(self, view, sel)
    local lines = description ~= "" and wrapInto(description, COLOR.dim, {}, WIDTH - PAD * 2) or {}
    local stateLines = wrapInto(state, COLOR.text, {}, WIDTH - PAD * 2)
    while #lines > 0 and #lines + #stateLines > DETAIL_LINES do
        table.remove(lines)
    end
    for _, line in ipairs(stateLines) do
        lines[#lines + 1] = line
    end
    return lines
end

return Details
