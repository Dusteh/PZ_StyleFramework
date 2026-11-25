-- A 3D preview of one move, swung over and over, with what the player holds in their hands.
--
-- It's the game's own 3D scene (ISUI3DScene, as in its animation clip viewer and attachment editor): a character
-- in the game's editor AnimSet, which loops
-- whichever clip it's given, at the clip's own length. What the player holds is placed on the mannequin's hand
-- bones (Bip01_Prop1 for the main hand, Bip01_Prop2 for the off hand) as the item's own model, turned as the game
-- holds weapons (the scene's weapon rotation, as the attachment editor uses).
--
-- The scene's character is the game's plain mannequin (the player's sex): Lua can't reach its look. With the
-- optional Style Framework - Preview mod (ZombieBuddy Java: StyleFrameworkPreview.dress), it's dressed as the
-- player instead: their body, hair, beard, clothes and what's on their belt and back.
--
-- So a move is previewed by its clip: a library move's `clip`, or a style's attacks.clips for its own moves. A move
-- without one shows the mannequin standing. The swing's events (hit check, sounds) do nothing, and the player isn't
-- touched. Drag to turn the view, the wheel zooms.
require "Vehicles/ISUI/ISUI3DScene"

local CHARACTER = "sfPreviewCharacter"
local HAND_MODEL = { primary = "sfPreviewPrimary", secondary = "sfPreviewSecondary" }
local HAND_BONE = { primary = "Bip01_Prop1", secondary = "Bip01_Prop2" }
local IDLE_CLIP = "Bob_Idle"

local SFMovePreview = ISUI3DScene:derive("SFMovePreview")
local undressedReported = false -- the helper's failure is printed once a session, not on every editor open

function SFMovePreview:new(x, y, width, height)
    local o = ISUI3DScene.new(self, x, y, width, height)
    o.backgroundColor = { r = 0.12, g = 0.12, b = 0.12, a = 1 }
    o.borderColor = { r = 0.6, g = 0.6, b = 0.6, a = 0.6 }
    o.clip = nil
    return o
end

-- The model script an item is drawn with in the hand (the game's own choice, InventoryItem:getStaticModel), with
-- its module; nil if it has none.
local function handModel(item)
    local name = item and item:getStaticModel()
    if not name or name == "" then
        return nil
    end
    local scripts = getScriptManager()
    if name:find(".", 1, true) then
        return scripts:getModelScript(name) and name or nil
    end
    for _, module in ipairs({ item:getModule(), "Base" }) do
        local full = module .. "." .. name
        if scripts:getModelScript(full) then
            return full
        end
    end
    return nil
end

-- setup(character): the mannequin, holding what the character holds. Call it once the preview has been added to
-- its parent (which creates its Java object).
function SFMovePreview:setup(character)
    local scene = self.javaObject
    self:setView("UserDefined")
    scene:fromLua3("setViewRotation", 10.0, 35.0, 0.0)
    scene:fromLua1("setGridPlane", "XZ")
    scene:fromLua1("setDrawGrid", false)
    scene:fromLua1("setMaxZoom", 20)
    scene:fromLua1("setZoom", 8)
    scene:fromLua2("dragView", 0, self.height / 3)
    scene:fromLua1("setGizmoVisible", "none")

    scene:fromLua1("createCharacter", CHARACTER)
    scene:fromLua2("setCharacterFemale", CHARACTER, character ~= nil and character:isFemale())
    scene:fromLua2("setCharacterAlpha", CHARACTER, 1.0)
    scene:fromLua2("setCharacterAnimate", CHARACTER, true)
    scene:fromLua2("setCharacterAnimSet", CHARACTER, "player-editor")
    scene:fromLua2("setCharacterState", CHARACTER, "runtime")
    scene:fromLua2("setCharacterClearDepthBuffer", CHARACTER, false)
    scene:fromLua2("setObjectVisible", CHARACTER, true)
    self.dressed = false
    local helper = rawget(_G, "StyleFrameworkPreview")
    if character and helper and helper.dress then
        local ok, dressed = pcall(helper.dress, scene, CHARACTER, character)
        self.dressed = ok and dressed == true
        if not self.dressed and not undressedReported then
            undressedReported = true
            print("[StyleFramework] event=preview_undressed reason=" .. (ok and "no_character" or tostring(dressed)))
        end
    end

    self.held = {}
    local primary = character and character:getPrimaryHandItem()
    local secondary = character and character:getSecondaryHandItem()
    if secondary == primary then
        secondary = nil -- held in both hands: one model, in the main hand
    end
    for slot, item in pairs({ primary = primary, secondary = secondary }) do
        local model = handModel(item)
        if model then
            scene:fromLua2("createModel", HAND_MODEL[slot], model)
            scene:fromLua2("setModelWeaponRotationHack", HAND_MODEL[slot], true)
            scene:fromLua4("setObjectParent", HAND_MODEL[slot], nil, CHARACTER, HAND_BONE[slot])
            self.held[slot] = model
        end
    end
    self:play(nil)
end

-- play(clip): loops that clip (nil: stands idle).
function SFMovePreview:play(clip)
    self.clip = clip
    if self.javaObject then
        self.javaObject:fromLua2("setCharacterAnimationClip", CHARACTER, clip or IDLE_CLIP)
    end
end

return SFMovePreview
