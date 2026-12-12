-- Per-player client options under Options > Mods > Style Framework (saved by the game in ModOptions.ini).
StyleFrameworkOptions = StyleFrameworkOptions or {}
local SFO = StyleFrameworkOptions

if not SFO.openKey then
    local options = PZAPI.ModOptions:create("StyleFramework", "UI_SF_Options_Title")
    -- Keybind names must be passed already translated: vanilla's options screen finds the button again by the
    -- label's translated text. K by default. The game also binds K to Display FPS (the frame counter), so pressing
    -- it shows both until one is rebound.
    SFO.openKey = options:addKeyBind("openKey", getText("UI_SF_Options_OpenKey"), Keyboard.KEY_K,
        "UI_SF_Options_OpenKey_tooltip")
    -- Caps Lock: nothing in the game uses it, and it sits by the movement keys. The game can't read the keyboard's
    -- Caps Lock light, so the framework keeps its own on/off state, flipped by each press.
    SFO.heavyKey = options:addKeyBind("heavyKey", getText("UI_SF_Options_HeavyKey"), Keyboard.KEY_CAPITAL,
        "UI_SF_Options_HeavyKey_tooltip")
    -- Held: the player's guard is up (SF_Guard.lua). Tab: the game uses it only while a placement cursor is up
    -- (Toggle Mode) or the chat is open (Switch Chat Stream), and the guard ignores the key then (SF_AttackInput.lua).
    SFO.guardKey = options:addKeyBind("guardKey", getText("UI_SF_Options_GuardKey"), Keyboard.KEY_TAB,
        "UI_SF_Options_GuardKey_tooltip")
    -- Off: a heavy fires only on a fresh click, and holding the button after one attacks no more until it is
    -- released. On: held swings chain heavies like the normal combo. Normal swings always run on while held.
    SFO.continuousHeavy = options:addTickBox("continuousHeavy", getText("UI_SF_Options_ContinuousHeavy"), false,
        "UI_SF_Options_ContinuousHeavy_tooltip")
    -- Abilities (SF_Abilities.lua): one key per slot, shared by every mod's abilities, and the Abilities window.
    -- , . /: keys the game leaves unbound, side by side under the right hand (Awakened's spell keys before the
    -- slots moved here, so its players keep them). The Abilities window is unbound by default (K is Open Styles);
    -- the Abilities tab and the right-click menu open it too.
    SFO.abilityKeys = {
        options:addKeyBind("ability1", getText("UI_SF_Options_Ability1"), Keyboard.KEY_COMMA,
            "UI_SF_Options_Ability_tooltip"),
        options:addKeyBind("ability2", getText("UI_SF_Options_Ability2"), Keyboard.KEY_PERIOD,
            "UI_SF_Options_Ability_tooltip"),
        options:addKeyBind("ability3", getText("UI_SF_Options_Ability3"), Keyboard.KEY_SLASH,
            "UI_SF_Options_Ability_tooltip"),
    }
    SFO.abilitiesKey = options:addKeyBind("abilitiesKey", getText("UI_SF_Options_AbilitiesKey"), Keyboard.KEY_NONE,
        "UI_SF_Options_AbilitiesKey_tooltip")
    SFO.cycleAbilityKey = options:addKeyBind("cycleAbilityKey", getText("UI_SF_Options_CycleAbilityKey"),
        Keyboard.KEY_SEMICOLON, "UI_SF_Options_CycleAbilityKey_tooltip")
    -- Dodge (SF_Dodge.lua): a leap while aiming. Z: the game leaves it free while the aim is held; the movement
    -- keys pick the direction (A left, D right, W/S the screen's up/down, swapped when the aim faces the other
    -- way, nothing held back).
    SFO.dodgeKey = options:addKeyBind("dodgeKey", getText("UI_SF_Options_DodgeKey"), Keyboard.KEY_Z,
        "UI_SF_Options_DodgeKey_tooltip")
    -- On: the dodge keys mean the screen's directions, swapping when the aim faces down-screen so the leap goes
    -- where the key walks. Off: the character's own left/right/front/back, whatever the aim faces.
    SFO.dodgeScreenKeys = options:addTickBox("dodgeScreenKeys", getText("UI_SF_Options_DodgeScreenKeys"), true,
        "UI_SF_Options_DodgeScreenKeys_tooltip")
    -- For players flashing lights can hurt (SF_Flash.lua): every mod's flashes off.
    SFO.reduceFlashing = options:addTickBox("reduceFlashing", getText("UI_SF_Options_ReduceFlashing"), false,
        "UI_SF_Options_ReduceFlashing_tooltip")
end

return SFO
