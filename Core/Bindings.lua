--[[
    EpicDamageMeter – Key binding display names

    Sets the global strings Blizzard's Key Bindings UI reads to label our
    bindings (declared in Bindings.xml). Loaded on ALL clients, after the
    locale tables, so the labels are localized when available.

    Why bindings instead of a hardcoded hotkey: every player has different
    keys, so we expose configurable bindings in the standard WoW UI rather
    than claiming a key ourselves.
]]

local ADDON_NAME, EDM = ...

-- Locale table is populated by the Locales/*.lua files (loaded before this).
local L = _G.EpicDamageMeter_Locale or EDM.L or {}
local function T(key, default)
    local v = L[key]
    if type(v) == "string" and v ~= "" then return v end
    return default
end

-- Section header in the Key Bindings list
_G["BINDING_HEADER_EPICDAMAGEMETER"]      = T("Epic Damage Meter", "Epic Damage Meter")

-- Individual binding labels
_G["BINDING_NAME_EPICDAMAGEMETER_TOGGLE"] = T("Toggle meter window", "Toggle meter window")
_G["BINDING_NAME_EPICDAMAGEMETER_SHOW"]   = T("Show meter window", "Show meter window")
_G["BINDING_NAME_EPICDAMAGEMETER_HIDE"]   = T("Hide meter window", "Hide meter window")
_G["BINDING_NAME_EPICDAMAGEMETER_CONFIG"] = T("Open settings", "Open settings")
