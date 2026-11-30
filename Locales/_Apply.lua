--[[
    EpicDamageMeter – Locale Applicator
    Loaded AFTER every Locales/xxXX.lua. Picks the active language based on:
      1) saved profile preference (EpicDamageMeterDB ... profile.language)
      2) enUS when nothing is saved ("auto" follows the WoW client locale)
    The resulting merged table is assigned to the global EpicDamageMeter_Locale
    which the rest of the addon consumes via its local `L` helpers.
]]

local ADDON_NAME = ...

local registry = EpicDamageMeter_LocaleData or {}
local english  = registry["enUS"] or {}

-- Try to read the saved language preference. SavedVariables are loaded
-- before any of the addon's Lua files are executed, so the DB may already
-- be populated; if not, we fall back to the client locale.
local function ReadSavedLanguage()
    local db = _G.EpicDamageMeterDB
    if type(db) ~= "table" then return nil end
    -- The addon can be built either as a single-profile or multi-profile DB.
    -- Try the common shapes:
    if type(db.profile) == "table" and db.profile.language then
        return db.profile.language
    end
    if type(db.profiles) == "table" then
        local active = db.activeProfile or "Default"
        local p = db.profiles[active]
        if type(p) == "table" and p.language then return p.language end
    end
    if db.language then return db.language end
    return nil
end

local function BuildMerged(choice)
    local merged = {}
    -- Seed with English so any missing key falls back to English.
    for k, v in pairs(english) do merged[k] = v end
    if choice and choice ~= "enUS" and registry[choice] then
        for k, v in pairs(registry[choice]) do merged[k] = v end
    end
    return merged
end

local function Pick()
    local saved = ReadSavedLanguage()
    if saved == "auto" then
        local client = GetLocale and GetLocale() or "enUS"
        if registry[client] then return client end
        return "enUS"
    end
    -- English unless the user chose another language (or "auto").
    if saved and registry[saved] then return saved end
    return "enUS"
end

local chosen = Pick()
EpicDamageMeter_Locale        = BuildMerged(chosen)
EpicDamageMeter_LocaleActive  = chosen

-- Public API: rebuild the active locale table in place so we can switch
-- language at runtime without /reload. Existing `local L = _G.EpicDamageMeter_Locale`
-- references keep pointing at the same table.
_G.EpicDamageMeter_ApplyLocale = function(code)
    local target = EpicDamageMeter_Locale
    if type(target) ~= "table" then
        target = {}
        EpicDamageMeter_Locale = target
    end
    -- Clear current keys
    for k in pairs(target) do target[k] = nil end
    -- Refill with English base
    for k, v in pairs(english) do target[k] = v end
    -- Overlay chosen locale
    if code and code ~= "enUS" and registry[code] then
        for k, v in pairs(registry[code]) do target[k] = v end
    end
    EpicDamageMeter_LocaleActive = code or "enUS"
    return target
end
