-- The chain editor's preview (SF_ChainEditor.lua requires this module): the 3D scene beside the swings and the list
-- (SF_MovePreview.lua, dressed as the player by the optional StyleFrameworkPreview companion), the move it plays
-- (showMove, installed as the editor's method) and its caption. Returns a table of functions; loading it only defines
-- them (it needs nothing from the editor: the editor passes itself, and install is passed the class).
local SFMovePreview = require "StyleFramework/SF_MovePreview"
local Common = require "StyleFramework/SF_ChainEditorCommon"

local PAD, LIST_W, PREVIEW_W, tr = Common.PAD, Common.LIST_W, Common.PREVIEW_W, Common.tr

local Preview = {}

-- The preview, beside the swings and the list (top to y, less a PAD), as tall as both; its caption at y.
function Preview.create(editor, player, top, y)
    editor.preview = SFMovePreview:new(PAD * 2 + LIST_W, top, PREVIEW_W, y - PAD - top)
    editor.preview:initialise()
    editor:addChild(editor.preview)
    editor.preview:setup(player)
    editor.previewY = y
    editor:showMove(editor.chain[1])
end

-- showMove(id): the preview plays it, in the version for what the player holds if it has them (registerMove's clipFor).
local function showMove(self, id)
    self.previewMove = id
    local entry = self.byId[id]
    local player = entry and entry.clipFor and getSpecificPlayer(self.playerNum)
    self.preview:play(entry and (player and entry.clipFor(player) or entry.clip))
end

-- The preview's caption: the move's name, saying so when it has no clip to preview.
function Preview.caption(editor)
    local entry = editor.previewMove and editor.byId[editor.previewMove]
    local caption = entry and tr(entry.name) or tostring(editor.previewMove or "")
    if entry and not entry.clip then
        caption = getText("UI_SF_ChainNoPreview", caption)
    end
    return caption
end

-- install(class): showMove, on the editor's class.
function Preview.install(class)
    class.showMove = showMove
end

return Preview
