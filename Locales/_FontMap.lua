--[[
    EpicDamageMeter - Locale Font Map
    Loaded after _Apply.lua. Picks a font path that can actually render
    the glyphs used by the active locale.

    Why this exists:
    WoW ships locale-specific fonts only on the matching client. A German
    client has Fonts\FRIZQT__.TTF (Latin only). When our addon switches
    its display locale to ruRU or zhTW, the strings it renders contain
    Cyrillic / CJK characters that don't exist in FRIZQT__.TTF, so they
    show as boxes (missing-glyph indicator).

    Strategy:
    For each locale we list candidate font paths in priority order.
    At probe time we ask a fontstring to SetFont(path, 12); if WoW
    can't load that file it returns false and we move to the next
    candidate. The first hit becomes the active font for that locale.

    Optional user override:
    If the user drops their own Unicode TTF at
        Interface\AddOns\EpicDamageMeter\Fonts\addon.ttf
    that path is tried first for every locale, so a single Noto Sans /
    DejaVu / similar pan-Unicode font solves all locales at once.

    Public API:
        EDM.GetLocaleFont([locale])  -> string  (font path)
        EDM.LocaleFontTuple(size, flags)
            -> path, size, flags  (drop into SetFont directly)
]]

local ADDON_NAME, EDM = ...

-- The addon's default font (Liberation Sans Bold, Fonts/, OFL): Latin and
-- Cyrillic, on every client because it ships with the addon. First choice
-- wherever those scripts are enough. A client started before the file was
-- installed cannot load it yet (WoW only sees new files after a restart);
-- the probe below then simply falls through to the game fonts.
local BRAND = "Interface\\AddOns\\EpicDamageMeter\\Fonts\\LiberationSans-Bold.ttf"

local CANDIDATES = {
    -- Latin locales: the brand font, else FRIZQT__.TTF (on every client)
    enUS = { BRAND, "Fonts\\FRIZQT__.TTF" },
    deDE = { BRAND, "Fonts\\FRIZQT__.TTF" },
    esES = { BRAND, "Fonts\\FRIZQT__.TTF" },
    esMX = { BRAND, "Fonts\\FRIZQT__.TTF" },
    itIT = { BRAND, "Fonts\\FRIZQT__.TTF" },
    -- Cyrillic: the brand font covers it; otherwise FRIZQT___CYR.TTF ships
    -- on the ruRU client, and on Western clients it usually does NOT exist,
    -- so we fall through.
    ruRU = {
        BRAND,
        "Fonts\\FRIZQT___CYR.TTF",
        "Fonts\\ARIALN.TTF",
        "Fonts\\FRIZQT__.TTF",
    },
    -- Traditional Chinese: ARKai_T / ARHei ship on the zhTW client; on
    -- other clients they're absent and we fall through to whatever WoW
    -- routes UNIT_NAME_FONT to.
    zhTW = {
        "Fonts\\ARKai_T.TTF",
        "Fonts\\ARHei.TTF",
        "Fonts\\bHEI01B.ttf",
        "Fonts\\FRIZQT__.TTF",
    },
    -- Simplified Chinese: the same files ship on the zhCN client.
    zhCN = {
        "Fonts\\ARKai_T.TTF",
        "Fonts\\ARHei.TTF",
        "Fonts\\bHEI01B.ttf",
        "Fonts\\FRIZQT__.TTF",
    },
}

-- Optional addon-bundled Unicode font; trumps every locale candidate.
local BUNDLED = "Interface\\AddOns\\EpicDamageMeter\\Fonts\\addon.ttf"

-- Probe whether SetFont accepts a path. WoW returns true/false from
-- SetFont; false means the file couldn't be loaded.
local _probe
local function FontExists(path)
    if not _probe then
        _probe = UIParent:CreateFontString(nil, "OVERLAY")
        _probe:Hide()
    end
    local ok = pcall(_probe.SetFont, _probe, path, 12, "")
    if not ok then return false end
    -- After SetFont, GetFont returns the path actually in use; if the
    -- requested file failed, GetFont may return nil or fall back.
    local got = _probe:GetFont()
    return got and got ~= ""
end

-- Cache of locale -> resolved font path
local _resolved = {}

local function Resolve(locale)
    locale = locale or "enUS"
    if _resolved[locale] then return _resolved[locale] end

    -- 1) User-supplied Unicode font wins
    if FontExists(BUNDLED) then
        _resolved[locale] = BUNDLED
        return BUNDLED
    end

    -- 2) Walk candidate list for this locale
    local list = CANDIDATES[locale] or CANDIDATES["enUS"]
    for _, path in ipairs(list) do
        if FontExists(path) then
            _resolved[locale] = path
            return path
        end
    end

    -- 3) Last-resort fallback: STANDARD_TEXT_FONT (whatever Blizzard set
    -- for this client locale).
    local fallback = _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
    _resolved[locale] = fallback
    return fallback
end

-- Public: resolve font for the currently active addon locale (or for an
-- explicit locale code if provided).
function EDM.GetLocaleFont(locale)
    locale = locale or _G.EpicDamageMeter_LocaleActive or _G.GetLocale()
    return Resolve(locale)
end

-- Convenience: returns (path, size, flags) tuple ready to drop into
-- fontstring:SetFont(...).
function EDM.LocaleFontTuple(size, flags)
    return EDM.GetLocaleFont(), size or 11, flags or ""
end

-- When language is switched at runtime, drop the cache so the next call
-- re-probes (in case the user installed a font in the meantime).
function EDM.InvalidateFontCache()
    wipe(_resolved)
end

-- Hook into language switching: if EpicDamageMeter_ApplyLocale exists,
-- wrap it so the cache invalidates whenever the user picks a new
-- language from the Settings dropdown.
do
    local prev = _G.EpicDamageMeter_ApplyLocale
    _G.EpicDamageMeter_ApplyLocale = function(...)
        local r1, r2 = nil, nil
        if prev then r1, r2 = prev(...) end
        EDM.InvalidateFontCache()
        return r1, r2
    end
end
