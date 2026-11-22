-- Per-player client options under Options > Mods > Style Framework (saved by the game in ModOptions.ini).
StyleFrameworkOptions = StyleFrameworkOptions or {}
local SFO = StyleFrameworkOptions

if not SFO.openKey then
    local options = PZAPI.ModOptions:create("StyleFramework", "UI_SF_Options_Title")
    -- Keybind names must be passed already translated: vanilla's options screen finds the button again by the
    -- label's translated text. Unbound by default, so it can't take a key another mod or the game uses; the Styles
    -- tab of the character window is always there.
    SFO.openKey = options:addKeyBind("openKey", getText("UI_SF_Options_OpenKey"), Keyboard.KEY_NONE,
        "UI_SF_Options_OpenKey_tooltip")
end

return SFO
